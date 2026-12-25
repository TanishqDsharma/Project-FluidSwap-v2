// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import {IERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Permit.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {IFluidSwapV2Callee} from "./interfaces/IFluidSwapV2Callee.sol";
import {IFluidSwapV2Factory} from "./interfaces/IFluidSwapV2Factory.sol";
import {IFluidSwapV2Pair} from "./interfaces/IFluidSwapV2Pair.sol";
import {FluidSwapV2Library} from "./libraries/FluidSwapV2Library.sol";

/// @title FluidSwapV2Pair
/// @author Tanishq Sharma
/// @notice A Uniswap V2 style pool of two ERC-20 tokens that is also its own LP token.
/// @dev The pool never asks how much it was sent. It stores its last known balances as reserves, and treats
///      anything above them as the caller's payment. That is what lets it work with any payment method.
contract FluidSwapV2Pair is IFluidSwapV2Pair, ERC20Permit, ReentrancyGuard {
    using SafeERC20 for IERC20;

    /// @inheritdoc IFluidSwapV2Pair
    uint256 public constant MINIMUM_LIQUIDITY = 1000;
    /// @dev Holder of the locked LP tokens. OpenZeppelin's ERC20 cannot mint to the zero address.
    address private constant LOCKED = 0x000000000000000000000000000000000000dEaD;

    /// @inheritdoc IFluidSwapV2Pair
    address public immutable factory;
    /// @inheritdoc IFluidSwapV2Pair
    address public token0;
    /// @inheritdoc IFluidSwapV2Pair
    address public token1;

    /// @dev Two uint112 and one uint32 share one storage slot, so a swap writes the reserves once.
    uint112 private _reserve0;
    uint112 private _reserve1;
    uint32 private _blockTimestampLast;

    /// @inheritdoc IFluidSwapV2Pair
    uint256 public price0CumulativeLast;
    /// @inheritdoc IFluidSwapV2Pair
    uint256 public price1CumulativeLast;
    /// @inheritdoc IFluidSwapV2Pair
    uint256 public kLast;

    /// @dev Takes no arguments so that every pool has the same creation code, and a predictable address.
    constructor() ERC20("FluidSwap V2", "FLUID-V2") ERC20Permit("FluidSwap V2") {
        factory = msg.sender;
    }

    /// @inheritdoc IFluidSwapV2Pair
    function initialize(address token0_, address token1_) external {
        if (msg.sender != factory) revert Forbidden();
        token0 = token0_;
        token1 = token1_;
    }

    // ------------------------------------------------------------------- views

    /// @inheritdoc IFluidSwapV2Pair
    function getReserves() public view returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast) {
        return (_reserve0, _reserve1, _blockTimestampLast);
    }

    /// @inheritdoc IERC20Permit
    function nonces(address owner) public view override(ERC20Permit, IERC20Permit) returns (uint256) {
        return super.nonces(owner);
    }

    // --------------------------------------------------------------- liquidity

    /// @inheritdoc IFluidSwapV2Pair
    function mint(address to) external nonReentrant returns (uint256 liquidity) {
        (uint112 reserve0, uint112 reserve1,) = getReserves();
        (uint256 balance0, uint256 balance1) = _balances();
        uint256 amount0 = balance0 - reserve0;
        uint256 amount1 = balance1 - reserve1;

        // The protocol fee is minted first, so the new depositor does not pay for growth from before.
        bool feeOn = _mintProtocolFee(reserve0, reserve1);
        uint256 supply = totalSupply();

        if (supply == 0) {
            // The geometric mean makes the value of an LP token independent of the first deposit's ratio.
            uint256 initialLiquidity = Math.sqrt(amount0 * amount1);
            if (initialLiquidity <= MINIMUM_LIQUIDITY) revert InsufficientLiquidityMinted();
            liquidity = initialLiquidity - MINIMUM_LIQUIDITY;
            _mint(LOCKED, MINIMUM_LIQUIDITY);
        } else {
            // The smaller side counts. Anything extra on the other side is a gift to the pool.
            liquidity = Math.min((amount0 * supply) / reserve0, (amount1 * supply) / reserve1);
            if (liquidity == 0) revert InsufficientLiquidityMinted();
        }

        _mint(to, liquidity);
        _update(balance0, balance1, reserve0, reserve1);
        if (feeOn) kLast = uint256(_reserve0) * _reserve1;

        emit Mint(msg.sender, amount0, amount1);
    }

    /// @inheritdoc IFluidSwapV2Pair
    function burn(address to) external nonReentrant returns (uint256 amount0, uint256 amount1) {
        (uint112 reserve0, uint112 reserve1,) = getReserves();
        (uint256 balance0, uint256 balance1) = _balances();
        uint256 liquidity = balanceOf(address(this));

        bool feeOn = _mintProtocolFee(reserve0, reserve1);
        uint256 supply = totalSupply();

        // An empty pool has no supply. Stop here instead of dividing by zero.
        if (liquidity == 0) revert InsufficientLiquidityBurned();
        amount0 = (liquidity * balance0) / supply;
        amount1 = (liquidity * balance1) / supply;
        if (amount0 == 0 || amount1 == 0) revert InsufficientLiquidityBurned();

        _burn(address(this), liquidity);
        IERC20(token0).safeTransfer(to, amount0);
        IERC20(token1).safeTransfer(to, amount1);

        (balance0, balance1) = _balances();
        _update(balance0, balance1, reserve0, reserve1);
        if (feeOn) kLast = uint256(_reserve0) * _reserve1;

        emit Burn(msg.sender, amount0, amount1, to);
    }

    // ------------------------------------------------------------------- swaps

    /// @inheritdoc IFluidSwapV2Pair
    function swap(uint256 amount0Out, uint256 amount1Out, address to, bytes calldata data) external nonReentrant {
        if (amount0Out == 0 && amount1Out == 0) revert InsufficientOutputAmount();
        (uint112 reserve0, uint112 reserve1,) = getReserves();
        if (amount0Out >= reserve0 || amount1Out >= reserve1) revert InsufficientLiquidity();

        _sendOutput(amount0Out, amount1Out, to, data);

        // Whatever the pool holds above "reserve minus output" is the payment.
        (uint256 balance0, uint256 balance1) = _balances();
        uint256 amount0In = _paid(balance0, reserve0 - amount0Out);
        uint256 amount1In = _paid(balance1, reserve1 - amount1Out);
        if (amount0In == 0 && amount1In == 0) revert InsufficientInputAmount();

        _checkK(balance0, balance1, amount0In, amount1In, uint256(reserve0) * reserve1);
        _update(balance0, balance1, reserve0, reserve1);

        emit Swap(msg.sender, amount0In, amount1In, amount0Out, amount1Out, to);
    }

    /// @inheritdoc IFluidSwapV2Pair
    function skim(address to) external nonReentrant {
        (uint256 balance0, uint256 balance1) = _balances();
        IERC20(token0).safeTransfer(to, balance0 - _reserve0);
        IERC20(token1).safeTransfer(to, balance1 - _reserve1);
    }

    /// @inheritdoc IFluidSwapV2Pair
    function sync() external nonReentrant {
        (uint256 balance0, uint256 balance1) = _balances();
        _update(balance0, balance1, _reserve0, _reserve1);
    }

    // ----------------------------------------------------------------- helpers

    /// @dev Sends the output before the payment is checked. If the payment is short, everything reverts.
    function _sendOutput(uint256 amount0Out, uint256 amount1Out, address to, bytes calldata data) private {
        address token0_ = token0;
        address token1_ = token1;
        if (to == token0_ || to == token1_) revert InvalidRecipient();

        if (amount0Out > 0) IERC20(token0_).safeTransfer(to, amount0Out);
        if (amount1Out > 0) IERC20(token1_).safeTransfer(to, amount1Out);
        if (data.length > 0) IFluidSwapV2Callee(to).fluidSwapV2Call(msg.sender, amount0Out, amount1Out, data);
    }

    function _paid(uint256 balance, uint256 expected) private pure returns (uint256) {
        return balance > expected ? balance - expected : 0;
    }

    /// @dev Checks that balance0 x balance1, with 0.3% of each payment left out, is at least the old k.
    ///      Balances are scaled by 1000 to avoid fractions.
    function _checkK(uint256 balance0, uint256 balance1, uint256 amount0In, uint256 amount1In, uint256 kBefore)
        private
        pure
    {
        uint256 scale = FluidSwapV2Library.FEE_DENOMINATOR;
        uint256 fee = scale - FluidSwapV2Library.FEE_NUMERATOR;
        uint256 adjusted0 = balance0 * scale - amount0In * fee;
        uint256 adjusted1 = balance1 * scale - amount1In * fee;
        if (adjusted0 * adjusted1 < kBefore * scale ** 2) revert KDecreased();
    }

    function _balances() private view returns (uint256 balance0, uint256 balance1) {
        balance0 = IERC20(token0).balanceOf(address(this));
        balance1 = IERC20(token1).balanceOf(address(this));
    }

    /// @dev Stores the new reserves. The first call in each block also adds the old price to the oracle,
    ///      weighted by how long it lasted.
    function _update(uint256 balance0, uint256 balance1, uint112 reserve0, uint112 reserve1) private {
        if (balance0 > type(uint112).max || balance1 > type(uint112).max) revert ReserveOverflow();

        uint32 timestamp = uint32(block.timestamp);
        // Both the uint32 clock and the price sums wrap around by design. Differences stay correct.
        unchecked {
            uint32 elapsed = timestamp - _blockTimestampLast;
            if (elapsed > 0 && reserve0 != 0 && reserve1 != 0) {
                price0CumulativeLast += ((uint256(reserve1) << 112) / reserve0) * elapsed;
                price1CumulativeLast += ((uint256(reserve0) << 112) / reserve1) * elapsed;
            }
        }

        _reserve0 = uint112(balance0);
        _reserve1 = uint112(balance1);
        _blockTimestampLast = timestamp;
        emit Sync(uint112(balance0), uint112(balance1));
    }

    /// @dev If the protocol fee is on, mints LP tokens worth one sixth of the growth in sqrt(k) since the last
    ///      liquidity change. With S = supply, a = sqrt(kLast) and b = sqrt(k), minting S(b - a) / (5b + a)
    ///      gives the protocol exactly (b - a) / 6b of the pool.
    function _mintProtocolFee(uint112 reserve0, uint112 reserve1) private returns (bool feeOn) {
        address feeTo = IFluidSwapV2Factory(factory).feeTo();
        uint256 kBefore = kLast;
        feeOn = feeTo != address(0);

        if (!feeOn) {
            if (kBefore != 0) kLast = 0;
        } else if (kBefore != 0) {
            uint256 rootNow = Math.sqrt(uint256(reserve0) * reserve1);
            uint256 rootBefore = Math.sqrt(kBefore);
            if (rootNow > rootBefore) {
                uint256 liquidity = (totalSupply() * (rootNow - rootBefore)) / (rootNow * 5 + rootBefore);
                if (liquidity > 0) _mint(feeTo, liquidity);
            }
        }
    }
}
