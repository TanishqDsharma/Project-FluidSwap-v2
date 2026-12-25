// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {FluidSwapV2Pair} from "../src/FluidSwapV2Pair.sol";
import {FluidSwapV2Router} from "../src/FluidSwapV2Router.sol";
import {MockERC20} from "./mocks/MockERC20.sol";
import {MockWETH} from "./mocks/MockWETH.sol";
import {Base} from "./Base.t.sol";

/// @notice Adds a router, WETH and funded users.
abstract contract RouterBase is Base {
    MockWETH internal weth;
    FluidSwapV2Router internal router;
    uint256 internal deadline;

    function setUp() public virtual override {
        super.setUp();
        deadline = block.timestamp;
        weth = new MockWETH();
        router = new FluidSwapV2Router(address(factory), address(weth));
        _fund(lp);
        _fund(trader);
    }

    /// @dev Gives `who` 1000 of each token and 1000 ETH, and approves the router.
    function _fund(address who) private {
        vm.deal(who, 1000 ether);
        _give(token0, who);
        _give(token1, who);
    }

    function _give(MockERC20 token, address who) internal {
        token.mint(who, 1000 ether);
        vm.prank(who);
        token.approve(address(router), type(uint256).max);
    }

    /// @dev `lp` deposits through the router, in the order given.
    function _addPool(MockERC20 a, MockERC20 b, uint256 amountA, uint256 amountB) internal returns (uint256 minted) {
        vm.prank(lp);
        (,, minted) = router.addLiquidity(address(a), address(b), amountA, amountB, 0, 0, lp, deadline);
    }

    function _addEthPool(MockERC20 token, uint256 amountToken, uint256 amountEth) internal returns (uint256 minted) {
        vm.prank(lp);
        (,, minted) = router.addLiquidityETH{value: amountEth}(address(token), amountToken, 0, 0, lp, deadline);
    }

    function _pairOf(address a, address b) internal view returns (FluidSwapV2Pair) {
        return FluidSwapV2Pair(factory.getPair(a, b));
    }

    function _path(address a, address b) internal pure returns (address[] memory path) {
        path = new address[](2);
        (path[0], path[1]) = (a, b);
    }

    function _path(address a, address b, address c) internal pure returns (address[] memory path) {
        path = new address[](3);
        (path[0], path[1], path[2]) = (a, b, c);
    }

    /// @dev Signs an LP token permit for the router.
    function _signPermit(FluidSwapV2Pair pool, uint256 key, uint256 value)
        internal
        view
        returns (uint8 v, bytes32 r, bytes32 s)
    {
        bytes32 typeHash =
            keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)");
        address owner = vm.addr(key);
        bytes32 structHash =
            keccak256(abi.encode(typeHash, owner, address(router), value, pool.nonces(owner), deadline));
        return vm.sign(key, keccak256(abi.encodePacked("\x19\x01", pool.DOMAIN_SEPARATOR(), structHash)));
    }

    /// @dev Nothing may ever stay behind in the router.
    function _assertRouterIsEmpty() internal view {
        assertEq(address(router).balance, 0);
        assertEq(weth.balanceOf(address(router)), 0);
        assertEq(token0.balanceOf(address(router)), 0);
        assertEq(token1.balanceOf(address(router)), 0);
    }
}
