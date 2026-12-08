"""
Chat API Router for AI Health Assistant.
Integrates complete Personalized RAG pipeline and Chat Session management with verified JWT authentication.
"""

from datetime import datetime, timezone
from typing import List, Optional
from fastapi import APIRouter, Depends, HTTPException, status

from backend.models.chat_models import (
    ChatMessageResponse,
    ChatRequest,
    ChatResponse,
    ChatSessionResponse,
    CreateSessionRequest,
)
from backend.security.authentication import AuthenticatedUser, get_current_user, get_optional_user
from backend.services.rag_service import rag_service
from backend.services.supabase_service import supabase_service

router = APIRouter(prefix="/chat", tags=["AI Chatbot"])


@router.post("", response_model=ChatResponse)
async def chat_endpoint(
    request: ChatRequest,
    user: Optional[AuthenticatedUser] = Depends(get_optional_user)
):
    """
    Handles user chat prompt using Personalized RAG pipeline:
    1. Query user's private clinical chunks in pgvector (filtered by user_id).
    2. Fall back / supplement with curated clinical guidelines.
    3. Grounded generation via Ollama (qwen2.5-coder:14b) citing uploaded documents.
    4. Persist messages in Supabase (public.chatbot).
    """
    user_id = (user.user_id if user else None) or request.user_id or "00000000-0000-0000-0000-000000000000"
    patient_name_hint = (
        user.email.split("@")[0].capitalize()
        if (user and user.email and "@" in user.email)
        else None
    )
    try:
        response = await rag_service.process_chat(
            user_id=user_id,
            request=request,
            patient_name_hint=patient_name_hint,
        )
        return response
    except Exception as e:
        print(f"[ChatAPI] Error processing chat: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"An error occurred while generating response: {str(e)}"
        )


@router.get("/sessions", response_model=List[ChatSessionResponse])
async def list_chat_sessions(
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Lists all chat sessions belonging to the authenticated user.
    """
    sessions_raw = await supabase_service.get_user_chat_sessions(current_user.user_id)
    results = []
    for s in sessions_raw:
        c_at = s.get("created_at")
        u_at = s.get("updated_at") or c_at
        results.append(
            ChatSessionResponse(
                id=s["id"],
                user_id=s.get("user_id", current_user.user_id),
                title=s.get("title", "Clinical Consultation"),
                created_at=datetime.fromisoformat(c_at) if isinstance(c_at, str) else (c_at or datetime.now(timezone.utc)),
                updated_at=datetime.fromisoformat(u_at) if isinstance(u_at, str) else (u_at or datetime.now(timezone.utc)),
            )
        )
    return results


@router.post("/sessions", response_model=ChatSessionResponse, status_code=status.HTTP_201_CREATED)
async def create_chat_session(
    request: CreateSessionRequest,
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Creates a new chat session for the authenticated user.
    """
    title = request.title or "Clinical Consultation"
    session_id = await supabase_service.create_chat_session(
        user_id=current_user.user_id,
        title=title
    )
    now = datetime.now(timezone.utc)
    return ChatSessionResponse(
        id=session_id,
        user_id=current_user.user_id,
        title=title,
        created_at=now,
        updated_at=now,
    )


@router.get("/sessions/{session_id}", response_model=List[ChatMessageResponse])
@router.get("/sessions/{session_id}/messages", response_model=List[ChatMessageResponse])
async def get_session_history(
    session_id: str,
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Retrieves the chronological message history for a specific chat session.
    """
    messages_raw = await supabase_service.get_chat_history(
        session_id=session_id,
        user_id=current_user.user_id
    )
    results = []
    for m in messages_raw:
        # Map message column: public.chatbot uses 'message', chat_messages uses 'content'
        content = m.get("message") or m.get("content") or ""
        c_at = m.get("created_at")
        results.append(
            ChatMessageResponse(
                id=m["id"],
                session_id=m["session_id"],
                role=m.get("role", "assistant"),
                content=content,
                metadata=m.get("metadata") or {
                    "sql_query": m.get("sql_query"),
                    "retrieved_context": m.get("retrieved_context")
                },
                created_at=datetime.fromisoformat(c_at) if isinstance(c_at, str) else (c_at or datetime.now(timezone.utc)),
            )
        )
    return results


@router.delete("/sessions/{session_id}", status_code=status.HTTP_200_OK)
async def delete_chat_session(
    session_id: str,
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Deletes a chat session and all messages associated with it.
    """
    success = await supabase_service.delete_chat_session(session_id, current_user.user_id)
    if not success:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to delete chat session."
        )
    return {"success": True, "message": "Chat session deleted successfully."}
