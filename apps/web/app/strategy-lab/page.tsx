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