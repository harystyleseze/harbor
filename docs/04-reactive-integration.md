# 04 — Reactive Network Integration

Reactive Network is **load-bearing** in Harbor: the product's defining behavior (autonomous, trustless mode switching driven by another chain's state) cannot exist without it. This doc maps the integration precisely.

## Why a Reactive Smart Contract (and not a keeper)

The vault lives on Unichain; the credible price signal lives on Ethereum. A contract cannot observe another chain. The alternatives:

| Approach | Failure mode |
|---|---|
| Keeper bot watching Ethereum | censorable, bribable, single point of failure, opaque |
| Bridged price messages on a schedule | continuous cost, still needs an executor |
| **Reactive Smart Contract** | trustless, on-chain logic, executes exactly when the subscribed event fires |

Harbor needs only the cross-chain **signal** — never bridged assets — which is precisely Reactive's model: *subscribe to events on an origin chain, run on-chain logic in the RVM, deliver callbacks to a destination chain.*

## The integration, file by file

### `src/HarborReactive.sol` (deployed on Reactive Lasna)

- Extends `AbstractReactive` (reactive-lib).
- **Subscription** (constructor, network-side only via the `!vm` guard):
  `service.subscribe(11155111, priceEmitter, keccak("PriceUpdated(uint256)"), REACTIVE_IGNORE, …)`
- **`react(LogRecord)`** (runs in the RVM on every subscribed event):
  - decodes the price, computes deviation vs a rolling **anchor** (slow EMA, 1/8 weight),
  - **sustained-breach counting** — `breachObservations` consecutive prints beyond `parkThresholdBps` required to PARK (single-print manipulation cannot trigger),
  - **hysteresis** — re-activation needs `calmObservations` consecutive prints within the lower `activateThresholdBps`,
  - emits `Callback(1301, harborCallback, 1_000_000, abi.encodeWithSignature("park(address)"|"activate(address)", address(0)))` — the network replaces the placeholder address with the authorized RVM id.
- `initialParked` constructor arg aligns the detector's genesis state with the vault's.

### `src/HarborCallback.sol` (Unichain Sepolia)

- Extends `AbstractCallback`; constructor takes the **callback proxy** (`0x9299472A6399Fd1027ebF067571Eb3e3D7837FC4` on Unichain Sepolia — from Reactive's origins-and-destinations registry, bytecode-verified on-chain).
- `park(address rvmId)` / `activate(address rvmId)` carry `authorizedSenderOnly` (only the proxy) + `rvmIdOnly` (only our RVM id) and relay to the vault.
- Funded for callback gas via `depositTo(callback)` on the proxy (0.03 ETH).

### `src/HarborVault.sol` (Unichain Sepolia)

- `park()` / `activate()` are `onlyCallback` — the **only** path that can move the vault between venues is the Reactive pipeline.
- Defense in depth: the vault re-confirms the regime against its local oracle and enforces a dwell period, so even a compromised trigger cannot whipsaw or mis-park the capital.

## Operational notes from the live deployment (what we actually observed)

- **Forge scripts cannot simulate the Reactive system contract** (`subscribe` reverts in fork simulation against `0x…fffFfF`); RSC deployment uses `forge create --legacy --value …` per Reactive practice.
- **RVM state ≠ network-side state.** `eth_call` against the Lasna address returns constructor-time storage; the live detector state advances in the RVM and is inspectable via the `rnk_*` RPC namespace (`rnk_getHeadNumber`, `rnk_getTransactionLogs`, …). The dashboard's "regime brain" readout documents this.
- **Origin-event ingestion from Ethereum Sepolia takes tens of minutes on Lasna** (finality + indexing); demo pacing accounts for it.
- **A reverting destination call consumes the delivery without emitting logs** — our first deployment's callback was delivered into a vault missing Permit2 wiring and reverted invisibly. The fix (and the lesson) is baked in: we now **pre-flight the exact callback path with a spoofed-sender `eth_call`** before arming the RSC.

## Funding model (testnet, verified)

- REACT obtained by sending Sepolia ETH to the faucet (`0x9b9B…7434`, 1 ETH → 100 REACT).
- RSC deployed with 5 REACT (`--value 5ether`); the RVM debits per execution (observable as the contract balance declining).
- Destination gas pre-paid via `depositTo` on the callback proxy.
