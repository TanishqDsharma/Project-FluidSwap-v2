# FluidSwap V2

A decentralized exchange for swapping any two ERC-20 tokens, built from scratch in
Solidity and modelled on Uniswap V2.

> **Not audited.** This is a learning project. Do not use it with real money.

The ETH-only version is [FluidSwap V1](https://github.com/TanishqDsharma/Project-FluidSwap).

## How it works

### The constant product formula

Each pool holds two tokens. Prices come from the pool's balances, with no order
book:

```
x * y = k        x and y = the pool's reserves of each token
```

A swap adds to one side and takes from the other so that `k` does not fall. Every
swap pays a 0.3% fee, which stays in the pool:

```
output = (input * 997 * outputReserve) / (inputReserve * 1000 + input * 997)
```

Example: in a pool with 10 ETH and 1000 tokens, selling 1 ETH buys about 90.66
tokens.

### Core and router

The code is split in two, like Uniswap V2:

- **Core** (factory and pools) holds the money. It is kept small, and only checks
  that `k` did not fall.
- **Router** is what users call. It adds price limits, deadlines, swaps through
  several pools, and ETH. It holds no funds and has no special rights, so it can be
  replaced without moving any liquidity.

A pool does not ask how much it was sent. It remembers its last balances as
*reserves*, and anything above them is the payment. So tokens and the call that uses
them must be in **one transaction**. Use the router unless you are writing a
contract that does this.

### Liquidity providers and LP tokens

Anyone can deposit both tokens at the pool's current ratio. They receive LP tokens,
which are shares of the pool:

```
minted    = totalSupply * deposited / reserve        (the smaller of the two tokens' results)
withdrawn = balance * burned / totalSupply           (for each token)
```

Example: a pool holds 1000 USDC and has 1000 shares. Depositing 200 USDC (and the
matching amount of the other token) grows it by 20%, so it mints 200 shares.

The first deposit sets the price and mints `sqrt(amount0 * amount1)`. Of that, 1000
units are locked forever, so the pool can never be fully emptied.

### Pool addresses

The factory sorts the two token addresses as numbers. The lower one is `token0`. It
then deploys the pool with `CREATE2`, which makes the address predictable:

```
address = last 20 bytes of keccak256(0xff, factory, salt, keccak256(creationCode))
salt    = keccak256(token0, token1)
```

*Creation code* is the code that runs once to deploy a contract: the constructor, plus
the runtime code it returns, plus any constructor arguments. FluidSwap pools have no
constructor arguments, so they all share the same creation code. The router uses
this to find a pool without calling the factory.

### Flash loans

`swap` sends the output first and checks the payment last. If you pass any `data`,
the pool calls `fluidSwapV2Call` on the receiver in between. So a contract can borrow
almost everything in a pool, use it, and pay it back plus the fee in one transaction.
If the payment is short, everything is undone.

Repaying in the same token costs `amount * 1000 / 997`, rounded up. In your callback,
check that `msg.sender` is a real pool and that `sender` is your own contract.
[`FlashBorrower`](test/mocks/Borrowers.sol) is a small example.

### Price oracle

The current price is easy to push around for one transaction, so never rely on it.
Instead, each pool adds up *price × seconds* in `price0CumulativeLast` and
`price1CumulativeLast`. Read it twice, and the average price in between is:

```
average = (later - earlier) / seconds passed        (divide by 2^112 for the decimal value)
```

Moving that average means holding a wrong price for a long time, which is
expensive. Longer periods are safer. Do the subtraction in an `unchecked` block,
because the sums are allowed to wrap around. They are updated by the first call in a
block that changes the reserves, so call `sync` first or add the time since the last
update yourself.

### Protocol fee

Off by default. If the `feeToSetter` account sets a fee receiver, the protocol gets
one sixth of the fees (0.05% of each trade) and liquidity providers keep the rest
(0.25%). It is paid in new LP tokens at the next deposit or withdrawal.

## Contracts

| Contract | Purpose |
|---|---|
| [`FluidSwapV2Factory`](src/FluidSwapV2Factory.sol) | Creates one pool per pair of tokens and keeps the registry |
| [`FluidSwapV2Pair`](src/FluidSwapV2Pair.sol) | One pool. Also its own LP token, with signature approvals (EIP-2612) |
| [`FluidSwapV2Router`](src/FluidSwapV2Router.sol) | Entry point for users |
| [`FluidSwapV2Library`](src/libraries/FluidSwapV2Library.sol) | The formulas and the pool address calculation |

### Router functions

| | You choose the amount sold | You choose the amount bought |
|---|---|---|
| Token to token | `swapExactTokensForTokens` | `swapTokensForExactTokens` |
| ETH to token | `swapExactETHForTokens` | `swapETHForExactTokens` |
| Token to ETH | `swapExactTokensForETH` | `swapTokensForExactETH` |

- Swaps take a `path`, such as `[A, WETH, B]`. Each step pays the 0.3% fee.
- `addLiquidity` and `removeLiquidity` have `ETH` versions. Withdrawals also have
  `WithPermit` versions, which need a signature instead of an approval transaction.
- Functions ending in `SupportingFeeOnTransferTokens` are for tokens that take a fee
  on every transfer. In the swaps, the minimum applies to what the receiver gets. In
  the withdrawals, the token minimum applies to what the pool sends, before the
  token's own fees.
- `getAmountsOut` and `getAmountsIn` return exactly what the matching swap would pay
  or charge.

The [interfaces](src/interfaces) document every function, event and error.

## Differences from Uniswap V2

- **Dust cannot block the first deposit.** On Uniswap V2, sending a tiny amount to a
  new pool and calling `sync` makes the router's first deposit fail or use a false
  price. Here the router ignores the reserves until someone holds LP tokens.
- **A used permit does not block a withdrawal.** Anyone can submit your permit before
  you do. The router then continues if the approval is there.
- **The router only moves what a call brought in**, never its whole balance.
- **No hard-coded code hash.** The router works it out when it is deployed, so it
  cannot be wrong after a compiler change.
- **Locked liquidity goes to `0x…dEaD`**, because OpenZeppelin tokens cannot be minted
  to the zero address.
- **Custom errors** instead of text messages.
- The callback is named `fluidSwapV2Call`.

## Known limits

- `getReserves` is the current price, which one trade can move. Use the price oracle
  above. During a flash loan it also still shows the reserves from before the loan.
- Tokens whose balances change by themselves (rebasing tokens) are a bad fit. Anyone
  can take the gains with `skim`, and losses fall on the liquidity providers.
- If a token can be paused or can block addresses, it can also stop trades and
  withdrawals in its pools. Other pools are not affected.
- Tokens sent straight to a pool by mistake can be taken by anyone. Tokens sent to the
  router are stuck.
- `feeToSetter` can turn the protocol fee on and off and hand over that right. It has
  no other power, and there is no other admin.

## Getting started

You need [Foundry](https://book.getfoundry.sh/getting-started/installation).

```bash
git clone --recurse-submodules https://github.com/TanishqDsharma/Project-FluidSwap-v2.git
cd Project-FluidSwap-v2
forge build
forge test
```

Other useful commands:

```bash
FOUNDRY_PROFILE=ci forge test       # more random inputs, as run in CI
forge coverage --ir-minimum         # test coverage
forge fmt                           # format the code
```

### Try it locally

`LocalDemo` creates two test tokens, funds an ETH pool for each and swaps one for the
other through both. The address is Anvil's first test account.

```bash
anvil
# in a second terminal
forge script script/LocalDemo.s.sol --rpc-url http://127.0.0.1:8545 --broadcast \
  --unlocked --sender 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266
```

`script/Deploy.s.sol` deploys only the factory and router. It reads the network's WETH
address from `WETH` and the fee admin from `FEE_TO_SETTER`.

## Tests

| Folder | What it checks |
|---|---|
| `test/unit` | Every function, limit, event and error, with exact amounts |
| `test/security` | Blocking and inflating pools, unusual tokens, and one test for each bug found in the first version |
| `test/fuzz` | Random pools and trades, with 18 and 6 decimal tokens: quotes match swaps, round trips never profit, and fees are exact |
| `test/invariant` | Random sequences of calls by several users, with the protocol fee off and on: LP tokens never lose value, no funds get stuck, and everyone can withdraw |
| `test/script` | The deploy and demo scripts |

## License

[MIT](LICENSE)
