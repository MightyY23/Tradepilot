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