"""
USB Serial Heart Rate Sensor Service.
Reads live BPM telemetry directly from a microcontroller / heart-rate sensor
connected via the laptop's USB serial port (COMx / ttyUSBx / ttyACMx).
"""

import json
import re
import threading
import time
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional

import serial
import serial.tools.list_ports


class UsbSerialService:
    MIN_BPM = 30
    MAX_BPM = 240

    def __init__(self):
        self._lock = threading.RLock()
        self._serial: Optional[serial.Serial] = None
        self._thread: Optional[threading.Thread] = None
        self._stop_event = threading.Event()

        self._state: str = "disconnected"  # disconnected | connecting | connected | error
        self._port: Optional[str] = None
        self._baud_rate: int = 115200
        self._error_message: Optional[str] = None

        self._latest_bpm: int = 0
        self._quality_status: str = "valid"
        self._last_timestamp: Optional[str] = None
        self._last_raw_line: Optional[str] = None
        self._sequence_id: int = 0
        self._recent_readings: List[Dict[str, Any]] = []

    def list_ports(self) -> List[Dict[str, Any]]:
        """Lists all available serial/COM ports connected to the laptop."""
        ports = []
        for p in serial.tools.list_ports.comports():
            desc = p.description or ""
            hwid = p.hwid or ""
            manufacturer = getattr(p, "manufacturer", None) or ""
            combined = f"{desc} {hwid} {manufacturer}".lower()
            is_usb_sensor = any(
                k in combined
                for k in (
                    "usb",
                    "arduino",
                    "2341",
                    "ch340",
                    "cp210",
                    "ftdi",
                    "acm",
                    "serial",
                    "nanohrm",
                )
            )
            ports.append(
                {
                    "port": p.device,
                    "description": desc or p.device,
                    "manufacturer": manufacturer,
                    "hwid": hwid,
                    "is_recommended": is_usb_sensor,
                }
            )
        # Put recommended USB serial ports first
        ports.sort(key=lambda item: (not item["is_recommended"], item["port"]))
        return ports

    def _select_default_port(self) -> Optional[str]:
        ports = self.list_ports()
        if not ports:
            return None
        for p in ports:
            if p["is_recommended"]:
                return p["port"]
        return ports[0]["port"]

    def connect(self, port: Optional[str] = None, baud_rate: int = 115200) -> Dict[str, Any]:
        """Connects to the specified laptop USB serial port and starts reading BPM lines."""
        with self._lock:
            self._disconnect_unlocked()

            target_port = (port or "").strip() or self._select_default_port()
            if not target_port:
                self._state = "error"
                self._error_message = (
                    "No USB serial ports detected. Plug your sensor into the laptop USB port and retry."
                )
                return self.get_status()

            self._state = "connecting"
            self._port = target_port
            self._baud_rate = baud_rate
            self._error_message = None

            try:
                ser = serial.Serial(
                    port=target_port,
                    baudrate=baud_rate,
                    timeout=1.0,
                    write_timeout=1.0,
                )
                # Enable DTR/RTS gently so native USB-CDC boards (e.g., Arduino Nano 33) start streaming
                try:
                    ser.dtr = True
                    ser.rts = False
                except Exception:
                    pass

                self._serial = ser
                self._stop_event.clear()
                self._state = "connected"
                self._thread = threading.Thread(
                    target=self._read_loop,
                    name=f"usb-serial-{target_port}",
                    daemon=True,
                )
                self._thread.start()
            except Exception as e:
                self._serial = None
                self._state = "error"
                self._error_message = f"Failed to open {target_port}: {e}"

            return self.get_status()

    def _disconnect_unlocked(self):
        self._stop_event.set()
        ser = self._serial
        self._serial = None
        if ser is not None:
            try:
                if ser.is_open:
                    ser.close()
            except Exception:
                pass
        thread = self._thread
        self._thread = None
        if thread is not None and thread.is_alive() and thread is not threading.current_thread():
            thread.join(timeout=1.5)
        self._state = "disconnected"
        self._error_message = None

    def disconnect(self) -> Dict[str, Any]:
        """Disconnects the active USB serial port."""
        with self._lock:
            self._disconnect_unlocked()
            return self.get_status()

    @classmethod
    def parse_bpm_line(cls, raw_line: str) -> Optional[Dict[str, Any]]:
        """
        Parses a single line from USB Serial into a BPM value and quality_status.
        Detects noise/error messages ('No Heartbeat Detected!', 'noise', out-of-range)
        so downstream batching can exclude noise from valid record counts.
        """
        line = (raw_line or "").strip()
        if not line:
            return None

        lower_line = line.lower()
        noise_keywords = (
            "no heartbeat",
            "no finger",
            "not detected",
            "noise",
            "noisy",
            "artifact",
            "invalid",
            "poor signal",
            "weak signal",
            "error",
            "nan",
        )
        if any(k in lower_line for k in noise_keywords):
            return {
                "bpm": 0,
                "quality_status": "noisy",
                "rr_intervals_ms": [],
            }

        bpm: Optional[int] = None
        rr_intervals: List[int] = []

        # 1. JSON format e.g. {"bpm": 72} or {"heart_rate": 72, "rr_ms": [820]}
        if line.startswith("{") and line.endswith("}"):
            try:
                data = json.loads(line)
                if isinstance(data, dict):
                    val = data.get("bpm") or data.get("heart_rate") or data.get("hr")
                    if isinstance(val, (int, float)):
                        bpm = int(round(val))
                    rr_raw = data.get("rr_ms") or data.get("rr_intervals_ms") or data.get("rr")
                    if isinstance(rr_raw, list):
                        rr_intervals = [int(x) for x in rr_raw if isinstance(x, (int, float))]
            except Exception:
                pass

        # 2. Labeled text e.g. "BPM: 72", "HR = 72", "Heart Rate: 72.5 bpm"
        if bpm is None:
            match = re.search(
                r"(?:bpm|heart\s*rate|hr)\s*[:=]\s*(\d{1,3}(?:\.\d+)?)",
                line,
                flags=re.IGNORECASE,
            )
            if match:
                bpm = int(round(float(match.group(1))))

        # 3. Trailing unit e.g. "72 bpm"
        if bpm is None:
            match = re.search(r"\b(\d{1,3}(?:\.\d+)?)\s*bpm\b", line, flags=re.IGNORECASE)
            if match:
                bpm = int(round(float(match.group(1))))

        # 4. Plain number or CSV e.g. "72" or "72,820"
        if bpm is None:
            plain = re.fullmatch(r"(\d{1,3}(?:\.\d+)?)", line)
            if plain:
                bpm = int(round(float(plain.group(1))))
            elif "," in line:
                parts = [p.strip() for p in line.split(",") if p.strip()]
                numeric_parts = []
                for p in parts:
                    if re.fullmatch(r"\d+(?:\.\d+)?", p):
                        numeric_parts.append(float(p))
                for num in numeric_parts:
                    cand = int(round(num))
                    if 0 <= cand <= 300:
                        bpm = cand
                        break

        if bpm is None:
            return None

        if bpm < cls.MIN_BPM or bpm > cls.MAX_BPM:
            quality = "invalid"
        elif bpm < 40 or bpm > 200:
            quality = "suspect"
        else:
            quality = "valid"

        return {
            "bpm": bpm,
            "quality_status": quality,
            "rr_intervals_ms": rr_intervals,
        }

    def _read_loop(self):
        while not self._stop_event.is_set():
            ser = self._serial
            if ser is None or not ser.is_open:
                break
            try:
                raw_bytes = ser.readline()
                if not raw_bytes:
                    continue
                line = raw_bytes.decode("utf-8", errors="ignore").strip()
                if not line:
                    continue

                with self._lock:
                    self._last_raw_line = line
                    parsed = self.parse_bpm_line(line)
                    if parsed:
                        now_iso = datetime.now(timezone.utc).isoformat()
                        self._sequence_id += 1
                        if parsed["quality_status"] == "valid":
                            self._latest_bpm = parsed["bpm"]
                            self._quality_status = "valid"
                            self._last_timestamp = now_iso
                        self._recent_readings.append(
                            {
                                "seq": self._sequence_id,
                                "bpm": parsed["bpm"],
                                "quality_status": parsed["quality_status"],
                                "rr_intervals_ms": parsed["rr_intervals_ms"],
                                "recorded_at": now_iso,
                                "raw_line": line,
                            }
                        )
                        if len(self._recent_readings) > 100:
                            self._recent_readings = self._recent_readings[-100:]
            except serial.SerialException as e:
                with self._lock:
                    if not self._stop_event.is_set():
                        self._state = "error"
                        self._error_message = f"USB sensor disconnected ({self._port}): {e}"
                break
            except Exception as e:
                with self._lock:
                    if not self._stop_event.is_set():
                        self._error_message = f"Serial read error: {e}"
                time.sleep(0.2)

    def get_status(self, since_seq: int = 0) -> Dict[str, Any]:
        """Returns current USB connection state and any readings newer than since_seq."""
        with self._lock:
            new_readings = [r for r in self._recent_readings if r["seq"] > since_seq]
            return {
                "state": self._state,
                "port": self._port,
                "baud_rate": self._baud_rate,
                "device_id": f"USB-{self._port}" if self._port else None,
                "latest_bpm": self._latest_bpm,
                "quality_status": self._quality_status,
                "last_timestamp": self._last_timestamp,
                "last_raw_line": self._last_raw_line,
                "sequence_id": self._sequence_id,
                "new_readings": new_readings,
                "error_message": self._error_message,
            }


usb_serial_service = UsbSerialService()
