from fastapi.testclient import TestClient

from app.main import app

def test_analysis_returns_indicators():
    with TestClient(app) as client:
        r = client.get("/api/analysis/RELIANCE.NS?days=120")
        assert r.status_code == 200
        body = r.json()
        assert body["data_status"] in {"DELAYED", "SIMULATED", "UNAVAILABLE"}
        assert "indicators" in body
        assert "regime" in body
        assert body["regime"]["regime"] in {
            "bullish_trending", "bearish_trending", "sideways",
            "high_volatility", "unknown",
        }


def test_watchlist_crud():
    with TestClient(app) as client:
        client.post("/api/watchlist", json={"symbol": "TCS.NS"})
        r = client.get("/api/watchlist")
        assert any(i["symbol"] == "TCS.NS" for i in r.json())
        client.delete("/api/watchlist/TCS.NS")