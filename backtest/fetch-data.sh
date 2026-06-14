#!/usr/bin/env bash
# Re-fetch the REAL hourly ETH/USDC market data the backtest runs on.
# Source: Binance public data dumps (https://data.binance.vision) — real OHLCV + quote volume,
# no API key, deep history, reproducible. Files are committed under data/ so the backtest is
# verifiable offline; this script only re-downloads them.
set -euo pipefail
cd "$(dirname "$0")/data"

# window (YYYY-MM) : regime label
WINDOWS=(
  "2024-08:tail-crash"          # Aug 2024 yen-carry unwind: fast ~31% peak-to-trough crash
  "2022-11:ftx-sustained"       # Nov 2022 FTX collapse: sustained multi-day grind down
  "2023-03:usdc-depeg-vshape"   # Mar 2023 USDC depeg/banking: sharp dip then V-recovery (whipsaw)
  "2024-06:choppy-range"        # Jun 2024 sideways chop: low volatility (where Harbor should LOSE)
)

for w in "${WINDOWS[@]}"; do
  m="${w%%:*}"; label="${w#*:}"
  url="https://data.binance.vision/data/spot/monthly/klines/ETHUSDT/1h/ETHUSDT-1h-$m.zip"
  echo "fetching $label ($m)…"
  for attempt in 1 2 3 4 5; do
    if curl -s --max-time 120 -o _t.zip "$url" && [ -s _t.zip ] && unzip -o -q _t.zip -d . 2>/dev/null; then
      mv "ETHUSDT-1h-$m.csv" "$label-$m.csv"
      echo "  $(wc -l < "$label-$m.csv" | tr -d ' ') hourly bars"
      rm -f _t.zip; break
    fi
    echo "  attempt $attempt failed, retrying…"; rm -f _t.zip; sleep 8
  done
done
echo "done."
