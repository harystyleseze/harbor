// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {HarborReactive} from "../src/HarborReactive.sol";

/// @notice Deploys the HarborReactive regime detector on Reactive Network.
///
/// Required env:
///   PRIVATE_KEY          deployer key (funded with REACT for callback gas)
///   SRC_CHAIN_ID         chain id where the PriceEmitter lives
///   PRICE_SOURCE         PriceEmitter address on the source chain
///   DST_CHAIN_ID         Unichain chain id (1301 for Sepolia)
///   CALLBACK_CONTRACT    HarborCallback address on Unichain
///   INITIAL_PRICE_E8     starting anchor price (match the emitter)
/// Optional env (defaults tuned for the demo):
///   PARK_BPS (500)  ACTIVATE_BPS (200)  BREACH_N (3)  CALM_M (3)  FUND_WEI (0)
contract DeployReactive is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");

        uint256 srcChain = vm.envUint("SRC_CHAIN_ID");
        address priceSource = vm.envAddress("PRICE_SOURCE");
        uint256 dstChain = vm.envUint("DST_CHAIN_ID");
        address callbackContract = vm.envAddress("CALLBACK_CONTRACT");
        uint256 anchor = vm.envUint("INITIAL_PRICE_E8");

        uint16 parkBps = uint16(vm.envOr("PARK_BPS", uint256(500)));
        uint16 activateBps = uint16(vm.envOr("ACTIVATE_BPS", uint256(200)));
        uint8 breachN = uint8(vm.envOr("BREACH_N", uint256(3)));
        uint8 calmM = uint8(vm.envOr("CALM_M", uint256(3)));
        uint256 fund = vm.envOr("FUND_WEI", uint256(0));

        vm.startBroadcast(pk);
        HarborReactive reactive = new HarborReactive{value: fund}(
            srcChain, priceSource, dstChain, callbackContract, parkBps, activateBps, breachN, calmM, anchor, vm.envOr("INITIAL_PARKED", false)
        );
        vm.stopBroadcast();

        console.log("HarborReactive:", address(reactive));
        console.log("Watching PriceUpdated on chain", srcChain, "source", priceSource);
        console.log("Will trigger park/activate on chain", dstChain);
    }
}
