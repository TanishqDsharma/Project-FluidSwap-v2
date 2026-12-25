// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import "../src/PathRouter.sol";
import "forge-std/Test.sol";

contract Boundaries is Test {
    address actor = address(0xA11CE);
    DemoAsset first;
    DemoAsset mid;
    DemoAsset last;
    PathRouter router;
    Market p;
    Market q;

    function setUp() public {
        vm.deal(actor, 100 ether);
        vm.startPrank(actor);
        first = new DemoAsset();
        mid = new DemoAsset();
        last = new DemoAsset();
        router = new PathRouter();
        p = router.create(address(first), address(mid));
        q = router.create(address(mid), address(last));
        first.faucet(actor, 200 ether);
        mid.faucet(actor, 200 ether);
        last.faucet(actor, 100 ether);
        first.approve(address(p), 100 ether);
        mid.approve(address(p), 100 ether);
        mid.approve(address(q), 100 ether);
        last.approve(address(q), 100 ether);
        p.join(100 ether, 100 ether, 1);
        q.join(100 ether, 100 ether, 1);
        first.approve(address(router), 100 ether);
        vm.stopPrank();
    }

    function testMarketBoundaries() public {
        vm.startPrank(actor);
        DemoAsset asset = new DemoAsset();
        asset.faucet(actor, 1000 ether);
        Market market = new Market(address(0), address(asset), actor);
        asset.approve(address(market), type(uint256).max);
        vm.expectRevert();
        market.join(0, 1, 1);
        vm.expectRevert();
        market.join{value: 1 ether}(1 ether, 100 ether, 100 ether);
        market.join{value: 1 ether}(1 ether, 100 ether, 1);
        vm.expectRevert();
        market.join{value: 1 ether}(1 ether, 99 ether, 1);
        market.join{value: 1 ether}(1 ether, 100 ether, 1);
        vm.expectRevert();
        market.leave(1 ether, 10 ether, 0);
        vm.expectRevert();
        market.trade(true, false, 1, 1, actor, 0);
        vm.expectRevert();
        market.trade(false, true, 1 ether, 1, actor, block.timestamp);
        vm.expectRevert();
        market.trade(true, false, 1 ether, 200 ether, actor, block.timestamp);
        vm.expectRevert();
        market.trade(true, false, 1 ether, 1, actor, block.timestamp);
        market.trade(false, true, 0.1 ether, 20 ether, actor, block.timestamp);
        market.trade{value: 0.1 ether}(true, false, 0.1 ether, 1, actor, block.timestamp);
        market.leave(market.balanceOf(actor), 1, 1);
        assertEq(market.totalSupply(), 0);
    }

    function testInvalidRoute() public {
        vm.expectRevert();
        router.create(address(first), address(mid));
        vm.expectRevert();
        router.route(new address[](0), 1, 1, block.timestamp);
        address[] memory path = new address[](2);
        path[0] = address(first);
        path[1] = address(last);
        vm.prank(actor);
        vm.expectRevert();
        router.route(path, 1, 1, block.timestamp);
    }
}
