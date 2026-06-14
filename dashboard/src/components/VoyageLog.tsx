import { txUrl } from "../lib/explorers";
import type { JournalEntry } from "../hooks/useHarborState";

const tones: Record<JournalEntry["kind"], string> = {
  Parked: "text-squall",
  Activated: "text-calm",
  Deposited: "text-brass-300",
  Withdrawn: "text-mist",
};

const glyphs: Record<JournalEntry["kind"], string> = {
  Parked: "⚓",
  Activated: "⛵",
  Deposited: "▲",
  Withdrawn: "▼",
};

/** Real vault events read from Unichain Sepolia logs — nothing synthesized. */
export function VoyageLog({ journal }: { journal: JournalEntry[] }) {
  return (
    <section className="panel px-5 py-4">
      <p className="label mb-3">voyage log · vault events · Unichain Sepolia</p>
      {journal.length === 0 ? (
        <p className="text-xs text-mist">no events in the scanned window yet</p>
      ) : (
        <ul className="flex flex-col gap-2">
          {journal.map((e) => (
            <li key={e.tx + e.kind} className="flex items-center gap-3 text-sm">
              <span className={tones[e.kind]}>{glyphs[e.kind]}</span>
              <span className={`w-24 ${tones[e.kind]}`}>{e.kind}</span>
              <span className="flex-1 text-mist">{e.detail}</span>
              <a
                className="readout text-xs text-ink-600 underline-offset-2 hover:text-brass-300 hover:underline"
                href={txUrl("unichain", e.tx)}
                target="_blank"
                rel="noreferrer"
              >
                {e.tx.slice(0, 8)}…
              </a>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
