// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {Deploy} from "../../script/Deploy.s.sol";
import {LocalDemo} from "../../script/LocalDemo.s.sol";
import {FluidSwapV2Factory} from "../../src/FluidSwapV2Factory.sol";
import {FluidSwapV2Router} from "../../src/FluidSwapV2Router.sol";
import {MockERC20} from "../mocks/MockERC20.sol";
import {MockWETH} from "../mocks/MockWETH.sol";

contract ScriptsTest is Test {
    function test_Deploy_ConnectsTheRouterToTheFactoryAndWeth() public {
        address weth = address(new MockWETH());
        address admin = makeAddr("admin");
        vm.setEnv("WETH", vm.toString(weth));
        vm.setEnv("FEE_TO_SETTER", vm.toString(admin));
        (FluidSwapV2Factory factory, FluidSwapV2Router router) = new Deploy().run();

        assertEq(router.factory(), address(factory));
        assertEq(router.WETH(), weth);
        assertEq(factory.feeToSetter(), admin);
        assertEq(factory.feeTo(), address(0));
    }

    function test_RevertWhen_WethIsNotAContract() public {
        Deploy script = new Deploy();
        vm.expectRevert(abi.encodeWithSelector(Deploy.NotAContract.selector, address(1234)));
        script.deploy(address(1234), address(this));
    }

    function test_LocalDemo_FundsTwoPoolsAndSwapsThroughBoth() public {
        (FluidSwapV2Router router, MockERC20 tokenA, MockERC20 tokenB) = new LocalDemo().run();
        FluidSwapV2Factory factory = FluidSwapV2Factory(router.factory());
        address poolA = factory.getPair(address(tokenA), router.WETH());
        address poolB = factory.getPair(address(tokenB), router.WETH());

        assertEq(factory.allPairsLength(), 2);
        // The demo sells 100 A for B, so WETH moves from pool A to pool B.
        assertEq(tokenA.balanceOf(poolA), 1100 ether);
        assertLt(tokenB.balanceOf(poolB), 500 ether);
        MockWETH weth = MockWETH(router.WETH());
        assertLt(weth.balanceOf(poolA), 10 ether);
        assertEq(weth.balanceOf(poolA) + weth.balanceOf(poolB), 20 ether);
    }

    function test_RevertWhen_LocalDemoRunsOnARealNetwork() public {
        LocalDemo demo = new LocalDemo();
        vm.chainId(1);
        vm.expectRevert(LocalDemo.LocalChainOnly.selector);
        demo.run();
    }
}
