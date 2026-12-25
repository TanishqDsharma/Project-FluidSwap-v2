# Local walkthrough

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

## Interface notes

@notice Markets sort ERC-20 addresses before CREATE2 deployment. The factory routes exact-input paths through its own markets. A 30 basis point fee includes five basis points paid to the treasury. Cumulative prices use 18 decimal precision.
@notice Local demonstration asset. Anyone can mint, so never use it as live collateral.
contract DemoAsset is ERC20 {
@notice Create test balances in base units.

- function faucet(address to, uint256 n) external {
@notice A constant product market. Address zero denotes native ETH, only as asset A.
contract Market is ERC20Permit, ReentrancyGuard {

- function _sync(uint256 u, uint256 v) private {

- function _pull(address asset, uint256 n) private {

- function _take(address asset, uint256 n) private {

- function _pay(address asset, address to, uint256 n) private {
@notice Supply both sides at the reserve ratio. The first provider sets the initial price.

- function join(uint256 u, uint256 v, uint256 minimum) external payable nonReentrant returns (uint256 shares) {
@notice Burn shares for a pro rata withdrawal rounded down in both assets.

- function leave(uint256 shares, uint256 minA, uint256 minB) external nonReentrant {
@notice Quote net output for a gross input in base units.

- function quote(bool forward, uint256 n) public view returns (uint256) {
@notice Set exactOut to request n output and cap input at limit. Otherwise limit is minimum output.

- function trade(bool forward, bool exactOut, uint256 n, uint256 limit, address to, uint256 expiry)
contract PathRouter is ReentrancyGuard {
@notice Deploy one canonical pool regardless of argument order.

- function create(address a, address b) external returns (Market p) {
@notice Route across consecutive pairs and enforce the minimum on final settlement.

- function route(address[] calldata path, uint256 amount, uint256 minimum, uint256 expiry)

## Reproduce measurements

Run forge snapshot to refresh .gas-snapshot. Compare numbers only with the same compiler, optimizer and test inputs. Use forge test -vvvv for per-call event and balance traces.
