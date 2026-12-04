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