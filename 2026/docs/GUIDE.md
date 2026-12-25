# Path execution

Factory registration stores both token orderings. Each Market sorts its inputs through the factory. Approve the router for the first input, then pass a path of token addresses. Each adjacent pair must already have liquidity.

For gross input n the quote uses n * 9970 as the scaled effective input. Treasury receives floor(n * 5 / 10000). The remainder joins reserves. Each hop settles before the next. A failed final minimum rolls back every hop. The cumulative price advances only on reserve changes.

## Local walkthrough

Deploy.run initializes the contracts. LocalDemo.run also performs the interactions below. The broadcast sender owns the initial balances and roles. Amounts use base units unless scaled by ether.

~~~solidity

        DemoAsset first = new DemoAsset();
        DemoAsset mid = new DemoAsset();
        DemoAsset last = new DemoAsset();
        PathRouter router = new PathRouter();
        Market p = router.create(address(first), address(mid));
        Market q = router.create(address(mid), address(last));
        first.faucet(actor, 200 ether);
        mid.faucet(actor, 200 ether);
        last.faucet(actor, 100 ether);
        first.approve(address(p), 100 ether);
        mid.approve(address(p), 100 ether);
        mid.approve(address(q), 100 ether);
        last.approve(address(q), 100 ether);
        p.join(100 ether, 100 ether, 1);
        q.join(100 ether, 100 ether, 1);
        first.approve(address(router), 100 ether);
        address[] memory path = new address[](3);
        path[0] = address(first);
        path[1] = address(mid);
        path[2] = address(last);
        router.route(path, 1 ether, 0.9 ether, block.timestamp + 1 hours);

~~~

## Contract reference

### `faucet`

Create test balances in base units.

~~~solidity
function faucet(address to, uint256 n) external
~~~

### `join`

Supply both sides at the reserve ratio. The first provider sets the initial price.

~~~solidity
function join(uint256 u, uint256 v, uint256 minimum) external payable nonReentrant returns (uint256 shares)
~~~

### `leave`

Burn shares for a pro rata withdrawal rounded down in both assets.

~~~solidity
function leave(uint256 shares, uint256 minA, uint256 minB) external nonReentrant
~~~

### `quote`

Quote net output for a gross input in base units.

~~~solidity
function quote(bool forward, uint256 n) public view returns (uint256)
~~~

### `trade`

Set exactOut to request n output and cap input at limit. Otherwise limit is minimum output.

~~~solidity
function trade(bool forward, bool exactOut, uint256 n, uint256 limit, address to, uint256 expiry)
        external
        payable
        nonReentrant
        returns (uint256 spent, uint256 received)
~~~

### `create`

Deploy one canonical pool regardless of argument order.

~~~solidity
function create(address a, address b) external returns (Market p)
~~~

### `route`

Route across consecutive pairs and enforce the minimum on final settlement.

~~~solidity
function route(address[] calldata path, uint256 amount, uint256 minimum, uint256 expiry)
        external
        nonReentrant
        returns (uint256)
~~~

## Reproduce verification

Use `forge test --match-contract Boundaries -vvvv` for edge cases and `forge test --match-contract Suite` for the complete workflow, fuzz cases and invariants. Run `forge coverage` and inspect the row for `src/PathRouter.sol`. The combined total also includes dependency code. A passing invariant only checks the property written in the test over the generated calls.

Local verification used Forge 1.3.5 and Solidity 0.8.30 with the Cancun EVM and 200 optimizer runs. The configuration targets Solidity 0.8.39. Regenerate gas measurements with `forge snapshot` when changing the compiler.

## Continuous integration configuration

The following workflow is provided for review. It is inactive until installed at `.github/workflows/portfolio.yml` in the repository root.

~~~yaml
name: Portfolio checks
on: [push, pull_request]
permissions:
  contents: read
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          submodules: false
      - uses: foundry-rs/foundry-toolchain@v1
        with:
          version: v1.11.0
      - run: |
          if [ -d 2026 ]; then cd 2026; fi
          make deps check demo
          forge test --gas-report
          forge coverage
~~~
