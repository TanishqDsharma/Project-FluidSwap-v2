// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Address.sol";
import "@openzeppelin/contracts/utils/math/Math.sol";
/// @notice Markets sort ERC-20 addresses before CREATE2 deployment. The factory routes exact-input paths through its own markets. A 30 basis point fee includes five basis points paid to the treasury. Cumulative prices use 18 decimal precision.
/// @notice Local demonstration asset. Anyone can mint, so never use it as live collateral.

contract DemoAsset is ERC20 {
    constructor() ERC20("Demo", "DEMO") {}
    /// @notice Create test balances in base units.

    function faucet(address to, uint256 n) external {
        _mint(to, n);
    }
}
/// @notice A constant product market. Address zero denotes native ETH, only as asset A.

contract Market is ERC20Permit, ReentrancyGuard {
    using SafeERC20 for IERC20;

    address public immutable a;
    address public immutable b;
    address public immutable treasury;
    uint256 public x;
    uint256 public y;
    uint256 public cumulative;
    uint256 public last;
    uint256 public constant FEE = 30;

    event Sync(uint256 reserveA, uint256 reserveB);

    constructor(address first, address second, address fees) ERC20("Market Share", "LP") ERC20Permit("Market Share") {
        require(first != second && second != address(0) && fees != address(0));
        a = first;
        b = second;
        treasury = fees;
        last = block.timestamp;
    }
    // Integrate the previous spot price before installing a new reserve pair.

    function _sync(uint256 u, uint256 v) private {
        require(u <= type(uint112).max && v <= type(uint112).max);
        if (x != 0) cumulative += y * 1e18 / x * (block.timestamp - last);
        last = block.timestamp;
        x = u;
        y = v;
        emit Sync(u, v);
    }

    function _pull(address asset, uint256 n) private {
        require(msg.value == (asset == address(0) ? n : 0));
        if (asset != address(0)) _take(asset, n);
    }

    function _take(address asset, uint256 n) private {
        IERC20 t = IERC20(asset);
        uint256 old = t.balanceOf(address(this));
        t.safeTransferFrom(msg.sender, address(this), n);
        require(t.balanceOf(address(this)) == old + n);
    }

    function _pay(address asset, address to, uint256 n) private {
        if (asset == address(0)) Address.sendValue(payable(to), n);
        else IERC20(asset).safeTransfer(to, n);
    }
    /// @notice Supply both sides at the reserve ratio. The first provider sets the initial price.

    function join(uint256 u, uint256 v, uint256 minimum) external payable nonReentrant returns (uint256 shares) {
        require(u > 0 && v > 0 && u <= type(uint112).max && v <= type(uint112).max);
        if (x == 0) {
            shares = Math.sqrt(u * v);
        } else {
            require(u * y == v * x);
            shares = u * totalSupply() / x;
        }
        require(shares >= minimum && shares > 0);
        _pull(a, u);
        _take(b, v);
        _mint(msg.sender, shares);
        _sync(x + u, y + v);
    }
    /// @notice Burn shares for a pro rata withdrawal rounded down in both assets.

    function leave(uint256 shares, uint256 minA, uint256 minB) external nonReentrant {
        uint256 u = shares * x / totalSupply();
        uint256 v = shares * y / totalSupply();
        require(u > 0 && v > 0 && u >= minA && v >= minB);
        _burn(msg.sender, shares);
        _sync(x - u, y - v);
        _pay(a, msg.sender, u);
        _pay(b, msg.sender, v);
    }
    /// @notice Quote net output for a gross input in base units.

    function quote(bool forward, uint256 n) public view returns (uint256) {
        (uint256 r, uint256 s) = forward ? (x, y) : (y, x);
        uint256 net = n * (10000 - FEE);
        return net * s / (r * 10000 + net);
    }
    /// @notice Set exactOut to request n output and cap input at limit. Otherwise limit is minimum output.

    function trade(bool forward, bool exactOut, uint256 n, uint256 limit, address to, uint256 expiry)
        external
        payable
        nonReentrant
        returns (uint256 spent, uint256 received)
    {
        require(block.timestamp <= expiry && n > 0 && to != address(0));
        (uint256 r, uint256 s) = forward ? (x, y) : (y, x);
        if (exactOut) {
            received = n;
            spent = Math.ceilDiv(r * n * 10000, (s - n) * (10000 - FEE));
            require(spent <= limit);
        } else {
            spent = n;
            received = quote(forward, n);
            require(received >= limit);
        }
        require(spent > 0 && received > 0 && received < s);
        address input = forward ? a : b;
        _pull(input, spent);
        uint256 cut = FEE == 30 ? spent * 5 / 10000 : 0;
        if (forward) _sync(r + spent - cut, s - received);
        else _sync(s - received, r + spent - cut);
        if (cut != 0) _pay(input, treasury, cut);
        _pay(forward ? b : a, to, received);
    }
}

contract PathRouter is ReentrancyGuard {
    using SafeERC20 for IERC20;

    mapping(address => mapping(address => Market)) public pair;
    address public immutable treasury = msg.sender;
    /// @notice Deploy one canonical pool regardless of argument order.

    function create(address a, address b) external returns (Market p) {
        require(a != address(0) && b != address(0) && address(pair[a][b]) == address(0));
        if (a > b) (a, b) = (b, a);
        p = new Market{salt: keccak256(abi.encode(a, b))}(a, b, treasury);
        pair[a][b] = p;
        pair[b][a] = p;
    }
    /// @notice Route across consecutive pairs and enforce the minimum on final settlement.

    function route(address[] calldata path, uint256 amount, uint256 minimum, uint256 expiry)
        external
        nonReentrant
        returns (uint256)
    {
        require(path.length >= 2);
        IERC20(path[0]).safeTransferFrom(msg.sender, address(this), amount);
        for (uint256 i = 1; i < path.length; i++) {
            address input = path[i - 1];
            Market p = pair[input][path[i]];
            require(address(p) != address(0));
            IERC20(input).forceApprove(address(p), amount);
            (, amount) = p.trade(input == p.a(), false, amount, 1, address(this), expiry);
        }
        require(amount >= minimum);
        IERC20(path[path.length - 1]).safeTransfer(msg.sender, amount);
        return amount;
    }
}
