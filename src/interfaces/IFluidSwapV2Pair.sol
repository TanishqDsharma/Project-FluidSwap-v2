// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Permit.sol";

/// @title IFluidSwapV2Pair
/// @notice One pool of two tokens. The contract is also the pool's liquidity (LP) token, with EIP-2612 permits.
/// @dev `mint`, `burn` and `swap` are low level: they work out what the caller paid from the pool's own
///      balances and have no price limits. Call them from a contract that sends the tokens in the same
///      transaction, such as the router.
interface IFluidSwapV2Pair is IERC20, IERC20Permit {
    event Mint(address indexed sender, uint256 amount0, uint256 amount1);
    event Burn(address indexed sender, uint256 amount0, uint256 amount1, address indexed to);
    event Swap(
        address indexed sender,
        uint256 amount0In,
        uint256 amount1In,
        uint256 amount0Out,
        uint256 amount1Out,
        address indexed to
    );
    event Sync(uint112 reserve0, uint112 reserve1);

    /// @notice Only the factory may do this.
    error Forbidden();
    /// @notice The deposit is worth no LP tokens.
    error InsufficientLiquidityMinted();
    /// @notice The LP tokens are worth nothing of at least one token.
    error InsufficientLiquidityBurned();
    /// @notice The swap asks for nothing.
    error InsufficientOutputAmount();
    /// @notice The swap was not paid for.
    error InsufficientInputAmount();
    /// @notice The swap asks for a whole reserve or more.
    error InsufficientLiquidity();
    /// @notice Swap output cannot go to one of the pool's own token contracts.
    error InvalidRecipient();
    /// @notice The payment is too small: reserve0 x reserve1, after the fee, would fall.
    error KDecreased();
    /// @notice A balance is above the 112-bit limit.
    error ReserveOverflow();

    /// @notice LP tokens locked forever by the first deposit.
    function MINIMUM_LIQUIDITY() external view returns (uint256);
    function factory() external view returns (address);
    /// @notice The token with the lower address.
    function token0() external view returns (address);
    /// @notice The token with the higher address.
    function token1() external view returns (address);

    /// @notice Balances as of the last trade or liquidity change, and the block time of that change (mod 2^32).
    /// @dev This is a spot price that a single trade can move. For an oracle, use the cumulative prices.
    function getReserves() external view returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast);

    /// @notice Sum over time of (price of token0 in token1) x seconds, as a UQ112x112 number.
    /// @dev Average price between two readings = (difference between them) / (seconds between them).
    ///      The sum overflows by design, so subtract readings in an `unchecked` block.
    function price0CumulativeLast() external view returns (uint256);
    /// @notice The same as `price0CumulativeLast`, for the price of token1 in token0.
    function price1CumulativeLast() external view returns (uint256);

    /// @notice reserve0 x reserve1 after the last liquidity change. Zero while the protocol fee is off.
    function kLast() external view returns (uint256);

    /// @notice Sets the tokens. The factory calls this once, in the transaction that deploys the pool.
    function initialize(address token0_, address token1_) external;

    /// @notice Mints LP tokens to `to` for the tokens sent to the pool since the last update.
    function mint(address to) external returns (uint256 liquidity);

    /// @notice Burns the LP tokens held by the pool itself and pays their share of both reserves to `to`.
    function burn(address to) external returns (uint256 amount0, uint256 amount1);

    /// @notice Sends out the requested amounts, then checks that the pool was paid enough.
    /// @param data If not empty, `to` receives a `fluidSwapV2Call` before the check. This is a flash loan.
    function swap(uint256 amount0Out, uint256 amount1Out, address to, bytes calldata data) external;

    /// @notice Sends any balance above the reserves to `to`.
    function skim(address to) external;

    /// @notice Sets the reserves to the current balances.
    function sync() external;
}
