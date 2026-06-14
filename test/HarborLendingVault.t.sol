// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {MockERC20} from "solmate/src/test/utils/mocks/MockERC20.sol";
import {HarborLendingVault} from "../src/HarborLendingVault.sol";

contract HarborLendingVaultTest is Test {
    HarborLendingVault lending;
    MockERC20 usdc;
    address alice = address(0xA11CE);
    address bob = address(0xB0B);

    function setUp() public {
        usdc = new MockERC20("USD Coin", "USDC", 6);
        lending = new HarborLendingVault(address(usdc), "Harbor Lending USDC", "hlUSDC");

        usdc.mint(alice, 100_000 * 1e6);
        usdc.mint(bob, 100_000 * 1e6);
        vm.prank(alice);
        usdc.approve(address(lending), type(uint256).max);
        vm.prank(bob);
        usdc.approve(address(lending), type(uint256).max);
    }

    function test_metadata() public view {
        assertEq(lending.asset(), address(usdc));
        assertEq(lending.decimals(), 6);
        assertEq(lending.name(), "Harbor Lending USDC");
    }

    function test_deposit_firstMintsOneToOne() public {
        vm.prank(alice);
        uint256 shares = lending.deposit(1000 * 1e6, alice);
        assertEq(shares, 1000 * 1e6);
        assertEq(lending.balanceOf(alice), shares);
        assertEq(lending.totalAssets(), 1000 * 1e6);
    }

    function test_deposit_zeroReverts() public {
        vm.prank(alice);
        vm.expectRevert(HarborLendingVault.ZeroAmount.selector);
        lending.deposit(0, alice);
    }

    function test_redeem_returnsAssets() public {
        vm.prank(alice);
        uint256 shares = lending.deposit(1000 * 1e6, alice);
        uint256 before = usdc.balanceOf(alice);
        vm.prank(alice);
        uint256 assets = lending.redeem(shares, alice, alice);
        assertEq(assets, 1000 * 1e6);
        assertEq(usdc.balanceOf(alice), before + assets);
        assertEq(lending.balanceOf(alice), 0);
    }

    function test_fundYield_raisesSharePriceForAll() public {
        vm.prank(alice);
        uint256 aShares = lending.deposit(1000 * 1e6, alice);
        vm.prank(bob);
        lending.deposit(1000 * 1e6, bob);

        // Real on-chain yield funding: 100 USDC enters the vault.
        usdc.mint(address(this), 100 * 1e6);
        usdc.approve(address(lending), type(uint256).max);
        lending.fundYield(100 * 1e6);

        // Each depositor's claim grew by 50 USDC.
        assertEq(lending.convertToAssets(aShares), 1050 * 1e6);
        vm.prank(alice);
        uint256 assets = lending.redeem(aShares, alice, alice);
        assertEq(assets, 1050 * 1e6);
    }

    function test_redeem_byApprovedSpender() public {
        vm.prank(alice);
        uint256 shares = lending.deposit(1000 * 1e6, alice);
        vm.prank(alice);
        lending.approve(bob, shares);
        vm.prank(bob);
        uint256 assets = lending.redeem(shares, bob, alice);
        assertEq(assets, 1000 * 1e6);
        assertEq(usdc.balanceOf(bob), 101_000 * 1e6);
    }

    function test_redeem_unapprovedSpenderReverts() public {
        vm.prank(alice);
        uint256 shares = lending.deposit(1000 * 1e6, alice);
        vm.prank(bob);
        vm.expectRevert(HarborLendingVault.NotAllowed.selector);
        lending.redeem(shares, bob, alice);
    }

    function test_secondDepositor_proRataAfterYield() public {
        vm.prank(alice);
        lending.deposit(1000 * 1e6, alice);
        usdc.mint(address(this), 1000 * 1e6);
        usdc.approve(address(lending), type(uint256).max);
        lending.fundYield(1000 * 1e6); // share price doubles

        vm.prank(bob);
        uint256 bShares = lending.deposit(1000 * 1e6, bob);
        // Bob's 1000 USDC buys half as many shares as Alice's did.
        assertEq(bShares, 500 * 1e6);
        assertEq(lending.convertToAssets(bShares), 1000 * 1e6);
    }
}
