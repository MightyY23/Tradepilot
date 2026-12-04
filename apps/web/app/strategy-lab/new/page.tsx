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