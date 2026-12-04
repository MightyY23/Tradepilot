import Candles from "../../../components/Candles";
import { apiGet } from "../../../lib/api";

export const dynamic = "force-dynamic";

function Row({ k, v }: { k: string; v: any }) {
  return (
    <tr style={{ borderTop: "1px solid #21262d" }}>
      <td style={{ padding: "6px 8px", color: "#8b949e" }}>{k}</td>
      <td style={{ padding: "6px 8px", fontWeight: 600 }}>
        {v === null || v === undefined ? "-" : String(v)}
      </td>
    </tr>
  );
}

export default async function Analysis({
  params,
}: {
  params: { symbol: string };
}) {
  const symbol = decodeURIComponent(params.symbol);
  const data = await apiGet(`/api/analysis/${encodeURIComponent(symbol)}?days=180`);

  if (!data || data.error) {
    return (
      <main style={{ padding: 32 }}>
        <h1>{symbol}</h1>
        <p style={{ color: "#f85149" }}>No analysis available.</p>
      </main>
    );
  }

  const ind = data.indicators;
  return (
    <main style={{ padding: 32, maxWidth: 1000, margin: "0 auto" }}>
      <div style={{ display: "flex", justifyContent: "space-between" }}>
        <h1 style={{ fontSize: 22, fontWeight: 700 }}>{data.symbol}</h1>
        <span style={{ fontSize: 12, padding: "4px 10px", borderRadius: 6,
          background: data.data_status === "SIMULATED" ? "#8957e5" : "#1f6feb" }}>
          {data.data_status}
        </span>
      </div>

      {data.data_status === "SIMULATED" && (
        <div style={{ marginTop: 10, padding: 8, fontSize: 12,
          border: "1px solid #8957e5", borderRadius: 6 }}>
          Chart and indicators use SIMULATED data (Yahoo unavailable).
        </div>
      )}

      <div style={{ marginTop: 16 }}>
        <Candles candles={data.candles} />
      </div>

      <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 24,
        marginTop: 24 }}>
        <div>
          <h2 style={{ fontSize: 16 }}>Indicators</h2>
          <table style={{ width: "100%", borderCollapse: "collapse", marginTop: 8 }}>
            <tbody>
              <Row k="Last Close" v={ind.last_close} />
              <Row k="EMA 20" v={ind.ema_20} />
              <Row k="EMA 50" v={ind.ema_50} />
              <Row k="SMA 20" v={ind.sma_20} />
              <Row k="RSI 14" v={ind.rsi_14} />
              <Row k="MACD" v={ind.macd} />
              <Row k="MACD signal" v={ind.macd_signal} />
              <Row k="VWAP" v={ind.vwap} />
              <Row k="ATR 14" v={ind.atr_14} />
              <Row k="Momentum 10" v={ind.momentum_10} />
              <Row k="Volatility 20" v={ind.volatility_20} />
              <Row k="Support" v={ind.support} />
              <Row k="Resistance" v={ind.resistance} />
              <Row k="Trend" v={ind.trend_strength} />
            </tbody>
          </table>
        </div>
        <div>
          <h2 style={{ fontSize: 16 }}>Market Regime (rule-based)</h2>
          <div style={{ marginTop: 8, padding: 16, background: "#0d1117",
            border: "1px solid #21262d", borderRadius: 8 }}>
            <div style={{ fontSize: 20, fontWeight: 700 }}>{data.regime.regime}</div>
            <div style={{ fontSize: 13, color: "#8b949e", marginTop: 6 }}>
              {data.regime.reason}
            </div>
            <div style={{ fontSize: 11, color: "#6e7681", marginTop: 10 }}>
              Method: {data.regime.method}. ML classifier arrives in Phase 5.
            </div>
          </div>
        </div>
      </div>
    </main>
  );
}