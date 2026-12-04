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