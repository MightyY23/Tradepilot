# =====================================================================
# TradePilot AI - Phase 3 Start Bootstrap (Strategy Research)
# Adds:
# - Strategy version models
# - Deterministic EMA crossover backtest engine
# - Walk-forward / OOS validation scaffold
# - Skeptic review
# - Strategy Lab API
# - Strategy Lab frontend pages
# - Tests
#
# Safe defaults:
# - No live trading
# - No order placement
# - No strategy approval shortcut
# - Backtest results are research evidence only
# =====================================================================

$ErrorActionPreference = "Stop"
$root = Get-Location
Write-Host "Bootstrapping TradePilot Phase 3 into $root" -ForegroundColor Cyan

function Write-File($Path, $Content) {
    $full = Join-Path $root $Path
    $dir = Split-Path $full -Parent
    if (!(Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($full, $Content, $enc)
    Write-Host "  wrote $Path" -ForegroundColor DarkGray
}

if (!(Test-Path (Join-Path $root "apps/api/app/main.py"))) {
    Write-Host "ERROR: run this from the repo root after Phase 1 and Phase 2." -ForegroundColor Red
    exit 1
}

# ---------------------------------------------------------------------
# API: patch models.py - add strategy/backtest/validation entities
# ---------------------------------------------------------------------
Write-File "apps/api/app/models.py" @'
from datetime import datetime, timezone

from sqlalchemy import DateTime, Float, Integer, String, Text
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

class WatchlistItem(Base):
    __tablename__ = "watchlist_items"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    symbol: Mapped[str] = mapped_column(String(32), unique=True, index=True)
    added_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

class StrategyVersion(Base):
    __tablename__ = "strategy_versions"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    strategy_key: Mapped[str] = mapped_column(String(64), index=True)
    version: Mapped[int] = mapped_column(Integer, default=1)
    name: Mapped[str] = mapped_column(String(160))
    symbol: Mapped[str] = mapped_column(String(32), index=True)
    strategy_type: Mapped[str] = mapped_column(String(64), default="ema_crossover")
    timeframe: Mapped[str] = mapped_column(String(16), default="1d")
    status: Mapped[str] = mapped_column(String(32), default="research")
    params_json: Mapped[str] = mapped_column(Text)
    hypothesis: Mapped[str] = mapped_column(Text, default="")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

class BacktestRun(Base):
    __tablename__ = "backtest_runs"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    strategy_version_id: Mapped[int] = mapped_column(Integer, index=True)
    symbol: Mapped[str] = mapped_column(String(32), index=True)
    data_status: Mapped[str] = mapped_column(String(16), default="UNAVAILABLE")
    dataset_id: Mapped[str] = mapped_column(String(128))
    config_json: Mapped[str] = mapped_column(Text)
    metrics_json: Mapped[str] = mapped_column(Text)
    trades_json: Mapped[str] = mapped_column(Text)
    equity_curve_json: Mapped[str] = mapped_column(Text)
    skeptic_review_json: Mapped[str] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

class ValidationRun(Base):
    __tablename__ = "validation_runs"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    strategy_version_id: Mapped[int] = mapped_column(Integer, index=True)
    backtest_run_id: Mapped[int] = mapped_column(Integer, index=True)
    validation_type: Mapped[str] = mapped_column(String(64), default="walk_forward_oos")
    result_json: Mapped[str] = mapped_column(Text)
    status: Mapped[str] = mapped_column(String(32), default="research")
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)
'@

# ---------------------------------------------------------------------
# API: strategy schemas
# ---------------------------------------------------------------------
Write-File "apps/api/app/strategy_schemas.py" @'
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
'@

# ---------------------------------------------------------------------
# API: deterministic backtest engine
# ---------------------------------------------------------------------
Write-File "apps/api/app/backtest_engine.py" @'
"""Deterministic strategy backtesting engine.

Phase 3 supports one intentionally simple strategy:
- Long-only EMA crossover
- Entry: fast EMA crosses above slow EMA
- Exit: fast EMA crosses below slow EMA, stop-loss, take-profit or final bar
- Position sizing: uses configured risk per trade and stop distance
- Costs and slippage included
- No look-ahead: signals at bar i execute at the next bar open

Results are research evidence only. They do not approve trades.
"""
from __future__ import annotations

import hashlib
import json
import math
from dataclasses import dataclass

import pandas as pd

from app.indicators import ema

@dataclass
class Trade:
    entry_date: str
    exit_date: str
    entry_price: float
    exit_price: float
    quantity: int
    pnl: float
    pnl_pct: float
    exit_reason: str

def dataset_id(symbol: str, df: pd.DataFrame, status: str) -> str:
    payload = {
        "symbol": symbol,
        "status": status,
        "rows": len(df),
        "first": str(df["date"].iloc[0]) if not df.empty else None,
        "last": str(df["date"].iloc[-1]) if not df.empty else None,
        "close_sum": round(float(df["close"].sum()), 4) if not df.empty else 0,
    }
    h = hashlib.sha256(json.dumps(payload, sort_keys=True).encode()).hexdigest()[:16]
    return f"{symbol}:{status}:{h}"

def _safe_ratio(a: float, b: float) -> float | None:
    if b == 0:
        return None
    return a / b

def _max_drawdown(equity: list[dict]) -> float:
    peak = -math.inf
    mdd = 0.0
    for p in equity:
        v = float(p["equity"])
        peak = max(peak, v)
        if peak > 0:
            dd = (v - peak) / peak
            mdd = min(mdd, dd)
    return round(abs(mdd) * 100, 4)

def _sharpe(equity: list[dict]) -> float | None:
    vals = [float(p["equity"]) for p in equity]
    if len(vals) < 3:
        return None
    returns = pd.Series(vals).pct_change().dropna()
    if returns.std() == 0:
        return None
    return round(float((returns.mean() / returns.std()) * math.sqrt(252)), 4)

def _sortino(equity: list[dict]) -> float | None:
    vals = [float(p["equity"]) for p in equity]
    if len(vals) < 3:
        return None
    returns = pd.Series(vals).pct_change().dropna()
    downside = returns[returns < 0]
    if downside.std() == 0 or math.isnan(downside.std()):
        return None
    return round(float((returns.mean() / downside.std()) * math.sqrt(252)), 4)

def _skeptic_review(metrics: dict, config: dict, data_status: str) -> dict:
    issues = []
    warnings = []

    if data_status == "SIMULATED":
        issues.append("Backtest used SIMULATED data. It cannot support strategy certification.")
    if metrics["number_of_trades"] < 10:
        warnings.append("Low trade count. Evidence is weak and may be regime-specific.")
    if metrics["max_drawdown_pct"] > 20:
        warnings.append("Maximum drawdown exceeds 20%. Risk profile requires review.")
    if metrics["profit_factor"] is not None and metrics["profit_factor"] < 1.2:
        warnings.append("Profit factor is below 1.2. Edge may be too weak after costs.")
    if config["cost_bps"] + config["slippage_bps"] < 5:
        warnings.append("Cost and slippage assumptions may be optimistic.")
    if metrics["win_rate_pct"] is not None and metrics["win_rate_pct"] < 35:
        warnings.append("Win rate is low; expectancy depends heavily on large winners.")

    status = "blocked" if issues else "needs_review"
    if not issues and not warnings:
        status = "research_pass"

    return {
        "status": status,
        "issues": issues,
        "warnings": warnings,
        "conclusion": (
            "Research evidence only. Strategy cannot be approved without walk-forward, "
            "out-of-sample validation and independent review."
        ),
    }

def run_ema_crossover_backtest(
    symbol: str,
    df: pd.DataFrame,
    data_status: str,
    params: dict,
    initial_capital: float = 1000000.0,
    cost_bps: float = 5.0,
    slippage_bps: float = 5.0,
) -> dict:
    if df is None or df.empty or len(df) < 60:
        raise ValueError("At least 60 bars are required")

    frame = df.copy().reset_index(drop=True)
    fast = int(params.get("fast_ema", 20))
    slow = int(params.get("slow_ema", 50))
    stop_loss_pct = float(params.get("stop_loss_pct", 5.0))
    take_profit_pct = float(params.get("take_profit_pct", 12.0))
    risk_per_trade_pct = float(params.get("risk_per_trade_pct", 1.0))

    if fast >= slow:
        raise ValueError("fast_ema must be less than slow_ema")

    frame["fast_ema"] = ema(frame["close"], fast)
    frame["slow_ema"] = ema(frame["close"], slow)

    cash = float(initial_capital)
    position_qty = 0
    entry_price = 0.0
    entry_date = ""
    trades: list[Trade] = []
    equity_curve = []

    per_side_cost = (cost_bps + slippage_bps) / 10000

    for i in range(slow + 1, len(frame) - 1):
        prev = frame.iloc[i - 1]
        cur = frame.iloc[i]
        nxt = frame.iloc[i + 1]

        close = float(cur["close"])
        market_value = position_qty * close
        equity = cash + market_value
        equity_curve.append({"date": str(cur["date"]), "equity": round(equity, 2)})

        cross_up = prev["fast_ema"] <= prev["slow_ema"] and cur["fast_ema"] > cur["slow_ema"]
        cross_down = prev["fast_ema"] >= prev["slow_ema"] and cur["fast_ema"] < cur["slow_ema"]

        if position_qty == 0 and cross_up:
            raw_entry = float(nxt["open"])
            fill_price = raw_entry * (1 + per_side_cost)
            risk_amount = equity * (risk_per_trade_pct / 100)
            stop_distance = fill_price * (stop_loss_pct / 100)
            qty_by_risk = int(risk_amount / stop_distance) if stop_distance > 0 else 0
            qty_by_cash = int(cash / fill_price)
            qty = max(0, min(qty_by_risk, qty_by_cash))
            if qty > 0:
                position_qty = qty
                entry_price = fill_price
                entry_date = str(nxt["date"])
                cash -= qty * fill_price
            continue

        if position_qty > 0:
            stop_price = entry_price * (1 - stop_loss_pct / 100)
            target_price = entry_price * (1 + take_profit_pct / 100)

            exit_reason = None
            raw_exit = None

            if float(nxt["low"]) <= stop_price:
                raw_exit = stop_price
                exit_reason = "stop_loss"
            elif float(nxt["high"]) >= target_price:
                raw_exit = target_price
                exit_reason = "take_profit"
            elif cross_down:
                raw_exit = float(nxt["open"])
                exit_reason = "ema_cross_down"

            if exit_reason:
                fill_exit = raw_exit * (1 - per_side_cost)
                pnl = (fill_exit - entry_price) * position_qty
                pnl_pct = ((fill_exit - entry_price) / entry_price) * 100
                cash += position_qty * fill_exit
                trades.append(Trade(
                    entry_date=entry_date,
                    exit_date=str(nxt["date"]),
                    entry_price=round(entry_price, 4),
                    exit_price=round(fill_exit, 4),
                    quantity=position_qty,
                    pnl=round(pnl, 2),
                    pnl_pct=round(pnl_pct, 4),
                    exit_reason=exit_reason,
                ))
                position_qty = 0
                entry_price = 0.0
                entry_date = ""

    if position_qty > 0:
        last = frame.iloc[-1]
        fill_exit = float(last["close"]) * (1 - per_side_cost)
        pnl = (fill_exit - entry_price) * position_qty
        pnl_pct = ((fill_exit - entry_price) / entry_price) * 100
        cash += position_qty * fill_exit
        trades.append(Trade(
            entry_date=entry_date,
            exit_date=str(last["date"]),
            entry_price=round(entry_price, 4),
            exit_price=round(fill_exit, 4),
            quantity=position_qty,
            pnl=round(pnl, 2),
            pnl_pct=round(pnl_pct, 4),
            exit_reason="final_bar",
        ))
        position_qty = 0

    if not equity_curve:
        equity_curve = [{"date": str(frame["date"].iloc[-1]), "equity": round(initial_capital, 2)}]
    else:
        equity_curve.append({"date": str(frame["date"].iloc[-1]), "equity": round(cash, 2)})

    trade_dicts = [t.__dict__ for t in trades]
    wins = [t for t in trade_dicts if t["pnl"] > 0]
    losses = [t for t in trade_dicts if t["pnl"] < 0]
    gross_profit = sum(t["pnl"] for t in wins)
    gross_loss = abs(sum(t["pnl"] for t in losses))
    final_equity = cash
    total_return = ((final_equity - initial_capital) / initial_capital) * 100
    years = max(1 / 252, len(frame) / 252)
    cagr = ((final_equity / initial_capital) ** (1 / years) - 1) * 100 if initial_capital > 0 else 0

    avg_win = sum(t["pnl"] for t in wins) / len(wins) if wins else 0
    avg_loss = abs(sum(t["pnl"] for t in losses) / len(losses)) if losses else 0
    win_rate = (len(wins) / len(trade_dicts) * 100) if trade_dicts else None
    loss_rate = (len(losses) / len(trade_dicts)) if trade_dicts else 0
    expectancy = None
    if trade_dicts:
        expectancy = ((win_rate or 0) / 100 * avg_win) - (loss_rate * avg_loss)

    metrics = {
        "initial_capital": round(initial_capital, 2),
        "final_equity": round(final_equity, 2),
        "total_return_pct": round(total_return, 4),
        "cagr_pct": round(cagr, 4),
        "win_rate_pct": round(win_rate, 4) if win_rate is not None else None,
        "profit_factor": round(_safe_ratio(gross_profit, gross_loss), 4) if gross_loss else None,
        "expectancy": round(expectancy, 4) if expectancy is not None else None,
        "max_drawdown_pct": _max_drawdown(equity_curve),
        "sharpe_ratio": _sharpe(equity_curve),
        "sortino_ratio": _sortino(equity_curve),
        "average_holding_period_bars": None,
        "number_of_trades": len(trade_dicts),
        "gross_profit": round(gross_profit, 2),
        "gross_loss": round(gross_loss, 2),
        "trading_cost_bps_per_side": cost_bps,
        "slippage_bps_per_side": slippage_bps,
    }

    config = {
        "strategy_type": "ema_crossover",
        "symbol": symbol,
        "fast_ema": fast,
        "slow_ema": slow,
        "stop_loss_pct": stop_loss_pct,
        "take_profit_pct": take_profit_pct,
        "risk_per_trade_pct": risk_per_trade_pct,
        "initial_capital": initial_capital,
        "cost_bps": cost_bps,
        "slippage_bps": slippage_bps,
        "execution_rule": "signals at bar i execute at next bar open",
    }

    return {
        "dataset_id": dataset_id(symbol, frame, data_status),
        "config": config,
        "metrics": metrics,
        "trades": trade_dicts,
        "equity_curve": equity_curve,
        "skeptic_review": _skeptic_review(metrics, config, data_status),
    }

def walk_forward_validation(
    symbol: str,
    df: pd.DataFrame,
    data_status: str,
    params: dict,
    folds: int = 4,
    initial_capital: float = 1000000.0,
    cost_bps: float = 5.0,
    slippage_bps: float = 5.0,
) -> dict:
    """Simple chronological validation.

    This does not optimise parameters. It evaluates the fixed strategy across
    chronological folds to avoid pretending repeated tuning is evidence.
    """
    if len(df) < folds * 60:
        raise ValueError("Not enough data for requested folds")

    fold_size = len(df) // folds
    fold_results = []
    for fold in range(folds):
        start = fold * fold_size
        end = len(df) if fold == folds - 1 else (fold + 1) * fold_size
        part = df.iloc[start:end].reset_index(drop=True)
        if len(part) < 60:
            continue
        result = run_ema_crossover_backtest(
            symbol=symbol,
            df=part,
            data_status=data_status,
            params=params,
            initial_capital=initial_capital,
            cost_bps=cost_bps,
            slippage_bps=slippage_bps,
        )
        fold_results.append({
            "fold": fold + 1,
            "start_date": str(part["date"].iloc[0]),
            "end_date": str(part["date"].iloc[-1]),
            "metrics": result["metrics"],
            "skeptic_review": result["skeptic_review"],
        })

    returns = [f["metrics"]["total_return_pct"] for f in fold_results]
    profitable = sum(1 for r in returns if r > 0)
    consistency = profitable / len(fold_results) if fold_results else 0

    status = "needs_review"
    warnings = []
    if data_status == "SIMULATED":
        status = "blocked"
        warnings.append("Validation used SIMULATED data. Certification is blocked.")
    if consistency < 0.5:
        warnings.append("Fewer than half the folds were profitable.")
    if len(fold_results) < folds:
        warnings.append("Some folds were skipped because they had insufficient data.")

    return {
        "method": "chronological_walk_forward_no_parameter_optimisation",
        "folds_requested": folds,
        "folds_completed": len(fold_results),
        "profitable_fold_ratio": round(consistency, 4),
        "fold_results": fold_results,
        "status": status,
        "warnings": warnings,
        "certification_allowed": False,
        "note": (
            "This is validation evidence only. Certification requires stronger "
            "OOS evidence, leakage checks and independent skeptical review."
        ),
    }
'@

# ---------------------------------------------------------------------
# API: strategy router
# ---------------------------------------------------------------------
Write-File "apps/api/app/routers/strategies.py" @'
import json
import uuid

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from app.backtest_engine import run_ema_crossover_backtest, walk_forward_validation
from app.db import get_db
from app.market_data import get_history
from app.models import BacktestRun, StrategyVersion, ValidationRun
from app.strategy_schemas import BacktestRequest, StrategyCreate, ValidationRequest

router = APIRouter(prefix="/api/strategies", tags=["strategies"])

def _params_from_strategy(s: StrategyVersion) -> dict:
    return json.loads(s.params_json)

def _strategy_out(s: StrategyVersion) -> dict:
    return {
        "id": s.id,
        "strategy_key": s.strategy_key,
        "version": s.version,
        "name": s.name,
        "symbol": s.symbol,
        "strategy_type": s.strategy_type,
        "timeframe": s.timeframe,
        "status": s.status,
        "params": json.loads(s.params_json),
        "hypothesis": s.hypothesis,
        "created_at": s.created_at.isoformat(),
    }

@router.get("/templates")
def templates():
    return [
        {
            "strategy_type": "ema_crossover",
            "name": "EMA 20/50 trend-following",
            "description": (
                "Long-only trend-following baseline. Entry when fast EMA crosses "
                "above slow EMA. Exit on cross-down, stop-loss or take-profit."
            ),
            "default_params": {
                "fast_ema": 20,
                "slow_ema": 50,
                "stop_loss_pct": 5.0,
                "take_profit_pct": 12.0,
                "risk_per_trade_pct": 1.0,
            },
            "phase": 3,
            "approval_status": "research_only",
        }
    ]

@router.post("")
def create_strategy(body: StrategyCreate, db: Session = Depends(get_db)):
    if body.strategy_type != "ema_crossover":
        raise HTTPException(400, "Phase 3 start only supports ema_crossover")
    if body.fast_ema >= body.slow_ema:
        raise HTTPException(400, "fast_ema must be less than slow_ema")

    key = f"strat_{uuid.uuid4().hex[:10]}"
    params = {
        "fast_ema": body.fast_ema,
        "slow_ema": body.slow_ema,
        "stop_loss_pct": body.stop_loss_pct,
        "take_profit_pct": body.take_profit_pct,
        "risk_per_trade_pct": body.risk_per_trade_pct,
    }
    s = StrategyVersion(
        strategy_key=key,
        version=1,
        name=body.name,
        symbol=body.symbol.upper(),
        strategy_type=body.strategy_type,
        timeframe=body.timeframe,
        status="research",
        params_json=json.dumps(params, sort_keys=True),
        hypothesis=body.hypothesis,
    )
    db.add(s)
    db.commit()
    db.refresh(s)
    return _strategy_out(s)

@router.get("")
def list_strategies(db: Session = Depends(get_db)):
    rows = db.query(StrategyVersion).order_by(StrategyVersion.created_at.desc()).all()
    return [_strategy_out(r) for r in rows]

@router.get("/{strategy_id}")
def get_strategy(strategy_id: int, db: Session = Depends(get_db)):
    s = db.get(StrategyVersion, strategy_id)
    if not s:
        raise HTTPException(404, "strategy not found")
    runs = db.query(BacktestRun).filter_by(strategy_version_id=s.id).order_by(BacktestRun.created_at.desc()).all()
    validations = db.query(ValidationRun).filter_by(strategy_version_id=s.id).order_by(ValidationRun.created_at.desc()).all()
    return {
        "strategy": _strategy_out(s),
        "backtests": [
            {
                "id": r.id,
                "dataset_id": r.dataset_id,
                "data_status": r.data_status,
                "metrics": json.loads(r.metrics_json),
                "skeptic_review": json.loads(r.skeptic_review_json),
                "created_at": r.created_at.isoformat(),
            }
            for r in runs
        ],
        "validations": [
            {
                "id": v.id,
                "validation_type": v.validation_type,
                "status": v.status,
                "result": json.loads(v.result_json),
                "created_at": v.created_at.isoformat(),
            }
            for v in validations
        ],
    }

@router.post("/{strategy_id}/backtests")
def run_backtest(strategy_id: int, body: BacktestRequest, db: Session = Depends(get_db)):
    s = db.get(StrategyVersion, strategy_id)
    if not s:
        raise HTTPException(404, "strategy not found")

    df, status = get_history(s.symbol, body.days)
    if df.empty:
        raise HTTPException(404, "no historical data available")

    result = run_ema_crossover_backtest(
        symbol=s.symbol,
        df=df,
        data_status=status,
        params=_params_from_strategy(s),
        initial_capital=body.initial_capital,
        cost_bps=body.cost_bps,
        slippage_bps=body.slippage_bps,
    )

    run = BacktestRun(
        strategy_version_id=s.id,
        symbol=s.symbol,
        data_status=status,
        dataset_id=result["dataset_id"],
        config_json=json.dumps(result["config"], sort_keys=True),
        metrics_json=json.dumps(result["metrics"], sort_keys=True),
        trades_json=json.dumps(result["trades"], sort_keys=True),
        equity_curve_json=json.dumps(result["equity_curve"], sort_keys=True),
        skeptic_review_json=json.dumps(result["skeptic_review"], sort_keys=True),
    )
    db.add(run)
    db.commit()
    db.refresh(run)

    return {"id": run.id, **result, "data_status": status}

@router.get("/backtests/{run_id}")
def get_backtest(run_id: int, db: Session = Depends(get_db)):
    run = db.get(BacktestRun, run_id)
    if not run:
        raise HTTPException(404, "backtest not found")
    return {
        "id": run.id,
        "strategy_version_id": run.strategy_version_id,
        "symbol": run.symbol,
        "data_status": run.data_status,
        "dataset_id": run.dataset_id,
        "config": json.loads(run.config_json),
        "metrics": json.loads(run.metrics_json),
        "trades": json.loads(run.trades_json),
        "equity_curve": json.loads(run.equity_curve_json),
        "skeptic_review": json.loads(run.skeptic_review_json),
        "created_at": run.created_at.isoformat(),
    }

@router.post("/{strategy_id}/validate")
def validate_strategy(strategy_id: int, body: ValidationRequest, db: Session = Depends(get_db)):
    s = db.get(StrategyVersion, strategy_id)
    if not s:
        raise HTTPException(404, "strategy not found")

    df, status = get_history(s.symbol, body.days)
    if df.empty:
        raise HTTPException(404, "no historical data available")

    backtest = run_ema_crossover_backtest(
        symbol=s.symbol,
        df=df,
        data_status=status,
        params=_params_from_strategy(s),
        initial_capital=body.initial_capital,
        cost_bps=body.cost_bps,
        slippage_bps=body.slippage_bps,
    )

    run = BacktestRun(
        strategy_version_id=s.id,
        symbol=s.symbol,
        data_status=status,
        dataset_id=backtest["dataset_id"],
        config_json=json.dumps(backtest["config"], sort_keys=True),
        metrics_json=json.dumps(backtest["metrics"], sort_keys=True),
        trades_json=json.dumps(backtest["trades"], sort_keys=True),
        equity_curve_json=json.dumps(backtest["equity_curve"], sort_keys=True),
        skeptic_review_json=json.dumps(backtest["skeptic_review"], sort_keys=True),
    )
    db.add(run)
    db.commit()
    db.refresh(run)

    validation = walk_forward_validation(
        symbol=s.symbol,
        df=df,
        data_status=status,
        params=_params_from_strategy(s),
        folds=body.folds,
        initial_capital=body.initial_capital,
        cost_bps=body.cost_bps,
        slippage_bps=body.slippage_bps,
    )

    vr = ValidationRun(
        strategy_version_id=s.id,
        backtest_run_id=run.id,
        validation_type="walk_forward_oos_scaffold",
        result_json=json.dumps(validation, sort_keys=True),
        status=validation["status"],
    )
    db.add(vr)
    db.commit()
    db.refresh(vr)

    return {
        "backtest_run_id": run.id,
        "validation_run_id": vr.id,
        "validation": validation,
    }
'@

# ---------------------------------------------------------------------
# API: patch main.py
# ---------------------------------------------------------------------
Write-File "apps/api/app/main.py" @'
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.config import settings, enforce_safety
from app.db import Base, engine
from app.routers import analysis, dashboard, health, market, strategies, watchlist
from app.seed import seed_instruments

@asynccontextmanager
async def lifespan(app: FastAPI):
    enforce_safety()
    Base.metadata.create_all(bind=engine)
    seed_instruments()
    yield

app = FastAPI(title="TradePilot AI API", version="0.3.0", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_list,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(health.router)
app.include_router(market.router)
app.include_router(dashboard.router)
app.include_router(analysis.router)
app.include_router(watchlist.router)
app.include_router(strategies.router)

@app.get("/")
def root():
    return {"name": "TradePilot AI", "phase": 3, "docs": "/docs"}
'@

# ---------------------------------------------------------------------
# API tests
# ---------------------------------------------------------------------
Write-File "apps/api/tests/test_backtest_engine.py" @'
import pandas as pd

from app.backtest_engine import run_ema_crossover_backtest, walk_forward_validation

def _trend_frame(rows=260):
    prices = []
    p = 100.0
    for i in range(rows):
        if i < 80:
            p *= 0.998
        elif i < 180:
            p *= 1.004
        else:
            p *= 0.999
        prices.append(round(p, 2))

    return pd.DataFrame({
        "date": [f"2024-01-{(i % 28) + 1:02d}" for i in range(rows)],
        "open": prices,
        "high": [p * 1.01 for p in prices],
        "low": [p * 0.99 for p in prices],
        "close": prices,
        "volume": [1_000_000] * rows,
    })

def test_backtest_metrics_shape():
    result = run_ema_crossover_backtest(
        symbol="TEST",
        df=_trend_frame(),
        data_status="SIMULATED",
        params={
            "fast_ema": 10,
            "slow_ema": 30,
            "stop_loss_pct": 5.0,
            "take_profit_pct": 15.0,
            "risk_per_trade_pct": 1.0,
        },
    )
    metrics = result["metrics"]
    assert "total_return_pct" in metrics
    assert "max_drawdown_pct" in metrics
    assert "number_of_trades" in metrics
    assert result["skeptic_review"]["status"] in {"blocked", "needs_review", "research_pass"}
    assert result["dataset_id"].startswith("TEST:")

def test_walk_forward_validation_shape():
    result = walk_forward_validation(
        symbol="TEST",
        df=_trend_frame(320),
        data_status="SIMULATED",
        params={
            "fast_ema": 10,
            "slow_ema": 30,
            "stop_loss_pct": 5.0,
            "take_profit_pct": 15.0,
            "risk_per_trade_pct": 1.0,
        },
        folds=4,
    )
    assert result["method"] == "chronological_walk_forward_no_parameter_optimisation"
    assert result["folds_completed"] >= 2
    assert result["certification_allowed"] is False
'@

Write-File "apps/api/tests/test_strategies_api.py" @'
from fastapi.testclient import TestClient

from app.main import app

def test_strategy_create_and_backtest():
    with TestClient(app) as client:
        r = client.post("/api/strategies", json={
            "name": "EMA Test Strategy",
            "symbol": "RELIANCE.NS",
            "fast_ema": 10,
            "slow_ema": 30,
            "stop_loss_pct": 5,
            "take_profit_pct": 12,
            "risk_per_trade_pct": 1
        })
        assert r.status_code == 200
        strategy = r.json()
        assert strategy["status"] == "research"

        b = client.post(f"/api/strategies/{strategy['id']}/backtests", json={
            "days": 180,
            "initial_capital": 1000000,
            "cost_bps": 5,
            "slippage_bps": 5
        })
        assert b.status_code == 200
        body = b.json()
        assert "metrics" in body
        assert "skeptic_review" in body
        assert body["skeptic_review"]["conclusion"].startswith("Research evidence only")

def test_templates_available():
    with TestClient(app) as client:
        r = client.get("/api/strategies/templates")
        assert r.status_code == 200
        assert r.json()[0]["strategy_type"] == "ema_crossover"
'@

# ---------------------------------------------------------------------
# WEB: patch nav
# ---------------------------------------------------------------------
Write-File "apps/web/components/Nav.tsx" @'
import Link from "next/link";

const links = [
  { href: "/", label: "Dashboard" },
  { href: "/markets", label: "Markets" },
  { href: "/analysis/RELIANCE.NS", label: "Stock Analysis" },
  { href: "/strategy-lab", label: "Strategy Lab" },
];

export default function Nav() {
  return (
    <nav style={{ display: "flex", gap: 16, padding: "12px 32px",
      borderBottom: "1px solid #21262d", background: "#0d1117" }}>
      <span style={{ fontWeight: 700, color: "#8957e5" }}>TradePilot AI</span>
      {links.map((l) => (
        <Link key={l.href} href={l.href}
          style={{ color: "#8b949e", textDecoration: "none" }}>
          {l.label}
        </Link>
      ))}
    </nav>
  );
}
'@

# ---------------------------------------------------------------------
# WEB: strategy lab page
# ---------------------------------------------------------------------
Write-File "apps/web/app/strategy-lab/page.tsx" @'
import Link from "next/link";
import { apiGet } from "../../lib/api";

export const dynamic = "force-dynamic";

async function createSeedStrategy() {
  "use server";
}

function MetricCard({ label, value }: { label: string; value: any }) {
  return (
    <div style={{ background: "#0d1117", border: "1px solid #21262d",
      borderRadius: 10, padding: 14 }}>
      <div style={{ fontSize: 12, color: "#8b949e" }}>{label}</div>
      <div style={{ marginTop: 6, fontSize: 18, fontWeight: 700 }}>
        {value === null || value === undefined ? "-" : String(value)}
      </div>
    </div>
  );
}

export default async function StrategyLab() {
  const templates = (await apiGet("/api/strategies/templates")) || [];
  const strategies = (await apiGet("/api/strategies")) || [];

  return (
    <main style={{ padding: 32, maxWidth: 1100, margin: "0 auto" }}>
      <div style={{ display: "flex", justifyContent: "space-between" }}>
        <div>
          <h1 style={{ fontSize: 24, fontWeight: 700 }}>Strategy Lab</h1>
          <p style={{ color: "#8b949e", marginTop: 6 }}>
            Phase 3 research workspace. Strategies are versioned evidence records, not trade approvals.
          </p>
        </div>
        <Link href="/strategy-lab/new"
          style={{ background: "#8957e5", color: "white", padding: "10px 14px",
            borderRadius: 8, textDecoration: "none", height: 42 }}>
          New strategy
        </Link>
      </div>

      <section style={{ marginTop: 24 }}>
        <h2 style={{ fontSize: 18 }}>Available templates</h2>
        <div style={{ display: "grid", gridTemplateColumns: "1fr", gap: 12, marginTop: 12 }}>
          {templates.map((t: any) => (
            <div key={t.strategy_type} style={{ background: "#0d1117",
              border: "1px solid #21262d", borderRadius: 10, padding: 16 }}>
              <div style={{ fontWeight: 700 }}>{t.name}</div>
              <div style={{ color: "#8b949e", fontSize: 13, marginTop: 6 }}>
                {t.description}
              </div>
              <div style={{ color: "#d29922", fontSize: 12, marginTop: 8 }}>
                Approval status: {t.approval_status}
              </div>
            </div>
          ))}
        </div>
      </section>

      <section style={{ marginTop: 30 }}>
        <h2 style={{ fontSize: 18 }}>Strategy versions</h2>
        {strategies.length === 0 ? (
          <div style={{ marginTop: 12, padding: 18, border: "1px dashed #30363d",
            borderRadius: 10, color: "#8b949e" }}>
            No strategies yet. Create the EMA crossover baseline to start Phase 3 testing.
          </div>
        ) : (
          <table style={{ width: "100%", marginTop: 12, borderCollapse: "collapse" }}>
            <thead>
              <tr style={{ textAlign: "left", color: "#8b949e", fontSize: 12 }}>
                <th style={{ padding: 8 }}>Name</th>
                <th>Symbol</th>
                <th>Type</th>
                <th>Version</th>
                <th>Status</th>
                <th></th>
              </tr>
            </thead>
            <tbody>
              {strategies.map((s: any) => (
                <tr key={s.id} style={{ borderTop: "1px solid #21262d" }}>
                  <td style={{ padding: 8, fontWeight: 600 }}>{s.name}</td>
                  <td>{s.symbol}</td>
                  <td>{s.strategy_type}</td>
                  <td>v{s.version}</td>
                  <td>{s.status}</td>
                  <td>
                    <Link href={`/strategy-lab/${s.id}`}
                      style={{ color: "#8957e5" }}>Open</Link>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </section>

      <section style={{ marginTop: 30, display: "grid",
        gridTemplateColumns: "repeat(4, 1fr)", gap: 12 }}>
        <MetricCard label="Trading mode" value="Paper-safe" />
        <MetricCard label="Approval" value="Research only" />
        <MetricCard label="Validation" value="Walk-forward scaffold" />
        <MetricCard label="Live orders" value="Disabled" />
      </section>
    </main>
  );
}
'@

# ---------------------------------------------------------------------
# WEB: new strategy page with client form
# ---------------------------------------------------------------------
Write-File "apps/web/app/strategy-lab/new/page.tsx" @'
"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { API_BASE } from "../../../lib/api";

export default function NewStrategy() {
  const router = useRouter();
  const [error, setError] = useState("");
  const [form, setForm] = useState({
    name: "EMA 20/50 RELIANCE baseline",
    symbol: "RELIANCE.NS",
    fast_ema: 20,
    slow_ema: 50,
    stop_loss_pct: 5,
    take_profit_pct: 12,
    risk_per_trade_pct: 1,
    hypothesis:
      "EMA 20/EMA 50 trend-following may capture bullish trend regimes while limiting downside through stop-loss rules.",
  });

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setError("");
    const res = await fetch(`${API_BASE}/api/strategies`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(form),
    });
    if (!res.ok) {
      setError(await res.text());
      return;
    }
    const data = await res.json();
    router.push(`/strategy-lab/${data.id}`);
  }

  function setField(k: string, v: any) {
    setForm((f) => ({ ...f, [k]: v }));
  }

  return (
    <main style={{ padding: 32, maxWidth: 760, margin: "0 auto" }}>
      <h1 style={{ fontSize: 24, fontWeight: 700 }}>New Strategy Version</h1>
      <p style={{ color: "#8b949e", marginTop: 6 }}>
        Creates a research-only immutable v1 strategy record.
      </p>

      <form onSubmit={submit} style={{ marginTop: 24, display: "grid", gap: 14 }}>
        <Label text="Name">
          <input value={form.name} onChange={(e) => setField("name", e.target.value)} />
        </Label>
        <Label text="Symbol">
          <input value={form.symbol} onChange={(e) => setField("symbol", e.target.value.toUpperCase())} />
        </Label>
        <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr 1fr", gap: 12 }}>
          <Label text="Fast EMA">
            <input type="number" value={form.fast_ema}
              onChange={(e) => setField("fast_ema", Number(e.target.value))} />
          </Label>
          <Label text="Slow EMA">
            <input type="number" value={form.slow_ema}
              onChange={(e) => setField("slow_ema", Number(e.target.value))} />
          </Label>
          <Label text="Risk/trade %">
            <input type="number" step="0.1" value={form.risk_per_trade_pct}
              onChange={(e) => setField("risk_per_trade_pct", Number(e.target.value))} />
          </Label>
        </div>
        <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 12 }}>
          <Label text="Stop-loss %">
            <input type="number" step="0.1" value={form.stop_loss_pct}
              onChange={(e) => setField("stop_loss_pct", Number(e.target.value))} />
          </Label>
          <Label text="Take-profit %">
            <input type="number" step="0.1" value={form.take_profit_pct}
              onChange={(e) => setField("take_profit_pct", Number(e.target.value))} />
          </Label>
        </div>
        <Label text="Hypothesis">
          <textarea rows={4} value={form.hypothesis}
            onChange={(e) => setField("hypothesis", e.target.value)} />
        </Label>

        {error && <div style={{ color: "#f85149" }}>{error}</div>}

        <button style={{ background: "#8957e5", color: "white", border: 0,
          borderRadius: 8, padding: "12px 14px", fontWeight: 700 }}>
          Create research strategy
        </button>
      </form>
    </main>
  );
}

function Label({ text, children }: { text: string; children: React.ReactNode }) {
  return (
    <label style={{ display: "grid", gap: 6, color: "#8b949e", fontSize: 13 }}>
      {text}
      <div style={{ color: "white" }}>{children}</div>
      <style jsx>{`
        input, textarea {
          width: 100%;
          background: #0d1117;
          border: 1px solid #30363d;
          color: #e6edf3;
          border-radius: 8px;
          padding: 10px;
        }
      `}</style>
    </label>
  );
}
'@

# ---------------------------------------------------------------------
# WEB: strategy detail page
# ---------------------------------------------------------------------
Write-File "apps/web/app/strategy-lab/[id]/page.tsx" @'
import Link from "next/link";
import { apiGet } from "../../../lib/api";
import StrategyActions from "./strategy-actions";

export const dynamic = "force-dynamic";

function Card({ label, value }: { label: string; value: any }) {
  return (
    <div style={{ background: "#0d1117", border: "1px solid #21262d",
      borderRadius: 10, padding: 14 }}>
      <div style={{ fontSize: 12, color: "#8b949e" }}>{label}</div>
      <div style={{ marginTop: 6, fontSize: 18, fontWeight: 700 }}>
        {value === null || value === undefined ? "-" : String(value)}
      </div>
    </div>
  );
}

export default async function StrategyDetail({ params }: { params: { id: string } }) {
  const data = await apiGet(`/api/strategies/${params.id}`);

  if (!data) {
    return (
      <main style={{ padding: 32 }}>
        <h1>Strategy not found</h1>
        <Link href="/strategy-lab" style={{ color: "#8957e5" }}>Back to Strategy Lab</Link>
      </main>
    );
  }

  const s = data.strategy;
  const latest = data.backtests?.[0];
  const latestValidation = data.validations?.[0];

  return (
    <main style={{ padding: 32, maxWidth: 1100, margin: "0 auto" }}>
      <Link href="/strategy-lab" style={{ color: "#8957e5" }}>← Strategy Lab</Link>

      <div style={{ marginTop: 14, display: "flex", justifyContent: "space-between" }}>
        <div>
          <h1 style={{ fontSize: 24, fontWeight: 700 }}>{s.name}</h1>
          <p style={{ color: "#8b949e", marginTop: 6 }}>
            {s.symbol} · {s.strategy_type} · v{s.version} · {s.status}
          </p>
        </div>
        <StrategyActions strategyId={s.id} />
      </div>

      <section style={{ marginTop: 20, background: "#0d1117",
        border: "1px solid #21262d", borderRadius: 10, padding: 16 }}>
        <h2 style={{ fontSize: 16 }}>Hypothesis</h2>
        <p style={{ color: "#c9d1d9", marginTop: 8 }}>{s.hypothesis}</p>
        <div style={{ color: "#8b949e", marginTop: 10, fontSize: 13 }}>
          Params: fast EMA {s.params.fast_ema}, slow EMA {s.params.slow_ema},
          stop {s.params.stop_loss_pct}%, target {s.params.take_profit_pct}%,
          risk/trade {s.params.risk_per_trade_pct}%.
        </div>
      </section>

      {latest ? (
        <>
          <section style={{ marginTop: 24, display: "grid",
            gridTemplateColumns: "repeat(4, 1fr)", gap: 12 }}>
            <Card label="Total return %" value={latest.metrics.total_return_pct} />
            <Card label="Max drawdown %" value={latest.metrics.max_drawdown_pct} />
            <Card label="Profit factor" value={latest.metrics.profit_factor} />
            <Card label="Trades" value={latest.metrics.number_of_trades} />
            <Card label="Win rate %" value={latest.metrics.win_rate_pct} />
            <Card label="Sharpe" value={latest.metrics.sharpe_ratio} />
            <Card label="Expectancy" value={latest.metrics.expectancy} />
            <Card label="Data status" value={latest.data_status} />
          </section>

          <section style={{ marginTop: 24, background: "#0d1117",
            border: "1px solid #21262d", borderRadius: 10, padding: 16 }}>
            <h2 style={{ fontSize: 16 }}>Skeptic review</h2>
            <div style={{ marginTop: 8, fontWeight: 700 }}>
              Status: {latest.skeptic_review.status}
            </div>
            {latest.skeptic_review.issues?.length > 0 && (
              <div style={{ marginTop: 10, color: "#f85149" }}>
                Issues: {latest.skeptic_review.issues.join(" | ")}
              </div>
            )}
            {latest.skeptic_review.warnings?.length > 0 && (
              <div style={{ marginTop: 10, color: "#d29922" }}>
                Warnings: {latest.skeptic_review.warnings.join(" | ")}
              </div>
            )}
            <p style={{ color: "#8b949e", marginTop: 10 }}>
              {latest.skeptic_review.conclusion}
            </p>
          </section>
        </>
      ) : (
        <section style={{ marginTop: 24, border: "1px dashed #30363d",
          borderRadius: 10, padding: 18, color: "#8b949e" }}>
          No backtest yet. Run a backtest to create reproducible evidence.
        </section>
      )}

      {latestValidation && (
        <section style={{ marginTop: 24, background: "#0d1117",
          border: "1px solid #21262d", borderRadius: 10, padding: 16 }}>
          <h2 style={{ fontSize: 16 }}>Latest validation</h2>
          <div style={{ marginTop: 8 }}>
            Status: <strong>{latestValidation.status}</strong>
          </div>
          <div style={{ color: "#8b949e", marginTop: 6 }}>
            Profitable fold ratio: {latestValidation.result.profitable_fold_ratio}
          </div>
          <div style={{ color: "#8b949e", marginTop: 6 }}>
            Folds completed: {latestValidation.result.folds_completed}
          </div>
          <div style={{ color: "#d29922", marginTop: 8 }}>
            Certification allowed: {String(latestValidation.result.certification_allowed)}
          </div>
        </section>
      )}
    </main>
  );
}
'@

# ---------------------------------------------------------------------
# WEB: client actions for detail page
# ---------------------------------------------------------------------
Write-File "apps/web/app/strategy-lab/[id]/strategy-actions.tsx" @'
"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";
import { API_BASE } from "../../../lib/api";

export default function StrategyActions({ strategyId }: { strategyId: number }) {
  const router = useRouter();
  const [busy, setBusy] = useState("");

  async function runBacktest() {
    setBusy("backtest");
    await fetch(`${API_BASE}/api/strategies/${strategyId}/backtests`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ days: 365, initial_capital: 1000000, cost_bps: 5, slippage_bps: 5 }),
    });
    setBusy("");
    router.refresh();
  }

  async function validate() {
    setBusy("validate");
    await fetch(`${API_BASE}/api/strategies/${strategyId}/validate`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ days: 750, folds: 4, initial_capital: 1000000, cost_bps: 5, slippage_bps: 5 }),
    });
    setBusy("");
    router.refresh();
  }

  return (
    <div style={{ display: "flex", gap: 10 }}>
      <button onClick={runBacktest} disabled={!!busy}
        style={{ background: "#238636", color: "white", border: 0,
          borderRadius: 8, padding: "10px 12px", fontWeight: 700 }}>
        {busy === "backtest" ? "Running..." : "Run backtest"}
      </button>
      <button onClick={validate} disabled={!!busy}
        style={{ background: "#8957e5", color: "white", border: 0,
          borderRadius: 8, padding: "10px 12px", fontWeight: 700 }}>
        {busy === "validate" ? "Validating..." : "Walk-forward validation"}
      </button>
    </div>
  );
}
'@

# ---------------------------------------------------------------------
# README phase note
# ---------------------------------------------------------------------
Write-File "PHASE3_NOTES.md" @'
# Phase 3 Start - Strategy Research

This phase starts the Strategy Lab as a working vertical slice.

## Added

- Strategy version records
- EMA crossover strategy template
- Deterministic backtest engine
- Costs and slippage
- Risk-based position sizing
- Trade list
- Equity curve
- Metrics:
  - total return
  - CAGR
  - win rate
  - profit factor
  - expectancy
  - maximum drawdown
  - Sharpe ratio
  - Sortino ratio
  - trade count
  - gross profit/loss
- Skeptic review
- Chronological walk-forward validation scaffold
- API routes under `/api/strategies`
- Strategy Lab UI under `/strategy-lab`

## Safety boundary

Backtest and validation output are research evidence only. No strategy can become approved through this Phase 3 start slice.

## Known limitations

- Only one strategy type exists: long-only EMA crossover.
- SQLite dev setup still uses `Base.metadata.create_all`; delete `apps/api/tradepilot.db` after running this bootstrap so new tables are created.
- Walk-forward validation currently evaluates fixed parameters only; it does not optimise.
- Certification is intentionally blocked until stronger Phase 3 acceptance work is added.
'@

Write-Host ""
Write-Host "Phase 3 start files written." -ForegroundColor Green
Write-Host ""
Write-Host "Recommended next commands:" -ForegroundColor Cyan
Write-Host "  del apps\api\tradepilot.db"
Write-Host "  cd apps\api; .\.venv\Scripts\Activate.ps1; pytest; uvicorn app.main:app --reload --port 8000"
Write-Host "  cd apps\web; npm run dev"
Write-Host ""
Write-Host "Open:"
Write-Host "  http://localhost:3000/strategy-lab"
Write-Host ""
Write-Host "Commit:"
Write-Host "  git add ."
Write-Host "  git commit -m 'Phase 3 start: strategy lab and deterministic backtesting'"
Write-Host "  git push origin main"