// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {StateLibrary} from "v4-core/libraries/StateLibrary.sol";
import {TickMath} from "v4-core/libraries/TickMath.sol";

import {IPositionManager} from "v4-periphery/src/interfaces/IPositionManager.sol";
import {Actions} from "v4-periphery/src/libraries/Actions.sol";
import {LiquidityAmounts} from "@uniswap/v4-core/test/utils/LiquidityAmounts.sol";

import {ERC20} from "solmate/src/tokens/ERC20.sol";
import {SafeTransferLib} from "solmate/src/utils/SafeTransferLib.sol";
import {ReentrancyGuard} from "solmate/src/utils/ReentrancyGuard.sol";
import {FixedPointMathLib} from "solmate/src/utils/FixedPointMathLib.sol";

import {IERC4626} from "./interfaces/IERC4626.sol";
import {IPriceOracle} from "./interfaces/IPriceOracle.sol";
import {IAllowanceTransfer} from "./interfaces/IAllowanceTransfer.sol";

interface IHarborHook {
    function registerPool(PoolKey calldata key) external;
}

/// @title HarborVault
/// @notice The core of Harbor: a yield-optimizing vault whose capital is always productive.
///
/// The vault holds an ETH/USDC position in exactly one of two modes:
///   - ACTIVE: a full-range Uniswap v4 LP position earning swap fees (calm markets).
///   - PARKED: both assets supplied to ERC-4626 lending vaults earning yield (volatile markets),
///             accruing no new impermanent loss.
///
/// Mode switches are triggered by a cross-chain Reactive Smart Contract (via HarborCallback) that
/// watches volatility on a reference chain. The vault re-confirms the regime against its local
/// price oracle before acting, and enforces a minimum dwell time between switches (anti-whipsaw).
///
/// Honesty note (also stated in the docs): because the trigger has latency, Harbor avoids the FAT
/// TAIL of impermanent loss — it does not eliminate IL.
///
/// Accounting:
///   - Shares are a standard 18-decimal ERC-20; share value = totalValueE8 / totalSupply.
///   - All USD values are 1e8-scaled ("E8"); the oracle returns ETH/USD at 1e8.
///   - A passive-LP benchmark is tracked on-chain: the value a full-range LP that never parked
///     would hold, evolved as V *= sqrt(pNow/pRef) at every sync (the standard CPMM result).
///     The performance fee applies only to positive uplift over this benchmark, above a
///     high-water mark, and is charged by minting shares to the treasury (no asset movement).
contract HarborVault is ERC20, ReentrancyGuard {
    using PoolIdLibrary for PoolKey;
    using StateLibrary for IPoolManager;
    using SafeTransferLib for ERC20;
    using FixedPointMathLib for uint256;

    // ---------------------------------------------------------------- types

    enum Mode {
        ACTIVE,
        PARKED
    }

    // ---------------------------------------------------------------- config (immutable)

    IPoolManager public immutable poolManager;
    IPositionManager public immutable positionManager;
    IPriceOracle public immutable oracle;
    IERC4626 public immutable wethLending; // ERC-4626 vault for WETH
    IERC4626 public immutable usdcLending; // ERC-4626 vault for USDC
    ERC20 public immutable weth;
    ERC20 public immutable usdc;
    bool public immutable wethIsCurrency0;

    // ---------------------------------------------------------------- config (set once / owner)

    address public owner;
    address public callback;     // HarborCallback — the only address allowed to switch modes
    address public feeTreasury;
    IHarborHook public hook;

    PoolKey public poolKey;
    int24 public tickLower;
    int24 public tickUpper;
    bool public poolConfigured;

    uint16 public performanceFeeBps = 1000; // 10% of uplift over the benchmark, above HWM
    uint32 public minDwell = 10 minutes;    // minimum time between mode switches
    uint16 public parkConfirmBps = 300;     // local re-confirm: >=3% move from last switch price
    uint32 public maxOracleAge = 1 hours;

    // ---------------------------------------------------------------- state

    Mode public mode = Mode.PARKED; // starts parked; first activate() deploys to the pool
    uint256 public positionTokenId;
    uint128 public positionLiquidity;
    uint64 public lastSwitchAt;
    uint256 public lastSwitchPriceE8;

    // Reference benchmark: what a never-parking FULL-RANGE LP would be worth, E8 USD (the standard
    // CPMM law V*sqrt(pNow/pRef)). This is a conservative, auditable on-chain reference for the
    // performance fee. NOTE: when the vault runs a CONCENTRATED position, this full-range benchmark
    // does not capture the concentrated position's out-of-range behaviour; the rigorous, regime-by-
    // regime edge of parking a concentrated position vs. holding it is measured off-chain in
    // backtest/ (real market data, reproducible). Here it is a clean, never-too-generous baseline.
    uint256 public passiveValueE8;
    uint256 public benchRefPriceE8;
    uint256 public hwmUpliftE8; // high-water mark for the performance fee

    /// @dev Hook gate: 2 while the vault is executing a position-manager call, 1 otherwise.
    uint256 private _operating = 1;

    // ---------------------------------------------------------------- events

    event Deposited(address indexed user, uint256 wethIn, uint256 usdcIn, uint256 valueE8, uint256 shares);
    event Withdrawn(address indexed user, uint256 shares, uint256 wethOut, uint256 usdcOut);
    event Parked(uint256 priceE8, uint256 wethParked, uint256 usdcParked);
    event Activated(uint256 priceE8, uint128 liquidity);
    event BenchmarkSynced(uint256 passiveValueE8, uint256 actualValueE8, int256 upliftE8);
    event PerformanceFeeMinted(address indexed treasury, uint256 feeShares, uint256 feeValueE8);
    event CallbackSet(address indexed callback);
    event PoolConfigured(PoolId indexed poolId, int24 tickLower, int24 tickUpper);

    // ---------------------------------------------------------------- errors

    error OnlyOwner();
    error OnlyCallback();
    error ZeroAddress();
    error ZeroAmount();
    error AlreadyConfigured();
    error NotConfigured();
    error WrongMode();
    error DwellNotElapsed();
    error RegimeNotConfirmed();
    error StaleOracle();
    error InvalidPrice();
    error CallbackAlreadySet();
    error FeeTooHigh();

    modifier onlyOwner() {
        if (msg.sender != owner) revert OnlyOwner();
        _;
    }

    modifier onlyCallback() {
        if (msg.sender != callback) revert OnlyCallback();
        _;
    }

    // ---------------------------------------------------------------- construction

    constructor(
        IPoolManager _poolManager,
        IPositionManager _positionManager,
        IPriceOracle _oracle,
        IERC4626 _wethLending,
        IERC4626 _usdcLending,
        address _weth,
        address _usdc,
        address _owner,
        address _feeTreasury,
        address _permit2
    ) ERC20("Harbor ETH/USDC", "hbETHUSDC", 18) {
        if (
            address(_poolManager) == address(0) || address(_positionManager) == address(0)
                || address(_oracle) == address(0) || address(_wethLending) == address(0)
                || address(_usdcLending) == address(0) || _weth == address(0) || _usdc == address(0)
                || _owner == address(0) || _feeTreasury == address(0)
        ) revert ZeroAddress();

        poolManager = _poolManager;
        positionManager = _positionManager;
        oracle = _oracle;
        wethLending = _wethLending;
        usdcLending = _usdcLending;
        weth = ERC20(_weth);
        usdc = ERC20(_usdc);
        wethIsCurrency0 = _weth < _usdc;
        owner = _owner;
        feeTreasury = _feeTreasury;

        // One-time max approvals to the venues the vault routes through.
        ERC20(_weth).safeApprove(address(_positionManager), type(uint256).max);
        ERC20(_usdc).safeApprove(address(_positionManager), type(uint256).max);
        ERC20(_weth).safeApprove(address(_wethLending), type(uint256).max);
        ERC20(_usdc).safeApprove(address(_usdcLending), type(uint256).max);

        // The production v4 PositionManager settles funds via Permit2
        // (`permit2.transferFrom(payer, …)` — see v4-periphery PositionManager._pay), so the
        // vault must (1) grant the ERC-20 allowance TO Permit2 and (2) register Permit2's
        // internal allowance FOR the PositionManager as spender. Pass address(0) in unit tests
        // whose position-manager stand-in pulls directly via ERC-20 allowances.
        if (_permit2 != address(0)) {
            ERC20(_weth).safeApprove(_permit2, type(uint256).max);
            ERC20(_usdc).safeApprove(_permit2, type(uint256).max);
            IAllowanceTransfer(_permit2).approve(
                _weth, address(_positionManager), type(uint160).max, type(uint48).max
            );
            IAllowanceTransfer(_permit2).approve(
                _usdc, address(_positionManager), type(uint160).max, type(uint48).max
            );
        }
    }

    // ---------------------------------------------------------------- owner wiring

    function setCallback(address callback_) external onlyOwner {
        if (callback != address(0)) revert CallbackAlreadySet();
        if (callback_ == address(0)) revert ZeroAddress();
        callback = callback_;
        emit CallbackSet(callback_);
    }

    /// @notice One-time pool wiring. Also registers the pool with the Harbor hook.
    function configurePool(PoolKey calldata key, int24 _tickLower, int24 _tickUpper, IHarborHook _hook)
        external
        onlyOwner
    {
        if (poolConfigured) revert AlreadyConfigured();
        if (address(_hook) == address(0)) revert ZeroAddress();
        poolKey = key;
        tickLower = _tickLower;
        tickUpper = _tickUpper;
        hook = _hook;
        poolConfigured = true;
        _hook.registerPool(key);

        (uint256 p,) = _freshPrice();
        lastSwitchPriceE8 = p;
        benchRefPriceE8 = p;
        emit PoolConfigured(key.toId(), _tickLower, _tickUpper);
    }

    function setParams(uint16 _feeBps, uint32 _minDwell, uint16 _parkConfirmBps, uint32 _maxOracleAge)
        external
        onlyOwner
    {
        if (_feeBps > 3000) revert FeeTooHigh(); // hard cap 30%
        performanceFeeBps = _feeBps;
        minDwell = _minDwell;
        parkConfirmBps = _parkConfirmBps;
        maxOracleAge = _maxOracleAge;
    }

    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        owner = newOwner;
    }

    // ---------------------------------------------------------------- hook gate

    /// @notice True only while the vault itself is executing a position operation. The HarborHook
    /// consults this in beforeAdd/RemoveLiquidity so that all pool liquidity stays vault-owned.
    function isOperating() external view returns (bool) {
        return _operating == 2;
    }

    // ---------------------------------------------------------------- LP entry / exit

    /// @notice Deposit WETH + USDC; receive vault shares. Routed into the current mode.
    function deposit(uint256 wethIn, uint256 usdcIn)
        external
        nonReentrant
        returns (uint256 shares)
    {
        if (!poolConfigured) revert NotConfigured();
        if (wethIn == 0 && usdcIn == 0) revert ZeroAmount();

        // User entry needs a price to value the deposit, but must NOT be frozen by oracle
        // staleness (the operator-fed demo feed goes stale between pushes; a stale price is
        // applied symmetrically to the incoming deposit and the existing pool, so the share
        // ratio stays consistent). Freshness is enforced only on the regime switches.
        uint256 priceE8 = _priceForValuation();
        _syncBenchmark(priceE8);

        uint256 valueBefore = _totalValueE8(priceE8);
        uint256 valueIn = _valueE8(wethIn, usdcIn, priceE8);
        if (totalSupply > 0 && valueBefore == 0) revert ZeroAmount(); // no shares can be priced

        if (wethIn > 0) weth.safeTransferFrom(msg.sender, address(this), wethIn);
        if (usdcIn > 0) usdc.safeTransferFrom(msg.sender, address(this), usdcIn);

        if (mode == Mode.ACTIVE) {
            _addToPosition(wethIn, usdcIn);
        } else {
            _lendIdleBalances();
        }

        // Shares minted pro-rata on value. First depositor sets 1 share-unit == 1e-8 USD * 1e18.
        shares = totalSupply == 0 ? valueIn * 1e10 : valueIn * totalSupply / valueBefore;
        if (shares == 0) revert ZeroAmount();
        _mint(msg.sender, shares);

        passiveValueE8 += valueIn; // benchmark grows by the same deposit
        emit Deposited(msg.sender, wethIn, usdcIn, valueIn, shares);
    }

    /// @notice Burn shares; receive the pro-rata WETH + USDC from the current mode.
    function withdraw(uint256 shares)
        external
        nonReentrant
        returns (uint256 wethOut, uint256 usdcOut)
    {
        if (shares == 0) revert ZeroAmount();
        uint256 supply = totalSupply; // before burn

        // Redemption is pure pro-rata and price-independent: a holder must ALWAYS be able to exit,
        // regardless of oracle freshness. Read the price best-effort only to keep the passive
        // benchmark current; if the oracle is unavailable, skip the sync rather than block the exit.
        {
            (uint256 p,) = oracle.latestPrice();
            if (p != 0) _syncBenchmark(p);
        }

        // Pre-existing loose dust belongs to ALL holders (pro-rata); whatever the venue
        // withdrawal below releases belongs ENTIRELY to the departing holder (it was already
        // sized to their fraction). Snapshot dust first so the two are not conflated.
        uint256 wDust = weth.balanceOf(address(this));
        uint256 uDust = usdc.balanceOf(address(this));

        if (mode == Mode.ACTIVE && positionLiquidity > 0) {
            uint128 liqOut = uint128(uint256(positionLiquidity) * shares / supply);
            if (liqOut > 0) _decreasePosition(liqOut);
        } else if (mode == Mode.PARKED) {
            uint256 wShares = wethLending.balanceOf(address(this)) * shares / supply;
            uint256 uShares = usdcLending.balanceOf(address(this)) * shares / supply;
            if (wShares > 0) wethLending.redeem(wShares, address(this), address(this));
            if (uShares > 0) usdcLending.redeem(uShares, address(this), address(this));
        }

        wethOut = (weth.balanceOf(address(this)) - wDust) + wDust * shares / supply;
        usdcOut = (usdc.balanceOf(address(this)) - uDust) + uDust * shares / supply;

        _burn(msg.sender, shares);

        // Benchmark shrinks by the withdrawn fraction.
        passiveValueE8 -= passiveValueE8 * shares / supply;

        if (wethOut > 0) weth.safeTransfer(msg.sender, wethOut);
        if (usdcOut > 0) usdc.safeTransfer(msg.sender, usdcOut);
        emit Withdrawn(msg.sender, shares, wethOut, usdcOut);
    }

    // ---------------------------------------------------------------- mode switches (Reactive)

    /// @notice Shelter: exit the LP position and supply both assets to lending. Callable only by
    /// the HarborCallback (i.e., only via the cross-chain Reactive trigger).
    function park() external nonReentrant onlyCallback {
        if (mode != Mode.ACTIVE) revert WrongMode();
        if (block.timestamp < lastSwitchAt + minDwell) revert DwellNotElapsed();

        (uint256 priceE8,) = _freshPrice();
        // Local re-confirmation (defense-in-depth): the price must genuinely have moved since the
        // last switch. The Reactive contract is the regime detector; this guard stops a spurious
        // or manipulated trigger from forcing an exit in a flat market.
        if (_deviationBps(priceE8, lastSwitchPriceE8) < parkConfirmBps) revert RegimeNotConfirmed();

        _syncBenchmark(priceE8);

        // Burn whenever the position NFT exists — even with zero remaining liquidity (a full
        // withdrawal while ACTIVE can empty the position without deleting it). Leaving a stale
        // tokenId in PARKED mode would corrupt the mint-vs-increase choice on the next cycle.
        if (positionTokenId != 0) {
            _burnPosition();
        }
        uint256 wethBal = weth.balanceOf(address(this));
        uint256 usdcBal = usdc.balanceOf(address(this));
        _lendIdleBalances();

        mode = Mode.PARKED;
        lastSwitchAt = uint64(block.timestamp);
        lastSwitchPriceE8 = priceE8;
        emit Parked(priceE8, wethBal, usdcBal);
        _accrueFee(priceE8);
    }

    /// @notice Redeploy: pull both assets from lending and re-create the LP position. Callable
    /// only by the HarborCallback.
    function activate() external nonReentrant onlyCallback {
        if (mode != Mode.PARKED) revert WrongMode();
        if (block.timestamp < lastSwitchAt + minDwell) revert DwellNotElapsed();
        if (!poolConfigured) revert NotConfigured();

        (uint256 priceE8,) = _freshPrice();
        _syncBenchmark(priceE8);

        uint256 wShares = wethLending.balanceOf(address(this));
        uint256 uShares = usdcLending.balanceOf(address(this));
        if (wShares > 0) wethLending.redeem(wShares, address(this), address(this));
        if (uShares > 0) usdcLending.redeem(uShares, address(this), address(this));

        uint128 liq = _mintPosition(weth.balanceOf(address(this)), usdc.balanceOf(address(this)));

        mode = Mode.ACTIVE;
        lastSwitchAt = uint64(block.timestamp);
        lastSwitchPriceE8 = priceE8;
        emit Activated(priceE8, liq);
        _accrueFee(priceE8);
    }

    // ---------------------------------------------------------------- views

    function totalValueE8() external view returns (uint256) {
        (uint256 p,) = oracle.latestPrice();
        return _totalValueE8(p);
    }

    function pricePerShareE18() external view returns (uint256) {
        if (totalSupply == 0) return 1e18;
        (uint256 p,) = oracle.latestPrice();
        return _totalValueE8(p) * 1e28 / totalSupply / 1e10 * 1e10; // E8→E18 per share
    }

    /// @notice Harbor's value minus what a never-parking passive LP would hold. Positive = Harbor
    /// is beating passive LPing. This is the number the performance fee is charged on.
    function netYieldVsPassiveE8() external view returns (int256) {
        (uint256 p,) = oracle.latestPrice();
        uint256 passive = _projectedPassiveE8(p);
        return int256(_totalValueE8(p)) - int256(passive);
    }

    function currentMode() external view returns (Mode) {
        return mode;
    }

    // ---------------------------------------------------------------- internal: valuation

    /// @dev Fresh price for the regime switches (park/activate) and pool configuration: a valid,
    /// non-stale oracle reading. Staleness is a real defense here — a switch acting on an old or
    /// manipulated price is exactly what the guard prevents.
    function _freshPrice() internal view returns (uint256 priceE8, uint256 updatedAt) {
        (priceE8, updatedAt) = oracle.latestPrice();
        if (priceE8 == 0) revert InvalidPrice();
        if (block.timestamp > updatedAt + maxOracleAge) revert StaleOracle();
    }

    /// @dev Price for user-facing valuation (deposit). Requires a valid (non-zero) reading but does
    /// NOT enforce staleness — user entry/exit must never be frozen by an operator-fed feed going
    /// quiet. (Withdraw needs no price at all; its payout is pure pro-rata.)
    function _priceForValuation() internal view returns (uint256 priceE8) {
        (priceE8,) = oracle.latestPrice();
        if (priceE8 == 0) revert InvalidPrice();
    }

    function _valueE8(uint256 wethAmt, uint256 usdcAmt, uint256 priceE8) internal pure returns (uint256) {
        return wethAmt * priceE8 / 1e18 + usdcAmt * 1e2;
    }

    function _totalValueE8(uint256 priceE8) internal view returns (uint256 v) {
        // Loose balances (dust + in-flight).
        v = _valueE8(weth.balanceOf(address(this)), usdc.balanceOf(address(this)), priceE8);

        // Lending positions.
        uint256 wShares = wethLending.balanceOf(address(this));
        uint256 uShares = usdcLending.balanceOf(address(this));
        if (wShares > 0) v += wethLending.convertToAssets(wShares) * priceE8 / 1e18;
        if (uShares > 0) v += usdcLending.convertToAssets(uShares) * 1e2;

        // LP position.
        if (positionLiquidity > 0) {
            (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(poolKey.toId());
            (uint256 a0, uint256 a1) = LiquidityAmounts.getAmountsForLiquidity(
                sqrtPriceX96,
                TickMath.getSqrtPriceAtTick(tickLower),
                TickMath.getSqrtPriceAtTick(tickUpper),
                positionLiquidity
            );
            (uint256 wethAmt, uint256 usdcAmt) = wethIsCurrency0 ? (a0, a1) : (a1, a0);
            v += _valueE8(wethAmt, usdcAmt, priceE8);
        }
    }

    // ---------------------------------------------------------------- internal: benchmark + fee

    /// @dev Evolve the passive benchmark to the current price: a full-range CPMM LP's value scales
    /// as sqrt(pNow/pRef) between observations (standard result; fees excluded — which makes the
    /// benchmark conservative in Harbor's favor only during ACTIVE periods where Harbor itself
    /// also earns those fees, and exact during PARKED periods, where the comparison matters).
    function _syncBenchmark(uint256 priceE8) internal {
        if (benchRefPriceE8 == 0 || passiveValueE8 == 0) {
            benchRefPriceE8 = priceE8;
            return;
        }
        if (priceE8 != benchRefPriceE8) {
            // sqrt(pNow/pRef) with 1e9 fixed-point intermediate: sqrt(pNow * 1e18 / pRef) / 1e9
            uint256 ratioSqrtE9 = (priceE8 * 1e18 / benchRefPriceE8).sqrt();
            passiveValueE8 = passiveValueE8 * ratioSqrtE9 / 1e9;
            benchRefPriceE8 = priceE8;
        }
    }

    function _projectedPassiveE8(uint256 priceE8) internal view returns (uint256) {
        if (benchRefPriceE8 == 0 || passiveValueE8 == 0) return passiveValueE8;
        if (priceE8 == benchRefPriceE8) return passiveValueE8;
        uint256 ratioSqrtE9 = (priceE8 * 1e18 / benchRefPriceE8).sqrt();
        return passiveValueE8 * ratioSqrtE9 / 1e9;
    }

    /// @dev Charge the performance fee on new positive uplift above the high-water mark by minting
    /// shares to the treasury (dilution-based — no asset movement, no liquidity disruption).
    function _accrueFee(uint256 priceE8) internal {
        uint256 actual = _totalValueE8(priceE8);
        uint256 passive = passiveValueE8;
        int256 uplift = int256(actual) - int256(passive);
        emit BenchmarkSynced(passive, actual, uplift);

        if (uplift <= 0) return;
        uint256 upliftU = uint256(uplift);
        if (upliftU <= hwmUpliftE8) return;

        uint256 newUplift = upliftU - hwmUpliftE8;
        uint256 feeValueE8 = newUplift * performanceFeeBps / 10_000;
        hwmUpliftE8 = upliftU;

        if (feeValueE8 == 0 || totalSupply == 0 || actual <= feeValueE8) return;
        uint256 feeShares = feeValueE8 * totalSupply / (actual - feeValueE8);
        if (feeShares == 0) return;
        _mint(feeTreasury, feeShares);
        emit PerformanceFeeMinted(feeTreasury, feeShares, feeValueE8);
    }

    function _deviationBps(uint256 a, uint256 b) internal pure returns (uint256) {
        if (b == 0) return type(uint256).max;
        uint256 diff = a > b ? a - b : b - a;
        return diff * 10_000 / b;
    }

    // ---------------------------------------------------------------- internal: venue plumbing

    function _lendIdleBalances() internal {
        uint256 wBal = weth.balanceOf(address(this));
        uint256 uBal = usdc.balanceOf(address(this));
        if (wBal > 0) wethLending.deposit(wBal, address(this));
        if (uBal > 0) usdcLending.deposit(uBal, address(this));
    }

    function _computeLiquidity(uint256 wethAmt, uint256 usdcAmt) internal view returns (uint128) {
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(poolKey.toId());
        (uint256 a0, uint256 a1) = wethIsCurrency0 ? (wethAmt, usdcAmt) : (usdcAmt, wethAmt);
        return LiquidityAmounts.getLiquidityForAmounts(
            sqrtPriceX96,
            TickMath.getSqrtPriceAtTick(tickLower),
            TickMath.getSqrtPriceAtTick(tickUpper),
            a0,
            a1
        );
    }

    /// @dev Max amounts for a liquidity add must be the LIQUIDITY-IMPLIED amounts (plus rounding
    /// headroom), not the full available balances: any surplus of the unbalanced side then stays
    /// in the vault as dust and remains counted in `totalValue` — matching how the real position
    /// manager settles only what the liquidity requires.
    function _impliedMaxes(uint128 liq, uint256 wethAvail, uint256 usdcAvail)
        internal
        view
        returns (uint128 a0Max, uint128 a1Max)
    {
        (uint160 sqrtPriceX96,,,) = poolManager.getSlot0(poolKey.toId());
        (uint256 a0, uint256 a1) = LiquidityAmounts.getAmountsForLiquidity(
            sqrtPriceX96, TickMath.getSqrtPriceAtTick(tickLower), TickMath.getSqrtPriceAtTick(tickUpper), liq
        );
        // +1 wei rounding headroom, capped at what the vault actually holds.
        (uint256 avail0, uint256 avail1) = wethIsCurrency0 ? (wethAvail, usdcAvail) : (usdcAvail, wethAvail);
        uint256 m0 = a0 + 1 > avail0 ? avail0 : a0 + 1;
        uint256 m1 = a1 + 1 > avail1 ? avail1 : a1 + 1;
        a0Max = uint128(m0);
        a1Max = uint128(m1);
    }

    function _mintPosition(uint256 wethAmt, uint256 usdcAmt) internal returns (uint128 liq) {
        liq = _computeLiquidity(wethAmt, usdcAmt);
        if (liq == 0) return 0;
        (uint128 a0Max, uint128 a1Max) = _impliedMaxes(liq, wethAmt, usdcAmt);

        bytes memory actions = abi.encodePacked(uint8(Actions.MINT_POSITION), uint8(Actions.SETTLE_PAIR));
        bytes[] memory params = new bytes[](2);
        params[0] = abi.encode(
            poolKey, tickLower, tickUpper, uint256(liq), a0Max, a1Max, address(this), bytes("")
        );
        params[1] = abi.encode(poolKey.currency0, poolKey.currency1);

        uint256 expectedId = positionManager.nextTokenId();
        _execPosm(actions, params);
        positionTokenId = expectedId;
        positionLiquidity = liq;
    }

    function _addToPosition(uint256 wethAmt, uint256 usdcAmt) internal {
        if (positionTokenId == 0) {
            _mintPosition(wethAmt, usdcAmt);
            return;
        }
        uint128 liq = _computeLiquidity(wethAmt, usdcAmt);
        if (liq == 0) return;
        (uint128 a0Max, uint128 a1Max) = _impliedMaxes(liq, wethAmt, usdcAmt);

        bytes memory actions = abi.encodePacked(uint8(Actions.INCREASE_LIQUIDITY), uint8(Actions.SETTLE_PAIR));
        bytes[] memory params = new bytes[](2);
        params[0] = abi.encode(positionTokenId, uint256(liq), a0Max, a1Max, bytes(""));
        params[1] = abi.encode(poolKey.currency0, poolKey.currency1);
        _execPosm(actions, params);
        positionLiquidity += liq;
    }

    function _decreasePosition(uint128 liq) internal {
        bytes memory actions = abi.encodePacked(uint8(Actions.DECREASE_LIQUIDITY), uint8(Actions.TAKE_PAIR));
        bytes[] memory params = new bytes[](2);
        params[0] = abi.encode(positionTokenId, uint256(liq), uint128(0), uint128(0), bytes(""));
        params[1] = abi.encode(poolKey.currency0, poolKey.currency1, address(this));
        _execPosm(actions, params);
        positionLiquidity -= liq;
    }

    function _burnPosition() internal {
        bytes memory actions = abi.encodePacked(uint8(Actions.BURN_POSITION), uint8(Actions.TAKE_PAIR));
        bytes[] memory params = new bytes[](2);
        params[0] = abi.encode(positionTokenId, uint128(0), uint128(0), bytes(""));
        params[1] = abi.encode(poolKey.currency0, poolKey.currency1, address(this));
        _execPosm(actions, params);
        positionTokenId = 0;
        positionLiquidity = 0;
    }

    function _execPosm(bytes memory actions, bytes[] memory params) internal {
        _operating = 2;
        positionManager.modifyLiquidities(abi.encode(actions, params), block.timestamp);
        _operating = 1;
    }
}
