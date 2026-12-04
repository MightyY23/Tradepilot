"use client";

type Candle = {
  date: string; open: number; high: number;
  low: number; close: number; volume: number;
};

export default function Candles({ candles }: { candles: Candle[] }) {
  if (!candles?.length) return <p>No chart data.</p>;
  const w = 900, h = 320, pad = 30;
  const highs = candles.map((c) => c.high);
  const lows = candles.map((c) => c.low);
  const max = Math.max(...highs), min = Math.min(...lows);
  const range = max - min || 1;
  const bw = (w - pad * 2) / candles.length;
  const y = (v: number) => pad + (h - pad * 2) * (1 - (v - min) / range);

  return (
    <svg width="100%" viewBox={`0 0 ${w} ${h}`} style={{ background: "#0d1117",
      border: "1px solid #21262d", borderRadius: 8 }}>
      {candles.map((c, i) => {
        const x = pad + i * bw + bw / 2;
        const up = c.close >= c.open;
        const color = up ? "#2ea043" : "#f85149";
        return (
          <g key={i}>
            <line x1={x} x2={x} y1={y(c.high)} y2={y(c.low)} stroke={color} />
            <rect x={x - bw * 0.3} width={bw * 0.6}
              y={y(Math.max(c.open, c.close))}
              height={Math.max(1, Math.abs(y(c.open) - y(c.close)))}
              fill={color} />
          </g>
        );
      })}
      <text x={pad} y={16} fill="#8b949e" fontSize="11">
        high {max.toFixed(2)} / low {min.toFixed(2)}
      </text>
    </svg>
  );
}