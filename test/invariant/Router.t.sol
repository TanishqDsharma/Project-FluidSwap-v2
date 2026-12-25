// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {FluidSwapV2Pair} from "../../src/FluidSwapV2Pair.sol";
import {RouterBase} from "../RouterBase.t.sol";
import {Handler} from "./Handler.sol";

/// @notice Random sequences of calls. Subclasses turn the protocol fee off or on.
abstract contract RouterInvariant is RouterBase {
    FluidSwapV2Pair internal ethPair;
    Handler internal handler;
    uint256 internal totalEth;

    function _protocolFeeOn() internal pure virtual returns (bool);

    function setUp() public override {
        super.setUp();
        token0.mint(lp, 1e6 ether);
        token1.mint(lp, 1e6 ether);
        if (_protocolFeeOn()) {
            vm.prank(admin);
            factory.setFeeTo(recipient);
        }
        _addPool(token0, token1, 10_000 ether, 50_000 ether);
        _addEthPool(token1, 50_000 ether, 100 ether);
        ethPair = _pairOf(address(token1), address(weth));

        handler = new Handler(router, weth, token0, token1, [pair, ethPair], _protocolFeeOn());
        totalEth = _sumEth();
        targetContract(address(handler));
    }

    // That no LP token loses value is checked inside the handler, after every call.

    function invariant_AssetsAreConserved() public view {
        _assertRouterIsEmpty();
        assertEq(_sumEth(), totalEth, "ETH appeared or got stuck");
        assertEq(address(weth).balance, weth.totalSupply());
        _checkHolders(IERC20(address(token0)));
        _checkHolders(IERC20(address(token1)));
        _checkHolders(IERC20(address(weth)));
    }

    function invariant_LpTokensAddUp() public view {
        _checkPool(pair);
        _checkPool(ethPair);
    }

    /// At the end of each run everyone leaves. All of them must be able to, and the pools must stay usable.
    function afterInvariant() public {
        _everyoneLeaves(pair);
        _everyoneLeaves(ethPair);
    }

    function _checkHolders(IERC20 token) private view {
        uint256 sum = token.balanceOf(address(pair)) + token.balanceOf(address(ethPair)) + token.balanceOf(lp);
        // `trader` is not used here but was funded in the shared setup.
        sum += token.balanceOf(trader);
        for (uint256 i; i < handler.actorCount(); ++i) {
            sum += token.balanceOf(handler.actors(i));
        }
        assertEq(sum, token.totalSupply(), "tokens got stuck");
    }

    function _checkPool(FluidSwapV2Pair pool) private view {
        uint256 sum = pool.balanceOf(DEAD) + pool.balanceOf(lp) + pool.balanceOf(recipient);
        for (uint256 i; i < handler.actorCount(); ++i) {
            sum += pool.balanceOf(handler.actors(i));
        }
        assertEq(sum, pool.totalSupply());
        assertEq(pool.balanceOf(DEAD), MIN_LIQUIDITY);
        if (!_protocolFeeOn()) assertEq(pool.balanceOf(recipient), 0);

        (uint112 reserve0, uint112 reserve1,) = pool.getReserves();
        assertGe(IERC20(pool.token0()).balanceOf(address(pool)), reserve0);
        assertGe(IERC20(pool.token1()).balanceOf(address(pool)), reserve1);
    }

    function _everyoneLeaves(FluidSwapV2Pair pool) private {
        uint256 dust = _leave(pool, lp);
        for (uint256 i; i < handler.actorCount(); ++i) {
            dust += _leave(pool, handler.actors(i));
        }
        dust += _leave(pool, recipient);
        assertEq(pool.totalSupply(), MIN_LIQUIDITY + dust);

        (uint112 reserve0, uint112 reserve1,) = pool.getReserves();
        assertGt(reserve0, 0);
        assertGt(reserve1, 0);
    }

    /// @return dust LP tokens that are worth less than two units of a token, and so cannot be withdrawn.
    function _leave(FluidSwapV2Pair pool, address who) private returns (uint256 dust) {
        uint256 held = pool.balanceOf(who);
        if (!handler.canWithdraw(pool, held)) return held;
        vm.prank(who);
        assertTrue(pool.transfer(address(pool), held));
        pool.burn(who);
    }

    function _sumEth() private view returns (uint256 sum) {
        sum = address(weth).balance + lp.balance;
        for (uint256 i; i < handler.actorCount(); ++i) {
            sum += handler.actors(i).balance;
        }
    }
}

contract RouterInvariantTest is RouterInvariant {
    function _protocolFeeOn() internal pure override returns (bool) {
        return false;
    }
}

contract RouterInvariantWithProtocolFeeTest is RouterInvariant {
    function _protocolFeeOn() internal pure override returns (bool) {
        return true;
    }
}
