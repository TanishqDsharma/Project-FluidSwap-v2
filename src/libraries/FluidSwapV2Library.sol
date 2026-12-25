// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// @title FluidSwapV2Library
/// @notice Pricing with a 0.3% fee, token sorting and pool addresses. Everything rounds in favour of the pool.
library FluidSwapV2Library {
    /// @dev 997 / 1000 of the input is priced; the other 0.3% stays in the pool.
    uint256 internal constant FEE_NUMERATOR = 997;
    uint256 internal constant FEE_DENOMINATOR = 1000;

    /// @notice An amount that must be positive is zero.
    error InsufficientAmount();
    /// @notice A reserve is empty, or the output asked for is the whole reserve or more.
    error InsufficientLiquidity();

    /// @notice Orders two token addresses the way pools do.
    function sortTokens(address tokenA, address tokenB) internal pure returns (address token0, address token1) {
        return tokenA < tokenB ? (tokenA, tokenB) : (tokenB, tokenA);
    }

    /// @notice Address of the pool for two tokens, whether or not it is deployed yet.
    /// @dev CREATE2 address = last 20 bytes of keccak256(0xff, deployer, salt, keccak256(creation code)).
    function pairFor(address factory, bytes32 pairCodeHash, address tokenA, address tokenB)
        internal
        pure
        returns (address)
    {
        (address token0, address token1) = sortTokens(tokenA, tokenB);
        bytes32 salt = keccak256(abi.encodePacked(token0, token1));
        return address(uint160(uint256(keccak256(abi.encodePacked(bytes1(0xff), factory, salt, pairCodeHash)))));
    }

    /// @notice Amount of token B worth `amountA` at the current ratio, without a fee. Used for deposits.
    function quote(uint256 amountA, uint256 reserveA, uint256 reserveB) internal pure returns (uint256 amountB) {
        if (amountA == 0) revert InsufficientAmount();
        if (reserveA == 0 || reserveB == 0) revert InsufficientLiquidity();
        return (amountA * reserveB) / reserveA;
    }

    /// @notice Output received for selling exactly `amountIn`.
    /// @dev output = (input * 997 * reserveOut) / (reserveIn * 1000 + input * 997), rounded down.
    function getAmountOut(uint256 amountIn, uint256 reserveIn, uint256 reserveOut)
        internal
        pure
        returns (uint256 amountOut)
    {
        if (amountIn == 0) revert InsufficientAmount();
        if (reserveIn == 0 || reserveOut == 0) revert InsufficientLiquidity();

        uint256 amountInWithFee = amountIn * FEE_NUMERATOR;
        return (amountInWithFee * reserveOut) / (reserveIn * FEE_DENOMINATOR + amountInWithFee);
    }

    /// @notice Input needed to buy exactly `amountOut`.
    /// @dev input = (output * reserveIn * 1000) / ((reserveOut - output) * 997) + 1.
    /// The extra unit covers the division rounding down.
    function getAmountIn(uint256 amountOut, uint256 reserveIn, uint256 reserveOut)
        internal
        pure
        returns (uint256 amountIn)
    {
        if (amountOut == 0) revert InsufficientAmount();
        if (reserveIn == 0 || amountOut >= reserveOut) revert InsufficientLiquidity();

        uint256 numerator = amountOut * reserveIn * FEE_DENOMINATOR;
        uint256 denominator = (reserveOut - amountOut) * FEE_NUMERATOR;
        return numerator / denominator + 1;
    }
}
