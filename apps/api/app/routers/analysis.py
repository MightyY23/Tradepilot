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