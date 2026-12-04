"""Deterministic market-regime rules (Phase 2).

Not ML. The Colab-trained classifier arrives in Phase 5. This is a
transparent rule-based baseline so the UI has an honest regime label.
Returns one of: bullish_trending, bearish_trending, sideways, high_volatility.
"""
from __future__ import annotations

import pandas as pd

from app.indicators import ema, rsi, volatility


def detect_regime(df: pd.DataFrame) -> dict:
    if df is None or len(df) < 50:
        return {"regime": "unknown", "reason": "insufficient_history", "method": "rules"}

    close = df["close"]
    e20 = float(ema(close, 20).iloc[-1])
    e50 = float(ema(close, 50).iloc[-1])
    rsi_val = float(rsi(close).iloc[-1])
    vol = volatility(close) or 0.0

    if vol >= 3.0:
        regime, reason = "high_volatility", f"20d volatility {vol}% >= 3%"
    elif e20 > e50 and rsi_val >= 55:
        regime, reason = "bullish_trending", f"EMA20>EMA50 and RSI {round(rsi_val,1)}"
    elif e20 < e50 and rsi_val <= 45:
        regime, reason = "bearish_trending", f"EMA20<EMA50 and RSI {round(rsi_val,1)}"
    else:
        regime, reason = "sideways", "no clear trend"

    return {"regime": regime, "reason": reason, "method": "rules",
            "inputs": {"ema_20": round(e20, 2), "ema_50": round(e50, 2),
                       "rsi_14": round(rsi_val, 1), "volatility_20": vol}}