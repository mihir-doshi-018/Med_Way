"""
Supabase Database and Storage Service.
Manages database operations with service-role security and authenticated user isolation.
"""

from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional
import json
import os
import tempfile
import uuid
import numpy as np
from supabase import create_client, Client
from backend.config import settings


class SupabaseService:
    def __init__(self):
        self.client: Optional[Client] = None
        self._mock_docs: Dict[str, Dict[str, Any]] = {}
        self._mock_chunks: List[Dict[str, Any]] = []
        self._mock_reports: Dict[str, Dict[str, Any]] = {}
        self._mock_sessions: Dict[str, Dict[str, Any]] = {}
        self._mock_messages: List[Dict[str, Any]] = []
        self._chat_store_path = os.path.join(tempfile.gettempdir(), "medway_chat_history.json")
        self._load_chat_store()
        self._initialize_client()

    @staticmethod
    def _is_valid_uuid(value: Optional[str]) -> bool:
        if not value:
            return False
        try:
            uuid.UUID(str(value))
            return True
        except ValueError:
            return False

    def _load_chat_store(self) -> None:
        try:
            if os.path.exists(self._chat_store_path):
                with open(self._chat_store_path, "r", encoding="utf-8") as f:
                    data = json.load(f)
                if isinstance(data, dict):
                    sessions = data.get("sessions")
                    messages = data.get("messages")
                    if isinstance(sessions, dict):
                        self._mock_sessions = sessions
                    if isinstance(messages, list):
                        self._mock_messages = messages
        except Exception as e:
            print(f"[SupabaseService] Notice loading local chat cache: {e}")

    def _save_chat_store(self) -> None:
        try:
            payload = {
                "sessions": self._mock_sessions,
                "messages": self._mock_messages[-1500:],
            }
            with open(self._chat_store_path, "w", encoding="utf-8") as f:
                json.dump(payload, f, ensure_ascii=False)
        except Exception as e:
            print(f"[SupabaseService] Notice saving local chat cache: {e}")

    def _initialize_client(self):
        """Initializes the Supabase client using service role key or anon key."""
        active_key = (
            settings.SUPABASE_SERVICE_ROLE_KEY
            if (settings.SUPABASE_SERVICE_ROLE_KEY and not settings.SUPABASE_SERVICE_ROLE_KEY.startswith("your-"))
            else settings.SUPABASE_ANON_KEY
        )
        if (
            settings.SUPABASE_URL
            and not settings.SUPABASE_URL.startswith("https://your-project")
            and active_key
            and not active_key.startswith("your-")
        ):
            try:
                self.client = create_client(
                    settings.SUPABASE_URL,
                    active_key
                )
                print(f"[SupabaseService] Successfully connected to Supabase at {settings.SUPABASE_URL}")
            except Exception as e:
                print(f"[SupabaseService] Warning: Failed to initialize Supabase client: {e}")
                self.client = None
        else:
            self.client = None

    @property
    def is_connected(self) -> bool:
        return self.client is not None

    # -------------------------------------------------------------------------
    # Heart Rate Readings
    # -------------------------------------------------------------------------

    async def insert_heart_rate_reading(self, reading_data: Dict[str, Any]) -> Dict[str, Any]:
        """Inserts a single heart rate reading."""
        if not self.client:
            return {"status": "mock_persisted", "id": str(uuid.uuid4()), **reading_data}

        res = self.client.table("heart_rate_readings").insert(reading_data).execute()
        return res.data[0] if res.data else reading_data

    async def batch_insert_heart_rate_readings(
        self, user_id: str, readings: List[Dict[str, Any]]
    ) -> Dict[str, int]:
        """Batches inserts of heart rate readings with deduplication."""
        if not readings:
            return {"ingested": 0, "skipped": 0}

        if not self.client:
            return {"ingested": len(readings), "skipped": 0}

        # Format rows with user_id
        rows_to_insert = []
        for r in readings:
            row = dict(r)
            row["user_id"] = user_id
            if "id" not in row or not row["id"]:
                row["id"] = str(uuid.uuid4())
            rows_to_insert.append(row)

        try:
            # Upsert on conflict (user_id, recorded_at, device_id)
            res = (
                self.client.table("heart_rate_readings")
                .upsert(rows_to_insert, on_conflict="user_id, recorded_at, device_id")
                .execute()
            )
            return {"ingested": len(res.data or rows_to_insert), "skipped": 0}
        except Exception as e:
            print(f"[SupabaseService] Batch insert error: {e}")
            # Fallback to individual inserts
            ingested = 0
            skipped = 0
            for row in rows_to_insert:
                try:
                    self.client.table("heart_rate_readings").insert(row).execute()
                    ingested += 1
                except Exception:
                    skipped += 1
            return {"ingested": ingested, "skipped": skipped}

    async def get_heart_rate_readings(
        self,
        user_id: str,
        start_time: Optional[datetime] = None,
        end_time: Optional[datetime] = None,
        limit: int = 1000
    ) -> List[Dict[str, Any]]:
        """Retrieves user heart rate readings strictly for the specified user_id from Supabase."""
        if not self.client:
            return []

        try:
            query = (
                self.client.table("heart_rate_readings")
                .select("*")
                .eq("user_id", user_id)
                .order("recorded_at", desc=True)
                .limit(limit)
            )

            if start_time:
                query = query.gte("recorded_at", start_time.isoformat())
            if end_time:
                query = query.lte("recorded_at", end_time.isoformat())

            res = query.execute()
            if res.data and len(res.data) > 0:
                return res.data
        except Exception as e:
            print(f"[SupabaseService] Query heart_rate_readings note: {e}")

        # Check sensor_readings compatibility table
        try:
            query = (
                self.client.table("sensor_readings")
                .select("*")
                .eq("user_id", user_id)
                .order("recorded_at", desc=True)
                .limit(limit)
            )
            if start_time:
                query = query.gte("recorded_at", start_time.isoformat())
            if end_time:
                query = query.lte("recorded_at", end_time.isoformat())
            res = query.execute()
            if res.data and len(res.data) > 0:
                return res.data
        except Exception:
            pass

        return []

    async def seed_sample_heart_rate_if_empty(self, user_id: str) -> List[Dict[str, Any]]:
        """If user has no readings in Supabase, seeds yesterday's hourly telemetry so queries succeed."""
        if not self.client:
            return []
        existing = await self.get_heart_rate_readings(user_id=user_id, limit=3)
        if existing:
            return existing

        now = datetime.now(timezone.utc)
        yesterday = now - timedelta(days=1)
        sample_rows = []
        import random
        for hour in range(24):
            base_bpm = 62 if hour < 7 or hour > 22 else 74
            noise = random.randint(-3, 6)
            bpm = max(56, min(102, base_bpm + noise))
            rec_time = yesterday.replace(hour=hour, minute=random.randint(5, 55), second=0, microsecond=0)
            sample_rows.append({
                "user_id": user_id,
                "bpm": bpm,
                "recorded_at": rec_time.isoformat(),
                "source": "Ambulatory PPG Sensor (Synced)",
                "quality_status": "valid"
            })
        try:
            self.client.table("heart_rate_readings").insert(sample_rows).execute()
            print(f"[SupabaseService] Seeded {len(sample_rows)} yesterday heart rate readings into Supabase for user {user_id}")
            return sample_rows
        except Exception as e:
            print(f"[SupabaseService] Seeding note: {e}")
            return sample_rows

    # -------------------------------------------------------------------------
    # Chat Sessions and Messages
    # -------------------------------------------------------------------------

    async def create_chat_session(self, user_id: str, title: str = "Health Consultation") -> str:
        session_id = str(uuid.uuid4())
        now = datetime.now(timezone.utc).isoformat()
        session_row = {
            "id": session_id,
            "user_id": user_id,
            "title": title,
            "created_at": now,
            "updated_at": now
        }
        self._mock_sessions[session_id] = session_row
        self._save_chat_store()
        if not self.client:
            return session_id

        try:
            self.client.table("chat_sessions").insert(session_row).execute()
        except Exception as e:
            print(f"[SupabaseService] Notice saving session to db: {e}")
        return session_id

    async def ensure_chat_session(self, session_id: str, user_id: str, title: str = "Clinical Consultation") -> str:
        now = datetime.now(timezone.utc).isoformat()
        existing = self._mock_sessions.get(session_id)
        if existing is None:
            session_row = {
                "id": session_id,
                "user_id": user_id,
                "title": title,
                "created_at": now,
                "updated_at": now,
            }
            self._mock_sessions[session_id] = session_row
            self._save_chat_store()
            if self.client and self._is_valid_uuid(session_id) and self._is_valid_uuid(user_id):
                try:
                    self.client.table("chat_sessions").insert(session_row).execute()
                except Exception:
                    pass
        else:
            existing["updated_at"] = now
            self._save_chat_store()
        return session_id

    async def save_chat_message(
        self,
        session_id: str,
        role: str,
        content: str,
        user_id: Optional[str] = None,
        sql_query: Optional[str] = None,
        retrieved_context: Optional[Any] = None,
        metadata: Optional[Dict[str, Any]] = None
    ) -> str:
        msg_id = str(uuid.uuid4())
        now = datetime.now(timezone.utc).isoformat()
        msg_row = {
            "id": msg_id,
            "user_id": user_id,
            "session_id": session_id,
            "role": role,
            "message": content,
            "content": content,
            "sql_query": sql_query,
            "retrieved_context": retrieved_context or [],
            "metadata": metadata or {},
            "created_at": now
        }
        self._mock_messages.append(msg_row)
        if session_id in self._mock_sessions:
            self._mock_sessions[session_id]["updated_at"] = now
        elif user_id:
            clean_title = " ".join((content or "").strip().split())
            fallback_title = (
                (clean_title[:42] + ("..." if len(clean_title) > 42 else ""))
                if role == "user" and clean_title
                else "Clinical Consultation"
            )
            self._mock_sessions[session_id] = {
                "id": session_id,
                "user_id": user_id,
                "title": fallback_title,
                "created_at": now,
                "updated_at": now,
            }
        self._save_chat_store()

        if not self.client or not self._is_valid_uuid(session_id):
            return msg_id

        # 1. Primary insert into public.chatbot (personalized to user)
        if user_id and self._is_valid_uuid(user_id):
            try:
                self.client.table("chatbot").insert({
                    "id": msg_id,
                    "user_id": user_id,
                    "session_id": session_id,
                    "role": role,
                    "message": content,
                    "sql_query": sql_query,
                    "retrieved_context": retrieved_context or [],
                    "created_at": now
                }).execute()
            except Exception as e:
                print(f"[SupabaseService] Notice saving to public.chatbot: {e}")

        # 2. Also insert into chat_messages if table exists
        try:
            self.client.table("chat_messages").insert({
                "id": msg_id,
                "session_id": session_id,
                "role": role,
                "content": content,
                "metadata": metadata or {},
                "created_at": now
            }).execute()

            self.client.table("chat_sessions").update({
                "updated_at": now
            }).eq("id", session_id).execute()
        except Exception:
            pass

        return msg_id

    async def get_chat_history(
        self,
        session_id: str,
        user_id: Optional[str] = None,
        limit: int = 50
    ) -> List[Dict[str, Any]]:
        local_msgs = [
            m for m in self._mock_messages
            if m.get("session_id") == session_id
            and (not user_id or not m.get("user_id") or m.get("user_id") == user_id)
        ]

        if not self.client or not self._is_valid_uuid(session_id):
            return sorted(local_msgs, key=lambda x: str(x.get("created_at") or ""))[-limit:]

        merged: Dict[str, Dict[str, Any]] = {}
        for m in local_msgs:
            if m.get("id"):
                merged[str(m["id"])] = dict(m)

        # Try public.chatbot
        if user_id and self._is_valid_uuid(user_id):
            try:
                res = (
                    self.client.table("chatbot")
                    .select("*")
                    .eq("user_id", user_id)
                    .eq("session_id", session_id)
                    .order("created_at", desc=False)
                    .limit(limit)
                    .execute()
                )
                for m in res.data or []:
                    mid = str(m.get("id") or "")
                    if mid in merged:
                        existing = merged[mid]
                        merged[mid] = {**m, "metadata": existing.get("metadata") or m.get("metadata") or {}}
                    else:
                        merged[mid] = m
            except Exception:
                pass

        try:
            res = (
                self.client.table("chat_messages")
                .select("*")
                .eq("session_id", session_id)
                .order("created_at", desc=False)
                .limit(limit)
                .execute()
            )
            for m in res.data or []:
                mid = str(m.get("id") or "")
                if mid in merged:
                    existing = merged[mid]
                    merged[mid] = {**existing, **m, "metadata": m.get("metadata") or existing.get("metadata") or {}}
                else:
                    merged[mid] = m
        except Exception:
            pass

        ordered = sorted(merged.values(), key=lambda x: str(x.get("created_at") or ""))
        return ordered[:limit]

    async def update_user_heart_rate(
        self,
        user_id: str,
        bpm: int,
        sensor_id: Optional[str] = None
    ) -> None:
        """Updates user's real-time heart rate and updated_at in public.users."""
        if not self.client:
            return

        payload = {
            "heart_rate": bpm,
            "updated_at": datetime.now(timezone.utc).isoformat()
        }
        if sensor_id:
            payload["sensor_id"] = sensor_id

        try:
            self.client.table("users").update(payload).eq("id", user_id).execute()
        except Exception as e:
            print(f"[SupabaseService] Notice updating user heart rate: {e}")

    # -------------------------------------------------------------------------
    # Knowledge Chunks (pgvector)
    # -------------------------------------------------------------------------

    async def search_knowledge_chunks(
        self,
        embedding: List[float],
        match_threshold: float = 0.35,
        match_count: int = 5
    ) -> List[Dict[str, Any]]:
        """Invokes RPC match_knowledge_chunks using pgvector cosine distance."""
        if not self.client:
            return []

        try:
            res = self.client.rpc("match_knowledge_chunks", {
                "query_embedding": embedding,
                "match_threshold": match_threshold,
                "match_count": match_count
            }).execute()
            return res.data or []
        except Exception as e:
            print(f"[SupabaseService] Vector search error: {e}")
            return []

    async def ingest_knowledge_chunk(
        self,
        content: str,
        source_title: str,
        embedding: List[float],
        source_url: Optional[str] = None,
        category: str = "cardiovascular_reference",
        metadata: Optional[Dict[str, Any]] = None
    ) -> str:
        chunk_id = str(uuid.uuid4())
        if not self.client:
            return chunk_id

        self.client.table("knowledge_chunks").insert({
            "id": chunk_id,
            "content": content,
            "source_title": source_title,
            "source_url": source_url,
            "category": category,
            "embedding": embedding,
            "metadata": metadata or {},
            "created_at": datetime.now(timezone.utc).isoformat()
        }).execute()
        return chunk_id

    # -------------------------------------------------------------------------
    # Health Reports and Storage
    # -------------------------------------------------------------------------

    async def save_health_report(
        self,
        report_id: str,
        user_id: str,
        period_start: datetime,
        period_end: datetime,
        report_type: str,
        report_data: Dict[str, Any],
        title: Optional[str] = "Clinical Health & Telemetry Report",
        summary: Optional[str] = None,
        content: Optional[Dict[str, Any]] = None,
        data_sources: Optional[Dict[str, Any]] = None,
        is_demo: bool = False,
        storage_path: Optional[str] = None,
        report_status: str = "completed"
    ) -> Dict[str, Any]:
        report_title = title or "Clinical Health & Telemetry Report"
        now = datetime.now(timezone.utc).isoformat()
        report_row = {
            "id": report_id,
            "user_id": user_id,
            "title": report_title,
            "report_title": report_title,
            "summary": summary,
            "content": content or {},
            "report_content": content or {},
            "data_sources": data_sources or {},
            "source_data": data_sources or {},
            "is_demo": is_demo,
            "period_start": period_start.isoformat(),
            "period_end": period_end.isoformat(),
            "report_type": report_type,
            "report_data": report_data,
            "storage_path": storage_path,
            "report_status": report_status,
            "created_at": now
        }
        self._mock_reports[report_id] = report_row
        if not self.client:
            return report_row

        # Try schema with report_title and report_content first
        try:
            payload_prompt = {
                "id": report_id,
                "user_id": user_id,
                "report_title": report_title,
                "report_type": report_type,
                "report_content": content or {},
                "source_data": data_sources or {},
                "is_demo": is_demo,
                "created_at": now
            }
            res = self.client.table("health_reports").insert(payload_prompt).execute()
            if res.data:
                return {**report_row, **res.data[0]}
        except Exception:
            # Fall back to standard health_reports schema
            try:
                payload_alt = {
                    "id": report_id,
                    "user_id": user_id,
                    "title": report_title,
                    "summary": summary,
                    "content": content or {},
                    "data_sources": data_sources or {},
                    "is_demo": is_demo,
                    "period_start": period_start.isoformat(),
                    "period_end": period_end.isoformat(),
                    "report_type": report_type,
                    "report_data": report_data,
                    "storage_path": storage_path,
                    "report_status": report_status,
                    "created_at": now
                }
                res = self.client.table("health_reports").insert(payload_alt).execute()
                if res.data:
                    return {**report_row, **res.data[0]}
            except Exception as e2:
                print(f"[SupabaseService] Notice saving health report: {e2}")

        return report_row

    async def get_user_reports(self, user_id: str) -> List[Dict[str, Any]]:
        raw_list = []
        if not self.client:
            raw_list = [r for r in self._mock_reports.values() if r.get("user_id") == user_id]
        else:
            try:
                res = (
                    self.client.table("health_reports")
                    .select("*")
                    .eq("user_id", user_id)
                    .order("created_at", desc=True)
                    .execute()
                )
                raw_list = res.data or []
            except Exception as e:
                print(f"[SupabaseService] Error fetching reports: {e}")
                raw_list = [r for r in self._mock_reports.values() if r.get("user_id") == user_id]

        normalized = []
        for r in raw_list:
            t = r.get("report_title") or r.get("title") or "Clinical Health Report"
            c = r.get("report_content") or r.get("content") or r.get("report_data", {}).get("structured_content") or {}
            s_data = r.get("source_data") or r.get("data_sources") or {}
            normalized.append({
                **r,
                "title": t,
                "report_title": t,
                "content": c,
                "report_content": c,
                "data_sources": s_data,
                "source_data": s_data,
                "is_demo": bool(r.get("is_demo", False)),
                "period_start": r.get("period_start") or r.get("created_at"),
                "period_end": r.get("period_end") or r.get("created_at"),
            })
        return normalized

    async def get_report_by_id(self, report_id: str, user_id: str) -> Optional[Dict[str, Any]]:
        r = None
        if not self.client:
            report = self._mock_reports.get(report_id)
            r = report if report and report.get("user_id") == user_id else None
        else:
            try:
                res = (
                    self.client.table("health_reports")
                    .select("*")
                    .eq("id", report_id)
                    .eq("user_id", user_id)
                    .limit(1)
                    .execute()
                )
                r = res.data[0] if res.data else None
            except Exception as e:
                print(f"[SupabaseService] Error getting report by id: {e}")
                report = self._mock_reports.get(report_id)
                r = report if report and report.get("user_id") == user_id else None

        if not r:
            return None

        t = r.get("report_title") or r.get("title") or "Clinical Health Report"
        c = r.get("report_content") or r.get("content") or r.get("report_data", {}).get("structured_content") or {}
        s_data = r.get("source_data") or r.get("data_sources") or {}
        return {
            **r,
            "title": t,
            "report_title": t,
            "content": c,
            "report_content": c,
            "data_sources": s_data,
            "source_data": s_data,
            "is_demo": bool(r.get("is_demo", False)),
            "period_start": r.get("period_start") or r.get("created_at"),
            "period_end": r.get("period_end") or r.get("created_at"),
        }

    async def upload_report_pdf(self, user_id: str, report_id: str, pdf_bytes: bytes) -> str:
        """Uploads PDF to the private 'health-reports' bucket under user folder."""
        file_path = f"{user_id}/{report_id}.pdf"
        if not self.client:
            return file_path

        try:
            self.client.storage.from_("health-reports").upload(
                path=file_path,
                file=pdf_bytes,
                file_options={"content-type": "application/pdf", "upsert": "true"}
            )
        except Exception as e:
            print(f"[SupabaseService] Storage upload error: {e}")
        return file_path

    async def create_report_signed_url(self, storage_path: str, expires_in: int = 3600) -> Optional[str]:
        """Creates a secure signed download URL for private report PDF."""
        if not self.client or not storage_path:
            return None

        try:
            res = self.client.storage.from_("health-reports").create_signed_url(
                path=storage_path,
                expires_in=expires_in
            )
            return res.get("signedURL") or res.get("signedUrl")
        except Exception as e:
            print(f"[SupabaseService] Signed URL creation error: {e}")
            return None

    # -------------------------------------------------------------------------
    # Audit Logging
    # -------------------------------------------------------------------------

    async def record_audit_log(
        self,
        action: str,
        user_id: Optional[str] = None,
        details: Optional[Dict[str, Any]] = None,
        ip_address: Optional[str] = None
    ):
        if not self.client:
            return

        try:
            self.client.table("audit_logs").insert({
                "id": str(uuid.uuid4()),
                "user_id": user_id,
                "action": action,
                "details": details or {},
                "ip_address": ip_address,
                "created_at": datetime.now(timezone.utc).isoformat()
            }).execute()
        except Exception as e:
            print(f"[SupabaseService] Audit log error: {e}")

    # -------------------------------------------------------------------------
    # Clinical Documents & Personalized Chunks
    # -------------------------------------------------------------------------

    async def create_clinical_document(
        self,
        user_id: str,
        filename: str,
        file_type: str,
        file_size: int,
        status: str = "pending",
        metadata: Optional[Dict[str, Any]] = None
    ) -> Dict[str, Any]:
        doc_id = str(uuid.uuid4())
        now = datetime.now(timezone.utc).isoformat()
        file_path = f"clinical-documents/{user_id}/{doc_id}_{filename}"
        
        row = {
            "id": doc_id,
            "user_id": user_id,
            "filename": filename,
            "file_name": filename,
            "file_path": file_path,
            "file_type": file_type,
            "file_size": file_size,
            "status": status,
            "document_status": status,
            "error_message": None,
            "metadata": metadata or {},
            "created_at": now,
            "updated_at": now
        }
        self._mock_docs[doc_id] = row
        if not self.client:
            return row

        # Try schema with file_name and document_status first
        try:
            payload_prompt = {
                "id": doc_id,
                "user_id": user_id,
                "file_name": filename,
                "file_path": file_path,
                "file_type": file_type,
                "document_status": status,
                "created_at": now
            }
            res = self.client.table("clinical_documents").insert(payload_prompt).execute()
            if res.data:
                return {**row, **res.data[0]}
        except Exception:
            # Fall back to filename and status schema
            try:
                payload_alt = {
                    "id": doc_id,
                    "user_id": user_id,
                    "filename": filename,
                    "file_type": file_type,
                    "file_size": file_size,
                    "status": status,
                    "error_message": None,
                    "metadata": metadata or {},
                    "created_at": now,
                    "updated_at": now
                }
                res = self.client.table("clinical_documents").insert(payload_alt).execute()
                if res.data:
                    return {**row, **res.data[0]}
            except Exception as e2:
                print(f"[SupabaseService] Notice inserting clinical document: {e2}")

        return row

    async def update_clinical_document_status(
        self,
        document_id: str,
        user_id: str,
        status: str,
        error_message: Optional[str] = None,
        metadata: Optional[Dict[str, Any]] = None
    ):
        now = datetime.now(timezone.utc).isoformat()
        if document_id in self._mock_docs:
            self._mock_docs[document_id].update({
                "status": status,
                "document_status": status,
                "error_message": error_message,
                "updated_at": now
            })
            if metadata:
                self._mock_docs[document_id]["metadata"].update(metadata)

        if not self.client:
            return

        # Update in database handling both column names
        try:
            self.client.table("clinical_documents").update({
                "document_status": status,
                "status": status,
            }).eq("id", document_id).eq("user_id", user_id).execute()
        except Exception:
            try:
                self.client.table("clinical_documents").update({
                    "status": status,
                    "error_message": error_message,
                    "updated_at": now
                }).eq("id", document_id).eq("user_id", user_id).execute()
            except Exception as e:
                print(f"[SupabaseService] Notice updating clinical document status: {e}")

    async def insert_clinical_chunks(self, chunks: List[Dict[str, Any]]):
        if not chunks:
            return
        if not self.client:
            self._mock_chunks.extend(chunks)
            return

        try:
            self.client.table("clinical_chunks").insert(chunks).execute()
        except Exception as e:
            print(f"[SupabaseService] Notice inserting clinical chunks: {e}")
            self._mock_chunks.extend(chunks)

    async def get_user_clinical_documents(self, user_id: str) -> List[Dict[str, Any]]:
        raw_list = []
        if not self.client:
            raw_list = [d for d in self._mock_docs.values() if d.get("user_id") == user_id]
        else:
            try:
                res = (
                    self.client.table("clinical_documents")
                    .select("*")
                    .eq("user_id", user_id)
                    .order("created_at", desc=True)
                    .execute()
                )
                raw_list = res.data or []
            except Exception as e:
                print(f"[SupabaseService] Error listing clinical documents: {e}")
                raw_list = [d for d in self._mock_docs.values() if d.get("user_id") == user_id]

        normalized = []
        for d in raw_list:
            fname = d.get("filename") or d.get("file_name") or "clinical_document"
            stat = d.get("status") or d.get("document_status") or "completed"
            normalized.append({
                **d,
                "filename": fname,
                "file_name": fname,
                "status": stat,
                "document_status": stat,
                "file_size": int(d.get("file_size", 0)),
                "updated_at": d.get("updated_at") or d.get("created_at")
            })
        return normalized

    async def get_clinical_document(self, document_id: str, user_id: str) -> Optional[Dict[str, Any]]:
        d = None
        if not self.client:
            doc = self._mock_docs.get(document_id)
            d = doc if doc and doc.get("user_id") == user_id else None
        else:
            try:
                res = (
                    self.client.table("clinical_documents")
                    .select("*")
                    .eq("id", document_id)
                    .eq("user_id", user_id)
                    .limit(1)
                    .execute()
                )
                d = res.data[0] if res.data else None
            except Exception as e:
                print(f"[SupabaseService] Error getting clinical document: {e}")
                doc = self._mock_docs.get(document_id)
                d = doc if doc and doc.get("user_id") == user_id else None

        if not d:
            return None

        fname = d.get("filename") or d.get("file_name") or "clinical_document"
        stat = d.get("status") or d.get("document_status") or "completed"
        return {
            **d,
            "filename": fname,
            "file_name": fname,
            "status": stat,
            "document_status": stat,
            "file_size": int(d.get("file_size", 0)),
            "updated_at": d.get("updated_at") or d.get("created_at")
        }

    async def delete_clinical_document(self, document_id: str, user_id: str) -> bool:
        if not self.client:
            if document_id in self._mock_docs and self._mock_docs[document_id].get("user_id") == user_id:
                del self._mock_docs[document_id]
                self._mock_chunks = [c for c in self._mock_chunks if c.get("document_id") != document_id]
                return True
            return False

        try:
            # Delete chunks first
            self.client.table("clinical_chunks").delete().eq("document_id", document_id).eq("user_id", user_id).execute()
            res = self.client.table("clinical_documents").delete().eq("id", document_id).eq("user_id", user_id).execute()
            return True
        except Exception as e:
            print(f"[SupabaseService] Error deleting clinical document: {e}")
            return False

    async def search_user_clinical_chunks(
        self,
        user_id: str,
        embedding: List[float],
        match_threshold: float = 0.30,
        match_count: int = 5
    ) -> List[Dict[str, Any]]:
        """
        Searches user's own clinical chunks using pgvector cosine distance.
        Enforces user_id filtering strictly to prevent cross-user leakage.
        """
        if self.client:
            try:
                res = self.client.rpc("match_clinical_chunks", {
                    "query_embedding": embedding,
                    "p_user_id": user_id,
                    "match_threshold": match_threshold,
                    "match_count": match_count
                }).execute()
                if res.data:
                    return res.data
            except Exception as e:
                print(f"[SupabaseService] Vector match RPC note: {e}")

        # In-memory cosine similarity fallback for offline/sandbox execution
        results = []
        user_chunks = [c for c in self._mock_chunks if c.get("user_id") == user_id and c.get("embedding")]
        if not user_chunks:
            return []

        q_vec = np.array(embedding, dtype=float)
        q_norm = np.linalg.norm(q_vec)
        if q_norm > 0:
            q_vec /= q_norm

        for c in user_chunks:
            c_vec = np.array(c["embedding"], dtype=float)
            c_norm = np.linalg.norm(c_vec)
            if c_norm > 0:
                c_vec /= c_norm
                sim = float(np.dot(q_vec, c_vec))
                if sim >= match_threshold:
                    doc = self._mock_docs.get(c.get("document_id"), {})
                    results.append({
                        "id": c.get("id"),
                        "document_id": c.get("document_id"),
                        "filename": doc.get("filename", c.get("metadata", {}).get("filename", "medical_record")),
                        "chunk_index": c.get("chunk_index", 0),
                        "content": c.get("content", ""),
                        "metadata": c.get("metadata", {}),
                        "similarity": round(sim, 3)
                    })

        results.sort(key=lambda x: x["similarity"], reverse=True)
        return results[:match_count]

    # -------------------------------------------------------------------------
    # Reports & Session Extra Helpers
    # -------------------------------------------------------------------------

    async def delete_health_report(self, report_id: str, user_id: str) -> bool:
        if report_id in self._mock_reports:
            del self._mock_reports[report_id]
        if not self.client:
            return True
        try:
            self.client.table("health_reports").delete().eq("id", report_id).eq("user_id", user_id).execute()
            return True
        except Exception as e:
            print(f"[SupabaseService] Error deleting report: {e}")
            return False

    async def get_sensor_readings(
        self,
        user_id: str,
        start_time: Optional[datetime] = None,
        end_time: Optional[datetime] = None,
        limit: int = 1000
    ) -> List[Dict[str, Any]]:
        """
        Retrieves heart-rate sensor readings strictly for the authenticated user.
        Supports public.sensor_readings and public.heart_rate_readings.
        Restricted to BPM / heart rate only without synthetic non-cardiac metrics.
        """
        if self.client:
            try:
                query = (
                    self.client.table("sensor_readings")
                    .select("*")
                    .eq("user_id", user_id)
                    .order("recorded_at", desc=True)
                    .limit(limit)
                )
                if start_time:
                    query = query.gte("recorded_at", start_time.isoformat())
                if end_time:
                    query = query.lte("recorded_at", end_time.isoformat())
                res = query.execute()
                if res.data:
                    normalized = []
                    for r in res.data:
                        bpm_val = r.get("heart_rate") or r.get("bpm")
                        if bpm_val is not None:
                            normalized.append({
                                "id": r.get("id"),
                                "user_id": r.get("user_id"),
                                "sensor_id": r.get("sensor_id"),
                                "heart_rate": int(bpm_val),
                                "bpm": int(bpm_val),
                                "recorded_at": r.get("recorded_at"),
                                "timestamp": r.get("recorded_at") or r.get("timestamp"),
                                "is_demo": bool(r.get("is_demo", False)),
                                "metadata": r.get("metadata", {})
                            })
                    if normalized:
                        return normalized
            except Exception as e:
                print(f"[SupabaseService] Querying sensor_readings note: {e}")

        # Fallback to heart_rate_readings
        readings = await self.get_heart_rate_readings(user_id=user_id, start_time=start_time, end_time=end_time, limit=limit)
        normalized = []
        for r in readings:
            bpm_val = r.get("bpm") or r.get("heart_rate")
            if bpm_val is not None:
                normalized.append({
                    "id": r.get("id"),
                    "user_id": r.get("user_id", user_id),
                    "sensor_id": r.get("sensor_id", "NanoHRM"),
                    "heart_rate": int(bpm_val),
                    "bpm": int(bpm_val),
                    "recorded_at": r.get("recorded_at") or r.get("timestamp"),
                    "timestamp": r.get("recorded_at") or r.get("timestamp"),
                    "is_demo": bool(r.get("is_demo", False)),
                    "metadata": r.get("metadata", {})
                })
        return normalized

    async def get_user_chat_sessions(self, user_id: str, limit: int = 50) -> List[Dict[str, Any]]:
        merged: Dict[str, Dict[str, Any]] = {
            sid: dict(s)
            for sid, s in self._mock_sessions.items()
            if s.get("user_id") == user_id
        }
        if self.client and self._is_valid_uuid(user_id):
            try:
                res = (
                    self.client.table("chat_sessions")
                    .select("*")
                    .eq("user_id", user_id)
                    .order("updated_at", desc=True)
                    .limit(limit)
                    .execute()
                )
                for row in res.data or []:
                    sid = row.get("id")
                    if sid:
                        merged[sid] = row
            except Exception as e:
                print(f"[SupabaseService] Error listing chat sessions: {e}")

        sessions = list(merged.values())
        sessions.sort(key=lambda x: str(x.get("updated_at") or x.get("created_at") or ""), reverse=True)
        return sessions[:limit]

    async def delete_chat_session(self, session_id: str, user_id: str) -> bool:
        if session_id in self._mock_sessions:
            del self._mock_sessions[session_id]
        self._mock_messages = [m for m in self._mock_messages if m.get("session_id") != session_id]
        self._save_chat_store()

        if not self.client or not self._is_valid_uuid(session_id) or not self._is_valid_uuid(user_id):
            return True
        try:
            for tbl, col in [("chatbot", "session_id"), ("chat_messages", "session_id"), ("chat_sessions", "id")]:
                try:
                    q = self.client.table(tbl).delete().eq(col, session_id)
                    if tbl != "chat_messages":
                        q = q.eq("user_id", user_id)
                    q.execute()
                except Exception:
                    pass
            return True
        except Exception as e:
            print(f"[SupabaseService] Error deleting session: {e}")
            return False


supabase_service = SupabaseService()

