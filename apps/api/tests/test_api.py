from fastapi.testclient import TestClient

from app.main import app

def test_health():
    with TestClient(app) as client:
        r = client.get("/api/health")
        assert r.status_code == 200
        body = r.json()
        assert body["live_trading_enabled"] is False
        assert body["paper_safe"] is True

def test_dashboard_shape():
    with TestClient(app) as client:
        r = client.get("/api/dashboard")
        assert r.status_code == 200
        body = r.json()
        assert "market_overview" in body
        assert "watchlist" in body
        assert "system" in body

def test_quotes_have_status():
    with TestClient(app) as client:
        r = client.get("/api/market/quotes")
        assert r.status_code == 200
        for q in r.json():
            assert q["status"] in {
                "REALTIME", "DELAYED", "CACHED", "STALE", "SIMULATED", "UNAVAILABLE"
            }