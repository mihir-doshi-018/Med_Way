"""
Heart Rate Readings & Analytics API Router.
Supports buffered batch uploads and deterministic statistical analytics.
"""

from datetime import datetime, timedelta, timezone
from typing import Optional
from fastapi import APIRouter, Depends, HTTPException, status

from backend.models.heart_rate_models import (
    HeartRateAnalyticsRequest,
    HeartRateBatchIngestRequest,
    HeartRateBatchIngestResponse,
    HeartRateMetrics,
)
from backend.security.authentication import AuthenticatedUser, get_current_user
from backend.services.analytics_service import analytics_service
from backend.services.supabase_service import supabase_service

router = APIRouter(prefix="/heart-rate", tags=["Heart Rate"])


@router.post("/batch", response_model=HeartRateBatchIngestResponse)
async def batch_ingest_readings(
    request: HeartRateBatchIngestRequest,
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Ingests batched heart-rate readings buffered locally in Flutter during offline periods.
    Guarantees user isolation and deduplication.
    """
    if not request.readings:
        return HeartRateBatchIngestResponse(
            ingested_count=0,
            skipped_count=0,
            message="No readings provided."
        )

    readings_data = [r.model_dump(mode="json") for r in request.readings]
    res = await supabase_service.batch_insert_heart_rate_readings(
        user_id=current_user.user_id,
        readings=readings_data
    )

    await supabase_service.record_audit_log(
        action="batch_heart_rate_ingest",
        user_id=current_user.user_id,
        details={"count": len(readings_data), "ingested": res["ingested"]}
    )

    return HeartRateBatchIngestResponse(
        ingested_count=res["ingested"],
        skipped_count=res["skipped"],
        session_id=request.readings[0].measurement_session_id,
        message=f"Successfully processed {res['ingested']} readings."
    )


@router.post("/analyze", response_model=HeartRateMetrics)
async def analyze_heart_rate(
    request: HeartRateAnalyticsRequest,
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Computes statistical heart rate metrics across custom or preset periods.
    """
    now = datetime.now(timezone.utc)
    start_time: Optional[datetime] = request.period_start
    end_time: Optional[datetime] = request.period_end or now

    if request.preset_period:
        preset = request.preset_period.lower()
        if preset == "today":
            start_time = now.replace(hour=0, minute=0, second=0, microsecond=0)
        elif preset == "yesterday":
            start_time = (now - timedelta(days=1)).replace(hour=0, minute=0, second=0, microsecond=0)
            end_time = now.replace(hour=0, minute=0, second=0, microsecond=0)
        elif preset == "7days":
            start_time = now - timedelta(days=7)
        elif preset == "30days":
            start_time = now - timedelta(days=30)

    if not start_time:
        start_time = now - timedelta(days=7)

    readings = await supabase_service.get_heart_rate_readings(
        user_id=current_user.user_id,
        start_time=start_time,
        end_time=end_time,
        limit=5000
    )

    metrics = analytics_service.compute_metrics(
        readings=readings,
        period_start=start_time,
        period_end=end_time
    )

    return metrics

