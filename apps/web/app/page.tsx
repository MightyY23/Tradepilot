async function getDashboard() {
  const base = process.env.NEXT_PUBLIC_API_BASE || "http://localhost:8000";
  try {
    const res = await fetch(`${base}/api/dashboard`, { cache: "no-store" });
    if (!res.ok) return null;
    return res.json();
  } catch {
    return null;
  }
}

function StatusBadge({ status }: { status: string }) {
  const colors: Record<string, string> = {
    REALTIME: "#2ea043",
    DELAYED: "#d29922",
    SIMULATED: "#8957e5",
    UNAVAILABLE: "#f85149",
  };
  return (
    <span
      style={{
        background: colors[status] || "#444",
        padding: "2px 8px",
        borderRadius: 6,
        fontSize: 11,
        fontWeight: 600,
      }}
    >
      {status}
    </span>
  );
}

export default async function Home() {
  const data = await getDashboard();

  if (!data) {
    return (
      <main style={{ padding: 32 }}>
        <h1>TradePilot AI</h1>
        <p style={{ color: "#f85149" }}>
          Backend not reachable. Start the API at http://localhost:8000
        </p>
      </main>
    );
  }

  return (
    <main style={{ padding: 32, maxWidth: 1100, margin: "0 auto" }}>
      <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
        <h1 style={{ fontSize: 24, fontWeight: 700 }}>TradePilot AI - Dashboard</h1>
        <div style={{ fontSize: 12 }}>
          {data.system.live_trading_enabled ? (
            <span style={{ color: "#f85149" }}>LIVE</span>
          ) : (
            <span style={{ color: "#2ea043" }}>PAPER-SAFE</span>
          )}
        </div>
      </div>

      {data.system.data_contains_simulated && (
        <div style={{ marginTop: 12, padding: 10, background: "#211a2e",
          border: "1px solid #8957e5", borderRadius: 8, fontSize: 13 }}>
          Some values are SIMULATED (Yahoo unavailable). Not real market data.
        </div>
      )}

      <section style={{ display: "grid", gridTemplateColumns: "1fr 1fr 1fr 1fr",
        gap: 16, marginTop: 24 }}>
        <Card label="Equity" value={`Rs ${data.portfolio.equity.toLocaleString()}`} />
        <Card label="Cash" value={`Rs ${data.portfolio.cash.toLocaleString()}`} />
        <Card label="Open Positions" value={String(data.portfolio.open_positions)} />
        <Card label="Daily P&L" value={`Rs ${data.portfolio.daily_pnl}`} />
      </section>

      <h2 style={{ marginTop: 32, fontSize: 18 }}>Watchlist</h2>
      <table style={{ width: "100%", marginTop: 12, borderCollapse: "collapse" }}>
        <thead>
          <tr style={{ textAlign: "left", color: "#8b949e", fontSize: 12 }}>
            <th style={{ padding: 8 }}>Symbol</th>
            <th>Price</th>
            <th>Change %</th>
            <th>Status</th>
            <th>Source</th>
          </tr>
        </thead>
        <tbody>
          {data.watchlist.map((q: any) => (
            <tr key={q.symbol} style={{ borderTop: "1px solid #21262d" }}>
              <td style={{ padding: 8, fontWeight: 600 }}>{q.symbol}</td>
              <td>{q.price}</td>
              <td style={{ color: q.change_pct >= 0 ? "#2ea043" : "#f85149" }}>
                {q.change_pct}%
              </td>
              <td><StatusBadge status={q.status} /></td>
              <td style={{ color: "#8b949e" }}>{q.source}</td>
            </tr>
          ))}
        </tbody>
      </table>

      <p style={{ marginTop: 32, fontSize: 12, color: "#8b949e" }}>
        Worker status: {data.system.worker_status} - Phase 1 foundation
      </p>
    </main>
  );
}

function Card({ label, value }: { label: string; value: string }) {
  return (
    <div style={{ background: "#0d1117", border: "1px solid #21262d",
      borderRadius: 10, padding: 16 }}>
      <div style={{ fontSize: 12, color: "#8b949e" }}>{label}</div>
      <div style={{ fontSize: 20, fontWeight: 700, marginTop: 6 }}>{value}</div>
    </div>
  );
}