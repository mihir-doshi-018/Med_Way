-- ==============================================================================
-- MedWay Healthcare Monitoring System - Final Supabase Setup & Seed Script
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- 1. Enable Required Extensions
-- ------------------------------------------------------------------------------
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pgcrypto";
CREATE EXTENSION IF NOT EXISTS "vector";

-- ------------------------------------------------------------------------------
-- 2. Core User & Profile Tables
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    username TEXT UNIQUE,
    full_name TEXT,
    date_of_birth DATE,
    sex TEXT CHECK (sex IN ('male', 'female', 'other', 'unspecified') OR sex IS NULL),
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL,
    updated_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS username TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS idx_profiles_username ON public.profiles (lower(username)) WHERE username IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.users (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    username TEXT UNIQUE,
    email TEXT,
    full_name TEXT,
    date_of_birth DATE,
    gender TEXT CHECK (gender IN ('male', 'female', 'other', 'unspecified') OR gender IS NULL),
    heart_rate INTEGER CHECK (heart_rate >= 30 AND heart_rate <= 240 OR heart_rate IS NULL),
    sensor_id TEXT,
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL,
    updated_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

ALTER TABLE public.users ADD COLUMN IF NOT EXISTS username TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS idx_users_username ON public.users (lower(username)) WHERE username IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_users_email ON public.users (email);
CREATE INDEX IF NOT EXISTS idx_users_sensor ON public.users (sensor_id);

-- Lookup email from username for username + password login
CREATE OR REPLACE FUNCTION public.get_email_by_username(p_username TEXT)
RETURNS TEXT
LANGUAGE sql
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT email
    FROM public.users
    WHERE lower(username) = lower(trim(p_username))
    LIMIT 1;
$$;

GRANT EXECUTE ON FUNCTION public.get_email_by_username(TEXT) TO anon, authenticated;

-- ------------------------------------------------------------------------------
-- 3. Automatic Triggers on User Registration via Supabase Auth
-- ------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger AS $$
DECLARE
    v_username TEXT;
BEGIN
    v_username := COALESCE(
        NULLIF(trim(new.raw_user_meta_data->>'username'), ''),
        split_part(new.email, '@', 1)
    );
    INSERT INTO public.profiles (id, username, full_name, created_at, updated_at)
    VALUES (
        new.id,
        v_username,
        COALESCE(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', v_username),
        timezone('utc'::text, now()),
        timezone('utc'::text, now())
    )
    ON CONFLICT (id) DO UPDATE SET
        username = COALESCE(EXCLUDED.username, public.profiles.username),
        full_name = COALESCE(NULLIF(EXCLUDED.full_name, ''), public.profiles.full_name),
        updated_at = timezone('utc'::text, now());
    RETURN new;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_user();

CREATE OR REPLACE FUNCTION public.handle_new_auth_user()
RETURNS trigger AS $$
DECLARE
    v_username TEXT;
BEGIN
    v_username := COALESCE(
        NULLIF(trim(new.raw_user_meta_data->>'username'), ''),
        split_part(new.email, '@', 1)
    );
    INSERT INTO public.users (id, username, email, full_name, created_at, updated_at)
    VALUES (
        new.id,
        v_username,
        new.email,
        COALESCE(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', v_username),
        timezone('utc'::text, now()),
        timezone('utc'::text, now())
    )
    ON CONFLICT (id) DO UPDATE SET
        username = COALESCE(EXCLUDED.username, public.users.username),
        email = EXCLUDED.email,
        full_name = COALESCE(NULLIF(EXCLUDED.full_name, ''), public.users.full_name),
        updated_at = timezone('utc'::text, now());
    RETURN new;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

DROP TRIGGER IF EXISTS on_auth_user_created_for_users ON auth.users;
CREATE TRIGGER on_auth_user_created_for_users
    AFTER INSERT ON auth.users
    FOR EACH ROW EXECUTE FUNCTION public.handle_new_auth_user();

-- ------------------------------------------------------------------------------
-- 4. Heart Rate Telemetry & Sensor Readings View (Safe Re-creation)
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.heart_rate_readings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    bpm INTEGER NOT NULL CHECK (bpm >= 30 AND bpm <= 240),
    recorded_at TIMESTAMPTZ NOT NULL,
    source TEXT DEFAULT 'ble_sensor',
    device_id TEXT,
    measurement_session_id UUID,
    quality_status TEXT DEFAULT 'valid' CHECK (quality_status IN ('valid', 'noisy', 'suspect', 'invalid')),
    metadata JSONB DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_hr_user_recorded ON public.heart_rate_readings (user_id, recorded_at DESC);
CREATE INDEX IF NOT EXISTS idx_hr_quality ON public.heart_rate_readings (quality_status);
CREATE UNIQUE INDEX IF NOT EXISTS idx_hr_dedup ON public.heart_rate_readings (user_id, recorded_at, COALESCE(device_id, 'nanohrm_default'));

-- Safely drop relation whether table or view to prevent ERROR 42809
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_views WHERE schemaname = 'public' AND viewname = 'sensor_readings') THEN
        DROP VIEW public.sensor_readings CASCADE;
    ELSIF EXISTS (SELECT 1 FROM pg_tables WHERE schemaname = 'public' AND tablename = 'sensor_readings') THEN
        DROP TABLE public.sensor_readings CASCADE;
    END IF;
END $$;

CREATE VIEW public.sensor_readings AS
SELECT
    id,
    user_id,
    bpm,
    recorded_at,
    source,
    device_id,
    quality_status,
    metadata,
    created_at
FROM public.heart_rate_readings;

-- ------------------------------------------------------------------------------
-- 5. AI Chat Sessions & Chatbot History
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.chat_sessions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    title TEXT NOT NULL DEFAULT 'Health Assistant Consultation',
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL,
    updated_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_chat_sessions_user ON public.chat_sessions (user_id, updated_at DESC);

CREATE TABLE IF NOT EXISTS public.chat_messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    session_id UUID NOT NULL REFERENCES public.chat_sessions(id) ON DELETE CASCADE,
    role TEXT NOT NULL CHECK (role IN ('user', 'assistant', 'system')),
    content TEXT NOT NULL,
    metadata JSONB DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_chat_messages_session ON public.chat_messages (session_id, created_at ASC);

CREATE TABLE IF NOT EXISTS public.chatbot (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    session_id UUID NOT NULL,
    role TEXT NOT NULL CHECK (role IN ('user', 'assistant', 'system')),
    message TEXT NOT NULL,
    sql_query TEXT,
    retrieved_context JSONB DEFAULT '[]'::jsonb,
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_chatbot_user_session ON public.chatbot (user_id, session_id, created_at ASC);

-- ------------------------------------------------------------------------------
-- 6. Clinical Knowledge & Vector RAG (pgvector 768-dim)
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.knowledge_chunks (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    content TEXT NOT NULL,
    source_title TEXT,
    source_url TEXT,
    category TEXT,
    embedding vector(768),
    metadata JSONB DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_knowledge_chunks_embedding ON public.knowledge_chunks USING hnsw (embedding vector_cosine_ops);

CREATE OR REPLACE FUNCTION public.match_knowledge_chunks (
    query_embedding vector(768),
    match_threshold float DEFAULT 0.35,
    match_count int DEFAULT 5
)
RETURNS TABLE (
    id UUID,
    content TEXT,
    source_title TEXT,
    source_url TEXT,
    category TEXT,
    metadata JSONB,
    similarity float
)
LANGUAGE sql STABLE
AS $$
    SELECT
        knowledge_chunks.id,
        knowledge_chunks.content,
        knowledge_chunks.source_title,
        knowledge_chunks.source_url,
        knowledge_chunks.category,
        knowledge_chunks.metadata,
        1 - (knowledge_chunks.embedding <=> query_embedding) AS similarity
    FROM public.knowledge_chunks
    WHERE 1 - (knowledge_chunks.embedding <=> query_embedding) > match_threshold
    ORDER BY similarity DESC
    LIMIT match_count;
$$;

CREATE TABLE IF NOT EXISTS public.clinical_documents (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    filename TEXT,
    file_name TEXT,
    file_path TEXT,
    file_type TEXT DEFAULT 'application/pdf',
    file_size INTEGER DEFAULT 0,
    status TEXT DEFAULT 'pending' CHECK (status IN ('pending', 'processing', 'completed', 'failed')),
    document_status TEXT DEFAULT 'pending',
    error_message TEXT,
    metadata JSONB DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL,
    updated_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

ALTER TABLE public.clinical_documents ADD COLUMN IF NOT EXISTS filename TEXT;
ALTER TABLE public.clinical_documents ADD COLUMN IF NOT EXISTS file_name TEXT;
ALTER TABLE public.clinical_documents ADD COLUMN IF NOT EXISTS file_path TEXT;
ALTER TABLE public.clinical_documents ADD COLUMN IF NOT EXISTS file_type TEXT DEFAULT 'application/pdf';
ALTER TABLE public.clinical_documents ADD COLUMN IF NOT EXISTS file_size INTEGER DEFAULT 0;
ALTER TABLE public.clinical_documents ADD COLUMN IF NOT EXISTS status TEXT DEFAULT 'pending';
ALTER TABLE public.clinical_documents ADD COLUMN IF NOT EXISTS document_status TEXT DEFAULT 'pending';
ALTER TABLE public.clinical_documents ADD COLUMN IF NOT EXISTS error_message TEXT;
ALTER TABLE public.clinical_documents ADD COLUMN IF NOT EXISTS metadata JSONB DEFAULT '{}'::jsonb;
ALTER TABLE public.clinical_documents ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now());

-- Relax legacy NOT NULL constraints if clinical_documents pre-existed with an older schema
DO $$
BEGIN
    ALTER TABLE public.clinical_documents ALTER COLUMN file_name DROP NOT NULL;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;
DO $$
BEGIN
    ALTER TABLE public.clinical_documents ALTER COLUMN filename DROP NOT NULL;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;
DO $$
BEGIN
    ALTER TABLE public.clinical_documents ALTER COLUMN file_path DROP NOT NULL;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;
DO $$
BEGIN
    ALTER TABLE public.clinical_documents ALTER COLUMN file_type DROP NOT NULL;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;

CREATE TABLE IF NOT EXISTS public.clinical_chunks (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    document_id UUID NOT NULL REFERENCES public.clinical_documents(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    chunk_index INTEGER NOT NULL,
    content TEXT NOT NULL,
    embedding vector(768),
    metadata JSONB DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

ALTER TABLE public.clinical_chunks ADD COLUMN IF NOT EXISTS content TEXT;
ALTER TABLE public.clinical_chunks ADD COLUMN IF NOT EXISTS chunk_index INTEGER DEFAULT 0;
ALTER TABLE public.clinical_chunks ADD COLUMN IF NOT EXISTS metadata JSONB DEFAULT '{}'::jsonb;
DO $$
BEGIN
    ALTER TABLE public.clinical_chunks ALTER COLUMN chunk_text DROP NOT NULL;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;

CREATE INDEX IF NOT EXISTS idx_clinical_chunks_vector ON public.clinical_chunks USING hnsw (embedding vector_cosine_ops);

CREATE OR REPLACE FUNCTION public.match_clinical_chunks (
    query_embedding vector(768),
    p_user_id UUID,
    match_threshold float DEFAULT 0.30,
    match_count int DEFAULT 5
)
RETURNS TABLE (
    id UUID,
    document_id UUID,
    filename TEXT,
    chunk_index INT,
    content TEXT,
    metadata JSONB,
    similarity float
)
LANGUAGE sql STABLE
AS $$
    SELECT
        c.id,
        c.document_id,
        COALESCE(d.filename, d.file_name, 'clinical_document') AS filename,
        c.chunk_index,
        c.content,
        c.metadata,
        1 - (c.embedding <=> query_embedding) AS similarity
    FROM public.clinical_chunks c
    JOIN public.clinical_documents d ON c.document_id = d.id
    WHERE c.user_id = p_user_id
      AND c.embedding IS NOT NULL
      AND 1 - (c.embedding <=> query_embedding) > match_threshold
    ORDER BY similarity DESC
    LIMIT match_count;
$$;

-- ------------------------------------------------------------------------------
-- 7. Health Reports Table
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.health_reports (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    title TEXT DEFAULT 'Clinical Health Report',
    summary TEXT,
    period_start TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    period_end TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    report_type TEXT NOT NULL CHECK (report_type IN ('daily', 'weekly', 'monthly', 'custom')),
    report_data JSONB NOT NULL DEFAULT '{}'::jsonb,
    content JSONB DEFAULT '{}'::jsonb,
    data_sources JSONB DEFAULT '{}'::jsonb,
    storage_path TEXT,
    is_demo BOOLEAN DEFAULT false,
    report_status TEXT NOT NULL DEFAULT 'completed' CHECK (report_status IN ('pending', 'processing', 'completed', 'failed')),
    status TEXT DEFAULT 'completed',
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL,
    updated_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

ALTER TABLE public.health_reports ADD COLUMN IF NOT EXISTS title TEXT DEFAULT 'Clinical Health Report';
ALTER TABLE public.health_reports ADD COLUMN IF NOT EXISTS summary TEXT;
ALTER TABLE public.health_reports ADD COLUMN IF NOT EXISTS period_start TIMESTAMPTZ DEFAULT timezone('utc'::text, now());
ALTER TABLE public.health_reports ADD COLUMN IF NOT EXISTS period_end TIMESTAMPTZ DEFAULT timezone('utc'::text, now());
ALTER TABLE public.health_reports ADD COLUMN IF NOT EXISTS report_type TEXT DEFAULT 'daily';
ALTER TABLE public.health_reports ADD COLUMN IF NOT EXISTS report_data JSONB DEFAULT '{}'::jsonb;
ALTER TABLE public.health_reports ADD COLUMN IF NOT EXISTS content JSONB DEFAULT '{}'::jsonb;
ALTER TABLE public.health_reports ADD COLUMN IF NOT EXISTS data_sources JSONB DEFAULT '{}'::jsonb;
ALTER TABLE public.health_reports ADD COLUMN IF NOT EXISTS storage_path TEXT;
ALTER TABLE public.health_reports ADD COLUMN IF NOT EXISTS is_demo BOOLEAN DEFAULT false;
ALTER TABLE public.health_reports ADD COLUMN IF NOT EXISTS report_status TEXT DEFAULT 'completed';
ALTER TABLE public.health_reports ADD COLUMN IF NOT EXISTS status TEXT DEFAULT 'completed';
ALTER TABLE public.health_reports ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now());

DO $$
BEGIN
    ALTER TABLE public.health_reports ALTER COLUMN report_title DROP NOT NULL;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;
DO $$
BEGIN
    ALTER TABLE public.health_reports ALTER COLUMN report_content DROP NOT NULL;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;
DO $$
BEGIN
    ALTER TABLE public.health_reports ALTER COLUMN source_data DROP NOT NULL;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;

-- ------------------------------------------------------------------------------
-- 8. Supporting Tables (Pharmacies, Reminders, Records, Orders, Audit Logs)
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.pharmacies (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL,
    address TEXT,
    contact TEXT,
    email TEXT,
    profile_image_url TEXT,
    medicines JSONB DEFAULT '[]'::jsonb,
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS public.medicine_reminders (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    medicine TEXT NOT NULL,
    dosage TEXT NOT NULL,
    times TEXT[] DEFAULT '{}',
    is_daily BOOLEAN DEFAULT true,
    taken BOOLEAN DEFAULT false,
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS public.medical_records (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    file_url TEXT NOT NULL,
    record_type TEXT,
    recorded_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS public.orders (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    pharmacy_id UUID REFERENCES public.pharmacies(id) ON DELETE SET NULL,
    items JSONB DEFAULT '[]'::jsonb,
    total_amount NUMERIC(10, 2) NOT NULL,
    status TEXT DEFAULT 'pending',
    payment_id TEXT,
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

CREATE TABLE IF NOT EXISTS public.audit_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
    action TEXT NOT NULL,
    details JSONB DEFAULT '{}'::jsonb,
    ip_address TEXT,
    created_at TIMESTAMPTZ DEFAULT timezone('utc'::text, now()) NOT NULL
);

-- ------------------------------------------------------------------------------
-- 9. Row Level Security (RLS)
-- ------------------------------------------------------------------------------
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.heart_rate_readings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chatbot ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.health_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.knowledge_chunks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.clinical_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.clinical_chunks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pharmacies ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.medicine_reminders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.medical_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view their own profile" ON public.profiles;
CREATE POLICY "Users can view their own profile" ON public.profiles FOR SELECT USING (auth.uid() = id);
DROP POLICY IF EXISTS "Users can update their own profile" ON public.profiles;
CREATE POLICY "Users can update their own profile" ON public.profiles FOR UPDATE USING (auth.uid() = id);
DROP POLICY IF EXISTS "Users can insert their own profile" ON public.profiles;
CREATE POLICY "Users can insert their own profile" ON public.profiles FOR INSERT WITH CHECK (auth.uid() = id);

DROP POLICY IF EXISTS "Users can view own profile" ON public.users;
CREATE POLICY "Users can view own profile" ON public.users FOR SELECT USING (auth.uid() = id);
DROP POLICY IF EXISTS "Users can update own profile" ON public.users;
CREATE POLICY "Users can update own profile" ON public.users FOR UPDATE USING (auth.uid() = id) WITH CHECK (auth.uid() = id);
DROP POLICY IF EXISTS "Users can insert own profile" ON public.users;
CREATE POLICY "Users can insert own profile" ON public.users FOR INSERT WITH CHECK (auth.uid() = id);

DROP POLICY IF EXISTS "Users can view their own heart rate readings" ON public.heart_rate_readings;
CREATE POLICY "Users can view their own heart rate readings" ON public.heart_rate_readings FOR SELECT USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users can insert their own heart rate readings" ON public.heart_rate_readings;
CREATE POLICY "Users can insert their own heart rate readings" ON public.heart_rate_readings FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can view their own chat sessions" ON public.chat_sessions;
CREATE POLICY "Users can view their own chat sessions" ON public.chat_sessions FOR SELECT USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users can insert their own chat sessions" ON public.chat_sessions;
CREATE POLICY "Users can insert their own chat sessions" ON public.chat_sessions FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can view messages from their sessions" ON public.chat_messages;
CREATE POLICY "Users can view messages from their sessions" ON public.chat_messages FOR SELECT
USING (session_id IN (SELECT id FROM public.chat_sessions WHERE user_id = auth.uid()));
DROP POLICY IF EXISTS "Users can insert messages to their sessions" ON public.chat_messages;
CREATE POLICY "Users can insert messages to their sessions" ON public.chat_messages FOR INSERT
WITH CHECK (session_id IN (SELECT id FROM public.chat_sessions WHERE user_id = auth.uid()));

DROP POLICY IF EXISTS "Users can read own chatbot messages" ON public.chatbot;
CREATE POLICY "Users can read own chatbot messages" ON public.chatbot FOR SELECT USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users can insert own chatbot messages" ON public.chatbot;
CREATE POLICY "Users can insert own chatbot messages" ON public.chatbot FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can read own clinical documents" ON public.clinical_documents;
CREATE POLICY "Users can read own clinical documents" ON public.clinical_documents FOR SELECT USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users can insert own clinical documents" ON public.clinical_documents;
CREATE POLICY "Users can insert own clinical documents" ON public.clinical_documents FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can read own clinical chunks" ON public.clinical_chunks;
CREATE POLICY "Users can read own clinical chunks" ON public.clinical_chunks FOR SELECT USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users can insert own clinical chunks" ON public.clinical_chunks;
CREATE POLICY "Users can insert own clinical chunks" ON public.clinical_chunks FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can view their own reports" ON public.health_reports;
CREATE POLICY "Users can view their own reports" ON public.health_reports FOR SELECT USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users can insert their own reports" ON public.health_reports;
CREATE POLICY "Users can insert their own reports" ON public.health_reports FOR INSERT WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Authenticated users can read knowledge chunks" ON public.knowledge_chunks;
CREATE POLICY "Authenticated users can read knowledge chunks" ON public.knowledge_chunks FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "Anyone can view pharmacies" ON public.pharmacies;
CREATE POLICY "Anyone can view pharmacies" ON public.pharmacies FOR SELECT USING (true);

DROP POLICY IF EXISTS "Users manage own reminders" ON public.medicine_reminders;
CREATE POLICY "Users manage own reminders" ON public.medicine_reminders FOR ALL USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users manage own medical records" ON public.medical_records;
CREATE POLICY "Users manage own medical records" ON public.medical_records FOR ALL USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users manage own orders" ON public.orders;
CREATE POLICY "Users manage own orders" ON public.orders FOR ALL USING (auth.uid() = user_id);

-- ------------------------------------------------------------------------------
-- 10. Storage Bucket Setup
-- ------------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('health-reports', 'health-reports', false, 10485760, ARRAY['application/pdf'])
ON CONFLICT (id) DO NOTHING;

DROP POLICY IF EXISTS "Users can access their own report files" ON storage.objects;
CREATE POLICY "Users can access their own report files"
    ON storage.objects FOR SELECT
    USING (bucket_id = 'health-reports' AND (storage.foldername(name))[1] = auth.uid()::text);

DROP POLICY IF EXISTS "Users and backend can upload report files into user folder" ON storage.objects;
CREATE POLICY "Users and backend can upload report files into user folder"
    ON storage.objects FOR INSERT
    WITH CHECK (bucket_id = 'health-reports' AND (storage.foldername(name))[1] = auth.uid()::text);

-- ==============================================================================
-- 11. SEED VALUES & REALISTIC CARDIOLOGY DATA
-- ==============================================================================

-- 11.1 Clinical Guidelines Knowledge Chunks
INSERT INTO public.knowledge_chunks (id, content, source_title, source_url, category, metadata)
VALUES
(
    '00000000-0000-0000-0000-000000000001',
    'A normal resting heart rate for healthy adults typically ranges from 60 to 100 beats per minute (BPM). Well-trained athletes or highly active individuals may routinely exhibit resting heart rates between 40 and 60 BPM due to enhanced cardiovascular efficiency and stroke volume. Resting heart rate is ideally measured while relaxed, seated or supine, and at least 30 minutes after caffeine intake, nicotine consumption, or strenuous exercise.',
    'AHA Resting Heart Rate Guidelines',
    'https://www.heart.org/en/health-topics/high-blood-pressure/the-facts-about-heart-rate-pulse',
    'cardiovascular_ranges',
    '{"tags": ["resting_heart_rate", "normal_range", "athletes"], "confidence": "clinical_consensus"}'::jsonb
),
(
    '00000000-0000-0000-0000-000000000002',
    'Tachycardia refers to a heart rate exceeding 100 beats per minute at rest. Physiological tachycardia commonly occurs during physical exertion, emotional distress, anxiety, fever, dehydration, caffeine or stimulant intake, and acute illness. Pathological tachycardia may stem from cardiac arrhythmias, anemia, hyperthyroidism, or electrolyte imbalances. Single elevated readings during active moments do not warrant a clinical tachycardia diagnosis without persistent elevated resting measurements.',
    'Clinical Understanding of Tachycardia',
    'https://www.acc.org/guidelines',
    'tachycardia',
    '{"tags": ["tachycardia", "elevated_bpm", "stress", "exercise"], "confidence": "clinical_consensus"}'::jsonb
),
(
    '00000000-0000-0000-0000-000000000003',
    'Bradycardia describes a resting heart rate below 60 beats per minute. In young, asymptomatic, or physically trained individuals, resting bradycardia is often benign and reflects superior stroke volume. However, symptomatic bradycardia accompanied by dizziness, syncope, fatigue, shortness of breath, or chest discomfort may signify sinus node dysfunction, atrioventricular conduction delays, medication effects (e.g., beta-blockers), or hypothyroidism.',
    'Clinical Evaluation of Bradycardia',
    'https://www.acc.org/guidelines',
    'bradycardia',
    '{"tags": ["bradycardia", "low_bpm", "symptoms"], "confidence": "clinical_consensus"}'::jsonb
),
(
    '00000000-0000-0000-0000-000000000004',
    'Heart rate response to physical activity is characterized by an immediate increase in BPM to meet elevated metabolic and oxygen demands in skeletal muscle. Following exercise cessation, heart rate recovery (HRR) describes the rate at which heart rate declines. A drop of 12 or more beats per minute in the first minute of passive recovery is generally considered normal. Slower heart rate recovery may indicate autonomic nervous system fatigue or reduced physical conditioning.',
    'Exercise Physiology and Heart Rate Recovery',
    'https://www.ncbi.nlm.nih.gov/pmc/articles/PMC3678453/',
    'exercise_physiology',
    '{"tags": ["exercise", "heart_rate_recovery", "sympathetic_tone"], "confidence": "clinical_consensus"}'::jsonb
),
(
    '00000000-0000-0000-0000-000000000005',
    'Photoplethysmography (PPG) optical sensors, such as those connected to microcontroller boards, calculate heart rate by detecting microvascular blood volume fluctuations via reflected green or infrared light. Factors causing measurement artifacts and spurious readings include optical sensor detachment, ambient sunlight interference, inadequate skin contact pressure, motion artifacts, peripheral vasoconstriction from cold temperatures, and perspiration.',
    'PPG Optical Sensor Principles and Data Quality Limitations',
    'https://www.dfrobot.com/wiki',
    'sensor_technology',
    '{"tags": ["ppg", "sensor_artifacts", "motion_noise", "quality"], "confidence": "engineering_specification"}'::jsonb
),
(
    '00000000-0000-0000-0000-000000000006',
    'Urgent Cardiovascular Red Flags: Seek emergency medical care immediately (call 911 or local emergency services) if an abnormal heart rate is accompanied by any of the following symptoms: crushing chest pain or pressure, pain radiating to the left arm, jaw, neck or back, sudden shortness of breath, unexplained fainting or loss of consciousness, cold sweats, or sudden acute neurological deficits. Monitoring apps are informational tools and do not substitute for emergency medical care.',
    'Emergency Cardiovascular Symptoms Protocol',
    'https://www.heart.org/en/health-topics/heart-attack/warning-signs-of-a-heart-attack',
    'emergency_guidance',
    '{"tags": ["emergency", "red_flags", "chest_pain", "safety"], "confidence": "emergency_standard"}'::jsonb
)
ON CONFLICT (id) DO NOTHING;

-- 11.2 Pharmacies Seed Data
INSERT INTO public.pharmacies (id, name, address, contact, email, medicines)
VALUES
(
    '33333333-3333-3333-3333-333333333333',
    'MedWay Central Pharmacy',
    '12 Healthcare Avenue, Medical City',
    '+91 98765 43220',
    'orders@medwaycentral.com',
    '[
        {"name": "Aspirin 75mg", "price": 45.00, "in_stock": true},
        {"name": "Metoprolol 25mg", "price": 120.00, "in_stock": true},
        {"name": "Atorvastatin 10mg", "price": 180.00, "in_stock": true},
        {"name": "Multivitamin & Minerals", "price": 250.00, "in_stock": true}
    ]'::jsonb
)
ON CONFLICT (id) DO NOTHING;

-- 11.3 Comprehensive Values (Users with Username & Password, Telemetry, Report, Clinical Documents)
DO $$
DECLARE
    v_demo_id UUID := '00000000-0000-0000-0000-000000000001';
    v_mihir_id UUID := '00000000-0000-0000-0000-000000000002';
    v_target_user_id UUID;
    v_doc_id UUID := '44444444-4444-4444-4444-444444444441';
    v_mihir_doc_id UUID := '44444444-4444-4444-4444-444444444442';
    v_report_id UUID := '55555555-5555-5555-5555-555555555551';
    v_mihir_report_id UUID := '55555555-5555-5555-5555-555555555552';
    v_session_id UUID := '66666666-6666-6666-6666-666666666661';
    v_mihir_session_id UUID := '66666666-6666-6666-6666-666666666662';
    v_now TIMESTAMPTZ := now();
    v_yesterday TIMESTAMPTZ := now() - INTERVAL '1 day';
    u_rec RECORD;
BEGIN
    -- A1. Seed Demo User in auth.users & auth.identities (username: patient / password: medway123)
    IF NOT EXISTS (SELECT 1 FROM auth.users WHERE email = 'patient@medway.ai') THEN
        INSERT INTO auth.users (
            instance_id,
            id,
            aud,
            role,
            email,
            encrypted_password,
            email_confirmed_at,
            confirmation_token,
            recovery_token,
            email_change_token_new,
            email_change,
            raw_app_meta_data,
            raw_user_meta_data,
            created_at,
            updated_at
        ) VALUES (
            '00000000-0000-0000-0000-000000000000',
            v_demo_id,
            'authenticated',
            'authenticated',
            'patient@medway.ai',
            crypt('medway123', gen_salt('bf')),
            now(),
            '',
            '',
            '',
            '',
            '{"provider":"email","providers":["email"]}'::jsonb,
            '{"full_name":"Demo Patient","username":"patient"}'::jsonb,
            now(),
            now()
        );
    ELSE
        SELECT id INTO v_demo_id FROM auth.users WHERE email = 'patient@medway.ai' LIMIT 1;
    END IF;

    INSERT INTO auth.identities (
        id,
        user_id,
        provider_id,
        identity_data,
        provider,
        last_sign_in_at,
        created_at,
        updated_at
    )
    SELECT
        gen_random_uuid(),
        v_demo_id,
        v_demo_id::text,
        jsonb_build_object('sub', v_demo_id::text, 'email', 'patient@medway.ai', 'email_verified', true, 'phone_verified', false),
        'email',
        now(),
        now(),
        now()
    WHERE NOT EXISTS (
        SELECT 1 FROM auth.identities WHERE user_id = v_demo_id AND provider = 'email'
    );

    -- A2. Seed New User in auth.users & auth.identities (username: mihir / password: Mihir@123)
    IF NOT EXISTS (SELECT 1 FROM auth.users WHERE email = 'mihir@medway.ai') THEN
        INSERT INTO auth.users (
            instance_id,
            id,
            aud,
            role,
            email,
            encrypted_password,
            email_confirmed_at,
            confirmation_token,
            recovery_token,
            email_change_token_new,
            email_change,
            raw_app_meta_data,
            raw_user_meta_data,
            created_at,
            updated_at
        ) VALUES (
            '00000000-0000-0000-0000-000000000000',
            v_mihir_id,
            'authenticated',
            'authenticated',
            'mihir@medway.ai',
            crypt('Mihir@123', gen_salt('bf')),
            now(),
            '',
            '',
            '',
            '',
            '{"provider":"email","providers":["email"]}'::jsonb,
            '{"full_name":"Mihir","username":"mihir"}'::jsonb,
            now(),
            now()
        );
    ELSE
        SELECT id INTO v_mihir_id FROM auth.users WHERE email = 'mihir@medway.ai' LIMIT 1;
    END IF;

    INSERT INTO auth.identities (
        id,
        user_id,
        provider_id,
        identity_data,
        provider,
        last_sign_in_at,
        created_at,
        updated_at
    )
    SELECT
        gen_random_uuid(),
        v_mihir_id,
        v_mihir_id::text,
        jsonb_build_object('sub', v_mihir_id::text, 'email', 'mihir@medway.ai', 'email_verified', true, 'phone_verified', false),
        'email',
        now(),
        now(),
        now()
    WHERE NOT EXISTS (
        SELECT 1 FROM auth.identities WHERE user_id = v_mihir_id AND provider = 'email'
    );

    -- B. Ensure Profiles & Users entries for Demo User and New User (mihir)
    IF EXISTS (SELECT 1 FROM auth.users WHERE id = v_demo_id) THEN
        INSERT INTO public.profiles (id, username, full_name, date_of_birth, sex)
        VALUES (v_demo_id, 'patient', 'Demo Patient', '1998-05-15', 'male')
        ON CONFLICT (id) DO UPDATE SET username = EXCLUDED.username, full_name = EXCLUDED.full_name;

        INSERT INTO public.users (id, username, email, full_name, date_of_birth, gender, heart_rate, sensor_id)
        VALUES (v_demo_id, 'patient', 'patient@medway.ai', 'Demo Patient', '1998-05-15', 'male', 72, 'nanohrm_demo_01')
        ON CONFLICT (id) DO UPDATE SET username = EXCLUDED.username, full_name = EXCLUDED.full_name, heart_rate = 72;
    END IF;

    IF EXISTS (SELECT 1 FROM auth.users WHERE id = v_mihir_id) THEN
        INSERT INTO public.profiles (id, username, full_name, date_of_birth, sex)
        VALUES (v_mihir_id, 'mihir', 'Mihir', '2001-08-20', 'male')
        ON CONFLICT (id) DO UPDATE SET username = EXCLUDED.username, full_name = EXCLUDED.full_name;

        INSERT INTO public.users (id, username, email, full_name, date_of_birth, gender, heart_rate, sensor_id)
        VALUES (v_mihir_id, 'mihir', 'mihir@medway.ai', 'Mihir', '2001-08-20', 'male', 74, 'nanohrm_mihir_01')
        ON CONFLICT (id) DO UPDATE SET username = EXCLUDED.username, full_name = EXCLUDED.full_name, heart_rate = 74;
    END IF;

    -- Determine target user for primary sample documents and reports
    SELECT id INTO v_target_user_id FROM public.profiles WHERE id = v_demo_id;
    IF v_target_user_id IS NULL THEN
        SELECT id INTO v_target_user_id FROM public.profiles ORDER BY created_at ASC LIMIT 1;
    END IF;

    -- C. Seed Hourly Heart Rate Telemetry for All Registered Users (including mihir & patient)
    -- RAG Answers: Yesterday Average ~72 BPM | Min 59 BPM (sleep) | Max 92 BPM (walk)
    FOR u_rec IN SELECT id FROM public.profiles LOOP
        INSERT INTO public.heart_rate_readings (user_id, bpm, recorded_at, source, quality_status, metadata)
        VALUES
        -- Yesterday Readings
        (u_rec.id, 62, date_trunc('day', v_yesterday) + INTERVAL '06 hour 30 min', 'ble_sensor', 'valid', '{"state": "resting", "note": "Morning resting pulse"}'::jsonb),
        (u_rec.id, 68, date_trunc('day', v_yesterday) + INTERVAL '08 hour 15 min', 'ble_sensor', 'valid', '{"state": "normal", "note": "Breakfast"}'::jsonb),
        (u_rec.id, 74, date_trunc('day', v_yesterday) + INTERVAL '10 hour 00 min', 'ble_sensor', 'valid', '{"state": "normal", "note": "Desk focus"}'::jsonb),
        (u_rec.id, 88, date_trunc('day', v_yesterday) + INTERVAL '12 hour 45 min', 'ble_sensor', 'valid', '{"state": "active", "note": "Post-lunch walk"}'::jsonb),
        (u_rec.id, 71, date_trunc('day', v_yesterday) + INTERVAL '15 hour 20 min', 'ble_sensor', 'valid', '{"state": "normal", "note": "Afternoon work"}'::jsonb),
        (u_rec.id, 92, date_trunc('day', v_yesterday) + INTERVAL '18 hour 10 min', 'ble_sensor', 'valid', '{"state": "active", "note": "Evening cardio walk"}'::jsonb),
        (u_rec.id, 65, date_trunc('day', v_yesterday) + INTERVAL '21 hour 00 min', 'ble_sensor', 'valid', '{"state": "resting", "note": "Relaxation"}'::jsonb),
        (u_rec.id, 59, date_trunc('day', v_yesterday) + INTERVAL '23 hour 30 min', 'ble_sensor', 'valid', '{"state": "sleep", "note": "Sleep nadir"}'::jsonb),
        -- Today Telemetry
        (u_rec.id, 64, date_trunc('day', v_now) + INTERVAL '07 hour 15 min', 'ble_sensor', 'valid', '{"state": "resting", "note": "Waking up"}'::jsonb),
        (u_rec.id, 72, date_trunc('day', v_now) + INTERVAL '09 hour 45 min', 'ble_sensor', 'valid', '{"state": "normal", "note": "Morning focus"}'::jsonb),
        (u_rec.id, 86, date_trunc('day', v_now) + INTERVAL '11 hour 30 min', 'ble_sensor', 'valid', '{"state": "active", "note": "Activity burst"}'::jsonb)
        ON CONFLICT DO NOTHING;
    END LOOP;

    -- D. Seed Patient Clinical Document & Chunks for RAG Context
    IF v_target_user_id IS NOT NULL THEN
        INSERT INTO public.clinical_documents (id, user_id, filename, file_name, file_path, file_type, file_size, status, document_status, metadata)
        VALUES (
            v_doc_id,
            v_target_user_id,
            'Annual_Cardiovascular_Health_Assessment.pdf',
            'Annual_Cardiovascular_Health_Assessment.pdf',
            'clinical-documents/00000000-0000-0000-0000-000000000001/Annual_Cardiovascular_Health_Assessment.pdf',
            'application/pdf',
            148200,
            'completed',
            'completed',
            '{"physician": "Cardiology Specialist", "clinic": "Metro Heart Institute", "type": "cardiology_assessment"}'::jsonb
        )
        ON CONFLICT (id) DO NOTHING;

        INSERT INTO public.clinical_chunks (document_id, user_id, chunk_index, content, metadata)
        VALUES
        (
            v_doc_id,
            v_target_user_id,
            0,
            'Patient Cardiovascular History & Baseline: Adult male presenting for annual evaluation. Baseline resting heart rate is consistently 60-64 BPM. Resting 12-lead ECG demonstrates normal sinus rhythm with normal PR and QT intervals without ST segment elevation or ischemic changes.',
            '{"section": "cardiovascular_baseline", "confidence": "clinical_verified"}'::jsonb
        ),
        (
            v_doc_id,
            v_target_user_id,
            1,
            'Exercise Physiology & Heart Rate Recovery: Target heart rate reached 152 BPM during Bruce protocol treadmill test. 1-minute heart rate recovery was 26 BPM (rapid return to 126 BPM), indicating robust parasympathetic tone and healthy autonomic cardiac regulation.',
            '{"section": "exercise_recovery", "confidence": "clinical_verified"}'::jsonb
        )
        ON CONFLICT DO NOTHING;

        -- E. Seed Health Report
        INSERT INTO public.health_reports (
            id,
            user_id,
            title,
            summary,
            period_start,
            period_end,
            report_type,
            report_data,
            content,
            data_sources,
            report_status,
            status,
            is_demo
        ) VALUES (
            v_report_id,
            v_target_user_id,
            'Clinical Heart Rate Telemetry & Cardio Metrics Report',
            '24-Hour continuous heart rate telemetry indicates normal sinus pattern. Previous day average heart rate was 72 BPM with resting baseline of 62 BPM, diurnal peak of 92 BPM during exercise, and nocturnal nadir of 59 BPM during deep sleep.',
            v_yesterday,
            v_now,
            'daily',
            '{"average_bpm": 72.1, "resting_bpm": 62.0, "min_bpm": 59, "max_bpm": 92, "valid_count": 8, "quality_score": "100%"}'::jsonb,
            '{"metrics": {"average_heart_rate": 72.1, "resting_pulse": 62.0, "nadir_bpm": 59, "peak_bpm": 92}, "interpretation": "Cardiovascular metrics within standard adult physiological limits."}'::jsonb,
            '{"sources": ["ble_sensor", "heart_rate_readings"]}'::jsonb,
            'completed',
            'completed',
            false
        )
        ON CONFLICT (id) DO NOTHING;

        -- F. Seed Chat Consultation
        INSERT INTO public.chat_sessions (id, user_id, title)
        VALUES (v_session_id, v_target_user_id, 'Heart Health & Yesterday Telemetry')
        ON CONFLICT (id) DO NOTHING;

        INSERT INTO public.chat_messages (session_id, role, content)
        VALUES
        (v_session_id, 'user', 'What was my average heart rate yesterday?'),
        (v_session_id, 'assistant', 'Based on your synchronized heart rate telemetry from yesterday, your average heart rate was **72 BPM** (resting nadir of 59 BPM during sleep and peak of 92 BPM during your evening walk). This is well within the healthy adult normal resting range of 60-100 BPM.')
        ON CONFLICT DO NOTHING;

        -- G. Seed Medicine Reminder
        INSERT INTO public.medicine_reminders (user_id, medicine, dosage, times, is_daily, taken)
        VALUES (v_target_user_id, 'Multivitamin & CoQ10', '1 capsule', ARRAY['08:00 AM'], true, false)
        ON CONFLICT DO NOTHING;
    END IF;

    -- H. Seed Clinical Doc, Health Report, Chat & Reminder specifically for New User (mihir)
    IF EXISTS (SELECT 1 FROM public.profiles WHERE id = v_mihir_id) THEN
        INSERT INTO public.clinical_documents (id, user_id, filename, file_name, file_path, file_type, file_size, status, document_status, metadata)
        VALUES (
            v_mihir_doc_id,
            v_mihir_id,
            'Mihir_Cardio_Baseline_Report.pdf',
            'Mihir_Cardio_Baseline_Report.pdf',
            'clinical-documents/00000000-0000-0000-0000-000000000002/Mihir_Cardio_Baseline_Report.pdf',
            'application/pdf',
            124500,
            'completed',
            'completed',
            '{"patient": "Mihir", "clinic": "Metro Heart Institute", "type": "cardiology_assessment"}'::jsonb
        )
        ON CONFLICT (id) DO NOTHING;

        INSERT INTO public.clinical_chunks (document_id, user_id, chunk_index, content, metadata)
        VALUES
        (
            v_mihir_doc_id,
            v_mihir_id,
            0,
            'Patient Mihir Baseline: Resting heart rate is 62-68 BPM with normal sinus rhythm. No arrhythmia episodes detected during continuous NanoHRM optical monitoring.',
            '{"section": "cardiovascular_baseline", "confidence": "clinical_verified"}'::jsonb
        )
        ON CONFLICT DO NOTHING;

        INSERT INTO public.health_reports (
            id, user_id, title, summary, period_start, period_end, report_type,
            report_data, content, data_sources, report_status, status, is_demo
        ) VALUES (
            v_mihir_report_id,
            v_mihir_id,
            'Mihir 24-Hour Heart Rate Telemetry Report',
            'Previous day average heart rate was 72.4 BPM (min 59 BPM during sleep, max 92 BPM during evening walk). Normal sinus rhythm maintained.',
            v_yesterday,
            v_now,
            'daily',
            '{"average_bpm": 72.4, "resting_bpm": 62.0, "min_bpm": 59, "max_bpm": 92, "valid_count": 8, "quality_score": "100%"}'::jsonb,
            '{"metrics": {"average_heart_rate": 72.4, "resting_pulse": 62.0, "nadir_bpm": 59, "peak_bpm": 92}, "interpretation": "Healthy adult cardiovascular range."}'::jsonb,
            '{"sources": ["ble_sensor", "heart_rate_readings"]}'::jsonb,
            'completed',
            'completed',
            false
        )
        ON CONFLICT (id) DO NOTHING;

        INSERT INTO public.chat_sessions (id, user_id, title)
        VALUES (v_mihir_session_id, v_mihir_id, 'Mihir Heart Health Assistant')
        ON CONFLICT (id) DO NOTHING;

        INSERT INTO public.chat_messages (session_id, role, content)
        VALUES
        (v_mihir_session_id, 'user', 'What was my heart rate yesterday?'),
        (v_mihir_session_id, 'assistant', 'Hi Mihir, your average heart rate yesterday was **72.4 BPM**, with a resting low of **59 BPM** during sleep and a peak of **92 BPM** during activity.')
        ON CONFLICT DO NOTHING;

        INSERT INTO public.chatbot (user_id, session_id, role, message)
        VALUES
        (v_mihir_id, v_mihir_session_id, 'user', 'What was my heart rate yesterday?'),
        (v_mihir_id, v_mihir_session_id, 'assistant', 'Hi Mihir, your average heart rate yesterday was **72.4 BPM**, with a resting low of **59 BPM** during sleep and a peak of **92 BPM** during activity.')
        ON CONFLICT DO NOTHING;

        INSERT INTO public.medicine_reminders (user_id, medicine, dosage, times, is_daily, taken)
        VALUES (v_mihir_id, 'Omega-3 Fish Oil', '1000 mg', ARRAY['09:00 AM'], true, false)
        ON CONFLICT DO NOTHING;
    END IF;

END $$;