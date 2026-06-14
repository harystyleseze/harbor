// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @notice Minimal slice of Uniswap Permit2's AllowanceTransfer — the one call Harbor needs.
/// The v4 PositionManager settles funds via `permit2.transferFrom(payer, …)`, so any contract
/// paying it must (1) grant the ERC-20 allowance to Permit2 and (2) register Permit2's internal
/// allowance for the PositionManager as spender. A contract may call `approve` directly
/// (no signature needed) because Permit2 keys allowances by msg.sender.
interface IAllowanceTransfer {
    function approve(address token, address spender, uint160 amount, uint48 expiration) external;
}
