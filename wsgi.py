"""Production entrypoint: fail closed on schema problems, without applying DDL."""
from app import app as application, verify_runtime_schema

verify_runtime_schema(force=True)
