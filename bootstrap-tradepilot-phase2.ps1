# =====================================================================
# TradePilot AI - Phase 2 Bootstrap (Market Intelligence)
# Adds: historical OHLCV, deterministic indicators, stock analysis,
# watchlists, market regime detection, candlestick chart UI.
# Patches: market_data.py (adds timeout + history), models.py (watchlist),
# main.py (new routers), web page nav + new pages.
# Safe to re-run; files are overwritten.
# =====================================================================

$ErrorActionPreference = "Stop"
$root = Get-Location
Write-Host "Bootstrapping TradePilot Phase 2 into $root" -ForegroundColor Cyan

function Write-File($Path, $Content) {
    $full = Join-Path $root $Path
    $dir = Split-Path $full -Parent
    if (!(Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($full, $Content, $enc)
    Write-Host "  wrote $Path" -ForegroundColor DarkGray
}

if (!(Test-Path (Join-Path $root "apps/api/app/main.py"))) {
    Write-Host "ERROR: run this from the repo root after Phase 1." -ForegroundColor Red
    exit 1
}

# ---------------------------------------------------------------------
# API: deterministic indicators (pure python/pandas, no look-ahead)
# ---------------------------------------------------------------------
Write-File "apps/api/app/indicators.py" @'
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
'@

# ---------------------------------------------------------------------
# API: patch market_data.py - add timeout + historical OHLCV
# ---------------------------------------------------------------------
Write-File "apps/api/app/market_data.py" @'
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
'@

# ---------------------------------------------------------------------
# API: patch models.py - add WatchlistItem
# ---------------------------------------------------------------------
Write-File "apps/api/app/models.py" @'
from datetime import datetime, timezone

from sqlalchemy import DateTime, Float, Integer, String
from sqlalchemy.orm import Mapped, mapped_column

from app.db import Base


def _now():
    return datetime.now(timezone.utc)


class Instrument(Base):
    __tablename__ = "instruments"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    symbol: Mapped[str] = mapped_column(String(32), unique=True, index=True)
    name: Mapped[str] = mapped_column(String(128))
    exchange: Mapped[str] = mapped_column(String(32), default="NSE")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class MarketPrice(Base):
    __tablename__ = "market_prices"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    symbol: Mapped[str] = mapped_column(String(32), index=True)
    price: Mapped[float] = mapped_column(Float)
    change_pct: Mapped[float] = mapped_column(Float, default=0.0)
    status: Mapped[str] = mapped_column(String(16), default="UNAVAILABLE")
    source: Mapped[str] = mapped_column(String(32), default="unknown")
    captured_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class WatchlistItem(Base):
    __tablename__ = "watchlist_items"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    symbol: Mapped[str] = mapped_column(String(32), unique=True, index=True)
    added_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)
'@

# ---------------------------------------------------------------------
# API: market regime detector (deterministic rules)
# ---------------------------------------------------------------------
Write-File "apps/api/app/regime.py" @'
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
'@

# ---------------------------------------------------------------------
# API: stock analysis router
# ---------------------------------------------------------------------
Write-File "apps/api/app/routers/analysis.py" @'
from fastapi import APIRouter, Query
from fastapi.responses import JSONResponse

from app.indicators import compute_all
from app.market_data import get_history, get_quote
from app.regime import detect_regime

router = APIRouter(prefix="/api/analysis", tags=["analysis"])


@router.get("/{symbol}")
def analyze(symbol: str, days: int = Query(180, ge=60, le=750)):
    symbol = symbol.upper()
    df, status = get_history(symbol, days)
    if df.empty:
        return JSONResponse(status_code=404,
                            content={"symbol": symbol, "status": status,
                                     "error": "no history available"})
    quote = get_quote(symbol)
    indicators = compute_all(df)
    regime = detect_regime(df)
    candles = df.tail(120).to_dict(orient="records")
    return {
        "symbol": symbol,
        "data_status": status,
        "quote": quote.dict(),
        "indicators": indicators,
        "regime": regime,
        "candles": candles,
        "bars": len(df),
    }
'@

# ---------------------------------------------------------------------
# API: watchlist router
# ---------------------------------------------------------------------
Write-File "apps/api/app/routers/watchlist.py" @'
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy.orm import Session

from app.db import get_db
from app.market_data import get_quotes
from app.models import WatchlistItem

router = APIRouter(prefix="/api/watchlist", tags=["watchlist"])


class AddSymbol(BaseModel):
    symbol: str


@router.get("")
def list_watchlist(db: Session = Depends(get_db)):
    items = db.query(WatchlistItem).all()
    symbols = [i.symbol for i in items]
    quotes = {q.symbol: q.dict() for q in get_quotes(symbols)} if symbols else {}
    return [{"symbol": s, "quote": quotes.get(s)} for s in symbols]


@router.post("")
def add_symbol(body: AddSymbol, db: Session = Depends(get_db)):
    sym = body.symbol.upper().strip()
    if not sym:
        raise HTTPException(400, "symbol required")
    if db.query(WatchlistItem).filter_by(symbol=sym).first():
        raise HTTPException(409, "already in watchlist")
    db.add(WatchlistItem(symbol=sym))
    db.commit()
    return {"symbol": sym, "added": True}


@router.delete("/{symbol}")
def remove_symbol(symbol: str, db: Session = Depends(get_db)):
    sym = symbol.upper().strip()
    item = db.query(WatchlistItem).filter_by(symbol=sym).first()
    if not item:
        raise HTTPException(404, "not found")
    db.delete(item)
    db.commit()
    return {"symbol": sym, "removed": True}
'@

# ---------------------------------------------------------------------
# API: patch main.py - register new routers
# ---------------------------------------------------------------------
Write-File "apps/api/app/main.py" @'
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.config import settings, enforce_safety
from app.db import Base, engine
from app.routers import analysis, dashboard, health, market, watchlist
from app.seed import seed_instruments


@asynccontextmanager
async def lifespan(app: FastAPI):
    enforce_safety()
    Base.metadata.create_all(bind=engine)
    seed_instruments()
    yield


app = FastAPI(title="TradePilot AI API", version="0.2.0", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_list,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(health.router)
app.include_router(market.router)
app.include_router(dashboard.router)
app.include_router(analysis.router)
app.include_router(watchlist.router)


@app.get("/")
def root():
    return {"name": "TradePilot AI", "phase": 2, "docs": "/docs"}
'@

# ---------------------------------------------------------------------
# API: Phase 2 tests
# ---------------------------------------------------------------------
Write-File "apps/api/tests/test_indicators.py" @'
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
'@

Write-File "apps/api/tests/test_analysis_api.py" @'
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
'@

# ---------------------------------------------------------------------
# WEB: shared API helper
# ---------------------------------------------------------------------
Write-File "apps/web/lib/api.ts" @'
export const API_BASE =
  process.env.NEXT_PUBLIC_API_BASE || "http://localhost:8000";

export async function apiGet(path: string) {
  try {
    const res = await fetch(`${API_BASE}${path}`, { cache: "no-store" });
    if (!res.ok) return null;
    return res.json();
  } catch {
    return null;
  }
}
'@

# ---------------------------------------------------------------------
# WEB: simple nav component
# ---------------------------------------------------------------------
Write-File "apps/web/components/Nav.tsx" @'
import Link from "next/link";

const links = [
  { href: "/", label: "Dashboard" },
  { href: "/markets", label: "Markets" },
  { href: "/analysis/RELIANCE.NS", label: "Stock Analysis" },
];

export default function Nav() {
  return (
    <nav style={{ display: "flex", gap: 16, padding: "12px 32px",
      borderBottom: "1px solid #21262d", background: "#0d1117" }}>
      <span style={{ fontWeight: 700, color: "#8957e5" }}>TradePilot AI</span>
      {links.map((l) => (
        <Link key={l.href} href={l.href}
          style={{ color: "#8b949e", textDecoration: "none" }}>
          {l.label}
        </Link>
      ))}
    </nav>
  );
}
'@

# ---------------------------------------------------------------------
# WEB: patch layout to include nav
# ---------------------------------------------------------------------
Write-File "apps/web/app/layout.tsx" @'
import "./globals.css";
import type { Metadata } from "next";
import Nav from "../components/Nav";

export const metadata: Metadata = {
  title: "TradePilot AI",
  description: "AI quantitative trading research platform",
};

export default function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  return (
    <html lang="en">
      <body>
        <Nav />
        {children}
      </body>
    </html>
  );
}
'@

# ---------------------------------------------------------------------
# WEB: markets page
# ---------------------------------------------------------------------
Write-File "apps/web/app/markets/page.tsx" @'
import Link from "next/link";
import { apiGet } from "../../lib/api";

export const dynamic = "force-dynamic";

export default async function Markets() {
  const quotes = (await apiGet("/api/market/quotes")) || [];
  return (
    <main style={{ padding: 32, maxWidth: 1000, margin: "0 auto" }}>
      <h1 style={{ fontSize: 22, fontWeight: 700 }}>Markets</h1>
      <table style={{ width: "100%", marginTop: 16, borderCollapse: "collapse" }}>
        <thead>
          <tr style={{ textAlign: "left", color: "#8b949e", fontSize: 12 }}>
            <th style={{ padding: 8 }}>Symbol</th><th>Price</th>
            <th>Change %</th><th>Status</th><th></th>
          </tr>
        </thead>
        <tbody>
          {quotes.map((q: any) => (
            <tr key={q.symbol} style={{ borderTop: "1px solid #21262d" }}>
              <td style={{ padding: 8, fontWeight: 600 }}>{q.symbol}</td>
              <td>{q.price}</td>
              <td style={{ color: q.change_pct >= 0 ? "#2ea043" : "#f85149" }}>
                {q.change_pct}%
              </td>
              <td>{q.status}</td>
              <td>
                <Link href={`/analysis/${q.symbol}`}
                  style={{ color: "#8957e5" }}>Analyze</Link>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </main>
  );
}
'@

# ---------------------------------------------------------------------
# WEB: candlestick chart (lightweight inline SVG, no deps)
# ---------------------------------------------------------------------
Write-File "apps/web/components/Candles.tsx" @'
"use client";

type Candle = {
  date: string; open: number; high: number;
  low: number; close: number; volume: number;
};

export default function Candles({ candles }: { candles: Candle[] }) {
  if (!candles?.length) return <p>No chart data.</p>;
  const w = 900, h = 320, pad = 30;
  const highs = candles.map((c) => c.high);
  const lows = candles.map((c) => c.low);
  const max = Math.max(...highs), min = Math.min(...lows);
  const range = max - min || 1;
  const bw = (w - pad * 2) / candles.length;
  const y = (v: number) => pad + (h - pad * 2) * (1 - (v - min) / range);

  return (
    <svg width="100%" viewBox={`0 0 ${w} ${h}`} style={{ background: "#0d1117",
      border: "1px solid #21262d", borderRadius: 8 }}>
      {candles.map((c, i) => {
        const x = pad + i * bw + bw / 2;
        const up = c.close >= c.open;
        const color = up ? "#2ea043" : "#f85149";
        return (
          <g key={i}>
            <line x1={x} x2={x} y1={y(c.high)} y2={y(c.low)} stroke={color} />
            <rect x={x - bw * 0.3} width={bw * 0.6}
              y={y(Math.max(c.open, c.close))}
              height={Math.max(1, Math.abs(y(c.open) - y(c.close)))}
              fill={color} />
          </g>
        );
      })}
      <text x={pad} y={16} fill="#8b949e" fontSize="11">
        high {max.toFixed(2)} / low {min.toFixed(2)}
      </text>
    </svg>
  );
}
'@

# ---------------------------------------------------------------------
# WEB: stock analysis page
# ---------------------------------------------------------------------
Write-File "apps/web/app/analysis/[symbol]/page.tsx" @'
import Candles from "../../../components/Candles";
import { apiGet } from "../../../lib/api";

export const dynamic = "force-dynamic";

function Row({ k, v }: { k: string; v: any }) {
  return (
    <tr style={{ borderTop: "1px solid #21262d" }}>
      <td style={{ padding: "6px 8px", color: "#8b949e" }}>{k}</td>
      <td style={{ padding: "6px 8px", fontWeight: 600 }}>
        {v === null || v === undefined ? "-" : String(v)}
      </td>
    </tr>
  );
}

export default async function Analysis({
  params,
}: {
  params: { symbol: string };
}) {
  const symbol = decodeURIComponent(params.symbol);
  const data = await apiGet(`/api/analysis/${encodeURIComponent(symbol)}?days=180`);

  if (!data || data.error) {
    return (
      <main style={{ padding: 32 }}>
        <h1>{symbol}</h1>
        <p style={{ color: "#f85149" }}>No analysis available.</p>
      </main>
    );
  }

  const ind = data.indicators;
  return (
    <main style={{ padding: 32, maxWidth: 1000, margin: "0 auto" }}>
      <div style={{ display: "flex", justifyContent: "space-between" }}>
        <h1 style={{ fontSize: 22, fontWeight: 700 }}>{data.symbol}</h1>
        <span style={{ fontSize: 12, padding: "4px 10px", borderRadius: 6,
          background: data.data_status === "SIMULATED" ? "#8957e5" : "#1f6feb" }}>
          {data.data_status}
        </span>
      </div>

      {data.data_status === "SIMULATED" && (
        <div style={{ marginTop: 10, padding: 8, fontSize: 12,
          border: "1px solid #8957e5", borderRadius: 6 }}>
          Chart and indicators use SIMULATED data (Yahoo unavailable).
        </div>
      )}

      <div style={{ marginTop: 16 }}>
        <Candles candles={data.candles} />
      </div>

      <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 24,
        marginTop: 24 }}>
        <div>
          <h2 style={{ fontSize: 16 }}>Indicators</h2>
          <table style={{ width: "100%", borderCollapse: "collapse", marginTop: 8 }}>
            <tbody>
              <Row k="Last Close" v={ind.last_close} />
              <Row k="EMA 20" v={ind.ema_20} />
              <Row k="EMA 50" v={ind.ema_50} />
              <Row k="SMA 20" v={ind.sma_20} />
              <Row k="RSI 14" v={ind.rsi_14} />
              <Row k="MACD" v={ind.macd} />
              <Row k="MACD signal" v={ind.macd_signal} />
              <Row k="VWAP" v={ind.vwap} />
              <Row k="ATR 14" v={ind.atr_14} />
              <Row k="Momentum 10" v={ind.momentum_10} />
              <Row k="Volatility 20" v={ind.volatility_20} />
              <Row k="Support" v={ind.support} />
              <Row k="Resistance" v={ind.resistance} />
              <Row k="Trend" v={ind.trend_strength} />
            </tbody>
          </table>
        </div>
        <div>
          <h2 style={{ fontSize: 16 }}>Market Regime (rule-based)</h2>
          <div style={{ marginTop: 8, padding: 16, background: "#0d1117",
            border: "1px solid #21262d", borderRadius: 8 }}>
            <div style={{ fontSize: 20, fontWeight: 700 }}>{data.regime.regime}</div>
            <div style={{ fontSize: 13, color: "#8b949e", marginTop: 6 }}>
              {data.regime.reason}
            </div>
            <div style={{ fontSize: 11, color: "#6e7681", marginTop: 10 }}>
              Method: {data.regime.method}. ML classifier arrives in Phase 5.
            </div>
          </div>
        </div>
      </div>
    </main>
  );
}
'@

Write-Host ""
Write-Host "Phase 2 files written." -ForegroundColor Green
Write-Host "Delete tradepilot.db once to pick up the new watchlist table, then:" -ForegroundColor Cyan
Write-Host "  cd apps\api; .\.venv\Scripts\Activate.ps1; pytest; uvicorn app.main:app --reload"
Write-Host "  cd apps\web; npm run dev"
