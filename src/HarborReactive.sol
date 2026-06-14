// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {AbstractReactive} from "reactive-lib/abstract-base/AbstractReactive.sol";
import {IReactive} from "reactive-lib/interfaces/IReactive.sol";

/// @title HarborReactive
/// @notice The Reactive Smart Contract that makes Harbor autonomous. Deployed on Reactive Network,
/// it subscribes to ETH/USD price-update events on a reference chain and decides, on-chain and
/// trustlessly, when the market regime has changed:
///
///   - STORM:  price deviates from the rolling anchor by >= `parkThresholdBps` for
///             `breachObservations` CONSECUTIVE observations → emit a PARK callback to Unichain.
///   - CALM:   while parked, deviation stays <= `activateThresholdBps` for
///             `calmObservations` consecutive observations → emit an ACTIVATE callback.
///
/// Requiring a SUSTAINED breach (multiple observations, not a single print) is the anti-MEV /
/// anti-manipulation defense: a one-block price spike cannot flip the vault. Hysteresis (a lower
/// re-entry threshold than the exit threshold) prevents park/activate churn.
contract HarborReactive is AbstractReactive {
    // ---------------------------------------------------------------- config

    uint256 public immutable sourceChainId;      // chain emitting the price events
    address public immutable priceSource;        // PriceEmitter (demo) or price feed adapter
    uint256 public immutable destinationChainId; // Unichain
    address public immutable callbackContract;   // HarborCallback on Unichain

    uint64 public constant CALLBACK_GAS_LIMIT = 1_000_000;

    /// @dev keccak256("PriceUpdated(uint256)")
    uint256 public constant PRICE_UPDATED_TOPIC0 =
        uint256(keccak256("PriceUpdated(uint256)"));

    uint16 public immutable parkThresholdBps;     // e.g. 500 = 5% deviation = storm
    uint16 public immutable activateThresholdBps; // e.g. 200 = back within 2% = calm (hysteresis)
    uint8 public immutable breachObservations;    // consecutive breaches required to PARK
    uint8 public immutable calmObservations;      // consecutive calm prints required to ACTIVATE

    // ---------------------------------------------------------------- state (lives in the RVM)

    uint256 public anchorPriceE8; // rolling reference price for deviation measurement
    uint8 public breachCount;
    uint8 public calmCount;
    bool public parked;

    event RegimeObservation(uint256 priceE8, uint256 deviationBps, uint8 breachCount, uint8 calmCount, bool parked);
    event ParkSignal(uint256 priceE8, uint256 deviationBps);
    event ActivateSignal(uint256 priceE8);

    error InvalidConfig();

    constructor(
        uint256 _sourceChainId,
        address _priceSource,
        uint256 _destinationChainId,
        address _callbackContract,
        uint16 _parkThresholdBps,
        uint16 _activateThresholdBps,
        uint8 _breachObservations,
        uint8 _calmObservations,
        uint256 _initialAnchorPriceE8,
        bool _initialParked
    ) payable {
        if (
            _priceSource == address(0) || _callbackContract == address(0) || _parkThresholdBps == 0
                || _activateThresholdBps >= _parkThresholdBps || _breachObservations == 0
                || _calmObservations == 0 || _initialAnchorPriceE8 == 0
        ) revert InvalidConfig();

        sourceChainId = _sourceChainId;
        priceSource = _priceSource;
        destinationChainId = _destinationChainId;
        callbackContract = _callbackContract;
        parkThresholdBps = _parkThresholdBps;
        activateThresholdBps = _activateThresholdBps;
        breachObservations = _breachObservations;
        calmObservations = _calmObservations;
        anchorPriceE8 = _initialAnchorPriceE8;
        // Genesis alignment: the regime detector must start in the same state as the vault
        // (the vault deploys PARKED, so the detector's first real transition is ACTIVATE).
        parked = _initialParked;

        // Subscribe on the Reactive Network deployment (not inside the RVM copy).
        if (!vm) {
            service.subscribe(
                _sourceChainId,
                _priceSource,
                PRICE_UPDATED_TOPIC0,
                REACTIVE_IGNORE,
                REACTIVE_IGNORE,
                REACTIVE_IGNORE
            );
        }
    }

    // ---------------------------------------------------------------- reactive entrypoint

    function react(LogRecord calldata log) external vmOnly {
        // Only the subscribed price source can reach this, but be defensive anyway.
        if (log._contract != priceSource || log.chain_id != sourceChainId) return;
        if (log.topic_0 != PRICE_UPDATED_TOPIC0) return;

        uint256 priceE8 = abi.decode(log.data, (uint256));
        if (priceE8 == 0) return;

        uint256 devBps = _deviationBps(priceE8, anchorPriceE8);

        if (!parked) {
            if (devBps >= parkThresholdBps) {
                // Sustained-breach counting: a single spike is never enough.
                unchecked { breachCount++; }
                if (breachCount >= breachObservations) {
                    parked = true;
                    breachCount = 0;
                    calmCount = 0;
                    emit ParkSignal(priceE8, devBps);
                    emit Callback(
                        destinationChainId,
                        callbackContract,
                        CALLBACK_GAS_LIMIT,
                        abi.encodeWithSignature("park(address)", address(0))
                    );
                }
            } else {
                breachCount = 0;
                // Calm market: let the anchor drift toward the live price (slow EMA, 1/8 weight)
                // so ordinary trend does not eventually read as a storm.
                anchorPriceE8 = (anchorPriceE8 * 7 + priceE8) / 8;
            }
        } else {
            if (devBps <= activateThresholdBps) {
                unchecked { calmCount++; }
                if (calmCount >= calmObservations) {
                    parked = false;
                    calmCount = 0;
                    breachCount = 0;
                    // Re-anchor at the new level: the storm moved the market; calm is judged
                    // against where the price settled, not where it was before the storm.
                    anchorPriceE8 = priceE8;
                    emit ActivateSignal(priceE8);
                    emit Callback(
                        destinationChainId,
                        callbackContract,
                        CALLBACK_GAS_LIMIT,
                        abi.encodeWithSignature("activate(address)", address(0))
                    );
                }
            } else {
                calmCount = 0;
                // While parked, keep tracking the storm: judge "calm" against the most recent
                // price so a market that crashes and stabilizes lower can still re-activate.
                anchorPriceE8 = (anchorPriceE8 * 7 + priceE8) / 8;
            }
        }

        emit RegimeObservation(priceE8, devBps, breachCount, calmCount, parked);
    }

    function _deviationBps(uint256 a, uint256 b) internal pure returns (uint256) {
        if (b == 0) return type(uint256).max;
        uint256 diff = a > b ? a - b : b - a;
        return diff * 10_000 / b;
    }
}
