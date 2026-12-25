// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IFluidSwapV2Callee} from "../../src/interfaces/IFluidSwapV2Callee.sol";
import {IFluidSwapV2Pair} from "../../src/interfaces/IFluidSwapV2Pair.sol";

/// @notice Takes a flash loan and pays back the amounts it is told to.
contract FlashBorrower is IFluidSwapV2Callee {
    IFluidSwapV2Pair private immutable _pair;

    /// @dev What the borrower held during the loan.
    uint256 public held0;
    uint256 public held1;

    error UntrustedCall();

    constructor(IFluidSwapV2Pair pair_) {
        _pair = pair_;
    }

    function borrow(uint256 amount0, uint256 amount1, uint256 repay0, uint256 repay1) external {
        _pair.swap(amount0, amount1, address(this), abi.encode(repay0, repay1));
    }

    function fluidSwapV2Call(address sender, uint256 amount0, uint256 amount1, bytes calldata data) external {
        if (msg.sender != address(_pair) || sender != address(this)) revert UntrustedCall();
        IERC20 token0 = IERC20(_pair.token0());
        IERC20 token1 = IERC20(_pair.token1());
        held0 = token0.balanceOf(address(this));
        held1 = token1.balanceOf(address(this));
        require(held0 >= amount0 && held1 >= amount1, "loan not received");

        (uint256 repay0, uint256 repay1) = abi.decode(data, (uint256, uint256));
        if (repay0 > 0) token0.transfer(msg.sender, repay0);
        if (repay1 > 0) token1.transfer(msg.sender, repay1);
    }
}

/// @notice Tries to call the pool again from inside a flash loan, then repays honestly.
contract ReentrantBorrower is IFluidSwapV2Callee {
    bool public succeeded;
    bytes public result;

    function attack(IFluidSwapV2Pair pair, bytes calldata payload) external {
        pair.swap(1 ether, 0, address(this), payload);
    }

    function fluidSwapV2Call(address, uint256 amount0, uint256, bytes calldata payload) external {
        (succeeded, result) = msg.sender.call(payload);
        IERC20(IFluidSwapV2Pair(msg.sender).token0()).transfer(msg.sender, amount0 * 1000 / 997 + 1);
    }
}
