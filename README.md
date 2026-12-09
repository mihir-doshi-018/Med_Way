# MedWay — Continuous Cardiac Monitoring & Clinical AI Platform

MedWay is an end-to-end cardiac telemetry, personal medical record RAG, and clinical reporting platform built for laptop-based execution. It combines custom **Arduino Nano 33 BLE + DFRobot Gravity PPG** heart-rate firmware streaming over USB serial, a **Flutter Web** clinical workspace, a **Python FastAPI** backend powered by local **Ollama** models, **Supabase PostgreSQL** with Row Level Security (RLS) and `pgvector`, and anonymized physician-ready **ReportLab + Matplotlib** 3-panel PDF reports.

---

## Table of Contents

1. [Overview & Key Capabilities](#1-overview--key-capabilities)
2. [System Architecture](#2-system-architecture)
3. [Tech Stack](#3-tech-stack)
4. [Repository Structure](#4-repository-structure)
5. [Hardware Wiring & Arduino Nano 33 BLE Firmware](#5-hardware-wiring--arduino-nano-33-ble-firmware)
6. [USB Serial PPG Pipeline & 30-Sample Averaging](#6-usb-serial-ppg-pipeline--30-sample-averaging)
7. [Clinical 3-Panel PDF Reports](#7-clinical-3-panel-pdf-reports)
8. [Personalized Clinical RAG & Persistent Chat History](#8-personalized-clinical-rag--persistent-chat-history)
9. [Laptop Setup & Quickstart](#9-laptop-setup--quickstart)
10. [Backend REST API Reference](#10-backend-rest-api-reference)
11. [Database Schema & Security Model](#11-database-schema--security-model)
12. [Testing & Verification](#12-testing--verification)
13. [Production Deployment & Troubleshooting](#13-production-deployment--troubleshooting)

---

## 1. Overview & Key Capabilities

- **3.3V Tuned Arduino Nano 33 BLE PPG Firmware**: Dedicated firmware ([`arduino/medway_heart_rate/medway_heart_rate.ino`](arduino/medway_heart_rate/medway_heart_rate.ino)) for the DFRobot Gravity Heart Rate Sensor (`SKU: SEN0203`) featuring 12-bit 8× ADC oversampling at 200 Hz, auto Analog/Digital switch detection, a 50 Hz mains notch filter, 2-stage low-pass + fast DC baseline removal, transient-proof sliding envelope peak detection, dynamic refractory period, and trimmed-mean RR-interval BPM calculation.
- **Real-Time Laptop USB PPG Telemetry & Simulator**: Connects directly to laptop USB/COM serial ports (`9600`, `57600`, or `115200` baud; default `115200`) through `UsbSerialService` (`pyserial`), with a built-in **Simulator** toggle for live end-to-end testing without physical hardware.
- **Dual-Stage Signal Filtering & 30-Sample Averaging**: Pairs firmware-level artifact rejection with client-side physiological validation (`30–240 BPM` in `BpmDecoder`, `40–200 BPM` clean window and `35 BPM` single-sample spike suppression in `HeartRateSensorService`), committing averaged 30-sample batches to Supabase (`heart_rate_readings`) with offline buffering (`HeartRateBufferService`).
- **Clinical 3-Panel PDF Reports**: Compiles anonymized, doctor-ready PDF telemetry reports via **ReportLab + Matplotlib + SciPy** (`backend/services/report_service.py`) containing Today/Yesterday (or latest recorded day) Min/Max/Avg tables, AHA quantitative analytics, deterministic clinical narrative bullets, **3-panel rounded trend cards** (Resting, Minimum, and Maximum HR with smooth dashed cubic splines), and the latest 30 timestamped readings.
- **Personalized Clinical RAG & Inline Report Generation**: Combines real-time user telemetry analytics, `pgvector` semantic search over private uploaded PDF/TXT/DOCX medical records (`clinical_chunks`), and evidence-based cardiology guidelines (`knowledge_chunks`). Asking the assistant to generate a report compiles the PDF immediately and renders clickable inline **Download PDF** actions directly in the chat thread.
- **Persistent Multi-Layer Chat History & Local Timestamps**: Persists consultation sessions and messages in Supabase (`chat_sessions`, `chat_messages`, `chatbot`) alongside a resilient local JSON fallback cache, and renders message timestamps converted accurately from UTC to the user's local timezone.
- **Mixed ISO-8601 & Column Normalization**: `AnalyticsService` cleanly handles heterogeneous telemetry rows (`bpm` or `heart_rate`, `recorded_at` or `created_at`, and mixed ISO-8601 timestamps with or without fractional microseconds).
- **Local Privacy-First AI Execution**: Runs locally on Ollama (`qwen2.5-coder:14b` with `15m` keep-alive for clinical synthesis and `nomic-embed-text:latest` for 768-dimensional embeddings), with optional cloud LLM configuration via environment variables.
- **Editorial Laptop Web UI**: Built in Flutter Web using a flat, gradient-free `#FFFFFF` / `#F5F5F0` / `#1C1917` / `#D97706` design system (`Outfit`, `Manrope`, `JetBrains Mono`), fixed top header (`MedWayMainHeader`), centered pill navigation (`CustomBottomNavBar`), reload-persistent Demo Mode & tab state (`SessionPrefs`), and an optional embedded `/chatbot` web view.

---

## 2. System Architecture

```mermaid
flowchart TD
    subgraph Hardware ["Hardware & Arduino Firmware"]
        PPG["DFRobot Gravity PPG (SEN0203)"] -->|"3.3V / GND / A0"| Nano["Arduino Nano 33 BLE (medway_heart_rate.ino)"]
        Nano -->|"USB Serial 115200 baud (1 Hz)"| UsbSvc["UsbSerialService (pyserial)"]
    end

    subgraph Frontend ["Flutter Web Laptop Application"]
        Auth["AuthGate & Split Auth Screens"]
        Dash["HealthDashboardScreen (fl_chart)"]
        Chat["AiChatScreen + Inline PDF Downloads + /chatbot iframe"]
        Docs["ClinicalDocumentsScreen"]
        Reports["EnhancedReportsScreen & ReportDetailScreen"]
        Profile["SupabaseProfileScreen"]
        SensorSvc["HeartRateSensorService (30-Avg) + HeartRateBufferService"]

        UsbSvc -->|"/api/usb-sensor/status polling"| SensorSvc
        SensorSvc --> Dash
        SensorSvc -->|"Batched Sync (JWT)"| ReadingsAPI
    end

    subgraph Backend ["Python FastAPI Backend (port 8000)"]
        HealthAPI["/api/health"]
        UsbAPI["/api/usb-sensor/*"]
        ReadingsAPI["/api/heart-rate/*"]
        ChatAPI["/api/chat/*"]
        DocsAPI["/api/documents/*"]
        ReportsAPI["/api/reports/*"]
        KnowledgeAPI["/api/knowledge/*"]
        ChatbotHTML["GET /chatbot (chatbot.html)"]

        SQLVal["SQL AST Validator"]
        Analytics["AnalyticsService (Mixed ISO / AHA Metrics)"]
        RAG["RagService + EmbeddingService"]
        LLM["LlmService (Ollama qwen2.5-coder:14b)"]
        PDF["ReportService (ReportLab + Matplotlib 3-Panel Cards)"]
        LocalCache["Local Cache (reports_storage/*.pdf & chat JSON)"]

        ChatAPI --> SQLVal
        ChatAPI --> Analytics
        ChatAPI --> RAG
        RAG --> LLM
        RAG --> PDF
        ReportsAPI --> Analytics
        ReportsAPI --> PDF
        PDF --> LocalCache
    end

    subgraph Supabase ["Supabase Cloud"]
        SupaAuth["Supabase Auth (JWT)"]
        Tables["PostgreSQL + RLS (profiles, users, heart_rate_readings, chat_sessions, chat_messages, chatbot, health_reports)"]
        Vec["pgvector 768-dim (clinical_chunks, knowledge_chunks)"]
        Storage["Private Bucket: health-reports"]
    end

    Auth --> SupaAuth
    SensorSvc --> Tables
    DocsAPI --> Vec
    RAG --> Tables
    RAG --> Vec
    PDF --> Storage
```

---

## 3. Tech Stack

| Layer | Technology | Purpose |
| :--- | :--- | :--- |
| **Firmware & Hardware** | Arduino Nano 33 BLE (3.3V) + DFRobot Gravity PPG (`SEN0203`) | 200 Hz 12-bit oversampled PPG acquisition, on-device DSP filtering, and 1 Hz USB serial BPM telemetry |
| **Frontend (Laptop Web)** | Flutter (Dart SDK `^3.7.0`) | Responsive laptop web client (`Material 3`, `provider`, `fl_chart`, `flutter_markdown`, `file_picker`, `supabase_flutter`, `shared_preferences`, `url_launcher`, `intl`) |
| **Typography** | `Outfit`, `Manrope`, `JetBrains Mono` | Bundled static `.ttf` assets under `flutter_application_pharmacy/assets/fonts/` |
| **Backend API** | Python 3.11+ + FastAPI + Uvicorn | REST API, USB serial polling bridge, personalized RAG orchestrator, AST SQL guard, and PDF service |
| **Analytics & PDF Rendering** | `pandas`, `numpy`, `scipy`, `matplotlib`, `reportlab` | Mixed ISO-8601 telemetry aggregation, AHA metrics, 180-DPI 3-panel spline trend cards, and clinical PDF compilation |
| **Local LLM & Embeddings** | Ollama (`qwen2.5-coder:14b`, `nomic-embed-text:latest`) | Grounded clinical chat synthesis (`keep_alive: 15m`) and 768-dimensional vector embeddings |
| **Database, Auth & Storage** | Supabase PostgreSQL + Auth + `pgvector` + Storage | JWT auth, RLS-isolated patient tables, HNSW cosine vector search, and private `health-reports` PDF bucket |
| **USB Hardware Bridge** | `pyserial` (`UsbSerialService`) | Cross-platform COM/USB port enumeration, DTR/RTS activation for USB-CDC boards, and multi-format BPM line parsing |
| **Testing** | `pytest`, `flutter test`, `flutter analyze` | Unit and contract tests for SQL validation, analytics, personalized RAG, ReportLab PDFs, BPM decoding, and UI smoke checks |

---

## 4. Repository Structure

```text
Med_Way/
├── .env.example                            # Backend environment configuration template
├── pytest.ini                              # Pytest configuration
├── README.md                               # Comprehensive project, firmware, API & deployment guide
├── supabase_setup_complete.sql             # Full SQL schema, triggers, RLS policies, pgvector RPCs, and storage setup
│
├── arduino/
│   └── medway_heart_rate/
│       └── medway_heart_rate.ino           # Arduino Nano 33 BLE + DFRobot SEN0203 3.3V PPG DSP firmware
│
├── backend/
│   ├── main.py                             # FastAPI entry point, CORS, router mounting, /chatbot route
│   ├── config.py                           # Pydantic Settings loaded from environment / .env
│   ├── requirements.txt                    # Python backend dependencies
│   ├── reports_storage/                    # Runtime local PDF cache (<report_id>.pdf) for fast fallback downloads
│   ├── api/
│   │   ├── chat.py                         # /api/chat and /api/chat/sessions endpoints
│   │   ├── documents.py                    # /api/documents upload, list, detail, delete
│   │   ├── health.py                       # /api/health readiness check
│   │   ├── heart_rate.py                   # /api/heart-rate/batch and /api/heart-rate/analyze
│   │   ├── knowledge.py                    # /api/knowledge/ingest and /api/knowledge/search
│   │   ├── reports.py                      # /api/reports generate, list, detail, delete, download
│   │   └── usb_sensor.py                   # /api/usb-sensor/ports, connect, disconnect, status
│   ├── models/                             # Pydantic request/response schemas (chat, heart_rate, report)
│   ├── security/
│   │   ├── authentication.py               # JWT verification helpers
│   │   ├── authorization.py                # User ownership enforcement
│   │   └── sql_validator.py                # AST-based read-only SQL validator (sqlparse)
│   ├── services/
│   │   ├── analytics_service.py            # Deterministic AHA metrics & mixed ISO-8601 date parsing
│   │   ├── clinical_knowledge.py           # Curated cardiology guidelines fallback
│   │   ├── document_service.py             # Text extraction, chunking, and 768-dim embedding ingestion
│   │   ├── embedding_service.py            # Ollama / fallback 768-dim vector generator
│   │   ├── llm_service.py                  # Ollama (qwen2.5-coder:14b) & optional cloud LLM client
│   │   ├── rag_service.py                  # Personalized RAG, telemetry context, & inline report generation
│   │   ├── report_service.py               # Anonymized 5-section ReportLab PDF & 3-panel Matplotlib trend cards
│   │   ├── supabase_service.py             # Supabase admin wrapper + persistent local chat JSON cache
│   │   └── usb_serial_service.py           # pyserial COM port manager & multi-format BPM line parser
│   ├── templates/
│   │   └── chatbot.html                    # Standalone embedded web AI chatbot UI
│   └── tests/                              # Backend pytest suite
│
└── flutter_application_pharmacy/
    ├── pubspec.yaml                        # Flutter dependencies & bundled Outfit/Manrope/JetBrainsMono fonts
    ├── web/index.html                      # Flutter Web shell
    ├── lib/
    │   ├── main.dart                       # App entry, Supabase init, SessionPrefs load, AuthGate
    │   ├── main_screen.dart                # Fixed MedWayMainHeader + IndexedStack tab shell
    │   ├── config/app_config.dart          # Supabase URL/keys, backendUrl (--dart-define), BPM thresholds
    │   ├── theme/app_theme.dart            # AppColors, AppCurves, AppTypography, AppTheme.lightTheme
    │   ├── widgets/
    │   │   ├── custom_bottom_nav_bar.dart  # Centered top-bar text-only pill nav with sliding dark indicator
    │   │   └── medway_ui.dart              # Shared brand mark, fixed header, BentoStatCard, HoverCard, PillButton, AuthSplitShell
    │   ├── screens/
    │   │   ├── auth/                       # Split-screen Sign In, Sign Up, Forgot Password
    │   │   ├── dashboard/                  # HealthDashboardScreen (bento KPIs, fl_chart, USB dialog, recent log)
    │   │   ├── chat/                       # AiChatScreen (2-column workspace, PDF download actions, conditional web iframe)
    │   │   ├── documents/                  # ClinicalDocumentsScreen (upload & vector indexing status)
    │   │   ├── reports/                    # EnhancedReportsScreen & ReportDetailScreen
    │   │   └── profile/                    # SupabaseProfileScreen
    │   └── services/
    │       ├── backend_api_service.dart    # FastAPI HTTP client (180s chat timeout & offline fallback)
    │       ├── session_prefs.dart          # Persists Demo Mode & active navigation tab across browser reloads
    │       ├── supabase_service.dart       # Supabase Auth, profile & telemetry queries
    │       └── sensor/                     # BpmDecoder, HeartRateAdapter, HeartRateBufferService, HeartRateSensorService
    └── test/
        ├── widget_test.dart                # AuthGate & SignIn UI smoke test
        ├── bpm_decoder_test.dart           # BPM range & BLE packet decoding tests
        └── heart_rate_buffer_test.dart     # Offline sync buffer tests
```

---

## 5. Hardware Wiring & Arduino Nano 33 BLE Firmware

The repository includes production-tuned Arduino firmware at [`arduino/medway_heart_rate/medway_heart_rate.ino`](arduino/medway_heart_rate/medway_heart_rate.ino) specifically calibrated for an **Arduino Nano 33 BLE** paired with a **DFRobot Gravity Heart Rate Monitor Sensor (`SKU: SEN0203`)**.

### Wiring Diagram

> **Electrical Safety Warning:** The Arduino Nano 33 BLE operates strictly at **3.3V logic**. Power the DFRobot SEN0203 from the **3.3V** pin — **do NOT connect it to 5V**, as 5V analog input can damage the nRF52840 ADC pin.

| DFRobot SEN0203 Pin | Wire Color | Arduino Nano 33 BLE Pin |
| :--- | :--- | :--- |
| **`+` (VCC)** | Red | `3.3V` |
| **`-` (GND)** | Black | `GND` |
| **`S` (Signal)** | Green | `A0` |

### On-Device Signal Processing Pipeline (`medway_heart_rate.ino`)

1. **Fixed 200 Hz Sampling & 8× ADC Oversampling**: Configures 12-bit ADC resolution (`0–4095`) on `ARDUINO_ARCH_MBED` / `ARDUINO_ARCH_NRF52` and averages 8 back-to-back reads every `5 ms` to reduce ADC quantization jitter.
2. **Automatic Analog (`A`) / Digital (`D`) Switch Detection**: Monitors 1-second windows (`200` samples) for rail-to-rail pulses (`< 400` and `> 3650`). Seamlessly switches between analog PPG waveform processing and digital hysteresis edge detection (`2600` high / `1400` low) without reflashing.
3. **50 Hz Mains Notch Filter**: Applies an exact 4-sample (`20 ms` at 200 Hz) moving average boxcar to cancel 50 Hz AC lighting/mains interference.
4. **Band-Pass Isolation**: Uses a 2-stage low-pass EMA (`~3.6 Hz` cutoff) to isolate cardiac pulse morphology followed by a fast DC baseline EMA (`~0.48 Hz` cutoff) for rapid recovery after finger placement shifts.
5. **Transient-Proof Sliding Envelope & Auto-Polarity**: Tracks 10 × `250 ms` (`2.5 s`) min/max buckets and uses the **2nd-largest max / 2nd-smallest min** so single finger-touch spikes cannot poison detection thresholds. Automatically selects inverted vs. normal pulse polarity with `1.35×` hysteresis.
6. **Schmitt-Trigger Peak Detection & Dynamic Refractory Period**: Enforces an initial `360 ms` refractory lock, then adapts dynamically to `55%` of median RR (`320–520 ms` clamped) to prevent double-counting the dicrotic notch.
7. **RR-Interval Outlier Rejection & Trimmed Mean**: Accepts physiological IBIs (`310–1500 ms`), discards isolated `>30%` single-beat motion artifacts unless confirmed by 2 consecutive beats, locks after 3 beats into an 8-beat circular RR buffer, computes a trimmed-mean BPM (`40–200 BPM`), and flashes `LED_BUILTIN` (`60 ms`) on every detected beat.

### Flashing & Serial Output Format

1. Open `arduino/medway_heart_rate/medway_heart_rate.ino` in **Arduino IDE**.
2. Select **Arduino Nano 33 BLE** and its COM port, ensure `SERIAL_BAUD_RATE` is `115200` and `DEBUG_WAVEFORM` is `0` (set `DEBUG_WAVEFORM` to `1` only when inspecting live PPG curves in Arduino Serial Plotter).
3. Upload the sketch and **close Arduino Serial Monitor** so the COM port is free for MedWay's backend.
4. Expected 1 Hz USB serial output:
   - Valid pulse lock: `Heart Rate: 74.2 BPM`
   - No finger / acquiring lock: `No Heartbeat Detected! (mode=A raw=1982 p2p=4 pos=2 neg=2)` or `No Heartbeat Detected! (locking beats=2 p2p=38)`

---

## 6. USB Serial PPG Pipeline & 30-Sample Averaging

MedWay streams live heart-rate frames from the connected microcontroller into the Flutter Web dashboard via the FastAPI bridge:

1. **Port Discovery**: Click **Select USB** on the Dashboard (or tap the live standby card) to call `GET /api/usb-sensor/ports`. Recommended Arduino/USB-CDC/CH340/CP210/FTDI ports are automatically prioritized.
2. **Serial Connection**: Choose `9600`, `57600`, or `115200` bps (default `115200`) and call `POST /api/usb-sensor/connect`. `UsbSerialService` enables DTR/RTS gently so native USB-CDC boards (like Nano 33 BLE) begin streaming immediately.
3. **Flexible Line Parsing (`UsbSerialService.parse_bpm_line`)**:
   - Supports labeled lines (`Heart Rate: 74.2 BPM`, `BPM: 72`, `HR = 72`), JSON (`{"bpm": 72, "rr_ms": [820]}`), trailing units (`72 bpm`), plain numbers, and CSV (`72,820`).
   - Detects sensor diagnostic/noise messages (`No Heartbeat Detected!`, `no finger`, `poor signal`, `nan`, etc.) and tags them as `quality_status: "noisy"` so they never pollute valid averages.
4. **Client-Side Noise Suppression & 30-Sample Batching**:
   - `BpmDecoder` enforces the hard physiological range (`30–240 BPM`).
   - `HeartRateSensorService` accepts clean beats within `40–200 BPM` and suppresses isolated single-sample jumps exceeding `35 BPM` from the rolling median (requiring 2 consecutive confirming readings for real step changes).
   - Once **30 clean samples** accumulate, the averaged BPM record is queued in `HeartRateBufferService` and committed to Supabase (`heart_rate_readings`) with automatic offline retry.
5. **Simulator Mode**: Toggle **Simulator** in the Dashboard header to generate realistic live cardiac telemetry without physical hardware attached.

---

## 7. Clinical 3-Panel PDF Reports

Generated via `POST /api/reports/generate` or directly inside the AI Clinical Assistant, MedWay produces anonymized, physician-ready PDF reports ([`backend/services/report_service.py`](backend/services/report_service.py)) stripped of personal identifiers, user IDs, and internal database terminology:

1. **Section 1 — Daily Min / Max & Average Heart Rate Summary**: Compares **Today** vs. **Yesterday** (UTC), automatically falling back to the **Latest Recorded** and **Previous Recorded** dates if no samples exist on the current calendar day.
2. **Section 2 — Quantitative Telemetry Metrics**: Tabulates Average BPM, Median BPM, Resting HR Estimate (AHA `60–100 BPM` reference), Minimum Nadir, Maximum Peak, Time `> 100 BPM` (minutes), and Valid Signal Coverage `%`.
3. **Section 3 — Detailed Clinical Telemetry Analysis**: Deterministic rule-based clinical commentary covering Resting Baseline Assessment, Overall Distribution & Diurnal Range, Day-over-Day Telemetry Trend, Heart Rate Zones & Sustained Episodes, and Signal Reliability.
4. **Section 4 — Stacked 3-Panel Heart Rate Telemetry Trend Charts**: High-resolution (`180 DPI`) rounded clinical metric cards rendered via Matplotlib + SciPy:
   - **Resting Heart Rate** (Emerald `#10B981`, 25th-percentile RHR)
   - **Minimum Heart Rate** (Cyan `#06B6D4`)
   - **Maximum Heart Rate** (Rose `#F43F5E`)
   - Includes smooth dashed cubic spline curves (`make_interp_spline` for ≥4 points), per-point BPM value callouts, "Typical Value" median badges, and adaptive daily vs. chronological interval bucketing.
5. **Section 5 — Recorded Heart Rate Telemetry Values**: Chronological table of the latest 30 validated readings with normalized channel labels (`Optical PPG (30-Avg)`, `Optical PPG Sensor`, `Telemetry Stream`), quality status, and clinical context.
6. **Doctor Reference Notice** & automatic `SIMULATED TELEMETRY DATA` red banner whenever `is_demo` is true.

**Resilient PDF Delivery**: Every generated PDF is both cached locally at `backend/reports_storage/<report_id>.pdf` and uploaded to private Supabase Storage (`health-reports`) with a 2-hour signed URL. If signed URL generation is unavailable, the API seamlessly serves the PDF directly via `GET /api/reports/{report_id}/download`, and both `EnhancedReportsScreen` and `AiChatScreen` automatically resolve relative `/api/reports/...` paths against `AppConfig.backendUrl`.

---

## 8. Personalized Clinical RAG & Persistent Chat History

- **Intent-Aware Clinical Orchestration (`backend/services/rag_service.py`)**:
  - **Cardiac Telemetry Queries**: Detects heart-rate keywords (`heart`, `pulse`, `bpm`, `yesterday`, `resting`, `tachycardia`, `bradycardia`, etc.), loads the authenticated user's Supabase telemetry (`heart_rate_readings`), computes Today/Yesterday Min/Max, Yesterday Average, and Resting HR Estimate, and injects structured AHA clinical context into the prompt.
  - **One-Prompt PDF Report Generation**: Detects report requests (e.g., *"Generate a clinical report of my heart rate values"*), compiles the 3-panel PDF immediately, persists metadata to `health_reports`, and returns a clean summary plus an inline **Download PDF** button and clickable Markdown link directly inside the chat bubble.
  - **Hybrid Vector Retrieval**: Queries the user's private uploaded documents (`match_clinical_chunks` in `pgvector`, strictly isolated by `user_id`) and supplements with evidence-based guidelines (`match_knowledge_chunks` + curated `clinical_knowledge.py`).
  - **Local Ollama Synthesis (`backend/services/llm_service.py`)**: Calls `qwen2.5-coder:14b` with `temperature: 0.2`, `num_predict: 450`, and `keep_alive: "15m"` so the model stays warm in memory across follow-up turns.
- **Persistent Chat History & Timezone Handling**:
  - Conversations are stored in Supabase (`chat_sessions`, `chat_messages`, and `public.chatbot`) and mirrored in a local temp JSON store (`medway_chat_history.json`, retaining up to 1,500 recent messages) that merges chronologically on reload.
  - `AiChatScreen` converts UTC timestamps to the browser/device's local timezone (`_parseUtcToLocal`), suppresses synthetic `offline-session` IDs when reconnecting, and reconstructs inline PDF download buttons even when revisiting older sessions.

---

## 9. Laptop Setup & Quickstart

### Prerequisites

- **Python 3.11+** (a local `.venv` is recommended on Windows)
- **Flutter SDK** (Dart SDK `^3.7.0`) with **Chrome** enabled (`flutter devices`)
- **Ollama** installed locally for privacy-first LLM & embedding inference
- **Supabase Project** (URL, anon/publishable key, service role key, database URL, and JWT secret)
- *(Optional for physical sensor)* **Arduino IDE**, **Arduino Nano 33 BLE**, and **DFRobot Gravity PPG (`SEN0203`)**

### Quick Clone & Fresh Laptop Bootstrap (Windows PowerShell)

If you are starting from a fresh clone of this repository, run the following commands once to recreate the Python virtual environment, `.env`, and Flutter dependencies:

```powershell
git clone https://github.com/mihir-doshi-018/Med_Way.git
cd Med_Way
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r backend\requirements.txt matplotlib
copy .env.example .env
cd flutter_application_pharmacy
flutter pub get
```

Then return to the repository root (`cd ..`) and follow the configuration and launch steps below.

### Step 1: Initialize Supabase Database

1. Open your Supabase project's **SQL Editor**.
2. Execute the full script in [`supabase_setup_complete.sql`](supabase_setup_complete.sql).
   - Enables `uuid-ossp`, `pgcrypto`, and `vector` (`pgvector`) extensions.
   - Creates core tables (`profiles`, `users`, `heart_rate_readings`, `chat_sessions`, `chat_messages`, `chatbot`, `clinical_documents`, `clinical_chunks`, `knowledge_chunks`, `health_reports`, `audit_logs`, and supporting pharmacy tables) plus the `sensor_readings` view.
   - Registers auth triggers (`handle_new_user`, `handle_new_auth_user`), vector RPCs (`match_clinical_chunks`, `match_knowledge_chunks`), username lookup (`get_email_by_username`), RLS policies (`auth.uid() = user_id`), and the private `health-reports` storage bucket.

### Step 2: Configure Environment Variables

Copy `.env.example` to `.env` in the repository root and fill in your Supabase and Ollama settings:

```env
SUPABASE_URL=https://your-project.supabase.co
SUPABASE_ANON_KEY=your-supabase-publishable-or-anon-key
SUPABASE_SERVICE_ROLE_KEY=your-supabase-service-role-key
SUPABASE_DATABASE_URL=postgresql://postgres:your-password@db.your-project.supabase.co:5432/postgres
SUPABASE_JWT_SECRET=your-supabase-jwt-secret

OLLAMA_BASE_URL=http://127.0.0.1:11434
OLLAMA_CHAT_MODEL=qwen2.5-coder:14b
OLLAMA_EMBEDDING_MODEL=nomic-embed-text
EMBEDDING_DIMENSION=768
CHUNK_SIZE=800
CHUNK_OVERLAP=150
RETRIEVAL_LIMIT=5
RETRIEVAL_THRESHOLD=0.30

BACKEND_URL=http://127.0.0.1:8000
HOST=0.0.0.0
PORT=8000
DEBUG=false

RESTING_HR_MIN=60
RESTING_HR_MAX=100
VALID_HR_MIN=30
VALID_HR_MAX=240
```

Also verify `flutter_application_pharmacy/lib/config/app_config.dart` matches your Supabase URL/publishable key and backend URL (or override `BACKEND_URL` at launch via `--dart-define`).

### Step 3: Pull Local Ollama Models

```powershell
ollama pull qwen2.5-coder:14b
ollama pull nomic-embed-text
```

Verify Ollama is running at `http://127.0.0.1:11434` (`ollama list`).

### Step 4: Install Dependencies & Start the FastAPI Backend

Using PowerShell from the repository root:

```powershell
cd c:\Users\Admin\Med_Way
.\.venv\Scripts\python.exe -m pip install -r backend\requirements.txt matplotlib
.\.venv\Scripts\python.exe -m uvicorn backend.main:app --host 0.0.0.0 --port 8000 --reload
```

> **Note:** `matplotlib` is used by `backend/services/report_service.py` to render the 3-panel clinical heart-rate charts embedded in generated PDFs; ensure it is installed in your active Python environment alongside `backend/requirements.txt`.

- Interactive Swagger API Docs: `http://127.0.0.1:8000/docs`
- Standalone Embedded Chatbot Page: `http://127.0.0.1:8000/chatbot`

### Step 5: Launch the Flutter Web App (Chrome)

In a second PowerShell terminal:

```powershell
cd c:\Users\Admin\Med_Way\flutter_application_pharmacy
flutter pub get
flutter run -d chrome --dart-define=BACKEND_URL=http://127.0.0.1:8000
```

Sign in with your Supabase account (email or username), or click **Explore in Demo / Preview Mode** on the Sign In screen to evaluate the live dashboard, simulator, AI assistant, 3-panel PDF reports, and profile screens immediately (Demo Mode and active tab persist across reloads via `SessionPrefs`).

---

## 10. Backend REST API Reference

All routers are mounted under `/api` in `backend/main.py` (while `/`, `/chatbot`, and `/chat-ui` serve `backend/templates/chatbot.html`).

| Router | Method & Endpoint | Description |
| :--- | :--- | :--- |
| **Health** | `GET /api/health` | Service health and configuration readiness check |
| **USB Sensor** | `GET /api/usb-sensor/ports` | Enumerate laptop USB/COM serial ports (prioritizing Arduino/USB-CDC adapters) |
| **USB Sensor** | `POST /api/usb-sensor/connect` | Open a serial port at `9600`, `57600`, or `115200` baud and start reading BPM lines |
| **USB Sensor** | `POST /api/usb-sensor/disconnect` | Close the active USB serial connection |
| **USB Sensor** | `GET /api/usb-sensor/status` | Poll connection state and sequence-indexed BPM readings (`since_seq`) |
| **Heart Rate** | `POST /api/heart-rate/batch` | Batch-ingest buffered heart-rate readings into Supabase |
| **Heart Rate** | `POST /api/heart-rate/analyze` | Compute deterministic average, median, min, max, resting HR estimate, and episodes |
| **AI Chat** | `POST /api/chat` | Run personalized RAG + telemetry analytics + optional inline PDF report generation |
| **AI Chat** | `GET /api/chat/sessions` | List saved consultation sessions for the authenticated user |
| **AI Chat** | `POST /api/chat/sessions` | Create a new consultation session |
| **AI Chat** | `GET /api/chat/sessions/{session_id}/messages` | Retrieve chronological message history (alias: `GET /api/chat/sessions/{session_id}`) |
| **AI Chat** | `DELETE /api/chat/sessions/{session_id}` | Delete a consultation session and its messages |
| **Documents** | `POST /api/documents/upload` | Upload PDF/TXT/DOCX, chunk text, generate 768-dim embeddings, store in `clinical_chunks` |
| **Documents** | `GET /api/documents` | List all clinical documents uploaded by the user |
| **Documents** | `GET /api/documents/{document_id}` | Fetch metadata and processing status for a document |
| **Documents** | `DELETE /api/documents/{document_id}` | Delete a document and cascade-remove its vector chunks |
| **Reports** | `POST /api/reports/generate` | Compile anonymized 3-panel clinical PDF, cache locally, upload to Supabase Storage, save metadata |
| **Reports** | `GET /api/reports` | List generated clinical reports with signed or fallback download URLs |
| **Reports** | `GET /api/reports/{report_id}` | Retrieve structured report sections, metrics, and download URL |
| **Reports** | `DELETE /api/reports/{report_id}` | Delete a report record and metadata |
| **Reports** | `GET /api/reports/{report_id}/download` | Stream/download the PDF from local cache (or compile on demand) |
| **Knowledge** | `POST /api/knowledge/ingest` | Ingest clinical guideline chunks into `knowledge_chunks` |
| **Knowledge** | `POST /api/knowledge/search` | Run cosine similarity search against `knowledge_chunks` |

---

## 11. Database Schema & Security Model

### Core Tables, Views & RPCs (`supabase_setup_complete.sql`)

- `public.profiles` & `public.users` — Patient display name, unique username, email, date of birth, sex/gender, and latest sensor/heart-rate metadata, auto-synced via `auth.users` insert triggers (`get_email_by_username` RPC enables username login).
- `public.heart_rate_readings` (& `public.sensor_readings` view) — Timestamped BPM measurements (`30–240` check constraint), `source`, `device_id`, `measurement_session_id`, `quality_status` (`valid`, `noisy`, `suspect`, `invalid`), and deduplication index.
- `public.chat_sessions`, `public.chat_messages`, & `public.chatbot` — Multi-turn consultation threads with role, message content, SQL query trace, and retrieved citation metadata.
- `public.clinical_documents` & `public.clinical_chunks` — User-uploaded medical files and HNSW-indexed `vector(768)` embeddings queried via `match_clinical_chunks(query_embedding, p_user_id, match_threshold, match_count)`.
- `public.knowledge_chunks` — Foundational cardiology guidelines queried via `match_knowledge_chunks(query_embedding, match_threshold, match_count)`.
- `public.health_reports` — Structured report JSON, daily min/max summaries, `is_demo` flag, and storage path references to private PDFs in `health-reports`.
- `public.audit_logs` — Action audit trail (`generate_report`, `delete_report`, `personalized_chat_consultation`, etc.).

### Security Controls

- **Row Level Security (RLS)**: Every patient table restricts access strictly to the authenticated owner (`auth.uid() = user_id`).
- **SQL AST Security Validator (`backend/security/sql_validator.py`)**: Parses LLM-planned SQL with `sqlparse`, permitting only read-only `SELECT` statements over approved tables with enforced user scoping, while blocking DDL/DML (`INSERT`, `UPDATE`, `DELETE`, `DROP`, `ALTER`), multi-statement payloads, and system schemas.
- **Anonymized Clinical PDFs & Private Storage**: Generated PDF reports omit personal user IDs and internal database details, are uploaded to the private `health-reports` bucket, and are issued short-lived signed URLs (2 hours) with authenticated fallback download support.

---

## 12. Testing & Verification

### Backend Unit & Security Tests (`pytest`)

```powershell
cd c:\Users\Admin\Med_Way
.\.venv\Scripts\python.exe -m pytest backend\tests\ -v
```

Test suite coverage:
- `test_sql_validator.py` — AST read-only enforcement and SQL injection defense
- `test_analytics_service.py` — Deterministic heart-rate metrics, resting BPM estimation, and episode detection
- `test_rag_pipeline.py` & `test_personalized_rag.py` — Context retrieval, citation grounding, and strict user scoping
- `test_report_service.py` — ReportLab + Matplotlib clinical PDF compilation
- `test_api_endpoints.py` — FastAPI endpoint contracts

### Flutter Static Analysis, Unit Tests & Web Build

```powershell
cd c:\Users\Admin\Med_Way\flutter_application_pharmacy
flutter analyze
flutter test test\widget_test.dart test\bpm_decoder_test.dart test\heart_rate_buffer_test.dart
flutter build web
```

---

## 13. Production Deployment & Troubleshooting

### Production Backend Hosting (Docker / Cloud Run / Railway / ECS)

```dockerfile
FROM python:3.11-slim
WORKDIR /app
COPY backend/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt matplotlib
COPY backend/ ./backend/
CMD ["uvicorn", "backend.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

Build the static Flutter Web bundle (`flutter build web --dart-define=BACKEND_URL=https://your-api-domain`) and host `flutter_application_pharmacy/build/web` behind any static host or CDN.

### Common Laptop & Hardware Troubleshooting

- **No USB serial ports appear in the selector**: Confirm the Arduino Nano 33 BLE is connected using a **data-capable** USB cable (not charge-only), close Arduino Serial Monitor/Plotter so it releases the COM port lock, and click **Refresh** in the USB port dialog. Or toggle **Simulator** in the Dashboard header.
- **Sensor prints `No Heartbeat Detected!` continuously**: Verify the DFRobot SEN0203 is powered from **3.3V** (not 5V), signal `S` is wired to `A0`, and place your fingertip gently without excessive pressure. You can set `#define DEBUG_WAVEFORM 1` temporarily in `medway_heart_rate.ino` to inspect the live PPG signal in Arduino Serial Plotter.
- **AI Assistant replies in Offline Mode or times out**: Confirm the FastAPI server is running (`GET http://127.0.0.1:8000/api/health`), Ollama is active (`ollama list`), and `AppConfig.backendUrl` / `--dart-define=BACKEND_URL` points to the backend. The first Ollama load of `qwen2.5-coder:14b` may take longer before `keep_alive: "15m"` warms it up.
- **PDF charts missing or report generation fails**: Ensure `matplotlib` and `scipy` are installed in the active Python virtual environment (`pip install matplotlib scipy`).
- **Document upload fails with embedding dimension mismatch**: Verify `EMBEDDING_DIMENSION=768` in `.env` matches `nomic-embed-text` and the `vector(768)` columns created by `supabase_setup_complete.sql`.
