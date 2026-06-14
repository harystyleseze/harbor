// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IPriceOracle} from "./interfaces/IPriceOracle.sol";

/// @title PriceEmitter
/// @notice A minimal price source that (a) emits `PriceUpdated` events for the Reactive Smart
/// Contract to subscribe to on the reference chain, and (b) serves as an `IPriceOracle` for the
/// vault's local regime re-confirmation on Unichain.
///
/// For the live demo this is operator-fed so a volatility "storm" can be triggered on cue; in
/// production the event source is a real price feed / pool, and the local oracle a hardened feed.
contract PriceEmitter is IPriceOracle {
    address public owner;
    uint256 public priceE8;     // ETH/USD * 1e8
    uint256 public updatedAt;

    event PriceUpdated(uint256 priceE8);
    event OwnershipTransferred(address indexed from, address indexed to);

    error OnlyOwner();
    error ZeroPrice();
    error ZeroAddress();

    modifier onlyOwner() {
        if (msg.sender != owner) revert OnlyOwner();
        _;
    }

    constructor(address _owner, uint256 _initialPriceE8) {
        if (_owner == address(0)) revert ZeroAddress();
        if (_initialPriceE8 == 0) revert ZeroPrice();
        owner = _owner;
        priceE8 = _initialPriceE8;
        updatedAt = block.timestamp;
        emit PriceUpdated(_initialPriceE8);
    }

    function pushPrice(uint256 _priceE8) external onlyOwner {
        if (_priceE8 == 0) revert ZeroPrice();
        priceE8 = _priceE8;
        updatedAt = block.timestamp;
        emit PriceUpdated(_priceE8);
    }

    function latestPrice() external view returns (uint256, uint256) {
        return (priceE8, updatedAt);
    }

    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        emit OwnershipTransferred(owner, newOwner);
        owner = newOwner;
    }
}
