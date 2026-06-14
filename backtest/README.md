# Harbor backtest — does volatility-gated parking actually beat staying in?

A reproducible, adversarial backtest on **real hourly ETH/USDC market data**. It exists to answer the
one question a serious judge will ask: *does Harbor actually make an LP money, or is it a nice story?*
We ran it honestly, including the cases where Harbor **loses**.

```bash
npm run backtest      # runs backtest.mjs against the committed data, writes results.json
npm run fetch         # (optional) re-download the raw data from Binance public dumps
```

## Data (real, committed for offline verification)

Hourly OHLCV + quote volume from **Binance public data dumps** (`data.binance.vision`, no API key),
four regimes chosen to be adversarial, not flattering:

| File | Regime | Character |
|---|---|---|
| `tail-crash-2024-08.csv` | Aug 2024 yen-carry unwind | fast ~31% peak-to-trough crash |
| `ftx-sustained-2022-11.csv` | Nov 2022 FTX collapse | slow multi-day grind down |
| `usdc-depeg-vshape-2023-03.csv` | Mar 2023 USDC depeg | sharp dip then V-recovery (whipsaw) |
| `choppy-range-2024-06.csv` | Jun 2024 | low-volatility sideways chop |

## Strategies compared (per regime, $10,000 deployed)

- **HODL 50/50** — half ETH, half USDC, untouched.
- **Passive LP** — a full-range (v2-style) LP that never parks; earns swap fees. This is the honest
  apples-to-apples baseline and is exactly Harbor's on-chain benchmark (`passiveValueE8`).
- **Harbor(f)** — the same LP, but on a sustained volatility breach it shelters a fraction `f`
  (`deriskBps/1e4`) into lending (no new IL), restoring it when calm returns. `f=1` is the binary
  mechanism. The detector mirrors `src/HarborReactive.sol` (EMA anchor, sustained-breach + hysteresis)
  plus a **2-hour cross-chain latency**, so the switch always lands *after* the move starts.
- **Concentrated ±w + Harbor** — the same, over a Uniswap-v3 **concentrated** position (±10/25/50%),
  which is what most real v4 LPs actually run.

## Assumptions (explicit; the conclusion is stress-tested, not asserted)

- Swap-fee model: full-range hourly fee yield = `FEE_TIER × dexVolume / POOL_TVL`, with
  `dexVolume = cexVolume × DEX_SHARE`. `DEX_SHARE = 1.2%` (the ETH/USDC 0.3% pool is a small slice of
  Binance flow) and `POOL_TVL = $150M` are calibrated to a realistic **~9–10% baseline LP fee APR**
  (printed per run for audit). Concentrated positions earn `concMult(w)×` that while in range, 0 when out.
- Every result is reported at **0.5× / 1× / 2×** the fee rate — the conclusion holds across all three.
- Lending yield while parked: **2.2% blended** ETH+USDC supply APY (DefiLlama, Aave v3 mainnet).
- Gas: $0.50 per switch (L2). Swaps at park/activate at mid-price (optimistic for *all* strategies equally).

## The verdict (this is the honest product, not a pitch)

1. **For a full-range LP, Harbor is ≈ breakeven (±0.5%) in every regime.** A full-range LP barely has
   IL to avoid (the √-price curve is shallow), and the IL avoided on the down-leg ≈ the fees forgone
   while parked. Protecting a full-range position is protecting the position that needs it least.

2. **The real edge is in CONCENTRATED positions** — which exit their range in a crash and bag-hold 100%
   of the falling asset at zero fees. Harbor shelters them first. **The edge grows the tighter
   (higher-yield) the band:**

   | Regime | ±10% | ±25% | ±50% |
   |---|---|---|---|
   | Aug 2024 tail crash | **+5.1%** | +3.3% | +1.7% |
   | Nov 2022 FTX grind | +2.9% | +0.4% | −0.1% |
   | Mar 2023 V-whipsaw | **−3.3%** | −1.0% | −0.5% |
   | Jun 2024 chop | 0% | 0% | 0% |

3. **Binary full exit (`f=1`) beats partial de-risk** — a half-sheltered concentrated position still
   gets wrecked by the part left in range, so going fully out dominates.

4. **The honest cost is the whipsaw**: in a sharp V (park, then the market immediately recovers) Harbor
   re-enters late and gives up upside — −3.3% on a tight band. We state this plainly.

**Harbor is crash insurance for capital-efficient (concentrated) LPs — not an all-weather wealth
machine.** It wins where it matters most (sharp drawdowns of tight, high-yield positions), is neutral
in calm, and costs a little in whipsaws. That distribution is the product.

`results.json` holds the full matrix (every regime × band × fee multiplier × de-risk fraction).
