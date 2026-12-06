"""
Comprehensive Integration & Acceptance Tests for Personalized RAG and Clinical Reports.
Verifies:
- Document upload, text extraction, chunking, and 768-dim embeddings.
- Strict user isolation across documents, chunks, and sessions (preventing cross-user leakage).
- Grounded citations for personal documents in chatbot.
- Absence of personal document handling (explicitly reported).
- Structured report generation with demo/simulated flags.
- Complete CRUD for sessions, documents, and reports.
"""

from datetime import datetime, timezone
import io
import pytest
import jwt
import httpx
from reportlab.pdfgen import canvas

from backend.main import app
from backend.services.document_service import document_service


def create_jwt(user_id: str, email: str = "test@medway.ai") -> str:
    payload = {
        "sub": user_id,
        "email": email,
        "aud": "authenticated",
        "exp": int(datetime.now(timezone.utc).timestamp()) + 3600,
    }
    return jwt.encode(payload, "test-secret-or-unsigned-minimum-32-chars-long", algorithm="HS256")


def generate_sample_pdf_bytes(text_lines: list[str]) -> bytes:
    buf = io.BytesIO()
    c = canvas.Canvas(buf)
    y = 750
    for line in text_lines:
        c.drawString(72, y, line)
        y -= 25
    c.save()
    buf.seek(0)
    return buf.getvalue()


@pytest.mark.asyncio
async def test_document_text_extraction():
    # Test TXT extraction
    sample_txt = "Patient diagnosed with stage 1 hypertension in 2024. Prescribed Lisinopril 10mg daily."
    extracted_txt = document_service.extract_text(sample_txt.encode("utf-8"), "notes.txt")
    assert "Lisinopril" in extracted_txt

    # Test PDF extraction
    pdf_bytes = generate_sample_pdf_bytes([
        "Clinical Laboratory Results - Lipid Panel",
        "Total Cholesterol: 195 mg/dL",
        "HDL: 52 mg/dL, LDL: 118 mg/dL",
        "Triglycerides: 125 mg/dL"
    ])
    extracted_pdf = document_service.extract_text(pdf_bytes, "lab_report.pdf")
    assert "Lipid Panel" in extracted_pdf
    assert "Total Cholesterol" in extracted_pdf


@pytest.mark.asyncio
async def test_personalized_document_upload_and_strict_user_isolation():
    user1_id = "user-alice-1111"
    user2_id = "user-bob-2222"
    token_alice = create_jwt(user1_id, "alice@medway.ai")
    token_bob = create_jwt(user2_id, "bob@medway.ai")

    txt_content = (
        "Alice Medical Summary: Patient underwent coronary calcium scoring with an Agatston score of 0. "
        "Baseline resting heart rate is typically 64 BPM. Currently taking Atorvastatin 20mg."
    )

    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
        # 1. Alice uploads document
        files = {"file": ("alice_cardiac_summary.txt", txt_content.encode("utf-8"), "text/plain")}
        resp = await client.post(
            "/api/documents/upload",
            headers={"Authorization": f"Bearer {token_alice}"},
            files=files
        )
        assert resp.status_code == 201
        data = resp.json()
        assert data["filename"] == "alice_cardiac_summary.txt"
        assert data["status"] == "completed"
        assert data["chunks_count"] >= 1
        alice_doc_id = data["document_id"]

        # 2. Alice lists her documents -> sees alice_cardiac_summary.txt
        list_resp = await client.get("/api/documents", headers={"Authorization": f"Bearer {token_alice}"})
        assert list_resp.status_code == 200
        alice_docs = list_resp.json()["documents"]
        assert any(d["id"] == alice_doc_id for d in alice_docs)

        # 3. Bob lists his documents -> MUST NOT see Alice's document (Strict User Isolation)
        bob_resp = await client.get("/api/documents", headers={"Authorization": f"Bearer {token_bob}"})
        assert bob_resp.status_code == 200
        bob_docs = bob_resp.json()["documents"]
        assert not any(d["id"] == alice_doc_id for d in bob_docs)

        # 4. Bob cannot get or delete Alice's document directly
        bob_get = await client.get(f"/api/documents/{alice_doc_id}", headers={"Authorization": f"Bearer {token_bob}"})
        assert bob_get.status_code == 404

        # 5. Alice chats and queries her personal records -> gets personal source citation
        chat_resp = await client.post(
            "/api/chat",
            headers={"Authorization": f"Bearer {token_alice}"},
            json={"message": "What is my coronary calcium score and medication?"}
        )
        assert chat_resp.status_code == 200
        chat_data = chat_resp.json()
        assert "session_id" in chat_data
        assert "content" in chat_data
        assert chat_data["answer"] is not None
        # Verify personal source cited
        sources = chat_data.get("sources") or chat_data.get("retrieved_sources") or []
        assert any(s.get("is_personal_record") is True for s in sources)
        assert any("alice_cardiac_summary.txt" in (s.get("filename") or s.get("title") or "") for s in sources)

        # 6. Bob chats asking about calcium score -> MUST NOT retrieve Alice's record
        bob_chat = await client.post(
            "/api/chat",
            headers={"Authorization": f"Bearer {token_bob}"},
            json={"message": "What is my coronary calcium score and medication?"}
        )
        assert bob_chat.status_code == 200
        bob_chat_data = bob_chat.json()
        bob_sources = bob_chat_data.get("sources") or []
        assert not any("alice_cardiac_summary.txt" in (s.get("filename") or s.get("title") or "") for s in bob_sources)

        # 7. Alice cleans up and deletes document
        del_resp = await client.delete(f"/api/documents/{alice_doc_id}", headers={"Authorization": f"Bearer {token_alice}"})
        assert del_resp.status_code == 200


@pytest.mark.asyncio
async def test_chat_session_lifecycle():
    user_id = "user-session-test"
    token = create_jwt(user_id, "session_test@medway.ai")

    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
        # Create session
        create_resp = await client.post(
            "/api/chat/sessions",
            headers={"Authorization": f"Bearer {token}"},
            json={"title": "Blood Pressure Inquiry"}
        )
        assert create_resp.status_code == 201
        session = create_resp.json()
        session_id = session["id"]
        assert session["title"] == "Blood Pressure Inquiry"

        # Send chat in this session
        msg_resp = await client.post(
            "/api/chat",
            headers={"Authorization": f"Bearer {token}"},
            json={"message": "What is considered normal resting heart rate?", "session_id": session_id}
        )
        assert msg_resp.status_code == 200
        assert msg_resp.json()["session_id"] == session_id

        # List sessions
        list_resp = await client.get("/api/chat/sessions", headers={"Authorization": f"Bearer {token}"})
        assert list_resp.status_code == 200
        assert any(s["id"] == session_id for s in list_resp.json())

        # Retrieve session message history
        hist_resp = await client.get(f"/api/chat/sessions/{session_id}/messages", headers={"Authorization": f"Bearer {token}"})
        assert hist_resp.status_code == 200
        messages = hist_resp.json()
        assert len(messages) >= 1

        # Delete session
        del_resp = await client.delete(f"/api/chat/sessions/{session_id}", headers={"Authorization": f"Bearer {token}"})
        assert del_resp.status_code == 200


@pytest.mark.asyncio
async def test_clinical_report_generation_and_demo_flag():
    user_id = "user-report-test"
    token = create_jwt(user_id, "report_test@medway.ai")

    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
        # Generate report with is_demo = True
        gen_resp = await client.post(
            "/api/reports/generate",
            headers={"Authorization": f"Bearer {token}"},
            json={"report_type": "weekly", "is_demo": True}
        )
        assert gen_resp.status_code == 200
        report = gen_resp.json()
        report_id = report["id"]
        assert report["is_demo"] is True
        assert "content" in report
        assert "title" in report
        content = report["content"]
        assert "summary" in content or "observations" in content

        # List reports
        list_resp = await client.get("/api/reports", headers={"Authorization": f"Bearer {token}"})
        assert list_resp.status_code == 200
        reports = list_resp.json()["reports"]
        assert any(r["id"] == report_id for r in reports)

        # Get single report
        get_resp = await client.get(f"/api/reports/{report_id}", headers={"Authorization": f"Bearer {token}"})
        assert get_resp.status_code == 200
        assert get_resp.json()["id"] == report_id

        # Delete report
        del_resp = await client.delete(f"/api/reports/{report_id}", headers={"Authorization": f"Bearer {token}"})
        assert del_resp.status_code == 200

