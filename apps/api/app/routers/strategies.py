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