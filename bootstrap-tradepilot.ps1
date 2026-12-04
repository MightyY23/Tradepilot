# =====================================================================
# TradePilot AI - Phase 1 Bootstrap Script (Windows PowerShell)
# Creates a runnable monorepo: apps/api, apps/web, apps/worker + infra
# Auth DISABLED for Phase 1. Live trading DISABLED. Paper-safe defaults.
# =====================================================================

$ErrorActionPreference = "Stop"
$root = Get-Location
Write-Host "Bootstrapping TradePilot into $root" -ForegroundColor Cyan

function Write-File($Path, $Content) {
    $full = Join-Path $root $Path
    $dir = Split-Path $full -Parent
    if (!(Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    # Write UTF-8 without BOM
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($full, $Content, $enc)
    Write-Host "  wrote $Path" -ForegroundColor DarkGray
}

# ---------------------------------------------------------------------
# Root files
# ---------------------------------------------------------------------
Write-File ".gitignore" @'
# Python
__pycache__/
*.py[cod]
.venv/
venv/
*.egg-info/
.pytest_cache/
.mypy_cache/
tradepilot.db
# Node
node_modules/
.next/
out/
dist/
# Env
.env
.env.local
*.local
# OS/IDE
.DS_Store
.vscode/
.idea/
'@

Write-File "README.md" @'
# TradePilot AI - Phase 1 Foundation

Monorepo:

- `apps/api` - FastAPI backend (market data, dashboard, system health)
- `apps/web` - Next.js dashboard
- `apps/worker` - persistent background worker foundation
- `infra` - Docker Compose, env templates

## Safety defaults
Phase 1 runs with **authentication disabled** (local dev only) and
**live trading disabled**. The API refuses to start with auth disabled
unless `TRADEPILOT_ENV=development`.

## Market data
Primary: Yahoo Finance (via `yfinance`). Fallback: clearly labelled
`SIMULATED` data. Every observation carries a `status` field:
`REALTIME | DELAYED | CACHED | STALE | SIMULATED | UNAVAILABLE`.

## Quick start (no Docker)

### 1. Backend
```
cd apps/api
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
copy .env.example .env
uvicorn app.main:app --reload --port 8000
```
Check http://localhost:8000/docs and http://localhost:8000/api/dashboard

### 2. Frontend
```
cd apps/web
npm install
copy .env.local.example .env.local
npm run dev
```
Open http://localhost:3000

### 3. Worker
```
cd apps/worker
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
python worker.py
```

### Docker
```
cd infra
docker compose up --build
```

### Tests
```
cd apps/api
pytest
```
'@

# ---------------------------------------------------------------------
# apps/api
# ---------------------------------------------------------------------
Write-File "apps/api/requirements.txt" @'
fastapi==0.115.0
uvicorn[standard]==0.30.6
sqlalchemy==2.0.35
alembic==1.13.3
pydantic==2.9.2
pydantic-settings==2.5.2
python-dotenv==1.0.1
yfinance==0.2.44
pandas==2.2.3
httpx==0.27.2
pytest==8.3.3
'@

Write-File "apps/api/.env.example" @'
TRADEPILOT_ENV=development
AUTH_DISABLED=true
# SQLite dev fallback; swap for Postgres/Supabase in production
DATABASE_URL=sqlite:///./tradepilot.db
# DATABASE_URL=postgresql+psycopg://user:pass@localhost:5432/tradepilot
MARKET_DATA_PRIMARY=yahoo
ALLOW_SIMULATED_FALLBACK=true
# Financial safety - do not change in Phase 1
PAPER_SAFE=true
LIVE_TRADING_ENABLED=false
ENABLE_LIVE_TRADING=false
DHAN_ENABLED=false
CORS_ORIGINS=http://localhost:3000
'@

Write-File "apps/api/app/__init__.py" ""

Write-File "apps/api/app/config.py" @'
from pydantic_settings import BaseSettings, SettingsConfigDict

class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    tradepilot_env: str = "development"
    auth_disabled: bool = True
    database_url: str = "sqlite:///./tradepilot.db"
    market_data_primary: str = "yahoo"
    allow_simulated_fallback: bool = True

    paper_safe: bool = True
    live_trading_enabled: bool = False
    enable_live_trading: bool = False
    dhan_enabled: bool = False

    cors_origins: str = "http://localhost:3000"

    @property
    def cors_list(self) -> list[str]:
        return [o.strip() for o in self.cors_origins.split(",") if o.strip()]

settings = Settings()

def enforce_safety() -> None:
    """Fail-closed guards. Called at startup."""
    if settings.auth_disabled and settings.tradepilot_env != "development":
        raise RuntimeError(
            "AUTH_DISABLED=true is only allowed when TRADEPILOT_ENV=development"
        )
    if settings.enable_live_trading or settings.live_trading_enabled:
        raise RuntimeError("Live trading must stay disabled in Phase 1")
'@

Write-File "apps/api/app/db.py" @'
from sqlalchemy import create_engine
from sqlalchemy.orm import declarative_base, sessionmaker

from app.config import settings

connect_args = {}
if settings.database_url.startswith("sqlite"):
    connect_args = {"check_same_thread": False}

engine = create_engine(settings.database_url, connect_args=connect_args, future=True)
SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False)
Base = declarative_base()

def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
'@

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
'@

Write-File "apps/api/app/seed.py" @'
from app.db import SessionLocal
from app.models import Instrument

DEFAULT_INSTRUMENTS = [
    ("^NSEI", "NIFTY 50", "NSE"),
    ("^NSEBANK", "BANK NIFTY", "NSE"),
    ("RELIANCE.NS", "Reliance Industries", "NSE"),
    ("TCS.NS", "Tata Consultancy Services", "NSE"),
    ("HDFCBANK.NS", "HDFC Bank", "NSE"),
    ("INFY.NS", "Infosys", "NSE"),
]

def seed_instruments() -> None:
    db = SessionLocal()
    try:
        existing = {i.symbol for i in db.query(Instrument).all()}
        for symbol, name, exch in DEFAULT_INSTRUMENTS:
            if symbol not in existing:
                db.add(Instrument(symbol=symbol, name=name, exchange=exch))
        db.commit()
    finally:
        db.close()
'@

Write-File "apps/api/app/market_data.py" @'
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
'@

Write-File "apps/api/app/routers/__init__.py" ""

Write-File "apps/api/app/routers/health.py" @'
from fastapi import APIRouter

from app.config import settings

router = APIRouter(prefix="/api/health", tags=["health"])

@router.get("")
def health():
    return {
        "status": "ok",
        "env": settings.tradepilot_env,
        "auth_disabled": settings.auth_disabled,
        "paper_safe": settings.paper_safe,
        "live_trading_enabled": settings.live_trading_enabled,
        "market_data_primary": settings.market_data_primary,
    }
'@

Write-File "apps/api/app/routers/market.py" @'
from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.db import get_db
from app.market_data import get_quotes
from app.models import Instrument, MarketPrice

router = APIRouter(prefix="/api/market", tags=["market"])

@router.get("/instruments")
def list_instruments(db: Session = Depends(get_db)):
    rows = db.query(Instrument).all()
    return [{"symbol": r.symbol, "name": r.name, "exchange": r.exchange} for r in rows]

@router.get("/quotes")
def quotes(db: Session = Depends(get_db)):
    symbols = [i.symbol for i in db.query(Instrument).all()]
    data = get_quotes(symbols)
    # persist latest snapshot
    for q in data:
        db.add(MarketPrice(symbol=q.symbol, price=q.price, change_pct=q.change_pct,
                           status=q.status, source=q.source))
    db.commit()
    return [q.to_dict() for q in data]
'@

Write-File "apps/api/app/routers/dashboard.py" @'
from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.config import settings
from app.db import get_db
from app.market_data import get_quotes
from app.models import Instrument

router = APIRouter(prefix="/api/dashboard", tags=["dashboard"])

@router.get("")
def dashboard(db: Session = Depends(get_db)):
    instruments = db.query(Instrument).all()
    quotes = get_quotes([i.symbol for i in instruments])
    qmap = {q.symbol: q for q in quotes}

    def card(symbol):
        q = qmap.get(symbol)
        return q.to_dict() if q else None

    advancers = sum(1 for q in quotes if q.change_pct > 0)
    decliners = sum(1 for q in quotes if q.change_pct < 0)
    any_simulated = any(q.status == "SIMULATED" for q in quotes)

    return {
        "market_overview": {
            "nifty": card("^NSEI"),
            "banknifty": card("^NSEBANK"),
        },
        "breadth": {"advancers": advancers, "decliners": decliners},
        "watchlist": [q.to_dict() for q in quotes],
        "portfolio": {
            "equity": 1000000.0,
            "cash": 1000000.0,
            "open_positions": 0,
            "daily_pnl": 0.0,
            "note": "Paper portfolio seed values (Phase 1, no trades yet)",
        },
        "system": {
            "paper_safe": settings.paper_safe,
            "live_trading_enabled": settings.live_trading_enabled,
            "data_contains_simulated": any_simulated,
            "worker_status": "unverified",
        },
    }
'@

Write-File "apps/api/app/main.py" @'
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.config import settings, enforce_safety
from app.db import Base, engine
from app.routers import dashboard, health, market
from app.seed import seed_instruments

@asynccontextmanager
async def lifespan(app: FastAPI):
    enforce_safety()
    Base.metadata.create_all(bind=engine)
    seed_instruments()
    yield

app = FastAPI(title="TradePilot AI API", version="0.1.0", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_list,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(health.router)
app.include_router(market.router)
app.include_router(dashboard.router)

@app.get("/")
def root():
    return {"name": "TradePilot AI", "phase": 1, "docs": "/docs"}
'@

Write-File "apps/api/tests/__init__.py" ""

Write-File "apps/api/tests/test_api.py" @'
from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)

def test_health():
    r = client.get("/api/health")
    assert r.status_code == 200
    body = r.json()
    assert body["live_trading_enabled"] is False
    assert body["paper_safe"] is True

def test_dashboard_shape():
    r = client.get("/api/dashboard")
    assert r.status_code == 200
    body = r.json()
    assert "market_overview" in body
    assert "watchlist" in body
    assert "system" in body

def test_quotes_have_status():
    r = client.get("/api/market/quotes")
    assert r.status_code == 200
    for q in r.json():
        assert q["status"] in {
            "REALTIME", "DELAYED", "CACHED", "STALE", "SIMULATED", "UNAVAILABLE"
        }
'@

Write-File "apps/api/Dockerfile" @'
FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY . .
EXPOSE 8000
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
'@

# ---------------------------------------------------------------------
# apps/worker
# ---------------------------------------------------------------------
Write-File "apps/worker/requirements.txt" @'
httpx==0.27.2
python-dotenv==1.0.1
'@

Write-File "apps/worker/.env.example" @'
API_BASE_URL=http://localhost:8000
WORKER_INTERVAL_SECONDS=30
WORKER_ID=worker-local-1
'@

Write-File "apps/worker/worker.py" @'
"""TradePilot background worker - Phase 1 foundation.

Durable-execution concepts (leases, fencing, heartbeats) are stubbed as a
single-process loop here. It only READS market data via the API. It never
places orders. Trading authority stays in the deterministic backend.
"""
import os
import time
from datetime import datetime, timezone

import httpx
from dotenv import load_dotenv

load_dotenv()

API_BASE = os.getenv("API_BASE_URL", "http://localhost:8000")
INTERVAL = int(os.getenv("WORKER_INTERVAL_SECONDS", "30"))
WORKER_ID = os.getenv("WORKER_ID", "worker-local-1")

def heartbeat():
    print(f"[{datetime.now(timezone.utc).isoformat()}] {WORKER_ID} heartbeat")

def refresh_market_data():
    try:
        r = httpx.get(f"{API_BASE}/api/market/quotes", timeout=30)
        r.raise_for_status()
        data = r.json()
        sim = sum(1 for q in data if q["status"] == "SIMULATED")
        print(f"  refreshed {len(data)} quotes ({sim} simulated)")
    except Exception as e:
        print(f"  market refresh failed: {e}")

def main():
    print(f"TradePilot worker {WORKER_ID} starting. API={API_BASE}")
    while True:
        heartbeat()
        refresh_market_data()
        time.sleep(INTERVAL)

if __name__ == "__main__":
    main()
'@

Write-File "apps/worker/Dockerfile" @'
FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY . .
CMD ["python", "worker.py"]
'@

# ---------------------------------------------------------------------
# apps/web
# ---------------------------------------------------------------------
Write-File "apps/web/package.json" @'
{
  "name": "tradepilot-web",
  "version": "0.1.0",
  "private": true,
  "scripts": {
    "dev": "next dev",
    "build": "next build",
    "start": "next start",
    "lint": "next lint"
  },
  "dependencies": {
    "next": "14.2.13",
    "react": "18.3.1",
    "react-dom": "18.3.1"
  },
  "devDependencies": {
    "@types/node": "20.16.5",
    "@types/react": "18.3.5",
    "autoprefixer": "10.4.20",
    "postcss": "8.4.47",
    "tailwindcss": "3.4.12",
    "typescript": "5.6.2"
  }
}
'@

Write-File "apps/web/.env.local.example" @'
NEXT_PUBLIC_API_BASE=http://localhost:8000
'@

Write-File "apps/web/tsconfig.json" @'
{
  "compilerOptions": {
    "target": "ES2020",
    "lib": ["dom", "dom.iterable", "esnext"],
    "allowJs": true,
    "skipLibCheck": true,
    "strict": true,
    "noEmit": true,
    "esModuleInterop": true,
    "module": "esnext",
    "moduleResolution": "bundler",
    "resolveJsonModule": true,
    "isolatedModules": true,
    "jsx": "preserve",
    "incremental": true,
    "plugins": [{ "name": "next" }],
    "paths": { "@/*": ["./*"] }
  },
  "include": ["next-env.d.ts", "**/*.ts", "**/*.tsx", ".next/types/**/*.ts"],
  "exclude": ["node_modules"]
}
'@

Write-File "apps/web/next.config.mjs" @'
/** @type {import("next").NextConfig} */
const nextConfig = { reactStrictMode: true };
export default nextConfig;
'@

Write-File "apps/web/postcss.config.mjs" @'
export default { plugins: { tailwindcss: {}, autoprefixer: {} } };
'@

Write-File "apps/web/tailwind.config.ts" @'
import type { Config } from "tailwindcss";

const config: Config = {
  content: ["./app/**/*.{ts,tsx}", "./components/**/*.{ts,tsx}"],
  theme: { extend: {} },
  plugins: [],
};
export default config;
'@

Write-File "apps/web/next-env.d.ts" @'
/// <reference types="next" />
/// <reference types="next/image-types/global" />
'@

Write-File "apps/web/app/globals.css" @'
@tailwind base;
@tailwind components;
@tailwind utilities;

:root { color-scheme: dark; }
body { background: #0a0e17; color: #e6edf3; }
'@

Write-File "apps/web/app/layout.tsx" @'
import "./globals.css";
import type { Metadata } from "next";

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
      <body>{children}</body>
    </html>
  );
}
'@

Write-File "apps/web/app/page.tsx" @'
async function getDashboard() {
  const base = process.env.NEXT_PUBLIC_API_BASE || "http://localhost:8000";
  try {
    const res = await fetch(`${base}/api/dashboard`, { cache: "no-store" });
    if (!res.ok) return null;
    return res.json();
  } catch {
    return null;
  }
}

function StatusBadge({ status }: { status: string }) {
  const colors: Record<string, string> = {
    REALTIME: "#2ea043",
    DELAYED: "#d29922",
    SIMULATED: "#8957e5",
    UNAVAILABLE: "#f85149",
  };
  return (
    <span
      style={{
        background: colors[status] || "#444",
        padding: "2px 8px",
        borderRadius: 6,
        fontSize: 11,
        fontWeight: 600,
      }}
    >
      {status}
    </span>
  );
}

export default async function Home() {
  const data = await getDashboard();

  if (!data) {
    return (
      <main style={{ padding: 32 }}>
        <h1>TradePilot AI</h1>
        <p style={{ color: "#f85149" }}>
          Backend not reachable. Start the API at http://localhost:8000
        </p>
      </main>
    );
  }

  return (
    <main style={{ padding: 32, maxWidth: 1100, margin: "0 auto" }}>
      <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
        <h1 style={{ fontSize: 24, fontWeight: 700 }}>TradePilot AI - Dashboard</h1>
        <div style={{ fontSize: 12 }}>
          {data.system.live_trading_enabled ? (
            <span style={{ color: "#f85149" }}>LIVE</span>
          ) : (
            <span style={{ color: "#2ea043" }}>PAPER-SAFE</span>
          )}
        </div>
      </div>

      {data.system.data_contains_simulated && (
        <div style={{ marginTop: 12, padding: 10, background: "#211a2e",
          border: "1px solid #8957e5", borderRadius: 8, fontSize: 13 }}>
          Some values are SIMULATED (Yahoo unavailable). Not real market data.
        </div>
      )}

      <section style={{ display: "grid", gridTemplateColumns: "1fr 1fr 1fr 1fr",
        gap: 16, marginTop: 24 }}>
        <Card label="Equity" value={`Rs ${data.portfolio.equity.toLocaleString()}`} />
        <Card label="Cash" value={`Rs ${data.portfolio.cash.toLocaleString()}`} />
        <Card label="Open Positions" value={String(data.portfolio.open_positions)} />
        <Card label="Daily P&L" value={`Rs ${data.portfolio.daily_pnl}`} />
      </section>

      <h2 style={{ marginTop: 32, fontSize: 18 }}>Watchlist</h2>
      <table style={{ width: "100%", marginTop: 12, borderCollapse: "collapse" }}>
        <thead>
          <tr style={{ textAlign: "left", color: "#8b949e", fontSize: 12 }}>
            <th style={{ padding: 8 }}>Symbol</th>
            <th>Price</th>
            <th>Change %</th>
            <th>Status</th>
            <th>Source</th>
          </tr>
        </thead>
        <tbody>
          {data.watchlist.map((q: any) => (
            <tr key={q.symbol} style={{ borderTop: "1px solid #21262d" }}>
              <td style={{ padding: 8, fontWeight: 600 }}>{q.symbol}</td>
              <td>{q.price}</td>
              <td style={{ color: q.change_pct >= 0 ? "#2ea043" : "#f85149" }}>
                {q.change_pct}%
              </td>
              <td><StatusBadge status={q.status} /></td>
              <td style={{ color: "#8b949e" }}>{q.source}</td>
            </tr>
          ))}
        </tbody>
      </table>

      <p style={{ marginTop: 32, fontSize: 12, color: "#8b949e" }}>
        Worker status: {data.system.worker_status} - Phase 1 foundation
      </p>
    </main>
  );
}

function Card({ label, value }: { label: string; value: string }) {
  return (
    <div style={{ background: "#0d1117", border: "1px solid #21262d",
      borderRadius: 10, padding: 16 }}>
      <div style={{ fontSize: 12, color: "#8b949e" }}>{label}</div>
      <div style={{ fontSize: 20, fontWeight: 700, marginTop: 6 }}>{value}</div>
    </div>
  );
}
'@

Write-File "apps/web/Dockerfile" @'
FROM node:20-alpine
WORKDIR /app
COPY package.json ./
RUN npm install
COPY . .
RUN npm run build
EXPOSE 3000
CMD ["npm", "start"]
'@

# ---------------------------------------------------------------------
# infra
# ---------------------------------------------------------------------
Write-File "infra/docker-compose.yml" @'
services:
  db:
    image: postgres:16
    environment:
      POSTGRES_USER: tradepilot
      POSTGRES_PASSWORD: tradepilot
      POSTGRES_DB: tradepilot
    ports:
      - "5432:5432"
    volumes:
      - pgdata:/var/lib/postgresql/data

  api:
    build: ../apps/api
    environment:
      TRADEPILOT_ENV: development
      AUTH_DISABLED: "true"
      DATABASE_URL: postgresql+psycopg://tradepilot:tradepilot@db:5432/tradepilot
      CORS_ORIGINS: http://localhost:3000
    ports:
      - "8000:8000"
    depends_on:
      - db

  worker:
    build: ../apps/worker
    environment:
      API_BASE_URL: http://api:8000
      WORKER_INTERVAL_SECONDS: "30"
    depends_on:
      - api

  web:
    build: ../apps/web
    environment:
      NEXT_PUBLIC_API_BASE: http://localhost:8000
    ports:
      - "3000:3000"
    depends_on:
      - api

volumes:
  pgdata:
'@

Write-File "infra/README.md" @'
Infra

docker compose up --build starts Postgres, API, worker and web.

If you use the Postgres URL, add psycopg[binary]==3.2.3 to
apps/api/requirements.txt. The default SQLite path needs no extra driver.
'@

# ---------------------------------------------------------------------
# CI
# ---------------------------------------------------------------------
Write-File ".github/workflows/ci.yml" @'
name: CI

on:
  push:
    branches: [main]
  pull_request:

jobs:
  api-tests:
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: apps/api
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with:
          python-version: "3.12"
      - run: pip install -r requirements.txt
      - run: pytest -q

  web-build:
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: apps/web
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: "20"
      - run: npm install
      - run: npm run build
'@

Write-Host ""
Write-Host "Done. TradePilot Phase 1 monorepo created." -ForegroundColor Green
Write-Host ""
Write-Host "Next steps:" -ForegroundColor Cyan
Write-Host "  1) Backend:  cd apps/api;  python -m venv .venv; .\.venv\Scripts\Activate.ps1; pip install -r requirements.txt; uvicorn app.main:app --reload"
Write-Host "  2) Web:      cd apps/web;  npm install; npm run dev"
Write-Host "  3) Worker:   cd apps/worker; python -m venv .venv; .\.venv\Scripts\Activate.ps1; pip install -r requirements.txt; python worker.py"
Write-Host ""
Write-Host "Then commit:" -ForegroundColor Cyan
Write-Host "  git add .; git commit -m 'Build TradePilot Phase 1 foundation'; git push origin main"
