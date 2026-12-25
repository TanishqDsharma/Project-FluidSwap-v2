# PathRouter

Markets sort ERC-20 addresses before CREATE2 deployment. The factory routes exact-input paths through its own markets. A 30 basis point fee includes five basis points paid to the treasury. Cumulative prices use 18 decimal precision.

**Unaudited educational build. Use a disposable Anvil chain only.**

## Run locally

Use Bash with Git, Make and Foundry. The CI target is Foundry 1.11.0 and solc 0.8.39. Run these commands from the directory containing this README.

```sh
make deps
make check
make demo
forge test --gas-report
forge coverage
```

Run `anvil` in a second terminal on its default port. Use `make local` to send the demonstration transactions from its first unlocked account. The demo creates a fresh deployment on each run. Never point it at a public endpoint.

## Architecture

```mermaid
flowchart LR
  User --> PathRouter
  PathRouter --> Accounting["Ordered pair reserves"]
  Accounting --> Result["Multi-hop output"]
```

With 100 units of each asset, one input buys about 0.987 units before the next hop. Each hop rounds output down. The cumulative price integrates the prior reserve ratio over elapsed seconds.

## Verification

The workflow test executes the scripted scenario and checks resulting balances or state transitions. The fuzz suite runs 1,000 cases. The invariant suite checks the following property after randomized calls.

```solidity
p.x()*p.y()>=1e40 && q.x()*q.y()>=1e40
```

See [the walkthrough](docs/GUIDE.md) for call order and the generated interface reference. [Review trust assumptions](SECURITY.md) before adapting any contract.
