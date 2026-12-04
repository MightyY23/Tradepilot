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