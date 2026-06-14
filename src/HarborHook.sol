// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {BaseHook} from "v4-periphery/src/utils/BaseHook.sol";
import {Hooks} from "v4-core/libraries/Hooks.sol";
import {IPoolManager} from "v4-core/interfaces/IPoolManager.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "v4-core/types/PoolId.sol";
import {ModifyLiquidityParams} from "v4-core/types/PoolOperation.sol";

interface IHarborVaultGate {
    function isOperating() external view returns (bool);
}

/// @title HarborHook
/// @notice The Uniswap v4 hook for Harbor-managed pools. Its job is access control: liquidity in a
/// Harbor pool may only be added or removed while the HarborVault is executing one of its own
/// position operations (deposit, withdraw, park, activate). This keeps the pool's liquidity fully
/// vault-owned, which is what makes Harbor's value accounting and passive-LP benchmark exact.
contract HarborHook is BaseHook {
    using PoolIdLibrary for PoolKey;

    address public owner;
    address public vault;

    mapping(PoolId => bool) public registeredPool;

    event VaultSet(address indexed vault);
    event PoolRegistered(PoolId indexed poolId);

    error OnlyOwner();
    error OnlyVault();
    error ZeroAddress();
    error LiquidityMustRouteThroughVault();

    modifier onlyOwner() {
        if (msg.sender != owner) revert OnlyOwner();
        _;
    }

    constructor(IPoolManager _poolManager, address _owner) BaseHook(_poolManager) {
        if (_owner == address(0)) revert ZeroAddress();
        owner = _owner;
    }

    function getHookPermissions() public pure override returns (Hooks.Permissions memory) {
        return Hooks.Permissions({
            beforeInitialize: true,
            afterInitialize: false,
            beforeAddLiquidity: true,
            beforeRemoveLiquidity: true,
            afterAddLiquidity: false,
            afterRemoveLiquidity: false,
            beforeSwap: false,
            afterSwap: false,
            beforeDonate: false,
            afterDonate: false,
            beforeSwapReturnDelta: false,
            afterSwapReturnDelta: false,
            afterAddLiquidityReturnDelta: false,
            afterRemoveLiquidityReturnDelta: false
        });
    }

    /// @notice Owner wiring of the vault. Re-settable so the hook (and its pool) can be repointed to
    /// a redeployed vault without forcing a new hook+pool. The hook only gates liquidity routing;
    /// the owner already controls vault configuration, so this adds no new trust surface.
    function setVault(address vault_) external onlyOwner {
        if (vault_ == address(0)) revert ZeroAddress();
        vault = vault_;
        emit VaultSet(vault_);
    }

    /// @notice The vault registers its managed pool when it is configured.
    function registerPool(PoolKey calldata key) external {
        if (msg.sender != vault) revert OnlyVault();
        PoolId pid = key.toId();
        registeredPool[pid] = true;
        emit PoolRegistered(pid);
    }

    function _beforeInitialize(address, PoolKey calldata, uint160) internal pure override returns (bytes4) {
        return this.beforeInitialize.selector;
    }

    /// @dev Liquidity may only move while the vault is mid-operation. The position-manager router
    /// is the `sender` here, so gating on sender alone is insufficient — instead the vault raises
    /// an operation flag for exactly the duration of its own calls.
    function _beforeAddLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        bytes calldata
    ) internal view override returns (bytes4) {
        if (vault == address(0) || !IHarborVaultGate(vault).isOperating()) {
            revert LiquidityMustRouteThroughVault();
        }
        return this.beforeAddLiquidity.selector;
    }

    function _beforeRemoveLiquidity(
        address,
        PoolKey calldata,
        ModifyLiquidityParams calldata,
        bytes calldata
    ) internal view override returns (bytes4) {
        if (vault == address(0) || !IHarborVaultGate(vault).isOperating()) {
            revert LiquidityMustRouteThroughVault();
        }
        return this.beforeRemoveLiquidity.selector;
    }
}
