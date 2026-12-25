// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {Test} from "forge-std/Test.sol";
import {FluidSwapV2Factory} from "../src/FluidSwapV2Factory.sol";
import {FluidSwapV2Pair} from "../src/FluidSwapV2Pair.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

/// @notice Shared setup: a factory and one empty pool. `token0` has the lower address, as in the pool.
abstract contract Base is Test {
    uint256 internal constant MIN_LIQUIDITY = 1000;
    address internal constant DEAD = 0x000000000000000000000000000000000000dEaD;

    FluidSwapV2Factory internal factory;
    MockERC20 internal token0;
    MockERC20 internal token1;
    FluidSwapV2Pair internal pair;

    address internal admin = makeAddr("admin");
    address internal lp = makeAddr("lp");
    address internal trader = makeAddr("trader");
    address internal recipient = makeAddr("recipient");

    function setUp() public virtual {
        vm.warp(1_700_000_000);
        factory = new FluidSwapV2Factory(admin);
        (token0, token1) = _newTokens();
        pair = FluidSwapV2Pair(factory.createPair(address(token0), address(token1)));
    }

    function _newTokens() internal returns (MockERC20 low, MockERC20 high) {
        low = new MockERC20("Token Low", "LOW", 18);
        high = new MockERC20("Token High", "HIGH", 18);
        if (address(low) > address(high)) (low, high) = (high, low);
    }

    /// @dev Sends new tokens straight to the pool and mints LP tokens to `to`.
    function _deposit(uint256 amount0, uint256 amount1, address to) internal returns (uint256 liquidity) {
        token0.mint(address(pair), amount0);
        token1.mint(address(pair), amount1);
        return pair.mint(to);
    }

    /// @dev Sends `amount` LP tokens from `from` to the pool and burns them.
    function _withdraw(address from, uint256 amount, address to) internal returns (uint256, uint256) {
        vm.prank(from);
        assertTrue(pair.transfer(address(pair), amount));
        return pair.burn(to);
    }
}
