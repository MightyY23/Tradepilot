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
      <Link href="/strategy-lab" style={{ color: "#8957e5" }}>â† Strategy Lab</Link>

      <div style={{ marginTop: 14, display: "flex", justifyContent: "space-between" }}>
        <div>
          <h1 style={{ fontSize: 24, fontWeight: 700 }}>{s.name}</h1>
          <p style={{ color: "#8b949e", marginTop: 6 }}>
            {s.symbol} Â· {s.strategy_type} Â· v{s.version} Â· {s.status}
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