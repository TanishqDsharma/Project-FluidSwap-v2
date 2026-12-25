// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

/// @title IFluidSwapV2Router
/// @notice Entry point for users: adds limits, deadlines, multi-step swaps and ETH on top of the pools.
/// @dev A `path` lists the tokens to trade through, from the one sold to the one bought. Each neighbouring
///      pair must have a pool. A `deadline` is a unix timestamp; the call reverts once the block time is past
///      it. ETH is wrapped into WETH on the way in and unwrapped on the way out.
interface IFluidSwapV2Router {
    /// @notice The deadline has passed.
    error Expired();
    /// @notice The path is too short, or does not start or end with WETH where it must.
    error InvalidPath();
    /// @notice There is no pool for these tokens.
    error PairNotFound();
    /// @notice The amount of token A (or the token, in ETH functions) is below the minimum.
    error InsufficientAAmount();
    /// @notice The amount of token B (or ETH) is below the minimum.
    error InsufficientBAmount();
    /// @notice The swap pays less than the minimum.
    error InsufficientOutputAmount();
    /// @notice The swap costs more than the maximum.
    error ExcessiveInputAmount();
    /// @notice The signature is not valid and there is no allowance to fall back on.
    error InvalidPermit();
    /// @notice ETH was sent to the router outside a function call.
    error OnlyWETH();

    function factory() external view returns (address);
    function WETH() external view returns (address);

    // ----------------------------------------------------------- add liquidity

    /// @notice Deposits two tokens at the pool's current ratio, and creates the pool if there is none.
    /// @dev Takes as much as possible without going over either desired amount. The first deposit sets the price.
    function addLiquidity(
        address tokenA,
        address tokenB,
        uint256 amountADesired,
        uint256 amountBDesired,
        uint256 amountAMin,
        uint256 amountBMin,
        address to,
        uint256 deadline
    ) external returns (uint256 amountA, uint256 amountB, uint256 liquidity);

    /// @notice The same with ETH as the second token. The attached ETH is the desired amount; the rest is refunded.
    function addLiquidityETH(
        address token,
        uint256 amountTokenDesired,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to,
        uint256 deadline
    ) external payable returns (uint256 amountToken, uint256 amountETH, uint256 liquidity);

    // -------------------------------------------------------- remove liquidity

    /// @notice Burns the caller's LP tokens for both tokens. Needs an LP token allowance.
    function removeLiquidity(
        address tokenA,
        address tokenB,
        uint256 liquidity,
        uint256 amountAMin,
        uint256 amountBMin,
        address to,
        uint256 deadline
    ) external returns (uint256 amountA, uint256 amountB);

    function removeLiquidityETH(
        address token,
        uint256 liquidity,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to,
        uint256 deadline
    ) external returns (uint256 amountToken, uint256 amountETH);

    /// @notice Withdraws in one transaction, with a signature instead of an earlier approval.
    /// @param approveMax Whether the signature is for an unlimited amount instead of exactly `liquidity`.
    function removeLiquidityWithPermit(
        address tokenA,
        address tokenB,
        uint256 liquidity,
        uint256 amountAMin,
        uint256 amountBMin,
        address to,
        uint256 deadline,
        bool approveMax,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external returns (uint256 amountA, uint256 amountB);

    function removeLiquidityETHWithPermit(
        address token,
        uint256 liquidity,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to,
        uint256 deadline,
        bool approveMax,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external returns (uint256 amountToken, uint256 amountETH);

    /// @notice Withdraws a token that takes a fee on transfer.
    /// @dev `amountTokenMin` applies to what the pool sends, before the token's own fees.
    function removeLiquidityETHSupportingFeeOnTransferTokens(
        address token,
        uint256 liquidity,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to,
        uint256 deadline
    ) external returns (uint256 amountETH);

    function removeLiquidityETHWithPermitSupportingFeeOnTransferTokens(
        address token,
        uint256 liquidity,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to,
        uint256 deadline,
        bool approveMax,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external returns (uint256 amountETH);

    // ------------------------------------------------------------------- swaps

    /// @notice Sells exactly `amountIn` for at least `amountOutMin`.
    /// @return amounts Amount of each token along the path.
    function swapExactTokensForTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amounts);

    /// @notice Buys exactly `amountOut` for at most `amountInMax`.
    function swapTokensForExactTokens(
        uint256 amountOut,
        uint256 amountInMax,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amounts);

    /// @notice Sells all attached ETH. The path starts with WETH.
    function swapExactETHForTokens(uint256 amountOutMin, address[] calldata path, address to, uint256 deadline)
        external
        payable
        returns (uint256[] memory amounts);

    /// @notice Buys exactly `amountOut` ETH. The path ends with WETH.
    function swapTokensForExactETH(
        uint256 amountOut,
        uint256 amountInMax,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amounts);

    /// @notice Sells exactly `amountIn` for ETH. The path ends with WETH.
    function swapExactTokensForETH(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amounts);

    /// @notice Buys exactly `amountOut` tokens. The attached ETH is the maximum; the rest is refunded to the caller.
    function swapETHForExactTokens(uint256 amountOut, address[] calldata path, address to, uint256 deadline)
        external
        payable
        returns (uint256[] memory amounts);

    // ----------------------------------------------- swaps, transfer-fee tokens

    /// @notice Sells tokens that take a fee on transfer.
    /// @dev Each step sells what arrived, and `amountOutMin` applies to what `to` receives, after all fees.
    function swapExactTokensForTokensSupportingFeeOnTransferTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external;

    function swapExactETHForTokensSupportingFeeOnTransferTokens(
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external payable;

    function swapExactTokensForETHSupportingFeeOnTransferTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external;

    // ------------------------------------------------------------------ quotes

    /// @notice Amount of token B worth `amountA` at this ratio, without a fee.
    function quote(uint256 amountA, uint256 reserveA, uint256 reserveB) external pure returns (uint256 amountB);

    /// @notice Output for selling `amountIn` into a pool with these reserves.
    function getAmountOut(uint256 amountIn, uint256 reserveIn, uint256 reserveOut)
        external
        pure
        returns (uint256 amountOut);

    /// @notice Input needed to buy `amountOut` from a pool with these reserves.
    function getAmountIn(uint256 amountOut, uint256 reserveIn, uint256 reserveOut)
        external
        pure
        returns (uint256 amountIn);

    /// @notice Amount of each token along the path when selling exactly `amountIn`.
    function getAmountsOut(uint256 amountIn, address[] calldata path)
        external
        view
        returns (uint256[] memory amounts);

    /// @notice Amount of each token along the path when buying exactly `amountOut`.
    function getAmountsIn(uint256 amountOut, address[] calldata path)
        external
        view
        returns (uint256[] memory amounts);
}
