import type { Address } from "viem";
import type { HarborState } from "../hooks/useHarborState";
import { fmtE8 } from "../hooks/useHarborState";

function Cell({ label, value, tone }: { label: string; value: string; tone?: string }) {
  return (
    <div className="panel flex-1 px-5 py-4">
      <p className="label">{label}</p>
      <p className={`readout mt-1.5 text-xl ${tone ?? "text-foam"}`}>{value}</p>
    </div>
  );
}

export function ValueStrip({
  state,
  account,
}: {
  state: Partial<HarborState>;
  account: Address | null;
}) {
  const userValueE8 =
    state.userShares && state.totalSupply && state.totalSupply > 0n && state.totalValueE8
      ? (state.userShares * state.totalValueE8) / state.totalSupply
      : 0n;

  const net = state.netYieldE8;
  const netTone = net === undefined ? undefined : net >= 0n ? "text-calm" : "text-storm";

  const parkedDetail =
    state.mode === 1 && state.lendWethAssets !== undefined && state.lendUsdcAssets !== undefined
      ? `${(Number(state.lendWethAssets) / 1e18).toFixed(4)} WETH + ${(Number(state.lendUsdcAssets) / 1e6).toFixed(2)} USDC lent`
      : state.mode === 0 && state.positionLiquidity !== undefined
        ? `v4 position liquidity ${state.positionLiquidity.toString()}`
        : "—";

  return (
    <section className="flex flex-col gap-3">
      <div className="flex flex-wrap gap-3">
        <Cell label="vault value" value={state.totalValueE8 !== undefined ? `$${fmtE8(state.totalValueE8)}` : "—"} />
        <Cell
          label="net yield vs passive LP"
          value={net !== undefined ? `${net >= 0n ? "+" : ""}$${fmtE8(net)}` : "—"}
          tone={netTone}
        />
        <Cell
          label="passive-LP benchmark"
          value={state.passiveValueE8 !== undefined ? `$${fmtE8(state.passiveValueE8)}` : "—"}
        />
        <Cell
          label={account ? "your position" : "your position (connect)"}
          value={account ? `$${fmtE8(userValueE8)}` : "—"}
        />
        <Cell
          label="performance fee"
          value={state.performanceFeeBps !== undefined ? `${state.performanceFeeBps / 100}% of uplift` : "—"}
        />
      </div>
      <p className="label pl-1">{parkedDetail}</p>
    </section>
  );
}
