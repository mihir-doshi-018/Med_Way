"""
Main FastAPI Application Entry Point.
AI-Powered Healthcare Monitoring Backend.
"""

from contextlib import asynccontextmanager
import os
from fastapi import FastAPI, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, FileResponse, HTMLResponse
import uvicorn

from backend.api.chat import router as chat_router
from backend.api.documents import router as documents_router
from backend.api.health import router as health_router
from backend.api.heart_rate import router as heart_rate_router
from backend.api.knowledge import router as knowledge_router
from backend.api.reports import router as reports_router
from backend.api.usb_sensor import router as usb_sensor_router
from backend.config import settings
from backend.security.sql_validator import SQLValidationError


@asynccontextmanager
async def lifespan(app: FastAPI):
    # Startup sequence
    print("[Server] Starting AI Healthcare Monitoring Backend...")
    print(f"[Server] Supabase Target: {settings.SUPABASE_URL}")
    print(f"[Server] Embedding Dimension: {settings.EMBEDDING_DIMENSION}")
    yield
    # Shutdown sequence
    print("[Server] Shutting down AI Healthcare Monitoring Backend...")


app = FastAPI(
    title="AI Healthcare Monitoring & Analytics API",
    description=(
        "Production-grade backend service providing RAG-powered clinical chatbot, "
        "pgvector semantic search, AST-validated SQL query planning, deterministic heart-rate "
        "analytics, and professional ReportLab PDF report generation."
    ),
    version="1.0.0",
    lifespan=lifespan,
)

# CORS Configuration
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.ALLOWED_ORIGINS,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Custom Exception Handler for SQL Validation Errors
@app.exception_handler(SQLValidationError)
async def sql_validation_exception_handler(request: Request, exc: SQLValidationError):
    return JSONResponse(
        status_code=status.HTTP_400_BAD_REQUEST,
        content={"detail": f"SQL Safety Violation: {str(exc)}", "type": "SQLValidationError"},
    )

# Include API Routers under /api
app.include_router(health_router, prefix="/api")
app.include_router(chat_router, prefix="/api")
app.include_router(documents_router, prefix="/api")
app.include_router(heart_rate_router, prefix="/api")
app.include_router(reports_router, prefix="/api")
app.include_router(knowledge_router, prefix="/api")
app.include_router(usb_sensor_router, prefix="/api")

TEMPLATES_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "templates")
CHATBOT_HTML = os.path.join(TEMPLATES_DIR, "chatbot.html")


@app.get("/chatbot", response_class=HTMLResponse)
@app.get("/chat-ui", response_class=HTMLResponse)
@app.get("/", response_class=HTMLResponse)
async def serve_chatbot_page():
    """Serves the dedicated AI Cardio Chatbot window."""
    if os.path.exists(CHATBOT_HTML):
        return FileResponse(CHATBOT_HTML, media_type="text/html")
    return HTMLResponse("<h1>MedWay AI Cardio Chatbot</h1>", status_code=200)


if __name__ == "__main__":
    uvicorn.run(
        "backend.main:app",
        host=settings.HOST,
        port=settings.PORT,
        reload=settings.DEBUG,
    )

