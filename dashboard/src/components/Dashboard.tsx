import type { Address } from "viem";
import type { HarborState } from "../hooks/useHarborState";
import { Topbar } from "./Topbar";
import { Hero } from "./Hero";
import { HowToRead } from "./HowToRead";
import { ValueStrip } from "./ValueStrip";
import { PriceChart } from "./PriceChart";
import { ActionPanel } from "./ActionPanel";
import { OperatorPanel } from "./OperatorPanel";
import { VoyageLog } from "./VoyageLog";

export function Dashboard({
  state,
  account,
  refresh,
  onConnect,
  onDisconnect,
  onLogoClick,
}: {
  state: Partial<HarborState>;
  account: Address | null;
  refresh: () => void;
  onConnect: () => void;
  onDisconnect: () => void;
  onLogoClick: () => void;
}) {
  const isOperator =
    !!account && !!state.feedOwner && account.toLowerCase() === state.feedOwner.toLowerCase();

  return (
    <div className="mx-auto flex min-h-full max-w-6xl flex-col gap-5 px-5 py-6">
      <Topbar
        account={account}
        onConnect={onConnect}
        onDisconnect={onDisconnect}
        onLogoClick={onLogoClick}
        chainOk={state.chainOk}
      />
      <Hero state={state} />
      <HowToRead state={state} />
      <ValueStrip state={state} account={account} />
      <div className="grid gap-5 lg:grid-cols-[1.6fr_1fr]">
        <div className="flex flex-col gap-5">
          <PriceChart state={state} />
          <VoyageLog journal={state.journal ?? []} />
        </div>
        <div className="flex flex-col gap-5">
          <ActionPanel state={state} account={account} onDone={refresh} />
          {isOperator && <OperatorPanel state={state} onDone={refresh} />}
        </div>
      </div>
      <footer className="label pb-2 pt-4 text-center">
        Harbor · Unichain Sepolia ·
        Ethereum Sepolia · Reactive Lasna
      </footer>
    </div>
  );
}
