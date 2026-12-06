"""
Knowledge Base API Router for Semantic Ingestion and pgvector Vector Search.
"""

from typing import List
from fastapi import APIRouter, Depends, HTTPException, status

from backend.models.chat_models import (
    KnowledgeChunkResponse,
    KnowledgeIngestRequest,
    KnowledgeSearchRequest,
)
from backend.security.authentication import AuthenticatedUser, get_current_user
from backend.services.embedding_service import embedding_service
from backend.services.supabase_service import supabase_service

router = APIRouter(prefix="/knowledge", tags=["Knowledge Base"])


@router.post("/ingest", status_code=status.HTTP_201_CREATED)
async def ingest_knowledge(
    request: KnowledgeIngestRequest,
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Ingests reference medical literature into knowledge_chunks table with pgvector embeddings.
    """
    try:
        embedding = await embedding_service.get_embedding(request.content)
        chunk_id = await supabase_service.ingest_knowledge_chunk(
            content=request.content,
            source_title=request.source_title,
            embedding=embedding,
            source_url=request.source_url,
            category=request.category,
            metadata=request.metadata,
        )
        return {
            "status": "success",
            "chunk_id": chunk_id,
            "message": "Knowledge chunk successfully ingested with pgvector embedding.",
        }
    except Exception as e:
        print(f"[KnowledgeAPI] Ingestion error: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Failed to ingest knowledge chunk: {str(e)}"
        )


@router.post("/search", response_model=List[KnowledgeChunkResponse])
async def search_knowledge(
    request: KnowledgeSearchRequest,
    current_user: AuthenticatedUser = Depends(get_current_user)
):
    """
    Performs pgvector cosine similarity search across medical knowledge references.
    """
    try:
        query_embedding = await embedding_service.get_embedding(request.query)
        chunks = await supabase_service.search_knowledge_chunks(
            embedding=query_embedding,
            match_threshold=request.match_threshold,
            match_count=request.match_count,
        )

        responses = []
        for c in chunks:
            responses.append(
                KnowledgeChunkResponse(
                    id=str(c.get("id", "")),
                    content=c.get("content", ""),
                    source_title=c.get("source_title"),
                    source_url=c.get("source_url"),
                    category=c.get("category"),
                    similarity=float(c.get("similarity", 0.0)),
                    metadata=c.get("metadata", {}),
                )
            )
        return responses
    except Exception as e:
        print(f"[KnowledgeAPI] Search error: {e}")
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Semantic search failed: {str(e)}"
        )

