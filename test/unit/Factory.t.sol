// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {FluidSwapV2Pair} from "../../src/FluidSwapV2Pair.sol";
import {IFluidSwapV2Factory} from "../../src/interfaces/IFluidSwapV2Factory.sol";
import {IFluidSwapV2Pair} from "../../src/interfaces/IFluidSwapV2Pair.sol";
import {FluidSwapV2Library} from "../../src/libraries/FluidSwapV2Library.sol";
import {MockERC20} from "../mocks/MockERC20.sol";
import {Base} from "../Base.t.sol";

contract FactoryTest is Base {
    MockERC20 internal low;
    MockERC20 internal high;

    function setUp() public override {
        super.setUp();
        (low, high) = _newTokens();
    }

    function test_CreatePair_RegistersThePoolInBothOrders() public {
        // Passing the higher address first checks that the factory sorts.
        address created = factory.createPair(address(high), address(low));

        assertEq(factory.getPair(address(low), address(high)), created);
        assertEq(factory.getPair(address(high), address(low)), created);
        assertEq(FluidSwapV2Pair(created).token0(), address(low));
        assertEq(FluidSwapV2Pair(created).token1(), address(high));
        assertEq(FluidSwapV2Pair(created).factory(), address(factory));
    }

    function test_CreatePair_ListsPoolsInOrder() public {
        assertEq(factory.allPairsLength(), 1);
        address created = factory.createPair(address(low), address(high));
        assertEq(factory.allPairsLength(), 2);
        assertEq(factory.allPairs(0), address(pair));
        assertEq(factory.allPairs(1), created);
    }

    function test_CreatePair_UsesThePredictedAddress() public {
        bytes32 codeHash = keccak256(type(FluidSwapV2Pair).creationCode);
        address predicted = FluidSwapV2Library.pairFor(address(factory), codeHash, address(high), address(low));

        vm.expectEmit(address(factory));
        emit IFluidSwapV2Factory.PairCreated(address(low), address(high), predicted, 2);
        assertEq(factory.createPair(address(low), address(high)), predicted);
    }

    function test_RevertWhen_TokensAreIdentical() public {
        vm.expectRevert(IFluidSwapV2Factory.IdenticalAddresses.selector);
        factory.createPair(address(low), address(low));
    }

    function test_RevertWhen_EitherTokenIsTheZeroAddress() public {
        vm.expectRevert(IFluidSwapV2Factory.ZeroAddress.selector);
        factory.createPair(address(0), address(low));
        vm.expectRevert(IFluidSwapV2Factory.ZeroAddress.selector);
        factory.createPair(address(low), address(0));
    }

    function test_RevertWhen_PairExistsInEitherOrder() public {
        vm.expectRevert(IFluidSwapV2Factory.PairExists.selector);
        factory.createPair(address(token0), address(token1));
        vm.expectRevert(IFluidSwapV2Factory.PairExists.selector);
        factory.createPair(address(token1), address(token0));
    }

    function test_ProtocolFee_IsOffByDefault() public view {
        assertEq(factory.feeTo(), address(0));
        assertEq(factory.feeToSetter(), admin);
    }

    function test_FeeToSetter_CanSetTheReceiverAndHandOver() public {
        vm.startPrank(admin);
        factory.setFeeTo(recipient);
        factory.setFeeToSetter(trader);
        vm.stopPrank();
        assertEq(factory.feeTo(), recipient);
        assertEq(factory.feeToSetter(), trader);

        vm.prank(admin);
        vm.expectRevert(IFluidSwapV2Factory.Forbidden.selector);
        factory.setFeeTo(admin);
    }

    function test_RevertWhen_AnyoneElseChangesTheFee() public {
        vm.startPrank(trader);
        vm.expectRevert(IFluidSwapV2Factory.Forbidden.selector);
        factory.setFeeTo(trader);
        vm.expectRevert(IFluidSwapV2Factory.Forbidden.selector);
        factory.setFeeToSetter(trader);
        vm.stopPrank();
    }

    function test_RevertWhen_AnyoneElseInitializesAPool() public {
        vm.expectRevert(IFluidSwapV2Pair.Forbidden.selector);
        pair.initialize(address(low), address(high));
    }
}
