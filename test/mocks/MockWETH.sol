// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {IWETH} from "../../src/interfaces/IWETH.sol";

/// @notice Minimal wrapped ETH for tests and local demos. Real networks already have a WETH contract.
contract MockWETH is IWETH, ERC20("Wrapped Ether", "WETH") {
    function deposit() public payable {
        _mint(msg.sender, msg.value);
    }

    function withdraw(uint256 amount) external {
        _burn(msg.sender, amount);
        Address.sendValue(payable(msg.sender), amount);
    }
}
