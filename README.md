# Gradient NFT Marketplace — contracts

A simple NFT marketplace where the NFTs are color gradients/patterns derived
from a random seed. Everything about the art lives on-chain.

## Contracts

| Contract | Description |
| --- | --- |
| `contracts/GradientNFT.sol` | ERC-721 (Enumerable) with free public mint. Each token gets a random seed at mint time; `tokenURI` builds the name, attributes and an inline SVG (gradients, blooms, stripes, dots, rings) from that seed, served as a base64 data URI. |
| `contracts/Marketplace.sol` | Fixed-price listings in ETH, escrow model: `list` moves the NFT into the marketplace, `buy` pays the seller and releases it to the buyer, `updatePrice`/`cancel` are seller-only. No fees, `ReentrancyGuard` on all ETH/token-moving paths. |

## Testing

```bash
pnpm hardhat build   # compiles contracts + regenerates TypeChain types (types/)
pnpm tsc --noEmit    # typecheck
pnpm hardhat test    # Solidity (forge-std) + TypeScript (mocha/ethers) tests
```

Solidity unit tests live next to the contracts (`*.t.sol`); the TypeScript
integration test in `test/Marketplace.ts` drives the full
mint → approve → list → update → buy → cancel flow.

## Running the local marketplace

```bash
# 1. start the node (chain 31337, http://127.0.0.1:8545)
pnpm hardhat node

# 2. deploy both contracts (first run; subsequent runs reuse the deployment)
pnpm hardhat ignition deploy ignition/modules/NftMarketplace.ts --network localhost

# 3. export addresses + ABIs to the frontend (writes ../nft-marketplace-frontend/lib/contracts.generated.ts)
pnpm hardhat run scripts/export-contracts.ts

# 4. seed a few listings so the market is not empty
pnpm hardhat run scripts/seed.ts --network localhost
```

After a redeploy (e.g. after `rm -rf ignition/deployments/chain-31337`), repeat
steps 2–4 so the frontend picks up the new addresses.

## Project layout

```
contracts/        Solidity sources and unit tests (*.t.sol)
test/             TypeScript integration tests
ignition/         Hardhat Ignition deployment modules and deployment records
scripts/          export-contracts.ts, seed.ts and other standalone scripts
```
