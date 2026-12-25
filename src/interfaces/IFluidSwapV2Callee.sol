// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// @title IFluidSwapV2Callee
/// @notice Implemented by contracts that take flash loans.
interface IFluidSwapV2Callee {
    /// @notice Called by a pool after it sends the tokens and before it checks that it was paid.
    /// @dev Check that `msg.sender` is a real pool: anyone can call this function.
    /// @param sender Account that called `swap` on the pool.
    function fluidSwapV2Call(address sender, uint256 amount0, uint256 amount1, bytes calldata data) external;
}
