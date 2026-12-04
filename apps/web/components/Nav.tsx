import Link from "next/link";

const links = [
  { href: "/", label: "Dashboard" },
  { href: "/markets", label: "Markets" },
  { href: "/analysis/RELIANCE.NS", label: "Stock Analysis" },
  { href: "/strategy-lab", label: "Strategy Lab" },
];

export default function Nav() {
  return (
    <nav style={{ display: "flex", gap: 16, padding: "12px 32px",
      borderBottom: "1px solid #21262d", background: "#0d1117" }}>
      <span style={{ fontWeight: 700, color: "#8957e5" }}>TradePilot AI</span>
      {links.map((l) => (
        <Link key={l.href} href={l.href}
          style={{ color: "#8b949e", textDecoration: "none" }}>
          {l.label}
        </Link>
      ))}
    </nav>
  );
}