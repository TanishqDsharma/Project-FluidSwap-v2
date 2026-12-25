// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {FluidSwapV2Pair} from "../../src/FluidSwapV2Pair.sol";
import {FluidSwapV2Router} from "../../src/FluidSwapV2Router.sol";
import {FlashBorrower} from "../mocks/Borrowers.sol";
import {MockERC20} from "../mocks/MockERC20.sol";
import {MockWETH} from "../mocks/MockWETH.sol";

/// @notice Makes random but valid calls as three actors, on an A/B pool and a B/ETH pool.
/// After every call it checks that no LP token lost value.
contract Handler is Test {
    FluidSwapV2Router public immutable router;
    MockWETH public immutable weth;
    bool public immutable protocolFeeOn;
    FluidSwapV2Pair[2] public pools;
    address[3] public actors = [makeAddr("alice"), makeAddr("bob"), makeAddr("carol")];

    MockERC20 private immutable _tokenA;
    MockERC20 private immutable _tokenB;
    FlashBorrower private immutable _borrower;

    struct Snapshot {
        uint256 k;
        uint256 supply;
    }

    Snapshot[2] private _last;

    constructor(
        FluidSwapV2Router router_,
        MockWETH weth_,
        MockERC20 a,
        MockERC20 b,
        FluidSwapV2Pair[2] memory pools_,
        bool feeOn
    ) {
        (router, weth, _tokenA, _tokenB, pools, protocolFeeOn) = (router_, weth_, a, b, pools_, feeOn);
        _borrower = new FlashBorrower(pools_[0]);
        _last[0] = _snapshot(pools_[0]);
        _last[1] = _snapshot(pools_[1]);
        for (uint256 i; i < actors.length; ++i) {
            vm.deal(actors[i], 1e6 ether);
            a.mint(actors[i], 1e9 ether);
            b.mint(actors[i], 1e9 ether);
            vm.startPrank(actors[i]);
            a.approve(address(router_), type(uint256).max);
            b.approve(address(router_), type(uint256).max);
            pools_[0].approve(address(router_), type(uint256).max);
            pools_[1].approve(address(router_), type(uint256).max);
            vm.stopPrank();
        }
    }

    /// @dev LP value is measured as sqrt(reserve0 x reserve1) / supply. Squared, "did not fall" becomes
    ///      kAfter * supplyBefore^2 >= kBefore * supplyAfter^2, compared as 512-bit numbers.
    ///      With the protocol fee on, growth is shared at the next deposit or withdrawal. So the value is then
    ///      compared between those: the protocol may take part of the gain, but never more than the gain.
    modifier lpValueNeverFalls() {
        _;
        for (uint256 i; i < pools.length; ++i) {
            Snapshot memory current = _snapshot(pools[i]);
            Snapshot memory last = _last[i];
            if (protocolFeeOn && current.supply == last.supply) continue;
            (uint256 newHigh, uint256 newLow) = Math.mul512(current.k, last.supply * last.supply);
            (uint256 oldHigh, uint256 oldLow) = Math.mul512(last.k, current.supply * current.supply);
            assertTrue(newHigh > oldHigh || (newHigh == oldHigh && newLow >= oldLow), "LP tokens lost value");
            _last[i] = current;
        }
    }

    // --------------------------------------------------------------- liquidity

    function addLiquidity(uint256 who, uint256 amountA, uint256 amountB) external lpValueNeverFalls {
        address actor = _actor(who);
        (amountA, amountB) = (bound(amountA, 1, 10_000 ether), bound(amountB, 1, 10_000 ether));
        _assumeMints(pools[0], address(_tokenA), amountA, amountB);
        vm.prank(actor);
        router.addLiquidity(address(_tokenA), address(_tokenB), amountA, amountB, 0, 0, actor, block.timestamp);
    }

    function addLiquidityETH(uint256 who, uint256 amountB, uint256 amountEth) external lpValueNeverFalls {
        address actor = _actor(who);
        (amountB, amountEth) = (bound(amountB, 1, 10_000 ether), bound(amountEth, 1, 100 ether));
        _assumeMints(pools[1], address(_tokenB), amountB, amountEth);
        vm.prank(actor);
        router.addLiquidityETH{value: amountEth}(address(_tokenB), amountB, 0, 0, actor, block.timestamp);
    }

    function removeLiquidity(uint256 who, uint256 amount) external lpValueNeverFalls {
        address actor = _actor(who);
        amount = _boundWithdrawal(pools[0], actor, amount);
        vm.prank(actor);
        router.removeLiquidity(address(_tokenB), address(_tokenA), amount, 0, 0, actor, block.timestamp);
    }

    function removeLiquidityETH(uint256 who, uint256 amount) external lpValueNeverFalls {
        address actor = _actor(who);
        amount = _boundWithdrawal(pools[1], actor, amount);
        vm.prank(actor);
        router.removeLiquidityETH(address(_tokenB), amount, 0, 0, actor, block.timestamp);
    }

    // ------------------------------------------------------------------- swaps

    function swapExactInput(uint256 who, uint256 route, uint256 amountIn) external lpValueNeverFalls {
        address actor = _actor(who);
        address[] memory path = _path(route);
        bool ethIn = path[0] == address(weth);
        amountIn = bound(amountIn, 1, ethIn ? 100 ether : 10_000 ether);
        uint256 out = _quoteOut(amountIn, path);

        uint256 balanceBefore = _balance(path[path.length - 1], actor);
        vm.prank(actor);
        if (ethIn) {
            router.swapExactETHForTokens{value: amountIn}(out, path, actor, block.timestamp);
        } else if (path[path.length - 1] == address(weth)) {
            router.swapExactTokensForETH(amountIn, out, path, actor, block.timestamp);
        } else {
            router.swapExactTokensForTokens(amountIn, out, path, actor, block.timestamp);
        }
        assertEq(_balance(path[path.length - 1], actor) - balanceBefore, out, "swap differs from its quote");
    }

    function swapExactOutput(uint256 who, uint256 route, uint256 amountOut) external lpValueNeverFalls {
        address actor = _actor(who);
        address[] memory path = _path(route);
        bool ethOut = path[path.length - 1] == address(weth);
        amountOut = bound(amountOut, 1, ethOut ? 100 ether : 10_000 ether);
        uint256 cost = _quoteIn(amountOut, path);
        uint256 balanceBefore = _balance(path[0], actor);
        vm.assume(cost < balanceBefore);

        vm.prank(actor);
        if (path[0] == address(weth)) {
            // One wei too much, which must come back.
            router.swapETHForExactTokens{value: cost + 1}(amountOut, path, actor, block.timestamp);
        } else if (ethOut) {
            router.swapTokensForExactETH(amountOut, cost, path, actor, block.timestamp);
        } else {
            router.swapTokensForExactTokens(amountOut, cost, path, actor, block.timestamp);
        }
        assertEq(balanceBefore - _balance(path[0], actor), cost, "swap differs from its quote");
    }

    function flashLoan(uint256 who, uint256 amount0, uint256 amount1) external lpValueNeverFalls {
        address actor = _actor(who);
        FluidSwapV2Pair pool = pools[0];
        (uint112 reserve0, uint112 reserve1,) = pool.getReserves();
        (amount0, amount1) = (bound(amount0, 0, reserve0 - 1), bound(amount1, 0, reserve1 - 1));
        vm.assume(amount0 + amount1 > 0);
        uint256 repay0 = Math.ceilDiv(amount0 * 1000, 997);
        uint256 repay1 = Math.ceilDiv(amount1 * 1000, 997);
        MockERC20 token0 = MockERC20(pool.token0());
        MockERC20 token1 = MockERC20(pool.token1());
        vm.startPrank(actor);
        assertTrue(token0.transfer(address(_borrower), repay0 - amount0));
        assertTrue(token1.transfer(address(_borrower), repay1 - amount1));
        vm.stopPrank();
        _borrower.borrow(amount0, amount1, repay0, repay1);
    }

    // ----------------------------------------------------- gifts, skim and sync

    /// @dev Moves tokens into a pool without calling it.
    function gift(uint256 who, uint256 which, uint256 amountB, uint256 amountOther) external lpValueNeverFalls {
        address actor = _actor(who);
        address pool = address(pools[which % 2]);
        (amountB, amountOther) = (bound(amountB, 0, 100 ether), bound(amountOther, 0, 1 ether));
        vm.startPrank(actor);
        assertTrue(_tokenB.transfer(pool, amountB));
        if (which % 2 == 0) {
            assertTrue(_tokenA.transfer(pool, amountOther));
        } else {
            weth.deposit{value: amountOther}();
            assertTrue(weth.transfer(pool, amountOther));
        }
        vm.stopPrank();
    }

    function skim(uint256 who, uint256 which) external lpValueNeverFalls {
        pools[which % 2].skim(_actor(who));
    }

    function sync(uint256 which) external lpValueNeverFalls {
        pools[which % 2].sync();
    }

    // ----------------------------------------------------------------- helpers

    function actorCount() external view returns (uint256) {
        return actors.length;
    }

    /// @dev `burn` refuses to pay zero, so dust cannot be withdrawn. At 2 or more a protocol fee minted in the
    ///      same call, which dilutes by at most a sixth, cannot bring the payout to zero.
    function canWithdraw(FluidSwapV2Pair pool, uint256 amount) public view returns (bool) {
        (uint112 reserve0, uint112 reserve1,) = pool.getReserves();
        uint256 supply = pool.totalSupply();
        return amount * reserve0 / supply >= 2 && amount * reserve1 / supply >= 2;
    }

    function _boundWithdrawal(FluidSwapV2Pair pool, address actor, uint256 amount) private view returns (uint256) {
        uint256 held = pool.balanceOf(actor);
        vm.assume(held > 0);
        amount = bound(amount, 1, held);
        vm.assume(canWithdraw(pool, amount));
        return amount;
    }

    /// @dev Skips deposits too small to be worth one LP token.
    function _assumeMints(FluidSwapV2Pair pool, address tokenX, uint256 amountX, uint256 amountY) private view {
        (uint256 reserveX, uint256 reserveY,) = pool.getReserves();
        if (pool.token0() != tokenX) (reserveX, reserveY) = (reserveY, reserveX);
        uint256 optimalY = amountX * reserveY / reserveX;
        if (optimalY <= amountY) amountY = optimalY;
        else amountX = amountY * reserveX / reserveY;
        uint256 supply = pool.totalSupply();
        vm.assume(amountX * supply / reserveX > 0 && amountY * supply / reserveY > 0);
    }

    function _quoteOut(uint256 amountIn, address[] memory path) private view returns (uint256 out) {
        try router.getAmountsOut(amountIn, path) returns (uint256[] memory amounts) {
            out = amounts[amounts.length - 1];
        } catch {}
        vm.assume(out > 0);
    }

    function _quoteIn(uint256 amountOut, address[] memory path) private view returns (uint256 cost) {
        try router.getAmountsIn(amountOut, path) returns (uint256[] memory amounts) {
            cost = amounts[0];
        } catch {}
        vm.assume(cost > 0);
    }

    function _path(uint256 route) private view returns (address[] memory path) {
        address[3] memory tokens = [address(_tokenA), address(_tokenB), address(weth)];
        if (route / 6 % 2 == 1) (tokens[0], tokens[2]) = (tokens[2], tokens[0]);
        uint256 kind = route % 3;
        path = new address[](kind == 0 ? 3 : 2);
        uint256 offset = kind == 2 ? 1 : 0;
        for (uint256 i; i < path.length; ++i) {
            path[i] = tokens[i + offset];
        }
    }

    function _balance(address token, address who) private view returns (uint256) {
        return token == address(weth) ? who.balance : MockERC20(token).balanceOf(who);
    }

    function _actor(uint256 who) private view returns (address) {
        return actors[who % actors.length];
    }

    function _snapshot(FluidSwapV2Pair pool) private view returns (Snapshot memory) {
        (uint112 reserve0, uint112 reserve1,) = pool.getReserves();
        return Snapshot(uint256(reserve0) * reserve1, pool.totalSupply());
    }
}
