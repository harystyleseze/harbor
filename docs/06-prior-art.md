# 06 — Prior Art & Differentiation

We name the neighbors explicitly so the judges don't have to.

| Protocol | What it does | What it doesn't do |
|---|---|---|
| **Bunni v2** (shut down Sept 2025 after an $8.4M exploit) | The leading v4 hook: rehypothecated idle in-pool liquidity to lending, volatility-aware *fee* surging | Never **gated the position itself** on volatility; defense was fee-shaped, not exposure-shaped; single-chain signals only |
| **Arrakis / Gamma** | Managed LP vaults: range rebalancing, strategy management, performance fees | Rebalancing keeps you **in** the pool through storms; off-chain strategists/keepers execute; no trustless cross-chain trigger |
| **Sommelier** | Cross-chain strategy vaults | Off-chain strategists sign rebalances — explicitly trust-ful; not event-reactive |
| **Volatility-fee hooks** (FlexFee lineage, UHI cohorts) | Raise swap fees when volatility rises | Higher fees ≠ shelter: the position keeps absorbing IL/LVR through the storm |
| **IL-hedge concepts** (options/perp overlays; gov-forum RFCs) | Hedge IL with derivatives | Hedge venues are most expensive and least liquid exactly during crashes; ongoing premium drag; none shipped as an autonomous v4 hook |

## The unbuilt combination Harbor ships

1. **Volatility-gating of the position itself** — the exposure leaves the pool during storms, instead of staying in at a higher fee.
2. **Sheltered capital stays productive** — both assets earn lending yield while parked; defense isn't dead-weight.
3. **The trigger is trustless and cross-chain** — a Reactive Smart Contract watching the price-leading chain, with no keeper anywhere in the loop. This is the piece single-chain architectures *cannot* replicate: a Unichain hook cannot observe Ethereum.
4. **The claim is measured on-chain** — a passive-LP benchmark makes "did this actually beat staying in?" a number, not a pitch, and the fee only exists when that number is positive.

Each neighbor has one or two of these. None has the four together — verified against the UHI hook directory and the production landscape during design (sources: Bunni post-mortem coverage, Arrakis/Gamma docs, Sommelier architecture docs, UHI cohort archives).
