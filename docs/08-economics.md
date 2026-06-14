# 08 — Economics: does Harbor actually beat staying in?

We refuse to ship a thesis we haven't measured. This is the honest answer, on **real** market data,
reproducible in [`backtest/`](../backtest/) (`npm run backtest`). It includes the regimes where Harbor
**loses**.

## Method (real data, no curve-fitting)

- **Price + volume:** real hourly Binance ETH/USDC across four adversarial regimes — Aug-2024 yen-carry
  crash, Nov-2022 FTX collapse, Mar-2023 USDC-depeg V-shape, Jun-2024 chop (committed under `backtest/data/`).
- **Strategies, $10k each:** HODL 50/50; **passive LP** (full-range, earns fees, never parks — Harbor's
  on-chain benchmark); **Harbor** (same LP, shelters to lending on a sustained breach); and the same over a
  **concentrated** Uniswap-v3 position (±10/25/50%).
- **Detector** mirrors `HarborReactive.sol` exactly (EMA anchor, sustained-breach + hysteresis) plus a
  conservative **2-hour cross-chain latency** — the switch always lands *after* a move begins.
- **Honesty controls:** fees modeled from real volume and **stress-tested at 0.5× / 1× / 2×** (implied LP
  fee APR printed per run ≈ 9–10%, realistic); lending yield 2.2% blended (DefiLlama, Aave v3); gas per switch.

## What we found (and it changed the design)

**1. Protecting a full-range LP is ≈ breakeven (±0.5%) in every regime — even crashes.** A full-range LP
has almost no impermanent loss to avoid (the √-price curve is shallow), so the IL Harbor dodges while
parked ≈ the fees it forgoes. *We were protecting the position that needs it least.*

**2. The edge is in CONCENTRATED positions** — the ones most real Uniswap v4 LPs run. In a crash they exit
their range and bag-hold 100% of the falling asset at zero fees; Harbor shelters them first. The edge is
robust across fee assumptions and **grows the tighter (higher-yield) the band:**

| Regime | ±10% band | ±25% band | ±50% band |
|---|---:|---:|---:|
| Aug 2024 yen-carry (tail crash) | **+5.1%** | +3.3% | +1.7% |
| Nov 2022 FTX (sustained crash) | +2.9% | +0.4% | −0.1% |
| Mar 2023 USDC depeg (V-whipsaw) | **−3.3%** | −1.0% | −0.5% |
| Jun 2024 (chop) | 0% | 0% | 0% |

*(Harbor terminal value vs. an identical never-parking position, @1× fees; full matrix incl. 0.5×/2× in
`backtest/results.json`.)*

**3. Binary full exit beats partial de-risk.** A half-sheltered concentrated position still gets wrecked by
the part left in range — so Harbor parks the whole position. (We tested partial fractions; none dominated.)

**4. The honest cost is the whipsaw.** In a sharp V (park, then immediate recovery) Harbor re-enters late
and gives up upside — up to −3.3% on a tight band. We state this plainly rather than hide it.

## What Harbor is, precisely

**Crash insurance for capital-efficient (concentrated) LPs** — it wins in sharp drawdowns (most for the
tight, high-yield ranges that bleed worst), is neutral in calm, and costs a little in whipsaws. It is *not*
an all-weather wealth machine, it does *not* eliminate LVR (LVR is front-loaded on the first candle; the
sustained-breach signal fires after), and it does *not* hedge market beta. It removes the AMM-specific
out-of-range destruction and keeps the sheltered capital earning.

## How this maps on-chain

- The live vault runs a **concentrated ±25% position** (ticks `200160`–`204600`) — the data-backed config.
- The on-chain `passiveValueE8` benchmark is the conservative **full-range** law; the rigorous,
  regime-by-regime concentrated comparison lives here in the backtest (reproducible, judge-verifiable).
- The cross-chain park/activate mechanism and the concentrated out-of-range accounting are proven live
  (see the root README) and deterministically against the **real** Uniswap v4 PositionManager + Permit2 in
  [`test/HarborConcentrated.t.sol`](../test/HarborConcentrated.t.sol).

## Honest limits / future work

- Fee model uses CEX volume scaled to the pool; we publish the sensitivity rather than a single number.
- A concentrated on-chain benchmark (vs. the current full-range one) would tighten live fee attribution.
- Auto-recentering the band and regime-adaptive thresholds are natural extensions (deliberately out of scope).
