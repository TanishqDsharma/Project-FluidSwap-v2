// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {FluidSwapV2Pair} from "../../src/FluidSwapV2Pair.sol";
import {IFluidSwapV2Pair} from "../../src/interfaces/IFluidSwapV2Pair.sol";
import {FlashBorrower} from "../mocks/Borrowers.sol";
import {MockERC20} from "../mocks/MockERC20.sol";
import {RouterBase} from "../RouterBase.t.sol";

/// @notice Random pools and trade sizes. Subclasses pick the decimals of the second token.
abstract contract RouterFuzz is RouterBase {
    MockERC20 internal a;
    MockERC20 internal b;
    FluidSwapV2Pair internal pool;
    uint256 internal reserveA;
    uint256 internal reserveB;

    function _decimals() internal pure virtual returns (uint8);

    function setUp() public override {
        super.setUp();
        a = new MockERC20("Token A", "A", 18);
        b = new MockERC20("Token B", "B", _decimals());
        pool = FluidSwapV2Pair(factory.createPair(address(a), address(b)));
        address[2] memory users = [lp, trader];
        for (uint256 i; i < users.length; ++i) {
            vm.startPrank(users[i]);
            a.approve(address(router), type(uint256).max);
            b.approve(address(router), type(uint256).max);
            pool.approve(address(router), type(uint256).max);
            vm.stopPrank();
        }
    }

    /// @dev 0.001 to 1 billion A against 1 to 1 trillion B. No call may lower k.
    modifier randomPool(uint256 seedA, uint256 seedB) {
        reserveA = bound(seedA, 0.001 ether, 1e9 ether);
        reserveB = bound(seedB, 10 ** _decimals(), 1e12 * 10 ** _decimals());
        a.mint(lp, reserveA);
        b.mint(lp, reserveB);
        _addPool(a, b, reserveA, reserveB);
        _;
        assertGe(_k(), reserveA * reserveB, "k fell");
    }

    function _k() private view returns (uint256) {
        (uint112 r0, uint112 r1,) = pool.getReserves();
        return uint256(r0) * r1;
    }

    /// @dev Calls `swap` with the outputs in the pool's order.
    function _takeFromPool(uint256 outA, uint256 outB) private {
        (uint256 out0, uint256 out1) = address(a) < address(b) ? (outA, outB) : (outB, outA);
        pool.swap(out0, out1, recipient, "");
    }

    function testFuzz_ExactInput_MatchesQuote(uint256 x, uint256 y, uint256 amountIn) public randomPool(x, y) {
        amountIn = bound(amountIn, 1, 1e12 ether);
        uint256 quoted = router.getAmountOut(amountIn, reserveA, reserveB);
        vm.assume(quoted > 0);
        a.mint(trader, amountIn);
        vm.prank(trader);
        router.swapExactTokensForTokens(amountIn, quoted, _path(address(a), address(b)), trader, deadline);
        assertEq(b.balanceOf(trader), quoted);
        assertEq(a.balanceOf(trader), 0);
    }

    function testFuzz_ExactOutput_MatchesQuote(uint256 x, uint256 y, uint256 amountOut) public randomPool(x, y) {
        amountOut = bound(amountOut, 1, reserveB * 9 / 10);
        uint256 cost = router.getAmountIn(amountOut, reserveA, reserveB);
        assertGe(router.getAmountOut(cost, reserveA, reserveB), amountOut);
        a.mint(trader, cost);
        vm.prank(trader);
        router.swapTokensForExactTokens(amountOut, cost, _path(address(a), address(b)), trader, deadline);
        assertEq(b.balanceOf(trader), amountOut);
        assertEq(a.balanceOf(trader), 0);
    }

    /// The quote is exactly the most the pool allows: one unit more is refused.
    function testFuzz_ExactInput_QuoteIsTheLimit(uint256 x, uint256 y, uint256 amountIn) public randomPool(x, y) {
        amountIn = bound(amountIn, 1, 1e12 ether);
        uint256 quoted = router.getAmountOut(amountIn, reserveA, reserveB);
        vm.assume(quoted > 0 && quoted + 1 < reserveB);
        a.mint(address(pool), amountIn);
        vm.expectRevert(IFluidSwapV2Pair.KDecreased.selector);
        _takeFromPool(0, quoted + 1);
        _takeFromPool(0, quoted);
    }

    function testFuzz_TwoSteps_MatchQuotes(uint256 x, uint256 y, uint256 amountIn) public randomPool(x, y) {
        b.mint(lp, reserveB);
        _addEthPool(b, reserveB, 100 ether);
        amountIn = bound(amountIn, 1, 1e12 ether);
        uint256 middle = router.getAmountOut(amountIn, reserveA, reserveB);
        vm.assume(middle > 0);
        uint256 last = router.getAmountOut(middle, reserveB, 100 ether);
        vm.assume(last > 0);
        a.mint(trader, amountIn);
        vm.prank(trader);
        router.swapExactTokensForETH(amountIn, last, _path(address(a), address(b), address(weth)), recipient, deadline);
        assertEq(recipient.balance, last);
        assertEq(b.balanceOf(address(router)), 0);
        _assertRouterIsEmpty();
    }

    function testFuzz_RoundTrip_NeverProfits(uint256 x, uint256 y, uint256 amountIn) public randomPool(x, y) {
        amountIn = bound(amountIn, 1, 1e12 ether);
        uint256 middle = router.getAmountOut(amountIn, reserveA, reserveB);
        vm.assume(middle > 0);
        vm.assume(router.getAmountOut(middle, reserveB - middle, reserveA + amountIn) > 0);
        a.mint(trader, amountIn);
        vm.startPrank(trader);
        router.swapExactTokensForTokens(amountIn, 0, _path(address(a), address(b)), trader, deadline);
        router.swapExactTokensForTokens(middle, 0, _path(address(b), address(a)), trader, deadline);
        vm.stopPrank();
        assertLt(a.balanceOf(trader), amountIn);
    }

    function testFuzz_DepositAndWithdraw_NeverProfits(uint256 x, uint256 y, uint256 amountA, uint256 amountB)
        public
        randomPool(x, y)
    {
        amountA = bound(amountA, reserveA / 1000 + 1, reserveA * 10);
        amountB = bound(amountB, reserveB / 1000 + 1, reserveB * 10);
        a.mint(trader, amountA);
        b.mint(trader, amountB);
        vm.startPrank(trader);
        (uint256 usedA, uint256 usedB, uint256 minted) =
            router.addLiquidity(address(a), address(b), amountA, amountB, 0, 0, trader, deadline);
        (uint256 backA, uint256 backB) = router.removeLiquidity(address(a), address(b), minted, 0, 0, trader, deadline);
        vm.stopPrank();
        assertTrue(usedA == amountA || usedB == amountB, "neither side was used up");
        assertLe(backA, usedA);
        assertLe(backB, usedB);
    }

    /// A loan costs exactly 0.3% of the repayment, rounded up. One unit less is refused.
    function testFuzz_FlashLoan_FeeIsExact(uint256 x, uint256 y, uint256 amount) public randomPool(x, y) {
        amount = bound(amount, 1, reserveA - 1);
        uint256 repay = Math.ceilDiv(amount * 1000, 997);
        FlashBorrower borrower = new FlashBorrower(pool);
        a.mint(address(borrower), repay - amount);
        bool isToken0 = address(a) < address(b);
        (uint256 amount0, uint256 amount1) = isToken0 ? (amount, uint256(0)) : (uint256(0), amount);

        vm.expectRevert(IFluidSwapV2Pair.KDecreased.selector);
        borrower.borrow(amount0, amount1, isToken0 ? repay - 1 : 0, isToken0 ? 0 : repay - 1);
        borrower.borrow(amount0, amount1, isToken0 ? repay : 0, isToken0 ? 0 : repay);
        assertEq(a.balanceOf(address(borrower)), 0);
    }

    function testFuzz_Oracle_AddsPriceTimesTime(uint256 x, uint256 y, uint256 start, uint256 elapsed)
        public
        randomPool(x, y)
    {
        // Covers the point in 2106 where the 32-bit clock wraps around.
        vm.warp(bound(start, block.timestamp, 2 ** 33));
        pool.sync();
        uint256 before0 = pool.price0CumulativeLast();
        uint256 before1 = pool.price1CumulativeLast();
        elapsed = bound(elapsed, 0, 2 ** 32 - 1);
        skip(elapsed);
        pool.sync();
        (uint112 r0, uint112 r1,) = pool.getReserves();
        unchecked {
            assertEq(pool.price0CumulativeLast() - before0, ((uint256(r1) << 112) / r0) * elapsed);
            assertEq(pool.price1CumulativeLast() - before1, ((uint256(r0) << 112) / r1) * elapsed);
        }
    }

    /// The protocol gets one sixth of the growth, rounded down in favour of the liquidity providers.
    function testFuzz_ProtocolFee_IsOneSixth(uint256 x, uint256 y, uint256 amountIn) public randomPool(x, y) {
        vm.prank(admin);
        factory.setFeeTo(recipient);
        a.mint(address(pool), reserveA);
        b.mint(address(pool), reserveB);
        pool.mint(lp);
        uint256 rootBefore = Math.sqrt(_k());

        // A larger trade can leave one unit of B, and half of that cannot be withdrawn.
        amountIn = bound(amountIn, 1, reserveA * 1000);
        uint256 out = router.getAmountOut(amountIn, reserveA * 2, reserveB * 2);
        vm.assume(out > 0);
        a.mint(trader, amountIn);
        vm.prank(trader);
        router.swapExactTokensForTokens(amountIn, 0, _path(address(a), address(b)), trader, deadline);
        uint256 rootAfter = Math.sqrt(_k());

        uint256 supply = pool.totalSupply();
        uint256 withdrawn = pool.balanceOf(lp) / 2;
        _withdrawFrom(withdrawn);
        uint256 fee = pool.balanceOf(recipient);
        uint256 growth = rootAfter - rootBefore;
        assertEq(pool.totalSupply(), supply + fee - withdrawn);
        assertLe(fee * 6 * rootAfter, (supply + fee) * growth, "too much");
        assertGt((fee + 1) * (5 * rootAfter + rootBefore), supply * growth, "too little");
        reserveA = 0;
    }

    function _withdrawFrom(uint256 amount) private {
        vm.prank(lp);
        router.removeLiquidity(address(a), address(b), amount, 0, 0, lp, deadline);
    }
}

contract RouterFuzz18Test is RouterFuzz {
    function _decimals() internal pure override returns (uint8) {
        return 18;
    }
}

contract RouterFuzz6Test is RouterFuzz {
    function _decimals() internal pure override returns (uint8) {
        return 6;
    }
}
