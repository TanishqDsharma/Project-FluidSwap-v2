// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IFluidSwapV2Pair} from "../../src/interfaces/IFluidSwapV2Pair.sol";
import {FluidSwapV2Pair} from "../../src/FluidSwapV2Pair.sol";
import {FeeToken} from "../mocks/OddTokens.sol";
import {RouterBase} from "../RouterBase.t.sol";

contract AttacksTest is RouterBase {
    // ------------------------------------------------------- blocking new pools

    /// On Uniswap V2 this stops the router from making the first deposit, because one reserve is not zero.
    function test_DustAndSync_DoNotBlockTheFirstDeposit() public {
        token0.mint(address(pair), 1);
        pair.sync();
        uint256 minted = _addPool(token0, token1, 10 ether, 40 ether);
        assertEq(minted, 20 ether - MIN_LIQUIDITY);
    }

    /// Dust on both sides would otherwise set a false price that the first deposit has to follow.
    function test_DustOnBothSides_DoesNotSetThePrice() public {
        token0.mint(address(pair), 1000);
        token1.mint(address(pair), 1);
        pair.sync();
        vm.prank(lp);
        (uint256 amountA, uint256 amountB,) =
            router.addLiquidity(address(token0), address(token1), 10 ether, 40 ether, 10 ether, 40 ether, lp, deadline);
        assertEq(amountA, 10 ether);
        assertEq(amountB, 40 ether);
    }

    // --------------------------------------------------------- share inflation

    /// The attacker buys the smallest stake, then inflates it so that the next deposit rounds down.
    function test_ShareInflation_CostsTheAttackerFarMoreThanTheVictim() public {
        _addPool(token0, token1, MIN_LIQUIDITY + 1, MIN_LIQUIDITY + 1);
        assertEq(pair.balanceOf(lp), 1);
        vm.startPrank(lp);
        assertTrue(token0.transfer(address(pair), 10 ether));
        assertTrue(token1.transfer(address(pair), 10 ether));
        vm.stopPrank();
        pair.sync();

        vm.startPrank(trader);
        pair.approve(address(router), type(uint256).max);
        (,, uint256 minted) =
            router.addLiquidity(address(token0), address(token1), 1 ether, 1 ether, 0, 0, trader, deadline);
        router.removeLiquidity(address(token0), address(token1), minted, 0, 0, trader, deadline);
        vm.stopPrank();
        uint256 victimLoss = 1000 ether - token0.balanceOf(trader);

        _withdraw(lp, 1, lp);
        uint256 attackerLoss = 1000 ether - token0.balanceOf(lp);

        assertLt(victimLoss, 0.02 ether);
        assertGt(attackerLoss, 9.9 ether);
    }

    // ------------------------------------------------------------------ router

    /// Tokens sent to the router by mistake must not leak into someone else's trade.
    function test_Router_NeverForwardsMoreThanTheCallBroughtIn() public {
        FeeToken fee = new FeeToken();
        _give(fee, lp);
        _addEthPool(fee, 100 ether, 4 ether);
        FluidSwapV2Pair ethPair = _pairOf(address(fee), address(weth));

        fee.mint(address(router), 7 ether);
        vm.deal(address(this), 3 ether);
        weth.deposit{value: 3 ether}();
        assertTrue(weth.transfer(address(router), 3 ether));

        vm.startPrank(lp);
        ethPair.approve(address(router), type(uint256).max);
        router.removeLiquidityETHSupportingFeeOnTransferTokens(address(fee), 1 ether, 0, 0, lp, deadline);
        fee.approve(address(router), type(uint256).max);
        address[] memory path = _path(address(fee), address(weth));
        router.swapExactTokensForETHSupportingFeeOnTransferTokens(1 ether, 0, path, lp, deadline);
        vm.stopPrank();

        assertEq(fee.balanceOf(address(router)), 7 ether);
        assertEq(weth.balanceOf(address(router)), 3 ether);
    }

    // -------------------------------------------------------- balance mismatch

    /// If a token's balance shrinks by itself, the pool stops trading until `sync` accepts the loss.
    function test_ShrunkBalance_IsRecoveredWithSync() public {
        _addPool(token0, token1, 10 ether, 40 ether);
        token0.burn(address(pair), 1 ether);
        token1.mint(address(pair), 1 ether);
        vm.expectRevert(IFluidSwapV2Pair.KDecreased.selector);
        pair.swap(0.2 ether, 0, recipient, "");

        pair.sync();
        address[] memory path = _path(address(token0), address(token1));
        vm.prank(trader);
        router.swapExactTokensForTokens(1 ether, 1, path, recipient, deadline);
        assertGt(token1.balanceOf(recipient), 0);
    }
}
