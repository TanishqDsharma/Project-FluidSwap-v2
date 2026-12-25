// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import "../src/PathRouter.sol";
import "forge-std/Test.sol";

contract Suite is Test {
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

    function testWorkflow() public {
        vm.startPrank(actor);
        address[] memory path = new address[](3);
        path[0] = address(first);
        path[1] = address(mid);
        path[2] = address(last);
        router.route(path, 1 ether, 0.9 ether, block.timestamp + 1 hours);
        assertGt(last.balanceOf(actor), 0.9 ether);
        vm.expectRevert();
        router.route(path, 1 ether, 2 ether, block.timestamp);
        vm.stopPrank();
    }

    function testFuzzTrade(uint64 n) public {
        vm.startPrank(actor);
        first.approve(address(p), type(uint256).max);
        p.trade(address(first) == p.a(), false, bound(n, 10, 10 ether), 1, actor, block.timestamp);
        assertGe(p.x() * p.y(), 1e40);
    }

    function invariantAccounting() public view {
        assertTrue(p.x() * p.y() >= 1e40 && q.x() * q.y() >= 1e40);
    }
}
