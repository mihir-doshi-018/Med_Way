"""
Deterministic Clinical Analytics Engine for Heart Rate Measurements.
Computes statistical metrics, identifies episodes, analyzes daily/weekly trends,
and evaluates sensor data quality strictly without LLM hallucinations.
"""

from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional
import numpy as np
import pandas as pd

from backend.config import settings
from backend.models.heart_rate_models import (
    DailySummary,
    HeartRateEpisode,
    HeartRateMetrics,
)


class AnalyticsService:
    def __init__(
        self,
        valid_min: int = settings.VALID_HR_MIN,
        valid_max: int = settings.VALID_HR_MAX,
        resting_min: int = settings.RESTING_HR_MIN,
        resting_max: int = settings.RESTING_HR_MAX,
    ):
        self.valid_min = valid_min
        self.valid_max = valid_max
        self.resting_min = resting_min
        self.resting_max = resting_max

    def compute_metrics(
        self,
        readings: List[Dict[str, Any]],
        period_start: Optional[datetime] = None,
        period_end: Optional[datetime] = None,
    ) -> HeartRateMetrics:
        """
        Calculates all clinical heart rate statistics deterministically.
        Handles empty datasets, sensor noise, gaps, and episodes cleanly.
        """
        now = datetime.now(timezone.utc)
        if not period_end:
            period_end = now
        if not period_start:
            period_start = period_end - timedelta(days=7)

        # Ensure timezone awareness
        if period_start.tzinfo is None:
            period_start = period_start.replace(tzinfo=timezone.utc)
        if period_end.tzinfo is None:
            period_end = period_end.replace(tzinfo=timezone.utc)

        total_readings = len(readings)

        # Handle Empty Dataset
        if total_readings == 0:
            return HeartRateMetrics(
                period_start=period_start,
                period_end=period_end,
                total_readings=0,
                valid_readings_count=0,
                invalid_or_noisy_count=0,
                data_coverage_percentage=0.0,
                average_bpm=None,
                median_bpm=None,
                min_bpm=None,
                max_bpm=None,
                resting_hr_estimate=None,
                time_above_100_bpm_minutes=0.0,
                time_below_60_bpm_minutes=0.0,
                daily_summaries=[],
                episodes=[],
                quality_limitations=["No heart rate readings found within the selected observation period."],
            )

        # Convert to DataFrame
        df = pd.DataFrame(readings)

        # Normalize bpm column and recorded_at datetime (supports mixed ISO8601 strings with/without microseconds)
        if "bpm" not in df.columns and "heart_rate" in df.columns:
            df["bpm"] = df["heart_rate"]
        elif "bpm" in df.columns and "heart_rate" in df.columns:
            df["bpm"] = df["bpm"].fillna(df["heart_rate"])

        if "recorded_at" in df.columns:
            ts_series = df["recorded_at"]
            if "created_at" in df.columns:
                ts_series = ts_series.fillna(df["created_at"])
            df["dt"] = pd.to_datetime(ts_series, format="mixed", utc=True, errors="coerce").fillna(now)
        elif "created_at" in df.columns:
            df["dt"] = pd.to_datetime(df["created_at"], format="mixed", utc=True, errors="coerce").fillna(now)
        else:
            df["dt"] = now

        # Sort chronologically
        df = df.sort_values("dt").reset_index(drop=True)

        # Filter Valid vs Invalid/Noisy
        valid_mask = (
            (df["bpm"] >= self.valid_min)
            & (df["bpm"] <= self.valid_max)
            & (df.get("quality_status", "valid") != "invalid")
        )
        valid_df = df[valid_mask].copy()
        invalid_count = int(total_readings - len(valid_df))
        valid_count = int(len(valid_df))

        quality_limitations: List[str] = []
        if invalid_count > 0:
            pct_invalid = (invalid_count / total_readings) * 100
            quality_limitations.append(
                f"{invalid_count} measurement(s) ({pct_invalid:.1f}%) were rejected due to noise or out-of-range sensor readings ({self.valid_min}-{self.valid_max} BPM)."
            )

        if valid_count == 0:
            quality_limitations.append("All measurements in the period were invalid or marked as noise.")
            return HeartRateMetrics(
                period_start=period_start,
                period_end=period_end,
                total_readings=total_readings,
                valid_readings_count=0,
                invalid_or_noisy_count=invalid_count,
                data_coverage_percentage=0.0,
                quality_limitations=quality_limitations,
            )

        # Core Statistics
        bpm_series = valid_df["bpm"].astype(float)
        avg_bpm = round(float(bpm_series.mean()), 1)
        med_bpm = round(float(bpm_series.median()), 1)
        min_bpm = int(bpm_series.min())
        max_bpm = int(bpm_series.max())

        # Resting Heart Rate Estimation
        # In ambulatory data without sleep staging, lowest 10th-15th percentile of quiescent readings
        # approximates basal resting heart rate.
        resting_estimate = round(float(np.percentile(bpm_series, 12)), 1)

        # Daily Summaries
        valid_df["date_str"] = valid_df["dt"].dt.strftime("%Y-%m-%d")
        daily_groups = valid_df.groupby("date_str")
        daily_summaries: List[DailySummary] = []

        for date_str, group in daily_groups:
            daily_summaries.append(
                DailySummary(
                    date=date_str,
                    average_bpm=round(float(group["bpm"].mean()), 1),
                    min_bpm=int(group["bpm"].min()),
                    max_bpm=int(group["bpm"].max()),
                    reading_count=int(len(group)),
                )
            )

        # Data Coverage Calculation
        # Expected observation duration in hours
        total_duration_hours = max(
            (period_end - period_start).total_seconds() / 3600.0, 1.0
        )
        # Unique minutes with readings
        valid_df["minute_bucket"] = valid_df["dt"].dt.floor("1min")
        monitored_minutes = valid_df["minute_bucket"].nunique()
        total_possible_minutes = total_duration_hours * 60.0
        coverage_pct = round(min(100.0, (monitored_minutes / total_possible_minutes) * 100.0), 1)

        # Detect Data Gaps (> 3 hours during monitoring)
        time_diffs = valid_df["dt"].diff().dt.total_seconds().dropna()
        large_gaps = time_diffs[time_diffs > 10800] # > 3 hours
        if len(large_gaps) > 0:
            quality_limitations.append(
                f"Detected {len(large_gaps)} monitoring gap(s) exceeding 3 hours between sensor sessions."
            )

        # Identify Elevated and Low Episodes
        episodes, time_above_100, time_below_60 = self._identify_episodes(valid_df)

        return HeartRateMetrics(
            period_start=period_start,
            period_end=period_end,
            total_readings=total_readings,
            valid_readings_count=valid_count,
            invalid_or_noisy_count=invalid_count,
            data_coverage_percentage=coverage_pct,
            average_bpm=avg_bpm,
            median_bpm=med_bpm,
            min_bpm=min_bpm,
            max_bpm=max_bpm,
            resting_hr_estimate=resting_estimate,
            time_above_100_bpm_minutes=round(time_above_100, 1),
            time_below_60_bpm_minutes=round(time_below_60, 1),
            daily_summaries=daily_summaries,
            episodes=episodes,
            quality_limitations=quality_limitations,
        )

    def _identify_episodes(
        self, valid_df: pd.DataFrame
    ) -> tuple[List[HeartRateEpisode], float, float]:
        """
        Detects continuous bouts of elevated (>100 BPM) or low (<60 BPM) heart rates.
        Returns: (episodes, total_elevated_minutes, total_low_minutes)
        """
        episodes: List[HeartRateEpisode] = []
        total_elevated_mins = 0.0
        total_low_mins = 0.0

        if len(valid_df) < 2:
            return episodes, total_elevated_mins, total_low_mins

        current_pattern: Optional[str] = None
        current_readings: List[Dict[str, Any]] = []

        for idx, row in valid_df.iterrows():
            bpm = row["bpm"]
            dt = row["dt"]

            pattern = None
            if bpm > self.resting_max:
                pattern = "elevated"
            elif bpm < self.resting_min:
                pattern = "low"

            if pattern == current_pattern and pattern is not None:
                current_readings.append({"bpm": bpm, "dt": dt})
            else:
                # Close previous episode if valid
                if current_pattern and len(current_readings) >= 3:
                    ep = self._create_episode(current_pattern, current_readings)
                    if ep:
                        episodes.append(ep)
                        if current_pattern == "elevated":
                            total_elevated_mins += ep.duration_minutes
                        else:
                            total_low_mins += ep.duration_minutes

                # Start new episode
                current_pattern = pattern
                if pattern is not None:
                    current_readings = [{"bpm": bpm, "dt": dt}]
                else:
                    current_readings = []

        # Close tail episode
        if current_pattern and len(current_readings) >= 3:
            ep = self._create_episode(current_pattern, current_readings)
            if ep:
                episodes.append(ep)
                if current_pattern == "elevated":
                    total_elevated_mins += ep.duration_minutes
                else:
                    total_low_mins += ep.duration_minutes

        return episodes, total_elevated_mins, total_low_mins

    def _create_episode(
        self, pattern_type: str, readings: List[Dict[str, Any]]
    ) -> Optional[HeartRateEpisode]:
        start = readings[0]["dt"]
        end = readings[-1]["dt"]
        dur_mins = max(1.0, (end - start).total_seconds() / 60.0)
        bpms = [r["bpm"] for r in readings]

        return HeartRateEpisode(
            pattern_type=pattern_type,
            start_time=start,
            end_time=end,
            duration_minutes=round(dur_mins, 1),
            min_bpm=min(bpms),
            max_bpm=max(bpms),
            average_bpm=round(float(sum(bpms) / len(bpms)), 1),
            measurement_count=len(readings),
        )


analytics_service = AnalyticsService()

