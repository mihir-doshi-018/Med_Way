"""
Health Check and Diagnostics Endpoint.
"""

from datetime import datetime, timezone
from fastapi import APIRouter
from backend.config import settings
from backend.services.supabase_service import supabase_service

router = APIRouter(tags=["Health"])


@router.get("/health")
async def health_check():
    """Returns system status, Supabase connection status, and service health."""
    return {
        "status": "healthy",
        "service": "Healthcare AI Monitoring Backend",
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "supabase_connected": supabase_service.is_connected,
        "llm_provider": "configured" if settings.LLM_API_KEY else "deterministic_fallback",
        "embedding_dimension": settings.EMBEDDING_DIMENSION,
    }

