import { ethereumSepolia, reactiveLasna, unichainSepolia } from "./config";

export type ExplorerChain = "unichain" | "sepolia" | "lasna";

const EXPLORER: Record<ExplorerChain, string> = {
  unichain: unichainSepolia.blockExplorers.default.url,
  sepolia: ethereumSepolia.blockExplorers.default.url,
  lasna: reactiveLasna.blockExplorers.default.url,
};

/** Canonical explorer URL for a transaction — single source for every tx link in the UI. */
export function txUrl(chain: ExplorerChain, hash: string): string {
  return `${EXPLORER[chain]}/tx/${hash}`;
}
