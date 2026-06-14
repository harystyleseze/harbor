# 05 — Business Model & Risk

## Who pays, and for what

**Customer:** LPs on volatile pairs who already pay for capital efficiency. Active-liquidity managers (Arrakis, Gamma, and Bunni until its 2025 shutdown) collected management/performance fees on substantial TVL for rebalancing and rehypothecation — demonstrated willingness to pay. Harbor sells the piece none of them deliver: **autonomous, trustless storm defense that keeps sheltered capital earning.**

**The product in one sentence for an LP:** deposit once; earn swap fees in calm markets and lending yield in storms; skip the worst impermanent-loss windows; withdraw anytime; pay only when Harbor beats passive LPing.

## Revenue model

A **10% performance fee on net-yield uplift versus the on-chain passive-LP benchmark**, above a high-water mark, minted as vault shares to the treasury at mode switches.

Properties that matter:
- **Auditable:** the benchmark (`passiveValueE8`) and every fee mint are on-chain; anyone can recompute the uplift.
- **Aligned:** zero fee when Harbor underperforms passive LPing. No fixed management drag, no swap surcharge (routers would route around one), no token.
- **Scales with what it saves:** revenue concentrates after storms — exactly when Harbor proves its value.

Roadmap economics: more pairs (any volatile v4 pool), real lending venues per chain (Morpho on Unichain mainnet), tuned per-pool thresholds, partner vault integrations.

## Risk register (honest)

| Risk | Reality | Mitigation |
|---|---|---|
| Signal latency eats the first leg | True by construction | Reference feed on the price-leading chain; Harbor targets the storm's continuation (fat tail), framed honestly everywhere |
| Whipsaw (park, then V-bounce) | Real cost when it happens | Hysteresis + sustained-breach counting + min dwell; lending yield offsets part; the benchmark *measures* the outcome instead of hiding it |
| Trigger manipulation | Single prints can't flip the vault | N-consecutive-observation requirement on Lasna **and** local re-confirmation on Unichain |
| Oracle staleness/compromise (local) | Switches gated by oracle | Staleness window enforced on-chain (`StaleOracle`); production swaps the operator feed for a hardened oracle |
| Lending venue risk while parked | Capital sits in ERC-4626 vaults | Venue is swappable through `IERC4626`; on testnet the venue is Harbor's own transparent vault because no production market exists there (verified) |
| Reactive delivery delay/failure | Observed: ingestion takes tens of minutes on testnet | Vault remains safe in either state indefinitely; switches are latency-tolerant by design (dwell ≥ delivery time) |
| Smart-contract risk | Unaudited hackathon code | 64 tests incl. invariant fuzzing (which caught a real bug pre-deploy); pre-flight `eth_call` simulation of the live callback path; no upgradability, minimal owner surface |
| Parked ≠ hedged | Vault still holds ETH price exposure | Stated plainly; Harbor removes the AMM-specific bleed (IL/LVR), not market beta |

## What we deliberately did not build

- No swap-tax / pool surcharge (kills routing competitiveness).
- No forced conversion to stables on park (sells the bottom; adds slippage and crash-liquidity dependence).
- No "IL eliminated" claim — the math doesn't support it and the judges shouldn't hear it.
