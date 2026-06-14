import { txUrl } from "../lib/explorers";
import type { ExplorerChain } from "../lib/explorers";

export interface TxEntry {
  label: string;
  hash: string;
  status: "pending" | "confirmed" | "failed";
  chain: ExplorerChain;
}

const glyph: Record<TxEntry["status"], string> = {
  pending: "⏳",
  confirmed: "✓",
  failed: "✗",
};

const tone: Record<TxEntry["status"], string> = {
  pending: "text-mist",
  confirmed: "text-calm",
  failed: "text-squall",
};

/** Real transactions sent by this panel — each links to the live explorer. */
export function TxLinks({ txs }: { txs: TxEntry[] }) {
  if (txs.length === 0) return null;
  return (
    <ul className="mt-2 flex flex-col gap-1">
      {txs.map((t) => (
        <li key={t.hash} className="flex items-center gap-2 text-xs">
          <span className={tone[t.status]}>{glyph[t.status]}</span>
          <span className="text-mist">{t.label}</span>
          <a
            className="readout text-ink-600 underline-offset-2 hover:text-brass-300 hover:underline"
            href={txUrl(t.chain, t.hash)}
            target="_blank"
            rel="noreferrer"
          >
            {t.hash.slice(0, 10)}…
          </a>
        </li>
      ))}
    </ul>
  );
}
