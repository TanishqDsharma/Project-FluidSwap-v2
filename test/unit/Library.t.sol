// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {FluidSwapV2Library} from "../../src/libraries/FluidSwapV2Library.sol";

/// Library calls are inlined, so reverts need an external call to be caught.
contract LibraryHarness {
    function sortTokens(address a, address b) external pure returns (address, address) {
        return FluidSwapV2Library.sortTokens(a, b);
    }

    function pairFor(address factory, bytes32 codeHash, address a, address b) external pure returns (address) {
        return FluidSwapV2Library.pairFor(factory, codeHash, a, b);
    }

    function quote(uint256 amountA, uint256 reserveA, uint256 reserveB) external pure returns (uint256) {
        return FluidSwapV2Library.quote(amountA, reserveA, reserveB);
    }

    function getAmountOut(uint256 amountIn, uint256 reserveIn, uint256 reserveOut) external pure returns (uint256) {
        return FluidSwapV2Library.getAmountOut(amountIn, reserveIn, reserveOut);
    }

    function getAmountIn(uint256 amountOut, uint256 reserveIn, uint256 reserveOut) external pure returns (uint256) {
        return FluidSwapV2Library.getAmountIn(amountOut, reserveIn, reserveOut);
    }
}

contract LibraryTest is Test {
    LibraryHarness internal lib = new LibraryHarness();

    function test_SortTokens_PutsTheLowerAddressFirst() public view {
        (address low, address high) = lib.sortTokens(address(2), address(1));
        assertEq(low, address(1));
        assertEq(high, address(2));
        (low, high) = lib.sortTokens(address(1), address(2));
        assertEq(low, address(1));
        assertEq(high, address(2));
    }

    function test_PairFor_MatchesCreate2InEitherOrder() public view {
        address factory = address(0xFAC);
        bytes32 codeHash = keccak256("pair code");
        bytes32 salt = keccak256(abi.encodePacked(address(1), address(2)));
        address expected = vm.computeCreate2Address(salt, codeHash, factory);
        assertEq(lib.pairFor(factory, codeHash, address(1), address(2)), expected);
        assertEq(lib.pairFor(factory, codeHash, address(2), address(1)), expected);
    }

    function test_Quote_KeepsTheRatio() public view {
        assertEq(lib.quote(100, 2000, 4000), 200);
        assertEq(lib.quote(100, 4000, 2000), 50);
    }

    function test_GetAmountOut_TakesTheFeeAndRoundsDown() public view {
        // 100 * 997 * 4000 / (2000 * 1000 + 100 * 997) = 189.9
        assertEq(lib.getAmountOut(100, 2000, 4000), 189);
    }

    function test_GetAmountIn_AddsTheFeeAndRoundsUp() public view {
        // 50 * 2000 * 1000 / ((4000 - 50) * 997) = 25.4
        assertEq(lib.getAmountIn(50, 2000, 4000), 26);
    }

    function test_RevertWhen_AmountIsZero() public {
        vm.expectRevert(FluidSwapV2Library.InsufficientAmount.selector);
        lib.quote(0, 1, 1);
        vm.expectRevert(FluidSwapV2Library.InsufficientAmount.selector);
        lib.getAmountOut(0, 1, 1);
        vm.expectRevert(FluidSwapV2Library.InsufficientAmount.selector);
        lib.getAmountIn(0, 1, 1);
    }

    function test_RevertWhen_EitherReserveIsEmpty() public {
        uint256[2][2] memory reserves = [[uint256(0), 1000], [uint256(1000), 0]];
        for (uint256 i; i < 2; ++i) {
            vm.expectRevert(FluidSwapV2Library.InsufficientLiquidity.selector);
            lib.quote(1, reserves[i][0], reserves[i][1]);
            vm.expectRevert(FluidSwapV2Library.InsufficientLiquidity.selector);
            lib.getAmountOut(1, reserves[i][0], reserves[i][1]);
            vm.expectRevert(FluidSwapV2Library.InsufficientLiquidity.selector);
            lib.getAmountIn(1, reserves[i][0], reserves[i][1]);
        }
    }

    function test_RevertWhen_BuyingTheWholeReserve() public {
        vm.expectRevert(FluidSwapV2Library.InsufficientLiquidity.selector);
        lib.getAmountIn(1000, 1000, 1000);
    }
}
