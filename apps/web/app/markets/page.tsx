import Link from "next/link";
import { apiGet } from "../../lib/api";

export const dynamic = "force-dynamic";

export default async function Markets() {
  const quotes = (await apiGet("/api/market/quotes")) || [];
  return (
    <main style={{ padding: 32, maxWidth: 1000, margin: "0 auto" }}>
      <h1 style={{ fontSize: 22, fontWeight: 700 }}>Markets</h1>
      <table style={{ width: "100%", marginTop: 16, borderCollapse: "collapse" }}>
        <thead>
          <tr style={{ textAlign: "left", color: "#8b949e", fontSize: 12 }}>
            <th style={{ padding: 8 }}>Symbol</th><th>Price</th>
            <th>Change %</th><th>Status</th><th></th>
          </tr>
        </thead>
        <tbody>
          {quotes.map((q: any) => (
            <tr key={q.symbol} style={{ borderTop: "1px solid #21262d" }}>
              <td style={{ padding: 8, fontWeight: 600 }}>{q.symbol}</td>
              <td>{q.price}</td>
              <td style={{ color: q.change_pct >= 0 ? "#2ea043" : "#f85149" }}>
                {q.change_pct}%
              </td>
              <td>{q.status}</td>
              <td>
                <Link href={`/analysis/${q.symbol}`}
                  style={{ color: "#8957e5" }}>Analyze</Link>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </main>
  );
}