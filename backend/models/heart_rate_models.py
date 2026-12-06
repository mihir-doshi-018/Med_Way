"""
Pydantic models for Heart Rate Readings and Statistical Analytics.
"""

from datetime import datetime
from typing import Any, Dict, List, Optional
from pydantic import BaseModel, Field, field_validator


class HeartRateReadingCreate(BaseModel):
    bpm: int = Field(..., ge=30, le=240, description="Measured beats per minute")
    recorded_at: datetime = Field(..., description="UTC ISO-8601 timestamp")
    source: str = Field(default="ble_sensor", description="Source device/adapter")
    device_id: Optional[str] = Field(default="NanoHRM", description="Unique device ID")
    measurement_session_id: Optional[str] = None
    quality_status: str = Field(default="valid", description="valid | noisy | suspect | invalid")
    metadata: Dict[str, Any] = Field(default_factory=dict)

    @field_validator("bpm")
    @classmethod
    def validate_bpm_range(cls, v: int) -> int:
        if v < 30 or v > 240:
            raise ValueError(f"Heart rate {v} BPM is physiologically outside valid range (30-240)")
        return v


class HeartRateBatchIngestRequest(BaseModel):
    readings: List[HeartRateReadingCreate] = Field(..., min_length=1)


class HeartRateBatchIngestResponse(BaseModel):
    ingested_count: int
    skipped_count: int
    session_id: Optional[str] = None
    message: str


class HeartRateAnalyticsRequest(BaseModel):
    period_start: Optional[datetime] = None
    period_end: Optional[datetime] = None
    preset_period: Optional[str] = Field(
        default=None,
        description="today | yesterday | 7days | 30days | custom"
    )


class DailySummary(BaseModel):
    date: str
    average_bpm: float
    min_bpm: int
    max_bpm: int
    reading_count: int


class HeartRateEpisode(BaseModel):
    pattern_type: str = Field(..., description="elevated | low")
    start_time: datetime
    end_time: datetime
    duration_minutes: float
    min_bpm: int
    max_bpm: int
    average_bpm: float
    measurement_count: int


class HeartRateMetrics(BaseModel):
    period_start: datetime
    period_end: datetime
    total_readings: int
    valid_readings_count: int
    invalid_or_noisy_count: int
    data_coverage_percentage: float
    average_bpm: Optional[float] = None
    median_bpm: Optional[float] = None
    min_bpm: Optional[int] = None
    max_bpm: Optional[int] = None
    resting_hr_estimate: Optional[float] = None
    time_above_100_bpm_minutes: float = 0.0
    time_below_60_bpm_minutes: float = 0.0
    daily_summaries: List[DailySummary] = Field(default_factory=list)
    episodes: List[HeartRateEpisode] = Field(default_factory=list)
    quality_limitations: List[str] = Field(default_factory=list)

