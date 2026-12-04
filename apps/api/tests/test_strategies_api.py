from fastapi.testclient import TestClient

from app.main import app

def test_strategy_create_and_backtest():
    with TestClient(app) as client:
        r = client.post("/api/strategies", json={
            "name": "EMA Test Strategy",
            "symbol": "RELIANCE.NS",
            "fast_ema": 10,
            "slow_ema": 30,
            "stop_loss_pct": 5,
            "take_profit_pct": 12,
            "risk_per_trade_pct": 1
        })
        assert r.status_code == 200
        strategy = r.json()
        assert strategy["status"] == "research"

        b = client.post(f"/api/strategies/{strategy['id']}/backtests", json={
            "days": 180,
            "initial_capital": 1000000,
            "cost_bps": 5,
            "slippage_bps": 5
        })
        assert b.status_code == 200
        body = b.json()
        assert "metrics" in body
        assert "skeptic_review" in body
        assert body["skeptic_review"]["conclusion"].startswith("Research evidence only")

def test_templates_available():
    with TestClient(app) as client:
        r = client.get("/api/strategies/templates")
        assert r.status_code == 200
        assert r.json()[0]["strategy_type"] == "ema_crossover"