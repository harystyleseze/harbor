import { useCallback, useEffect, useRef, useState } from "react";
import type { Address, GetContractEventsReturnType } from "viem";
import { emitterAbi, lendingAbi, rscAbi, vaultAbi, erc20Abi } from "../lib/abi";
import { ADDR } from "../lib/config";
import { lasnaClient, unichainClient } from "../lib/clients";

export interface HarborState {
  // vault (Unichain)
  mode: 0 | 1; // 0 ACTIVE, 1 PARKED
  totalValueE8: bigint;
  netYieldE8: bigint;
  passiveValueE8: bigint;
  totalSupply: bigint;
  positionLiquidity: bigint;
  lastSwitchAt: bigint;
  lastSwitchPriceE8: bigint;
  performanceFeeBps: number;
  lendWethAssets: bigint;
  lendUsdcAssets: bigint;
  localOraclePriceE8: bigint;
  // feed (Sepolia)
  feedPriceE8: bigint;
  feedOwner: Address | null;
  priceSeries: { price: number; block: bigint }[];
  // regime brain (Lasna)
  rscParked: boolean;
  breachCount: number;
  calmCount: number;
  anchorPriceE8: bigint;
  parkBps: number;
  activateBps: number;
  breachN: number;
  calmM: number;
  // user
  userShares: bigint;
  userWeth: bigint;
  userUsdc: bigint;
  // event journal (Unichain, real logs)
  journal: JournalEntry[];
  // liveness per chain
  chainOk: { unichain: boolean; sepolia: boolean; lasna: boolean };
}

export interface JournalEntry {
  kind: "Parked" | "Activated" | "Deposited" | "Withdrawn";
  block: bigint;
  tx: string;
  detail: string;
}

const A = ADDR.unichain;

async function readUnichain(account: Address | null) {
  const vault = { address: A.vault as Address, abi: vaultAbi } as const;
  const [
    mode,
    totalValueE8,
    netYieldE8,
    passiveValueE8,
    totalSupply,
    positionLiquidity,
    lastSwitchAt,
    lastSwitchPriceE8,
    performanceFeeBps,
    lwShares,
    luShares,
    oraclePrice,
  ] = await Promise.all([
    unichainClient.readContract({ ...vault, functionName: "currentMode" }),
    unichainClient.readContract({ ...vault, functionName: "totalValueE8" }),
    unichainClient.readContract({ ...vault, functionName: "netYieldVsPassiveE8" }),
    unichainClient.readContract({ ...vault, functionName: "passiveValueE8" }),
    unichainClient.readContract({ ...vault, functionName: "totalSupply" }),
    unichainClient.readContract({ ...vault, functionName: "positionLiquidity" }),
    unichainClient.readContract({ ...vault, functionName: "lastSwitchAt" }),
    unichainClient.readContract({ ...vault, functionName: "lastSwitchPriceE8" }),
    unichainClient.readContract({ ...vault, functionName: "performanceFeeBps" }),
    unichainClient.readContract({ address: A.lendWeth as Address, abi: lendingAbi, functionName: "balanceOf", args: [A.vault as Address] }),
    unichainClient.readContract({ address: A.lendUsdc as Address, abi: lendingAbi, functionName: "balanceOf", args: [A.vault as Address] }),
    unichainClient.readContract({ address: A.localOracle as Address, abi: emitterAbi, functionName: "priceE8" }),
  ]);

  const [lendWethAssets, lendUsdcAssets] = await Promise.all([
    lwShares > 0n
      ? unichainClient.readContract({ address: A.lendWeth as Address, abi: lendingAbi, functionName: "convertToAssets", args: [lwShares] })
      : Promise.resolve(0n),
    luShares > 0n
      ? unichainClient.readContract({ address: A.lendUsdc as Address, abi: lendingAbi, functionName: "convertToAssets", args: [luShares] })
      : Promise.resolve(0n),
  ]);

  let userShares = 0n;
  let userWeth = 0n;
  let userUsdc = 0n;
  if (account) {
    [userShares, userWeth, userUsdc] = await Promise.all([
      unichainClient.readContract({ ...vault, functionName: "balanceOf", args: [account] }),
      unichainClient.readContract({ address: A.weth as Address, abi: erc20Abi, functionName: "balanceOf", args: [account] }),
      unichainClient.readContract({ address: A.usdc as Address, abi: erc20Abi, functionName: "balanceOf", args: [account] }),
    ]);
  }

  return {
    mode: Number(mode) as 0 | 1,
    totalValueE8,
    netYieldE8,
    passiveValueE8,
    totalSupply,
    positionLiquidity: BigInt(positionLiquidity),
    lastSwitchAt: BigInt(lastSwitchAt),
    lastSwitchPriceE8,
    performanceFeeBps: Number(performanceFeeBps),
    lendWethAssets,
    lendUsdcAssets,
    localOraclePriceE8: oraclePrice,
    userShares,
    userWeth,
    userUsdc,
  };
}

// Unichain Sepolia mints ~10 blocks/second, and public RPCs cap eth_getLogs ranges, so the
// journal scans incrementally: a trailing window on first load, then only new blocks per poll.
const JOURNAL_CHUNK = 9_000n;
const JOURNAL_INITIAL_WINDOW = 45_000n; // ~75 minutes of Unichain Sepolia blocks
let journalScannedTo = 0n;
let journalCache: JournalEntry[] = [];

async function readJournal(): Promise<JournalEntry[]> {
  const latest = await unichainClient.getBlockNumber();
  let from =
    journalScannedTo > 0n
      ? journalScannedTo + 1n
      : latest > JOURNAL_INITIAL_WINDOW
        ? latest - JOURNAL_INITIAL_WINDOW
        : 0n;
  const logs: GetContractEventsReturnType<typeof vaultAbi> = [];
  while (from <= latest) {
    const to = from + JOURNAL_CHUNK > latest ? latest : from + JOURNAL_CHUNK;
    logs.push(
      ...(await unichainClient.getContractEvents({
        address: A.vault as Address,
        abi: vaultAbi,
        fromBlock: from,
        toBlock: to,
      })),
    );
    from = to + 1n;
  }
  journalScannedTo = latest;
  const fresh = logs
    .map((l): JournalEntry | null => {
      const args = l.args as Record<string, bigint>;
      if (l.eventName === "Parked")
        return { kind: "Parked", block: l.blockNumber!, tx: l.transactionHash!, detail: `sheltered at $${fmtE8(args.priceE8)}` };
      if (l.eventName === "Activated")
        return { kind: "Activated", block: l.blockNumber!, tx: l.transactionHash!, detail: `deployed at $${fmtE8(args.priceE8)}` };
      if (l.eventName === "Deposited")
        return { kind: "Deposited", block: l.blockNumber!, tx: l.transactionHash!, detail: `+$${fmtE8(args.valueE8)}` };
      if (l.eventName === "Withdrawn")
        return { kind: "Withdrawn", block: l.blockNumber!, tx: l.transactionHash!, detail: `${(Number(args.shares) / 1e18).toFixed(2)} shares out` };
      return null;
    })
    .filter((x): x is JournalEntry => x !== null);
  journalCache = [...fresh, ...journalCache]
    .sort((a, b) => (a.block < b.block ? 1 : -1))
    .slice(0, 12);
  return journalCache;
}

// The live demo's feed is the Lasna-native emitter (same-chain → the RSC reacts in seconds). The
// Ethereum reference feed + its cross-chain RSC stay live as the headline proof (see README).
async function readSepolia() {
  const emitter = { address: ADDR.lasna.emitter as Address, abi: emitterAbi } as const;
  const [price, owner, latest] = await Promise.all([
    lasnaClient.readContract({ ...emitter, functionName: "priceE8" }),
    lasnaClient.readContract({ ...emitter, functionName: "owner" }),
    lasnaClient.getBlockNumber(),
  ]);
  const from = latest > 5_000n ? latest - 5_000n : 0n;
  let priceSeries: { price: number; block: bigint }[] = [];
  try {
    const logs = await lasnaClient.getContractEvents({
      ...emitter,
      eventName: "PriceUpdated",
      fromBlock: from,
      toBlock: latest,
    });
    priceSeries = logs.map((l) => ({
      price: Number((l.args as { priceE8: bigint }).priceE8) / 1e8,
      block: l.blockNumber!,
    }));
  } catch {
    // some Lasna RPCs limit getLogs; the live price still renders, the chart just stays sparse
  }
  return { feedPriceE8: price, feedOwner: owner as Address, priceSeries };
}

async function readLasna() {
  const rsc = { address: ADDR.lasna.rsc as Address, abi: rscAbi } as const;
  const [parked, breachCount, calmCount, anchor, parkBps, activateBps, breachN, calmM] = await Promise.all([
    lasnaClient.readContract({ ...rsc, functionName: "parked" }),
    lasnaClient.readContract({ ...rsc, functionName: "breachCount" }),
    lasnaClient.readContract({ ...rsc, functionName: "calmCount" }),
    lasnaClient.readContract({ ...rsc, functionName: "anchorPriceE8" }),
    lasnaClient.readContract({ ...rsc, functionName: "parkThresholdBps" }),
    lasnaClient.readContract({ ...rsc, functionName: "activateThresholdBps" }),
    lasnaClient.readContract({ ...rsc, functionName: "breachObservations" }),
    lasnaClient.readContract({ ...rsc, functionName: "calmObservations" }),
  ]);
  return {
    rscParked: parked,
    breachCount: Number(breachCount),
    calmCount: Number(calmCount),
    anchorPriceE8: anchor,
    parkBps: Number(parkBps),
    activateBps: Number(activateBps),
    breachN: Number(breachN),
    calmM: Number(calmM),
  };
}

export function fmtE8(v: bigint | undefined, digits = 2): string {
  if (v === undefined) return "—";
  const neg = v < 0n;
  const abs = neg ? -v : v;
  const num = Number(abs) / 1e8;
  return `${neg ? "−" : ""}${num.toLocaleString(undefined, { minimumFractionDigits: digits, maximumFractionDigits: digits })}`;
}

export function useHarborState(account: Address | null, pollMs = 10_000) {
  const [state, setState] = useState<Partial<HarborState>>({
    chainOk: { unichain: false, sepolia: false, lasna: false },
  });
  const busy = useRef(false);

  const refresh = useCallback(async () => {
    if (busy.current) return;
    busy.current = true;
    const ok = { unichain: false, sepolia: false, lasna: false };
    const patch: Partial<HarborState> = {};
    const [uni, journal, sep, las] = await Promise.allSettled([
      readUnichain(account),
      readJournal(),
      readSepolia(),
      readLasna(),
    ]);
    if (uni.status === "fulfilled") {
      Object.assign(patch, uni.value);
      ok.unichain = true;
    }
    if (journal.status === "fulfilled") patch.journal = journal.value;
    if (sep.status === "fulfilled") {
      Object.assign(patch, sep.value);
      ok.sepolia = true;
    }
    if (las.status === "fulfilled") {
      Object.assign(patch, las.value);
      ok.lasna = true;
    }
    patch.chainOk = ok;
    setState((s) => ({ ...s, ...patch }));
    busy.current = false;
  }, [account]);

  useEffect(() => {
    refresh();
    const id = setInterval(refresh, pollMs);
    return () => clearInterval(id);
  }, [refresh, pollMs]);

  return { state, refresh };
}
