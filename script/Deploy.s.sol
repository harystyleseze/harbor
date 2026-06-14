// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {Hooks} from "v4-core/libraries/Hooks.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {HookMiner} from "v4-periphery/src/utils/HookMiner.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {IPositionManager} from "v4-periphery/src/interfaces/IPositionManager.sol";
import {FixedPointMathLib} from "solmate/src/utils/FixedPointMathLib.sol";

import {HarborVault, IHarborHook} from "../src/HarborVault.sol";
import {HarborHook} from "../src/HarborHook.sol";
import {HarborCallback} from "../src/HarborCallback.sol";
import {HarborLendingVault} from "../src/HarborLendingVault.sol";
import {PriceEmitter} from "../src/PriceEmitter.sol";
import {IPriceOracle} from "../src/interfaces/IPriceOracle.sol";
import {IERC4626} from "../src/interfaces/IERC4626.sol";

/// @notice Deploys the full Harbor stack on the destination chain (Unichain Sepolia).
///
/// Required env:
///   PRIVATE_KEY        deployer key
///   POOL_MANAGER       Uniswap v4 PoolManager address
///   POSM_ADDRESS       Uniswap v4 PositionManager address
///   WETH_ADDRESS       WETH token
///   USDC_ADDRESS       USDC token
///   CALLBACK_PROXY     Reactive Network callback proxy on this chain
///   INITIAL_PRICE_E8   ETH/USD price * 1e8 used to seed the local oracle and pool price
/// Optional env:
///   WETH_LENDING / USDC_LENDING   existing ERC-4626 vaults; if unset, demo MockERC4626s deploy
contract Deploy is Script {
    using FixedPointMathLib for uint256;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);
        address poolManager = vm.envAddress("POOL_MANAGER");
        address posm = vm.envAddress("POSM_ADDRESS");
        address wethAddr = vm.envAddress("WETH_ADDRESS");
        address usdcAddr = vm.envAddress("USDC_ADDRESS");
        address callbackProxy = vm.envAddress("CALLBACK_PROXY");
        uint256 initialPriceE8 = vm.envUint("INITIAL_PRICE_E8");

        // Mine the hook address (3 permission bits).
        uint160 flags = uint160(
            Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG
        );
        bytes memory hookArgs = abi.encode(IPoolManager(poolManager), deployer);
        (address predictedHook, bytes32 salt) =
            HookMiner.find(CREATE2_FACTORY, flags, type(HarborHook).creationCode, hookArgs);

        vm.startBroadcast(pk);

        // 1. Local price oracle (operator-fed for the demo).
        PriceEmitter oracle = new PriceEmitter(deployer, initialPriceE8);
        console.log("PriceEmitter (local oracle):", address(oracle));

        // 2. Lending venues: use real ERC-4626 markets if provided (e.g., Morpho on mainnet);
        //    otherwise deploy HarborLendingVault — a real ERC-4626 with transparent on-chain
        //    yield funding, filling the verified absence of lending markets on Unichain Sepolia.
        address wethLending = vm.envOr("WETH_LENDING", address(0));
        address usdcLending = vm.envOr("USDC_LENDING", address(0));
        if (wethLending == address(0)) {
            wethLending = address(new HarborLendingVault(wethAddr, "Harbor Lending WETH", "hlWETH"));
            console.log("HarborLendingVault WETH:", wethLending);
        }
        if (usdcLending == address(0)) {
            usdcLending = address(new HarborLendingVault(usdcAddr, "Harbor Lending USDC", "hlUSDC"));
            console.log("HarborLendingVault USDC:", usdcLending);
        }

        // 3. Hook at the mined address.
        HarborHook hook = new HarborHook{salt: salt}(IPoolManager(poolManager), deployer);
        require(address(hook) == predictedHook, "Harbor: hook address mismatch");
        console.log("HarborHook:", address(hook));

        // 4. Vault.
        HarborVault vault = new HarborVault(
            IPoolManager(poolManager),
            IPositionManager(posm),
            IPriceOracle(address(oracle)),
            IERC4626(wethLending),
            IERC4626(usdcLending),
            wethAddr,
            usdcAddr,
            deployer,
            deployer // fee treasury = deployer for the demo
            , vm.envOr("PERMIT2", 0x000000000022D473030F116dDEE9F6B43aC78BA3)
        );
        console.log("HarborVault:", address(vault));
        hook.setVault(address(vault));

        // 5. Cross-chain callback receiver.
        HarborCallback cb = new HarborCallback(callbackProxy, address(vault));
        console.log("HarborCallback:", address(cb));
        vault.setCallback(address(cb));

        // 6. Initialize + configure the pool at the oracle-consistent price.
        (address t0, address t1) = wethAddr < usdcAddr ? (wethAddr, usdcAddr) : (usdcAddr, wethAddr);
        PoolKey memory key = PoolKey({
            currency0: Currency.wrap(t0),
            currency1: Currency.wrap(t1),
            fee: 3000,
            tickSpacing: 60,
            hooks: IHooks(address(hook))
        });
        uint160 sqrtP = _sqrtPriceX96(wethAddr, t0, initialPriceE8);
        IPoolManager(poolManager).initialize(key, sqrtP);
        // CONCENTRATED band centred on the current price. The backtest (backtest/) shows Harbor's
        // crash-protection edge lives in concentrated positions and GROWS as the band tightens; a
        // full-range LP has almost no IL to avoid. Default ±~25% (≈2220 ticks at spacing 60),
        // overridable via BAND_TICKS. Aligned to the 60 tick spacing.
        int24 band = int24(int256(vm.envOr("BAND_TICKS", uint256(2220))));
        int24 cur = TickMath.getTickAtSqrtPrice(sqrtP);
        int24 tickLower = (cur - band) / 60 * 60;
        int24 tickUpper = (cur + band) / 60 * 60;
        console.log("Concentrated band ticks:");
        console.logInt(tickLower);
        console.logInt(tickUpper);
        vault.configurePool(key, tickLower, tickUpper, IHarborHook(address(hook)));

        // Demo-friendly params: 10% performance fee, 10-minute dwell, 3% local confirm, and a
        // 24h oracle-age window (the operator feeds the demo oracle manually; the default 1h
        // window is tuned for an automated production feed).
        vault.setParams(1000, 10 minutes, 300, 24 hours);

        vm.stopBroadcast();

        console.log("--- Harbor deployment complete ---");
        console.log("Next: deploy HarborReactive on Reactive Network pointing at the source");
        console.log("PriceEmitter, with CALLBACK_CONTRACT =", address(cb));
    }

    /// @dev sqrtPriceX96 such that 1 WETH (1e18) == priceE8/1e8 USDC (6 decimals).
    function _sqrtPriceX96(address wethAddr, address t0, uint256 priceE8) internal pure returns (uint160) {
        uint256 usdcPerWeth = priceE8 / 1e2; // 1e6-scaled USDC per 1 WETH
        (uint256 amt0, uint256 amt1) =
            t0 == wethAddr ? (uint256(1e18), usdcPerWeth) : (usdcPerWeth, uint256(1e18));
        return uint160((amt1 * (1 << 192) / amt0).sqrt());
    }
}
