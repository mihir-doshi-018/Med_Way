"""
Unit Tests for ReportLab PDF Report Generation.
"""

import pytest
from datetime import datetime, timedelta, timezone
from backend.services.report_service import report_service


@pytest.mark.asyncio
async def test_generate_pdf_report():
    user_id = "test-user-uuid"
    patient_name = "Jane Doe"
    now = datetime.now(timezone.utc)
    start = now - timedelta(days=7)

    pdf_bytes, report_data, report_id = await report_service.generate_report_pdf(
        user_id=user_id,
        patient_name=patient_name,
        period_start=start,
        period_end=now,
        report_type="weekly",
        include_ai_explanation=False,
    )

    assert pdf_bytes is not None
    assert len(pdf_bytes) > 1000 # Valid PDF file size
    assert pdf_bytes.startswith(b"%PDF") # Valid PDF header
    assert report_id is not None
    assert report_data["patient_name"] == patient_name

