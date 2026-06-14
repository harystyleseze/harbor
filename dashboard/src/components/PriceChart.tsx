import type { HarborState } from "../hooks/useHarborState";

/** The reference feed drawn purely from real PriceUpdated logs on Ethereum Sepolia. */
export function PriceChart({ state }: { state: Partial<HarborState> }) {
  const pts = state.priceSeries ?? [];
  const w = 720;
  const h = 150;
  const pad = 8;

  let path = "";
  let area = "";
  if (pts.length > 1) {
    const min = Math.min(...pts.map((p) => p.price)) * 0.995;
    const max = Math.max(...pts.map((p) => p.price)) * 1.005;
    const x = (i: number) => pad + (i / (pts.length - 1)) * (w - 2 * pad);
    const y = (p: number) => h - pad - ((p - min) / (max - min || 1)) * (h - 2 * pad);
    path = pts.map((p, i) => `${i === 0 ? "M" : "L"}${x(i).toFixed(1)} ${y(p.price).toFixed(1)}`).join(" ");
    area = `${path} L${x(pts.length - 1).toFixed(1)} ${h - pad} L${x(0).toFixed(1)} ${h - pad} Z`;
  }

  return (
    <section className="panel px-5 py-4">
      <div className="flex items-baseline justify-between">
        <p className="label">price feed · PriceUpdated events · Reactive Lasna (live)</p>
        <p className="readout text-sm text-brass-300">
          {pts.length > 0 ? `$${pts[pts.length - 1].price.toLocaleString(undefined, { maximumFractionDigits: 2 })}` : "—"}
        </p>
      </div>
      {pts.length > 1 ? (
        <svg viewBox={`0 0 ${w} ${h}`} className="mt-2 w-full">
          <path d={area} fill="rgba(217,175,95,0.08)" />
          <path d={path} fill="none" stroke="#d9af5f" strokeWidth="2" />
        </svg>
      ) : (
        <p className="mt-6 pb-6 text-center text-xs text-mist">
          {pts.length === 1 ? "one price event so far — chart appears with the next push" : "no feed events in the scanned window yet"}
        </p>
      )}
    </section>
  );
}
