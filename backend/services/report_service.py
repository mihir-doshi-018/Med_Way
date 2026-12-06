"""
Professional Clinical Heart Rate & Personalized Medical PDF Report Generator using ReportLab and Matplotlib.
Implements structured clinical sections, embeds statistical trend charts,
synthesizes patient's uploaded clinical documents, and handles simulated/demo flags.
"""

from datetime import datetime, timezone
import io
import os
import tempfile
from typing import Any, Dict, List, Optional, Tuple
import uuid

if "MPLCONFIGDIR" not in os.environ:
    os.environ["MPLCONFIGDIR"] = os.path.join(tempfile.gettempdir(), "mplconfig")
    os.makedirs(os.environ["MPLCONFIGDIR"], exist_ok=True)

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from reportlab.lib import colors
from reportlab.lib.pagesizes import letter
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.lib.units import inch
from reportlab.platypus import (
    HRFlowable,
    Image,
    KeepTogether,
    PageBreak,
    Paragraph,
    SimpleDocTemplate,
    Spacer,
    Table,
    TableStyle,
)

from backend.models.heart_rate_models import HeartRateMetrics
from backend.services.analytics_service import analytics_service
from backend.services.llm_service import llm_service
from backend.services.supabase_service import supabase_service


class ReportService:
    def __init__(self):
        self.styles = getSampleStyleSheet()
        self._setup_custom_styles()

    def _setup_custom_styles(self):
        self.title_style = ParagraphStyle(
            "ReportTitle",
            parent=self.styles["Heading1"],
            fontSize=20,
            leading=24,
            textColor=colors.HexColor("#1A365D"),  # Deep Navy
            fontName="Helvetica-Bold",
            spaceAfter=4,
        )
        self.subtitle_style = ParagraphStyle(
            "ReportSubtitle",
            parent=self.styles["Normal"],
            fontSize=10,
            leading=13,
            textColor=colors.HexColor("#4A5568"),
            spaceAfter=10,
        )
        self.demo_banner_style = ParagraphStyle(
            "ReportDemoBanner",
            parent=self.styles["Normal"],
            fontSize=9.5,
            leading=13,
            textColor=colors.HexColor("#9B2C2C"),
            fontName="Helvetica-Bold",
            alignment=1,  # Center
        )
        self.h2_style = ParagraphStyle(
            "ReportH2",
            parent=self.styles["Heading2"],
            fontSize=12,
            leading=15,
            textColor=colors.HexColor("#2B6CB0"),
            fontName="Helvetica-Bold",
            spaceBefore=8,
            spaceAfter=4,
        )
        self.body_style = ParagraphStyle(
            "ReportBody",
            parent=self.styles["Normal"],
            fontSize=9,
            leading=12.5,
            textColor=colors.HexColor("#2D3748"),
            spaceAfter=4,
        )
        self.bullet_style = ParagraphStyle(
            "ReportBullet",
            parent=self.styles["Normal"],
            fontSize=8.5,
            leading=11.5,
            textColor=colors.HexColor("#2D3748"),
            leftIndent=12,
            spaceAfter=3,
        )
        self.disclaimer_style = ParagraphStyle(
            "ReportDisclaimer",
            parent=self.styles["Normal"],
            fontSize=7.5,
            leading=10,
            textColor=colors.HexColor("#718096"),
            fontName="Helvetica-Oblique",
        )

    async def generate_report_pdf(
        self,
        user_id: str,
        patient_name: str,
        period_start: datetime,
        period_end: datetime,
        report_type: str = "weekly",
        device_info: str = "Arduino Nano BLE (NanoHRM) + DFRobot PPG Sensor",
        include_ai_explanation: bool = True,
        is_demo: bool = False,
    ) -> Tuple[bytes, Dict[str, Any], str]:
        """
        Generates clinical PDF report synthesizing documents and telemetry.
        Returns: (pdf_bytes, report_data_dict, report_id)
        """
        report_id = str(uuid.uuid4())

        # 1. Fetch sensor readings from Database
        readings = await supabase_service.get_sensor_readings(
            user_id=user_id,
            start_time=period_start,
            end_time=period_end,
            limit=5000
        )

        effective_is_demo = is_demo
        # If no real readings and is_demo flag requested, provide realistic simulated heart rate data
        if not readings and is_demo:
            effective_is_demo = True
            # Generate simulated baseline readings
            readings = [
                {"timestamp": period_start.isoformat(), "bpm": 72, "signal_quality": "good"},
                {"timestamp": period_end.isoformat(), "bpm": 76, "signal_quality": "good"},
            ]
        elif not readings:
            # Check if any readings exist at all for user
            all_user_readings = await supabase_service.get_sensor_readings(user_id=user_id, limit=5)
            if not all_user_readings:
                effective_is_demo = is_demo or False

        # 2. Fetch User's Clinical Documents
        user_docs = await supabase_service.get_user_clinical_documents(user_id=user_id)
        completed_docs = [d for d in user_docs if d.get("status") == "completed"]

        # 3. Compute Deterministic Statistical Metrics
        metrics: HeartRateMetrics = analytics_service.compute_metrics(
            readings=readings,
            period_start=period_start,
            period_end=period_end,
        )

        # 4. Synthesize Structured Clinical Report via LLM / Deterministic Generator
        structured_content = await llm_service.generate_structured_clinical_report(
            patient_name=patient_name,
            report_type=report_type,
            period_start=period_start.strftime("%Y-%m-%d"),
            period_end=period_end.strftime("%Y-%m-%d"),
            personal_documents=completed_docs,
            sensor_readings=readings,
            is_demo=effective_is_demo,
        )

        # 5. Generate Trend Chart Image
        chart_buffer = self._generate_trend_chart(metrics, readings)

        # 6. Build PDF Document
        pdf_buffer = io.BytesIO()
        doc = SimpleDocTemplate(
            pdf_buffer,
            pagesize=letter,
            rightMargin=36,
            leftMargin=36,
            topMargin=36,
            bottomMargin=36,
        )

        story = []

        # SECTION 1: HEADER & TITLE
        story.append(Paragraph("MEDWAY CLINICAL HEALTH & TELEMETRY REPORT", self.title_style))
        story.append(
            Paragraph(
                f"Personalized Clinical Assessment & Ambulatory Telemetry • Type: {report_type.upper()}",
                self.subtitle_style
            )
        )
        story.append(HRFlowable(width="100%", thickness=1.5, color=colors.HexColor("#2B6CB0"), spaceAfter=8))

        # DEMO / SIMULATION BANNER IF APPLICABLE
        if effective_is_demo:
            demo_table = Table(
                [[Paragraph("⚠️ NOTICE: THIS REPORT CONTAINS DEMONSTRATION / SIMULATED SENSOR DATA FOR EVALUATION PURPOSES", self.demo_banner_style)]],
                colWidths=[7.2 * inch]
            )
            demo_table.setStyle(TableStyle([
                ("BACKGROUND", (0, 0), (-1, -1), colors.HexColor("#FFF5F5")),
                ("BOX", (0, 0), (-1, -1), 1, colors.HexColor("#E53E3E")),
                ("TOPPADDING", (0, 0), (-1, -1), 4),
                ("BOTTOMPADDING", (0, 0), (-1, -1), 4),
            ]))
            story.append(demo_table)
            story.append(Spacer(1, 8))

        # SECTION 2: PATIENT, PERIOD & DEVICE INFORMATION
        doc_count_str = f"{len(completed_docs)} Document(s) Synthesized" if completed_docs else "No Uploaded Documents"
        info_data = [
            [
                Paragraph("<b>Patient Name:</b>", self.body_style),
                Paragraph(patient_name or "Registered Patient", self.body_style),
                Paragraph("<b>Report ID:</b>", self.body_style),
                Paragraph(report_id[:13] + "...", self.body_style),
            ],
            [
                Paragraph("<b>Observation Period:</b>", self.body_style),
                Paragraph(f"{period_start.strftime('%Y-%m-%d')} to {period_end.strftime('%Y-%m-%d')}", self.body_style),
                Paragraph("<b>Generated On:</b>", self.body_style),
                Paragraph(datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC"), self.body_style),
            ],
            [
                Paragraph("<b>Monitoring Hardware:</b>", self.body_style),
                Paragraph(device_info, self.body_style),
                Paragraph("<b>Clinical Records:</b>", self.body_style),
                Paragraph(doc_count_str, self.body_style),
            ]
        ]
        info_table = Table(info_data, colWidths=[1.4 * inch, 2.3 * inch, 1.3 * inch, 2.2 * inch])
        info_table.setStyle(TableStyle([
            ("BACKGROUND", (0, 0), (-1, -1), colors.HexColor("#F7FAFC")),
            ("BOX", (0, 0), (-1, -1), 0.5, colors.HexColor("#E2E8F0")),
            ("INNERGRID", (0, 0), (-1, -1), 0.5, colors.HexColor("#EDF2F7")),
            ("TOPPADDING", (0, 0), (-1, -1), 3),
            ("BOTTOMPADDING", (0, 0), (-1, -1), 3),
        ]))
        story.append(info_table)
        story.append(Spacer(1, 10))

        # SECTION 3: EXECUTIVE SUMMARY
        story.append(Paragraph("1. Executive Summary", self.h2_style))
        summary_text = structured_content.get("summary") or "Comprehensive clinical summary synthesized across records and vitals."
        story.append(Paragraph(summary_text, self.body_style))
        story.append(Spacer(1, 6))

        # SECTION 4: DOCUMENT FINDINGS (Personalized RAG)
        story.append(Paragraph("2. Clinical Document Findings & Medical History", self.h2_style))
        doc_findings = structured_content.get("document_findings") or "No personal clinical documents available."
        story.append(Paragraph(doc_findings, self.body_style))
        story.append(Spacer(1, 6))

        # SECTION 5: SENSOR TELEMETRY & STATISTICAL METRICS
        story.append(Paragraph("3. Quantitative Vitals & Heart Rate Metrics", self.h2_style))
        stats_data = [
            ["Metric", "Recorded Value", "Standard Adult Reference", "Interpretation"],
            ["Average Heart Rate", f"{metrics.average_bpm or 'N/A'} BPM", "60 - 100 BPM (Resting)", "Normative Range" if (metrics.average_bpm and 60 <= metrics.average_bpm <= 100) else "Evaluate Context"],
            ["Median Heart Rate", f"{metrics.median_bpm or 'N/A'} BPM", "60 - 100 BPM", "Central Distribution"],
            ["Minimum Recorded BPM", f"{metrics.min_bpm or 'N/A'} BPM", "> 50 BPM (Normal sleep/rest)", "Nadir Observed"],
            ["Maximum Recorded BPM", f"{metrics.max_bpm or 'N/A'} BPM", "< 180 BPM (Exercise dependent)", "Peak Observed"],
            ["Resting Heart Rate (Est.)", f"{metrics.resting_hr_estimate or 'N/A'} BPM", "60 - 100 BPM", "Basal Quiescent Proxy"],
            ["Time Above 100 BPM", f"{metrics.time_above_100_bpm_minutes} mins", "Contextual", "Exertion / Sympathetic Activation"],
            ["Data Coverage", f"{metrics.data_coverage_percentage}%", "> 70% Desirable", "Ambulatory Reliability Index"],
        ]
        stats_table = Table(stats_data, colWidths=[2.1 * inch, 1.4 * inch, 1.9 * inch, 1.8 * inch])
        stats_table.setStyle(TableStyle([
            ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#2B6CB0")),
            ("TEXTCOLOR", (0, 0), (-1, 0), colors.white),
            ("FONTNAME", (0, 0), (-1, 0), "Helvetica-Bold"),
            ("FONTSIZE", (0, 0), (-1, -1), 8),
            ("GRID", (0, 0), (-1, -1), 0.5, colors.HexColor("#CBD5E0")),
            ("ROWBACKGROUNDS", (0, 1), (-1, -1), [colors.white, colors.HexColor("#F7FAFC")]),
            ("TOPPADDING", (0, 0), (-1, -1), 2.5),
            ("BOTTOMPADDING", (0, 0), (-1, -1), 2.5),
        ]))
        story.append(stats_table)
        story.append(Spacer(1, 8))

        # TREND CHART
        if chart_buffer:
            story.append(Image(chart_buffer, width=6.8 * inch, height=2.2 * inch))
            story.append(Spacer(1, 8))

        # SECTION 6: OBSERVATIONS
        observations = structured_content.get("observations") or []
        if observations:
            story.append(Paragraph("4. Synthesized Clinical Observations", self.h2_style))
            for obs in observations:
                story.append(Paragraph(f"• {obs}", self.bullet_style))
            story.append(Spacer(1, 6))

        # SECTION 7: LIMITATIONS & DATA GAPS
        limitations = structured_content.get("limitations") or []
        if limitations:
            story.append(Paragraph("5. Data Limitations & Knowledge Gaps", self.h2_style))
            for lim in limitations:
                story.append(Paragraph(f"• {lim}", self.bullet_style))
            story.append(Spacer(1, 6))

        # SECTION 8: RECOMMENDED QUESTIONS FOR PHYSICIAN DISCUSSION
        questions = structured_content.get("follow_up_questions") or []
        if questions:
            story.append(Paragraph("6. Suggested Discussion Points for Your Doctor", self.h2_style))
            for q in questions:
                story.append(Paragraph(f"• <b>{q}</b>", self.bullet_style))
            story.append(Spacer(1, 6))

        # SECTION 9: CITED MEDICAL RECORDS
        source_records = structured_content.get("source_records") or []
        if source_records:
            story.append(Paragraph("7. Source Medical Records Reviewed", self.h2_style))
            story.append(Paragraph(f"Records included in this synthesis: <i>{', '.join(source_records)}</i>", self.body_style))
            story.append(Spacer(1, 6))

        # SECTION 10: METHODOLOGY & MEDICAL DISCLAIMER
        story.append(Paragraph("8. Clinical Guidance & Regulatory Disclaimer", self.h2_style))
        disclaimer_text = (
            "<b>Clinical Disclaimer:</b> This report is generated automatically by MedWay's AI Clinical Engine for informational "
            "and health-literacy purposes only. It does NOT constitute formal medical diagnosis, physician consultation, or treatment prescription. "
            "Patients must present this report to a licensed physician or cardiologist for clinical interpretation. "
            "In case of emergency symptoms such as chest pain, dyspnea, or syncope, immediately dial 911 or visit the nearest emergency facility."
        )
        story.append(Paragraph(disclaimer_text, self.disclaimer_style))

        # Build Document
        doc.build(story)
        pdf_bytes = pdf_buffer.getvalue()
        pdf_buffer.close()

        report_data = {
            "metrics": metrics.model_dump(mode="json"),
            "structured_content": structured_content,
            "patient_name": patient_name,
            "device_info": device_info,
            "is_demo": effective_is_demo,
            "source_records": source_records,
        }

        return pdf_bytes, report_data, report_id

    def _generate_trend_chart(
        self, metrics: HeartRateMetrics, readings: List[Dict[str, Any]]
    ) -> Optional[io.BytesIO]:
        """Generates a clean dual-panel matplotlib chart (Trend Line + Distribution Histogram)."""
        if not metrics.daily_summaries and len(readings) == 0:
            return None

        try:
            fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(7.2, 2.3), dpi=150)
            fig.patch.set_facecolor("#FFFFFF")

            # Left Panel: Daily Trends
            if metrics.daily_summaries:
                dates = [d.date[-5:] for d in metrics.daily_summaries]
                avgs = [d.average_bpm for d in metrics.daily_summaries]
                mins = [d.min_bpm for d in metrics.daily_summaries]
                maxs = [d.max_bpm for d in metrics.daily_summaries]

                ax1.plot(dates, avgs, marker="o", color="#2B6CB0", linewidth=1.8, label="Daily Avg")
                ax1.fill_between(dates, mins, maxs, color="#2B6CB0", alpha=0.15, label="Min-Max Range")
                ax1.axhline(60, color="#718096", linestyle="--", linewidth=0.8, alpha=0.7)
                ax1.axhline(100, color="#E53E3E", linestyle="--", linewidth=0.8, alpha=0.7)
                ax1.set_title("Daily Average & Range (BPM)", fontsize=8.5, fontweight="bold", color="#1A365D")
                ax1.set_ylabel("BPM", fontsize=7.5)
                ax1.tick_params(axis="both", labelsize=6.5)
                ax1.grid(True, linestyle=":", alpha=0.5)
                ax1.legend(fontsize=6, loc="upper right")
            else:
                ax1.text(0.5, 0.5, "Single Measurement / Baseline Mode", ha="center", va="center", fontsize=7.5)

            # Right Panel: Heart Rate Distribution Histogram
            valid_bpms = [r.get("bpm") or r.get("heart_rate") for r in readings if (r.get("bpm") or r.get("heart_rate"))]
            valid_bpms = [b for b in valid_bpms if isinstance(b, (int, float)) and 30 <= b <= 240]

            if valid_bpms:
                ax2.hist(valid_bpms, bins=12, color="#319795", edgecolor="white", alpha=0.85)
                if metrics.average_bpm:
                    ax2.axvline(metrics.average_bpm, color="#D69E2E", linestyle="-", linewidth=1.5, label=f"Mean: {metrics.average_bpm}")
                ax2.set_title("BPM Frequency Distribution", fontsize=8.5, fontweight="bold", color="#1A365D")
                ax2.set_xlabel("BPM", fontsize=7.5)
                ax2.set_ylabel("Count", fontsize=7.5)
                ax2.tick_params(axis="both", labelsize=6.5)
                ax2.grid(True, linestyle=":", alpha=0.5)
                ax2.legend(fontsize=6, loc="upper right")
            else:
                ax2.text(0.5, 0.5, "Awaiting Telemetry Readings", ha="center", va="center", fontsize=7.5)

            plt.tight_layout()
            buf = io.BytesIO()
            plt.savefig(buf, format="png", bbox_inches="tight")
            plt.close(fig)
            buf.seek(0)
            return buf
        except Exception as e:
            print(f"[ReportService] Chart rendering error: {e}")
            return None


report_service = ReportService()
