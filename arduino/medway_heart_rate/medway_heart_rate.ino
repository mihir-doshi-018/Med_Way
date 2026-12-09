/*
 * MedWay Live Heart Rate Firmware (3.3V Tuned PPG + Auto Analog/Digital Mode)
 * Board:  Arduino Nano 33 BLE (3.3V logic - DO NOT power sensor from 5V!)
 * Sensor: DFRobot Gravity Heart Rate Monitor Sensor (SKU: SEN0203)
 *
 * Wiring (Arduino Nano 33 BLE <-> DFRobot Gravity SEN0203):
 *   Sensor '+' (Red / VCC)   -> Nano 33 BLE 3.3V
 *   Sensor '-' (Black / GND) -> Nano 33 BLE GND
 *   Sensor 'S' (Green / Sig) -> Nano 33 BLE A0
 *
 * Signal Processing (tuned for 3.3V SEN0203 on Nano 33 BLE):
 *   - 8x ADC oversampling (12-bit, 0..4095) to cut random ADC noise
 *   - Exact 50 Hz mains notch filter (20 ms boxcar @ 200 Hz)
 *   - 2-stage low-pass (~3.6 Hz) + fast DC baseline removal (~0.48 Hz)
 *   - Transient-proof 2.5 s sliding envelope + auto-polarity peak detector
 *   - Dynamic refractory period & RR-interval outlier rejection
 *
 * MedWay USB Serial Output (115200 baud):
 *   Valid pulse: "Heart Rate: 74.2 BPM"
 *   No finger / lost signal: "No Heartbeat Detected! (...)"
 */

#include <math.h>

// ===================== USER CONFIGURATION =====================
#define HEART_RATE_PIN      A0      // Signal pin connected to DFRobot 'S'
#define SERIAL_BAUD_RATE    115200  // Matches MedWay default USB serial baud rate
#define DEBUG_WAVEFORM      0       // Set to 1 ONLY to view live PPG in Arduino Serial Plotter
// ==============================================================

// Sampling & Reporting Timing
const unsigned long SAMPLE_INTERVAL_US = 5000UL;   // 200 Hz sampling (every 5 ms)
const unsigned long PRINT_INTERVAL_MS  = 1000UL;   // Send 1 reading/sec to MedWay
const unsigned long BEAT_TIMEOUT_MS    = 3500UL;   // Declare no heartbeat after 3.5 s without beats
const unsigned long LED_PULSE_MS       = 60UL;     // Onboard LED flash duration per beat

// Physiological & Signal Thresholds (12-bit ADC: 0..4095, tuned for 3.3V SEN0203)
const unsigned long MIN_IBI_MS         = 310UL;    // ~193 BPM max
const unsigned long MAX_IBI_MS         = 1500UL;   // 40 BPM min
const unsigned long INIT_REFRACTORY_MS = 360UL;    // Blocks dicrotic notch during initial lock
const float         MIN_P2P_AMPLITUDE  = 8.0f;     // Real 3.3V finger pulse is typically 12..120 counts
const float         MAX_P2P_AMPLITUDE  = 1500.0f;  // Above this in Analog mode is heavy finger movement
const float         MIN_AC_THRESHOLD   = 3.5f;     // Minimum AC peak above baseline after filtering

// Rolling Inter-Beat Interval (RR) Buffer
const int RR_BUFFER_SIZE     = 8;
const int MIN_BEATS_FOR_LOCK = 3;

unsigned long rrBuffer[RR_BUFFER_SIZE];
int           rrCount             = 0;
int           rrIndex             = 0;
int           consecutiveOutliers = 0;

unsigned long lastSampleUs        = 0;
unsigned long lastPrintMs         = 0;
unsigned long lastBeatTimeMs      = 0;
unsigned long lastValidBeatMs     = 0;
unsigned long ledOffTimeMs        = 0;

float         currentBpm          = 0.0f;
bool          hasValidBpm         = false;
int           latestRawAdc        = 0;

// Auto-Detect Analog ('A') vs Digital ('D') Sensor Switch State
bool          isDigitalMode       = false;
int           modeWindowSamples   = 0;
int           modeLowRailCount    = 0;
int           modeHighRailCount   = 0;

// Digital Mode Hysteresis Edge Detector (12-bit ADC levels)
const int     DIG_HIGH_THRESH     = 2600;
const int     DIG_LOW_THRESH      = 1400;
bool          digIsHigh           = false;
unsigned long digHighSinceMs      = 0;
bool          digBeatFired        = false;

// Analog PPG 50 Hz Notch + 2-Stage LPF + Baseline Tracker
bool          filterInitialized   = false;
float         notchBuf[4]         = {0.0f, 0.0f, 0.0f, 0.0f};
int           notchIdx            = 0;
float         lp1                 = 0.0f;
float         lp2                 = 0.0f;
float         baselineSignal      = 0.0f;

// Transient-Proof Sliding Window Envelope (10 x 250 ms = 2.5 s)
const int           NUM_BUCKETS   = 10;
const unsigned long BUCKET_MS     = 250UL;

float         bucketMax[NUM_BUCKETS];
float         bucketMin[NUM_BUCKETS];
int           bucketIdx           = 0;
int           bucketsFilled       = 0;
unsigned long bucketStartMs       = 0;
bool          bucketHasSample     = false;

float         lastRobustP2P       = 0.0f;
float         lastRobustPos       = 0.0f;
float         lastRobustNeg       = 0.0f;
bool          useInvertedWave     = false;

bool          inBeat              = false;
float         beatPeakVal         = 0.0f;
unsigned long beatPeakTimeMs      = 0;

// 8x oversampled ADC read to suppress high-frequency ADC jitter
float readOversampledAdc() {
  long sum = 0;
  for (int i = 0; i < 8; i++) {
    sum += analogRead(HEART_RATE_PIN);
  }
  return (float)sum * 0.125f;
}

// Compute median of current RR interval buffer
unsigned long computeMedianRR() {
  unsigned long sorted[RR_BUFFER_SIZE];
  for (int i = 0; i < rrCount; i++) {
    sorted[i] = rrBuffer[i];
  }
  for (int i = 1; i < rrCount; i++) {
    unsigned long key = sorted[i];
    int j = i - 1;
    while (j >= 0 && sorted[j] > key) {
      sorted[j + 1] = sorted[j];
      j--;
    }
    sorted[j + 1] = key;
  }
  return sorted[rrCount / 2];
}

// Dynamic refractory period prevents double-counting the dicrotic notch
unsigned long currentRefractoryMs() {
  if (rrCount < MIN_BEATS_FOR_LOCK) {
    return INIT_REFRACTORY_MS;
  }
  unsigned long med = computeMedianRR();
  unsigned long dyn = (med * 55UL) / 100UL;
  if (dyn < 320UL) dyn = 320UL;
  if (dyn > 520UL) dyn = 520UL;
  return dyn;
}

// Compute trimmed-mean BPM from RR buffer for high accuracy and stability
float computeBpmFromRR() {
  if (rrCount < MIN_BEATS_FOR_LOCK) {
    return 0.0f;
  }

  unsigned long sorted[RR_BUFFER_SIZE];
  for (int i = 0; i < rrCount; i++) {
    sorted[i] = rrBuffer[i];
  }
  for (int i = 1; i < rrCount; i++) {
    unsigned long key = sorted[i];
    int j = i - 1;
    while (j >= 0 && sorted[j] > key) {
      sorted[j + 1] = sorted[j];
      j--;
    }
    sorted[j + 1] = key;
  }

  int startIdx = (rrCount >= 5) ? 1 : 0;
  int endIdx   = (rrCount >= 5) ? (rrCount - 1) : rrCount;

  unsigned long sum = 0;
  int count = 0;
  for (int i = startIdx; i < endIdx; i++) {
    sum += sorted[i];
    count++;
  }
  if (count == 0 || sum == 0) {
    return 0.0f;
  }

  float avgIbiMs = (float)sum / (float)count;
  return 60000.0f / avgIbiMs;
}

void resetBeatTracking() {
  rrCount             = 0;
  rrIndex             = 0;
  consecutiveOutliers = 0;
  lastBeatTimeMs      = 0;
  lastValidBeatMs     = 0;
  currentBpm          = 0.0f;
  hasValidBpm         = false;
}

void registerBeat(unsigned long beatTimeMs) {
  // Visual pulse feedback on Nano 33 BLE onboard LED
  digitalWrite(LED_BUILTIN, HIGH);
  ledOffTimeMs = millis() + LED_PULSE_MS;

  if (lastBeatTimeMs == 0) {
    lastBeatTimeMs = beatTimeMs;
    return;
  }

  unsigned long ibi = beatTimeMs - lastBeatTimeMs;
  lastBeatTimeMs = beatTimeMs;

  // Reject physiologically impossible intervals
  if (ibi < MIN_IBI_MS || ibi > MAX_IBI_MS) {
    return;
  }

  // Reject single-beat motion artifacts (>30% sudden jump from rolling median)
  if (rrCount >= MIN_BEATS_FOR_LOCK) {
    unsigned long med  = computeMedianRR();
    unsigned long diff = (ibi > med) ? (ibi - med) : (med - ibi);
    if (diff > (med * 30UL) / 100UL) {
      consecutiveOutliers++;
      if (consecutiveOutliers < 2) {
        return;  // Discard isolated glitch
      }
      // 2 consecutive beats confirm a real heart rate shift
      rrCount             = 0;
      rrIndex             = 0;
      consecutiveOutliers = 0;
    } else {
      consecutiveOutliers = 0;
    }
  }

  rrBuffer[rrIndex] = ibi;
  rrIndex = (rrIndex + 1) % RR_BUFFER_SIZE;
  if (rrCount < RR_BUFFER_SIZE) {
    rrCount++;
  }

  lastValidBeatMs = beatTimeMs;

  if (rrCount >= MIN_BEATS_FOR_LOCK) {
    float bpm = computeBpmFromRR();
    if (bpm >= 40.0f && bpm <= 200.0f) {
      currentBpm  = bpm;
      hasValidBpm = true;
    }
  }
}

// Returns 2nd-largest bucketMax and 2nd-smallest bucketMin
// so a single finger-touch transient NEVER poisons the threshold.
void getRobustEnvelope(float &robustPos, float &robustNeg) {
  int n = (bucketsFilled < NUM_BUCKETS) ? bucketsFilled : NUM_BUCKETS;
  if (n < 2) {
    robustPos = 0.0f;
    robustNeg = 0.0f;
    return;
  }

  float max1 = -1e9f, max2 = -1e9f;
  float min1 =  1e9f, min2 =  1e9f;

  for (int i = 0; i < n; i++) {
    float vMax = bucketMax[i];
    if (vMax > max1) {
      max2 = max1;
      max1 = vMax;
    } else if (vMax > max2) {
      max2 = vMax;
    }

    float vMin = bucketMin[i];
    if (vMin < min1) {
      min2 = min1;
      min1 = vMin;
    } else if (vMin < min2) {
      min2 = vMin;
    }
  }

  robustPos = (max2 > 0.0f) ? max2 : 0.0f;
  robustNeg = (min2 < 0.0f) ? min2 : 0.0f;
}

void updateModeDetection(int raw) {
  modeWindowSamples++;
  if (raw < 400) {
    modeLowRailCount++;
  } else if (raw > 3650) {
    modeHighRailCount++;
  }

  if (modeWindowSamples >= 200) {
    int railTotal = modeLowRailCount + modeHighRailCount;
    bool railToRailPulses = (railTotal >= 170) && (modeLowRailCount >= 5) && (modeHighRailCount >= 5);
    bool analogMidSignal  = (railTotal < 120);

    if (railToRailPulses && !isDigitalMode) {
      isDigitalMode = true;
      resetBeatTracking();
    } else if (analogMidSignal && isDigitalMode) {
      isDigitalMode = false;
      resetBeatTracking();
    }

    modeWindowSamples = 0;
    modeLowRailCount  = 0;
    modeHighRailCount = 0;
  }
}

void processDigitalFromAdc(int raw, unsigned long nowMs) {
  if (!digIsHigh) {
    if (raw > DIG_HIGH_THRESH) {
      digIsHigh      = true;
      digHighSinceMs = nowMs;
      digBeatFired   = false;
    }
  } else {
    if (raw < DIG_LOW_THRESH) {
      digIsHigh    = false;
      digBeatFired = false;
    } else if (!digBeatFired && (nowMs - digHighSinceMs) >= 20UL) {
      unsigned long refrac = currentRefractoryMs();
      bool refractoryElapsed = (lastBeatTimeMs == 0) || ((nowMs - lastBeatTimeMs) >= refrac);
      if (refractoryElapsed) {
        registerBeat(digHighSinceMs);
      }
      digBeatFired = true;
    }
  }
}

void processAnalogSample(float rawAvg, unsigned long nowMs) {
  if (!filterInitialized) {
    for (int i = 0; i < 4; i++) {
      notchBuf[i] = rawAvg;
    }
    lp1               = rawAvg;
    lp2               = rawAvg;
    baselineSignal    = rawAvg;
    bucketStartMs     = nowMs;
    bucketHasSample   = false;
    filterInitialized = true;
    return;
  }

  // 1. Exact 50 Hz mains notch (4-sample moving average @ 200 Hz = 20 ms)
  notchBuf[notchIdx] = rawAvg;
  notchIdx = (notchIdx + 1) & 3;
  float notched = 0.25f * (notchBuf[0] + notchBuf[1] + notchBuf[2] + notchBuf[3]);

  // 2. 2-stage low-pass EMA (~3.6 Hz cutoff) isolates heartbeat waveform cleanly
  lp1 += 0.15f * (notched - lp1);
  lp2 += 0.15f * (lp1 - lp2);

  // 3. Fast DC baseline EMA (~0.48 Hz cutoff) recovers quickly after finger shift
  baselineSignal += 0.015f * (lp2 - baselineSignal);

  // 4. Band-passed AC pulse waveform
  float ac = lp2 - baselineSignal;

  // 5. Update 250 ms sliding buckets for transient-proof envelope
  if (nowMs - bucketStartMs >= BUCKET_MS) {
    bucketStartMs = nowMs;
    bucketIdx = (bucketIdx + 1) % NUM_BUCKETS;
    if (bucketsFilled < NUM_BUCKETS) {
      bucketsFilled++;
    }
    bucketHasSample = false;
  }

  if (!bucketHasSample) {
    bucketMax[bucketIdx] = ac;
    bucketMin[bucketIdx] = ac;
    bucketHasSample      = true;
  } else {
    if (ac > bucketMax[bucketIdx]) bucketMax[bucketIdx] = ac;
    if (ac < bucketMin[bucketIdx]) bucketMin[bucketIdx] = ac;
  }

  float robustPos = 0.0f;
  float robustNeg = 0.0f;
  getRobustEnvelope(robustPos, robustNeg);
  float absNeg    = -robustNeg;
  float robustP2P = robustPos + absNeg;

  lastRobustP2P = robustP2P;
  lastRobustPos = robustPos;
  lastRobustNeg = absNeg;

  // Wait ~1 second after startup for buckets to populate
  if (bucketsFilled < 4) {
    return;
  }

  // Auto-select stronger pulse polarity with hysteresis (only when not mid-beat)
  if (!inBeat) {
    if (!useInvertedWave && absNeg > robustPos * 1.35f) {
      useInvertedWave = true;
    } else if (useInvertedWave && robustPos > absNeg * 1.35f) {
      useInvertedWave = false;
    }
  }

  float wave    = useInvertedWave ? -ac : ac;
  float peakRef = useInvertedWave ? absNeg : robustPos;

  float upperThresh = (peakRef * 0.48f > MIN_AC_THRESHOLD) ? (peakRef * 0.48f) : MIN_AC_THRESHOLD;
  float lowerThresh = peakRef * 0.15f;

#if DEBUG_WAVEFORM
  Serial.print(wave);
  Serial.print(',');
  Serial.print(upperThresh);
  Serial.print(',');
  Serial.println(robustP2P);
#endif

  // Reject flat/open-air noise or massive finger-movement spikes
  bool amplitudeValid = (robustP2P >= MIN_P2P_AMPLITUDE) && (robustP2P <= MAX_P2P_AMPLITUDE);

  // 6. Schmitt-trigger peak detector with dynamic refractory period
  if (!inBeat) {
    unsigned long refrac = currentRefractoryMs();
    bool refractoryElapsed = (lastBeatTimeMs == 0) || ((nowMs - lastBeatTimeMs) >= refrac);
    if (amplitudeValid && wave > upperThresh && refractoryElapsed) {
      inBeat         = true;
      beatPeakVal    = wave;
      beatPeakTimeMs = nowMs;
    }
  } else {
    if (wave > beatPeakVal) {
      beatPeakVal    = wave;
      beatPeakTimeMs = nowMs;
    }

    if (wave < lowerThresh) {
      inBeat = false;
      registerBeat(beatPeakTimeMs);
    } else if (nowMs - beatPeakTimeMs > 450UL) {
      inBeat = false;
    }
  }
}

void setup() {
  pinMode(LED_BUILTIN, OUTPUT);
  digitalWrite(LED_BUILTIN, LOW);

#if defined(ARDUINO_ARCH_MBED) || defined(ARDUINO_ARCH_NRF52)
  analogReadResolution(12);
#endif

  for (int i = 0; i < NUM_BUCKETS; i++) {
    bucketMax[i] = 0.0f;
    bucketMin[i] = 0.0f;
  }

  Serial.begin(SERIAL_BAUD_RATE);

  unsigned long startMs = millis();
  while (!Serial && (millis() - startMs < 2000UL)) {
    delay(10);
  }

  lastSampleUs = micros();
  lastPrintMs  = millis();
}

void loop() {
  unsigned long nowUs = micros();
  unsigned long nowMs = millis();

  if (ledOffTimeMs != 0 && (long)(nowMs - ledOffTimeMs) >= 0) {
    digitalWrite(LED_BUILTIN, LOW);
    ledOffTimeMs = 0;
  }

  // Fixed-rate 200 Hz sensor sampling
  if ((unsigned long)(nowUs - lastSampleUs) >= SAMPLE_INTERVAL_US) {
    lastSampleUs += SAMPLE_INTERVAL_US;
    if ((unsigned long)(nowUs - lastSampleUs) > SAMPLE_INTERVAL_US * 4UL) {
      lastSampleUs = nowUs;
    }

    float rawAvg = readOversampledAdc();
    int rawInt   = (int)(rawAvg + 0.5f);
    latestRawAdc = rawInt;
    updateModeDetection(rawInt);

    if (isDigitalMode) {
      processDigitalFromAdc(rawInt, nowMs);
    } else {
      processAnalogSample(rawAvg, nowMs);
    }
  }

#if !DEBUG_WAVEFORM
  // Periodic MedWay telemetry output (every 1 second)
  if (nowMs - lastPrintMs >= PRINT_INTERVAL_MS) {
    lastPrintMs = nowMs;

    bool signalTimedOut = (lastValidBeatMs == 0) || ((nowMs - lastValidBeatMs) > BEAT_TIMEOUT_MS);
    if (signalTimedOut) {
      if (hasValidBpm || rrCount > 0) {
        resetBeatTracking();
      }
      Serial.print("No Heartbeat Detected! (mode=");
      Serial.print(isDigitalMode ? 'D' : 'A');
      Serial.print(" raw=");
      Serial.print(latestRawAdc);
      Serial.print(" p2p=");
      Serial.print((int)lastRobustP2P);
      Serial.print(" pos=");
      Serial.print((int)lastRobustPos);
      Serial.print(" neg=");
      Serial.print((int)lastRobustNeg);
      Serial.println(')');
    } else if (hasValidBpm) {
      Serial.print("Heart Rate: ");
      Serial.print(currentBpm, 1);
      Serial.println(" BPM");
    } else {
      Serial.print("No Heartbeat Detected! (locking beats=");
      Serial.print(rrCount);
      Serial.print(" p2p=");
      Serial.print((int)lastRobustP2P);
      Serial.println(')');
    }
  }
#endif
}
