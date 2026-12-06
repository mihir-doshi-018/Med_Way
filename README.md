# MedWay — Continuous Cardiac Monitoring & Clinical AI Platform

MedWay is an integrated healthcare telemetry and clinical decision-support platform designed for laptop-based web execution. It combines real-time photoplethysmography (PPG) heart-rate acquisition over laptop USB serial ports, a Flutter Web patient workspace, a Python FastAPI AI backend powered by local Ollama models, Supabase PostgreSQL with Row Level Security (RLS) and `pgvector`, and ReportLab physician-ready PDF report generation.

---

## Table of Contents

1. [Overview & Key Capabilities](#1-overview--key-capabilities)
2. [System Architecture](#2-system-architecture)
3. [Tech Stack](#3-tech-stack)
4. [Repository Structure](#4-repository-structure)
5. [Laptop Setup & Quickstart](#5-laptop-setup--quickstart)
6. [Hardware & USB Serial PPG Telemetry](#6-hardware--usb-serial-ppg-telemetry)
7. [Backend REST API Reference](#7-backend-rest-api-reference)
8. [Database Schema & Security Model](#8-database-schema--security-model)
9. [Testing & Verification](#9-testing--verification)
10. [Production Deployment & Troubleshooting](#10-production-deployment--troubleshooting)

---

## 1. Overview & Key Capabilities

- **Real-Time Laptop USB PPG Telemetry**: Connects directly to an Arduino Nano BLE / DFRobot PPG sensor via laptop COM/USB serial ports (`9600`, `57600`, or `115200` baud) through the FastAPI `UsbSerialService`, with a built-in hardware simulator (`useMockAdapter`) for testing without physical hardware.
- **Clinical Signal Filtering & Batch Averaging**: Enforces physiological range validation (`30-240 BPM` in `BpmDecoder`, `40-200 BPM` clean window with `35 BPM` single-jump spike suppression in `HeartRateSensorService`), accumulating 30 clean readings before committing averaged records to Supabase (`heart_rate_readings`) with offline local buffering (`HeartRateBufferService`).
- **Personalized Clinical RAG Assistant**: Combines intent-routed deterministic analytics, AST-validated SQL telemetry queries (`backend/security/sql_validator.py`), and `pgvector` semantic search over user-uploaded PDF/TXT/DOCX medical records (`clinical_documents` / `clinical_chunks`) plus clinical reference guidelines (`knowledge_chunks`).
- **Local Privacy-First AI Execution**: Uses local Ollama (`qwen2.5-coder:14b` for clinical synthesis and `nomic-embed-text:latest` for 768-dimensional embeddings) by default, with optional cloud LLM configuration via environment variables.
- **Physician-Ready Clinical PDF Reports**: Generates structured multi-section clinical summaries and downloadable PDF reports via ReportLab (`backend/services/report_service.py`), uploaded to private Supabase Storage (`health-reports`) with signed download links.
- **Unified Laptop Web UI**: Built in Flutter Web using an editorial pure-white (`#FFFFFF`), warm cream (`#F5F5F0`), deep ink (`#1C1917`), and amber (`#D97706`) design system (`Outfit`, `Manrope`, and `JetBrains Mono`) with a fixed top header (`MedWayMainHeader`), a centered text-only navigation pill (`CustomBottomNavBar`), full-height AI consultation workspace, and flat, gradient-free cards.

---

## 2. System Architecture

```mermaid
flowchart TD
    subgraph Hardware ["Hardware & USB Serial"]
        PPG["DFRobot PPG Sensor"] --> Nano["Arduino Nano BLE"]
        Nano -->|USB Serial COM Port| UsbSvc["UsbSerialService (pyserial)"]
    end

    subgraph Frontend ["Flutter Web Laptop Application"]
        Auth["AuthGate & Split Auth Screens"]
        Dash["HealthDashboardScreen (fl_chart)"]
        Chat["AiChatScreen & Embedded /chatbot"]
        Docs["ClinicalDocumentsScreen"]
        Reports["EnhancedReportsScreen"]
        Profile["SupabaseProfileScreen"]
        SensorSvc["HeartRateSensorService + HeartRateBufferService"]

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
        Analytics["AnalyticsService"]
        RAG["RagService + EmbeddingService"]
        LLM["LlmService (Ollama)"]
        PDF["ReportService (ReportLab)"]

        ChatAPI --> SQLVal
        ChatAPI --> Analytics
        ChatAPI --> RAG
        RAG --> LLM
        ReportsAPI --> Analytics
        ReportsAPI --> PDF
    end

    subgraph Supabase ["Supabase Cloud"]
        SupaAuth["Supabase Auth (JWT)"]
        Tables["PostgreSQL + RLS (profiles, heart_rate_readings, chat_sessions, chat_messages)"]
        Vec["pgvector (clinical_chunks, knowledge_chunks)"]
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
| **Frontend (Laptop Web)** | Flutter `3.41.2` / Dart `3.11.0` | Responsive laptop web client (`Material 3`, `provider`, `fl_chart`, `flutter_markdown`, `file_picker`, `supabase_flutter`, `intl`) |
| **Typography** | `Outfit`, `Manrope`, `JetBrains Mono` | Bundled local static `.ttf` assets under `flutter_application_pharmacy/assets/fonts/` |
| **Backend API** | Python + FastAPI + Uvicorn | REST API, USB serial polling bridge, RAG pipeline, AST SQL guard, ReportLab PDF compiler |
| **Local LLM & Embeddings** | Ollama (`qwen2.5-coder:14b`, `nomic-embed-text:latest`) | Clinical chat synthesis, query planning, and 768-dim document chunk embeddings |
| **Database & Auth** | Supabase PostgreSQL + Auth + `pgvector` + Storage | User authentication, RLS-isolated tables, cosine vector search, and private PDF storage |
| **USB Hardware Bridge** | `pyserial` (`UsbSerialService`) | Cross-platform serial port enumeration and background BPM stream parsing |
| **Testing** | `pytest`, `flutter test`, `flutter analyze` | Unit tests for SQL validation, RAG, analytics, ReportLab PDFs, BPM decoding, and UI smoke checks |

---

## 4. Repository Structure

```text
Med_Way/
├── .env.example                            # Backend environment configuration template
├── pytest.ini                              # Pytest configuration
├── README.md                               # Comprehensive project & deployment documentation
├── supabase_setup_complete.sql             # Complete SQL schema, RLS policies, pgvector RPCs, and storage setup
│
├── backend/
│   ├── main.py                             # FastAPI entry point, CORS, router mounting, /chatbot route
│   ├── config.py                           # Pydantic Settings loaded from environment / .env
│   ├── requirements.txt                    # Python backend dependencies
│   ├── api/
│   │   ├── chat.py                         # /api/chat and /api/chat/sessions endpoints
│   │   ├── documents.py                    # /api/documents upload, list, detail, delete
│   │   ├── health.py                       # /api/health readiness check
│   │   ├── heart_rate.py                   # /api/heart-rate/batch and /api/heart-rate/analyze
│   │   ├── knowledge.py                    # /api/knowledge/ingest and /api/knowledge/search
│   │   ├── reports.py                      # /api/reports generate, list, detail, delete, download
│   │   └── usb_sensor.py                   # /api/usb-sensor/ports, connect, disconnect, status
│   ├── models/                             # Pydantic request/response schemas
│   ├── security/
│   │   ├── authentication.py               # JWT verification helpers
│   │   ├── authorization.py                # User ownership checks
│   │   └── sql_validator.py                # AST-based read-only SQL validator
│   ├── services/
│   │   ├── analytics_service.py            # Deterministic heart-rate metrics
│   │   ├── clinical_knowledge.py           # Reference clinical guidelines helpers
│   │   ├── document_service.py             # Text extraction, chunking, embedding ingestion
│   │   ├── embedding_service.py            # 768-dim vector generation (Ollama / fallback)
│   │   ├── llm_service.py                  # Ollama / cloud LLM client
│   │   ├── rag_service.py                  # Intent routing, telemetry SQL + vector RAG
│   │   ├── report_service.py               # ReportLab PDF compilation & Supabase upload
│   │   ├── supabase_service.py             # Backend Supabase admin client wrapper
│   │   └── usb_serial_service.py           # pyserial COM port manager & BPM line parser
│   ├── templates/
│   │   └── chatbot.html                    # Standalone embedded web AI chatbot UI
│   └── tests/                              # Backend pytest suite
│
└── flutter_application_pharmacy/
    ├── pubspec.yaml                        # Flutter dependencies & bundled font/asset declarations
    ├── web/index.html                      # Web shell with Outfit, Manrope & JetBrains Mono
    ├── lib/
    │   ├── main.dart                       # App entry, Supabase initialization, AuthGate
    │   ├── main_screen.dart                # Fixed MedWayMainHeader + IndexedStack tab shell
    │   ├── config/app_config.dart          # Supabase URL/keys, backendUrl, BPM thresholds
    │   ├── theme/app_theme.dart            # AppColors, AppCurves, AppTypography, AppTheme.lightTheme
    │   ├── widgets/
    │   │   ├── custom_bottom_nav_bar.dart  # Centered top-bar text-only pill nav with sliding dark blob
    │   │   └── medway_ui.dart              # Shared brand mark, fixed header, PageHeader, BentoStatCard, HoverCard, PillButton, AuthSplitShell
    │   ├── screens/
    │   │   ├── auth/                       # Split-screen Sign In, Sign Up, Forgot Password
    │   │   ├── dashboard/                  # HealthDashboardScreen (bento KPIs, fl_chart, USB dialog, recent log)
    │   │   ├── chat/                       # AiChatScreen (2-column workspace + conditional web iframe)
    │   │   ├── documents/                  # ClinicalDocumentsScreen (upload & vector indexing status)
    │   │   ├── reports/                    # EnhancedReportsScreen & ReportDetailScreen
    │   │   └── profile/                    # SupabaseProfileScreen
    │   └── services/
    │       ├── backend_api_service.dart    # FastAPI HTTP client with offline chat fallback
    │       ├── supabase_service.dart       # Supabase Auth, profile & telemetry queries
    │       └── sensor/                     # BpmDecoder, HeartRateAdapter, HeartRateBufferService, HeartRateSensorService
    └── test/
        ├── widget_test.dart                # AuthGate & SignIn UI smoke test
        ├── bpm_decoder_test.dart           # BPM range & BLE packet decoding tests
        └── heart_rate_buffer_test.dart     # Offline sync buffer tests
```

---

## 5. Laptop Setup & Quickstart

### Prerequisites

- **Python 3.11+** (the project includes a local `.venv` on Windows)
- **Flutter SDK 3.7+ / 3.41+** with Chrome enabled for web execution (`flutter devices`)
- **Ollama** installed locally if running on-device LLM and embeddings
- **Supabase Project** (cloud URL, anon/publishable key, service role key, and JWT secret)

### Step 1: Initialize Supabase Database

1. Open your Supabase project's **SQL Editor**.
2. Execute the contents of `supabase_setup_complete.sql`.
   - Creates `profiles`, `heart_rate_readings`, `chat_sessions`, `chat_messages`, `clinical_documents`, `clinical_chunks`, `health_reports`, `knowledge_chunks`, and supporting tables.
   - Enables `uuid-ossp`, `pgcrypto`, and `vector` (`pgvector`) extensions.
   - Enables Row Level Security (`auth.uid() = user_id`) and creates the private `health-reports` storage bucket.

### Step 2: Configure Environment Variables

Copy `.env.example` to `.env` in the repository root (`c:\Users\Admin\Med_Way\.env`) and populate your credentials:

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

BACKEND_URL=http://127.0.0.1:8000
HOST=0.0.0.0
PORT=8000
DEBUG=false
```

Also verify `flutter_application_pharmacy/lib/config/app_config.dart` matches your Supabase URL/key and backend URL (or override `BACKEND_URL` via `--dart-define`).

### Step 3: Pull Local Ollama Models

```powershell
ollama pull qwen2.5-coder:14b
ollama pull nomic-embed-text
```

Make sure the Ollama service is running (`http://127.0.0.1:11434`).

### Step 4: Start the Python FastAPI Backend

Using the workspace virtual environment in PowerShell:

```powershell
cd c:\Users\Admin\Med_Way
.\.venv\Scripts\python.exe -m pip install -r backend\requirements.txt
.\.venv\Scripts\python.exe -m uvicorn backend.main:app --host 0.0.0.0 --port 8000 --reload
```

- Interactive Swagger documentation: `http://127.0.0.1:8000/docs`
- Standalone embedded chatbot web page: `http://127.0.0.1:8000/chatbot`

### Step 5: Launch the Flutter Web App on Laptop (Chrome)

In a second terminal:

```powershell
cd c:\Users\Admin\Med_Way\flutter_application_pharmacy
flutter pub get
flutter run -d chrome --dart-define=BACKEND_URL=http://127.0.0.1:8000
```

You can sign in with a Supabase user account or click **Explore in Demo / Preview Mode** on the Sign In screen to inspect the full dashboard, simulator, AI assistant, reports, and profile workflow immediately.

---

## 6. Hardware & USB Serial PPG Telemetry

MedWay reads real-time heart-rate frames from an Arduino Nano BLE + DFRobot PPG sensor plugged into a laptop USB port:

1. **Port Discovery**: Click **Select USB** in the top bar (or tap the live standby card) to trigger `GET /api/usb-sensor/ports`.
2. **Baud Rate Selection**: Choose `9600`, `57600`, or `115200` bps (default `115200`) and connect (`POST /api/usb-sensor/connect`).
3. **Line Parsing**: `UsbSerialService.parse_bpm_line()` extracts BPM integers from serial lines (e.g., `BPM: 74` or raw numeric strings) and emits sequence-indexed readings polled via `GET /api/usb-sensor/status`.
4. **Noise Filtering & 30-Sample Averaging**:
   - `BpmDecoder` enforces the valid physiological bounds (`30-240 BPM`).
   - `HeartRateSensorService` accepts clean beats in `40-200 BPM` and suppresses single-sample motion spikes exceeding `35 BPM` from the rolling baseline.
   - Once **30 clean samples** are collected, the averaged reading is queued in `HeartRateBufferService` and synced to Supabase (`heart_rate_readings`).
5. **USB Simulator Mode**: Toggle **Simulator** in the Dashboard top bar to generate realistic live telemetry without physical hardware attached.

---

## 7. Backend REST API Reference

All routers are mounted under `/api` in `backend/main.py` (with `/chatbot`, `/chat-ui`, and `/` serving `backend/templates/chatbot.html`).

| Router | Method & Endpoint | Description |
| :--- | :--- | :--- |
| **Health** | `GET /api/health` | Service health and configuration readiness check |
| **USB Sensor** | `GET /api/usb-sensor/ports` | Enumerate available laptop USB / COM serial ports |
| **USB Sensor** | `POST /api/usb-sensor/connect` | Open a serial port at the requested baud rate |
| **USB Sensor** | `POST /api/usb-sensor/disconnect` | Close the active serial port connection |
| **USB Sensor** | `GET /api/usb-sensor/status` | Poll latest sequence-indexed BPM readings and connection state |
| **Heart Rate** | `POST /api/heart-rate/batch` | Batch ingest buffered heart-rate readings into Supabase |
| **Heart Rate** | `POST /api/heart-rate/analyze` | Compute deterministic average, min, max, resting estimate, and rhythm summary |
| **AI Chat** | `POST /api/chat` | Run intent-routed RAG + telemetry SQL query and store conversation turn |
| **AI Chat** | `GET /api/chat/sessions` | List saved consultation sessions for the authenticated user |
| **AI Chat** | `POST /api/chat/sessions` | Create a new consultation session |
| **AI Chat** | `GET /api/chat/sessions/{session_id}/messages` | Retrieve message history for a session (alias: `/api/chat/sessions/{session_id}`) |
| **AI Chat** | `DELETE /api/chat/sessions/{session_id}` | Delete a consultation session |
| **Documents** | `POST /api/documents/upload` | Upload PDF/TXT/DOCX, chunk text, generate 768-dim embeddings, store in `clinical_chunks` |
| **Documents** | `GET /api/documents` | List all clinical documents uploaded by the user |
| **Documents** | `GET /api/documents/{document_id}` | Fetch metadata and processing status for a document |
| **Documents** | `DELETE /api/documents/{document_id}` | Remove document and its associated vector chunks |
| **Reports** | `POST /api/reports/generate` | Synthesize telemetry + clinical records into a ReportLab PDF and store in Supabase |
| **Reports** | `GET /api/reports` | List generated clinical reports for the user |
| **Reports** | `GET /api/reports/{report_id}` | Retrieve structured report content and signed download URL |
| **Reports** | `DELETE /api/reports/{report_id}` | Delete a report record and its storage object |
| **Reports** | `GET /api/reports/{report_id}/download` | Download or stream the generated PDF report |
| **Knowledge** | `POST /api/knowledge/ingest` | Ingest clinical guideline chunks into `knowledge_chunks` |
| **Knowledge** | `POST /api/knowledge/search` | Perform cosine similarity search against `knowledge_chunks` |

---

## 8. Database Schema & Security Model

### Core Tables (`supabase_setup_complete.sql`)

- `public.profiles` — Patient display name, username, date of birth, and biological sex.
- `public.heart_rate_readings` — Timestamped BPM measurements, session ID, quality status, and `is_demo` flag.
- `public.chat_sessions` & `public.chat_messages` — Multi-turn consultation threads with retrieved source metadata.
- `public.clinical_documents` & `public.clinical_chunks` — User-uploaded medical files and 768-dimensional `pgvector` embeddings.
- `public.knowledge_chunks` — Foundational cardiology guidelines indexed for semantic retrieval.
- `public.health_reports` — Generated structured clinical summaries and references to PDFs in the private `health-reports` bucket.

### Security Controls

- **Row Level Security (RLS)**: Every patient table restricts access strictly to `auth.uid() = user_id`.
- **SQL AST Security Validator (`backend/security/sql_validator.py`)**: Inspects LLM-planned SQL queries using `sqlparse` AST analysis, allowing only read-only `SELECT` statements scoped to approved tables and injecting strict user isolation, rejecting DDL/DML (`INSERT`, `UPDATE`, `DELETE`, `DROP`, `ALTER`), multi-statement payloads, and system table access.
- **Private Report Storage**: PDFs are stored in the private `health-reports` bucket and accessed through short-lived signed URLs.

---

## 9. Testing & Verification

### Backend Unit & Security Tests (`pytest`)

```powershell
cd c:\Users\Admin\Med_Way
.\.venv\Scripts\python.exe -m pytest backend\tests\ -v
```

Covers:
- `test_sql_validator.py` — AST read-only enforcement and SQL injection defense
- `test_analytics_service.py` — Deterministic heart-rate aggregation and resting BPM estimation
- `test_rag_pipeline.py` & `test_personalized_rag.py` — Context retrieval, citation grounding, and user scoping
- `test_report_service.py` — ReportLab PDF compilation
- `test_api_endpoints.py` — FastAPI endpoint contracts

### Flutter Static Analysis, Tests & Web Build

```powershell
cd c:\Users\Admin\Med_Way\flutter_application_pharmacy
flutter analyze
flutter test test\widget_test.dart test\bpm_decoder_test.dart test\heart_rate_buffer_test.dart
flutter build web
```

---

## 10. Production Deployment & Troubleshooting

### Production Backend Hosting (Docker / Cloud Run / Railway / ECS)

```dockerfile
FROM python:3.11-slim
WORKDIR /app
COPY backend/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY backend/ ./backend/
CMD ["uvicorn", "backend.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

Build the static Flutter Web bundle (`flutter build web`) and serve `flutter_application_pharmacy/build/web` behind any static host or CDN pointed at your deployed FastAPI backend (`--dart-define=BACKEND_URL=https://your-api-domain`).

### Common Laptop Issues

- **No USB serial ports appear in the selector**: Ensure the Arduino Nano BLE is connected via a data-capable USB cable, close Arduino Serial Monitor if it holds an exclusive lock on the COM port, and click **Refresh** in the port modal. Alternatively, enable **Simulator** in the top bar.
- **AI Assistant replies with Offline Assistant Mode**: Confirm the FastAPI server is listening on `http://127.0.0.1:8000` (`GET /api/health`) and `AppConfig.backendUrl` / `--dart-define=BACKEND_URL` points to it.
- **Local RAG returns empty citations or slow responses**: Ensure Ollama is running (`ollama list`) and both `qwen2.5-coder:14b` and `nomic-embed-text` are pulled locally.
- **Document upload fails on embedding dimension mismatch**: Confirm `EMBEDDING_DIMENSION=768` in `.env` matches `nomic-embed-text` and the `vector(768)` column definition in `supabase_setup_complete.sql`.
