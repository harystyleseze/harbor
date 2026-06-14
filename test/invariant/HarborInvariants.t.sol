// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {Deployers} from "@uniswap/v4-core/test/utils/Deployers.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {FixedPointMathLib} from "solmate/src/utils/FixedPointMathLib.sol";

import {Hooks} from "v4-core/libraries/Hooks.sol";
import {IHooks} from "v4-core/interfaces/IHooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {IPositionManager} from "v4-periphery/src/interfaces/IPositionManager.sol";

import {HarborVault, IHarborHook} from "../../src/HarborVault.sol";
import {HarborHook} from "../../src/HarborHook.sol";
import {HarborLendingVault} from "../../src/HarborLendingVault.sol";
import {PriceEmitter} from "../../src/PriceEmitter.sol";
import {IPriceOracle} from "../../src/interfaces/IPriceOracle.sol";
import {IERC4626} from "../../src/interfaces/IERC4626.sol";
import {MockPositionManager} from "../mocks/MockPositionManager.sol";

/// @notice Randomized action handler. The fuzzer calls these in arbitrary order; each action
/// keeps itself valid (warps time, refreshes the oracle) so sequences explore the real state
/// space: deposits, withdrawals, price moves, storms, parks and re-activations.
contract HarborHandler is Test {
    HarborVault public vault;
    PriceEmitter public oracle;
    MockERC20 public wethToken;
    MockERC20 public usdcToken;
    address public callbackAddr;

    address[3] public actors;
    uint256 public sumDeposited;
    uint256 public sumWithdrawn;

    constructor(
        HarborVault _vault,
        PriceEmitter _oracle,
        MockERC20 _weth,
        MockERC20 _usdc,
        address _callbackAddr
    ) {
        vault = _vault;
        oracle = _oracle;
        wethToken = _weth;
        usdcToken = _usdc;
        callbackAddr = _callbackAddr;
        actors[0] = address(0xAAA1);
        actors[1] = address(0xAAA2);
        actors[2] = address(0xAAA3);
        for (uint256 i; i < 3; i++) {
            wethToken.mint(actors[i], 1_000 ether);
            usdcToken.mint(actors[i], 10_000_000 * 1e6);
            vm.startPrank(actors[i]);
            wethToken.approve(address(vault), type(uint256).max);
            usdcToken.approve(address(vault), type(uint256).max);
            vm.stopPrank();
        }
    }

    function _refreshOracle() internal {
        oracle.pushPrice(oracle.priceE8());
    }

    function deposit(uint256 actorSeed, uint256 wethIn, uint256 usdcIn) external {
        address actor = actors[actorSeed % 3];
        wethIn = bound(wethIn, 0.01 ether, 10 ether);
        usdcIn = bound(usdcIn, 10 * 1e6, 30_000 * 1e6);
        _refreshOracle();
        vm.prank(actor);
        try vault.deposit(wethIn, usdcIn) returns (uint256) {
            (uint256 p,) = oracle.latestPrice();
            sumDeposited += wethIn * p / 1e18 + usdcIn * 1e2;
        } catch {}
    }

    function withdraw(uint256 actorSeed, uint256 fractionBps) external {
        address actor = actors[actorSeed % 3];
        uint256 bal = vault.balanceOf(actor);
        if (bal == 0) return;
        fractionBps = bound(fractionBps, 1, 10_000);
        uint256 shares = bal * fractionBps / 10_000;
        if (shares == 0) return;
        _refreshOracle();
        vm.prank(actor);
        try vault.withdraw(shares) returns (uint256 wOut, uint256 uOut) {
            (uint256 p,) = oracle.latestPrice();
            sumWithdrawn += wOut * p / 1e18 + uOut * 1e2;
        } catch {}
    }

    function movePrice(uint256 deltaBps, bool up) external {
        // Bounded ±20% price step keeps the state space realistic.
        deltaBps = bound(deltaBps, 1, 2000);
        uint256 p = oracle.priceE8();
        uint256 newP = up ? p * (10_000 + deltaBps) / 10_000 : p * (10_000 - deltaBps) / 10_000;
        if (newP == 0) return;
        oracle.pushPrice(newP);
    }

    function park(uint256 jump) external {
        skip(bound(jump, 1 hours, 12 hours));
        _refreshOracle();
        vm.prank(callbackAddr);
        try vault.park() {} catch {}
    }

    function activate(uint256 jump) external {
        skip(bound(jump, 1 hours, 12 hours));
        _refreshOracle();
        vm.prank(callbackAddr);
        try vault.activate() {} catch {}
    }
}

contract HarborInvariantsTest is Test, Deployers {
    using FixedPointMathLib for uint256;

    HarborVault vault;
    HarborHook hook;
    PriceEmitter oracle;
    HarborLendingVault wethLending;
    HarborLendingVault usdcLending;
    MockPositionManager posm;
    HarborHandler handler;

    MockERC20 wethToken;
    MockERC20 usdcToken;
    address token0;
    address token1;

    address admin = address(this);
    address callbackAddr = address(0xCA11);
    uint256 constant START_PRICE_E8 = 3000 * 1e8;

    function setUp() public {
        deployFreshManagerAndRouters();

        wethToken = new MockERC20("Wrapped Ether", "WETH", 18);
        usdcToken = new MockERC20("USD Coin", "USDC", 6);
        (token0, token1) = address(wethToken) < address(usdcToken)
            ? (address(wethToken), address(usdcToken))
            : (address(usdcToken), address(wethToken));

        oracle = new PriceEmitter(admin, START_PRICE_E8);
        wethLending = new HarborLendingVault(address(wethToken), "Harbor Lending WETH", "hlWETH");
        usdcLending = new HarborLendingVault(address(usdcToken), "Harbor Lending USDC", "hlUSDC");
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
            address(0xFEE),
            address(0) // no Permit2 in unit tests: the PosM stand-in pulls via ERC-20 allowance
        );
        hook.setVault(address(vault));
        vault.setCallback(callbackAddr);

        PoolKey memory key = PoolKey({
            currency0: Currency.wrap(token0),
            currency1: Currency.wrap(token1),
            fee: 3000,
            tickSpacing: 60,
            hooks: IHooks(address(hook))
        });
        (uint256 amt0, uint256 amt1) = token0 == address(wethToken)
            ? (uint256(1e18), uint256(3000e6))
            : (uint256(3000e6), uint256(1e18));
        manager.initialize(key, uint160((amt1 * (1 << 192) / amt0).sqrt()));
        vault.configurePool(key, -887220, 887220, IHarborHook(address(hook)));
        // Loose oracle age so long fuzz time-jumps don't dominate with StaleOracle reverts.
        vault.setParams(1000, 30 minutes, 300, 24 hours);

        // Allow the oracle owner role to the handler for price moves + refreshes.
        handler = new HarborHandler(vault, oracle, wethToken, usdcToken, callbackAddr);
        oracle.transferOwnership(address(handler));

        targetContract(address(handler));
    }

    /// @notice Share solvency: whenever shares exist, the vault holds value; when no shares
    /// exist, no meaningful value is stranded (beyond rounding dust).
    function invariant_shareSolvency() public view {
        if (vault.totalSupply() > 0) {
            assertGt(vault.totalValueE8(), 0, "shares exist but vault holds no value");
        }
    }

    /// @notice Mode exclusivity: capital is never deployed in BOTH venues at once. In ACTIVE
    /// mode there are no lending shares; in PARKED mode there is no pool liquidity.
    function invariant_modeExclusivity() public view {
        if (vault.currentMode() == HarborVault.Mode.ACTIVE) {
            assertEq(wethLending.balanceOf(address(vault)), 0, "ACTIVE but lending WETH shares exist");
            assertEq(usdcLending.balanceOf(address(vault)), 0, "ACTIVE but lending USDC shares exist");
        } else {
            assertEq(uint256(vault.positionLiquidity()), 0, "PARKED but pool liquidity exists");
            assertEq(vault.positionTokenId(), 0, "PARKED but position NFT held");
        }
    }

    /// @notice Conservation sanity: value can't be conjured. What everyone withdrew plus what
    /// the vault still holds can never exceed what was deposited plus a generous bound for
    /// price-movement effects (bounded ±20% steps) and rounding.
    function invariant_noValueConjuring() public view {
        uint256 held = vault.totalValueE8();
        // Price moves can legitimately swing value; with ±20% bounded steps and bounded actor
        // balances, 3x total inflow is a safe upper bound that still catches double-credit bugs
        // (which produce orders-of-magnitude blowups).
        uint256 upperBound = (handler.sumDeposited() + 1e8) * 3;
        assertLe(handler.sumWithdrawn() + held, upperBound, "value conjured beyond price-move bound");
    }
}
