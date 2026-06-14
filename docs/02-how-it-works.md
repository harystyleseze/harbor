# 02 — How Harbor Works

## The state machine

An LP deposits WETH + USDC into the Harbor vault and receives ERC-20 shares (`hbETHUSDC`). No lockup. The vault keeps that capital in exactly one of two productive states:

| | AT SEA (ACTIVE) | IN HARBOR (PARKED) |
|---|---|---|
| Where the capital is | a full-range Uniswap v4 ETH/USDC position | two ERC-4626 lending vaults (one per asset) |
| What it earns | swap fees | lending interest |
| IL exposure | yes (normal LPing) | **none accruing** — assets are held, not quoted |
| Forced selling | never | never — both assets are supplied as-is |

## The switch

A **Reactive Smart Contract** on Reactive Network subscribes to `PriceUpdated` events from a reference ETH/USDC feed on Ethereum and maintains a rolling **anchor price** (slow EMA):

- **PARK:** deviation from the anchor ≥ `parkThresholdBps` (5%) for `breachObservations` (3) **consecutive** observations → emit a cross-chain `PARK` callback. Single prints can never flip the vault — that is the manipulation defense.
- **ACTIVATE:** while parked, deviation ≤ `activateThresholdBps` (2%) for `calmObservations` (3) consecutive observations → emit `ACTIVATE`. The lower re-entry threshold (hysteresis) prevents park/activate churn.

On Unichain, the callback can only enter the vault through `HarborCallback` (gated to the Reactive callback proxy + the authorized RVM id), and the vault **re-confirms the regime locally** against its own price oracle before acting — a stale or spoofed trigger cannot force a bad switch. A minimum dwell time (10 min) separates switches.

## The benchmark and the fee

At every interaction the vault evolves an on-chain **passive-LP benchmark**: the value a never-parking full-range LP would hold, using the standard CPMM result `V ← V·√(p_now/p_ref)`. Deposits add to it; withdrawals subtract pro-rata.

`netYieldVsPassiveE8()` = actual vault value − benchmark. The **performance fee (10%) is minted as shares to the treasury only on new positive uplift above a high-water mark** — if Harbor doesn't beat passive LPing, it earns nothing. The fee event trail is fully auditable on-chain.

## Honest limits (we state these everywhere)

1. **Signal latency.** Sepolia-block + Reactive-ingestion + callback-delivery latency means a violent first leg can land before the park. Harbor avoids the *continuation* of the storm — the fat tail — not the first candle.
2. **Whipsaw.** If the market V-bounces immediately after a park, a passive LP that held through would do better on that episode. The hysteresis + dwell bound the churn, and the lending yield offsets part of the cost; the benchmark makes the outcome measurable rather than anecdotal.
3. **Parked ≠ hedged.** In harbor, the vault still *holds* ETH (price exposure like any holder); what stops is the *AMM-specific* bleed (IL/LVR) — the leak Harbor targets.

## The numbers from the test suite

The end-to-end journey test (`test_journey_storm_park_aftershock_exitAhead`) replays the storm shape with real contract flows: deposit $6,000 → earn ~$30 fees → crash to $2,400 → **Reactive parks** → aftershock to $2,000 with lending yield accruing → exit at **$4,965 vs $4,923** for the passive-LP counterfactual. Ahead by ~$42 on a single storm, plus the measured uplift drives the fee.
