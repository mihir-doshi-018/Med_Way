"""
FastAPI End-to-End API Route Tests using httpx.AsyncClient.
"""

from datetime import datetime, timezone
import pytest
import httpx
import jwt
from backend.main import app


def create_test_jwt(user_id: str = "test-user-1234", email: str = "patient@example.com") -> str:
    """Generates an unexpired JWT token for testing."""
    payload = {
        "sub": user_id,
        "email": email,
        "aud": "authenticated",
        "exp": int(datetime.now(timezone.utc).timestamp()) + 3600,
    }
    return jwt.encode(payload, "test-secret-or-unsigned-minimum-32-chars-long", algorithm="HS256")


@pytest.mark.asyncio
async def test_health_endpoint():
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
        response = await client.get("/api/health")
        assert response.status_code == 200
        data = response.json()
        assert data["status"] == "healthy"
        assert "service" in data


@pytest.mark.asyncio
async def test_chat_unauthorized():
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
        response = await client.post("/api/chat", json={"message": "What is my BPM?"})
        assert response.status_code == 401


@pytest.mark.asyncio
async def test_chat_authorized():
    token = create_test_jwt()
    headers = {"Authorization": f"Bearer {token}"}
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
        response = await client.post(
            "/api/chat",
            headers=headers,
            json={"message": "What is resting heart rate?"}
        )
        assert response.status_code == 200
        data = response.json()
        assert "content" in data
        assert data["role"] == "assistant"
        assert data["intent"] in ["personalized_clinical_rag", "clinical_rag", "semantic_medical", "hybrid", "structured_hr"]


@pytest.mark.asyncio
async def test_heart_rate_analyze_authorized():
    token = create_test_jwt()
    headers = {"Authorization": f"Bearer {token}"}
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
        response = await client.post(
            "/api/heart-rate/analyze",
            headers=headers,
            json={"preset_period": "today"}
        )
        assert response.status_code == 200
        data = response.json()
        assert "total_readings" in data
        assert "data_coverage_percentage" in data


@pytest.mark.asyncio
async def test_report_generate_authorized():
    token = create_test_jwt()
    headers = {"Authorization": f"Bearer {token}"}
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://test") as client:
        response = await client.post(
            "/api/reports/generate",
            headers=headers,
            json={"report_type": "weekly", "include_ai_explanation": False}
        )
        assert response.status_code == 200
        data = response.json()
        assert "id" in data
        assert data["report_type"] == "weekly"
        assert data["report_status"] == "completed"
