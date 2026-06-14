# 03 — Architecture

## Three chains, one mechanism

```
ETHEREUM SEPOLIA (origin)        REACTIVE LASNA (decision)         UNICHAIN SEPOLIA (execution)
PriceEmitter                     HarborReactive (RSC)              HarborHook  ── gates pool liquidity
  emits PriceUpdated ──events──►   rolling anchor (EMA)            HarborVault ── the capital
                                   sustained-breach counting   ┌──►  park():    burn v4 position → lend both assets
                                   hysteresis re-entry         │     activate(): redeem lending → mint v4 position
                                   emit Callback ──────────────┘     (local price re-confirm + dwell before either)
                                   (via callback proxy,              HarborLendingVault ×2 (ERC-4626)
                                    rvmIdOnly authorization)         PoolManager / PositionManager (Uniswap v4)
```

## Contracts

| Contract | LOC | Responsibility |
|---|---|---|
| `HarborVault` | ~480 | Shares (ERC-20), deposit/withdraw, the ACTIVE/PARKED switch, v4 position lifecycle via PositionManager (+ Permit2), lending integration, passive-LP benchmark, performance fee, all guards |
| `HarborHook` | ~120 | v4 hook: `beforeAddLiquidity`/`beforeRemoveLiquidity` revert unless the vault raised its operation flag → all pool liquidity is vault-owned, so vault accounting is exact |
| `HarborReactive` | ~160 | The regime detector on Reactive Network (see [04](04-reactive-integration.md)) |
| `HarborCallback` | ~40 | `rvmIdOnly`-gated relay: Reactive proxy → `vault.park()/activate()` |
| `HarborLendingVault` | ~90 | Real ERC-4626 single-asset vault; testnet stand-in for Morpho (verified absent on Unichain Sepolia); transparent `fundYield` |
| `PriceEmitter` | ~50 | Price event source (origin chain) and local oracle (destination chain); operator-fed for the demo, replaced by a production feed on mainnet |

## Key design decisions

- **Vault-owned liquidity** (enforced by the hook): one position, exact accounting, no per-LP IL bookkeeping.
- **Permit2 settlement**: the production v4 `PositionManager` pulls funds via `permit2.transferFrom` — the vault grants both the ERC-20 allowance to Permit2 and Permit2's internal allowance for the PositionManager at construction. (Discovered live: an earlier deployment failed exactly here; the fix is verified by `eth_call` simulation of the full callback path against the live chain before any Reactive trigger.)
- **Two single-asset lending legs, never a swap**: parking holds both assets — no forced selling at the bottom, no slippage cost, no dependence on crash-time pool liquidity.
- **Defense in depth on the switch**: Reactive proposes (sustained breach), the vault verifies (local oracle deviation vs last switch price, staleness-checked) and rate-limits (dwell).
- **Genesis alignment**: the RSC constructor takes `initialParked` so the detector starts in the same state as the vault (vault deploys PARKED; first transition is a real cross-chain ACTIVATE).

## Verification surface

- 64 Foundry tests: unit suites per contract, two narrative journey tests (the storm), and 3 handler-based invariants (~95k randomized calls each): share solvency, mode exclusivity (never in both venues), no value conjuring. The invariant suite caught a real bug pre-deploy (stale position id after full withdrawal + park).
- Live testnet deployment with the full cross-chain pipeline; every address in the [root README](../README.md) is explorer-verifiable.
- The dashboard renders **only** contract reads and event logs from the three chains — zero synthesized display data.
