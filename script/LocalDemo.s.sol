// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {FluidSwapV2Factory} from "../src/FluidSwapV2Factory.sol";
import {FluidSwapV2Router} from "../src/FluidSwapV2Router.sol";
import {MockERC20} from "../test/mocks/MockERC20.sol";
import {MockWETH} from "../test/mocks/MockWETH.sol";

/// @notice Sets up two ETH pools with test tokens on a local chain and swaps one token for the other.
contract LocalDemo is Script {
    /// @notice The demo tokens can be minted by anyone, so they must never reach a real network.
    error LocalChainOnly();

    function run() external returns (FluidSwapV2Router router, MockERC20 tokenA, MockERC20 tokenB) {
        if (block.chainid != 31337) revert LocalChainOnly();

        vm.startBroadcast();
        (, address sender,) = vm.readCallers();
        MockWETH weth = new MockWETH();
        FluidSwapV2Factory factory = new FluidSwapV2Factory(sender);
        router = new FluidSwapV2Router(address(factory), address(weth));
        tokenA = new MockERC20("Demo Token A", "DTA", 18);
        tokenB = new MockERC20("Demo Token B", "DTB", 18);
        _createPool(sender, router, tokenA, 1000 ether);
        _createPool(sender, router, tokenB, 500 ether);

        tokenA.mint(sender, 100 ether);
        address[] memory path = new address[](3);
        (path[0], path[1], path[2]) = (address(tokenA), address(weth), address(tokenB));
        uint256[] memory amounts =
            router.swapExactTokensForTokens(100 ether, 1, path, sender, block.timestamp + 1 hours);
        vm.stopBroadcast();

        console.log("Factory:", address(factory));
        console.log("Router: ", address(router));
        console.log("Token A:", address(tokenA), "pool:", factory.getPair(address(tokenA), address(weth)));
        console.log("Token B:", address(tokenB), "pool:", factory.getPair(address(tokenB), address(weth)));
        console.log("Sold 100 A for this many B (18 decimals):", amounts[2]);
    }

    /// @dev Funds a pool with 10 ETH and `amount` tokens.
    function _createPool(address sender, FluidSwapV2Router router, MockERC20 token, uint256 amount) private {
        token.mint(sender, amount);
        token.approve(address(router), type(uint256).max);
        router.addLiquidityETH{value: 10 ether}(address(token), amount, 0, 0, sender, block.timestamp + 1 hours);
    }
}
