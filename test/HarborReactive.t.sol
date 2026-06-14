// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {IReactive} from "reactive-lib/interfaces/IReactive.sol";
import {HarborReactive} from "../src/HarborReactive.sol";

/// @notice Unit tests for the regime-detection logic of the Reactive Smart Contract. In a test
/// environment the system contract at the Reactive service address has no code, so the contract
/// self-detects as an RVM instance (`vm = true`): `react()` is callable directly and constructor
/// subscription is skipped — exactly the surface we want to test.
contract HarborReactiveTest is Test {
    HarborReactive reactive;

    uint256 constant SRC_CHAIN = 11155111; // reference chain id (demo source)
    uint256 constant DST_CHAIN = 1301; // Unichain Sepolia

    address source = address(0x5045);
    address callbackContract = address(0xCA11);

    uint256 constant ANCHOR = 3000 * 1e8;
    uint16 constant PARK_BPS = 500; // 5%
    uint16 constant CALM_BPS = 200; // 2%
    uint8 constant BREACH_N = 3;
    uint8 constant CALM_M = 3;

    event ParkSignal(uint256 priceE8, uint256 deviationBps);
    event ActivateSignal(uint256 priceE8);
    event Callback(uint256 indexed chain_id, address indexed _contract, uint64 indexed gas_limit, bytes payload);

    function setUp() public {
        reactive = new HarborReactive(
            SRC_CHAIN, source, DST_CHAIN, callbackContract, PARK_BPS, CALM_BPS, BREACH_N, CALM_M, ANCHOR, false
        );
    }

    function _log(uint256 priceE8) internal view returns (IReactive.LogRecord memory) {
        return IReactive.LogRecord({
            chain_id: SRC_CHAIN,
            _contract: source,
            topic_0: uint256(keccak256("PriceUpdated(uint256)")),
            topic_1: 0,
            topic_2: 0,
            topic_3: 0,
            data: abi.encode(priceE8),
            block_number: block.number,
            op_code: 0,
            block_hash: 0,
            tx_hash: 0,
            log_index: 0
        });
    }

    function test_config() public view {
        assertEq(reactive.anchorPriceE8(), ANCHOR);
        assertEq(reactive.parkThresholdBps(), PARK_BPS);
        assertEq(reactive.activateThresholdBps(), CALM_BPS);
        assertFalse(reactive.parked());
    }

    function test_invalidConfig_reverts() public {
        // Hysteresis violated: activate threshold must be strictly below park threshold.
        vm.expectRevert(HarborReactive.InvalidConfig.selector);
        new HarborReactive(SRC_CHAIN, source, DST_CHAIN, callbackContract, 300, 300, 3, 3, ANCHOR, false);
    }

    function test_singleSpike_doesNotPark() public {
        // One +6% print — a manipulable single-block spike must NOT trigger.
        reactive.react(_log(ANCHOR * 106 / 100));
        assertFalse(reactive.parked());
        assertEq(reactive.breachCount(), 1);
    }

    function test_spikeThenCalm_resetsBreachCount() public {
        reactive.react(_log(ANCHOR * 106 / 100));
        reactive.react(_log(ANCHOR)); // back to anchor
        assertEq(reactive.breachCount(), 0);
        assertFalse(reactive.parked());
    }

    function test_sustainedBreach_parks() public {
        uint256 stormPrice = ANCHOR * 92 / 100; // -8%
        reactive.react(_log(stormPrice));
        reactive.react(_log(stormPrice));
        assertFalse(reactive.parked());

        // Third consecutive breach fires the cross-chain PARK callback.
        vm.expectEmit(true, true, true, true);
        emit Callback(DST_CHAIN, callbackContract, 1_000_000, abi.encodeWithSignature("park(address)", address(0)));
        reactive.react(_log(stormPrice));
        assertTrue(reactive.parked());
        assertEq(reactive.breachCount(), 0);
    }

    function test_whileParked_stormContinues_noActivate() public {
        _park();
        // Still volatile vs the rolling anchor → calm count stays at zero.
        reactive.react(_log(ANCHOR * 80 / 100));
        assertEq(reactive.calmCount(), 0);
        assertTrue(reactive.parked());
    }

    function test_calmAfterStorm_activates() public {
        _park();
        // The market settles at the new lower level. The rolling anchor converges to it, after
        // which prints read as calm; M consecutive calm prints re-activate.
        // The rolling anchor converges by 1/8 per print (gap 240 -> within the 2% band needs ~12
        // prints), then 3 consecutive calm prints fire the activation: ~15 prints total.
        uint256 settled = ANCHOR * 92 / 100;
        for (uint256 i; i < 30; i++) {
            reactive.react(_log(settled));
            if (!reactive.parked()) break;
        }
        assertFalse(reactive.parked());
    }

    function test_activate_emitsCallback() public {
        _park();
        uint256 settled = ANCHOR * 92 / 100;
        // Converge the anchor until one more calm print will trigger activation.
        for (uint256 i; i < 20; i++) {
            if (reactive.calmCount() == CALM_M - 1) break;
            reactive.react(_log(settled));
        }
        assertEq(reactive.calmCount(), CALM_M - 1);
        vm.expectEmit(true, true, true, true);
        emit Callback(
            DST_CHAIN, callbackContract, 1_000_000, abi.encodeWithSignature("activate(address)", address(0))
        );
        reactive.react(_log(settled));
        assertFalse(reactive.parked());
    }

    function test_ignoresWrongSource() public {
        IReactive.LogRecord memory log = _log(ANCHOR * 80 / 100);
        log._contract = address(0xBAD);
        reactive.react(log);
        assertEq(reactive.breachCount(), 0);
    }

    function test_ignoresWrongChain() public {
        IReactive.LogRecord memory log = _log(ANCHOR * 80 / 100);
        log.chain_id = 999;
        reactive.react(log);
        assertEq(reactive.breachCount(), 0);
    }

    function test_ignoresZeroPrice() public {
        reactive.react(_log(0));
        assertEq(reactive.breachCount(), 0);
    }

    function test_anchorDriftsInCalm() public {
        uint256 anchorBefore = reactive.anchorPriceE8();
        reactive.react(_log(ANCHOR * 101 / 100)); // +1%, calm
        assertGt(reactive.anchorPriceE8(), anchorBefore);
    }

    function _park() internal {
        uint256 stormPrice = ANCHOR * 92 / 100;
        reactive.react(_log(stormPrice));
        reactive.react(_log(stormPrice));
        reactive.react(_log(stormPrice));
        assertTrue(reactive.parked());
    }
}
