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