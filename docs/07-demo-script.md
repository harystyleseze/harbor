# 07 — Demo Script (≤5 minutes, NO AI voiceover)

Everything on screen is a live on-chain read across three chains. Record your own voice. Keep it honest —
the honesty is the moat.

## The spine (memorize this)
Problem → the two states → the cross-chain trigger fires *by itself* → the receipts → the honest edge → close.

## Pre-flight (the day before)
- [ ] Vault in a known state. Easiest: leave it **IN HARBOR** so the demo's first live action is the
      satisfying re-activation. (Or pre-position AT SEA and open with a storm — your call.)
- [ ] Dashboard up, wallet (demo key) connected, MetaMask on Unichain Sepolia.
- [ ] Tabs ready: uniscan on the vault, reactscan on the RSC.
- [ ] Remember Lasna ingestion is ~1–3 min when caught up but can lag — pre-position so the flip lands
      during the take, or caption a clean time-cut ("≈N min later — real cross-chain latency"). Never fake instantaneity.

---

## Shot list

**0:00–0:35 — The problem.** (over the landing page)
> "Half of Uniswap LPs lose money — and it's not slow, it hits in crashes. The worst-hit are *concentrated*
> LPs: when ETH drops 30%, their position falls out of range and they're left holding 100% of the crashed
> asset, earning zero fees. Bleeding out at exactly the wrong moment. This is Harbor — liquidity that knows
> when *not* to provide."

**0:35–1:15 — The two states.** (scroll to the dashboard / "reading the instruments" strip)
> "One vault, two states. AT SEA: a real Uniswap v4 position earning fees. IN HARBOR: the same capital pulled
> out into lending — safe from the storm, still earning interest, taking on no new impermanent loss. Right now
> it's [state]. Every number here is live, read straight off three chains."

**1:15–2:30 — The trigger fires by itself (the money shot).**
> "Watch the barometer — this is the gap between Ethereum's price and the rolling anchor inside a Reactive
> Smart Contract on a *different blockchain*. One spike does nothing — it needs three sustained readings, the
> manipulation defense. There — three. The Reactive contract just fired a cross-chain callback. No keeper, no
> bot, no one's laptop."
Banner flips. Point at the new `⚓`/`⛵` row.
> "That switch was triggered by a contract on another chain reaching across to move the money. A normal
> Uniswap hook *cannot* do this — it can only see its own chain. That's the whole invention."

**2:30–3:10 — The receipts.**
Open the log tx on uniscan: sender is the Reactive callback proxy, not you. Open reactscan: the RVM
transaction that decided it.
> "Price on Ethereum, decision on Reactive, execution on Unichain — every hop verifiable, nothing simulated."

**3:10–4:10 — The honest edge (the part that wins).** (scroll to the "measured edge" table)
> "We didn't just claim this works — we backtested it on real crash data. On a concentrated position it wins
> +5% in a sharp crash, and the edge grows the tighter your range. And we show where it *loses*: about 1–3%
> in a whipsaw, where it parks and the market V-recovers. Harbor is crash insurance for capital-efficient LPs,
> priced honestly — not an all-weather money machine. Protecting a full-range LP is roughly breakeven, and we
> say so."

**4:10–5:00 — Close.**
> "What's novel: it gates the *position itself* on volatility, not just the fee; the sheltered capital stays
> productive; the trigger is trustless and cross-chain — impossible for a single-chain hook; and the claim is
> measured, with the losses published. Live on Unichain, Ethereum, and Reactive right now. Harbor — UHI9 —
> Uniswap v4 × Reactive Network. Thank you."

---

## Honesty rules (do not break — judges reward this)
- Never say "eliminates IL" or "beats passive in all conditions." Say *avoids the out-of-range destruction*,
  *crash insurance*, *wins in crashes, costs a little in whipsaws*.
- Show the **loss column** of the edge table on screen. The willingness to show where it loses is the credibility.
- The lending venue is Harbor's own transparent ERC-4626 (no production lending market on Unichain Sepolia —
  verified); say so if asked.
- The live demo proves the *mechanism* (cross-chain switch); the *economics* are proven in `backtest/` on real
  data. Keep those two distinct and never blur them.
