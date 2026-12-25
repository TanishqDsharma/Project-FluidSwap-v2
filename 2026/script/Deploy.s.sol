// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import "../src/PathRouter.sol";
import "forge-std/Script.sol";

contract Deploy is Script {
    function run() external {
        address actor = msg.sender;
        vm.startBroadcast(actor);
        DemoAsset first = new DemoAsset();
        DemoAsset mid = new DemoAsset();
        DemoAsset last = new DemoAsset();
        PathRouter router = new PathRouter();
        Market p = router.create(address(first), address(mid));
        Market q = router.create(address(mid), address(last));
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
        vm.stopBroadcast();
    }
}

contract LocalDemo is Script {
    function run() external {
        address actor = msg.sender;
        vm.startBroadcast(actor);
        DemoAsset first = new DemoAsset();
        DemoAsset mid = new DemoAsset();
        DemoAsset last = new DemoAsset();
        PathRouter router = new PathRouter();
        Market p = router.create(address(first), address(mid));
        Market q = router.create(address(mid), address(last));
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
        address[] memory path = new address[](3);
        path[0] = address(first);
        path[1] = address(mid);
        path[2] = address(last);
        router.route(path, 1 ether, 0.9 ether, block.timestamp + 1 hours);
        vm.stopBroadcast();
    }
}
