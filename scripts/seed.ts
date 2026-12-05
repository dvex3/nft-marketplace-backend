/**
 * Seeds the local marketplace: mints gradients from several accounts and
 * lists them at a spread of prices. Run against the local node:
 *
 *   pnpm hardhat node
 *   pnpm hardhat ignition deploy ignition/modules/NftMarketplace.ts --network localhost
 *   pnpm hardhat run scripts/seed.ts --network localhost
 */
import fs from "node:fs";
import { network } from "hardhat";

const { ethers } = await network.create({ network: "localhost" });

// Read the addresses from the latest Ignition deployment record.
const deploymentsRoot = "ignition/deployments";
const chainDir = fs
  .readdirSync(deploymentsRoot)
  .filter((name) => name.startsWith("chain-"))
  .map((name) => ({ name, mtime: fs.statSync(`${deploymentsRoot}/${name}`).mtimeMs }))
  .sort((a, b) => b.mtime - a.mtime)[0];
if (!chainDir) throw new Error("no Ignition deployment found — deploy first");

const addresses = JSON.parse(
  fs.readFileSync(`${deploymentsRoot}/${chainDir.name}/deployed_addresses.json`, "utf8"),
) as Record<string, string>;

const nft = await ethers.getContractAt(
  "GradientNFT",
  addresses["NftMarketplaceModule#GradientNFT"],
);
const marketplace = await ethers.getContractAt(
  "Marketplace",
  addresses["NftMarketplaceModule#Marketplace"],
);

const signers = await ethers.getSigners();
const sellers = signers.slice(0, 5);

const prices = [
  "0.05", // 10
  "0.12", // 25
  "0.3", // 50
  "0.75", // 100
  "1.5", // 200
];

console.log(`Minting and listing ${prices.length} gradients…`);

for (const [i, seller] of sellers.entries()) {
  const tx = await nft.connect(seller).mint();
  const receipt = await tx.wait();
  if (receipt === null) throw new Error("mint receipt not found");

  // derive the minted token id from the ERC-721 Transfer event
  const tokenId = (() => {
    for (const log of receipt.logs) {
      try {
        const parsed = nft.interface.parseLog(log);
        if (parsed === null) continue;
        if (parsed.name === "Transfer" && parsed.args.from === "0x0000000000000000000000000000000000000000") {
          return parsed.args.tokenId;
        }
      } catch {
        // not our event
      }
    }
    throw new Error("mint Transfer event not found");
  })();

  const uri = await nft.connect(seller).tokenURI(tokenId);
  const name = (() => {
    try {
      const json = atob(uri.slice("data:application/json;base64,".length));
      return (JSON.parse(json) as { name: string }).name;
    } catch {
      return `Token #${tokenId}`;
    }
  })();
  console.log(`  seller ${i}: minted "${name}" (token ${tokenId})`);

  await (await nft.connect(seller).setApprovalForAll(await marketplace.getAddress(), true)).wait();
  await (
    await marketplace.connect(seller).list(tokenId, ethers.parseEther(prices[i]))
  ).wait();
  console.log(`  seller ${i}: listed for ${prices[i]} ETH`);
}

const listed = await marketplace.getListedTokenIds();
console.log(`\nDone. Active listings: ${listed.length}`);

// A final sanity read: decode one token's art from the chain.
const uri = await nft.tokenURI(1n);
const json = JSON.parse(atob(uri.slice("data:application/json;base64,".length))) as {
  name: string;
  image: string;
};
console.log(`Sample token: ${json.name}, image is ${json.image.length} byte data URI`);
