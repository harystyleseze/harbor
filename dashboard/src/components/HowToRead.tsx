import type { HarborState } from "../hooks/useHarborState";

/**
 * A compact "reading the instruments" legend so a first-time viewer (or a judge watching the demo)
 * understands the screen in five seconds: one vault, two states, flipped automatically by a
 * cross-chain Reactive contract — and exactly what to click to watch it switch live.
 */
export function HowToRead({ state }: { state: Partial<HarborState> }) {
  const parked = state.mode === 1;
  const known = state.mode !== undefined;

  return (
    <section className="panel px-5 py-4">
      <p className="label mb-3">reading the instruments</p>
      <div className="grid gap-4 text-xs leading-relaxed text-mist sm:grid-cols-3">
        <div>
          <p className="mb-1 font-display text-sm text-foam">one vault, two states</p>
          <p>
            <span className="text-calm">AT SEA</span> = your money is in the Uniswap v4 pool earning
            swap fees. <span className="text-squall">IN HARBOR</span> = it's pulled out into lending,
            safe from the storm, still earning interest.
            {known && (
              <>
                {" "}
                You're <span className={parked ? "text-squall" : "text-calm"}>
                  {parked ? "IN HARBOR" : "AT SEA"}
                </span>{" "}
                now.
              </>
            )}
          </p>
        </div>
        <div>
          <p className="mb-1 font-display text-sm text-foam">who flips it</p>
          <p>
            A <span className="text-foam">Reactive Network</span> contract on another chain watches
            Ethereum's price and flips the vault by itself — no keeper, no bot, nobody clicking. The{" "}
            <span className="text-squall">⚓</span> / <span className="text-calm">⛵</span> rows in
            the log are those automatic cross-chain switches (open the tx — the sender is the Reactive
            proxy, not you).
          </p>
        </div>
        <div>
          <p className="mb-1 font-display text-sm text-foam">see it switch, live</p>
          <p>
            {parked ? (
              <>
                Click <span className="text-foam">"hold calm at current level"</span> below → the{" "}
                <span className="text-foam">calm count</span> climbs to 3 → ~1–3 min later the banner
                flips to <span className="text-calm">AT SEA</span>, no one touching it.
              </>
            ) : (
              <>
                Run a <span className="text-foam">storm leg</span> below → the{" "}
                <span className="text-foam">breach count</span> climbs to 3 → ~1–3 min later the banner
                flips to <span className="text-squall">IN HARBOR</span>, no one touching it.
              </>
            )}
          </p>
        </div>
      </div>
    </section>
  );
}
