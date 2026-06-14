// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {HarborCallback} from "../src/HarborCallback.sol";

/// @dev Records mode-switch calls so the relay can be tested in isolation.
contract VaultSwitchStub {
    uint256 public parkCalls;
    uint256 public activateCalls;

    function park() external {
        parkCalls++;
    }

    function activate() external {
        activateCalls++;
    }
}

contract HarborCallbackTest is Test {
    HarborCallback cb;
    VaultSwitchStub vaultStub;

    address proxy = address(0x9999); // Reactive Network callback proxy
    address deployer = address(0xDE9); // becomes the authorized rvm_id

    function setUp() public {
        vaultStub = new VaultSwitchStub();
        vm.prank(deployer);
        cb = new HarborCallback(proxy, address(vaultStub));
    }

    function test_park_fromProxyWithRvmId() public {
        vm.prank(proxy);
        cb.park(deployer);
        assertEq(vaultStub.parkCalls(), 1);
    }

    function test_activate_fromProxyWithRvmId() public {
        vm.prank(proxy);
        cb.activate(deployer);
        assertEq(vaultStub.activateCalls(), 1);
    }

    function test_park_revertsForNonProxySender() public {
        vm.prank(address(0xBAD));
        vm.expectRevert();
        cb.park(deployer);
    }

    function test_park_revertsForWrongRvmId() public {
        vm.prank(proxy);
        vm.expectRevert();
        cb.park(address(0xBAD));
    }

    function test_activate_revertsForNonProxySender() public {
        vm.expectRevert();
        cb.activate(deployer);
    }

    function test_zeroVault_reverts() public {
        vm.expectRevert(HarborCallback.ZeroAddress.selector);
        new HarborCallback(proxy, address(0));
    }
}
