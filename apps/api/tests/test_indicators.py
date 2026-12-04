import pandas as pd

from app.indicators import compute_all, ema, rsi


def _frame():
    closes = [100 + i * 0.5 for i in range(80)]
    return pd.DataFrame({
        "open": closes, "high": [c + 1 for c in closes],
        "low": [c - 1 for c in closes], "close": closes,
        "volume": [1_000_000] * 80,
    })


def test_ema_no_lookahead():
    df = _frame()
    e = ema(df["close"], 20)
    # EMA at bar i must not change if future bars change
    e_trimmed = ema(df["close"].iloc[:50], 20)
    assert round(e.iloc[49], 4) == round(e_trimmed.iloc[49], 4)


def test_rsi_bounds():
    df = _frame()
    r = rsi(df["close"])
    assert r.min() >= 0 and r.max() <= 100


def test_compute_all_keys():
    out = compute_all(_frame())
    for k in ["ema_20", "ema_50", "rsi_14", "macd", "atr_14", "trend_strength"]:
        assert k in out