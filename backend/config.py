"""
Application Configuration
Loads settings from environment variables or .env file with robust validation.
"""

import os
from typing import Optional, List
from pydantic import BaseModel, Field


class Settings(BaseModel):
    # Supabase Settings
    SUPABASE_URL: str = Field(default_factory=lambda: os.getenv("SUPABASE_URL", "https://kbhizitzrwkilfxfkphm.supabase.co"))
    SUPABASE_ANON_KEY: str = Field(default_factory=lambda: os.getenv("SUPABASE_ANON_KEY", "sb_publishable_ZcUv2TmHLHt8cbRSoD44qQ_siu89vk2"))
    SUPABASE_SERVICE_ROLE_KEY: str = Field(default_factory=lambda: os.getenv("SUPABASE_SERVICE_ROLE_KEY", "your-service-role-key"))
    SUPABASE_DATABASE_URL: Optional[str] = Field(default_factory=lambda: os.getenv("SUPABASE_DATABASE_URL"))
    SUPABASE_JWT_SECRET: Optional[str] = Field(default_factory=lambda: os.getenv("SUPABASE_JWT_SECRET"))

    # LLM Settings (Local Ollama & Cloud Fallback)
    OLLAMA_BASE_URL: str = Field(default_factory=lambda: os.getenv("OLLAMA_BASE_URL", "http://127.0.0.1:11434"))
    OLLAMA_CHAT_MODEL: str = Field(default_factory=lambda: os.getenv("OLLAMA_CHAT_MODEL", os.getenv("LLM_MODEL", "qwen2.5-coder:14b")))
    OLLAMA_EMBEDDING_MODEL: str = Field(default_factory=lambda: os.getenv("OLLAMA_EMBEDDING_MODEL", os.getenv("EMBEDDING_MODEL", "nomic-embed-text:latest")))
    LLM_API_KEY: Optional[str] = Field(default_factory=lambda: os.getenv("LLM_API_KEY"))
    LLM_MODEL: str = Field(default_factory=lambda: os.getenv("OLLAMA_CHAT_MODEL", os.getenv("LLM_MODEL", "qwen2.5-coder:14b")))
    LLM_BASE_URL: Optional[str] = Field(default_factory=lambda: os.getenv("LLM_BASE_URL"))

    # Embedding & RAG Parameters
    EMBEDDING_API_KEY: Optional[str] = Field(default_factory=lambda: os.getenv("EMBEDDING_API_KEY"))
    EMBEDDING_MODEL: str = Field(default_factory=lambda: os.getenv("OLLAMA_EMBEDDING_MODEL", os.getenv("EMBEDDING_MODEL", "nomic-embed-text:latest")))
    EMBEDDING_DIMENSION: int = Field(default_factory=lambda: int(os.getenv("EMBEDDING_DIMENSION", "768")))
    CHUNK_SIZE: int = Field(default_factory=lambda: int(os.getenv("CHUNK_SIZE", "800")))
    CHUNK_OVERLAP: int = Field(default_factory=lambda: int(os.getenv("CHUNK_OVERLAP", "150")))
    RETRIEVAL_LIMIT: int = Field(default_factory=lambda: int(os.getenv("RETRIEVAL_LIMIT", "5")))
    RETRIEVAL_THRESHOLD: float = Field(default_factory=lambda: float(os.getenv("RETRIEVAL_THRESHOLD", "0.30")))

    # Server Settings
    BACKEND_URL: str = Field(default_factory=lambda: os.getenv("BACKEND_URL", "http://127.0.0.1:8000"))
    HOST: str = Field(default_factory=lambda: os.getenv("HOST", "0.0.0.0"))
    PORT: int = Field(default_factory=lambda: int(os.getenv("PORT", "8000")))
    DEBUG: bool = Field(default_factory=lambda: os.getenv("DEBUG", "false").lower() == "true")
    ALLOWED_ORIGINS: List[str] = Field(default_factory=lambda: ["*"])

    # Heart Rate Clinical Thresholds
    RESTING_HR_MIN: int = Field(default_factory=lambda: int(os.getenv("RESTING_HR_MIN", "60")))
    RESTING_HR_MAX: int = Field(default_factory=lambda: int(os.getenv("RESTING_HR_MAX", "100")))
    VALID_HR_MIN: int = Field(default_factory=lambda: int(os.getenv("VALID_HR_MIN", "30")))
    VALID_HR_MAX: int = Field(default_factory=lambda: int(os.getenv("VALID_HR_MAX", "240")))


settings = Settings()
