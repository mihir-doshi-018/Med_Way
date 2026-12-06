"""
Clinical Documents Management API Router.
Handles document upload (PDF, DOCX, TXT), extraction, vector ingestion, and deletion.
Enforces strict user isolation via verified Supabase JWT authentication.
"""

from datetime import datetime
import os
from typing import List
from fastapi import APIRouter, Depends, File, HTTPException, UploadFile, status

from backend.models.chat_models import (
    ClinicalDocumentListResponse,
    ClinicalDocumentResponse,
    DocumentUploadResponse,
)
from backend.security.authentication import AuthenticatedUser, get_current_user
from backend.services.document_service import DocumentProcessingError, document_service
from backend.services.supabase_service import supabase_service

router = APIRouter(prefix="/documents", tags=["Clinical Documents"])

ALLOWED_EXTENSIONS = {".pdf", ".docx", ".txt", ".text", ".md"}
MAX_FILE_SIZE = 25 * 1024 * 1024  # 25 MB limit


@router.post("/upload", response_model=DocumentUploadResponse, status_code=status.HTTP_201_CREATED)
async def upload_clinical_document(
    file: UploadFile = File(...),
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Uploads a clinical document (PDF, TXT, DOCX) for personalized RAG analysis.
    Extracts text, segments into overlapping chunks, generates nomic-embed-text embeddings,
    and stores chunks in Supabase pgvector table scoped strictly to current_user.user_id.
    """
    if not file.filename:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Uploaded file must have a valid filename."
        )

    ext = os.path.splitext(file.filename.lower())[1]
    if ext not in ALLOWED_EXTENSIONS:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Unsupported file format '{ext}'. Allowed formats: PDF, DOCX, TXT."
        )

    try:
        file_bytes = await file.read()
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Failed to read uploaded file: {str(e)}"
        )

    if len(file_bytes) == 0:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Uploaded file is empty."
        )

    if len(file_bytes) > MAX_FILE_SIZE:
        raise HTTPException(
            status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            detail=f"File exceeds maximum allowed size of {MAX_FILE_SIZE // (1024 * 1024)} MB."
        )

    try:
        result = await document_service.process_and_ingest_document(
            user_id=current_user.user_id,
            file_bytes=file_bytes,
            filename=file.filename,
            content_type=file.content_type
        )
        return DocumentUploadResponse(
            document_id=result["document_id"],
            filename=result["filename"],
            file_type=result["file_type"],
            file_size=result["file_size"],
            status=result["status"],
            chunks_count=result["chunks_count"],
            message=result["message"]
        )
    except DocumentProcessingError as e:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail=str(e)
        )
    except Exception as e:
        print(f"[DocumentsAPI] Ingestion unexpected error: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Internal error processing document: {str(e)}"
        )


@router.get("", response_model=ClinicalDocumentListResponse)
async def list_user_documents(
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Retrieves all clinical documents uploaded by the authenticated user.
    """
    docs_raw = await supabase_service.get_user_clinical_documents(current_user.user_id)
    doc_responses = []

    for d in docs_raw:
        doc_responses.append(
            ClinicalDocumentResponse(
                id=d["id"],
                user_id=d["user_id"],
                filename=d["filename"],
                file_type=d["file_type"],
                file_size=int(d.get("file_size", 0)),
                status=d.get("status", "pending"),
                error_message=d.get("error_message"),
                metadata=d.get("metadata", {}),
                created_at=datetime.fromisoformat(d["created_at"]) if isinstance(d["created_at"], str) else d["created_at"],
                updated_at=datetime.fromisoformat(d["updated_at"]) if isinstance(d["updated_at"], str) else d["updated_at"],
            )
        )

    return ClinicalDocumentListResponse(
        documents=doc_responses,
        total_count=len(doc_responses)
    )


@router.get("/{document_id}", response_model=ClinicalDocumentResponse)
async def get_document_details(
    document_id: str,
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Gets metadata and processing status for a single document owned by the user.
    """
    doc = await supabase_service.get_clinical_document(document_id, current_user.user_id)
    if not doc:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Clinical document with ID '{document_id}' not found."
        )

    return ClinicalDocumentResponse(
        id=doc["id"],
        user_id=doc["user_id"],
        filename=doc["filename"],
        file_type=doc["file_type"],
        file_size=int(doc.get("file_size", 0)),
        status=doc.get("status", "pending"),
        error_message=doc.get("error_message"),
        metadata=doc.get("metadata", {}),
        created_at=datetime.fromisoformat(doc["created_at"]) if isinstance(doc["created_at"], str) else doc["created_at"],
        updated_at=datetime.fromisoformat(doc["updated_at"]) if isinstance(doc["updated_at"], str) else doc["updated_at"],
    )


@router.delete("/{document_id}", status_code=status.HTTP_200_OK)
async def delete_user_document(
    document_id: str,
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Deletes an uploaded clinical document and all associated embedding chunks.
    """
    doc = await supabase_service.get_clinical_document(document_id, current_user.user_id)
    if not doc:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Clinical document with ID '{document_id}' not found."
        )

    success = await supabase_service.delete_clinical_document(document_id, current_user.user_id)
    if not success:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to delete document and associated chunks."
        )

    await supabase_service.record_audit_log(
        action="delete_clinical_document",
        user_id=current_user.user_id,
        details={"document_id": document_id, "filename": doc.get("filename")}
    )

    return {"success": True, "message": f"Document '{doc.get('filename')}' deleted successfully."}

