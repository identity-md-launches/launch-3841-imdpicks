# IMDPicks (PICKS)

A fixed-supply ERC-20 for a custom token launch on Ethereum mainnet.

| | |
|---|---|
| Name | `IMDPicks` |
| Symbol | `PICKS` |
| Decimals | 18 |
| Total supply | 1,000,000,000 PICKS (`1000000000000000000000000000` minor units) |
| Solidity contract | `IMDPicks` (`src/IMDPicks.sol`) |
| Official Twitter | `@imdpicks` (on chain as `TWITTER()`) |
| Official website | `https://imdpicks.com` (on chain as `WEBSITE()`) |

## What the contract does

`IMDPicks` is OpenZeppelin's `ERC20` (v5.1.0) with one addition: its constructor mints the whole
supply, `TOTAL_SUPPLY`, to the deployer (`msg.sender`). That is the only mint the token ever
performs. There is no function that mints, burns, pauses, blocks, freezes or seizes, no owner, no
upgrade path and no fee or tax on transfer. Every `transfer` and `transferFrom` moves exactly the
amount it names, and a balance can be moved only by its holder or by a spender the holder approved.

The contract also exposes the project's two public references as string constants, `TWITTER` and
`WEBSITE`. They are informational, compiled into the bytecode, and cannot be changed.

## Allocation

The brief's split is an allocation of the supply at launch, not a charge on transfers:

| Share | Amount | Recipient |
|---|---|---|
| 10% swarm | 100,000,000 PICKS | The launch's `MerkleDistributor` (taken by the factory before it seeds the pool) |
| 80% liquidity | 800,000,000 PICKS | The PICKS/IMD Uniswap v4 pool, seeded single-sided by the factory |
| 10% creator | 100,000,000 PICKS | `0x612a9bB008e16ef2D24f41DAe9Fc661831d93367` |

The token does not carry out or enforce this split. The launch factory deploys the token, receives
the whole supply as the constructor's `msg.sender`, and pays all of it out according to the launch
manifest. `test_launchSplitArrivesWholeAndSumsToTheSupply` shows that each leg arrives whole and that
the three add up to the supply.

## Deployment parameters

The contract takes **no constructor arguments**. Everything it needs is a constant:

| Constant | Value |
|---|---|
| `TOTAL_SUPPLY` | `1_000_000_000 * 10 ** 18` |
| `name()` | `IMDPicks` |
| `symbol()` | `PICKS` |
| `decimals()` | `18` |
| `TWITTER` | `@imdpicks` |
| `WEBSITE` | `https://imdpicks.com` |

Launch values, fixed by the launch and recorded here for the manifest step (which writes
`launch.json`; this repository deliberately contains none):

| Setting | Value |
|---|---|
| Chain | Ethereum mainnet (chain id 1) |
| Launch kind | `custom_token`, with no application contracts |
| `token.contract` | `IMDPicks` |
| `token.constructorArgs` | none |
| `token.totalSupply` | `1000000000000000000000000000` |
| `token.decimals` | `18` |
| `pool.pairedCurrency` | IMD, `0xD34a99Bc0f67aE1bbd63C660e6d0b0dd03E263B7` (18 decimals) |
| `pool.fee` | `12500` (1.25%) |
| `pool.tickSpacing` | `60` |
| `pool.initialPrice` | `79228162514264337593543950336` (provenance only; the deployer derives the opening price) |
| `economics.poolBps` | `8000` |
| `economics.initialMarketCapWei` | `5074000000000000000000` (5,074 IMD for the whole supply) |
| `economics.remainderTo` | `0x612a9bB008e16ef2D24f41DAe9Fc661831d93367` |

The token needs no exemption for the factory, the pool manager or the distributor, because it
charges nothing on any transfer; that is why it takes none of `$factory`, `$poolManager` or
`$launchNumber`.

## After launch

Nothing has to be set. The contract has no owner, no setter and no configuration.

## Assumptions

- "10% swarm fee" in the brief is the launch's 10% swarm allocation of the supply, sent once to the
  `MerkleDistributor`. It is not a fee on transfers, and the token has no transfer fee of any rate.
- "10% sent to the creator wallet" is the remainder of the supply after the swarm and pool shares,
  forwarded by the factory to `economics.remainderTo`, the address the brief names for fees and
  payouts.
- The deployer is the launch factory. Deployed by any other account, the contract behaves the same:
  that account receives the whole supply.
- The Twitter handle and website are stored exactly as the brief wrote them.

## Operational responsibilities

- **Creator wallet.** Whoever holds the key of `0x612a…3367` controls 10% of the supply from the
  moment of launch. It is not vested or locked by this contract. Custody of that key is the
  requester's responsibility.
- **No recovery.** There is no admin. Tokens sent to the token's own address, or to any address
  nobody controls, are lost for good. The contract rejects plain ETH transfers.
- **Immutable metadata.** The name, symbol, Twitter handle and website cannot be changed after
  deployment. If the handle or domain later changes hands, the on-chain values still name the old
  ones; treat them as a record of launch, not as a live pointer.
- **Allowances.** `approve` overwrites the previous allowance, as in every standard ERC-20. A holder
  who lowers a non-zero allowance should set it to zero first, or accept that the spender may use
  the old amount before the change lands.
- **Liquidity and distribution.** The pool, its fee, its opening price and the swarm's claims are
  run by the launch contracts (factory, Uniswap v4 `PoolManager`, `MerkleDistributor`), not by this
  token. Their behaviour is outside this repository.
- **Deployment.** IMD's deployer launches the token through its factory once the work is accepted.
  Nothing here deploys, broadcasts or holds a key, and there is no deploy script to run.

## Security notes

- No external calls, no callbacks to recipients, no `delegatecall`, no `selfdestruct`, no assembly,
  no libraries to link. Reentrancy has no entry point.
- The supply cannot grow: `_mint` is internal and called only in the constructor.
- The supply cannot shrink: there is no `burn`, and OpenZeppelin's `ERC20` rejects transfers to the
  zero address.
- The tests passing is not a security audit. The contract is small and built on audited library
  code, but an independent review before release is still the launch's process.
- Slither and Mythril were not run here; they are not available on this machine.

## Build and test

```sh
forge build
forge test
forge fmt --check
```

`foundry.toml` pins `solc = "0.8.26"`, the `cancun` EVM, the optimizer at 200 runs and
`bytecode_hash = "none"`. The tests read no environment variables and pass in any order.

- `test/IMDPicks.t.sol`: metadata, the single mint, exact transfers and allowances, every revert
  path (insufficient balance, insufficient allowance, zero receiver, zero spender), the launch
  split, the absence of any mint, owner, pause, freeze or seize entry point, and a scan of the
  runtime code for `DELEGATECALL`, `CALLCODE` and `SELFDESTRUCT`. Includes fuzz tests.
- `test/IMDPicksInvariant.t.sol`: under random transfers, approvals and pulls between a closed set
  of holders, the supply stays fixed and the holders' balances always add up to it.

## Vendored dependencies

Committed as ordinary files under `lib/`, with no git submodules:

| Library | Version | Commit | What is included |
|---|---|---|---|
| forge-std | v1.9.7 | `77041d2ce690e692d6e03cc812b57d1ddaa4d505` | `src/`, licences |
| OpenZeppelin Contracts | v5.1.0 | `69c8def5f222ff96f2b5beff05dfba996368aa79` | `ERC20`, `IERC20`, `IERC20Metadata`, `Context`, `draft-IERC6093`, licence |

Only the token's bytecode depends on OpenZeppelin; forge-std is used by the tests alone.
