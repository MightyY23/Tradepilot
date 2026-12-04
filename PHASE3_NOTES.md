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