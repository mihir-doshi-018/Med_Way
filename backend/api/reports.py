"""
Clinical Heart Rate & Personalized Medical Reports API Router.
Generates ReportLab PDFs, uploads to private Supabase Storage, and issues secure signed URLs.
Supports structured JSON report sections, document findings synthesis, and demo flags.
"""

import os
from datetime import datetime, timedelta, timezone
from typing import List, Optional
from fastapi import APIRouter, Depends, HTTPException, status
from fastapi.responses import Response

from backend.models.report_models import (
    HealthReportListResponse,
    HealthReportResponse,
    ReportGenerateRequest,
)
from backend.security.authentication import AuthenticatedUser, get_current_user, get_optional_user
from backend.security.authorization import enforce_ownership
from backend.services.report_service import report_service
from backend.services.supabase_service import supabase_service

REPORTS_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "reports_storage")
os.makedirs(REPORTS_DIR, exist_ok=True)

router = APIRouter(prefix="/reports", tags=["Reports"])


@router.post("/generate", response_model=HealthReportResponse)
async def generate_report_endpoint(
    request: ReportGenerateRequest,
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Executes full clinical report generation pipeline:
    Clinical Documents + Sensor Readings -> Analytics Engine -> LLM Structured Synthesis -> ReportLab PDF -> Supabase Private Storage.
    """
    now = datetime.now(timezone.utc)
    period_end = request.period_end or now
    period_start = request.period_start

    if not period_start:
        if request.report_type == "daily":
            period_start = period_end - timedelta(days=1)
        elif request.report_type == "monthly":
            period_start = period_end - timedelta(days=30)
        else:  # weekly default
            period_start = period_end - timedelta(days=7)

    patient_name = current_user.email.split("@")[0].capitalize() or "Authenticated User"

    # 1. Generate PDF and Structured Content
    pdf_bytes, report_data, report_id = await report_service.generate_report_pdf(
        user_id=current_user.user_id,
        patient_name=patient_name,
        period_start=period_start,
        period_end=period_end,
        report_type=request.report_type,
        device_info=request.device_id or "Arduino Nano BLE (NanoHRM) + DFRobot PPG",
        include_ai_explanation=request.include_ai_explanation,
        is_demo=request.is_demo,
    )
    structured_content = report_data.get("structured_content", {})
    effective_is_demo = report_data.get("is_demo", request.is_demo)

    # 2. Save local PDF cache & Upload to Private Storage
    local_pdf_path = os.path.join(REPORTS_DIR, f"{report_id}.pdf")
    with open(local_pdf_path, "wb") as f:
        f.write(pdf_bytes)

    storage_path = await supabase_service.upload_report_pdf(
        user_id=current_user.user_id,
        report_id=report_id,
        pdf_bytes=pdf_bytes,
    )

    # 3. Create Signed URL or fallback direct download path
    signed_url = await supabase_service.create_report_signed_url(
        storage_path=storage_path,
        expires_in=7200  # 2 hours valid
    )
    effective_download_url = signed_url or f"/api/reports/{report_id}/download"

    # 4. Save metadata in health_reports table
    report_title = structured_content.get("title", f"Clinical {request.report_type.capitalize()} Health Report")
    report_summary = structured_content.get("summary", "")
    data_sources = {
        "source_records": structured_content.get("source_records", []),
        "device_info": request.device_id,
        "is_demo": effective_is_demo
    }

    await supabase_service.save_health_report(
        report_id=report_id,
        user_id=current_user.user_id,
        period_start=period_start,
        period_end=period_end,
        report_type=request.report_type,
        report_data=report_data,
        title=report_title,
        summary=report_summary,
        content=structured_content,
        data_sources=data_sources,
        is_demo=effective_is_demo,
        storage_path=storage_path,
        report_status="completed"
    )

    # 5. Record Audit Log
    await supabase_service.record_audit_log(
        action="generate_report",
        user_id=current_user.user_id,
        details={
            "report_id": report_id,
            "type": request.report_type,
            "is_demo": effective_is_demo
        }
    )

    return HealthReportResponse(
        id=report_id,
        user_id=current_user.user_id,
        period_start=period_start,
        period_end=period_end,
        report_type=request.report_type,
        title=report_title,
        summary=report_summary,
        content=structured_content,
        data_sources=data_sources,
        is_demo=effective_is_demo,
        report_data=report_data,
        storage_path=storage_path,
        download_url=effective_download_url,
        report_status="completed",
        created_at=now,
    )


@router.get("", response_model=HealthReportListResponse)
async def list_user_reports(
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """Lists all clinical reports belonging to the authenticated user."""
    reports_raw = await supabase_service.get_user_reports(current_user.user_id)
    report_responses = []

    for r in reports_raw:
        storage_path = r.get("storage_path")
        signed_url = None
        if storage_path:
            signed_url = await supabase_service.create_report_signed_url(storage_path)
        effective_download_url = signed_url or f"/api/reports/{r['id']}/download"

        p_start = r.get("period_start")
        p_end = r.get("period_end")
        c_at = r.get("created_at")

        report_responses.append(
            HealthReportResponse(
                id=r["id"],
                user_id=r["user_id"],
                period_start=datetime.fromisoformat(p_start) if isinstance(p_start, str) else (p_start or datetime.now(timezone.utc)),
                period_end=datetime.fromisoformat(p_end) if isinstance(p_end, str) else (p_end or datetime.now(timezone.utc)),
                report_type=r.get("report_type", "weekly"),
                title=r.get("title") or r.get("report_data", {}).get("structured_content", {}).get("title") or "Clinical Health Report",
                summary=r.get("summary") or r.get("report_data", {}).get("structured_content", {}).get("summary"),
                content=r.get("content") or r.get("report_data", {}).get("structured_content") or {},
                data_sources=r.get("data_sources") or {},
                is_demo=bool(r.get("is_demo", False)),
                report_data=r.get("report_data", {}),
                storage_path=storage_path,
                download_url=effective_download_url,
                report_status=r.get("report_status", "completed"),
                created_at=datetime.fromisoformat(c_at) if isinstance(c_at, str) else (c_at or datetime.now(timezone.utc)),
            )
        )

    return HealthReportListResponse(
        reports=report_responses,
        total_count=len(report_responses)
    )


@router.get("/{report_id}", response_model=HealthReportResponse)
async def get_report_by_id(
    report_id: str,
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """Retrieves a specific report with an authenticated download link."""
    r = await supabase_service.get_report_by_id(report_id, current_user.user_id)
    if not r:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Report with ID '{report_id}' was not found or access denied."
        )

    enforce_ownership(r["user_id"], current_user.user_id, "Report")

    storage_path = r.get("storage_path")
    signed_url = None
    if storage_path:
        signed_url = await supabase_service.create_report_signed_url(storage_path)
    effective_download_url = signed_url or f"/api/reports/{r['id']}/download"

    p_start = r.get("period_start")
    p_end = r.get("period_end")
    c_at = r.get("created_at")

    return HealthReportResponse(
        id=r["id"],
        user_id=r["user_id"],
        period_start=datetime.fromisoformat(p_start) if isinstance(p_start, str) else (p_start or datetime.now(timezone.utc)),
        period_end=datetime.fromisoformat(p_end) if isinstance(p_end, str) else (p_end or datetime.now(timezone.utc)),
        report_type=r.get("report_type", "weekly"),
        title=r.get("title") or r.get("report_data", {}).get("structured_content", {}).get("title") or "Clinical Health Report",
        summary=r.get("summary") or r.get("report_data", {}).get("structured_content", {}).get("summary"),
        content=r.get("content") or r.get("report_data", {}).get("structured_content") or {},
        data_sources=r.get("data_sources") or {},
        is_demo=bool(r.get("is_demo", False)),
        report_data=r.get("report_data", {}),
        storage_path=storage_path,
        download_url=effective_download_url,
        report_status=r.get("report_status", "completed"),
        created_at=datetime.fromisoformat(c_at) if isinstance(c_at, str) else (c_at or datetime.now(timezone.utc)),
    )


@router.delete("/{report_id}", status_code=status.HTTP_200_OK)
async def delete_report_endpoint(
    report_id: str,
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Deletes a clinical health report and removes metadata from Supabase.
    """
    report = await supabase_service.get_report_by_id(report_id, current_user.user_id)
    if not report:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Report with ID '{report_id}' was not found or access denied."
        )

    enforce_ownership(report["user_id"], current_user.user_id, "Report")

    success = await supabase_service.delete_health_report(report_id, current_user.user_id)
    if not success:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to delete health report."
        )

    await supabase_service.record_audit_log(
        action="delete_report",
        user_id=current_user.user_id,
        details={"report_id": report_id}
    )

    return {"success": True, "message": "Health report deleted successfully."}


@router.get("/{report_id}/download")
async def download_report_pdf(
    report_id: str,
    user: Optional[AuthenticatedUser] = Depends(get_optional_user)
):
    """
    Directly downloads the PDF for a clinical health report.
    Checks local cached PDF storage first, then generates or fetches if required.
    """
    local_path = os.path.join(REPORTS_DIR, f"{report_id}.pdf")
    if os.path.exists(local_path):
        with open(local_path, "rb") as f:
            pdf_bytes = f.read()
        return Response(
            content=pdf_bytes,
            media_type="application/pdf",
            headers={"Content-Disposition": f'attachment; filename="MedWay_Health_Report_{report_id[:8]}.pdf"'}
        )

    # Fallback to Supabase / On-the-fly Generation
    user_id = user.user_id if user else "00000000-0000-0000-0000-000000000002"
    now = datetime.now(timezone.utc)
    pdf_bytes, _, _ = await report_service.generate_report_pdf(
        user_id=user_id,
        patient_name="Patient",
        period_start=now - timedelta(days=1),
        period_end=now,
        report_type="daily",
        include_ai_explanation=False,
        is_demo=False
    )
    with open(local_path, "wb") as f:
        f.write(pdf_bytes)

    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={"Content-Disposition": f'attachment; filename="MedWay_Health_Report_{report_id[:8]}.pdf"'}
    )
