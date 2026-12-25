// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {FluidSwapV2Factory} from "../src/FluidSwapV2Factory.sol";
import {FluidSwapV2Router} from "../src/FluidSwapV2Router.sol";

/// @notice Deploys the factory and the router. Pools are then created by the first deposit.
/// @dev Reads two environment variables: `WETH`, the network's WETH contract, and `FEE_TO_SETTER`, the account
///      that may turn on the protocol fee.
contract Deploy is Script {
    /// @notice The router cannot be changed later, so a wrong WETH address would break its ETH functions for good.
    error NotAContract(address account);

    function run() external returns (FluidSwapV2Factory factory, FluidSwapV2Router router) {
        return deploy(vm.envAddress("WETH"), vm.envAddress("FEE_TO_SETTER"));
    }

    function deploy(address weth, address feeToSetter)
        public
        returns (FluidSwapV2Factory factory, FluidSwapV2Router router)
    {
        if (weth.code.length == 0) revert NotAContract(weth);
        vm.startBroadcast();
        factory = new FluidSwapV2Factory(feeToSetter);
        router = new FluidSwapV2Router(address(factory), weth);
        vm.stopBroadcast();
        console.log("Factory:", address(factory));
        console.log("Router: ", address(router));
    }
}
