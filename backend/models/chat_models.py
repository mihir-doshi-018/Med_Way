"""
Pydantic models for Chat, Personalized RAG, Document Management, and Semantic Knowledge Search.
"""

from datetime import datetime, timezone
from typing import Any, Dict, List, Optional
from pydantic import BaseModel, Field


class ChatRequest(BaseModel):
    message: str = Field(..., min_length=1, max_length=2000)
    session_id: Optional[str] = None
    user_id: Optional[str] = None


class RetrievedSource(BaseModel):
    title: str
    filename: Optional[str] = None
    url: Optional[str] = None
    category: Optional[str] = None
    similarity: float
    snippet: str
    document_id: Optional[str] = None
    chunk_index: Optional[int] = None
    page_number: Optional[int] = None
    is_personal_record: bool = False

    def model_post_init(self, __context: Any) -> None:
        if not self.filename and self.title:
            if self.title.startswith("Personal Record: "):
                self.filename = self.title.replace("Personal Record: ", "")
            else:
                self.filename = self.title


class ChatResponse(BaseModel):
    session_id: str
    message_id: str
    role: str = "assistant"
    content: str
    answer: Optional[str] = None
    intent: str
    sql_query: Optional[str] = None
    heart_rate_summary: Optional[Dict[str, Any]] = None
    blood_pressure: Optional[Dict[str, Any]] = None
    report_id: Optional[str] = None
    download_url: Optional[str] = None
    retrieved_sources: List[RetrievedSource] = Field(default_factory=list)
    sources: List[RetrievedSource] = Field(default_factory=list)
    created_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))

    def model_post_init(self, __context: Any) -> None:
        if not self.answer:
            self.answer = self.content
        if not self.sources and self.retrieved_sources:
            self.sources = list(self.retrieved_sources)
        elif not self.retrieved_sources and self.sources:
            self.retrieved_sources = list(self.sources)


class CreateSessionRequest(BaseModel):
    title: Optional[str] = "Clinical Consultation"


class ChatSessionResponse(BaseModel):
    id: str
    user_id: str
    title: str
    created_at: datetime
    updated_at: datetime


class ChatMessageResponse(BaseModel):
    id: str
    session_id: str
    role: str
    content: str
    metadata: Dict[str, Any] = Field(default_factory=dict)
    created_at: datetime


class DocumentUploadResponse(BaseModel):
    document_id: str
    filename: str
    file_type: str
    file_size: int
    status: str
    chunks_count: int
    message: str


class ClinicalDocumentResponse(BaseModel):
    id: str
    user_id: str
    filename: str
    file_type: str
    file_size: int
    status: str
    error_message: Optional[str] = None
    metadata: Dict[str, Any] = Field(default_factory=dict)
    created_at: datetime
    updated_at: datetime


class ClinicalDocumentListResponse(BaseModel):
    documents: List[ClinicalDocumentResponse]
    total_count: int


class KnowledgeIngestRequest(BaseModel):
    content: str = Field(..., min_length=10)
    source_title: str
    source_url: Optional[str] = None
    category: str = "cardiovascular_reference"
    metadata: Dict[str, Any] = Field(default_factory=dict)


class KnowledgeSearchRequest(BaseModel):
    query: str = Field(..., min_length=2)
    match_threshold: float = Field(default=0.35, ge=0.0, le=1.0)
    match_count: int = Field(default=5, ge=1, le=20)


class KnowledgeChunkResponse(BaseModel):
    id: str
    content: str
    source_title: Optional[str] = None
    source_url: Optional[str] = None
    category: Optional[str] = None
    similarity: float
    metadata: Dict[str, Any] = Field(default_factory=dict)
