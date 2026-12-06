"""
Pydantic models for Personalized Clinical Report Generation and Retrieval.
"""

from datetime import datetime, timezone
from typing import Any, Dict, List, Optional
from pydantic import BaseModel, Field


class ReportGenerateRequest(BaseModel):
    report_type: str = Field(
        default="weekly",
        description="daily | weekly | monthly | custom"
    )
    period_start: Optional[datetime] = None
    period_end: Optional[datetime] = None
    device_id: Optional[str] = "Arduino Nano BLE (NanoHRM)"
    include_ai_explanation: bool = True
    is_demo: bool = False


class HealthReportResponse(BaseModel):
    id: str
    user_id: str
    period_start: datetime
    period_end: datetime
    report_type: str
    title: Optional[str] = "Clinical Health & Telemetry Report"
    summary: Optional[str] = None
    content: Dict[str, Any] = Field(default_factory=dict)
    data_sources: Dict[str, Any] = Field(default_factory=dict)
    is_demo: bool = False
    report_data: Dict[str, Any] = Field(default_factory=dict)
    storage_path: Optional[str] = None
    download_url: Optional[str] = None
    report_status: str = "completed"
    created_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))


class HealthReportListResponse(BaseModel):
    reports: List[HealthReportResponse]
    total_count: int
