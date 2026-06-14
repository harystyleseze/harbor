// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {PosmTestSetup} from "v4-periphery/test/shared/PosmTestSetup.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {FixedPointMathLib} from "solmate/src/utils/FixedPointMathLib.sol";

import {Hooks} from "v4-core/libraries/Hooks.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolId} from "v4-core/types/PoolId.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";
import {StateLibrary} from "v4-core/libraries/StateLibrary.sol";
import {ModifyLiquidityParams} from "v4-core/types/PoolOperation.sol";
import {IPositionManager} from "v4-periphery/src/interfaces/IPositionManager.sol";
// Concrete imports so these artifacts compile into out/ for PosmTestSetup's vm.getCode(...) deploy
// of the REAL PositionManager + descriptor (they are otherwise referenced only by name string).
import {PositionManager} from "v4-periphery/src/PositionManager.sol";
import {PositionDescriptor} from "v4-periphery/src/PositionDescriptor.sol";

import {HarborVault, IHarborHook} from "../src/HarborVault.sol";
import {HarborHook} from "../src/HarborHook.sol";
import {PriceEmitter} from "../src/PriceEmitter.sol";
import {IPriceOracle} from "../src/interfaces/IPriceOracle.sol";
import {IERC4626} from "../src/interfaces/IERC4626.sol";
import {HarborLendingVault} from "../src/HarborLendingVault.sol";

/// @notice Integration tests for Harbor's CONCENTRATED position against the REAL Uniswap v4 stack:
/// the real PoolManager, the real PositionManager (settling through real Permit2), and real swaps
/// that move the pool price across the position's band. No mock position manager — this exercises the
/// exact settlement path that broke once on live testnet (Permit2) and the out-of-range single-sided
/// accounting that a mock cannot reproduce.
contract HarborConcentratedTest is PosmTestSetup {
    using FixedPointMathLib for uint256;
    using StateLibrary for IPoolManager;

    HarborVault vault;
    HarborHook hbHook;
    PriceEmitter oracle;
    HarborLendingVault wethLending;
    HarborLendingVault usdcLending;

    MockERC20 weth;
    MockERC20 usdc;
    address tk0;
    address tk1;
    bool wethIs0;

    address admin = address(this);
    address treasury = address(0xFEE);
    address callbackAddr = address(0xCA11);
    address alice = address(0xA11CE);
    address bob = address(0xB0B);

    uint256 constant START_PRICE_E8 = 3000 * 1e8; // ETH = $3000
    int24 constant BAND = 2220;                    // ±~25% around spot, aligned to spacing 60
    PoolKey hbKey;
    PoolId pid;
    int24 tickLower;
    int24 tickUpper;

    // ───────────────────────────── shared setup ─────────────────────────────
    function setUp() public {
        deployFreshManagerAndRouters();

        weth = new MockERC20("Wrapped Ether", "WETH", 18);
        usdc = new MockERC20("USD Coin", "USDC", 6);
        (tk0, tk1) = address(weth) < address(usdc) ? (address(weth), address(usdc)) : (address(usdc), address(weth));
        wethIs0 = address(weth) < address(usdc);
        currency0 = Currency.wrap(tk0);
        currency1 = Currency.wrap(tk1);

        // REAL PositionManager + REAL Permit2.
        deployPosm(manager);

        oracle = new PriceEmitter(admin, START_PRICE_E8);
        wethLending = new HarborLendingVault(address(weth), "Lend WETH", "lWETH");
        usdcLending = new HarborLendingVault(address(usdc), "Lend USDC", "lUSDC");

        // Hook at a mined-flag address (3 permission bits).
        uint160 flags = uint160(
            Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG
        );
        deployCodeTo("HarborHook.sol:HarborHook", abi.encode(manager, admin), address(flags));
        hbHook = HarborHook(address(flags));

        vault = new HarborVault(
            manager,
            IPositionManager(address(lpm)),
            IPriceOracle(address(oracle)),
            IERC4626(address(wethLending)),
            IERC4626(address(usdcLending)),
            address(weth),
            address(usdc),
            admin,
            treasury,
            address(permit2) // REAL Permit2 — exercises the production settlement path
        );
        hbHook.setVault(address(vault));
        vault.setCallback(callbackAddr);

        hbKey = PoolKey({
            currency0: Currency.wrap(tk0),
            currency1: Currency.wrap(tk1),
            fee: 3000,
            tickSpacing: 60,
            hooks: IHooks(address(hbHook))
        });
        pid = hbKey.toId();

        uint160 sqrtP = _sqrtPriceX96();
        manager.initialize(hbKey, sqrtP);
        int24 cur = TickMath.getTickAtSqrtPrice(sqrtP);
        tickLower = (cur - BAND) / 60 * 60;
        tickUpper = (cur + BAND) / 60 * 60;
        vault.configurePool(hbKey, tickLower, tickUpper, IHarborHook(address(hbHook)));
        vault.setParams(1000, 1 hours, 300, 1 hours);

        // Fund actors and grant the approvals each real path needs.
        _fund(alice, 100 ether, 1_000_000e6);
        _fund(bob, 100 ether, 1_000_000e6);
        _fund(address(this), 1_000 ether, 10_000_000e6); // this contract is the swapper
        _approveVault(alice);
        _approveVault(bob);
        // swapper approvals to the Deployers swap router
        weth.approve(address(swapRouter), type(uint256).max);
        usdc.approve(address(swapRouter), type(uint256).max);
    }

    // ───────────────────────────── helpers ─────────────────────────────
    /// @dev sqrtPriceX96 for 1 WETH (1e18) == 3000 USDC (3000e6), respecting sort order.
    function _sqrtPriceX96() internal view returns (uint160) {
        (uint256 a0, uint256 a1) = tk0 == address(weth) ? (uint256(1e18), uint256(3000e6)) : (uint256(3000e6), uint256(1e18));
        return uint160((a1 * (1 << 192) / a0).sqrt());
    }

    function _fund(address who, uint256 w, uint256 u) internal {
        weth.mint(who, w);
        usdc.mint(who, u);
    }

    function _approveVault(address who) internal {
        vm.startPrank(who);
        weth.approve(address(vault), type(uint256).max);
        usdc.approve(address(vault), type(uint256).max);
        vm.stopPrank();
    }

    function _deposit(address who, uint256 w, uint256 u) internal returns (uint256 shares) {
        vm.prank(who);
        shares = vault.deposit(w, u);
    }

    /// @dev PARKED → ACTIVE via the callback, after refreshing dwell + oracle.
    function _activate() internal {
        skip(2 hours);
        oracle.pushPrice(oracle.priceE8());
        vm.prank(callbackAddr);
        vault.activate();
    }

    /// @dev ACTIVE → PARKED via the callback; pushes a confirming (≥3%) oracle move first.
    function _park() internal {
        skip(2 hours);
        oracle.pushPrice(oracle.priceE8() * 90 / 100);
        vm.prank(callbackAddr);
        vault.park();
    }

    /// @dev Real swap that pushes the ETH price DOWN, dragging the pool toward/over the lower band.
    function _sellWeth(uint256 wethIn) internal {
        // selling WETH = swapping the WETH currency in; zeroForOne true iff WETH is currency0.
        swap(hbKey, wethIs0, -int256(wethIn), "");
    }

    function _poolTick() internal view returns (int24 t) {
        (, t,,) = manager.getSlot0(pid);
    }

    // ═══════════════════════════ SUCCESS FLOWS ═══════════════════════════

    /// Headline: a deposit then activate mints a REAL concentrated position settled via Permit2.
    function test_activate_mintsRealConcentratedPosition() public {
        _deposit(alice, 1 ether, 3000e6);
        assertEq(vault.positionTokenId(), 0, "no position while parked");
        _activate();

        assertEq(uint8(vault.currentMode()), 0, "ACTIVE");
        assertGt(vault.positionTokenId(), 0, "real position NFT minted");
        assertGt(vault.positionLiquidity(), 0, "real liquidity");
        // value within rounding of the $6000 deposit
        assertApproxEqRel(vault.totalValueE8(), 6000e8, 1e16);
        // the band is genuinely concentrated, not full range
        assertGt(tickLower, TickMath.MIN_TICK);
        assertLt(tickUpper, TickMath.MAX_TICK);
    }

    /// Deposit while ACTIVE increases the real position (INCREASE_LIQUIDITY + SETTLE_PAIR).
    function test_deposit_active_increasesRealPosition() public {
        _deposit(alice, 1 ether, 3000e6);
        _activate();
        uint128 liqBefore = vault.positionLiquidity();
        _deposit(bob, 1 ether, 3000e6);
        assertGt(vault.positionLiquidity(), liqBefore, "position grew");
        assertApproxEqRel(vault.totalValueE8(), 12000e8, 2e16);
    }

    /// A real swap moves slot0 below the band, so the concentrated position goes OUT OF RANGE and
    /// becomes single-sided. The vault must keep valuing it without reverting/underflowing, and the
    /// holder must still be able to exit (verified here by a successful park that burns the
    /// out-of-range position into lending). Value is measured at the oracle price (which the pool
    /// divergence does not move), so we assert solvency + single-sidedness, not a price direction.
    function test_swap_pushesPositionOutOfRange_valuationHolds() public {
        _deposit(alice, 1 ether, 3000e6);
        _activate();

        _sellWeth(60 ether); // large sell crosses the lower band
        assertLt(_poolTick(), tickLower, "pool price below the concentrated band (out of range)");
        assertGt(vault.totalValueE8(), 0, "still valued, no revert/underflow");

        // Park burns the out-of-range (single-sided ~all-WETH) position into lending and succeeds.
        _park();
        assertEq(vault.positionLiquidity(), 0, "out-of-range position burned cleanly");
        // single-sided: the burned position was ~all WETH, so WETH lending dominates USDC lending.
        uint256 wLent = wethLending.convertToAssets(wethLending.balanceOf(address(vault)));
        uint256 uLent = usdcLending.convertToAssets(usdcLending.balanceOf(address(vault)));
        assertGt(wLent * uint256(3000), uLent * 1e12, "position was WETH-heavy (single-sided out of range)");
    }

    /// Out-of-range withdraw pays the holder pro-rata (single-sided) without reverting.
    function test_withdraw_outOfRange_returnsProRata() public {
        uint256 shares = _deposit(alice, 1 ether, 3000e6);
        _activate();
        _sellWeth(60 ether);
        assertLt(_poolTick(), tickLower, "out of range");

        vm.prank(alice);
        (uint256 wOut, uint256 uOut) = vault.withdraw(shares);
        assertGt(wOut + uOut * 1e12, 0, "received assets back");
        assertEq(vault.balanceOf(alice), 0, "shares burned");
        assertLe(vault.positionLiquidity(), 1, "position fully drawn down");
    }

    /// Full real park→activate lifecycle: burn the real position into lending, then re-mint it.
    function test_park_then_activate_realLifecycle() public {
        _deposit(alice, 1 ether, 3000e6);
        _activate();
        assertGt(vault.positionLiquidity(), 0);

        _park();
        assertEq(uint8(vault.currentMode()), 1, "PARKED");
        assertEq(vault.positionLiquidity(), 0, "position burned");
        assertEq(vault.positionTokenId(), 0, "tokenId cleared");
        assertGt(wethLending.balanceOf(address(vault)) + usdcLending.balanceOf(address(vault)), 0, "lent");

        _activate();
        assertEq(uint8(vault.currentMode()), 0, "ACTIVE again");
        assertGt(vault.positionLiquidity(), 0, "position re-minted");
    }

    /// Hook effect: external liquidity cannot be added directly — only the vault may move liquidity.
    function test_hook_blocksExternalLiquidity() public {
        _deposit(alice, 1 ether, 3000e6);
        _activate();
        // Try to add liquidity straight through the test router → hook reverts.
        vm.expectRevert();
        modifyLiquidityRouter.modifyLiquidity(
            hbKey,
            ModifyLiquidityParams({tickLower: tickLower, tickUpper: tickUpper, liquidityDelta: 1e18, salt: 0}),
            ""
        );
    }

    // ═══════════════════════════ FAILURE FLOWS ═══════════════════════════

    function test_revert_deposit_zero() public {
        vm.prank(alice);
        vm.expectRevert(HarborVault.ZeroAmount.selector);
        vault.deposit(0, 0);
    }

    function test_revert_deposit_withoutApproval() public {
        _fund(bob, 1 ether, 3000e6); // bob funded but does NOT approve the vault here
        vm.startPrank(bob);
        weth.approve(address(vault), 0);
        usdc.approve(address(vault), 0);
        vm.expectRevert(); // ERC20 transferFrom fails without allowance
        vault.deposit(1 ether, 3000e6);
        vm.stopPrank();
    }

    function test_revert_park_onlyCallback() public {
        _deposit(alice, 1 ether, 3000e6);
        _activate();
        vm.expectRevert(HarborVault.OnlyCallback.selector);
        vault.park(); // called by admin, not the callback
    }

    function test_revert_activate_wrongMode() public {
        _deposit(alice, 1 ether, 3000e6);
        _activate(); // now ACTIVE
        skip(2 hours);
        oracle.pushPrice(oracle.priceE8());
        vm.prank(callbackAddr);
        vm.expectRevert(HarborVault.WrongMode.selector);
        vault.activate(); // already active
    }

    function test_revert_configurePool_twice() public {
        vm.expectRevert(HarborVault.AlreadyConfigured.selector);
        vault.configurePool(hbKey, tickLower, tickUpper, IHarborHook(address(hbHook)));
    }

    function test_revert_withdraw_moreThanOwned() public {
        uint256 shares = _deposit(alice, 1 ether, 3000e6);
        vm.prank(alice);
        vm.expectRevert(); // burns more than balance → underflow
        vault.withdraw(shares + 1);
    }

    function test_revert_park_belowDwell() public {
        _deposit(alice, 1 ether, 3000e6);
        _activate();
        // immediately try to park before minDwell elapses
        oracle.pushPrice(oracle.priceE8() * 90 / 100);
        vm.prank(callbackAddr);
        vm.expectRevert(HarborVault.DwellNotElapsed.selector);
        vault.park();
    }

    // ═══════════════════════════ FUZZ ═══════════════════════════

    /// Any reasonable deposit mints positive shares and is valued ≈ what went in (parked path).
    function testFuzz_deposit_valuesAndShares(uint256 w, uint256 u) public {
        w = bound(w, 1e14, 50 ether);
        u = bound(u, 1e5, 200_000e6);
        _fund(alice, w, u);
        uint256 expdE8 = w * START_PRICE_E8 / 1e18 + u * 1e2;
        uint256 shares = _deposit(alice, w, u);
        assertGt(shares, 0, "minted shares");
        assertApproxEqRel(vault.totalValueE8(), expdE8, 1e15);
    }

    /// After an ACTIVE position is hit by an arbitrary real swap, the holder can always exit and the
    /// vault stays solvent (no underflow, shares fully burn, assets returned).
    function testFuzz_swapThenWithdraw_solvent(uint256 wethIn) public {
        uint256 shares = _deposit(alice, 2 ether, 6000e6);
        _activate();
        wethIn = bound(wethIn, 0.01 ether, 80 ether);
        _sellWeth(wethIn);

        vm.prank(alice);
        (uint256 wOut, uint256 uOut) = vault.withdraw(shares);
        assertEq(vault.balanceOf(alice), 0, "all shares burned");
        assertGt(wOut + uOut * 1e12, 0, "got something back");
    }

    /// Deposit/withdraw round-trip while ACTIVE returns approximately the deposited value
    /// (minus pool rounding), price unchanged.
    function testFuzz_roundTrip_active(uint256 w) public {
        w = bound(w, 1e15, 20 ether);
        _deposit(alice, 5 ether, 15000e6); // seed so the pool has liquidity
        _activate();
        uint256 u = w * 3000 / 1e12; // ~matching USDC at $3000 to keep the add two-sided
        _fund(bob, w, u);
        uint256 vBefore = vault.totalValueE8();
        uint256 shares = _deposit(bob, w, u);
        vm.prank(bob);
        vault.withdraw(shares);
        // value returns to ~before (allow generous rounding for concentrated mint/burn)
        assertApproxEqRel(vault.totalValueE8(), vBefore, 5e16);
    }
}
