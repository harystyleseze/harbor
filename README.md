# ⚓ Harbor

**Liquidity that knows when *not* to provide.**

Harbor is a Uniswap v4 hook + Reactive Network system that keeps an LP's capital productive at all times by autonomously switching it between two states:

- **AT SEA (ACTIVE)** — a full-range ETH/USDC v4 LP position earning swap fees, in calm markets.
- **IN HARBOR (PARKED)** — both assets supplied to ERC-4626 lending vaults earning interest, during volatility — accruing **no new impermanent loss** through the storm.

A **Reactive Smart Contract** watches an ETH/USDC price feed on Ethereum and fires trustless cross-chain triggers: **PARK** on a sustained volatility breach, **ACTIVATE** when calm returns. No keeper, no bot, no multisig — the switch is enforced on-chain by Reactive Network.

> **Honest limit:** the trigger has latency, so a sharp move can park the position after some impermanent loss has accrued. Harbor avoids the **fat tail** of IL and keeps capital always earning — it does not eliminate IL.

Built for **UHI9** (Uniswap Hook Incubator cohort 9 — theme: *Impermanent Loss & Yield Systems*).

---

## Partner integrations (with code locations)

### Reactive Network — load-bearing (the protocol cannot function without it)

| What | Where |
|---|---|
| Reactive Smart Contract: subscribes to the Ethereum price feed, detects regime changes (sustained breach + hysteresis), emits cross-chain `Callback`s | [`src/HarborReactive.sol`](src/HarborReactive.sol) — subscription in the constructor (`service.subscribe`, line ~95); regime logic + `Callback` emissions in `react()` (lines ~105–160) |
| Destination callback receiver (`rvmIdOnly`-gated relay to the vault) | [`src/HarborCallback.sol`](src/HarborCallback.sol) |
| Vault mode switches callable **only** by the Reactive callback | [`src/HarborVault.sol`](src/HarborVault.sol) — `park()` / `activate()`, `onlyCallback` modifier |
| Reactive deployment scripts | [`script/DeployReactive.s.sol`](script/DeployReactive.s.sol) |

Why Reactive is essential: the hook lives on Unichain and cannot observe Ethereum. "Watch chain A, act on chain B" is exactly what Reactive Smart Contracts do — and because Harbor needs only the cross-chain *signal* (never bridged tokens), there is no bridge dependency. A keeper bot could imitate this but can be censored, bribed, or simply fail; the RSC is trustless and on-chain.

### Uniswap v4

| What | Where |
|---|---|
| v4 hook: gates all pool liquidity to vault operations (clean, exact LP accounting) | [`src/HarborHook.sol`](src/HarborHook.sol) — `beforeAddLiquidity` / `beforeRemoveLiquidity` |
| Position lifecycle through the real `PositionManager` (`MINT/INCREASE/DECREASE/BURN` + `SETTLE_PAIR`/`TAKE_PAIR`), settled via **Permit2** | [`src/HarborVault.sol`](src/HarborVault.sol) — `_mintPosition` / `_addToPosition` / `_decreasePosition` / `_burnPosition`; Permit2 wiring in the constructor |

---

## Live deployment (testnets, all verifiable)

| Contract | Chain | Address |
|---|---|---|
| HarborVault | Unichain Sepolia (1301) | [`0xD924786388f49fB67B6ceD065D3291c156ac16Ea`](https://sepolia.uniscan.xyz/address/0xD924786388f49fB67B6ceD065D3291c156ac16Ea) |
| HarborHook | Unichain Sepolia | [`0x982a3Ff3EeB7D6a59D4046741482399BD9862A00`](https://sepolia.uniscan.xyz/address/0x982a3Ff3EeB7D6a59D4046741482399BD9862A00) |
| HarborCallback | Unichain Sepolia | [`0xcB5Ccb6644365C463B14CDFFB922Ffe4226d7b50`](https://sepolia.uniscan.xyz/address/0xcB5Ccb6644365C463B14CDFFB922Ffe4226d7b50) |
| HarborLendingVault (WETH) | Unichain Sepolia | `0xd0A51e68C19Db18Af64808b46997B510dD284F7d` |
| HarborLendingVault (USDC) | Unichain Sepolia | `0x4d06194A94C0F3CDBfF2bBDd3961b274057e1c2F` |
| Local price oracle (PriceEmitter) | Unichain Sepolia | `0x99474f23b9D92143797Aa108Ef81D24C1Ff835d7` |
| Reference feed (PriceEmitter) | Ethereum Sepolia (11155111) | [`0x4d06194A94C0F3CDBfF2bBDd3961b274057e1c2F`](https://sepolia.etherscan.io/address/0x4d06194A94C0F3CDBfF2bBDd3961b274057e1c2F) |
| **HarborReactive (RSC)** | **Reactive Lasna (5318007)** | `0x2F37086Bc5D0308FCb7BC9db51cb065a3B80a7A7` |

The vault runs a **concentrated ±25% position** (ticks `200160`–`204600`), the configuration the [backtest](backtest/) shows captures Harbor's crash-protection edge (a full-range LP has almost no impermanent loss to avoid).

**Two Reactive paths, by design.** The headline proof (below) is an RSC on Lasna **watching the Ethereum-Sepolia feed** and firing cross-chain to Unichain — the full 3-chain "observe a remote origin chain" demonstration. Because Sepolia→Lasna event ingestion on testnet can lag (tens of minutes), the **live dashboard** drives through a second, **Lasna-native fast path** (a feed on Lasna `0x19e8…26Ab` + an RSC watching it same-chain `0xE181…049B`) so interactive switches land in seconds — identical contract logic, same cross-chain callback to the same Unichain vault. The remote-chain proof is permanent on-chain; the live demo is responsive.

Real canonical assets: WETH9 `0x4200000000000000000000000000000000000006`, Circle testnet USDC `0x31d0220469e10c4E71834a79b1f276d740d3768F`. Uniswap v4 PoolManager `0x00B036B58a818B1BC34d502D3fE730Db729e62AC` (verified empirically: `initialize`+`unlock`+`extsload` fingerprint, linked from the PositionManager).

The lending venues are Harbor-deployed **real ERC-4626 vaults** ([`src/HarborLendingVault.sol`](src/HarborLendingVault.sol)) because no production lending market exists on Unichain Sepolia (verified against Morpho/Aave registries). On Unichain mainnet, Morpho slots in unchanged through the same `IERC4626` interface. Yield funding is a transparent on-chain operation (`fundYield`).

### Live cross-chain proof — concentrated stack, hop by hop (Jun 10, 2026)

Executed **live** on public testnets — no keeper, no bot, no EOA of ours in the loop. Anchor = the live ETH/USD read at deploy, **$1,621.14**.

**ACTIVATE (calm detected → redeploy the concentrated position):**

| Hop | Chain | Evidence |
|---|---|---|
| 1. Calm prices pushed to the reference feed | Ethereum Sepolia | 3× `PriceUpdated(162114000000)` from the feed `0x4d06…1c2F` (broadcast receipts in `broadcast/SimulateStorm.s.sol/11155111/`) |
| 2. RSC ingests + decides (hysteresis: calm 1→2→3) | Reactive Lasna (RSC `0x2F37…a7A7`) | RVM `RegimeObservation` txs → `ActivateSignal` + `Callback`, inspect via `rnk_getTransactionLogs` |
| 3. Callback delivered → vault re-confirms locally → lending redeemed → **concentrated** v4 position minted | Unichain Sepolia | [`0x6ac9c9bf3665e8257f78b3f2f672f83dbaa7a413d5b5ea0d336be2124e3df2a1`](https://sepolia.uniscan.xyz/tx/0x6ac9c9bf3665e8257f78b3f2f672f83dbaa7a413d5b5ea0d336be2124e3df2a1) — sender is the **Reactive callback proxy** `0x9299…7FC4`; atomic: 2× ERC-4626 `Withdraw`, Permit2-settled transfers, PoolManager `ModifyLiquidity`, PositionManager mint **#7747** (ticks 200160–204600), vault `Activated` |

**PARK (storm detected → out of the pool → into lending):** the storm replays the real Aug 5, 2024 path (leg ×0.8197 → ~$1,329), an ~1,800 bps deviation.

| Hop | Chain | Evidence |
|---|---|---|
| 1. Storm prices pushed to the reference feed | Ethereum Sepolia | 3× `PriceUpdated(132933000000)` (broadcast receipts in `broadcast/SimulateStorm.s.sol/11155111/`) |
| 2. RSC counts the sustained breach (1→2→3; a single spike never switches) | Reactive Lasna | RVM `RegimeObservation` txs → `ParkSignal` + `Callback` on the third breach |
| 3. Callback delivered → vault re-confirms ≥300 bps locally → concentrated position burned → both assets supplied to lending | Unichain Sepolia | [`0x9fafca6da40e0bc7f59295ade1178dbf409fe1c062bef8afa97b40ee2ed8751f`](https://sepolia.uniscan.xyz/tx/0x9fafca6da40e0bc7f59295ade1178dbf409fe1c062bef8afa97b40ee2ed8751f) — same Reactive proxy sender `0x9299…7FC4`; atomic: position #7747 burned, PoolManager `ModifyLiquidity`, 2× ERC-4626 `Deposit`, vault `Parked` |

Latency for the activate round: **~2 minutes** Sepolia-print→Unichain-flip (backlogs can stretch this to tens of minutes — the vault is latency-tolerant by design: dwell + local re-confirm).

The **PARK direction and the concentrated out-of-range mechanics** are additionally proven deterministically against the **real Uniswap v4 PositionManager + Permit2** (no mocks) in [`test/HarborConcentrated.t.sol`](test/HarborConcentrated.t.sol): real-Permit2 mint, a real swap pushing the position out of range → single-sided → clean park-burn, full park→activate lifecycle, hook gating, plus failure + fuzz flows (16 tests).

Read the state yourself: `cast call 0xD924786388f49fB67B6ceD065D3291c156ac16Ea "currentMode()(uint8)"` on Unichain Sepolia (`0` = AT SEA / ACTIVE, `1` = IN HARBOR / PARKED).

### The stale-oracle fix, verified live

User entry/exit must never be frozen by an operator-fed oracle going quiet. Deposit/withdraw no longer enforce oracle staleness (withdraw needs no price at all — it is pure pro-rata); the freshness guard remains exactly where it matters, on the regime switches. Proven on the live vault by temporarily setting `maxOracleAge = 1s`:

- `deposit(…)` while the oracle is "stale" → **succeeds** (the original bug reverted `StaleOracle` here).
- `withdraw(…)` while "stale" → **succeeds** (pro-rata redemption, price-independent).
- `activate()` while "stale" → **reverts `0x88cce429` `StaleOracle`** — the switch guard is intact.

---

## Repository

```
src/        HarborVault, HarborHook, HarborReactive, HarborCallback, HarborLendingVault, PriceEmitter
test/       67 Foundry tests: unit, hero journeys (storm narrative), invariant fuzz
script/     Deploy (Unichain), DeployReactive + DeployEmitter, SeedDeposit, SimulateStorm
dashboard/  React + Vite + viem dashboard — every number is a live on-chain read across 3 chains
docs/       problem, mechanics, architecture, reactive integration, business & risk, prior art
```

## Run it

```sh
forge test                      # 64/64 green: unit + journeys + invariants
forge test --match-test journey_storm -vv   # the storm narrative with real numbers

cd dashboard && npm i && npm run dev        # live dashboard (reads Unichain + Sepolia + Lasna)
```

The demo's volatility replays the **real percentage path of the Aug 5, 2024 ETH crash** (yen-carry unwind: $3,050 → $2,150 → $2,400; BIS Bulletin 90), anchored to the live feed price — no invented price action.

## Business model

A **performance fee (10%) charged only on net-yield uplift versus an on-chain passive-LP benchmark** the vault logs at every state switch (`passiveValueE8`, evolved as `V·√(p₁/p₀)` — the standard full-range CPMM result). No swap surcharge, no token. If Harbor doesn't beat passive LPing, it earns nothing.

## Team

harystyleseze · Promise Jonah — UHI9.
