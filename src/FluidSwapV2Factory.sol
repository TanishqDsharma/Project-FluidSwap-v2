// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {FluidSwapV2Pair} from "./FluidSwapV2Pair.sol";
import {IFluidSwapV2Factory} from "./interfaces/IFluidSwapV2Factory.sol";
import {FluidSwapV2Library} from "./libraries/FluidSwapV2Library.sol";

/// @title FluidSwapV2Factory
/// @author Tanishq Sharma
/// @notice Deploys and tracks one pool per pair of tokens, so liquidity is not split between copies.
contract FluidSwapV2Factory is IFluidSwapV2Factory {
    /// @inheritdoc IFluidSwapV2Factory
    mapping(address tokenA => mapping(address tokenB => address pair)) public getPair;
    /// @inheritdoc IFluidSwapV2Factory
    address[] public allPairs;
    /// @inheritdoc IFluidSwapV2Factory
    address public feeTo;
    /// @inheritdoc IFluidSwapV2Factory
    address public feeToSetter;

    modifier onlyFeeToSetter() {
        if (msg.sender != feeToSetter) revert Forbidden();
        _;
    }

    constructor(address initialFeeToSetter) {
        feeToSetter = initialFeeToSetter;
    }

    /// @inheritdoc IFluidSwapV2Factory
    function createPair(address tokenA, address tokenB) external returns (address pair) {
        if (tokenA == tokenB) revert IdenticalAddresses();
        (address token0, address token1) = FluidSwapV2Library.sortTokens(tokenA, tokenB);
        // token0 is the lower address, so this covers both.
        if (token0 == address(0)) revert ZeroAddress();
        if (getPair[token0][token1] != address(0)) revert PairExists();

        // A salt makes this CREATE2: the address depends only on the factory, the tokens and the pool's code,
        // so the router can work it out without asking.
        bytes32 salt = keccak256(abi.encodePacked(token0, token1));
        pair = address(new FluidSwapV2Pair{salt: salt}());
        FluidSwapV2Pair(pair).initialize(token0, token1);

        getPair[token0][token1] = pair;
        getPair[token1][token0] = pair;
        allPairs.push(pair);

        emit PairCreated(token0, token1, pair, allPairs.length);
    }

    /// @inheritdoc IFluidSwapV2Factory
    function allPairsLength() external view returns (uint256) {
        return allPairs.length;
    }

    /// @inheritdoc IFluidSwapV2Factory
    function setFeeTo(address newFeeTo) external onlyFeeToSetter {
        feeTo = newFeeTo;
    }

    /// @inheritdoc IFluidSwapV2Factory
    function setFeeToSetter(address newFeeToSetter) external onlyFeeToSetter {
        feeToSetter = newFeeToSetter;
    }
}
