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