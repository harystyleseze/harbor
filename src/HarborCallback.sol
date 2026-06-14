// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {AbstractCallback} from "reactive-lib/abstract-base/AbstractCallback.sol";

interface IHarborVaultSwitch {
    function park() external;
    function activate() external;
}

/// @title HarborCallback
/// @notice The Unichain-side receiver for cross-chain triggers from the HarborReactive contract on
/// Reactive Network. Only the Reactive Network callback proxy can invoke these entrypoints, and
/// only with the authorized RVM id — making the vault's mode switches trustless and keeper-free.
contract HarborCallback is AbstractCallback {
    IHarborVaultSwitch public immutable vault;

    event ParkTriggered(address rvmId);
    event ActivateTriggered(address rvmId);

    error ZeroAddress();

    constructor(address callbackProxy, address _vault) AbstractCallback(callbackProxy) payable {
        if (_vault == address(0)) revert ZeroAddress();
        vault = IHarborVaultSwitch(_vault);
    }

    /// @notice Cross-chain PARK trigger. The first parameter is replaced by the Reactive Network
    /// with the RVM id of the emitting reactive contract; `rvmIdOnly` enforces it.
    function park(address rvmId) external authorizedSenderOnly rvmIdOnly(rvmId) {
        vault.park();
        emit ParkTriggered(rvmId);
    }

    /// @notice Cross-chain ACTIVATE trigger.
    function activate(address rvmId) external authorizedSenderOnly rvmIdOnly(rvmId) {
        vault.activate();
        emit ActivateTriggered(rvmId);
    }
}
