"""
Clinical Document Processing and Ingestion Service.
Supports PDF, DOCX, and TXT parsing, recursive semantic chunking,
Ollama embedding generation, and pgvector persistence in Supabase.
"""

from datetime import datetime, timezone
import io
import os
import re
from typing import Any, Dict, List, Optional, Tuple
import uuid

import pypdf
import docx

from backend.config import settings
from backend.services.embedding_service import embedding_service
from backend.services.supabase_service import supabase_service


class DocumentProcessingError(Exception):
    """Custom exception raised during document extraction or processing failure."""
    pass


class DocumentService:
    def __init__(self):
        self.chunk_size = settings.CHUNK_SIZE
        self.chunk_overlap = settings.CHUNK_OVERLAP

    def extract_text(self, file_bytes: bytes, filename: str) -> str:
        """
        Extracts clean text from PDF, DOCX, or TXT file bytes.
        Raises DocumentProcessingError if format is unsupported or text is empty.
        """
        ext = os.path.splitext(filename.lower())[1]

        if ext == ".pdf":
            try:
                reader = pypdf.PdfReader(io.BytesIO(file_bytes))
                text_parts = []
                for i, page in enumerate(reader.pages):
                    page_text = page.extract_text()
                    if page_text:
                        text_parts.append(page_text.strip())
                full_text = "\n\n".join(text_parts).strip()
            except Exception as e:
                raise DocumentProcessingError(f"Failed to parse PDF document '{filename}': {str(e)}")

        elif ext == ".docx":
            try:
                doc = docx.Document(io.BytesIO(file_bytes))
                text_parts = [p.text.strip() for p in doc.paragraphs if p.text.strip()]
                full_text = "\n\n".join(text_parts).strip()
            except Exception as e:
                raise DocumentProcessingError(f"Failed to parse DOCX document '{filename}': {str(e)}")

        elif ext in (".txt", ".text", ".md"):
            try:
                full_text = file_bytes.decode("utf-8").strip()
            except UnicodeDecodeError:
                try:
                    full_text = file_bytes.decode("latin-1").strip()
                except Exception as e:
                    raise DocumentProcessingError(f"Failed to decode text document '{filename}': {str(e)}")

        else:
            raise DocumentProcessingError(
                f"Unsupported document format '{ext}'. Supported formats: PDF, DOCX, TXT."
            )

        if not full_text:
            raise DocumentProcessingError(
                f"Extracted document text from '{filename}' is empty. "
                "The file may contain only scanned images or lacks selectable text."
            )

        return full_text

    def chunk_text(self, text: str, chunk_size: Optional[int] = None, overlap: Optional[int] = None) -> List[str]:
        """
        Recursively splits text into chunks of specified size with overlap.
        Respects paragraph, sentence, and word boundaries.
        """
        c_size = chunk_size or self.chunk_size
        c_overlap = overlap or self.chunk_overlap

        if len(text) <= c_size:
            return [text]

        # Split into paragraphs first
        paragraphs = re.split(r'\n\s*\n', text)
        chunks: List[str] = []
        current_chunk = ""

        for p in paragraphs:
            p = p.strip()
            if not p:
                continue

            if len(current_chunk) + len(p) + 2 <= c_size:
                current_chunk = f"{current_chunk}\n\n{p}".strip() if current_chunk else p
            else:
                if current_chunk:
                    chunks.append(current_chunk)
                    # Start next chunk with overlap from previous if possible
                    overlap_seed = current_chunk[-c_overlap:] if len(current_chunk) > c_overlap else current_chunk
                    current_chunk = f"{overlap_seed} {p}" if len(p) + len(overlap_seed) <= c_size else p
                else:
                    # Single paragraph exceeds chunk size; split by sentences
                    sentences = re.split(r'(?<=[.!?])\s+', p)
                    for s in sentences:
                        s = s.strip()
                        if not s:
                            continue
                        if len(current_chunk) + len(s) + 1 <= c_size:
                            current_chunk = f"{current_chunk} {s}".strip() if current_chunk else s
                        else:
                            if current_chunk:
                                chunks.append(current_chunk)
                            current_chunk = s

        if current_chunk:
            chunks.append(current_chunk)

        return chunks

    async def process_and_ingest_document(
        self,
        user_id: str,
        file_bytes: bytes,
        filename: str,
        content_type: Optional[str] = None
    ) -> Dict[str, Any]:
        """
        Full workflow:
        1. Create document record in 'clinical_documents' with status 'processing'.
        2. Extract text from PDF/DOCX/TXT.
        3. Split text into overlapping chunks.
        4. Generate embeddings via Ollama / EmbeddingService.
        5. Store chunks in 'clinical_chunks'.
        6. Update document status to 'completed'.
        """
        ext = os.path.splitext(filename.lower())[1].lstrip(".")
        file_size = len(file_bytes)

        # 1. Register Document Record in Supabase
        doc_record = await supabase_service.create_clinical_document(
            user_id=user_id,
            filename=filename,
            file_type=ext,
            file_size=file_size,
            status="processing"
        )
        doc_id = doc_record["id"]

        try:
            # 2. Extract Document Text
            extracted_text = self.extract_text(file_bytes, filename)

            # 3. Chunk Text
            raw_chunks = self.chunk_text(extracted_text)
            if not raw_chunks:
                raise DocumentProcessingError("No readable content chunks could be generated from document.")

            # 4. Generate Embeddings & Prepare Rows
            chunks_to_insert = []
            for idx, chunk_str in enumerate(raw_chunks):
                # Generate embedding vector via Ollama nomic-embed-text
                embedding = await embedding_service.get_embedding(chunk_str)

                # Validate embedding dimension (pgvector requires exactly 768 dimensions)
                if len(embedding) != settings.EMBEDDING_DIMENSION:
                    raise DocumentProcessingError(
                        f"Embedding dimension mismatch: model generated {len(embedding)} dimensions, "
                        f"but database schema requires {settings.EMBEDDING_DIMENSION} (pgvector 768). "
                        "Please configure 'nomic-embed-text' or adjust the pgvector column dimension."
                    )

                chunks_to_insert.append({
                    "id": str(uuid.uuid4()),
                    "document_id": doc_id,
                    "user_id": user_id,
                    "chunk_index": idx,
                    "content": chunk_str,
                    "embedding": embedding,
                    "metadata": {
                        "filename": filename,
                        "file_type": ext,
                        "chunk_index": idx,
                        "total_chunks": len(raw_chunks),
                        "char_count": len(chunk_str)
                    },
                    "created_at": datetime.now(timezone.utc).isoformat()
                })

            # 5. Insert Chunks into Supabase
            await supabase_service.insert_clinical_chunks(chunks_to_insert)

            # 6. Mark Document as Completed
            await supabase_service.update_clinical_document_status(
                document_id=doc_id,
                user_id=user_id,
                status="completed",
                metadata={
                    "total_chunks": len(chunks_to_insert),
                    "character_count": len(extracted_text),
                    "processed_at": datetime.now(timezone.utc).isoformat()
                }
            )

            # 7. Record Audit Log
            await supabase_service.record_audit_log(
                action="upload_clinical_document",
                user_id=user_id,
                details={"document_id": doc_id, "filename": filename, "chunks": len(chunks_to_insert)}
            )

            return {
                "document_id": doc_id,
                "filename": filename,
                "file_type": ext,
                "file_size": file_size,
                "status": "completed",
                "chunks_count": len(chunks_to_insert),
                "message": f"Successfully ingested and indexed {len(chunks_to_insert)} clinical chunks."
            }

        except Exception as e:
            # Mark Document as Failed
            error_msg = str(e)
            print(f"[DocumentService] Document processing failed for '{filename}': {error_msg}")
            await supabase_service.update_clinical_document_status(
                document_id=doc_id,
                user_id=user_id,
                status="failed",
                error_message=error_msg
            )
            raise DocumentProcessingError(f"Document ingestion failed: {error_msg}")


document_service = DocumentService()

