"""
Authorization helpers for enforcing resource ownership and least privilege.
"""

from fastapi import HTTPException, status


def enforce_ownership(resource_owner_id: str, authenticated_user_id: str, resource_name: str = "Resource"):
    """
    Enforces that the authenticated user owns the targeted resource.
    """
    if str(resource_owner_id) != str(authenticated_user_id):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=f"Forbidden: You do not have permission to access this {resource_name}.",
        )

