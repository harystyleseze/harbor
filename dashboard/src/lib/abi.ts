// Hand-written minimal ABIs — exact signatures from the Harbor contracts.

export const vaultAbi = [
  { type: "function", name: "currentMode", stateMutability: "view", inputs: [], outputs: [{ type: "uint8" }] },
  { type: "function", name: "totalValueE8", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "netYieldVsPassiveE8", stateMutability: "view", inputs: [], outputs: [{ type: "int256" }] },
  { type: "function", name: "passiveValueE8", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "totalSupply", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "balanceOf", stateMutability: "view", inputs: [{ type: "address" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "positionLiquidity", stateMutability: "view", inputs: [], outputs: [{ type: "uint128" }] },
  { type: "function", name: "lastSwitchAt", stateMutability: "view", inputs: [], outputs: [{ type: "uint64" }] },
  { type: "function", name: "lastSwitchPriceE8", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "performanceFeeBps", stateMutability: "view", inputs: [], outputs: [{ type: "uint16" }] },
  {
    type: "function",
    name: "deposit",
    stateMutability: "nonpayable",
    inputs: [{ name: "wethIn", type: "uint256" }, { name: "usdcIn", type: "uint256" }],
    outputs: [{ type: "uint256" }],
  },
  {
    type: "function",
    name: "withdraw",
    stateMutability: "nonpayable",
    inputs: [{ name: "shares", type: "uint256" }],
    outputs: [{ type: "uint256" }, { type: "uint256" }],
  },
  {
    type: "event",
    name: "Deposited",
    inputs: [
      { name: "user", type: "address", indexed: true },
      { name: "wethIn", type: "uint256", indexed: false },
      { name: "usdcIn", type: "uint256", indexed: false },
      { name: "valueE8", type: "uint256", indexed: false },
      { name: "shares", type: "uint256", indexed: false },
    ],
  },
  {
    type: "event",
    name: "Withdrawn",
    inputs: [
      { name: "user", type: "address", indexed: true },
      { name: "shares", type: "uint256", indexed: false },
      { name: "wethOut", type: "uint256", indexed: false },
      { name: "usdcOut", type: "uint256", indexed: false },
    ],
  },
  {
    type: "event",
    name: "Parked",
    inputs: [
      { name: "priceE8", type: "uint256", indexed: false },
      { name: "wethParked", type: "uint256", indexed: false },
      { name: "usdcParked", type: "uint256", indexed: false },
    ],
  },
  {
    type: "event",
    name: "Activated",
    inputs: [
      { name: "priceE8", type: "uint256", indexed: false },
      { name: "liquidity", type: "uint128", indexed: false },
    ],
  },
] as const;

export const erc20Abi = [
  { type: "function", name: "balanceOf", stateMutability: "view", inputs: [{ type: "address" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "allowance", stateMutability: "view", inputs: [{ type: "address" }, { type: "address" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "approve", stateMutability: "nonpayable", inputs: [{ type: "address" }, { type: "uint256" }], outputs: [{ type: "bool" }] },
  { type: "function", name: "deposit", stateMutability: "payable", inputs: [], outputs: [] }, // WETH9 wrap
] as const;

export const lendingAbi = [
  { type: "function", name: "balanceOf", stateMutability: "view", inputs: [{ type: "address" }], outputs: [{ type: "uint256" }] },
  { type: "function", name: "convertToAssets", stateMutability: "view", inputs: [{ type: "uint256" }], outputs: [{ type: "uint256" }] },
] as const;

export const emitterAbi = [
  { type: "function", name: "priceE8", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "owner", stateMutability: "view", inputs: [], outputs: [{ type: "address" }] },
  { type: "function", name: "pushPrice", stateMutability: "nonpayable", inputs: [{ type: "uint256" }], outputs: [] },
  {
    type: "event",
    name: "PriceUpdated",
    inputs: [{ name: "priceE8", type: "uint256", indexed: false }],
  },
] as const;

export const rscAbi = [
  { type: "function", name: "parked", stateMutability: "view", inputs: [], outputs: [{ type: "bool" }] },
  { type: "function", name: "breachCount", stateMutability: "view", inputs: [], outputs: [{ type: "uint8" }] },
  { type: "function", name: "calmCount", stateMutability: "view", inputs: [], outputs: [{ type: "uint8" }] },
  { type: "function", name: "anchorPriceE8", stateMutability: "view", inputs: [], outputs: [{ type: "uint256" }] },
  { type: "function", name: "parkThresholdBps", stateMutability: "view", inputs: [], outputs: [{ type: "uint16" }] },
  { type: "function", name: "activateThresholdBps", stateMutability: "view", inputs: [], outputs: [{ type: "uint16" }] },
  { type: "function", name: "breachObservations", stateMutability: "view", inputs: [], outputs: [{ type: "uint8" }] },
  { type: "function", name: "calmObservations", stateMutability: "view", inputs: [], outputs: [{ type: "uint8" }] },
] as const;
