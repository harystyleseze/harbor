import { useState } from "react";
import { parseUnits } from "viem";
import type { Address } from "viem";
import { erc20Abi, vaultAbi } from "../lib/abi";
import { ADDR, unichainSepolia } from "../lib/config";
import { ensureChain, getWalletClient, unichainClient, waitForSuccess } from "../lib/clients";
import { TxLinks } from "./TxLinks";
import type { TxEntry } from "./TxLinks";
import type { HarborState } from "../hooks/useHarborState";

const A = ADDR.unichain;

export function ActionPanel({
  state,
  account,
  onDone,
}: {
  state: Partial<HarborState>;
  account: Address | null;
  onDone: () => void;
}) {
  const [weth, setWeth] = useState("0.001");
  const [usdc, setUsdc] = useState("2");
  const [sharesPct, setSharesPct] = useState("100");
  const [busy, setBusy] = useState<string | null>(null);
  const [note, setNote] = useState<string | null>(null);
  const [txs, setTxs] = useState<TxEntry[]>([]);

  // track a real tx: link it the moment it's submitted, mark it once mined
  function trackPending(label: string, hash: string) {
    setTxs((prev) => [...prev, { label, hash, status: "pending", chain: "unichain" }]);
  }
  function trackConfirmed(hash: string) {
    setTxs((prev) => prev.map((t) => (t.hash === hash ? { ...t, status: "confirmed" } : t)));
  }

  async function run(label: string, fn: () => Promise<void>) {
    setBusy(label);
    setNote(null);
    setTxs([]);
    try {
      await fn();
      setNote(`${label} confirmed on-chain ✓`);
      onDone();
    } catch (e: any) {
      // leave the links visible for diagnosis; flag anything still unconfirmed
      setTxs((prev) => prev.map((t) => (t.status === "pending" ? { ...t, status: "failed" } : t)));
      setNote(e?.shortMessage ?? e?.message ?? `${label} failed`);
    } finally {
      setBusy(null);
    }
  }

  async function deposit() {
    if (!account) return;
    await run("deposit", async () => {
      await ensureChain(unichainSepolia);
      const wallet = getWalletClient(unichainSepolia)!;
      const wethIn = parseUnits(weth || "0", 18);
      const usdcIn = parseUnits(usdc || "0", 6);

      // approvals only when the live allowance is short
      for (const [token, amt] of [
        [A.weth, wethIn],
        [A.usdc, usdcIn],
      ] as const) {
        if (amt === 0n) continue;
        const allowance = await unichainClient.readContract({
          address: token as Address,
          abi: erc20Abi,
          functionName: "allowance",
          args: [account, A.vault as Address],
        });
        if (allowance < amt) {
          const h = await wallet.writeContract({
            address: token as Address,
            abi: erc20Abi,
            functionName: "approve",
            args: [A.vault as Address, amt],
            account,
          });
          trackPending(token === A.weth ? "approve WETH" : "approve USDC", h);
          await waitForSuccess(unichainClient, h);
          trackConfirmed(h);
        }
      }

      const h = await wallet.writeContract({
        address: A.vault as Address,
        abi: vaultAbi,
        functionName: "deposit",
        args: [wethIn, usdcIn],
        account,
      });
      trackPending("deposit", h);
      await waitForSuccess(unichainClient, h);
      trackConfirmed(h);
    });
  }

  async function withdraw() {
    if (!account || !state.userShares) return;
    await run("withdraw", async () => {
      await ensureChain(unichainSepolia);
      const wallet = getWalletClient(unichainSepolia)!;
      const pct = BigInt(Math.min(100, Math.max(1, Number(sharesPct) || 100)));
      const shares = (state.userShares! * pct) / 100n;
      const h = await wallet.writeContract({
        address: A.vault as Address,
        abi: vaultAbi,
        functionName: "withdraw",
        args: [shares],
        account,
      });
      trackPending("withdraw", h);
      await waitForSuccess(unichainClient, h);
      trackConfirmed(h);
    });
  }

  return (
    <section className="panel brass-rim px-5 py-4">
      <p className="label mb-3">moor your capital</p>

      <div className="flex flex-col gap-2">
        <div className="flex gap-2">
          <div className="flex-1">
            <p className="label mb-1">WETH</p>
            <input value={weth} onChange={(e) => setWeth(e.target.value)} placeholder="0.0" />
          </div>
          <div className="flex-1">
            <p className="label mb-1">USDC</p>
            <input value={usdc} onChange={(e) => setUsdc(e.target.value)} placeholder="0.0" />
          </div>
        </div>
        <button className="btn" onClick={deposit} disabled={!account || !!busy}>
          {busy === "deposit" ? "depositing…" : "Deposit"}
        </button>
        {account && (
          <p className="label">
            wallet: {(Number(state.userWeth ?? 0n) / 1e18).toFixed(4)} WETH ·{" "}
            {(Number(state.userUsdc ?? 0n) / 1e6).toFixed(2)} USDC
          </p>
        )}
      </div>

      <div className="mt-5 flex flex-col gap-2 border-t border-ink-700 pt-4">
        <div className="flex items-end gap-2">
          <div className="flex-1">
            <p className="label mb-1">withdraw % of your shares</p>
            <input value={sharesPct} onChange={(e) => setSharesPct(e.target.value)} placeholder="100" />
          </div>
          <button
            className="btn"
            onClick={withdraw}
            disabled={!account || !!busy || !state.userShares || state.userShares === 0n}
          >
            {busy === "withdraw" ? "withdrawing…" : "Withdraw"}
          </button>
        </div>
      </div>

      {note && <p className="mt-3 text-xs text-brass-300">{note}</p>}
      <TxLinks txs={txs} />
      {!account && <p className="mt-3 text-xs text-mist">connect a wallet to deposit or withdraw</p>}
    </section>
  );
}
