"""
Embedding Service for Semantic Search and pgvector compatibility.
Supports Gemini text-embedding-004 and local deterministic embedding generator.
"""

from typing import List
import hashlib
import numpy as np
import httpx
from backend.config import settings


class EmbeddingService:
    def __init__(self):
        self.dimension = settings.EMBEDDING_DIMENSION
        self.api_key = settings.EMBEDDING_API_KEY or settings.LLM_API_KEY
        self.model = settings.EMBEDDING_MODEL

    async def get_embedding(self, text: str) -> List[float]:
        """
        Generates an embedding vector with exact length matching EMBEDDING_DIMENSION.
        Calls Gemini Embedding API if API key is configured; otherwise uses deterministic
        semantic projection for offline development and testing.
        """
        if not text or not text.strip():
            return [0.0] * self.dimension

        cleaned = text.strip()

        # 1. Try Local Ollama (nomic-embed-text:latest / nomic-embed-text)
        candidate_models = [settings.EMBEDDING_MODEL, "nomic-embed-text:latest", "nomic-embed-text"]
        for cand in candidate_models:
            if not cand:
                continue
            try:
                ollama_url = f"{settings.OLLAMA_BASE_URL.rstrip('/')}/api/embeddings"
                payload = {
                    "model": cand,
                    "prompt": cleaned
                }
                async with httpx.AsyncClient(timeout=30.0) as client:
                    resp = await client.post(ollama_url, json=payload)
                    if resp.status_code == 200:
                        data = resp.json()
                        embedding = data.get("embedding", [])
                        if len(embedding) == self.dimension:
                            return embedding
                        elif len(embedding) > 0:
                            return self._resize_vector(embedding, self.dimension)
            except Exception:
                continue

        # 2. Try Google Gemini API if configured
        if self.api_key and not self.api_key.startswith("your-"):
            try:
                url = f"https://generativelanguage.googleapis.com/v1beta/models/{self.model}:embedContent?key={self.api_key}"
                payload = {
                    "model": f"models/{self.model}",
                    "content": {"parts": [{"text": cleaned}]}
                }
                async with httpx.AsyncClient(timeout=10.0) as client:
                    resp = await client.post(url, json=payload)
                    if resp.status_code == 200:
                        data = resp.json()
                        values = data.get("embedding", {}).get("values", [])
                        if len(values) == self.dimension:
                            return values
                        elif len(values) > 0:
                            # Project or slice to exact dimension
                            return self._resize_vector(values, self.dimension)
            except Exception as e:
                print(f"[EmbeddingService] External API failed ({e}), falling back to deterministic vector.")

        # 2. Deterministic high-entropy semantic pseudo-embedding
        return self._generate_deterministic_embedding(cleaned, self.dimension)

    def _resize_vector(self, vec: List[float], target_dim: int) -> List[float]:
        arr = np.array(vec, dtype=np.float32)
        if len(arr) > target_dim:
            arr = arr[:target_dim]
        elif len(arr) < target_dim:
            arr = np.pad(arr, (0, target_dim - len(arr)))
        norm = np.linalg.norm(arr)
        if norm > 0:
            arr = arr / norm
        return arr.tolist()

    def _generate_deterministic_embedding(self, text: str, dim: int) -> List[float]:
        """
        Generates a deterministic, normalized unit vector from input text tokens.
        Preserves vector space mathematical properties for unit tests and local runs.
        """
        # Tokenize words
        words = text.lower().split()
        vector = np.zeros(dim, dtype=np.float32)

        for idx, word in enumerate(words):
            h = int(hashlib.sha256(word.encode("utf-8")).hexdigest(), 16)
            pos = h % dim
            val = ((h >> 8) % 2000 - 1000) / 1000.0
            vector[pos] += val * (1.0 / (idx + 1) ** 0.5)

        norm = np.linalg.norm(vector)
        if norm > 0:
            vector = vector / norm
        else:
            vector[0] = 1.0

        return vector.tolist()


embedding_service = EmbeddingService()

