// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Errors} from "@openzeppelin/contracts/utils/Errors.sol";
import {IFluidSwapV2Router} from "../../src/interfaces/IFluidSwapV2Router.sol";
import {FluidSwapV2Library} from "../../src/libraries/FluidSwapV2Library.sol";
import {RejectsEther} from "../mocks/OddTokens.sol";
import {RouterBase} from "../RouterBase.t.sol";

/// @dev Pools: 100 token0 / 200 token1, and 400 token1 / 8 ETH. So token0 to ETH goes through token1.
contract RouterSwapTest is RouterBase {
    address[] internal toToken1;
    address[] internal toEth;
    address[] internal fromEth;

    function setUp() public override {
        super.setUp();
        _addPool(token0, token1, 100 ether, 200 ether);
        _addEthPool(token1, 400 ether, 8 ether);
        toToken1 = _path(address(token0), address(token1));
        toEth = _path(address(token0), address(token1), address(weth));
        fromEth = _path(address(weth), address(token1), address(token0));
    }

    /// @dev Written out here, not taken from the library, so that a mistake there is noticed.
    function _out(uint256 amountIn, uint256 reserveIn, uint256 reserveOut) private pure returns (uint256) {
        return (amountIn * 997 * reserveOut) / (reserveIn * 1000 + amountIn * 997);
    }

    function _in(uint256 amountOut, uint256 reserveIn, uint256 reserveOut) private pure returns (uint256) {
        return (amountOut * reserveIn * 1000) / ((reserveOut - amountOut) * 997) + 1;
    }

    // --------------------------------------------------------- token for token

    function test_ExactTokensForTokens_OneStep() public {
        uint256 expected = _out(10 ether, 100 ether, 200 ether);
        vm.prank(trader);
        uint256[] memory amounts = router.swapExactTokensForTokens(10 ether, expected, toToken1, recipient, deadline);
        assertApproxEqAbs(expected, 18.132 ether, 0.001 ether);
        assertEq(amounts.length, 2);
        assertEq(amounts[0], 10 ether);
        assertEq(amounts[1], expected);
        assertEq(token1.balanceOf(recipient), expected);
        assertEq(token0.balanceOf(trader), 990 ether);
    }

    function test_ExactTokensForTokens_InTheOtherDirection() public {
        uint256 expected = _out(10 ether, 200 ether, 100 ether);
        vm.prank(trader);
        router.swapExactTokensForTokens(
            10 ether, expected, _path(address(token1), address(token0)), recipient, deadline
        );
        assertEq(token0.balanceOf(recipient), expected);
    }

    function test_ExactTokensForTokens_TwoSteps() public {
        uint256 middle = _out(10 ether, 100 ether, 200 ether);
        uint256 last = _out(middle, 400 ether, 8 ether);
        vm.prank(trader);
        uint256[] memory amounts = router.swapExactTokensForTokens(10 ether, last, toEth, recipient, deadline);
        assertEq(amounts[1], middle);
        assertEq(amounts[2], last);
        assertEq(weth.balanceOf(recipient), last);
        assertEq(token1.balanceOf(recipient), 0);
    }

    function test_TokensForExactTokens_TwoSteps() public {
        uint256 middle = _in(1 ether, 400 ether, 8 ether);
        uint256 first = _in(middle, 100 ether, 200 ether);
        vm.prank(trader);
        uint256[] memory amounts = router.swapTokensForExactTokens(1 ether, first, toEth, recipient, deadline);
        assertEq(amounts[0], first);
        assertEq(amounts[1], middle);
        assertEq(weth.balanceOf(recipient), 1 ether);
        assertEq(token0.balanceOf(trader), 1000 ether - first);
    }

    function test_RevertWhen_TokenSwapMissesItsLimit() public {
        uint256 out = _out(10 ether, 100 ether, 200 ether);
        uint256 cost = _in(10 ether, 100 ether, 200 ether);
        vm.startPrank(trader);
        vm.expectRevert(IFluidSwapV2Router.InsufficientOutputAmount.selector);
        router.swapExactTokensForTokens(10 ether, out + 1, toToken1, trader, deadline);
        vm.expectRevert(IFluidSwapV2Router.ExcessiveInputAmount.selector);
        router.swapTokensForExactTokens(10 ether, cost - 1, toToken1, trader, deadline);
        vm.stopPrank();
    }

    // --------------------------------------------------------------------- ETH

    function test_ExactETHForTokens() public {
        uint256 middle = _out(1 ether, 8 ether, 400 ether);
        uint256 last = _out(middle, 200 ether, 100 ether);
        vm.prank(trader);
        uint256[] memory amounts = router.swapExactETHForTokens{value: 1 ether}(last, fromEth, recipient, deadline);
        assertEq(amounts[2], last);
        assertEq(token0.balanceOf(recipient), last);
        assertEq(trader.balance, 999 ether);
        _assertRouterIsEmpty();
    }

    function test_ETHForExactTokens_RefundsTheRest() public {
        uint256 middle = _in(10 ether, 200 ether, 100 ether);
        uint256 cost = _in(middle, 8 ether, 400 ether);
        vm.prank(trader);
        router.swapETHForExactTokens{value: 5 ether}(10 ether, fromEth, recipient, deadline);
        assertEq(token0.balanceOf(recipient), 10 ether);
        assertEq(trader.balance, 1000 ether - cost);
        assertEq(recipient.balance, 0);
        _assertRouterIsEmpty();
    }

    function test_ExactTokensForETH() public {
        uint256 last = _out(_out(10 ether, 100 ether, 200 ether), 400 ether, 8 ether);
        vm.prank(trader);
        router.swapExactTokensForETH(10 ether, last, toEth, recipient, deadline);
        assertEq(recipient.balance, last);
        _assertRouterIsEmpty();
    }

    function test_TokensForExactETH() public {
        uint256 cost = _in(_in(1 ether, 400 ether, 8 ether), 100 ether, 200 ether);
        vm.prank(trader);
        router.swapTokensForExactETH(1 ether, cost, toEth, recipient, deadline);
        assertEq(recipient.balance, 1 ether);
        assertEq(token0.balanceOf(trader), 1000 ether - cost);
        _assertRouterIsEmpty();
    }

    function test_RevertWhen_EthSwapMissesItsLimit() public {
        uint256 tokensOut = _out(_out(1 ether, 8 ether, 400 ether), 200 ether, 100 ether);
        uint256 ethOut = _out(_out(10 ether, 100 ether, 200 ether), 400 ether, 8 ether);
        uint256 ethCost = _in(_in(10 ether, 200 ether, 100 ether), 8 ether, 400 ether);
        uint256 tokenCost = _in(_in(1 ether, 400 ether, 8 ether), 100 ether, 200 ether);
        vm.startPrank(trader);
        vm.expectRevert(IFluidSwapV2Router.InsufficientOutputAmount.selector);
        router.swapExactETHForTokens{value: 1 ether}(tokensOut + 1, fromEth, trader, deadline);
        vm.expectRevert(IFluidSwapV2Router.InsufficientOutputAmount.selector);
        router.swapExactTokensForETH(10 ether, ethOut + 1, toEth, trader, deadline);
        vm.expectRevert(IFluidSwapV2Router.ExcessiveInputAmount.selector);
        router.swapETHForExactTokens{value: ethCost - 1}(10 ether, fromEth, trader, deadline);
        vm.expectRevert(IFluidSwapV2Router.ExcessiveInputAmount.selector);
        router.swapTokensForExactETH(1 ether, tokenCost - 1, toEth, trader, deadline);
        vm.stopPrank();
    }

    function test_RevertWhen_RecipientCannotReceiveEth() public {
        address rejects = address(new RejectsEther());
        vm.prank(trader);
        vm.expectRevert(Errors.FailedCall.selector);
        router.swapExactTokensForETH(10 ether, 0, toEth, rejects, deadline);
    }

    // ------------------------------------------------------------------- paths

    function test_RevertWhen_EthPathDoesNotUseWethAtTheRightEnd() public {
        vm.startPrank(trader);
        vm.expectRevert(IFluidSwapV2Router.InvalidPath.selector);
        router.swapExactETHForTokens{value: 1 ether}(0, toEth, trader, deadline);
        vm.expectRevert(IFluidSwapV2Router.InvalidPath.selector);
        router.swapETHForExactTokens{value: 1 ether}(1, toEth, trader, deadline);
        vm.expectRevert(IFluidSwapV2Router.InvalidPath.selector);
        router.swapExactTokensForETH(1 ether, 0, fromEth, trader, deadline);
        vm.expectRevert(IFluidSwapV2Router.InvalidPath.selector);
        router.swapTokensForExactETH(1, 1 ether, fromEth, trader, deadline);
        vm.expectRevert(IFluidSwapV2Router.InvalidPath.selector);
        router.swapExactETHForTokensSupportingFeeOnTransferTokens{value: 1 ether}(0, toEth, trader, deadline);
        vm.expectRevert(IFluidSwapV2Router.InvalidPath.selector);
        router.swapExactTokensForETHSupportingFeeOnTransferTokens(1 ether, 0, fromEth, trader, deadline);
        vm.stopPrank();
    }

    function test_RevertWhen_PathIsTooShort() public {
        address[] memory none = new address[](0);
        address[] memory one = new address[](1);
        one[0] = address(weth);
        address[][2] memory paths = [none, one];
        vm.startPrank(trader);
        for (uint256 i; i < paths.length; ++i) {
            bytes[9] memory calls = _everySwap(paths[i]);
            for (uint256 j; j < calls.length; ++j) {
                (bool ok, bytes memory reason) = address(router).call(calls[j]);
                assertFalse(ok);
                assertEq(bytes4(reason), IFluidSwapV2Router.InvalidPath.selector);
            }
            vm.expectRevert(IFluidSwapV2Router.InvalidPath.selector);
            router.getAmountsOut(1, paths[i]);
            vm.expectRevert(IFluidSwapV2Router.InvalidPath.selector);
            router.getAmountsIn(1, paths[i]);
        }
        vm.stopPrank();
    }

    function test_RevertWhen_APoolOnThePathDoesNotExist() public {
        address[] memory path = _path(address(token0), address(weth));
        vm.startPrank(trader);
        vm.expectRevert(IFluidSwapV2Router.PairNotFound.selector);
        router.swapExactTokensForTokens(1 ether, 0, path, trader, deadline);
        vm.expectRevert(IFluidSwapV2Router.PairNotFound.selector);
        router.swapTokensForExactTokens(1 ether, 1 ether, path, trader, deadline);
        vm.expectRevert(IFluidSwapV2Router.PairNotFound.selector);
        router.swapExactTokensForTokensSupportingFeeOnTransferTokens(1 ether, 0, path, trader, deadline);
        vm.stopPrank();
    }

    function test_RevertWhen_Late() public {
        vm.warp(deadline + 1);
        bytes[9] memory calls = _everySwap(toToken1);
        for (uint256 i; i < calls.length; ++i) {
            (bool ok, bytes memory reason) = address(router).call(calls[i]);
            assertFalse(ok);
            assertEq(bytes4(reason), IFluidSwapV2Router.Expired.selector);
        }
    }

    function _everySwap(address[] memory path) private view returns (bytes[9] memory) {
        return [
            abi.encodeCall(router.swapExactTokensForTokens, (1, 0, path, trader, deadline)),
            abi.encodeCall(router.swapTokensForExactTokens, (1, 1, path, trader, deadline)),
            abi.encodeCall(router.swapExactETHForTokens, (0, path, trader, deadline)),
            abi.encodeCall(router.swapTokensForExactETH, (1, 1, path, trader, deadline)),
            abi.encodeCall(router.swapExactTokensForETH, (1, 0, path, trader, deadline)),
            abi.encodeCall(router.swapETHForExactTokens, (1, path, trader, deadline)),
            abi.encodeCall(router.swapExactTokensForTokensSupportingFeeOnTransferTokens, (1, 0, path, trader, deadline)),
            abi.encodeCall(router.swapExactETHForTokensSupportingFeeOnTransferTokens, (0, path, trader, deadline)),
            abi.encodeCall(router.swapExactTokensForETHSupportingFeeOnTransferTokens, (1, 0, path, trader, deadline))
        ];
    }

    // ------------------------------------------------------------------ quotes

    function test_Quotes() public view {
        assertEq(router.quote(100, 2000, 4000), 200);
        assertEq(router.getAmountOut(100, 2000, 4000), 189);
        assertEq(router.getAmountIn(50, 2000, 4000), 26);

        uint256 middle = _out(10 ether, 100 ether, 200 ether);
        uint256[] memory amounts = router.getAmountsOut(10 ether, toEth);
        assertEq(amounts[0], 10 ether);
        assertEq(amounts[1], middle);
        assertEq(amounts[2], _out(middle, 400 ether, 8 ether));

        middle = _in(1 ether, 400 ether, 8 ether);
        amounts = router.getAmountsIn(1 ether, toEth);
        assertEq(amounts[0], _in(middle, 100 ether, 200 ether));
        assertEq(amounts[1], middle);
        assertEq(amounts[2], 1 ether);
    }

    function test_RevertWhen_BuyingAWholeReserve() public {
        vm.prank(trader);
        vm.expectRevert(FluidSwapV2Library.InsufficientLiquidity.selector);
        router.swapTokensForExactTokens(200 ether, type(uint256).max, toToken1, trader, deadline);
    }
}
