"""
Automated Security Unit Tests for SQL AST Validator.
"""

import pytest
from backend.security.sql_validator import (
    validate_and_sanitize_sql,
    SQLValidationError,
)


def test_valid_select_query():
    raw_sql = "SELECT bpm, recorded_at FROM heart_rate_readings WHERE bpm > 80 ORDER BY recorded_at DESC"
    user_id = "11111111-2222-3333-4444-555555555555"
    sanitized, params = validate_and_sanitize_sql(raw_sql, user_id)

    assert "SELECT" in sanitized
    assert params["auth_user_id"] == user_id
    assert "LIMIT 100" in sanitized
    assert "authorized_readings" in sanitized


def test_reject_insert():
    raw_sql = "INSERT INTO heart_rate_readings (bpm, recorded_at) VALUES (120, NOW())"
    with pytest.raises(SQLValidationError, match="Only SELECT queries are permitted"):
        validate_and_sanitize_sql(raw_sql, "user-123")


def test_reject_update():
    raw_sql = "UPDATE heart_rate_readings SET bpm = 70 WHERE user_id = 'user-123'"
    with pytest.raises(SQLValidationError, match="Only SELECT queries are permitted"):
        validate_and_sanitize_sql(raw_sql, "user-123")


def test_reject_delete():
    raw_sql = "DELETE FROM heart_rate_readings WHERE bpm < 50"
    with pytest.raises(SQLValidationError, match="Only SELECT queries are permitted"):
        validate_and_sanitize_sql(raw_sql, "user-123")


def test_reject_drop_table():
    raw_sql = "DROP TABLE heart_rate_readings"
    with pytest.raises(SQLValidationError, match="Only SELECT queries are permitted"):
        validate_and_sanitize_sql(raw_sql, "user-123")


def test_reject_multiple_statements():
    raw_sql = "SELECT * FROM heart_rate_readings; DROP TABLE profiles;"
    with pytest.raises(SQLValidationError, match="Multiple SQL statements are strictly prohibited"):
        validate_and_sanitize_sql(raw_sql, "user-123")


def test_reject_unauthorized_table():
    raw_sql = "SELECT email, encrypted_password FROM auth.users"
    with pytest.raises(SQLValidationError, match="Unauthorized table access"):
        validate_and_sanitize_sql(raw_sql, "user-123")


def test_reject_system_catalog_access():
    raw_sql = "SELECT * FROM pg_tables"
    with pytest.raises(SQLValidationError, match="Access to PostgreSQL system catalog is forbidden"):
        validate_and_sanitize_sql(raw_sql, "user-123")


def test_enforce_max_limit():
    raw_sql = "SELECT * FROM heart_rate_readings LIMIT 50000"
    sanitized, _ = validate_and_sanitize_sql(raw_sql, "user-123", max_limit=100)
    assert "LIMIT 100" in sanitized

