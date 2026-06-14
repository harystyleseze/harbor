import type { Address } from "viem";
import { ADDR } from "../lib/config";
import { fmtE8 } from "../hooks/useHarborState";
import { Topbar } from "./Topbar";
import { EdgePanel } from "./EdgePanel";
import type { HarborState } from "../hooks/useHarborState";

/**
 * Landing page. Same instrument language as the dashboard — and the status
 * strip is read live from the three chains, because Harbor never shows mock data.
 * Photos: Unsplash (free license), served locally from /img.
 */
export function Landing({
  state,
  account,
  onConnect,
  onEnter,
  onDisconnect,
}: {
  state: Partial<HarborState>;
  account: Address | null;
  onConnect: () => Promise<void>;
  onEnter: () => void;
  onDisconnect: () => void;
}) {
  const parked = state.mode === 1;
  const known = state.mode !== undefined;

  const explorers = {
    vault: `https://sepolia.uniscan.xyz/address/${ADDR.unichain.vault}`,
    hook: `https://sepolia.uniscan.xyz/address/${ADDR.unichain.hook}`,
    emitter: `https://sepolia.etherscan.io/address/${ADDR.sepolia.emitter}`,
    rsc: `https://lasna.reactscan.net/address/${ADDR.lasna.rsc}`,
  };

  return (
    <div className="flex min-h-full flex-col">
      {/* ---------- hero: open water ---------- */}
      <section className="relative flex min-h-[92vh] flex-col overflow-hidden">
        <img
          src="/img/sea.jpg"
          alt="dark open sea at dusk"
          className="absolute inset-0 h-full w-full object-cover"
        />
        <div
          className="absolute inset-0"
          style={{
            background:
              "linear-gradient(180deg, rgba(6,13,24,0.82) 0%, rgba(6,13,24,0.55) 45%, rgba(6,13,24,0.96) 100%)",
          }}
        />
        <div className="relative mx-auto w-full max-w-6xl px-5 py-6">
          <Topbar
            account={account}
            onConnect={() => void onConnect()}
            onDisconnect={onDisconnect}
            onLogoClick={() => window.scrollTo({ top: 0, behavior: "smooth" })}
            onDashboard={onEnter}
            chainOk={state.chainOk}
          />
        </div>

        <div className="relative mx-auto flex w-full max-w-6xl flex-1 flex-col justify-center px-5 pb-24">
          <p className="label mb-4">
            Uniswap v4 hook × Reactive Network · live on Unichain Sepolia
          </p>
          <h2 className="max-w-3xl font-display text-5xl font-black leading-[1.02] text-foam sm:text-7xl">
            Liquidity that knows when <span className="text-brass-400">not</span> to provide.
          </h2>
          <p className="mt-6 max-w-xl text-sm leading-relaxed text-mist">
            Harbor keeps LP capital always productive: earning swap fees at sea in calm markets,
            sheltering into lending yield when a storm hits — switched autonomously by a Reactive
            Smart Contract watching the price-leading chain. No keeper. No bot. No new impermanent
            loss while parked.
          </p>
          <div className="mt-8 flex flex-wrap items-center gap-3">
            {account ? (
              <button className="btn" onClick={onEnter}>
                Enter the dashboard →
              </button>
            ) : (
              <button className="btn" onClick={() => void onConnect()}>
                Connect wallet · enter the dashboard
              </button>
            )}
            <a className="btn-ghost" href="#how-it-works">
              how it works ↓
            </a>
          </div>

          {/* live status strip — real on-chain reads, even before connecting */}
          <div className="panel brass-rim mt-12 flex max-w-2xl flex-wrap items-center gap-x-8 gap-y-3 px-5 py-4">
            <div>
              <p className="label">vault state · live</p>
              <p className="mt-1 flex items-center gap-2">
                <span
                  className={`lamp inline-block h-2.5 w-2.5 rounded-full ${
                    !known ? "bg-mist" : parked ? "text-squall bg-squall" : "text-calm bg-calm"
                  }`}
                />
                <span className="readout text-sm text-foam">
                  {!known ? "sounding…" : parked ? "IN HARBOR" : "AT SEA"}
                </span>
              </p>
            </div>
            <div>
              <p className="label">vault value</p>
              <p className="readout mt-1 text-sm text-foam">
                {state.totalValueE8 !== undefined ? `$${fmtE8(state.totalValueE8)}` : "—"}
              </p>
            </div>
            <div>
              <p className="label">reference feed</p>
              <p className="readout mt-1 text-sm text-foam">
                {state.feedPriceE8 ? `$${fmtE8(state.feedPriceE8)}` : "—"}
              </p>
            </div>
            <div>
              <p className="label">detector</p>
              <p className="readout mt-1 text-sm text-foam">
                {!known ? "—" : parked ? "sheltering" : "calm"}
              </p>
            </div>
          </div>
        </div>
      </section>

      <main className="mx-auto w-full max-w-6xl px-5">
        {/* ---------- the problem: storms ---------- */}
        <section className="grid items-center gap-8 py-20 lg:grid-cols-2">
          <div>
            <p className="label mb-3">the problem</p>
            <h3 className="font-display text-3xl font-black text-foam sm:text-4xl">
              Impermanent loss doesn't bleed.
              <br />
              It <span className="text-storm">strikes</span>.
            </h3>
            <p className="mt-5 max-w-md text-sm leading-relaxed text-mist">
              Roughly half of concentrated LPs end up net-negative after fees — and the damage
              concentrates in volatility windows. On{" "}
              <span className="text-foam">August 5, 2024</span>, ETH fell ~30% in a single day
              (BIS Bulletin 90). An LP position sat in the pool and absorbed every basis point;
              capital pulled out in panic earned nothing at all.
            </p>
            <p className="mt-4 max-w-md text-sm leading-relaxed text-mist">
              Fee-raising hooks keep you <em>in</em> the pool through the storm. Manual exits need
              you awake. Keeper bots can be censored or fail. The dangerous windows are exactly
              when defenses break.
            </p>
          </div>
          <div className="panel relative overflow-hidden">
            <img
              src="/img/storm.jpg"
              alt="lightning storm over dark water"
              className="h-72 w-full object-cover opacity-80 sm:h-96"
            />
            <div className="absolute inset-x-0 bottom-0 bg-gradient-to-t from-ink-950/95 to-transparent px-5 pb-4 pt-12">
              <p className="label">aug 5, 2024 · yen-carry unwind</p>
              <p className="readout text-lg text-storm">ETH −29.5% peak-to-trough in one day</p>
            </div>
          </div>
        </section>

        {/* ---------- how it works: three chains ---------- */}
        <section id="how-it-works" className="py-16">
          <p className="label mb-3">how it works</p>
          <h3 className="font-display text-3xl font-black text-foam sm:text-4xl">
            Three chains. One reflex. <span className="text-brass-400">Zero keepers.</span>
          </h3>
          <div className="mt-8 grid gap-5 md:grid-cols-3">
            <div className="panel px-5 py-5">
              <p className="label">1 · watch — Ethereum</p>
              <p className="mt-3 text-sm leading-relaxed text-mist">
                A price feed on the price-leading chain emits every move. Harbor's detector
                subscribes to it — not to the pool it protects, which a manipulator could push.
              </p>
              <a
                className="readout mt-4 inline-block text-xs text-ink-600 underline-offset-2 hover:text-brass-300 hover:underline"
                href={explorers.emitter}
                target="_blank"
                rel="noreferrer"
              >
                feed contract ↗
              </a>
            </div>
            <div className="panel brass-rim px-5 py-5">
              <p className="label">2 · decide — Reactive Network</p>
              <p className="mt-3 text-sm leading-relaxed text-mist">
                A Reactive Smart Contract counts <span className="text-foam">sustained</span>{" "}
                breaches against a slow anchor — one spike never switches anything. On the Nth
                consecutive breach it fires a cross-chain callback. Autonomously.
              </p>
              <a
                className="readout mt-4 inline-block text-xs text-ink-600 underline-offset-2 hover:text-brass-300 hover:underline"
                href={explorers.rsc}
                target="_blank"
                rel="noreferrer"
              >
                reactive contract ↗
              </a>
            </div>
            <div className="panel px-5 py-5">
              <p className="label">3 · act — Unichain</p>
              <p className="mt-3 text-sm leading-relaxed text-mist">
                The vault re-confirms the regime against a local oracle, then atomically moves the
                whole position: out of the Uniswap v4 pool into ERC-4626 lending — or back. One
                transaction, fully on-chain.
              </p>
              <a
                className="readout mt-4 inline-block text-xs text-ink-600 underline-offset-2 hover:text-brass-300 hover:underline"
                href={explorers.vault}
                target="_blank"
                rel="noreferrer"
              >
                vault contract ↗
              </a>
            </div>
          </div>
        </section>

        {/* ---------- the two states ---------- */}
        <section className="grid items-stretch gap-5 py-16 lg:grid-cols-[1fr_1fr]">
          <div className="flex flex-col gap-5">
            <div className="panel px-5 py-5">
              <p className="flex items-center gap-2">
                <span className="lamp inline-block h-2.5 w-2.5 rounded-full text-calm bg-calm" />
                <span className="label">at sea · calm markets</span>
              </p>
              <p className="mt-3 text-sm leading-relaxed text-mist">
                A real Uniswap v4 ETH/USDC position earning swap fees, gated by Harbor's hook so
                only the vault manages the pool's liquidity.
              </p>
            </div>
            <div className="panel px-5 py-5">
              <p className="flex items-center gap-2">
                <span className="lamp inline-block h-2.5 w-2.5 rounded-full text-squall bg-squall" />
                <span className="label">in harbor · storms</span>
              </p>
              <p className="mt-3 text-sm leading-relaxed text-mist">
                Both assets supplied to lending vaults — still earning, accruing{" "}
                <span className="text-foam">no new impermanent loss</span> while the storm runs its
                course. Never force-sold, never idle.
              </p>
            </div>
            <div className="panel brass-rim px-5 py-5">
              <p className="label">the fee · aligned by construction</p>
              <p className="mt-3 text-sm leading-relaxed text-mist">
                Harbor logs a passive-LP benchmark on-chain at every switch and takes{" "}
                <span className="text-brass-300">10% of the uplift above it</span> — above a
                high-water mark. Underperform passive LPing, and the fee is zero. Anyone can
                recompute it from the chain.
              </p>
            </div>
          </div>
          <div className="panel relative overflow-hidden">
            <img
              src="/img/harbor.jpg"
              alt="sailboat resting on still night water"
              className="h-full min-h-72 w-full object-cover opacity-80"
            />
            <div className="absolute inset-x-0 bottom-0 bg-gradient-to-t from-ink-950/95 to-transparent px-5 pb-4 pt-12">
              <p className="label">sheltered ≠ idle</p>
              <p className="readout text-sm text-foam">parked capital keeps earning lending yield</p>
            </div>
          </div>
        </section>

        {/* ---------- the measured edge (backtest) ---------- */}
        <section className="py-12">
          <p className="label mb-3">proof, not promises</p>
          <h3 className="mb-6 font-display text-3xl font-black text-foam sm:text-4xl">
            We measured it. Including where it <span className="text-storm">loses</span>.
          </h3>
          <EdgePanel />
        </section>

        {/* ---------- the honest line ---------- */}
        <section className="py-12">
          <div className="panel px-6 py-8 text-center">
            <p className="mx-auto max-w-2xl font-display text-xl italic leading-relaxed text-mist sm:text-2xl">
              "Harbor avoids the <span className="text-foam">fat tail</span> of impermanent loss
              and keeps capital always productive — it does not eliminate IL, and we never claim it
              does."
            </p>
            <p className="label mt-4">the one sentence we ask to be held to</p>
          </div>
        </section>

        {/* ---------- final CTA ---------- */}
        <section className="py-16 text-center">
          <h3 className="font-display text-3xl font-black text-foam sm:text-4xl">
            See it run. <span className="text-brass-400">Live.</span>
          </h3>
          <p className="mx-auto mt-4 max-w-md text-sm leading-relaxed text-mist">
            Every number on the dashboard is a live read from Unichain Sepolia, Ethereum Sepolia
            and Reactive Lasna — deposits, withdrawals and storm switches are real transactions you
            can open on the explorers.
          </p>
          <div className="mt-7 flex justify-center">
            {account ? (
              <button className="btn" onClick={onEnter}>
                Enter the dashboard →
              </button>
            ) : (
              <button className="btn" onClick={() => void onConnect()}>
                Connect wallet · enter the dashboard
              </button>
            )}
          </div>
        </section>
      </main>

      <footer className="label border-t border-ink-700/60 py-6 text-center">
        Harbor · Uniswap v4 × Reactive Network · Unichain Sepolia · Ethereum Sepolia · Reactive
        Lasna · photos: Unsplash
      </footer>
    </div>
  );
}
