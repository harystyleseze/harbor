// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {PriceEmitter} from "../src/PriceEmitter.sol";

/// @notice Demo driver: pushes a price repeatedly to the source-chain PriceEmitter so the
/// HarborReactive contract observes a SUSTAINED regime change (storm or calm) and fires its
/// cross-chain callback. Run with a storm price to trigger PARK; run with prints near the
/// settled level to converge the anchor and trigger ACTIVATE.
///
/// Required env: PRIVATE_KEY, EMITTER, TARGET_PRICE_E8
/// Optional env: PUSH_COUNT (default 3)
contract SimulateStorm is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        PriceEmitter emitter = PriceEmitter(vm.envAddress("EMITTER"));
        uint256 target = vm.envUint("TARGET_PRICE_E8");
        uint256 count = vm.envOr("PUSH_COUNT", uint256(3));

        vm.startBroadcast(pk);
        for (uint256 i; i < count; i++) {
            emitter.pushPrice(target);
        }
        vm.stopBroadcast();

        console.log("Pushed price", target, "x", count);
        console.log("If sustained past the threshold, HarborReactive fires the cross-chain switch.");
    }
}
