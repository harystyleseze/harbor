import results from "../lib/backtestResults.json";

/**
 * The "measured edge" panel — Harbor's backtested performance vs. an identical never-parking
 * concentrated LP, across real market regimes. This is ANALYSIS (real historical Binance ETH/USDC
 * data, reproducible via `npm run backtest`), shown distinctly from the live on-chain reads. It is
 * the honest distribution: Harbor wins in sharp crashes, neutral in calm, costs a little in whipsaws.
 */
const SHORT: Record<string, string> = {
  "Aug 2024 yen-carry (tail crash)": "Aug 2024 — tail crash",
  "Nov 2022 FTX (sustained crash)": "Nov 2022 — FTX grind",
  "Mar 2023 USDC depeg (V-shape whipsaw)": "Mar 2023 — V-whipsaw",
  "Jun 2024 sideways (choppy range)": "Jun 2024 — chop",
};

function edgeAt(scenario: any, rangePct: number): number {
  const w = scenario.concentrated.widths.find((x: any) => x.rangePct === rangePct);
  const fr = w.feeRuns.find((f: any) => f.feeMult === 1);
  return fr.harbor.find((h: any) => h.deriskFrac === 1).edgeVsPassivePct;
}

function Cell({ v }: { v: number }) {
  const tone = v > 0.05 ? "text-calm" : v < -0.05 ? "text-storm" : "text-mist";
  return (
    <td className={`readout px-3 py-2 text-right tabular-nums ${tone}`}>
      {v > 0 ? "+" : ""}
      {v.toFixed(1)}%
    </td>
  );
}

export function EdgePanel() {
  const widths: number[] = results.scenarios[0].concentrated.widths.map((w: any) => w.rangePct);
  return (
    <section className="panel brass-rim px-5 py-5">
      <p className="label mb-1">the measured edge · backtest on real ETH/USDC data</p>
      <p className="mb-4 text-[11px] leading-relaxed text-mist">
        Harbor vs. an identical never-parking <span className="text-foam">concentrated</span> LP, terminal
        value across real market regimes (hourly Binance data, @1× fees; full matrix incl. 0.5×/2× in{" "}
        <span className="text-foam">backtest/results.json</span>). The edge grows the tighter the band —
        and we show where it <span className="text-storm">loses</span>, too.
      </p>
      <div className="overflow-x-auto">
        <table className="w-full text-xs">
          <thead>
            <tr className="label border-b border-ink-700">
              <th className="px-3 py-2 text-left font-normal">regime</th>
              {widths.map((w) => (
                <th key={w} className="px-3 py-2 text-right font-normal">
                  ±{w}% band
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {results.scenarios.map((s: any) => (
              <tr key={s.label} className="border-b border-ink-800/60">
                <td className="px-3 py-2 text-left text-mist">{SHORT[s.label] ?? s.label}</td>
                {widths.map((w) => (
                  <Cell key={w} v={edgeAt(s, w)} />
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="mt-4 text-[11px] leading-relaxed text-mist">
        Harbor is <span className="text-foam">crash insurance for capital-efficient LPs</span> — it wins in
        sharp drawdowns (most for tight, high-yield ranges), is neutral in calm, and costs a little in
        V-shape whipsaws. The live vault runs the data-backed{" "}
        <span className="text-brass-300">±25% band</span>. Protecting a full-range LP is ≈ breakeven — a
        full-range LP barely has impermanent loss to avoid.
      </p>
    </section>
  );
}
