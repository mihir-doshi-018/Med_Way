"""
Unit Tests for Heart Rate Analytics Engine.
"""

from datetime import datetime, timedelta, timezone
from backend.services.analytics_service import AnalyticsService


def test_empty_readings_metrics():
    service = AnalyticsService()
    now = datetime.now(timezone.utc)
    metrics = service.compute_metrics([], period_start=now - timedelta(days=1), period_end=now)

    assert metrics.total_readings == 0
    assert metrics.valid_readings_count == 0
    assert metrics.average_bpm is None
    assert metrics.median_bpm is None
    assert len(metrics.quality_limitations) > 0


def test_normal_readings_metrics():
    service = AnalyticsService()
    now = datetime.now(timezone.utc)
    readings = [
        {"bpm": 70, "recorded_at": (now - timedelta(minutes=40)).isoformat(), "quality_status": "valid"},
        {"bpm": 75, "recorded_at": (now - timedelta(minutes=30)).isoformat(), "quality_status": "valid"},
        {"bpm": 80, "recorded_at": (now - timedelta(minutes=20)).isoformat(), "quality_status": "valid"},
        {"bpm": 85, "recorded_at": (now - timedelta(minutes=10)).isoformat(), "quality_status": "valid"},
    ]

    metrics = service.compute_metrics(readings, period_start=now - timedelta(hours=1), period_end=now)

    assert metrics.total_readings == 4
    assert metrics.valid_readings_count == 4
    assert metrics.invalid_or_noisy_count == 0
    assert metrics.average_bpm == 77.5
    assert metrics.median_bpm == 77.5
    assert metrics.min_bpm == 70
    assert metrics.max_bpm == 85
    assert metrics.resting_hr_estimate is not None


def test_elevated_and_low_episodes():
    service = AnalyticsService()
    now = datetime.now(timezone.utc)
    readings = [
        # Normal
        {"bpm": 72, "recorded_at": (now - timedelta(minutes=60)).isoformat(), "quality_status": "valid"},
        # Sustained elevated >100
        {"bpm": 110, "recorded_at": (now - timedelta(minutes=50)).isoformat(), "quality_status": "valid"},
        {"bpm": 115, "recorded_at": (now - timedelta(minutes=45)).isoformat(), "quality_status": "valid"},
        {"bpm": 120, "recorded_at": (now - timedelta(minutes=40)).isoformat(), "quality_status": "valid"},
        # Normal
        {"bpm": 75, "recorded_at": (now - timedelta(minutes=30)).isoformat(), "quality_status": "valid"},
        # Sustained low <60
        {"bpm": 55, "recorded_at": (now - timedelta(minutes=20)).isoformat(), "quality_status": "valid"},
        {"bpm": 52, "recorded_at": (now - timedelta(minutes=15)).isoformat(), "quality_status": "valid"},
        {"bpm": 50, "recorded_at": (now - timedelta(minutes=10)).isoformat(), "quality_status": "valid"},
    ]

    metrics = service.compute_metrics(readings, period_start=now - timedelta(hours=2), period_end=now)

    assert metrics.valid_readings_count == 8
    assert len(metrics.episodes) == 2
    types = [e.pattern_type for e in metrics.episodes]
    assert "elevated" in types
    assert "low" in types
    assert metrics.time_above_100_bpm_minutes > 0
    assert metrics.time_below_60_bpm_minutes > 0


def test_invalid_readings_filtering():
    service = AnalyticsService()
    now = datetime.now(timezone.utc)
    readings = [
        {"bpm": 10, "recorded_at": (now - timedelta(minutes=30)).isoformat(), "quality_status": "valid"}, # Out of range
        {"bpm": 290, "recorded_at": (now - timedelta(minutes=20)).isoformat(), "quality_status": "valid"}, # Out of range
        {"bpm": 78, "recorded_at": (now - timedelta(minutes=10)).isoformat(), "quality_status": "valid"},
        {"bpm": 82, "recorded_at": now.isoformat(), "quality_status": "invalid"}, # Flagged invalid
    ]

    metrics = service.compute_metrics(readings, period_start=now - timedelta(hours=1), period_end=now)

    assert metrics.total_readings == 4
    assert metrics.valid_readings_count == 1
    assert metrics.invalid_or_noisy_count == 3
    assert metrics.average_bpm == 78.0
    assert len(metrics.quality_limitations) > 0

