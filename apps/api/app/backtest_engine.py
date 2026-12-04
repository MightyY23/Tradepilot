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