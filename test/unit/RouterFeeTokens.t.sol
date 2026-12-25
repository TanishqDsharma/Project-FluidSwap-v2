// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {FluidSwapV2Pair} from "../../src/FluidSwapV2Pair.sol";
import {IFluidSwapV2Pair} from "../../src/interfaces/IFluidSwapV2Pair.sol";
import {IFluidSwapV2Router} from "../../src/interfaces/IFluidSwapV2Router.sol";
import {FeeToken} from "../mocks/OddTokens.sol";
import {RouterBase} from "../RouterBase.t.sol";

/// @dev The token burns 1% of each transfer, so 100 sent into a pool arrives as 99.
contract RouterFeeTokensTest is RouterBase {
    FeeToken internal fee;
    FluidSwapV2Pair internal ethPair;
    address internal signer;
    uint256 internal signerKey;

    function setUp() public override {
        super.setUp();
        fee = new FeeToken();
        _give(fee, lp);
        _give(fee, trader);
        _addEthPool(fee, 100 ether, 4 ether);
        _addPool(fee, token0, 100 ether, 100 ether);
        ethPair = _pairOf(address(fee), address(weth));
        (signer, signerKey) = makeAddrAndKey("signer");
        vm.prank(lp);
        assertTrue(ethPair.transfer(signer, 2 ether));
    }

    function _out(uint256 amountIn, uint256 reserveIn, uint256 reserveOut) private pure returns (uint256) {
        return (amountIn * 997 * reserveOut) / (reserveIn * 1000 + amountIn * 997);
    }

    function test_Deposit_CountsWhatArrived() public view {
        assertEq(fee.balanceOf(address(ethPair)), 99 ether);
    }

    function test_RevertWhen_UsingTheNormalSwap() public {
        vm.prank(trader);
        vm.expectRevert(IFluidSwapV2Pair.KDecreased.selector);
        router.swapExactTokensForETH(10 ether, 0, _path(address(fee), address(weth)), trader, deadline);
    }

    function test_TokensForTokens_LimitAppliesToWhatArrives() public {
        // token0 to fee token to WETH: the fee is charged between the two pools.
        uint256 sent = _out(10 ether, 100 ether, 99 ether);
        uint256 expected = _out(sent - sent / 100, 99 ether, 4 ether);
        address[] memory path = _path(address(token0), address(fee), address(weth));
        vm.startPrank(trader);
        vm.expectRevert(IFluidSwapV2Router.InsufficientOutputAmount.selector);
        router.swapExactTokensForTokensSupportingFeeOnTransferTokens(10 ether, expected + 1, path, recipient, deadline);
        router.swapExactTokensForTokensSupportingFeeOnTransferTokens(10 ether, expected, path, recipient, deadline);
        vm.stopPrank();
        assertEq(weth.balanceOf(recipient), expected);
    }

    function test_ETHForTokens_LimitAppliesToWhatArrives() public {
        uint256 sent = _out(1 ether, 4 ether, 99 ether);
        uint256 arrives = sent - sent / 100;
        address[] memory path = _path(address(weth), address(fee));
        vm.startPrank(trader);
        vm.expectRevert(IFluidSwapV2Router.InsufficientOutputAmount.selector);
        router.swapExactETHForTokensSupportingFeeOnTransferTokens{value: 1 ether}(
            arrives + 1, path, recipient, deadline
        );
        router.swapExactETHForTokensSupportingFeeOnTransferTokens{value: 1 ether}(arrives, path, recipient, deadline);
        vm.stopPrank();
        assertEq(fee.balanceOf(recipient), arrives);
        _assertRouterIsEmpty();
    }

    function test_TokensForETH_PaysEth() public {
        uint256 expected = _out(9.9 ether, 99 ether, 4 ether);
        address[] memory path = _path(address(fee), address(weth));
        vm.startPrank(trader);
        vm.expectRevert(IFluidSwapV2Router.InsufficientOutputAmount.selector);
        router.swapExactTokensForETHSupportingFeeOnTransferTokens(10 ether, expected + 1, path, recipient, deadline);
        router.swapExactTokensForETHSupportingFeeOnTransferTokens(10 ether, expected, path, recipient, deadline);
        vm.stopPrank();
        assertEq(recipient.balance, expected);
        _assertRouterIsEmpty();
    }

    function test_RemoveLiquidityETH() public {
        vm.startPrank(signer);
        ethPair.approve(address(router), 2 ether);
        uint256 amountEth =
            router.removeLiquidityETHSupportingFeeOnTransferTokens(address(fee), 2 ether, 0, 0, recipient, deadline);
        vm.stopPrank();
        _assertWithdrawn(amountEth);
    }

    function test_RemoveLiquidityETHWithPermit() public {
        (uint8 v, bytes32 r, bytes32 s) = _signPermit(ethPair, signerKey, 2 ether);
        vm.prank(signer);
        uint256 amountEth = router.removeLiquidityETHWithPermitSupportingFeeOnTransferTokens(
            address(fee), 2 ether, 0, 0, recipient, deadline, false, v, r, s
        );
        _assertWithdrawn(amountEth);
    }

    /// 2 LP tokens out of sqrt(99 * 4), minus the 1% fee twice: pool to router, router to recipient.
    function _assertWithdrawn(uint256 amountEth) private view {
        uint256 supply = ethPair.totalSupply() + 2 ether;
        uint256 left = uint256(99 ether) * 2 ether / supply;
        left -= left / 100;
        left -= left / 100;
        assertEq(amountEth, uint256(4 ether) * 2 ether / supply);
        assertEq(recipient.balance, amountEth);
        assertEq(fee.balanceOf(recipient), left);
        assertEq(fee.balanceOf(address(router)), 0);
        _assertRouterIsEmpty();
    }
}
