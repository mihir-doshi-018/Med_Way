# AI-Powered Continuous Healthcare Monitoring Platform
## Production Deployment & Operational Runbook

This platform integrates real-time photoplethysmography (PPG) heart-rate telemetry from an **Arduino Nano BLE** running a DFRobot sensor with a **Flutter frontend**, **Supabase PostgreSQL database** (with Row Level Security and `pgvector`), an **AST-validated RAG AI clinical assistant**, and a **ReportLab clinical PDF generation engine**.

---

## 1. System Architecture

```mermaid
flowchart TD
    subgraph Hardware ["Hardware & Firmware"]
        Sensor["DFRobot PPG Sensor"] --> Arduino["Arduino Nano BLE (NanoHRM)"]
    end

    subgraph FlutterApp ["Flutter Application"]
        BLE["BLE Service (0x180D / 0x2A37)"]
        Decoder["BpmDecoder (30-240 Range Check)"]
        Buffer["Local Buffer & Sync Queue"]
        UI["Health Dashboard (fl_chart)"]
        ChatUI["Cardio AI Assistant Screen"]
        ReportsUI["Reports Center"]

        Arduino -->|BLE Notification| BLE
        BLE --> Decoder
        Decoder --> UI
        Decoder --> Buffer
    end

    subgraph Backend ["Python FastAPI AI Service"]
        API["FastAPI Endpoints"]
        SQLVal["SQL AST Security Validator"]
        Analytics["Deterministic Analytics Engine"]
        RAG["RAG Pipeline (Intent + pgvector)"]
        ReportGen["ReportLab PDF Generator"]

        API --> SQLVal
        API --> Analytics
        API --> RAG
        API --> ReportGen
    end

    subgraph SupabaseDB ["Supabase Cloud"]
        Auth["Supabase Auth"]
        Profiles["public.profiles (RLS)"]
        Readings["public.heart_rate_readings (RLS)"]
        Chat["public.chat_sessions & messages (RLS)"]
        Knowledge["public.knowledge_chunks (pgvector)"]
        Storage["Storage: health-reports (Private)"]
    end

    Buffer -->|Batched Sync (JWT)| Readings
    ChatUI -->|Authenticated Query| API
    ReportsUI -->|Generate PDF Request| API
    RAG -->|Semantic Cosine Search| Knowledge
    RAG -->|Safe Parameterized Queries| Readings
    ReportGen -->|Upload PDF| Storage
    Storage -->|Signed Download URL| ReportsUI
```

---

## 2. Supabase Database Deployment

### Step 2.1: Create Project & Enable Extensions
1. Log in to [Supabase Dashboard](https://supabase.com).
2. Create a new project.
3. Open the **SQL Editor** in the Supabase Dashboard.

### Step 2.2: Apply Migrations
Execute the contents of `supabase/migrations/20261104000001_initial_schema.sql`:
- Enables `uuid-ossp`, `pgcrypto`, and `vector` extensions.
- Creates tables: `profiles`, `heart_rate_readings`, `chat_sessions`, `chat_messages`, `health_reports`, `knowledge_chunks`, and `audit_logs`.
- Enables **Row Level Security (RLS)** on all tables with strict `auth.uid() = user_id` policies.
- Creates the vector similarity search function `match_knowledge_chunks(query_embedding, match_threshold, match_count)`.
- Configures the private storage bucket `health-reports` with restricted read/write policies.
- Establishes the automatic user registration trigger `on_auth_user_created`.

### Step 2.3: Seed Knowledge Base
Execute `supabase/seed.sql` in the SQL Editor to seed foundational clinical guidelines and reference ranges into `knowledge_chunks`.

---

## 3. Python FastAPI Backend Setup & Deployment

### Step 3.1: Environment Setup
```bash
# 1. Navigate to project root
cd Final_Medway-main

# 2. Copy environment template
cp .env.example .env

# 3. Configure .env with your Supabase and LLM API keys:
# SUPABASE_URL=https://[YOUR_PROJECT].supabase.co
# SUPABASE_SERVICE_ROLE_KEY=eyJ...
# LLM_API_KEY=AIzaSy...
# EMBEDDING_API_KEY=AIzaSy...
```

### Step 3.2: Run Automated Test Suite
```bash
python -m pytest backend/tests/ -v
```
All 21 unit tests will verify SQL validation, injection defense, clinical analytics calculation, ReportLab PDF compilation, and FastAPI endpoints.

### Step 3.3: Launch Backend Locally
```bash
uvicorn backend.main:app --host 0.0.0.0 --port 8000 --reload
```
Interactive API documentation is accessible at: `http://localhost:8000/docs`.

### Step 3.4: Production Hosting
Deploy via Docker, Railway, AWS ECS, or Google Cloud Run:
```dockerfile
FROM python:3.11-slim
WORKDIR /app
COPY backend/requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY backend/ ./backend/
CMD ["uvicorn", "backend.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

---

## 4. Flutter Application Setup

### Step 4.1: Configure Connection
Update `flutter_application_pharmacy/lib/config/app_config.dart` or pass compile-time flags:
```bash
flutter run \
  --dart-define=SUPABASE_URL=https://[YOUR_PROJECT].supabase.co \
  --dart-define=SUPABASE_ANON_KEY=[YOUR_PUBLIC_ANON_KEY] \
  --dart-define=BACKEND_URL=http://[YOUR_BACKEND_IP]:8000
```

### Step 4.2: Run Unit Tests
```bash
cd flutter_application_pharmacy
flutter test test/bpm_decoder_test.dart test/heart_rate_buffer_test.dart
```

### Step 4.3: Run Mobile Application
```bash
flutter run
```

---

## 5. Hardware Sensor Operation (NanoHRM)

1. **Powering Sensor**: Power the Arduino Nano BLE via USB or 3.3V battery.
2. **Device Discovery**: The application automatically checks for Bluetooth permissions, turns on BLE scanning, and filters for:
   - Device Name containing `nanohrm`
   - GATT Service UUID `0x180D` (Standard Heart Rate Service)
3. **Data Acquisition**: Subscribes to notifications on characteristic `0x2A37` (Heart Rate Measurement).
4. **Clinical Range Enforcement**: `BpmDecoder` filters out invalid motion noise (<30 BPM or >240 BPM) and preserves raw timestamps.
5. **Offline Buffering**: When disconnected from the internet, measurements are queued safely in local storage and synced automatically once connection is re-established.
6. **Sensor Simulator**: For testing without hardware, select **Enable Sensor Simulator** from the top right menu on the dashboard.

