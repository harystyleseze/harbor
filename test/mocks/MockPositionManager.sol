// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "solmate/src/tokens/ERC20.sol";
import {SafeTransferLib} from "solmate/src/utils/SafeTransferLib.sol";
import {Actions} from "v4-periphery/src/libraries/Actions.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";

/// @notice Test stand-in for the Uniswap v4 PositionManager surface that HarborVault uses.
/// Decodes the action sequence from `modifyLiquidities` unlock data and simulates position
/// accounting with simple proportional math:
///   - MINT_POSITION / INCREASE_LIQUIDITY pull `amount0Max` / `amount1Max` from the caller and
///     record the liquidity units.
///   - DECREASE_LIQUIDITY returns amounts proportional to the liquidity share removed.
///   - BURN_POSITION returns everything remaining.
/// A test can skew the held amounts via `simulateImpermanentLoss` to model price-driven
/// composition change between operations.
contract MockPositionManager {
    using SafeTransferLib for ERC20;

    ERC20 public immutable token0;
    ERC20 public immutable token1;
    uint256 public nextTokenId = 1;

    struct Position {
        uint256 liquidity;
        uint256 amount0;
        uint256 amount1;
        bool exists;
    }

    mapping(uint256 => Position) public positions;

    event Minted(uint256 tokenId, uint256 liquidity, uint256 amount0, uint256 amount1);
    event Increased(uint256 tokenId, uint256 liquidity, uint256 amount0, uint256 amount1);
    event Decreased(uint256 tokenId, uint256 liquidity, uint256 amount0, uint256 amount1);
    event Burned(uint256 tokenId, uint256 amount0, uint256 amount1);

    constructor(address _token0, address _token1) {
        require(_token0 < _token1, "MockPosM: unsorted");
        token0 = ERC20(_token0);
        token1 = ERC20(_token1);
    }

    /// @notice Test helper: rescale a position's held amounts to model IL / fee accrual while the
    /// position is open (e.g. ETH crash → less token1-value recoverable).
    function setPositionAmounts(uint256 tokenId, uint256 amount0, uint256 amount1) external {
        Position storage p = positions[tokenId];
        require(p.exists, "MockPosM: no position");
        // The mock must actually hold what it will pay out.
        p.amount0 = amount0;
        p.amount1 = amount1;
    }

    function modifyLiquidities(bytes calldata unlockData, uint256) external payable {
        (bytes memory actions, bytes[] memory params) = abi.decode(unlockData, (bytes, bytes[]));
        require(actions.length >= 1, "MockPosM: no actions");
        uint8 action = uint8(actions[0]);

        if (action == uint8(Actions.MINT_POSITION)) {
            (, , , uint256 liq, uint128 a0Max, uint128 a1Max, , ) =
                abi.decode(params[0], (PoolKey, int24, int24, uint256, uint128, uint128, address, bytes));
            uint256 id = nextTokenId++;
            if (a0Max > 0) token0.safeTransferFrom(msg.sender, address(this), a0Max);
            if (a1Max > 0) token1.safeTransferFrom(msg.sender, address(this), a1Max);
            positions[id] = Position({liquidity: liq, amount0: a0Max, amount1: a1Max, exists: true});
            emit Minted(id, liq, a0Max, a1Max);
        } else if (action == uint8(Actions.INCREASE_LIQUIDITY)) {
            (uint256 id, uint256 liq, uint128 a0Max, uint128 a1Max, ) =
                abi.decode(params[0], (uint256, uint256, uint128, uint128, bytes));
            Position storage p = positions[id];
            require(p.exists, "MockPosM: no position");
            if (a0Max > 0) token0.safeTransferFrom(msg.sender, address(this), a0Max);
            if (a1Max > 0) token1.safeTransferFrom(msg.sender, address(this), a1Max);
            p.liquidity += liq;
            p.amount0 += a0Max;
            p.amount1 += a1Max;
            emit Increased(id, liq, a0Max, a1Max);
        } else if (action == uint8(Actions.DECREASE_LIQUIDITY)) {
            (uint256 id, uint256 liq, , , ) =
                abi.decode(params[0], (uint256, uint256, uint128, uint128, bytes));
            Position storage p = positions[id];
            require(p.exists && p.liquidity >= liq, "MockPosM: bad decrease");
            uint256 out0 = p.amount0 * liq / p.liquidity;
            uint256 out1 = p.amount1 * liq / p.liquidity;
            p.liquidity -= liq;
            p.amount0 -= out0;
            p.amount1 -= out1;
            if (out0 > 0) token0.safeTransfer(msg.sender, out0);
            if (out1 > 0) token1.safeTransfer(msg.sender, out1);
            emit Decreased(id, liq, out0, out1);
        } else if (action == uint8(Actions.BURN_POSITION)) {
            (uint256 id, , , ) = abi.decode(params[0], (uint256, uint128, uint128, bytes));
            Position storage p = positions[id];
            require(p.exists, "MockPosM: no position");
            uint256 out0 = p.amount0;
            uint256 out1 = p.amount1;
            delete positions[id];
            if (out0 > 0) token0.safeTransfer(msg.sender, out0);
            if (out1 > 0) token1.safeTransfer(msg.sender, out1);
            emit Burned(id, out0, out1);
        } else {
            revert("MockPosM: unsupported action");
        }
    }
}
