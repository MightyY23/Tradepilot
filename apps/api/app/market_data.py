"""Market data provider abstraction.

Primary: Yahoo Finance (yfinance). Fallback: clearly labelled SIMULATED.
Every quote carries an explicit status so the UI never shows fake data
as if it were real. Phase 2 adds historical OHLCV + a hard timeout.
"""
from __future__ import annotations

import random
from dataclasses import dataclass, asdict
from datetime import datetime, timezone, timedelta

import pandas as pd

from app.config import settings

STATUS_REALTIME = "REALTIME"
STATUS_DELAYED = "DELAYED"
STATUS_SIMULATED = "SIMULATED"
STATUS_UNAVAILABLE = "UNAVAILABLE"

YF_TIMEOUT = 6  # seconds; prevents slow SSR you saw in Phase 1


@dataclass
class Quote:
    symbol: str
    price: float
    change_pct: float
    status: str
    source: str
    captured_at: str

    def dict(self) -> dict:
        return asdict(self)


def _simulated_quote(symbol: str) -> Quote:
    base = 100 + (abs(hash(symbol)) % 2000)
    price = round(base * (1 + random.uniform(-0.01, 0.01)), 2)
    return Quote(
        symbol=symbol,
        price=price,
        change_pct=round(random.uniform(-1.5, 1.5), 2),
        status=STATUS_SIMULATED,
        source="simulator",
        captured_at=datetime.now(timezone.utc).isoformat(),
    )


def _yahoo_quote(symbol: str) -> Quote | None:
    try:
        import yfinance as yf

        t = yf.Ticker(symbol)
        hist = t.history(period="2d", timeout=YF_TIMEOUT)
        if hist is None or hist.empty:
            return None
        last = float(hist["Close"].iloc[-1])
        prev = float(hist["Close"].iloc[-2]) if len(hist) > 1 else last
        change_pct = round(((last - prev) / prev) * 100, 2) if prev else 0.0
        return Quote(
            symbol=symbol,
            price=round(last, 2),
            change_pct=change_pct,
            status=STATUS_DELAYED,
            source="yahoo",
            captured_at=datetime.now(timezone.utc).isoformat(),
        )
    except Exception:
        return None


def get_quote(symbol: str) -> Quote:
    if settings.market_data_primary == "yahoo":
        q = _yahoo_quote(symbol)
        if q is not None:
            return q
    if settings.allow_simulated_fallback:
        return _simulated_quote(symbol)
    return Quote(symbol, 0.0, 0.0, STATUS_UNAVAILABLE, "none",
                 datetime.now(timezone.utc).isoformat())


def get_quotes(symbols: list[str]) -> list[Quote]:
    return [get_quote(s) for s in symbols]


# ---------------- Historical OHLCV ----------------

def _simulated_history(symbol: str, days: int) -> tuple[pd.DataFrame, str]:
    random.seed(abs(hash(symbol)) % (2**32))
    base = 100 + (abs(hash(symbol)) % 2000)
    rows = []
    price = float(base)
    start = datetime.now(timezone.utc) - timedelta(days=days)
    for i in range(days):
        drift = random.uniform(-0.02, 0.02)
        o = price
        c = round(price * (1 + drift), 2)
        h = round(max(o, c) * (1 + random.uniform(0, 0.01)), 2)
        low = round(min(o, c) * (1 - random.uniform(0, 0.01)), 2)
        vol = random.randint(500_000, 5_000_000)
        rows.append({
            "date": (start + timedelta(days=i)).date().isoformat(),
            "open": round(o, 2), "high": h, "low": low,
            "close": c, "volume": vol,
        })
        price = c
    return pd.DataFrame(rows), STATUS_SIMULATED


def get_history(symbol: str, days: int = 180) -> tuple[pd.DataFrame, str]:
    """Return (DataFrame[date,open,high,low,close,volume], status)."""
    if settings.market_data_primary == "yahoo":
        try:
            import yfinance as yf

            period = f"{max(days, 60)}d"
            raw = yf.Ticker(symbol).history(period=period, timeout=YF_TIMEOUT)
            if raw is not None and not raw.empty:
                df = raw.reset_index().rename(columns={
                    "Date": "date", "Open": "open", "High": "high",
                    "Low": "low", "Close": "close", "Volume": "volume",
                })
                df["date"] = pd.to_datetime(df["date"]).dt.date.astype(str)
                df = df[["date", "open", "high", "low", "close", "volume"]]
                return df.reset_index(drop=True), STATUS_DELAYED
        except Exception:
            pass
    if settings.allow_simulated_fallback:
        return _simulated_history(symbol, days)
    return pd.DataFrame(columns=["date", "open", "high", "low", "close", "volume"]), STATUS_UNAVAILABLE