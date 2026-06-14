import type { HarborState } from "../hooks/useHarborState";
import { fmtE8 } from "../hooks/useHarborState";
import { Barometer } from "./Barometer";

const Wave = ({ tone }: { tone: string }) => (
  <svg viewBox="0 0 1200 60" preserveAspectRatio="none" height="60">
    <path
      d="M0 30 Q 75 10 150 30 T 300 30 T 450 30 T 600 30 T 750 30 T 900 30 T 1050 30 T 1200 30 V 60 H 0 Z"
      fill={tone}
    />
  </svg>
);

export function Hero({ state }: { state: Partial<HarborState> }) {
  const parked = state.mode === 1;
  const known = state.mode !== undefined;
  const dev =
    state.feedPriceE8 && state.anchorPriceE8 && state.anchorPriceE8 > 0n
      ? Number(
          ((state.feedPriceE8 > state.anchorPriceE8
            ? state.feedPriceE8 - state.anchorPriceE8
            : state.anchorPriceE8 - state.feedPriceE8) *
            10000n) /
            state.anchorPriceE8,
        )
      : 0;
  const stormy = dev >= (state.parkBps ?? 500);

  return (
    <section
      className={`panel brass-rim relative overflow-hidden px-6 pb-14 pt-6 ${stormy ? "storm" : ""}`}
    >
      <div className="flex flex-wrap items-start justify-between gap-6">
        {/* state lamp + words */}
        <div>
          <p className="label mb-2">vault state · live from Unichain Sepolia</p>
          <div className="flex items-center gap-4">
            <span
              className={`lamp inline-block h-4 w-4 rounded-full ${
                !known ? "bg-mist" : parked ? "text-squall bg-squall" : "text-calm bg-calm"
              }`}
            />
            <h2 className="font-display text-5xl font-black leading-none">
              {!known ? "SOUNDING…" : parked ? "IN HARBOR" : "AT SEA"}
            </h2>
          </div>
          <p className="mt-3 max-w-md text-sm text-mist">
            {!known
              ? "reading the vault…"
              : parked
                ? "capital sheltered in lending vaults — earning interest, accruing no new impermanent loss."
                : "liquidity deployed in the Uniswap v4 pool — earning swap fees."}
          </p>

          {/* the Reactive brain, read live from Lasna */}
          <div className="mt-5 grid grid-cols-3 gap-4 text-xs">
            <div>
              <p className="label">regime detector</p>
              {/* Derived from the realized vault mode (authoritative, always fresh). The Reactive
                  contract's own state is read over Lasna eth_call, which lags the RVM, so we mirror
                  the vault — the two are in sync, and this avoids a stale readout contradicting the banner. */}
              <p className="readout mt-1 text-foam">
                {!known ? "—" : parked ? "sheltering" : "calm"}
              </p>
            </div>
            <div>
              <p className="label">breach count</p>
              <p className="readout mt-1 text-foam">
                {state.breachCount ?? "—"}/{state.breachN ?? "—"}
              </p>
            </div>
            <div>
              <p className="label">calm count</p>
              <p className="readout mt-1 text-foam">
                {state.calmCount ?? "—"}/{state.calmM ?? "—"}
              </p>
            </div>
          </div>
        </div>

        <Barometer
          devBps={dev}
          parkBps={state.parkBps ?? 500}
          activateBps={state.activateBps ?? 200}
          feed={state.feedPriceE8 ? `$${fmtE8(state.feedPriceE8)}` : "—"}
          anchor={state.anchorPriceE8 ? `$${fmtE8(state.anchorPriceE8)}` : "—"}
        />
      </div>

      <div className="waves">
        <Wave tone={parked ? "rgba(255,180,84,0.18)" : "rgba(61,220,151,0.16)"} />
        <Wave tone="rgba(143,166,188,0.12)" />
      </div>
    </section>
  );
}
