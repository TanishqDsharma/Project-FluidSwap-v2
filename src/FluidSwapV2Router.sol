// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Permit.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {FluidSwapV2Pair} from "./FluidSwapV2Pair.sol";
import {IFluidSwapV2Factory} from "./interfaces/IFluidSwapV2Factory.sol";
import {IFluidSwapV2Pair} from "./interfaces/IFluidSwapV2Pair.sol";
import {IFluidSwapV2Router} from "./interfaces/IFluidSwapV2Router.sol";
import {IWETH} from "./interfaces/IWETH.sol";
import {FluidSwapV2Library} from "./libraries/FluidSwapV2Library.sol";

/// @title FluidSwapV2Router
/// @author Tanishq Sharma
/// @notice Entry point for users of FluidSwap V2 pools.
/// @dev Holds no funds between calls and has no owner. It only ever forwards what the current call brought in,
///      never its whole balance.
contract FluidSwapV2Router is IFluidSwapV2Router {
    using SafeERC20 for IERC20;
    using Address for address payable;

    /// @inheritdoc IFluidSwapV2Router
    address public immutable factory;
    /// @inheritdoc IFluidSwapV2Router
    address public immutable WETH;
    /// @dev Computed on deployment from the pool's code, so it cannot go stale like a hard-coded hash.
    bytes32 private immutable _pairCodeHash;

    modifier beforeDeadline(uint256 deadline) {
        if (block.timestamp > deadline) revert Expired();
        _;
    }

    constructor(address factory_, address weth_) {
        factory = factory_;
        WETH = weth_;
        _pairCodeHash = keccak256(type(FluidSwapV2Pair).creationCode);
    }

    /// @dev Only for unwrapping WETH. ETH sent by mistake is rejected instead of lost.
    receive() external payable {
        if (msg.sender != WETH) revert OnlyWETH();
    }

    // ----------------------------------------------------------- add liquidity

    /// @inheritdoc IFluidSwapV2Router
    function addLiquidity(
        address tokenA,
        address tokenB,
        uint256 amountADesired,
        uint256 amountBDesired,
        uint256 amountAMin,
        uint256 amountBMin,
        address to,
        uint256 deadline
    ) external beforeDeadline(deadline) returns (uint256 amountA, uint256 amountB, uint256 liquidity) {
        address pair;
        (pair, amountA, amountB) =
            _prepareDeposit(tokenA, tokenB, amountADesired, amountBDesired, amountAMin, amountBMin);
        _pull(tokenA, pair, amountA);
        _pull(tokenB, pair, amountB);
        liquidity = IFluidSwapV2Pair(pair).mint(to);
    }

    /// @inheritdoc IFluidSwapV2Router
    function addLiquidityETH(
        address token,
        uint256 amountTokenDesired,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to,
        uint256 deadline
    ) external payable beforeDeadline(deadline) returns (uint256 amountToken, uint256 amountETH, uint256 liquidity) {
        address pair;
        (pair, amountToken, amountETH) =
            _prepareDeposit(token, WETH, amountTokenDesired, msg.value, amountTokenMin, amountETHMin);
        _pull(token, pair, amountToken);
        _payWithETH(pair, amountETH);
        liquidity = IFluidSwapV2Pair(pair).mint(to);
        _refundETH(amountETH);
    }

    // -------------------------------------------------------- remove liquidity

    /// @inheritdoc IFluidSwapV2Router
    function removeLiquidity(
        address tokenA,
        address tokenB,
        uint256 liquidity,
        uint256 amountAMin,
        uint256 amountBMin,
        address to,
        uint256 deadline
    ) external beforeDeadline(deadline) returns (uint256 amountA, uint256 amountB) {
        return _removeLiquidity(tokenA, tokenB, liquidity, amountAMin, amountBMin, to);
    }

    /// @inheritdoc IFluidSwapV2Router
    function removeLiquidityETH(
        address token,
        uint256 liquidity,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to,
        uint256 deadline
    ) external beforeDeadline(deadline) returns (uint256 amountToken, uint256 amountETH) {
        return _removeLiquidityETH(token, liquidity, amountTokenMin, amountETHMin, to);
    }

    /// @inheritdoc IFluidSwapV2Router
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
    ) external beforeDeadline(deadline) returns (uint256 amountA, uint256 amountB) {
        _permit(_existingPair(tokenA, tokenB), liquidity, deadline, approveMax, v, r, s);
        return _removeLiquidity(tokenA, tokenB, liquidity, amountAMin, amountBMin, to);
    }

    /// @inheritdoc IFluidSwapV2Router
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
    ) external beforeDeadline(deadline) returns (uint256 amountToken, uint256 amountETH) {
        _permit(_existingPair(token, WETH), liquidity, deadline, approveMax, v, r, s);
        return _removeLiquidityETH(token, liquidity, amountTokenMin, amountETHMin, to);
    }

    /// @inheritdoc IFluidSwapV2Router
    function removeLiquidityETHSupportingFeeOnTransferTokens(
        address token,
        uint256 liquidity,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to,
        uint256 deadline
    ) external beforeDeadline(deadline) returns (uint256 amountETH) {
        return _removeLiquidityETHWithTokenFee(token, liquidity, amountTokenMin, amountETHMin, to);
    }

    /// @inheritdoc IFluidSwapV2Router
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
    ) external beforeDeadline(deadline) returns (uint256 amountETH) {
        _permit(_existingPair(token, WETH), liquidity, deadline, approveMax, v, r, s);
        return _removeLiquidityETHWithTokenFee(token, liquidity, amountTokenMin, amountETHMin, to);
    }

    // ------------------------------------------------------------------- swaps

    /// @inheritdoc IFluidSwapV2Router
    function swapExactTokensForTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external beforeDeadline(deadline) returns (uint256[] memory amounts) {
        amounts = _amountsForExactInput(amountIn, amountOutMin, path);
        _payFirstPair(path, amounts[0]);
        _swap(amounts, path, to);
    }

    /// @inheritdoc IFluidSwapV2Router
    function swapTokensForExactTokens(
        uint256 amountOut,
        uint256 amountInMax,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external beforeDeadline(deadline) returns (uint256[] memory amounts) {
        amounts = _amountsForExactOutput(amountOut, amountInMax, path);
        _payFirstPair(path, amounts[0]);
        _swap(amounts, path, to);
    }

    /// @inheritdoc IFluidSwapV2Router
    function swapExactETHForTokens(uint256 amountOutMin, address[] calldata path, address to, uint256 deadline)
        external
        payable
        beforeDeadline(deadline)
        returns (uint256[] memory amounts)
    {
        _checkStartsWithWETH(path);
        amounts = _amountsForExactInput(msg.value, amountOutMin, path);
        _payWithETH(_pairFor(path[0], path[1]), amounts[0]);
        _swap(amounts, path, to);
    }

    /// @inheritdoc IFluidSwapV2Router
    function swapTokensForExactETH(
        uint256 amountOut,
        uint256 amountInMax,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external beforeDeadline(deadline) returns (uint256[] memory amounts) {
        _checkEndsWithWETH(path);
        amounts = _amountsForExactOutput(amountOut, amountInMax, path);
        _payFirstPair(path, amounts[0]);
        _swap(amounts, path, address(this));
        _sendETH(to, amountOut);
    }

    /// @inheritdoc IFluidSwapV2Router
    function swapExactTokensForETH(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external beforeDeadline(deadline) returns (uint256[] memory amounts) {
        _checkEndsWithWETH(path);
        amounts = _amountsForExactInput(amountIn, amountOutMin, path);
        _payFirstPair(path, amounts[0]);
        _swap(amounts, path, address(this));
        _sendETH(to, amounts[amounts.length - 1]);
    }

    /// @inheritdoc IFluidSwapV2Router
    function swapETHForExactTokens(uint256 amountOut, address[] calldata path, address to, uint256 deadline)
        external
        payable
        beforeDeadline(deadline)
        returns (uint256[] memory amounts)
    {
        _checkStartsWithWETH(path);
        amounts = _amountsForExactOutput(amountOut, msg.value, path);
        _payWithETH(_pairFor(path[0], path[1]), amounts[0]);
        _swap(amounts, path, to);
        _refundETH(amounts[0]);
    }

    // ----------------------------------------------- swaps, transfer-fee tokens

    /// @inheritdoc IFluidSwapV2Router
    function swapExactTokensForTokensSupportingFeeOnTransferTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external beforeDeadline(deadline) {
        _checkPath(path);
        _payFirstPair(path, amountIn);
        _swapWhatArrives(path, amountOutMin, to);
    }

    /// @inheritdoc IFluidSwapV2Router
    function swapExactETHForTokensSupportingFeeOnTransferTokens(
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external payable beforeDeadline(deadline) {
        _checkStartsWithWETH(path);
        _payWithETH(_existingPair(path[0], path[1]), msg.value);
        _swapWhatArrives(path, amountOutMin, to);
    }

    /// @inheritdoc IFluidSwapV2Router
    function swapExactTokensForETHSupportingFeeOnTransferTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external beforeDeadline(deadline) {
        _checkEndsWithWETH(path);
        _payFirstPair(path, amountIn);
        uint256 amountOut = _swapWhatArrives(path, amountOutMin, address(this));
        _sendETH(to, amountOut);
    }

    // ------------------------------------------------------------------ quotes

    /// @inheritdoc IFluidSwapV2Router
    function quote(uint256 amountA, uint256 reserveA, uint256 reserveB) external pure returns (uint256 amountB) {
        return FluidSwapV2Library.quote(amountA, reserveA, reserveB);
    }

    /// @inheritdoc IFluidSwapV2Router
    function getAmountOut(uint256 amountIn, uint256 reserveIn, uint256 reserveOut)
        external
        pure
        returns (uint256 amountOut)
    {
        return FluidSwapV2Library.getAmountOut(amountIn, reserveIn, reserveOut);
    }

    /// @inheritdoc IFluidSwapV2Router
    function getAmountIn(uint256 amountOut, uint256 reserveIn, uint256 reserveOut)
        external
        pure
        returns (uint256 amountIn)
    {
        return FluidSwapV2Library.getAmountIn(amountOut, reserveIn, reserveOut);
    }

    /// @inheritdoc IFluidSwapV2Router
    function getAmountsOut(uint256 amountIn, address[] calldata path) public view returns (uint256[] memory amounts) {
        _checkPath(path);
        amounts = new uint256[](path.length);
        amounts[0] = amountIn;
        for (uint256 i; i < path.length - 1; ++i) {
            (uint256 reserveIn, uint256 reserveOut) =
                _reserves(_existingPair(path[i], path[i + 1]), path[i], path[i + 1]);
            amounts[i + 1] = FluidSwapV2Library.getAmountOut(amounts[i], reserveIn, reserveOut);
        }
    }

    /// @inheritdoc IFluidSwapV2Router
    function getAmountsIn(uint256 amountOut, address[] calldata path) public view returns (uint256[] memory amounts) {
        _checkPath(path);
        amounts = new uint256[](path.length);
        amounts[path.length - 1] = amountOut;
        // Works backwards: the price of the last step decides how much the step before it must produce.
        for (uint256 i = path.length - 1; i > 0; --i) {
            (uint256 reserveIn, uint256 reserveOut) =
                _reserves(_existingPair(path[i - 1], path[i]), path[i - 1], path[i]);
            amounts[i - 1] = FluidSwapV2Library.getAmountIn(amounts[i], reserveIn, reserveOut);
        }
    }

    // ------------------------------------------------------- liquidity helpers

    /// @dev Finds or creates the pool, and works out the largest deposit at its ratio within both desired amounts.
    function _prepareDeposit(
        address tokenA,
        address tokenB,
        uint256 amountADesired,
        uint256 amountBDesired,
        uint256 amountAMin,
        uint256 amountBMin
    ) private returns (address pair, uint256 amountA, uint256 amountB) {
        if (IFluidSwapV2Factory(factory).getPair(tokenA, tokenB) == address(0)) {
            IFluidSwapV2Factory(factory).createPair(tokenA, tokenB);
        }
        pair = _pairFor(tokenA, tokenB);

        (amountA, amountB) = (amountADesired, amountBDesired);
        // Until someone holds LP tokens the pool has no price. Checking the reserves instead would let anyone
        // block or skew the first deposit by sending dust to the pool and calling `sync`.
        if (IERC20(pair).totalSupply() != 0) {
            (uint256 reserveA, uint256 reserveB) = _reserves(pair, tokenA, tokenB);
            uint256 amountBOptimal = FluidSwapV2Library.quote(amountADesired, reserveA, reserveB);
            if (amountBOptimal <= amountBDesired) {
                amountB = amountBOptimal;
            } else {
                amountA = FluidSwapV2Library.quote(amountBDesired, reserveB, reserveA);
            }
        }
        if (amountA < amountAMin) revert InsufficientAAmount();
        if (amountB < amountBMin) revert InsufficientBAmount();
    }

    function _removeLiquidity(
        address tokenA,
        address tokenB,
        uint256 liquidity,
        uint256 amountAMin,
        uint256 amountBMin,
        address to
    ) private returns (uint256 amountA, uint256 amountB) {
        address pair = _existingPair(tokenA, tokenB);
        _pull(pair, pair, liquidity);
        (uint256 amount0, uint256 amount1) = IFluidSwapV2Pair(pair).burn(to);
        (amountA, amountB) = tokenA < tokenB ? (amount0, amount1) : (amount1, amount0);
        if (amountA < amountAMin) revert InsufficientAAmount();
        if (amountB < amountBMin) revert InsufficientBAmount();
    }

    function _removeLiquidityETH(
        address token,
        uint256 liquidity,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to
    ) private returns (uint256 amountToken, uint256 amountETH) {
        (amountToken, amountETH) = _removeLiquidity(token, WETH, liquidity, amountTokenMin, amountETHMin, address(this));
        IERC20(token).safeTransfer(to, amountToken);
        _sendETH(to, amountETH);
    }

    /// @dev Forwards the tokens that arrived, which is less than the pool sent.
    function _removeLiquidityETHWithTokenFee(
        address token,
        uint256 liquidity,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to
    ) private returns (uint256 amountETH) {
        uint256 balanceBefore = IERC20(token).balanceOf(address(this));
        (, amountETH) = _removeLiquidity(token, WETH, liquidity, amountTokenMin, amountETHMin, address(this));
        IERC20(token).safeTransfer(to, IERC20(token).balanceOf(address(this)) - balanceBefore);
        _sendETH(to, amountETH);
    }

    /// @dev A permit is public once broadcast, so anyone can submit it first and make this one fail. The
    ///      allowance is then already there, and the withdrawal can go on.
    function _permit(address pair, uint256 liquidity, uint256 deadline, bool approveMax, uint8 v, bytes32 r, bytes32 s)
        private
    {
        uint256 value = approveMax ? type(uint256).max : liquidity;
        try IERC20Permit(pair).permit(msg.sender, address(this), value, deadline, v, r, s) {}
        catch {
            if (IERC20(pair).allowance(msg.sender, address(this)) < liquidity) revert InvalidPermit();
        }
    }

    // ------------------------------------------------------------ swap helpers

    function _amountsForExactInput(uint256 amountIn, uint256 amountOutMin, address[] calldata path)
        private
        view
        returns (uint256[] memory amounts)
    {
        amounts = getAmountsOut(amountIn, path);
        if (amounts[amounts.length - 1] < amountOutMin) revert InsufficientOutputAmount();
    }

    function _amountsForExactOutput(uint256 amountOut, uint256 amountInMax, address[] calldata path)
        private
        view
        returns (uint256[] memory amounts)
    {
        amounts = getAmountsIn(amountOut, path);
        if (amounts[0] > amountInMax) revert ExcessiveInputAmount();
    }

    /// @dev Swaps along the path. Each pool pays the next one directly, and the last one pays `to`.
    function _swap(uint256[] memory amounts, address[] calldata path, address to) private {
        for (uint256 i; i < path.length - 1; ++i) {
            _swapStep(_pairFor(path[i], path[i + 1]), path, i, amounts[i + 1], to);
        }
    }

    /// @dev Like `_swap`, but prices each step from what the pool received, because transfers may take a fee.
    /// @return received What `to` received after all fees.
    function _swapWhatArrives(address[] calldata path, uint256 amountOutMin, address to)
        private
        returns (uint256 received)
    {
        IERC20 lastToken = IERC20(path[path.length - 1]);
        uint256 balanceBefore = lastToken.balanceOf(to);

        for (uint256 i; i < path.length - 1; ++i) {
            address pair = _existingPair(path[i], path[i + 1]);
            (uint256 reserveIn, uint256 reserveOut) = _reserves(pair, path[i], path[i + 1]);
            uint256 amountIn = IERC20(path[i]).balanceOf(pair) - reserveIn;
            _swapStep(pair, path, i, FluidSwapV2Library.getAmountOut(amountIn, reserveIn, reserveOut), to);
        }

        received = lastToken.balanceOf(to) - balanceBefore;
        if (received < amountOutMin) revert InsufficientOutputAmount();
    }

    function _swapStep(address pair, address[] calldata path, uint256 i, uint256 amountOut, address to) private {
        address receiver = i + 2 < path.length ? _pairFor(path[i + 1], path[i + 2]) : to;
        (uint256 amount0Out, uint256 amount1Out) = path[i] < path[i + 1] ? (uint256(0), amountOut) : (amountOut, 0);
        IFluidSwapV2Pair(pair).swap(amount0Out, amount1Out, receiver, "");
    }

    function _payFirstPair(address[] calldata path, uint256 amount) private {
        _pull(path[0], _existingPair(path[0], path[1]), amount);
    }

    function _checkPath(address[] calldata path) private pure {
        if (path.length < 2) revert InvalidPath();
    }

    function _checkStartsWithWETH(address[] calldata path) private view {
        _checkPath(path);
        if (path[0] != WETH) revert InvalidPath();
    }

    function _checkEndsWithWETH(address[] calldata path) private view {
        _checkPath(path);
        if (path[path.length - 1] != WETH) revert InvalidPath();
    }

    // ------------------------------------------------------------- ETH helpers

    /// @dev Wraps ETH and sends it to a pool.
    function _payWithETH(address pair, uint256 amount) private {
        IWETH(WETH).deposit{value: amount}();
        IERC20(WETH).safeTransfer(pair, amount);
    }

    /// @dev Unwraps WETH and sends it as ETH.
    function _sendETH(address to, uint256 amount) private {
        IWETH(WETH).withdraw(amount);
        payable(to).sendValue(amount);
    }

    function _refundETH(uint256 spent) private {
        if (msg.value > spent) payable(msg.sender).sendValue(msg.value - spent);
    }

    // ------------------------------------------------------------ pool helpers

    /// @dev Moves tokens from the caller straight to a pool.
    function _pull(address token, address pair, uint256 amount) private {
        IERC20(token).safeTransferFrom(msg.sender, pair, amount);
    }

    function _pairFor(address tokenA, address tokenB) private view returns (address) {
        return FluidSwapV2Library.pairFor(factory, _pairCodeHash, tokenA, tokenB);
    }

    function _existingPair(address tokenA, address tokenB) private view returns (address pair) {
        pair = _pairFor(tokenA, tokenB);
        if (pair.code.length == 0) revert PairNotFound();
    }

    /// @dev Reserves in the order of the tokens given, not the pool's own order.
    function _reserves(address pair, address tokenA, address tokenB)
        private
        view
        returns (uint256 reserveA, uint256 reserveB)
    {
        (uint112 reserve0, uint112 reserve1,) = IFluidSwapV2Pair(pair).getReserves();
        return tokenA < tokenB ? (reserve0, reserve1) : (reserve1, reserve0);
    }
}
