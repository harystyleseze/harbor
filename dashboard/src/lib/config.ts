import { defineChain } from "viem";

/**
 * Live deployment addresses — every value verified on-chain.
 * NOTE: the demo deployer produced identical CREATE addresses on different chains
 * (same nonce), so addresses are scoped strictly per-chain here.
 */
export const unichainSepolia = defineChain({
  id: 1301,
  name: "Unichain Sepolia",
  nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 },
  rpcUrls: {
    default: {
      http: [
        "https://unichain-sepolia.drpc.org",
        "https://1301.rpc.thirdweb.com",
        "https://sepolia.unichain.org",
      ],
    },
  },
  blockExplorers: {
    default: { name: "Uniscan", url: "https://sepolia.uniscan.xyz" },
  },
  testnet: true,
});

export const ethereumSepolia = defineChain({
  id: 11155111,
  name: "Ethereum Sepolia",
  nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 },
  rpcUrls: {
    default: {
      http: [
        "https://ethereum-sepolia-rpc.publicnode.com",
        "https://rpc.sepolia.org",
      ],
    },
  },
  blockExplorers: {
    default: { name: "Etherscan", url: "https://sepolia.etherscan.io" },
  },
  testnet: true,
});

export const reactiveLasna = defineChain({
  id: 5318007,
  name: "Reactive Lasna",
  nativeCurrency: { name: "React", symbol: "REACT", decimals: 18 },
  rpcUrls: { default: { http: ["https://lasna-rpc.rnk.dev/"] } },
  blockExplorers: {
    default: { name: "Reactscan", url: "https://lasna.reactscan.net" },
  },
  testnet: true,
});

// Redeployed Jun 10: CONCENTRATED ±25% position (the backtest-proven config) on the stale-oracle-fixed vault.
export const ADDR = {
  unichain: {
    vault: "0xD924786388f49fB67B6ceD065D3291c156ac16Ea",
    hook: "0x982a3Ff3EeB7D6a59D4046741482399BD9862A00",
    callback: "0xcB5Ccb6644365C463B14CDFFB922Ffe4226d7b50",
    localOracle: "0x99474f23b9D92143797Aa108Ef81D24C1Ff835d7",
    lendWeth: "0xd0A51e68C19Db18Af64808b46997B510dD284F7d",
    lendUsdc: "0x4d06194A94C0F3CDBfF2bBDd3961b274057e1c2F",
    weth: "0x4200000000000000000000000000000000000006",
    usdc: "0x31d0220469e10c4E71834a79b1f276d740d3768F",
  },
  sepolia: {
    // The Ethereum reference feed + the RSC that watches it cross-chain (0x2F37…a7A7) remain live and
    // their park/activate txs are the headline proof in the README. The interactive dashboard below
    // drives through the Lasna-native fast path so live switches land in seconds (Sepolia→Lasna
    // ingestion lags); same contract logic, same cross-chain callback to Unichain.
    emitter: "0x4d06194A94C0F3CDBfF2bBDd3961b274057e1c2F",
    rsc: "0x2F37086Bc5D0308FCb7BC9db51cb065a3B80a7A7",
  },
  lasna: {
    // Lasna-native fast path the live demo uses: a price feed on Lasna + an RSC watching it same-chain.
    emitter: "0x19e87B704953CD06206DaBD97b4C4d119fA126Ab",
    rsc: "0xE1813fd3FF6B95156e9dB96b0054A7455faC049B",
  },
} as const;

/**
 * The real percentage path of the Aug 5, 2024 ETH crash (yen-carry unwind),
 * documented by BIS Bulletin 90 / CoinTelegraph. Factors are applied to the
 * live feed's starting price, so the demo replays the REAL event shape.
 * Source anchors: $3,050 → $2,900 → $2,500 → $2,150 trough → $2,400 recovery.
 */
export const AUG_2024_REPLAY = [
  { label: "Aug 4 — slide begins ($2,900)", factor: 0.9508 },
  { label: "Aug 5 06:00 UTC — crash ($2,500)", factor: 0.8197 },
  { label: "Aug 5 trough ($2,150)", factor: 0.7049 },
  { label: "Aug 6 — partial recovery ($2,400)", factor: 0.7869 },
] as const;
