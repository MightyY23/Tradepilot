"""Deterministic technical indicators.

All functions take a pandas DataFrame with columns:
open, high, low, close, volume (lowercase), indexed by date ascending.
They return plain Python values or lists. No AI, no randomness.
Indicators never look ahead: value at bar i uses only bars <= i.
"""
from __future__ import annotations

import math
from typing import Optional

import pandas as pd


def ema(series: pd.Series, period: int) -> pd.Series:
    return series.ewm(span=period, adjust=False).mean()


def sma(series: pd.Series, period: int) -> pd.Series:
    return series.rolling(window=period, min_periods=period).mean()


def rsi(series: pd.Series, period: int = 14) -> pd.Series:
    delta = series.diff()
    gain = delta.clip(lower=0)
    loss = -delta.clip(upper=0)
    avg_gain = gain.ewm(alpha=1 / period, adjust=False).mean()
    avg_loss = loss.ewm(alpha=1 / period, adjust=False).mean()
    rs = avg_gain / avg_loss.replace(0, pd.NA)
    out = 100 - (100 / (1 + rs))
    return out.fillna(50.0)


def macd(series: pd.Series, fast: int = 12, slow: int = 26, signal: int = 9):
    macd_line = ema(series, fast) - ema(series, slow)
    signal_line = ema(macd_line, signal)
    hist = macd_line - signal_line
    return macd_line, signal_line, hist


def vwap(df: pd.DataFrame) -> pd.Series:
    tp = (df["high"] + df["low"] + df["close"]) / 3
    cum_vol = df["volume"].cumsum().replace(0, pd.NA)
    return (tp * df["volume"]).cumsum() / cum_vol


def atr(df: pd.DataFrame, period: int = 14) -> pd.Series:
    high_low = df["high"] - df["low"]
    high_close = (df["high"] - df["close"].shift()).abs()
    low_close = (df["low"] - df["close"].shift()).abs()
    tr = pd.concat([high_low, high_close, low_close], axis=1).max(axis=1)
    return tr.ewm(alpha=1 / period, adjust=False).mean()


def _last(series: pd.Series) -> Optional[float]:
    if series is None or series.empty:
        return None
    v = series.iloc[-1]
    if v is None or (isinstance(v, float) and math.isnan(v)):
        return None
    return round(float(v), 4)


def momentum(series: pd.Series, period: int = 10) -> Optional[float]:
    if len(series) <= period:
        return None
    return round(float(series.iloc[-1] - series.iloc[-period - 1]), 4)


def trend_strength(df: pd.DataFrame) -> str:
    e20 = _last(ema(df["close"], 20))
    e50 = _last(ema(df["close"], 50))
    if e20 is None or e50 is None:
        return "unknown"
    if e20 > e50 * 1.01:
        return "strong_up"
    if e20 > e50:
        return "up"
    if e20 < e50 * 0.99:
        return "strong_down"
    return "down"


def support_resistance(df: pd.DataFrame, lookback: int = 60):
    window = df.tail(lookback)
    if window.empty:
        return {"support": None, "resistance": None}
    return {
        "support": round(float(window["low"].min()), 2),
        "resistance": round(float(window["high"].max()), 2),
    }


def volatility(series: pd.Series, period: int = 20) -> Optional[float]:
    returns = series.pct_change().dropna()
    if len(returns) < period:
        return None
    return round(float(returns.tail(period).std() * 100), 4)


def compute_all(df: pd.DataFrame) -> dict:
    """Return the latest value of every indicator."""
    close = df["close"]
    macd_line, signal_line, hist = macd(close)
    sr = support_resistance(df)
    return {
        "ema_20": _last(ema(close, 20)),
        "ema_50": _last(ema(close, 50)),
        "sma_20": _last(sma(close, 20)),
        "rsi_14": _last(rsi(close)),
        "macd": _last(macd_line),
        "macd_signal": _last(signal_line),
        "macd_hist": _last(hist),
        "vwap": _last(vwap(df)),
        "atr_14": _last(atr(df)),
        "momentum_10": momentum(close),
        "trend_strength": trend_strength(df),
        "support": sr["support"],
        "resistance": sr["resistance"],
        "volatility_20": volatility(close),
        "last_close": _last(close),
    }