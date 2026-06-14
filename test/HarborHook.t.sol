// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {Deployers} from "@uniswap/v4-core/test/utils/Deployers.sol";

import {Hooks} from "v4-core/libraries/Hooks.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {ModifyLiquidityParams} from "v4-core/types/PoolOperation.sol";

import {HarborHook} from "../src/HarborHook.sol";

/// @dev Minimal vault stand-in exposing the operation gate the hook consults.
contract GateStub {
    bool public operating;

    function setOperating(bool v) external {
        operating = v;
    }

    function isOperating() external view returns (bool) {
        return operating;
    }

    function registerPool(HarborHook hook, PoolKey calldata key) external {
        hook.registerPool(key);
    }
}

contract HarborHookTest is Test, Deployers {
    using PoolIdLibrary for PoolKey;

    HarborHook hook;
    GateStub vaultStub;
    address admin = address(this);

    function setUp() public {
        deployFreshManagerAndRouters();
        deployMintAndApprove2Currencies();

        uint160 flags = uint160(
            Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG
        );
        deployCodeTo("HarborHook.sol:HarborHook", abi.encode(manager, admin), address(flags));
        hook = HarborHook(address(flags));

        vaultStub = new GateStub();
        hook.setVault(address(vaultStub));
    }

    function test_permissions() public view {
        Hooks.Permissions memory p = hook.getHookPermissions();
        assertTrue(p.beforeInitialize);
        assertTrue(p.beforeAddLiquidity);
        assertTrue(p.beforeRemoveLiquidity);
        assertFalse(p.afterSwap);
        assertFalse(p.beforeSwap);
        assertFalse(p.afterAddLiquidity);
        assertFalse(p.afterRemoveLiquidity);
    }

    function test_setVault_reSettableByOwner() public {
        // Re-pointing is allowed so a redeployed vault can reuse the hook + its pool.
        hook.setVault(address(0xDEAD));
        assertEq(hook.vault(), address(0xDEAD));
        hook.setVault(address(vaultStub));
        assertEq(hook.vault(), address(vaultStub));
    }

    function test_setVault_rejectsZero() public {
        vm.expectRevert(HarborHook.ZeroAddress.selector);
        hook.setVault(address(0));
    }

    function test_setVault_onlyOwner() public {
        uint160 flags = uint160(
            Hooks.BEFORE_INITIALIZE_FLAG | Hooks.BEFORE_ADD_LIQUIDITY_FLAG | Hooks.BEFORE_REMOVE_LIQUIDITY_FLAG
                | uint160(1 << 80)
        );
        deployCodeTo("HarborHook.sol:HarborHook", abi.encode(manager, admin), address(flags));
        HarborHook fresh = HarborHook(address(flags));
        vm.prank(address(0xBAD));
        vm.expectRevert(HarborHook.OnlyOwner.selector);
        fresh.setVault(address(vaultStub));
    }

    function test_registerPool_onlyVault() public {
        (key,) = initPool(currency0, currency1, hook, 3000, SQRT_PRICE_1_1);
        vm.expectRevert(HarborHook.OnlyVault.selector);
        hook.registerPool(key);
    }

    function test_registerPool_byVault() public {
        (key,) = initPool(currency0, currency1, hook, 3000, SQRT_PRICE_1_1);
        vaultStub.registerPool(hook, key);
        assertTrue(hook.registeredPool(key.toId()));
    }

    function test_addLiquidity_blockedWhenVaultNotOperating() public {
        (key,) = initPool(currency0, currency1, hook, 3000, SQRT_PRICE_1_1);
        vaultStub.setOperating(false);
        vm.expectRevert();
        modifyLiquidityRouter.modifyLiquidity(
            key,
            ModifyLiquidityParams({tickLower: -60, tickUpper: 60, liquidityDelta: 1e18, salt: bytes32(0)}),
            ZERO_BYTES
        );
    }

    function test_addLiquidity_allowedWhileVaultOperating() public {
        (key,) = initPool(currency0, currency1, hook, 3000, SQRT_PRICE_1_1);
        vaultStub.setOperating(true);
        // With the gate raised, liquidity ops pass the hook.
        modifyLiquidityRouter.modifyLiquidity(
            key,
            ModifyLiquidityParams({tickLower: -60, tickUpper: 60, liquidityDelta: 1e18, salt: bytes32(0)}),
            ZERO_BYTES
        );
        // And removal too.
        modifyLiquidityRouter.modifyLiquidity(
            key,
            ModifyLiquidityParams({tickLower: -60, tickUpper: 60, liquidityDelta: -0.5e18, salt: bytes32(0)}),
            ZERO_BYTES
        );
    }

    function test_removeLiquidity_blockedWhenGateDown() public {
        (key,) = initPool(currency0, currency1, hook, 3000, SQRT_PRICE_1_1);
        vaultStub.setOperating(true);
        modifyLiquidityRouter.modifyLiquidity(
            key,
            ModifyLiquidityParams({tickLower: -60, tickUpper: 60, liquidityDelta: 1e18, salt: bytes32(0)}),
            ZERO_BYTES
        );
        vaultStub.setOperating(false);
        vm.expectRevert();
        modifyLiquidityRouter.modifyLiquidity(
            key,
            ModifyLiquidityParams({tickLower: -60, tickUpper: 60, liquidityDelta: -0.5e18, salt: bytes32(0)}),
            ZERO_BYTES
        );
    }
}
