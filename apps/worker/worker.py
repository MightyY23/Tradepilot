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