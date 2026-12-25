// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {FluidSwapV2Pair} from "../../src/FluidSwapV2Pair.sol";
import {IFluidSwapV2Router} from "../../src/interfaces/IFluidSwapV2Router.sol";
import {MockERC20} from "../mocks/MockERC20.sol";
import {RouterBase} from "../RouterBase.t.sol";

contract RouterLiquidityTest is RouterBase {
    address internal signer;
    uint256 internal signerKey;

    function setUp() public override {
        super.setUp();
        (signer, signerKey) = makeAddrAndKey("signer");
    }

    // ----------------------------------------------------------- add liquidity

    function test_AddLiquidity_CreatesThePoolAndTakesEverything() public {
        (MockERC20 a, MockERC20 b) = _newTokens();
        _give(a, lp);
        _give(b, lp);
        vm.prank(lp);
        (uint256 amountB, uint256 amountA, uint256 minted) =
            router.addLiquidity(address(b), address(a), 40 ether, 10 ether, 40 ether, 10 ether, recipient, deadline);

        FluidSwapV2Pair created = _pairOf(address(a), address(b));
        assertEq(amountA, 10 ether);
        assertEq(amountB, 40 ether);
        assertEq(minted, 20 ether - MIN_LIQUIDITY);
        assertEq(created.balanceOf(recipient), minted);
        assertEq(a.balanceOf(address(created)), 10 ether);
        assertEq(b.balanceOf(address(created)), 40 ether);
    }

    function test_AddLiquidity_LimitedByTokenA() public {
        _addPool(token0, token1, 100 ether, 200 ether);
        vm.prank(trader);
        (uint256 amountA, uint256 amountB,) = router.addLiquidity(
            address(token0), address(token1), 10 ether, 50 ether, 10 ether, 20 ether, trader, deadline
        );
        assertEq(amountA, 10 ether);
        assertEq(amountB, 20 ether);
        assertEq(token1.balanceOf(trader), 980 ether);
    }

    function test_AddLiquidity_LimitedByTokenB() public {
        _addPool(token0, token1, 100 ether, 200 ether);
        vm.prank(trader);
        (uint256 amountA, uint256 amountB,) = router.addLiquidity(
            address(token0), address(token1), 50 ether, 20 ether, 10 ether, 20 ether, trader, deadline
        );
        assertEq(amountA, 10 ether);
        assertEq(amountB, 20 ether);
        assertEq(token0.balanceOf(trader), 990 ether);
    }

    function test_AddLiquidity_AcceptsTokensInEitherOrder() public {
        _addPool(token0, token1, 100 ether, 200 ether);
        vm.prank(trader);
        (uint256 amountA, uint256 amountB,) =
            router.addLiquidity(address(token1), address(token0), 20 ether, 50 ether, 0, 0, trader, deadline);
        assertEq(amountA, 20 ether);
        assertEq(amountB, 10 ether);
    }

    function test_RevertWhen_DepositWouldMissAMinimum() public {
        _addPool(token0, token1, 100 ether, 200 ether);
        vm.startPrank(trader);
        vm.expectRevert(IFluidSwapV2Router.InsufficientBAmount.selector);
        router.addLiquidity(address(token0), address(token1), 10 ether, 50 ether, 0, 20 ether + 1, trader, deadline);
        vm.expectRevert(IFluidSwapV2Router.InsufficientAAmount.selector);
        router.addLiquidity(address(token0), address(token1), 50 ether, 20 ether, 10 ether + 1, 0, trader, deadline);
        vm.stopPrank();
    }

    function test_AddLiquidityETH_CreatesThePool() public {
        vm.prank(lp);
        (uint256 amountToken, uint256 amountEth, uint256 minted) =
            router.addLiquidityETH{value: 4 ether}(address(token0), 100 ether, 0, 0, recipient, deadline);
        FluidSwapV2Pair created = _pairOf(address(token0), address(weth));
        assertEq(amountToken, 100 ether);
        assertEq(amountEth, 4 ether);
        assertEq(created.balanceOf(recipient), minted);
        assertEq(weth.balanceOf(address(created)), 4 ether);
        assertEq(address(weth).balance, 4 ether);
    }

    function test_AddLiquidityETH_RefundsUnusedEth() public {
        _addEthPool(token0, 100 ether, 4 ether);
        vm.prank(trader);
        (, uint256 amountEth,) =
            router.addLiquidityETH{value: 9 ether}(address(token0), 50 ether, 50 ether, 2 ether, trader, deadline);
        assertEq(amountEth, 2 ether);
        assertEq(trader.balance, 998 ether);
        _assertRouterIsEmpty();
    }

    function test_RevertWhen_EthDepositWouldMissAMinimum() public {
        _addEthPool(token0, 100 ether, 4 ether);
        vm.startPrank(trader);
        vm.expectRevert(IFluidSwapV2Router.InsufficientBAmount.selector);
        router.addLiquidityETH{value: 9 ether}(address(token0), 50 ether, 0, 2 ether + 1, trader, deadline);
        vm.expectRevert(IFluidSwapV2Router.InsufficientAAmount.selector);
        router.addLiquidityETH{value: 2 ether}(address(token0), 90 ether, 50 ether + 1, 0, trader, deadline);
        vm.stopPrank();
    }

    // -------------------------------------------------------- remove liquidity

    function _signerDeposits() private returns (FluidSwapV2Pair ethPair) {
        _addPool(token0, token1, 100 ether, 400 ether);
        _addEthPool(token0, 100 ether, 4 ether);
        ethPair = _pairOf(address(token0), address(weth));
        vm.startPrank(lp);
        assertTrue(pair.transfer(signer, 20 ether));
        assertTrue(ethPair.transfer(signer, 2 ether));
        vm.stopPrank();
    }

    function test_RemoveLiquidity_ReturnsAmountsInTheCallersOrder() public {
        _signerDeposits();
        vm.startPrank(signer);
        pair.approve(address(router), 20 ether);
        // 10 of 200 LP tokens: 5% of 100 token0 and 400 token1.
        (uint256 amountA, uint256 amountB) =
            router.removeLiquidity(address(token0), address(token1), 10 ether, 5 ether, 20 ether, recipient, deadline);
        assertEq(amountA, 5 ether);
        assertEq(amountB, 20 ether);
        (amountA, amountB) =
            router.removeLiquidity(address(token1), address(token0), 10 ether, 20 ether, 5 ether, recipient, deadline);
        assertEq(amountA, 20 ether);
        assertEq(amountB, 5 ether);
        vm.stopPrank();
        assertEq(token0.balanceOf(recipient), 10 ether);
        assertEq(token1.balanceOf(recipient), 40 ether);
    }

    function test_RevertWhen_WithdrawalMissesAMinimum() public {
        _signerDeposits();
        vm.startPrank(signer);
        pair.approve(address(router), 20 ether);
        vm.expectRevert(IFluidSwapV2Router.InsufficientAAmount.selector);
        router.removeLiquidity(address(token0), address(token1), 10 ether, 5 ether + 1, 0, signer, deadline);
        vm.expectRevert(IFluidSwapV2Router.InsufficientBAmount.selector);
        router.removeLiquidity(address(token0), address(token1), 10 ether, 0, 20 ether + 1, signer, deadline);
        vm.stopPrank();
    }

    function test_RevertWhen_WithdrawingFromAPoolThatDoesNotExist() public {
        vm.expectRevert(IFluidSwapV2Router.PairNotFound.selector);
        router.removeLiquidity(address(token0), address(1), 1, 0, 0, lp, deadline);
    }

    function test_RemoveLiquidityETH_PaysTokensAndEth() public {
        FluidSwapV2Pair ethPair = _signerDeposits();
        vm.startPrank(signer);
        ethPair.approve(address(router), 2 ether);
        // 2 of 20 LP tokens: 10% of 100 tokens and 4 ETH.
        (uint256 amountToken, uint256 amountEth) =
            router.removeLiquidityETH(address(token0), 2 ether, 10 ether, 0.4 ether, recipient, deadline);
        vm.stopPrank();
        assertEq(amountToken, 10 ether);
        assertEq(amountEth, 0.4 ether);
        assertEq(token0.balanceOf(recipient), 10 ether);
        assertEq(recipient.balance, 0.4 ether);
        _assertRouterIsEmpty();
    }

    function test_RemoveLiquidityETH_ChecksBothMinimums() public {
        FluidSwapV2Pair ethPair = _signerDeposits();
        vm.startPrank(signer);
        ethPair.approve(address(router), 2 ether);
        vm.expectRevert(IFluidSwapV2Router.InsufficientAAmount.selector);
        router.removeLiquidityETH(address(token0), 2 ether, 10 ether + 1, 0, signer, deadline);
        vm.expectRevert(IFluidSwapV2Router.InsufficientBAmount.selector);
        router.removeLiquidityETH(address(token0), 2 ether, 0, 0.4 ether + 1, signer, deadline);
        vm.stopPrank();
    }

    // ----------------------------------------------------------------- permits

    function test_RemoveLiquidityWithPermit_NeedsNoApproval() public {
        _signerDeposits();
        (uint8 v, bytes32 r, bytes32 s) = _signPermit(pair, signerKey, 10 ether);
        vm.prank(signer);
        (uint256 amountA, uint256 amountB) = router.removeLiquidityWithPermit(
            address(token1), address(token0), 10 ether, 20 ether, 5 ether, recipient, deadline, false, v, r, s
        );
        assertEq(amountA, 20 ether);
        assertEq(amountB, 5 ether);
        assertEq(pair.allowance(signer, address(router)), 0);
    }

    function test_RemoveLiquidityWithPermit_CanApproveTheMaximum() public {
        _signerDeposits();
        (uint8 v, bytes32 r, bytes32 s) = _signPermit(pair, signerKey, type(uint256).max);
        vm.prank(signer);
        router.removeLiquidityWithPermit(
            address(token0), address(token1), 10 ether, 0, 0, recipient, deadline, true, v, r, s
        );
        assertEq(pair.allowance(signer, address(router)), type(uint256).max);
    }

    function test_RemoveLiquidityETHWithPermit_NeedsNoApproval() public {
        FluidSwapV2Pair ethPair = _signerDeposits();
        (uint8 v, bytes32 r, bytes32 s) = _signPermit(ethPair, signerKey, 2 ether);
        vm.prank(signer);
        (uint256 amountToken, uint256 amountEth) = router.removeLiquidityETHWithPermit(
            address(token0), 2 ether, 10 ether, 0.4 ether, recipient, deadline, false, v, r, s
        );
        assertEq(amountToken, 10 ether);
        assertEq(amountEth, 0.4 ether);
        assertEq(recipient.balance, 0.4 ether);
    }

    /// Permits are public once broadcast, so anyone can use one first. That must not block the withdrawal.
    function test_Permit_SubmittedFirstBySomeoneElseStillWorks() public {
        _signerDeposits();
        (uint8 v, bytes32 r, bytes32 s) = _signPermit(pair, signerKey, 10 ether);
        vm.prank(trader);
        pair.permit(signer, address(router), 10 ether, deadline, v, r, s);

        vm.prank(signer);
        router.removeLiquidityWithPermit(
            address(token0), address(token1), 10 ether, 5 ether, 20 ether, recipient, deadline, false, v, r, s
        );
        assertEq(token0.balanceOf(recipient), 5 ether);
    }

    function test_RevertWhen_PermitIsNotFromTheCaller() public {
        _signerDeposits();
        (uint8 v, bytes32 r, bytes32 s) = _signPermit(pair, signerKey, 10 ether);
        vm.prank(lp);
        vm.expectRevert(IFluidSwapV2Router.InvalidPermit.selector);
        router.removeLiquidityWithPermit(address(token0), address(token1), 10 ether, 0, 0, lp, deadline, false, v, r, s);
    }

    // ------------------------------------------------------------ shared rules

    function test_RevertWhen_EthIsSentWithoutACall() public {
        vm.prank(trader);
        (bool ok, bytes memory reason) = address(router).call{value: 1 ether}("");
        assertFalse(ok);
        assertEq(bytes4(reason), IFluidSwapV2Router.OnlyWETH.selector);
    }

    function test_RevertWhen_Late() public {
        vm.warp(deadline + 1);
        address a = address(token0);
        address b = address(token1);
        bytes32 z;
        bytes[8] memory calls = [
            abi.encodeCall(router.addLiquidity, (a, b, 1, 1, 0, 0, lp, deadline)),
            abi.encodeCall(router.addLiquidityETH, (a, 1, 0, 0, lp, deadline)),
            abi.encodeCall(router.removeLiquidity, (a, b, 1, 0, 0, lp, deadline)),
            abi.encodeCall(router.removeLiquidityETH, (a, 1, 0, 0, lp, deadline)),
            abi.encodeCall(router.removeLiquidityWithPermit, (a, b, 1, 0, 0, lp, deadline, false, 0, z, z)),
            abi.encodeCall(router.removeLiquidityETHWithPermit, (a, 1, 0, 0, lp, deadline, false, 0, z, z)),
            abi.encodeCall(router.removeLiquidityETHSupportingFeeOnTransferTokens, (a, 1, 0, 0, lp, deadline)),
            abi.encodeCall(
                router.removeLiquidityETHWithPermitSupportingFeeOnTransferTokens, (a, 1, 0, 0, lp, deadline, false, 0, z, z)
            )
        ];
        for (uint256 i; i < calls.length; ++i) {
            (bool ok, bytes memory reason) = address(router).call(calls[i]);
            assertFalse(ok);
            assertEq(bytes4(reason), IFluidSwapV2Router.Expired.selector);
        }
    }
}
