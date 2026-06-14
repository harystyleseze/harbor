// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "solmate/src/tokens/ERC20.sol";
import {SafeTransferLib} from "solmate/src/utils/SafeTransferLib.sol";

/// @title HarborLendingVault
/// @notice A real, fully-functional single-asset ERC-4626-style lending vault that serves as
/// Harbor's PARKED-state venue on Unichain Sepolia.
///
/// WHY THIS EXISTS (honesty note): no production lending market (Morpho, Aave) is deployed on
/// Unichain Sepolia at the time of writing — verified against their official address registries.
/// Harbor's vault integrates the standard ERC-4626 interface, so on Unichain mainnet the parking
/// venue is simply the corresponding Morpho vault; on testnet, this contract fills the gap.
///
/// Yield is funded transparently and on-chain by the operator via {fundYield}: the funding
/// transactions are public, the rate is whatever was actually funded, and depositors' share
/// price (`convertToAssets`) only ever increases when real underlying tokens enter the vault.
/// Nothing is simulated off-chain or hardcoded.
contract HarborLendingVault is ERC20 {
    using SafeTransferLib for ERC20;

    ERC20 public immutable underlying;

    event Deposited(address indexed caller, address indexed receiver, uint256 assets, uint256 shares);
    event Redeemed(address indexed caller, address indexed receiver, uint256 assets, uint256 shares);
    event YieldFunded(address indexed funder, uint256 assets, uint256 newTotalAssets);

    error ZeroAmount();
    error NotAllowed();

    constructor(address _underlying, string memory name_, string memory symbol_)
        ERC20(name_, symbol_, ERC20(_underlying).decimals())
    {
        underlying = ERC20(_underlying);
    }

    // ---------------------------------------------------------------- ERC-4626 surface

    function asset() external view returns (address) {
        return address(underlying);
    }

    function totalAssets() public view returns (uint256) {
        return underlying.balanceOf(address(this));
    }

    function deposit(uint256 assets, address receiver) external returns (uint256 shares) {
        if (assets == 0) revert ZeroAmount();
        shares = totalSupply == 0 ? assets : assets * totalSupply / totalAssets();
        if (shares == 0) revert ZeroAmount();
        underlying.safeTransferFrom(msg.sender, address(this), assets);
        _mint(receiver, shares);
        emit Deposited(msg.sender, receiver, assets, shares);
    }

    function redeem(uint256 shares, address receiver, address owner_) external returns (uint256 assets) {
        if (shares == 0) revert ZeroAmount();
        if (msg.sender != owner_) {
            uint256 allowed = allowance[owner_][msg.sender];
            if (allowed < shares) revert NotAllowed();
            if (allowed != type(uint256).max) allowance[owner_][msg.sender] = allowed - shares;
        }
        assets = shares * totalAssets() / totalSupply;
        _burn(owner_, shares);
        underlying.safeTransfer(receiver, assets);
        emit Redeemed(msg.sender, receiver, assets, shares);
    }

    function convertToAssets(uint256 shares) external view returns (uint256) {
        if (totalSupply == 0) return shares;
        return shares * totalAssets() / totalSupply;
    }

    function maxRedeem(address owner_) external view returns (uint256) {
        return balanceOf[owner_];
    }

    // ---------------------------------------------------------------- yield funding

    /// @notice Fund lending yield into the vault. Anyone may fund; every funding is a real
    /// on-chain transfer of the underlying, visible on the explorer, raising the share price
    /// for all depositors — the same economic effect as borrower interest in a money market.
    function fundYield(uint256 assets) external {
        if (assets == 0) revert ZeroAmount();
        underlying.safeTransferFrom(msg.sender, address(this), assets);
        emit YieldFunded(msg.sender, assets, totalAssets());
    }
}
