// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {ERC20} from "solmate/src/tokens/ERC20.sol";
import {HarborVault} from "../src/HarborVault.sol";

/// @notice Demo helper: deposits WETH + USDC into the Harbor vault.
/// Required env: PRIVATE_KEY, VAULT, WETH_IN (wei), USDC_IN (1e6)
contract SeedDeposit is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        HarborVault vault = HarborVault(vm.envAddress("VAULT"));
        uint256 wethIn = vm.envUint("WETH_IN");
        uint256 usdcIn = vm.envUint("USDC_IN");

        vm.startBroadcast(pk);
        ERC20(address(vault.weth())).approve(address(vault), wethIn);
        ERC20(address(vault.usdc())).approve(address(vault), usdcIn);
        uint256 shares = vault.deposit(wethIn, usdcIn);
        vm.stopBroadcast();

        console.log("Deposited; shares minted:", shares);
        console.log("Vault total value (USD 1e8):", vault.totalValueE8());
        console.log("Mode (0=ACTIVE,1=PARKED):", uint8(vault.currentMode()));
    }
}
