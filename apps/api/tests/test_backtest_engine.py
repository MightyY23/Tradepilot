import pandas as pd

from app.backtest_engine import run_ema_crossover_backtest, walk_forward_validation

def _trend_frame(rows=260):
    prices = []
    p = 100.0
    for i in range(rows):
        if i < 80:
            p *= 0.998
        elif i < 180:
            p *= 1.004
        else:
            p *= 0.999
        prices.append(round(p, 2))

    return pd.DataFrame({
        "date": [f"2024-01-{(i % 28) + 1:02d}" for i in range(rows)],
        "open": prices,
        "high": [p * 1.01 for p in prices],
        "low": [p * 0.99 for p in prices],
        "close": prices,
        "volume": [1_000_000] * rows,
    })

def test_backtest_metrics_shape():
    result = run_ema_crossover_backtest(
        symbol="TEST",
        df=_trend_frame(),
        data_status="SIMULATED",
        params={
            "fast_ema": 10,
            "slow_ema": 30,
            "stop_loss_pct": 5.0,
            "take_profit_pct": 15.0,
            "risk_per_trade_pct": 1.0,
        },
    )
    metrics = result["metrics"]
    assert "total_return_pct" in metrics
    assert "max_drawdown_pct" in metrics
    assert "number_of_trades" in metrics
    assert result["skeptic_review"]["status"] in {"blocked", "needs_review", "research_pass"}
    assert result["dataset_id"].startswith("TEST:")

def test_walk_forward_validation_shape():
    result = walk_forward_validation(
        symbol="TEST",
        df=_trend_frame(320),
        data_status="SIMULATED",
        params={
            "fast_ema": 10,
            "slow_ema": 30,
            "stop_loss_pct": 5.0,
            "take_profit_pct": 15.0,
            "risk_per_trade_pct": 1.0,
        },
        folds=4,
    )
    assert result["method"] == "chronological_walk_forward_no_parameter_optimisation"
    assert result["folds_completed"] >= 2
    assert result["certification_allowed"] is False