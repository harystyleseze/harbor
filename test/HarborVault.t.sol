// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {Deployers} from "@uniswap/v4-core/test/utils/Deployers.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {FixedPointMathLib} from "solmate/src/utils/FixedPointMathLib.sol";

import {Hooks} from "v4-core/libraries/Hooks.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {IPositionManager} from "v4-periphery/src/interfaces/IPositionManager.sol";

import {HarborVault, IHarborHook} from "../src/HarborVault.sol";
import {HarborHook} from "../src/HarborHook.sol";
import {PriceEmitter} from "../src/PriceEmitter.sol";
import {IPriceOracle} from "../src/interfaces/IPriceOracle.sol";
import {IERC4626} from "../src/interfaces/IERC4626.sol";
import {HarborLendingVault} from "../src/HarborLendingVault.sol";
import {MockPositionManager} from "./mocks/MockPositionManager.sol";

contract HarborVaultTest is Test, Deployers {
    using FixedPointMathLib for uint256;

    HarborVault vault;
    HarborHook hook;
    PriceEmitter oracle;
    HarborLendingVault wethLending;
    HarborLendingVault usdcLending;
    MockPositionManager posm;

    MockERC20 wethToken;
    MockERC20 usdcToken;
    address token0;
    address token1;

    address admin = address(this);
    address treasury = address(0xFEE);
    address callbackAddr = address(0xCA11);
    address alice = address(0xA11CE);

    uint256 constant START_PRICE_E8 = 3000 * 1e8; // ETH = $3000
    int24 constant TICK_LOWER = -887220;
    int24 constant TICK_UPPER = 887220;

    PoolKey harborKey;

    function setUp() public {
        deployFreshManagerAndRouters();

        // Tokens: WETH (18d) and USDC (6d).
        wethToken = new MockERC20("Wrapped Ether", "WETH", 18);
        usdcToken = new MockERC20("USD Coin", "USDC", 6);
        (token0, token1) = address(wethToken) < address(usdcToken)
            ? (address(wethToken), address(usdcToken))
            : (address(usdcToken), address(wethToken));

        oracle = new PriceEmitter(admin, START_PRICE_E8);
        wethLending = new HarborLendingVault(address(wethToken), "Lend WETH", "lWETH");
        usdcLending = new HarborLendingVault(address(usdcToken), "Lend USDC", "lUSDC");
        posm = new MockPositionManager(token0, token1);

        // Hook at a mined-flag address.
        uint160 flags = uint160(
            Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG
        );
        deployCodeTo("HarborHook.sol:HarborHook", abi.encode(manager, admin), address(flags));
        hook = HarborHook(address(flags));

        vault = new HarborVault(
            manager,
            IPositionManager(address(posm)),
            IPriceOracle(address(oracle)),
            IERC4626(address(wethLending)),
            IERC4626(address(usdcLending)),
            address(wethToken),
            address(usdcToken),
            admin,
            treasury,
            address(0) // no Permit2 in unit tests: the PosM stand-in pulls via ERC-20 allowance
        );
        hook.setVault(address(vault));
        vault.setCallback(callbackAddr);

        // Initialize the Harbor pool at a sqrt price consistent with the oracle ($3000/ETH).
        harborKey = PoolKey({
            currency0: Currency.wrap(token0),
            currency1: Currency.wrap(token1),
            fee: 3000,
            tickSpacing: 60,
            hooks: IHooks(address(hook))
        });
        manager.initialize(harborKey, _sqrtPriceX96());
        vault.configurePool(harborKey, TICK_LOWER, TICK_UPPER, IHarborHook(address(hook)));

        // Fast params for tests: 10% fee, 1h dwell, 3% confirm, 1h oracle age.
        vault.setParams(1000, 1 hours, 300, 1 hours);

        // Fund alice.
        wethToken.mint(alice, 100 ether);
        usdcToken.mint(alice, 1_000_000 * 1e6);
        vm.startPrank(alice);
        wethToken.approve(address(vault), type(uint256).max);
        usdcToken.approve(address(vault), type(uint256).max);
        vm.stopPrank();
    }

    /// @dev sqrtPriceX96 for "1 WETH (1e18 raw) = 3000 USDC (3000e6 raw)" given the sort order.
    function _sqrtPriceX96() internal view returns (uint160) {
        (uint256 amt0, uint256 amt1) = token0 == address(wethToken)
            ? (uint256(1e18), uint256(3000e6))
            : (uint256(3000e6), uint256(1e18));
        return uint160((amt1 * (1 << 192) / amt0).sqrt());
    }

    function _depositAlice() internal returns (uint256 shares) {
        vm.prank(alice);
        shares = vault.deposit(1 ether, 3000 * 1e6);
    }

    function _activate() internal {
        skip(2 hours);
        oracle.pushPrice(oracle.priceE8()); // refresh staleness
        vm.prank(callbackAddr);
        vault.activate();
    }

    // ================================================================ wiring

    function test_constructor_wiring() public view {
        assertEq(address(vault.poolManager()), address(manager));
        assertEq(address(vault.positionManager()), address(posm));
        assertEq(address(vault.oracle()), address(oracle));
        assertEq(address(vault.wethLending()), address(wethLending));
        assertEq(address(vault.usdcLending()), address(usdcLending));
        assertEq(vault.owner(), admin);
        assertEq(vault.feeTreasury(), treasury);
        assertEq(vault.callback(), callbackAddr);
        assertEq(uint8(vault.currentMode()), uint8(HarborVault.Mode.PARKED));
        assertTrue(vault.poolConfigured());
        assertEq(vault.name(), "Harbor ETH/USDC");
        assertEq(vault.symbol(), "hbETHUSDC");
    }

    function test_configurePool_onceOnly() public {
        vm.expectRevert(HarborVault.AlreadyConfigured.selector);
        vault.configurePool(harborKey, TICK_LOWER, TICK_UPPER, IHarborHook(address(hook)));
    }

    function test_setCallback_onceOnly() public {
        vm.expectRevert(HarborVault.CallbackAlreadySet.selector);
        vault.setCallback(address(0xDEAD));
    }

    function test_setParams_feeCap() public {
        vm.expectRevert(HarborVault.FeeTooHigh.selector);
        vault.setParams(3001, 1 hours, 300, 1 hours);
    }

    function test_isOperating_falseAtRest() public view {
        assertFalse(vault.isOperating());
    }

    // ================================================================ deposit

    function test_deposit_zeroReverts() public {
        vm.prank(alice);
        vm.expectRevert(HarborVault.ZeroAmount.selector);
        vault.deposit(0, 0);
    }

    function test_deposit_parked_routesToLending() public {
        uint256 shares = _depositAlice();
        // $6000 at 1e8 scale = 6000e8; first deposit shares = value * 1e10 (18 decimals).
        assertEq(shares, 6000e8 * 1e10);
        assertEq(vault.balanceOf(alice), shares);

        // Funds sit in the lending vaults, not loose.
        assertEq(wethToken.balanceOf(address(vault)), 0);
        assertEq(usdcToken.balanceOf(address(vault)), 0);
        assertEq(wethLending.convertToAssets(wethLending.balanceOf(address(vault))), 1 ether);
        assertEq(usdcLending.convertToAssets(usdcLending.balanceOf(address(vault))), 3000 * 1e6);

        // Total value matches the deposit.
        assertApproxEqRel(vault.totalValueE8(), 6000e8, 1e15);
    }

    function test_deposit_second_proRata() public {
        _depositAlice();
        uint256 supplyBefore = vault.totalSupply();
        vm.prank(alice);
        uint256 shares2 = vault.deposit(1 ether, 3000 * 1e6);
        // Same value deposited at the same price → same shares as the first deposit.
        assertApproxEqRel(shares2, supplyBefore, 1e15);
    }

    /// User entry must never be frozen by an operator-fed oracle going quiet: deposit values both
    /// sides at the same (possibly stale) price, so the share ratio stays consistent.
    function test_deposit_succeedsWhenOracleStale() public {
        skip(2 hours); // > maxOracleAge, no oracle push
        vm.prank(alice);
        uint256 shares = vault.deposit(1 ether, 3000 * 1e6);
        assertGt(shares, 0);
        assertEq(vault.balanceOf(alice), shares);
    }

    /// Exit must ALWAYS work — redemption is pure pro-rata and price-independent.
    function test_withdraw_succeedsWhenOracleStale() public {
        uint256 shares = _depositAlice();
        skip(2 hours); // oracle now stale
        vm.prank(alice);
        (uint256 wOut, uint256 uOut) = vault.withdraw(shares);
        assertGt(wOut + uOut, 0);
        assertEq(vault.balanceOf(alice), 0);
    }

    /// The staleness guard stays exactly where it matters: the regime switches.
    function test_park_revertsWhenOracleStale() public {
        _depositAlice();
        _activate(); // vault -> ACTIVE (refreshes oracle internally)
        skip(2 hours); // dwell elapsed, oracle now stale
        vm.prank(callbackAddr);
        vm.expectRevert(HarborVault.StaleOracle.selector);
        vault.park();
    }

    // ================================================================ withdraw (parked)

    function test_withdraw_parked_full() public {
        uint256 shares = _depositAlice();
        uint256 wBefore = wethToken.balanceOf(alice);
        uint256 uBefore = usdcToken.balanceOf(alice);

        vm.prank(alice);
        (uint256 wOut, uint256 uOut) = vault.withdraw(shares);

        assertApproxEqAbs(wOut, 1 ether, 2);
        assertApproxEqAbs(uOut, 3000 * 1e6, 2);
        assertEq(wethToken.balanceOf(alice), wBefore + wOut);
        assertEq(usdcToken.balanceOf(alice), uBefore + uOut);
        assertEq(vault.balanceOf(alice), 0);
    }

    function test_withdraw_parked_capturesLendingYield() public {
        uint256 shares = _depositAlice();

        // Lending accrues: 0.1 WETH + 300 USDC of interest dripped into the vaults.
        wethToken.mint(admin, 0.1 ether);
        usdcToken.mint(admin, 300 * 1e6);
        wethToken.approve(address(wethLending), type(uint256).max);
        usdcToken.approve(address(usdcLending), type(uint256).max);
        wethLending.fundYield(0.1 ether);
        usdcLending.fundYield(300 * 1e6);

        vm.prank(alice);
        (uint256 wOut, uint256 uOut) = vault.withdraw(shares);
        assertApproxEqAbs(wOut, 1.1 ether, 2);
        assertApproxEqAbs(uOut, 3300 * 1e6, 2);
    }

    function test_withdraw_zeroReverts() public {
        vm.prank(alice);
        vm.expectRevert(HarborVault.ZeroAmount.selector);
        vault.withdraw(0);
    }

    // ================================================================ activate / park

    function test_activate_onlyCallback() public {
        _depositAlice();
        skip(2 hours);
        oracle.pushPrice(START_PRICE_E8);
        vm.expectRevert(HarborVault.OnlyCallback.selector);
        vault.activate();
    }

    function test_activate_deploysToPool() public {
        _depositAlice();
        _activate();

        assertEq(uint8(vault.currentMode()), uint8(HarborVault.Mode.ACTIVE));
        assertGt(vault.positionTokenId(), 0);
        assertGt(vault.positionLiquidity(), 0);
        // Lending emptied.
        assertEq(wethLending.balanceOf(address(vault)), 0);
        assertEq(usdcLending.balanceOf(address(vault)), 0);
        // Value preserved (mock holds the same amounts).
        assertApproxEqRel(vault.totalValueE8(), 6000e8, 2e16);
    }

    function test_activate_wrongModeReverts() public {
        _depositAlice();
        _activate();
        skip(2 hours);
        oracle.pushPrice(START_PRICE_E8);
        vm.prank(callbackAddr);
        vm.expectRevert(HarborVault.WrongMode.selector);
        vault.activate();
    }

    function test_park_requiresDwell() public {
        _depositAlice();
        _activate();
        // Immediately try to park — dwell (1h) not elapsed.
        oracle.pushPrice(START_PRICE_E8 * 90 / 100);
        vm.prank(callbackAddr);
        vm.expectRevert(HarborVault.DwellNotElapsed.selector);
        vault.park();
    }

    function test_park_requiresRegimeConfirmation() public {
        _depositAlice();
        _activate();
        skip(2 hours);
        oracle.pushPrice(START_PRICE_E8); // price unchanged → no storm locally
        vm.prank(callbackAddr);
        vm.expectRevert(HarborVault.RegimeNotConfirmed.selector);
        vault.park();
    }

    function test_park_sheltersToLending() public {
        _depositAlice();
        _activate();
        skip(2 hours);
        oracle.pushPrice(START_PRICE_E8 * 90 / 100); // -10% — storm confirmed locally

        vm.prank(callbackAddr);
        vault.park();

        assertEq(uint8(vault.currentMode()), uint8(HarborVault.Mode.PARKED));
        assertEq(vault.positionTokenId(), 0);
        assertEq(vault.positionLiquidity(), 0);
        // All assets back in lending.
        assertGt(wethLending.balanceOf(address(vault)), 0);
        assertGt(usdcLending.balanceOf(address(vault)), 0);
        assertEq(wethToken.balanceOf(address(vault)), 0);
        assertEq(usdcToken.balanceOf(address(vault)), 0);
    }

    function test_park_onlyCallback() public {
        _depositAlice();
        _activate();
        skip(2 hours);
        oracle.pushPrice(START_PRICE_E8 * 90 / 100);
        vm.expectRevert(HarborVault.OnlyCallback.selector);
        vault.park();
    }

    // ================================================================ active-mode flows

    function test_deposit_active_increasesPosition() public {
        _depositAlice();
        _activate();
        uint128 liqBefore = vault.positionLiquidity();

        oracle.pushPrice(START_PRICE_E8);
        vm.prank(alice);
        vault.deposit(1 ether, 3000 * 1e6);

        assertGt(vault.positionLiquidity(), liqBefore);
        assertApproxEqRel(vault.totalValueE8(), 12_000e8, 2e16);
    }

    function test_withdraw_active_decreasesProportionally() public {
        _depositAlice();
        _activate();
        uint256 shares = vault.balanceOf(alice);
        uint128 liqBefore = vault.positionLiquidity();

        oracle.pushPrice(START_PRICE_E8);
        vm.prank(alice);
        (uint256 wOut, uint256 uOut) = vault.withdraw(shares / 2);

        assertApproxEqRel(uint256(vault.positionLiquidity()), uint256(liqBefore) / 2, 1e15);
        assertApproxEqAbs(wOut, 0.5 ether, 1e15);
        assertApproxEqAbs(uOut, 1500 * 1e6, 1e4);
    }

    // ================================================================ benchmark + fee

    function test_benchmark_grows_withDeposits() public {
        _depositAlice();
        assertEq(vault.passiveValueE8(), 6000e8);
    }

    function test_netYieldVsPassive_positiveAfterParkedYield() public {
        _depositAlice();
        // Drip lending yield while parked: harbor earns, passive (LP) wouldn't.
        usdcToken.mint(admin, 300 * 1e6);
        usdcToken.approve(address(usdcLending), type(uint256).max);
        usdcLending.fundYield(300 * 1e6);

        int256 uplift = vault.netYieldVsPassiveE8();
        assertGt(uplift, 0);
        assertApproxEqRel(uint256(uplift), 300e8, 2e16);
    }

    function test_performanceFee_mintedToTreasuryOnSwitch() public {
        _depositAlice();
        // Yield accrues while parked → positive uplift vs passive.
        usdcToken.mint(admin, 300 * 1e6);
        usdcToken.approve(address(usdcLending), type(uint256).max);
        usdcLending.fundYield(300 * 1e6);

        assertEq(vault.balanceOf(treasury), 0);
        _activate(); // fee accrues at the switch
        // 10% of ~$300 uplift ≈ $30 worth of shares minted to the treasury.
        uint256 treasuryShares = vault.balanceOf(treasury);
        assertGt(treasuryShares, 0);
        uint256 treasuryValueE8 = treasuryShares * vault.totalValueE8() / vault.totalSupply();
        assertApproxEqRel(treasuryValueE8, 30e8, 1e17);
    }

    function test_performanceFee_respectsHighWaterMark() public {
        _depositAlice();
        usdcToken.mint(admin, 600 * 1e6);
        usdcToken.approve(address(usdcLending), type(uint256).max);
        usdcLending.fundYield(300 * 1e6);
        _activate();
        uint256 sharesAfterFirst = vault.balanceOf(treasury);
        assertGt(sharesAfterFirst, 0);

        // Park again with NO new uplift → no new fee.
        skip(2 hours);
        oracle.pushPrice(oracle.priceE8() * 90 / 100);
        vm.prank(callbackAddr);
        vault.park();
        // Allow a tiny tolerance: the price move changes the benchmark too.
        assertLe(vault.balanceOf(treasury), sharesAfterFirst * 105 / 100);
    }
}
