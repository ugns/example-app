"""Minimal persistent HTTP counter used as an infrastructure example."""

import os
import sqlite3
from contextlib import closing
from pathlib import Path

from flask import Flask, current_app


def connect(path: Path, *, create: bool = False) -> sqlite3.Connection:
    """Open a request-local connection; never recreate a missing live database."""
    mode = "rwc" if create else "rw"
    return sqlite3.connect(
        f"{path.resolve().as_uri()}?mode={mode}", uri=True, timeout=5.0
    )


def initialize(path: Path) -> None:
    """Create the singleton counter without resetting existing state."""
    with closing(connect(path, create=True)) as db, db:
        # Serialize initialization and commit the schema and initial row together.
        db.execute("BEGIN IMMEDIATE")
        exists = db.execute(
            "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = 'counter'"
        ).fetchone()
        if exists is None:
            db.execute(
                """
                CREATE TABLE counter (
                    id INTEGER PRIMARY KEY CHECK (id = 1),
                    value INTEGER NOT NULL CHECK (typeof(value) = 'integer' AND value >= 0)
                )
                """
            )
            db.execute("INSERT INTO counter VALUES (1, 0)")
        # A missing or invalid row in an existing database is not a fresh counter.
        read_counter(db)


def read_counter(db: sqlite3.Connection) -> int:
    row = db.execute("SELECT value FROM counter WHERE id = 1").fetchone()
    if row is None or not isinstance(row[0], int) or row[0] < 0:
        raise sqlite3.DatabaseError("Invalid counter state")
    return row[0]


def create_app() -> Flask:
    app = Flask(__name__)
    path = Path(os.environ.get("APP_DATA_DIR", "/var/lib/example-app")) / "counter.db"
    version = os.environ.get("APP_VERSION", "0.0.0-dev")

    # The operator provisions the writable directory before starting the application.
    initialize(path)

    @app.get("/")
    def index():
        return {"application": "example-app", "version": version}

    @app.get("/health")
    def health():
        try:
            with closing(connect(path)) as db:
                # Exercise an actual journal write and discard the change.
                db.execute("BEGIN IMMEDIATE")
                value = read_counter(db)
                probe = 1 if value == 0 else value - 1
                db.execute("UPDATE counter SET value = ? WHERE id = 1", (probe,))
                db.rollback()
        except sqlite3.Error:
            current_app.logger.exception("Database health check failed")
            return {"status": "unhealthy", "database": "unavailable"}, 503
        return {"status": "healthy", "database": "available"}

    @app.get("/counter")
    def get_counter():
        with closing(connect(path)) as db:
            return {"counter": read_counter(db)}

    @app.post("/counter")
    def increment_counter():
        with closing(connect(path)) as db, db:
            row = db.execute(
                "UPDATE counter SET value = value + 1 WHERE id = 1 RETURNING value"
            ).fetchone()
            if row is None:
                raise sqlite3.DatabaseError("Counter row missing")
        return {"counter": row[0]}

    @app.errorhandler(sqlite3.Error)
    def database_error(error):
        current_app.logger.error("Database operation failed: %s", error)
        return {"error": "database unavailable"}, 503

    return app
