// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// @title IFluidSwapV2Factory
/// @notice Registry that deploys one pool per pair of tokens.
interface IFluidSwapV2Factory {
    /// @param pairCount Number of pools including this one.
    event PairCreated(address indexed token0, address indexed token1, address pair, uint256 pairCount);

    /// @notice A pool needs two different tokens.
    error IdenticalAddresses();
    /// @notice A token is the zero address.
    error ZeroAddress();
    /// @notice These tokens already have a pool.
    error PairExists();
    /// @notice The caller is not `feeToSetter`.
    error Forbidden();

    /// @notice Deploys the pool for two tokens, given in either order. Anyone may call this.
    function createPair(address tokenA, address tokenB) external returns (address pair);

    /// @notice Pool for two tokens in either order, or the zero address if there is none.
    function getPair(address tokenA, address tokenB) external view returns (address pair);

    /// @notice Pool by creation order, starting at 0.
    function allPairs(uint256 index) external view returns (address pair);

    /// @notice Number of pools deployed.
    function allPairsLength() external view returns (uint256 count);

    /// @notice Receiver of the protocol fee. The fee is off while this is the zero address.
    function feeTo() external view returns (address);

    /// @notice Account allowed to change `feeTo` and to hand over this role. It has no other power.
    function feeToSetter() external view returns (address);

    function setFeeTo(address newFeeTo) external;
    function setFeeToSetter(address newFeeToSetter) external;
}
