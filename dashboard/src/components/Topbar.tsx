import type { Address } from "viem";

function Dot({ ok, label }: { ok: boolean | undefined; label: string }) {
  return (
    <span className="flex items-center gap-1.5">
      <span
        className={`inline-block h-1.5 w-1.5 rounded-full ${ok ? "bg-calm" : "bg-storm"}`}
        title={ok ? "live reads OK" : "unreachable"}
      />
      <span className="label">{label}</span>
    </span>
  );
}

export function Topbar({
  account,
  onConnect,
  onDisconnect,
  onLogoClick,
  onDashboard,
  chainOk,
}: {
  account: Address | null;
  onConnect: () => void;
  onDisconnect: () => void;
  onLogoClick: () => void;
  onDashboard?: () => void;
  chainOk?: { unichain: boolean; sepolia: boolean; lasna: boolean };
}) {
  return (
    <header className="flex items-center justify-between">
      <div className="flex items-baseline gap-3">
        <h1 className="font-display text-3xl font-black tracking-tight text-foam">
          <button
            className="hover:text-brass-300"
            onClick={onLogoClick}
            title="back to the landing page"
          >
            Harbor<span className="text-brass-400">.</span>
          </button>
        </h1>
        <p className="hidden font-display text-sm italic text-mist sm:block">
          liquidity that knows when <span className="text-brass-300">not</span> to provide
        </p>
      </div>
      <div className="flex items-center gap-5">
        <div className="hidden items-center gap-4 md:flex">
          <Dot ok={chainOk?.unichain} label="Unichain" />
          <Dot ok={chainOk?.sepolia} label="Sepolia" />
          <Dot ok={chainOk?.lasna} label="Lasna" />
        </div>
        {account && onDashboard && (
          <button className="btn-ghost" onClick={onDashboard}>
            Dashboard →
          </button>
        )}
        {account ? (
          <span className="flex items-center gap-2">
            <span className="readout rounded border border-ink-600 px-3 py-1.5 text-xs text-mist">
              {account.slice(0, 6)}…{account.slice(-4)}
            </span>
            <button
              className="readout rounded border border-ink-600 px-2 py-1.5 text-xs text-mist hover:border-brass-400 hover:text-brass-300"
              onClick={onDisconnect}
              title="disconnect wallet"
            >
              disconnect
            </button>
          </span>
        ) : (
          <button className="btn" onClick={onConnect}>
            Connect wallet
          </button>
        )}
      </div>
    </header>
  );
}
