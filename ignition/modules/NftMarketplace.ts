import { buildModule } from "@nomicfoundation/hardhat-ignition/modules";

export default buildModule("NftMarketplaceModule", (m) => {
  const nft = m.contract("GradientNFT");

  const marketplace = m.contract("Marketplace", [nft]);

  return { nft, marketplace };
});
