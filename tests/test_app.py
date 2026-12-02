import os
import sqlite3
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing

import pytest

from app import create_app


@pytest.fixture
def application(tmp_path, monkeypatch):
    monkeypatch.setenv("APP_DATA_DIR", str(tmp_path))
    monkeypatch.setenv("APP_VERSION", "1.0.0-test")
    return create_app()


def test_identity(application):
    response = application.test_client().get("/")
    assert response.status_code == 200
    assert response.json == {"application": "example-app", "version": "1.0.0-test"}


def test_counter(application):
    client = application.test_client()
    assert client.get("/counter").json == {"counter": 0}
    assert client.get("/counter").json == {"counter": 0}
    response = client.post("/counter")
    assert response.status_code == 200
    assert response.json == {"counter": 1}
    assert client.get("/counter").json == {"counter": 1}


def test_health_does_not_modify_counter(application):
    client = application.test_client()
    client.post("/counter")
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json == {"status": "healthy", "database": "available"}
    assert client.get("/counter").json == {"counter": 1}


def test_persistence_and_idempotence(application):
    assert application.test_client().post("/counter").json == {"counter": 1}
    restarted = create_app().test_client()
    assert restarted.get("/counter").json == {"counter": 1}
    assert restarted.post("/counter").json == {"counter": 2}
    assert create_app().test_client().get("/counter").json == {"counter": 2}


def test_concurrent_increments(application):
    def increment(_):
        response = application.test_client().post("/counter")
        assert response.status_code == 200
        return response.json["counter"]

    with ThreadPoolExecutor(max_workers=8) as executor:
        values = list(executor.map(increment, range(64)))
    assert sorted(values) == list(range(1, 65))
    assert application.test_client().get("/counter").json == {"counter": 64}


def test_missing_database(application, tmp_path):
    (tmp_path / "counter.db").unlink()
    client = application.test_client()
    response = client.get("/health")
    assert response.status_code == 503
    assert response.json == {"status": "unhealthy", "database": "unavailable"}
    for response in (client.get("/counter"), client.post("/counter")):
        assert response.status_code == 503
        assert response.json == {"error": "database unavailable"}
    assert not (tmp_path / "counter.db").exists()


def test_missing_counter(application, tmp_path):
    with closing(sqlite3.connect(tmp_path / "counter.db")) as db, db:
        db.execute("DELETE FROM counter")
    client = application.test_client()
    assert client.get("/health").status_code == 503
    assert client.get("/counter").status_code == 503
    assert client.post("/counter").status_code == 503


def test_invalid_schema_fails_startup(tmp_path, monkeypatch):
    monkeypatch.setenv("APP_DATA_DIR", str(tmp_path))
    with closing(sqlite3.connect(tmp_path / "counter.db")) as db, db:
        db.execute("CREATE TABLE counter (unexpected TEXT)")
    with pytest.raises(sqlite3.DatabaseError):
        create_app()


def test_missing_directory_fails_startup(tmp_path, monkeypatch):
    monkeypatch.setenv("APP_DATA_DIR", str(tmp_path / "missing"))
    with pytest.raises(sqlite3.OperationalError):
        create_app()


def test_corrupt_database_fails_startup(tmp_path, monkeypatch):
    monkeypatch.setenv("APP_DATA_DIR", str(tmp_path))
    (tmp_path / "counter.db").write_bytes(b"not a database")
    with pytest.raises(sqlite3.DatabaseError):
        create_app()


def test_lock_contention(application, tmp_path):
    with closing(sqlite3.connect(tmp_path / "counter.db")) as db:
        db.execute("BEGIN IMMEDIATE")
        response = application.test_client().post("/counter")
        assert response.status_code == 503
        assert response.json == {"error": "database unavailable"}
        db.rollback()
    assert application.test_client().post("/counter").json == {"counter": 1}


def test_concurrent_initialization(tmp_path, monkeypatch):
    monkeypatch.setenv("APP_DATA_DIR", str(tmp_path))

    def initialize(_):
        return create_app().test_client().get("/counter").json

    with ThreadPoolExecutor(max_workers=8) as executor:
        assert list(executor.map(initialize, range(16))) == [{"counter": 0}] * 16


def test_missing_counter_fails_restart(application, tmp_path):
    with closing(sqlite3.connect(tmp_path / "counter.db")) as db, db:
        db.execute("DELETE FROM counter")
    with pytest.raises(sqlite3.DatabaseError):
        create_app()


def test_health_reports_unwritable_journal_directory(application, tmp_path):
    if not hasattr(os, "geteuid") or os.geteuid() == 0:
        pytest.skip("Directory permissions are not enforced for root")
    tmp_path.chmod(0o555)
    try:
        client = application.test_client()
        assert client.get("/counter").json == {"counter": 0}
        assert client.get("/health").status_code == 503
        assert client.post("/counter").status_code == 503
    finally:
        tmp_path.chmod(0o700)
    assert application.test_client().get("/counter").json == {"counter": 0}
