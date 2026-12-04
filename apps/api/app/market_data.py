"""Market data provider abstraction.

Primary: Yahoo Finance (yfinance). Fallback: clearly labelled SIMULATED.
Every quote carries an explicit status so the UI never shows fake data
as if it were real.
"""
from __future__ import annotations

import random
from dataclasses import dataclass, asdict
from datetime import datetime, timezone

from app.config import settings

STATUS_REALTIME = "REALTIME"
STATUS_DELAYED = "DELAYED"
STATUS_SIMULATED = "SIMULATED"
STATUS_UNAVAILABLE = "UNAVAILABLE"

@dataclass
class Quote:
    symbol: str
    price: float
    change_pct: float
    status: str
    source: str
    captured_at: str

    def to_dict(self) -> dict:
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
        hist = t.history(period="2d")
        if hist is None or hist.empty:
            return None
        last = float(hist["Close"].iloc[-1])
        prev = float(hist["Close"].iloc[-2]) if len(hist) > 1 else last
        change_pct = round(((last - prev) / prev) * 100, 2) if prev else 0.0
        return Quote(
            symbol=symbol,
            price=round(last, 2),
            change_pct=change_pct,
            status=STATUS_DELAYED,  # Yahoo is typically delayed, not realtime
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
    return Quote(
        symbol=symbol,
        price=0.0,
        change_pct=0.0,
        status=STATUS_UNAVAILABLE,
        source="none",
        captured_at=datetime.now(timezone.utc).isoformat(),
    )

def get_quotes(symbols: list[str]) -> list[Quote]:
    return [get_quote(s) for s in symbols]