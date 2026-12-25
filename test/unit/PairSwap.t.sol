// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IFluidSwapV2Pair} from "../../src/interfaces/IFluidSwapV2Pair.sol";
import {FlashBorrower, ReentrantBorrower} from "../mocks/Borrowers.sol";
import {Base} from "../Base.t.sol";

contract PairSwapTest is Base {
    /// @dev Selling 1 token0 into 10 / 20 with a 0.3% fee: about 1.813 token1.
    uint256 internal constant OUT1 =
        (uint256(1 ether) * 997 * 20 ether) / (uint256(10 ether) * 1000 + uint256(1 ether) * 997);
    /// @dev Selling 1 token1 into the same pool: about 0.4748 token0.
    uint256 internal constant OUT0 =
        (uint256(1 ether) * 997 * 10 ether) / (uint256(20 ether) * 1000 + uint256(1 ether) * 997);

    function setUp() public override {
        super.setUp();
        _deposit(10 ether, 20 ether, lp);
    }

    // ------------------------------------------------------------------- swaps

    function test_Swap_Token0ForToken1() public {
        token0.mint(address(pair), 1 ether);
        vm.expectEmit(address(pair));
        emit IFluidSwapV2Pair.Sync(11 ether, uint112(20 ether - OUT1));
        vm.expectEmit(address(pair));
        emit IFluidSwapV2Pair.Swap(address(this), 1 ether, 0, 0, OUT1, recipient);
        pair.swap(0, OUT1, recipient, "");

        assertApproxEqAbs(OUT1, 1.813 ether, 0.001 ether);
        assertEq(token1.balanceOf(recipient), OUT1);
        (uint112 reserve0, uint112 reserve1,) = pair.getReserves();
        assertEq(reserve0, 11 ether);
        assertEq(reserve1, 20 ether - OUT1);
    }

    function test_Swap_Token1ForToken0() public {
        token1.mint(address(pair), 1 ether);
        vm.expectEmit(address(pair));
        emit IFluidSwapV2Pair.Swap(address(this), 0, 1 ether, OUT0, 0, recipient);
        pair.swap(OUT0, 0, recipient, "");
        assertApproxEqAbs(OUT0, 0.4748 ether, 0.0001 ether);
        assertEq(token0.balanceOf(recipient), OUT0);
    }

    function test_RevertWhen_AskingForOneUnitTooMuch() public {
        token0.mint(address(pair), 1 ether);
        vm.expectRevert(IFluidSwapV2Pair.KDecreased.selector);
        pair.swap(0, OUT1 + 1, recipient, "");

        pair.skim(address(this));
        token1.mint(address(pair), 1 ether);
        vm.expectRevert(IFluidSwapV2Pair.KDecreased.selector);
        pair.swap(OUT0 + 1, 0, recipient, "");
    }

    function test_RevertWhen_AskingForNothing() public {
        token0.mint(address(pair), 1 ether);
        vm.expectRevert(IFluidSwapV2Pair.InsufficientOutputAmount.selector);
        pair.swap(0, 0, recipient, "");
    }

    function test_RevertWhen_AskingForAWholeReserve() public {
        vm.expectRevert(IFluidSwapV2Pair.InsufficientLiquidity.selector);
        pair.swap(10 ether, 0, recipient, "");
        vm.expectRevert(IFluidSwapV2Pair.InsufficientLiquidity.selector);
        pair.swap(0, 20 ether, recipient, "");
    }

    function test_RevertWhen_NothingIsPaid() public {
        vm.expectRevert(IFluidSwapV2Pair.InsufficientInputAmount.selector);
        pair.swap(0, 1, recipient, "");
    }

    function test_RevertWhen_RecipientIsATokenOfThePool() public {
        token0.mint(address(pair), 1 ether);
        vm.expectRevert(IFluidSwapV2Pair.InvalidRecipient.selector);
        pair.swap(0, OUT1, address(token0), "");
        vm.expectRevert(IFluidSwapV2Pair.InvalidRecipient.selector);
        pair.swap(0, OUT1, address(token1), "");
    }

    // ------------------------------------------------------------- flash loans

    function test_FlashLoan_RepaidInTheSameToken() public {
        FlashBorrower borrower = new FlashBorrower(pair);
        // The fee is 0.3% of what is paid back: 5 / 0.997.
        uint256 repay = uint256(5 ether) * 1000 / 997 + 1;
        token0.mint(address(borrower), repay - 5 ether);

        borrower.borrow(5 ether, 0, repay, 0);
        assertEq(borrower.held0(), repay);
        assertEq(token0.balanceOf(address(borrower)), 0);
        assertEq(token0.balanceOf(address(pair)), 5 ether + repay);
    }

    function test_FlashLoan_RepaidInTheOtherToken() public {
        FlashBorrower borrower = new FlashBorrower(pair);
        token0.mint(address(borrower), 1 ether);
        borrower.borrow(0, OUT1, 1 ether, 0);
        assertEq(token1.balanceOf(address(borrower)), OUT1);
    }

    function test_FlashLoan_OfBothTokensAtOnce() public {
        FlashBorrower borrower = new FlashBorrower(pair);
        uint256 repay0 = uint256(9 ether) * 1000 / 997 + 1;
        uint256 repay1 = uint256(19 ether) * 1000 / 997 + 1;
        token0.mint(address(borrower), repay0 - 9 ether);
        token1.mint(address(borrower), repay1 - 19 ether);
        borrower.borrow(9 ether, 19 ether, repay0, repay1);
        (uint112 reserve0, uint112 reserve1,) = pair.getReserves();
        assertEq(reserve0, 1 ether + repay0);
        assertEq(reserve1, 1 ether + repay1);
    }

    function test_RevertWhen_FlashLoanFeeIsNotPaid() public {
        FlashBorrower borrower = new FlashBorrower(pair);
        vm.expectRevert(IFluidSwapV2Pair.KDecreased.selector);
        borrower.borrow(5 ether, 0, 5 ether, 0);
    }

    function test_RevertWhen_FlashLoanIsNotRepaid() public {
        FlashBorrower borrower = new FlashBorrower(pair);
        vm.expectRevert(IFluidSwapV2Pair.InsufficientInputAmount.selector);
        borrower.borrow(5 ether, 0, 0, 0);
    }

    function test_FlashLoan_CannotReenterThePool() public {
        ReentrantBorrower attacker = new ReentrantBorrower();
        token0.mint(address(attacker), 1 ether);
        bytes[5] memory payloads = [
            abi.encodeCall(IFluidSwapV2Pair.mint, (address(attacker))),
            abi.encodeCall(IFluidSwapV2Pair.burn, (address(attacker))),
            abi.encodeCall(IFluidSwapV2Pair.swap, (1, 0, address(attacker), "")),
            abi.encodeCall(IFluidSwapV2Pair.skim, (address(attacker))),
            abi.encodeCall(IFluidSwapV2Pair.sync, ())
        ];
        for (uint256 i; i < payloads.length; ++i) {
            attacker.attack(pair, payloads[i]);
            assertFalse(attacker.succeeded());
            assertEq(bytes4(attacker.result()), ReentrancyGuard.ReentrancyGuardReentrantCall.selector);
        }
    }

    // ------------------------------------------------------------ price oracle

    function test_Oracle_AveragesThePriceOverTime() public {
        uint256 start0 = pair.price0CumulativeLast();
        uint256 start1 = pair.price1CumulativeLast();

        // One hour at 2 token1 per token0, then three hours at 5.
        skip(1 hours);
        token1.mint(address(pair), 30 ether);
        pair.sync();
        skip(3 hours);
        pair.sync();

        uint256 average0 = (pair.price0CumulativeLast() - start0) / 4 hours;
        uint256 average1 = (pair.price1CumulativeLast() - start1) / 4 hours;
        // (1 * 2 + 3 * 5) / 4 = 4.25 and (1 * 0.5 + 3 * 0.2) / 4 = 0.275
        assertApproxEqRel((average0 * 1e18) >> 112, 4.25e18, 1e6);
        assertApproxEqRel((average1 * 1e18) >> 112, 0.275e18, 1e6);
    }

    function test_Oracle_IgnoresTradesInTheSameBlock() public {
        uint256 before = pair.price0CumulativeLast();
        token0.mint(address(pair), 1 ether);
        pair.swap(0, OUT1, recipient, "");
        assertEq(pair.price0CumulativeLast(), before);
    }

    function test_Oracle_SurvivesTheTimestampWrappingAround() public {
        vm.warp(2 ** 32 - 10);
        pair.sync();
        uint256 before = pair.price0CumulativeLast();
        vm.warp(2 ** 32 + 20);
        pair.sync();
        assertEq(pair.price0CumulativeLast() - before, (uint256(2) << 112) * 30);
        (,, uint32 updated) = pair.getReserves();
        assertEq(updated, 20);
    }

    // ------------------------------------------------------------ protocol fee

    function _tradeBackAndForth() private {
        for (uint256 i; i < 10; ++i) {
            (uint112 r0, uint112 r1,) = pair.getReserves();
            token0.mint(address(pair), 5 ether);
            pair.swap(0, (uint256(5 ether) * 997 * r1) / (uint256(r0) * 1000 + uint256(5 ether) * 997), trader, "");
            (r0, r1,) = pair.getReserves();
            token1.mint(address(pair), 5 ether);
            pair.swap((uint256(5 ether) * 997 * r0) / (uint256(r1) * 1000 + uint256(5 ether) * 997), 0, trader, "");
        }
    }

    function _rootK() private view returns (uint256) {
        (uint112 r0, uint112 r1,) = pair.getReserves();
        return Math.sqrt(uint256(r0) * r1);
    }

    function test_ProtocolFee_OffMeansProvidersKeepEverything() public {
        _tradeBackAndForth();
        uint256 supply = pair.totalSupply();
        _withdraw(lp, 1 ether, lp);
        assertEq(pair.totalSupply(), supply - 1 ether);
        assertEq(pair.kLast(), 0);
    }

    function test_ProtocolFee_IsOneSixthOfTheGrowth() public {
        vm.prank(admin);
        factory.setFeeTo(recipient);
        _deposit(10 ether, 20 ether, lp);
        uint256 rootBefore = _rootK();
        assertEq(pair.kLast(), uint256(20 ether) * 40 ether);

        _tradeBackAndForth();
        uint256 rootAfter = _rootK();
        assertGt(rootAfter, rootBefore);
        assertEq(pair.balanceOf(recipient), 0);

        // Collected on the next liquidity change, before that change counts.
        uint256 supply = pair.totalSupply();
        _withdraw(lp, 1 ether, lp);
        uint256 fee = pair.balanceOf(recipient);
        uint256 shareOfPool = fee * 1e18 / (supply + fee);
        uint256 growth = (rootAfter - rootBefore) * 1e18 / rootAfter;
        assertApproxEqRel(shareOfPool, growth / 6, 1e10);
        (uint112 r0, uint112 r1,) = pair.getReserves();
        assertEq(pair.kLast(), uint256(r0) * r1);
    }

    function test_ProtocolFee_IsCollectedOnDepositsToo() public {
        vm.prank(admin);
        factory.setFeeTo(recipient);
        _deposit(10 ether, 20 ether, lp);
        _tradeBackAndForth();
        _deposit(1 ether, 2 ether, lp);
        assertGt(pair.balanceOf(recipient), 0);
    }

    function test_ProtocolFee_IsZeroWithoutTrades() public {
        vm.prank(admin);
        factory.setFeeTo(recipient);
        _deposit(10 ether, 20 ether, lp);
        _deposit(10 ether, 20 ether, lp);
        assertEq(pair.balanceOf(recipient), 0);
    }

    function test_ProtocolFee_CanBeTurnedOffAgain() public {
        vm.prank(admin);
        factory.setFeeTo(recipient);
        _deposit(10 ether, 20 ether, lp);
        _tradeBackAndForth();
        vm.prank(admin);
        factory.setFeeTo(address(0));

        _withdraw(lp, 1 ether, lp);
        assertEq(pair.balanceOf(recipient), 0);
        assertEq(pair.kLast(), 0);
    }
}
