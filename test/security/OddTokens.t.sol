// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {FluidSwapV2Pair} from "../../src/FluidSwapV2Pair.sol";
import {FalseReturnToken, NoReturnToken} from "../mocks/OddTokens.sol";
import {RouterBase} from "../RouterBase.t.sol";

contract OddTokensTest is RouterBase {
    /// Tokens like USDT do not return a value from `transfer`.
    function test_TokenWithoutReturnValue_WorksEverywhere() public {
        NoReturnToken odd = new NoReturnToken();
        odd.mint(lp, 100 ether);
        vm.startPrank(lp);
        odd.approve(address(router), type(uint256).max);
        (,, uint256 minted) = router.addLiquidity(address(odd), address(token0), 50 ether, 50 ether, 0, 0, lp, deadline);
        router.swapExactTokensForTokens(1 ether, 1, _path(address(odd), address(token0)), lp, deadline);
        router.swapExactTokensForTokens(1 ether, 1, _path(address(token0), address(odd)), lp, deadline);
        _pairOf(address(odd), address(token0)).approve(address(router), minted);
        router.removeLiquidity(address(odd), address(token0), minted, 0, 0, lp, deadline);
        vm.stopPrank();
        assertApproxEqAbs(odd.balanceOf(lp), 100 ether, 1e4);
    }

    /// Some tokens return false instead of reverting. That must never count as a payment.
    function test_RevertWhen_TokenReturnsFalse() public {
        FalseReturnToken bad = new FalseReturnToken();
        bytes memory failure = abi.encodeWithSelector(SafeERC20.SafeERC20FailedOperation.selector, address(bad));

        vm.prank(lp);
        vm.expectRevert(failure);
        router.addLiquidity(address(bad), address(token0), 1 ether, 1 ether, 0, 0, lp, deadline);

        // The token claims that the pool owns some, so LP tokens can be minted, but not paid out.
        FluidSwapV2Pair pool = FluidSwapV2Pair(factory.createPair(address(bad), address(token0)));
        token0.mint(address(pool), 1 ether);
        uint256 minted = pool.mint(lp);
        vm.prank(lp);
        assertTrue(pool.transfer(address(pool), minted));
        vm.expectRevert(failure);
        pool.burn(lp);
    }
}
