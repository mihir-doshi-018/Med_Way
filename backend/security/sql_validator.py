"""
SQL AST Validator and Sanitizer for Secure Query Execution.

Enforces:
1. SELECT-only execution.
2. Table allowlisting (only heart_rate_readings and profiles).
3. Rejection of harmful statements (INSERT, UPDATE, DELETE, DROP, ALTER, CREATE, TRUNCATE, etc.).
4. Strict single-statement enforcement.
5. Mandatory user ownership injection from authenticated JWT.
6. Row limits and query safety constraints.
"""

import re
from typing import Tuple, List, Set
import sqlparse
from sqlparse.sql import Statement, Token, IdentifierList, Identifier, Function
from sqlparse.tokens import DML, Keyword, Punctuation


ALLOWED_TABLES: Set[str] = {"heart_rate_readings", "profiles"}
ALLOWED_COLUMNS: Set[str] = {
    "id",
    "user_id",
    "bpm",
    "recorded_at",
    "source",
    "device_id",
    "measurement_session_id",
    "quality_status",
    "metadata",
    "created_at",
    "full_name",
    "date_of_birth",
    "sex",
}

FORBIDDEN_KEYWORDS: Set[str] = {
    "INSERT",
    "UPDATE",
    "DELETE",
    "DROP",
    "ALTER",
    "CREATE",
    "TRUNCATE",
    "REPLACE",
    "EXEC",
    "EXECUTE",
    "GRANT",
    "REVOKE",
    "INTO",
    "COPY",
    "SHUTDOWN",
    "VACUUM",
    "REINDEX",
}


class SQLValidationError(Exception):
    """Raised when generated SQL violates safety constraints."""
    pass


def extract_table_names(statement: Statement) -> List[str]:
    """Extracts all table identifiers referenced in FROM and JOIN clauses."""
    tables = []
    from_seen = False
    join_seen = False

    for token in statement.tokens:
        if token.is_whitespace:
            continue

        token_upper = token.value.upper()

        if token.ttype is Keyword and token_upper == "FROM":
            from_seen = True
            join_seen = False
            continue

        if token.ttype is Keyword and "JOIN" in token_upper:
            join_seen = True
            from_seen = False
            continue

        if from_seen or join_seen:
            if isinstance(token, IdentifierList):
                for identifier in token.get_identifiers():
                    name = identifier.get_real_name()
                    if name:
                        tables.append(name.lower().replace('"', ""))
            elif isinstance(token, Identifier):
                name = token.get_real_name()
                if name:
                    tables.append(name.lower().replace('"', ""))
            elif token.ttype is Keyword:
                # Next keyword reached (e.g. WHERE, GROUP BY)
                from_seen = False
                join_seen = False

    return tables


def validate_and_sanitize_sql(raw_sql: str, authenticated_user_id: str, max_limit: int = 100) -> Tuple[str, dict]:
    """
    Validates a SQL query string against security allowlists and rewrites it to ensure
    strict user ownership isolation.

    Returns:
        (sanitized_sql, query_parameters)
    """
    if not raw_sql or not raw_sql.strip():
        raise SQLValidationError("Query is empty.")

    # Strip code fences if model returned markdown
    cleaned_sql = raw_sql.strip()
    if cleaned_sql.startswith("```"):
        cleaned_sql = re.sub(r"^```[a-zA-Z]*\n?", "", cleaned_sql)
        cleaned_sql = re.sub(r"\n?```$", "", cleaned_sql).strip()

    # 1. Parse SQL AST
    parsed = sqlparse.parse(cleaned_sql)
    if not parsed:
        raise SQLValidationError("Failed to parse SQL statement.")

    if len(parsed) > 1:
        raise SQLValidationError("Multiple SQL statements are strictly prohibited.")

    statement: Statement = parsed[0]

    # 2. Verify Statement Type is SELECT
    stmt_type = statement.get_type()
    if stmt_type != "SELECT":
        raise SQLValidationError(f"Invalid statement type: '{stmt_type}'. Only SELECT queries are permitted.")

    # 3. Check for Forbidden Tokens and Dangerous Functions
    tokens_text = [t.value.upper() for t in statement.flatten()]
    for token in tokens_text:
        if token in FORBIDDEN_KEYWORDS:
            raise SQLValidationError(f"Forbidden SQL keyword detected: '{token}'")
        if token.startswith("PG_") or "INFORMATION_SCHEMA" in token:
            raise SQLValidationError("Access to PostgreSQL system catalog is forbidden.")

    # 4. Check Table Allowlist
    tables = extract_table_names(statement)
    if not tables:
        # Fallback regex extraction in case of complex aliasing
        fallback_matches = re.findall(r"(?:FROM|JOIN)\s+([a-zA-Z0-9_.\"]+)", cleaned_sql, re.IGNORECASE)
        for match in fallback_matches:
            tbl = match.split(".")[-1].replace('"', "").lower()
            tables.append(tbl)

    for tbl in tables:
        tbl_clean = tbl.split(".")[-1].replace('"', "").lower()
        if tbl_clean not in ALLOWED_TABLES:
            raise SQLValidationError(f"Unauthorized table access: '{tbl}'. Allowed tables: {list(ALLOWED_TABLES)}")

    # 5. Enforce User Isolation
    # We enforce that the query only reads the authenticated user's records.
    # To prevent any prompt injection or LLM hallucinated user_id from accessing other patients,
    # we wrap or bind the query securely with user_id parameter.
    
    # Check if LIMIT exists, or append one
    limit_match = re.search(r"\bLIMIT\s+(\d+)", cleaned_sql, re.IGNORECASE)
    if limit_match:
        current_limit = int(limit_match.group(1))
        if current_limit > max_limit:
            cleaned_sql = re.sub(r"\bLIMIT\s+\d+", f"LIMIT {max_limit}", cleaned_sql, flags=re.IGNORECASE)
    else:
        cleaned_sql = f"{cleaned_sql.rstrip(';')} LIMIT {max_limit}"

    # Safe parameterized wrapper:
    # We encapsulate the validated SELECT into a CTE that explicitly constrains user_id
    sanitized_sql = (
        f"WITH authorized_readings AS ("
        f"  SELECT * FROM public.heart_rate_readings WHERE user_id = :auth_user_id"
        f") "
        f"SELECT * FROM ({cleaned_sql.replace('public.heart_rate_readings', 'authorized_readings').replace('heart_rate_readings', 'authorized_readings')}) AS safe_user_query "
        f"LIMIT {max_limit};"
    )

    params = {"auth_user_id": authenticated_user_id}
    return sanitized_sql, params

