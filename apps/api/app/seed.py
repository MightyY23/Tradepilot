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