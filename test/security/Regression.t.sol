// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IFluidSwapV2Pair} from "../../src/interfaces/IFluidSwapV2Pair.sol";
import {IFluidSwapV2Router} from "../../src/interfaces/IFluidSwapV2Router.sol";
import {RouterBase} from "../RouterBase.t.sol";

/// @notice One test for each bug found in the first version of FluidSwap V2.
contract RegressionTest is RouterBase {
    address[] internal path;

    function setUp() public override {
        super.setUp();
        _addPool(token0, token1, 100 ether, 200 ether);
        path = _path(address(token0), address(token1));
    }

    /// The router called a function the pool did not have, so no swap could ever succeed.
    function test_RouterSwaps_Succeed() public {
        vm.startPrank(trader);
        router.swapExactTokensForTokens(1 ether, 1, path, recipient, deadline);
        router.swapTokensForExactTokens(1 ether, 1 ether, path, recipient, deadline);
        vm.stopPrank();
        assertGt(token1.balanceOf(recipient), 2 ether);
    }

    /// The pool sent the output twice.
    function test_Swap_PaysOutOnce() public {
        token0.mint(address(pair), 10 ether);
        pair.swap(0, 1 ether, recipient, "");
        assertEq(token1.balanceOf(recipient), 1 ether);
    }

    /// Amounts came back in the pool's token order, and the minimums were checked against the wrong token.
    function test_RemoveLiquidity_ReportsAmountsInTheCallersOrder() public {
        vm.startPrank(lp);
        pair.approve(address(router), type(uint256).max);
        uint256 amount = pair.totalSupply() / 100;
        (uint256 amountA, uint256 amountB) =
            router.removeLiquidity(address(token1), address(token0), amount, 1.9 ether, 0.9 ether, lp, deadline);
        vm.stopPrank();
        assertApproxEqAbs(amountA, 2 ether, 10);
        assertApproxEqAbs(amountB, 1 ether, 10);
    }

    /// The loop read past the end of the path.
    function test_GetAmountsIn_Works() public view {
        uint256[] memory amounts = router.getAmountsIn(1 ether, path);
        assertEq(amounts.length, 2);
        assertGt(amounts[0], 0.5 ether);
        assertEq(amounts[1], 1 ether);
    }

    /// The limit on the cost was compared with the output.
    function test_ExactOutput_LimitAppliesToTheCost() public {
        uint256 cost = router.getAmountsIn(1 ether, path)[0];
        vm.startPrank(trader);
        vm.expectRevert(IFluidSwapV2Router.ExcessiveInputAmount.selector);
        router.swapTokensForExactTokens(1 ether, cost - 1, path, recipient, deadline);
        router.swapTokensForExactTokens(1 ether, cost, path, recipient, deadline);
        vm.stopPrank();
    }

    /// A deposit that exactly met the minimum was refused.
    function test_AddLiquidity_AcceptsExactlyTheMinimum() public {
        vm.prank(trader);
        (uint256 amountA, uint256 amountB,) =
            router.addLiquidity(address(token0), address(token1), 1 ether, 2 ether, 1 ether, 2 ether, trader, deadline);
        assertEq(amountA, 1 ether);
        assertEq(amountB, 2 ether);
    }

    /// `burn` compared the second amount with 1 instead of 0, so LP tokens could be burned for nothing.
    function test_Burn_RefusesToPayNothingOfTheSecondToken() public {
        token1.burn(address(pair), 200 ether - 1);
        pair.sync();
        vm.prank(lp);
        assertTrue(pair.transfer(address(pair), 1 ether));
        vm.expectRevert(IFluidSwapV2Pair.InsufficientLiquidityBurned.selector);
        pair.burn(lp);
    }
}
