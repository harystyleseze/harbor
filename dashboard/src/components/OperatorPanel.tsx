import { useEffect, useState } from "react";
import type { Address } from "viem";
import { emitterAbi } from "../lib/abi";
import { ADDR, AUG_2024_REPLAY, reactiveLasna, unichainSepolia } from "../lib/config";
import {
  ensureChain,
  getWalletClient,
  lasnaClient,
  unichainClient,
  waitForSuccess,
} from "../lib/clients";
import { TxLinks } from "./TxLinks";
import type { TxEntry } from "./TxLinks";
import type { HarborState } from "../hooks/useHarborState";

/**
 * Operator panel (feed owner only). Drives the live demo by pushing prices to the on-chain feeds.
 *
 * Two guardrails make the cross-chain demo reliable rather than finicky:
 *  • Context-gating — only the action valid for the CURRENT state is offered (storm legs when AT SEA,
 *    "return to calm" when IN HARBOR). This structurally prevents pushing a storm while already parked,
 *    which would drift the detector's anchor and make the calm target a moving target.
 *  • Pending lock — after one push the panel locks and shows the cross-chain message in flight, until
 *    the vault actually flips (or a long timeout). Forces push-once-then-wait; no queue thrash.
 */
export function OperatorPanel({
  state,
  onDone,
}: {
  state: Partial<HarborState>;
  onDone: () => void;
}) {
  const [busy, setBusy] = useState<string | null>(null);
  const [note, setNote] = useState<string | null>(null);
  const [txs, setTxs] = useState<TxEntry[]>([]);
  // a switch we've triggered and are waiting to land cross-chain; `target` is the expected vault mode
  const [pending, setPending] = useState<{ target: number; label: string } | null>(null);

  const startPrice = state.anchorPriceE8 ?? 0n;
  const known = state.mode !== undefined;
  const parked = state.mode === 1;
  const n = state.breachN ?? 3;

  // clear the pending lock once the vault actually reaches the expected state
  useEffect(() => {
    if (pending && state.mode === pending.target) {
      setPending(null);
      setNote(`✓ ${pending.label} confirmed on-chain — the vault flipped, no one touching it.`);
    }
  }, [state.mode, pending]);

  // safety release so a stalled Lasna ingestion never locks the operator out forever
  useEffect(() => {
    if (!pending) return;
    const id = setTimeout(() => {
      setPending(null);
      setNote("still pending — Lasna ingestion is lagging. You can wait, or push again to retry.");
    }, 10 * 60 * 1000);
    return () => clearTimeout(id);
  }, [pending]);

  // Push a price level to BOTH on-chain sources so a switch can actually complete:
  //  1. the local Unichain oracle — the vault's defense-in-depth re-confirmation reads this;
  //  2. the Lasna-native feed `times` times — what the Reactive Smart Contract subscribes to
  //     (same-chain → it reacts in seconds, then fires the cross-chain callback to Unichain).
  async function push(label: string, priceE8: bigint, times: number, target: number) {
    setBusy(label);
    setNote(null);
    setTxs([]);
    try {
      // 1) local Unichain oracle (one push sets the level the vault re-confirms against)
      await ensureChain(unichainSepolia);
      const uni = getWalletClient(unichainSepolia)!;
      const [op] = await uni.getAddresses();
      const lh = await uni.writeContract({
        address: ADDR.unichain.localOracle as Address,
        abi: emitterAbi,
        functionName: "pushPrice",
        args: [priceE8],
        account: op,
        gas: 200_000n, // explicit: wallet gas estimation on these chains under-estimates → OOG
      });
      setTxs((prev) => [...prev, { label: "local oracle (Unichain)", hash: lh, status: "pending", chain: "unichain" }]);
      await waitForSuccess(unichainClient, lh);
      setTxs((prev) => prev.map((t) => (t.hash === lh ? { ...t, status: "confirmed" } : t)));

      // 2) Lasna-native feed — sustained prints the Reactive detector reacts to same-chain
      await ensureChain(reactiveLasna);
      const las = getWalletClient(reactiveLasna)!;
      const [op2] = await las.getAddresses();
      for (let i = 0; i < times; i++) {
        const h = await las.writeContract({
          address: ADDR.lasna.emitter as Address,
          abi: emitterAbi,
          functionName: "pushPrice",
          args: [priceE8],
          account: op2,
          gas: 200_000n, // explicit: Lasna gas estimation under-estimates pushPrice → OOG (was 29335)
        });
        setTxs((prev) => [
          ...prev,
          { label: `feed print ${i + 1}/${times}`, hash: h, status: "pending", chain: "lasna" },
        ]);
        await waitForSuccess(lasnaClient, h);
        setTxs((prev) => prev.map((t) => (t.hash === h ? { ...t, status: "confirmed" } : t)));
      }
      // success → enter the pending-lock until the vault flips
      setPending({ target, label });
      onDone();
    } catch (e: any) {
      setTxs((prev) => prev.map((t) => (t.status === "pending" ? { ...t, status: "failed" } : t)));
      setNote(e?.shortMessage ?? e?.message ?? "push failed");
    } finally {
      setBusy(null);
    }
  }

  const locked = !!busy || !!pending;

  return (
    <section className="panel px-5 py-4">
      <p className="label mb-1">operator · live switch</p>
      <p className="mb-3 text-[11px] leading-relaxed text-mist">
        push real prices to the on-chain feeds and let the cross-chain detector flip the vault. Only
        the move that makes sense for the current state is offered — one action at a time, then wait
        for it to land.
      </p>

      {pending ? (
        <div className="rounded border border-ink-600 bg-ink-950/60 px-4 py-4 text-center">
          <p className="readout text-sm text-brass-300">⏳ {pending.label} — switch pending</p>
          <p className="mt-2 text-[11px] leading-relaxed text-mist">
            the Reactive contract is reacting on <span className="text-foam">Lasna</span> and firing
            the cross-chain callback to <span className="text-foam">Unichain</span>. No keeper, no bot.
            Lands in ~1 min. The banner will flip on its own.
          </p>
        </div>
      ) : !known ? (
        <p className="text-xs text-mist">reading the vault…</p>
      ) : parked ? (
        <div className="flex flex-col gap-2">
          <button
            className="btn-ghost text-left"
            disabled={locked || startPrice === 0n}
            onClick={() => push("return to calm", startPrice, (state.calmM ?? 3) + 1, 0)}
          >
            {busy === "return to calm"
              ? "emitting…"
              : `return to calm — price → anchor $${(Number(startPrice) / 1e8).toFixed(0)} (re-activates → AT SEA)`}
          </button>
          <p className="text-[11px] text-mist">
            IN HARBOR now. Returning the price to the calm anchor drives the cross-chain re-activation.
          </p>
        </div>
      ) : (
        <div className="flex flex-col gap-2">
          <p className="label">storm replay · real Aug 5, 2024 path (parks → IN HARBOR)</p>
          {AUG_2024_REPLAY.map((leg) => {
            const target = (startPrice * BigInt(Math.round(leg.factor * 10_000))) / 10_000n;
            const devPct = (1 - leg.factor) * 100;
            const parkPct = (state.parkBps ?? 500) / 100;
            const triggers = devPct >= parkPct;
            return (
              <button
                key={leg.label}
                className={`btn-ghost flex items-center justify-between text-left ${triggers ? "" : "opacity-60"}`}
                disabled={locked || startPrice === 0n}
                onClick={() => push(leg.label, target, n, 1)}
                title={triggers ? "crosses the storm threshold → parks" : "below the storm threshold → no park (the slide before the crash)"}
              >
                <span>{busy === leg.label ? "emitting…" : leg.label}</span>
                <span className={`readout text-[11px] ${triggers ? "text-squall" : "text-mist"}`}>
                  −{devPct.toFixed(1)}% {triggers ? "· parks" : "· below 5%"}
                </span>
              </button>
            );
          })}
          <p className="text-[11px] text-mist">
            each leg pushes the local oracle + {n} feed events; the detector ignores single prints by design.
            A leg only parks if its deviation crosses the {(state.parkBps ?? 500) / 100}% storm threshold —
            the "slide" leg is intentionally below it (the calm before the crash).
          </p>
        </div>
      )}

      {note && <p className="mt-3 text-xs text-brass-300">{note}</p>}
      <TxLinks txs={txs} />
    </section>
  );
}
