// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {PriceEmitter} from "../src/PriceEmitter.sol";

/// @notice Deploys the demo PriceEmitter on the SOURCE chain — the volatility feed the
/// HarborReactive contract subscribes to. The operator pushes prices to it to drive the demo.
///
/// Required env: PRIVATE_KEY, INITIAL_PRICE_E8
contract DeployEmitter is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        uint256 initialPriceE8 = vm.envUint("INITIAL_PRICE_E8");

        vm.startBroadcast(pk);
        PriceEmitter emitter = new PriceEmitter(vm.addr(pk), initialPriceE8);
        vm.stopBroadcast();

        console.log("PriceEmitter (source feed):", address(emitter));
    }
}
