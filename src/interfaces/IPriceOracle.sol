// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @notice Price source for the vault's local regime confirmation and share valuation.
/// Returns the ETH/USD price scaled to 1e8 plus its last-update timestamp.
interface IPriceOracle {
    function latestPrice() external view returns (uint256 priceE8, uint256 updatedAt);
}
