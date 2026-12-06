"""
USB Serial Sensor API Router.
Allows the dashboard to discover laptop COM/USB serial ports, connect/disconnect,
and stream live BPM readings over USB without BLE.
"""

from typing import Any, Dict, List, Optional
from fastapi import APIRouter, Query
from pydantic import BaseModel, Field

from backend.services.usb_serial_service import usb_serial_service

router = APIRouter(prefix="/usb-sensor", tags=["USB Serial Sensor"])


class UsbConnectRequest(BaseModel):
    port: Optional[str] = Field(
        default=None,
        description="Laptop COM/USB port (e.g., COM5). Leave empty to auto-select.",
    )
    baud_rate: int = Field(default=115200, ge=300, le=2000000)


@router.get("/ports")
def list_usb_ports() -> Dict[str, List[Dict[str, Any]]]:
    """Lists available USB/COM serial ports on the laptop."""
    return {"ports": usb_serial_service.list_ports()}


@router.post("/connect")
def connect_usb_sensor(request: UsbConnectRequest) -> Dict[str, Any]:
    """Connects to the heart rate sensor plugged into a laptop USB port."""
    return usb_serial_service.connect(port=request.port, baud_rate=request.baud_rate)


@router.post("/disconnect")
def disconnect_usb_sensor() -> Dict[str, Any]:
    """Disconnects the active USB serial sensor."""
    return usb_serial_service.disconnect()


@router.get("/status")
def get_usb_sensor_status(
    since_seq: int = Query(default=0, ge=0),
) -> Dict[str, Any]:
    """Returns current USB serial connection status and new readings since since_seq."""
    return usb_serial_service.get_status(since_seq=since_seq)
