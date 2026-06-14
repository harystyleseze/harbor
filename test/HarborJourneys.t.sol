// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {Deployers} from "@uniswap/v4-core/test/utils/Deployers.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {FixedPointMathLib} from "solmate/src/utils/FixedPointMathLib.sol";

import {Hooks} from "v4-core/libraries/Hooks.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {IPositionManager} from "v4-periphery/src/interfaces/IPositionManager.sol";

import {HarborVault, IHarborHook} from "../src/HarborVault.sol";
import {HarborHook} from "../src/HarborHook.sol";
import {HarborCallback} from "../src/HarborCallback.sol";
import {PriceEmitter} from "../src/PriceEmitter.sol";
import {IPriceOracle} from "../src/interfaces/IPriceOracle.sol";
import {IERC4626} from "../src/interfaces/IERC4626.sol";
import {HarborLendingVault} from "../src/HarborLendingVault.sol";
import {MockPositionManager} from "./mocks/MockPositionManager.sol";

/// @title The Harbor hero journey
/// @notice End-to-end narrative: an LP deposits, the vault deploys to the pool, a storm hits,
/// the (Reactive-triggered) callback shelters the capital in lending BEFORE the worst of the
/// crash, the market keeps falling, and the LP exits ahead of where a passive full-range LP
/// would have landed - with the numbers printed for the demo.
contract HarborJourneysTest is Test, Deployers {
    using FixedPointMathLib for uint256;

    HarborVault vault;
    HarborHook hook;
    HarborCallback cb;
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
    address proxy = address(0x9999); // stands in for the Reactive Network callback proxy
    address alice = address(0xA11CE);

    uint256 constant P0 = 3000 * 1e8; // $3000
    uint256 constant P1 = 2400 * 1e8; // storm: -20%
    uint256 constant P2 = 2000 * 1e8; // aftershock while parked

    PoolKey harborKey;

    function setUp() public {
        deployFreshManagerAndRouters();

        wethToken = new MockERC20("Wrapped Ether", "WETH", 18);
        usdcToken = new MockERC20("USD Coin", "USDC", 6);
        (token0, token1) = address(wethToken) < address(usdcToken)
            ? (address(wethToken), address(usdcToken))
            : (address(usdcToken), address(wethToken));

        oracle = new PriceEmitter(admin, P0);
        wethLending = new HarborLendingVault(address(wethToken), "Lend WETH", "lWETH");
        usdcLending = new HarborLendingVault(address(usdcToken), "Lend USDC", "lUSDC");
        posm = new MockPositionManager(token0, token1);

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

        cb = new HarborCallback(proxy, address(vault));
        vault.setCallback(address(cb));

        harborKey = PoolKey({
            currency0: Currency.wrap(token0),
            currency1: Currency.wrap(token1),
            fee: 3000,
            tickSpacing: 60,
            hooks: IHooks(address(hook))
        });
        manager.initialize(harborKey, _sqrtPriceX96());
        vault.configurePool(harborKey, -887220, 887220, IHarborHook(address(hook)));
        vault.setParams(1000, 30 minutes, 300, 6 hours);

        wethToken.mint(alice, 10 ether);
        usdcToken.mint(alice, 100_000 * 1e6);
        vm.startPrank(alice);
        wethToken.approve(address(vault), type(uint256).max);
        usdcToken.approve(address(vault), type(uint256).max);
        vm.stopPrank();
    }

    function _sqrtPriceX96() internal view returns (uint160) {
        (uint256 amt0, uint256 amt1) = token0 == address(wethToken)
            ? (uint256(1e18), uint256(3000e6))
            : (uint256(3000e6), uint256(1e18));
        return uint160((amt1 * (1 << 192) / amt0).sqrt());
    }

    /// @dev The full storm narrative.
    function test_journey_storm_park_aftershock_exitAhead() public {
        // ---------------------------------------------------------- Act 1: deposit + deploy
        vm.prank(alice);
        uint256 shares = vault.deposit(1 ether, 3000 * 1e6); // $6,000
        console.log("== ACT 1: Alice deposits $6,000 (1 ETH @ $3,000 + 3,000 USDC) ==");

        skip(1 hours);
        oracle.pushPrice(P0);
        vm.prank(proxy);
        cb.activate(admin); // Reactive trigger (calm regime): deploy to the pool
        assertEq(uint8(vault.currentMode()), uint8(HarborVault.Mode.ACTIVE));
        console.log("ACTIVE: liquidity deployed, earning swap fees");

        // The position earns ~$30 of swap fees during the calm period.
        uint256 tokenId = vault.positionTokenId();
        (,, uint256 held1Before,) = _position(tokenId);
        (uint256 heldWeth, uint256 heldUsdc) = _heldAsWethUsdc(tokenId);
        usdcToken.mint(address(posm), 30 * 1e6); // fee inflow backs the bumped accounting
        if (token0 == address(wethToken)) {
            posm.setPositionAmounts(tokenId, heldWeth, heldUsdc + 30 * 1e6);
        } else {
            posm.setPositionAmounts(tokenId, heldUsdc + 30 * 1e6, heldWeth);
        }
        console.log("...time passes, ~$30 of swap fees accrue...");

        // ---------------------------------------------------------- Act 2: the storm
        // ETH crashes 20% to $2,400. As a full-range LP, the position's composition shifts and
        // its value scales by sqrt(0.8): ~$6,030 -> ~$5,393 (1.1235 ETH + 2,696 USDC).
        oracle.pushPrice(P1);
        uint256 stormWeth = 1.1235e18;
        uint256 stormUsdc = 2696 * 1e6;
        _forcePositionAmounts(tokenId, stormWeth, stormUsdc);
        console.log("== ACT 2: STORM - ETH crashes to $2,400 (-20%) ==");

        // The Reactive contract has seen the sustained breach (proven in HarborReactive.t.sol)
        // and fires the cross-chain PARK callback.
        skip(1 hours);
        vm.prank(proxy);
        cb.park(admin);
        assertEq(uint8(vault.currentMode()), uint8(HarborVault.Mode.PARKED));
        console.log("PARKED: Reactive fired -> capital sheltered in lending vaults");

        // ---------------------------------------------------------- Act 3: the aftershock
        // ETH keeps falling to $2,000 while Harbor sits in lending. A passive LP keeps bleeding
        // (value ~ sqrt(price)); Harbor's holdings are frozen and earn lending yield instead.
        oracle.pushPrice(P2);
        // Lending interest accrues: 0.5% on both legs.
        wethToken.mint(admin, 1 ether);
        usdcToken.mint(admin, 10_000 * 1e6);
        wethToken.approve(address(wethLending), type(uint256).max);
        usdcToken.approve(address(usdcLending), type(uint256).max);
        wethLending.fundYield(stormWeth * 5 / 1000);
        usdcLending.fundYield(stormUsdc * 5 / 1000);
        console.log("== ACT 3: aftershock - ETH falls to $2,000; Harbor earns lending yield ==");

        int256 uplift = vault.netYieldVsPassiveE8();
        console.log("Harbor net yield vs passive LP (USD, 1e8):");
        console.logInt(uplift);
        assertGt(uplift, 0, "Harbor must be ahead of the passive LP after the storm");

        // ---------------------------------------------------------- Act 4: Alice exits
        vm.prank(alice);
        (uint256 wOut, uint256 uOut) = vault.withdraw(shares);
        uint256 aliceValueE8 = wOut * P2 / 1e18 + uOut * 1e2;

        // The counterfactual passive full-range LP: started at $6,030 (incl. fees) at $3,000,
        // rode the crash all the way to $2,000 -> value scales by sqrt(2000/3000).
        uint256 passiveE8 = 6030e8 * uint256(2000e18 / uint256(3000)).sqrt() / 1e9 * 1 / 1e0;
        passiveE8 = 6030e8 * ((P2 * 1e18 / P0).sqrt()) / 1e9;

        console.log("== ACT 4: Alice withdraws ==");
        console.log("Alice receives (WETH wei):", wOut);
        console.log("Alice receives (USDC 1e6):", uOut);
        console.log("Alice value at $2,000 (USD 1e8):", aliceValueE8);
        console.log("Passive-LP counterfactual (USD 1e8):", passiveE8);

        assertGt(aliceValueE8, passiveE8, "Harbor exit must beat the passive-LP counterfactual");
        console.log("HARBOR WINS: sheltered before the worst of the crash + earned lending yield");
    }

    /// @dev Single-spike protection: one bad print must not move the vault (the Reactive layer
    /// requires a sustained breach - and even a rogue callback is blocked by the local confirm
    /// when the price has not actually moved).
    function test_journey_flashSpike_doesNotDisturbVault() public {
        vm.prank(alice);
        vault.deposit(1 ether, 3000 * 1e6);
        skip(1 hours);
        oracle.pushPrice(P0);
        vm.prank(proxy);
        cb.activate(admin);

        // A rogue/premature PARK callback arrives but the local price never moved: blocked.
        skip(1 hours);
        oracle.pushPrice(P0);
        vm.prank(proxy);
        vm.expectRevert(HarborVault.RegimeNotConfirmed.selector);
        cb.park(admin);

        assertEq(uint8(vault.currentMode()), uint8(HarborVault.Mode.ACTIVE));
    }

    // ---------------------------------------------------------------- helpers

    function _position(uint256 tokenId) internal view returns (uint256 liq, uint256 a0, uint256 a1, bool exists) {
        (liq, a0, a1, exists) = posm.positions(tokenId);
    }

    function _heldAsWethUsdc(uint256 tokenId) internal view returns (uint256 wethAmt, uint256 usdcAmt) {
        (, uint256 a0, uint256 a1,) = _position(tokenId);
        (wethAmt, usdcAmt) = token0 == address(wethToken) ? (a0, a1) : (a1, a0);
    }

    /// @dev Rewrites the mock position composition (modelling price-driven IL), topping up the
    /// mock's balances so it can actually pay out the configured amounts.
    function _forcePositionAmounts(uint256 tokenId, uint256 wethAmt, uint256 usdcAmt) internal {
        (uint256 curWeth, uint256 curUsdc) = _heldAsWethUsdc(tokenId);
        if (wethAmt > curWeth) wethToken.mint(address(posm), wethAmt - curWeth);
        if (usdcAmt > curUsdc) usdcToken.mint(address(posm), usdcAmt - curUsdc);
        if (token0 == address(wethToken)) {
            posm.setPositionAmounts(tokenId, wethAmt, usdcAmt);
        } else {
            posm.setPositionAmounts(tokenId, usdcAmt, wethAmt);
        }
    }
}
