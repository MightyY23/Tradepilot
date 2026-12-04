from pydantic import BaseModel, Field

class StrategyCreate(BaseModel):
    name: str = Field(min_length=3, max_length=160)
    symbol: str = Field(default="RELIANCE.NS", min_length=1, max_length=32)
    strategy_type: str = "ema_crossover"
    timeframe: str = "1d"
    hypothesis: str = (
        "EMA 20/EMA 50 trend-following with risk controls may perform better "
        "during trending regimes than sideways regimes."
    )
    fast_ema: int = Field(default=20, ge=2, le=100)
    slow_ema: int = Field(default=50, ge=3, le=250)
    stop_loss_pct: float = Field(default=5.0, ge=0.5, le=50)
    take_profit_pct: float = Field(default=12.0, ge=1.0, le=100)
    risk_per_trade_pct: float = Field(default=1.0, ge=0.1, le=5.0)

class BacktestRequest(BaseModel):
    days: int = Field(default=365, ge=120, le=1500)
    initial_capital: float = Field(default=1000000.0, ge=10000)
    cost_bps: float = Field(default=5.0, ge=0, le=100)
    slippage_bps: float = Field(default=5.0, ge=0, le=100)

class ValidationRequest(BaseModel):
    days: int = Field(default=750, ge=240, le=2000)
    folds: int = Field(default=4, ge=2, le=8)
    initial_capital: float = Field(default=1000000.0, ge=10000)
    cost_bps: float = Field(default=5.0, ge=0, le=100)
    slippage_bps: float = Field(default=5.0, ge=0, le=100)