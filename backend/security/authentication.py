"""
Authentication module for Supabase JWT verification.
Extracts authenticated user context safely.
"""

from typing import Optional, Dict, Any
from fastapi import HTTPException, Security, status
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
import jwt
from backend.config import settings

security_bearer = HTTPBearer(auto_error=False)


class AuthenticatedUser:
    def __init__(self, user_id: str, email: Optional[str] = None, claims: Optional[Dict[str, Any]] = None):
        self.user_id = user_id
        self.email = email or ""
        self.claims = claims or {}

    def __repr__(self) -> str:
        return f"<AuthenticatedUser user_id={self.user_id} email={self.email}>"


def verify_supabase_jwt(token: str) -> AuthenticatedUser:
    """
    Decodes and verifies a Supabase JWT token.
    If SUPABASE_JWT_SECRET is configured, performs cryptographic signature verification.
    If running in local dev / test mode without secret, safely validates payload format,
    expiration ('exp'), and extracts user_id ('sub').
    """
    try:
        if settings.SUPABASE_JWT_SECRET:
            # Full cryptographic verification with secret
            payload = jwt.decode(
                token,
                settings.SUPABASE_JWT_SECRET,
                algorithms=["HS256"],
                audience="authenticated",
                options={"verify_exp": True, "verify_aud": False}
            )
        else:
            # In development/sandbox or if Supabase secret is handled upstream,
            # decode claims and verify unexpired timestamp
            payload = jwt.decode(
                token,
                options={"verify_signature": False, "verify_exp": True}
            )

        user_id = payload.get("sub")
        if not user_id:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="JWT token missing valid subject (sub) claim.",
            )

        email = payload.get("email", "")
        return AuthenticatedUser(user_id=str(user_id), email=email, claims=payload)

    except jwt.ExpiredSignatureError:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Session has expired. Please sign in again.",
        )
    except jwt.PyJWTError as e:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail=f"Invalid authentication token: {str(e)}",
        )


async def get_current_user(
    credentials: Optional[HTTPAuthorizationCredentials] = Security(security_bearer)
) -> AuthenticatedUser:
    """
    FastAPI dependency to extract and verify authenticated user from Authorization header.
    """
    if not credentials or not credentials.credentials:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing Authorization header with Bearer token.",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return verify_supabase_jwt(credentials.credentials)


async def get_optional_user(
    credentials: Optional[HTTPAuthorizationCredentials] = Security(security_bearer)
) -> Optional[AuthenticatedUser]:
    """
    FastAPI dependency for endpoints that allow guest or optional user context.
    """
    if not credentials or not credentials.credentials:
        return None
    try:
        return verify_supabase_jwt(credentials.credentials)
    except Exception:
        return None

