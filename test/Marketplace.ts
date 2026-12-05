import { expect } from "chai";
import { network } from "hardhat";

const { ethers, networkHelpers } = await network.create();

const PRICE = ethers.parseEther("1.0");
const TOKEN_ID = 1n;

const JSON_PREFIX = "data:application/json;base64,";
const SVG_PREFIX = "data:image/svg+xml;base64,";

async function deployMarketplaceFixture() {
  const [deployer, seller, buyer] = await ethers.getSigners();

  const nft = await ethers.deployContract("GradientNFT");
  const marketplace = await ethers.deployContract("Marketplace", [
    await nft.getAddress(),
  ]);

  // the seller mints one token and approves the marketplace
  await (await nft.connect(seller).mint()).wait();
  await (
    await nft.connect(seller).setApprovalForAll(await marketplace.getAddress(), true)
  ).wait();

  return { nft, marketplace, deployer, seller, buyer };
}

describe("GradientNFT + Marketplace", function () {
  it("mints free tokens with distinct, deterministic on-chain art", async function () {
    const { nft, seller, buyer } = await networkHelpers.loadFixture(
      deployMarketplaceFixture,
    );

    await (await nft.connect(buyer).mint()).wait();

    expect(await nft.totalSupply()).to.equal(2n);
    expect(await nft.ownerOf(TOKEN_ID)).to.equal(seller.address);
    expect(await nft.ownerOf(2n)).to.equal(buyer.address);

    const seed1 = await nft.seedOf(TOKEN_ID);
    const seed2 = await nft.seedOf(2n);
    expect(seed1).to.not.equal(0n);
    expect(seed1).to.not.equal(seed2);

    // the metadata decodes to valid JSON wrapping a well-formed SVG
    const uri: string = await nft.tokenURI(TOKEN_ID);
    expect(uri.startsWith(JSON_PREFIX)).to.be.true;

    const json = JSON.parse(
      Buffer.from(uri.slice(JSON_PREFIX.length), "base64").toString("utf8"),
    );
    expect(json.name).to.be.a("string").and.to.match(/#1$/);
    expect(json.description).to.be.a("string");
    expect(json.attributes).to.be.an("array").with.length.greaterThan(0);

    expect(json.image.startsWith(SVG_PREFIX)).to.be.true;
    const svg = Buffer.from(
      json.image.slice(SVG_PREFIX.length),
      "base64",
    ).toString("utf8");
    expect(svg.startsWith("<svg")).to.be.true;
    expect(svg).to.include("</svg>");
    expect(
      svg.includes("<linearGradient") || svg.includes("<radialGradient"),
      "svg should contain a gradient",
    ).to.be.true;

    // different tokens produce different art
    const uri2: string = await nft.tokenURI(2n);
    expect(uri2).to.not.equal(uri);
  });

  it("supports the full lifecycle: list, update, buy, cancel", async function () {
    const { nft, marketplace, seller, buyer } = await networkHelpers.loadFixture(
      deployMarketplaceFixture,
    );

    // list
    await expect(marketplace.connect(seller).list(TOKEN_ID, PRICE))
      .to.emit(marketplace, "Listed")
      .withArgs(TOKEN_ID, seller.address, PRICE);

    expect(await nft.ownerOf(TOKEN_ID)).to.equal(await marketplace.getAddress());

    const listing = await marketplace.getListing(TOKEN_ID);
    expect(listing.seller).to.equal(seller.address);
    expect(listing.price).to.equal(PRICE);
    expect(await marketplace.getListedTokenIds()).to.deep.equal([TOKEN_ID]);

    // update the price
    const newPrice = ethers.parseEther("2.0");
    await expect(marketplace.connect(seller).updatePrice(TOKEN_ID, newPrice))
      .to.emit(marketplace, "PriceUpdated")
      .withArgs(TOKEN_ID, seller.address, PRICE, newPrice);
    expect((await marketplace.getListing(TOKEN_ID)).price).to.equal(newPrice);

    // buy
    const buyTx = marketplace.connect(buyer).buy(TOKEN_ID, { value: newPrice });
    await expect(buyTx)
      .to.emit(marketplace, "Purchased")
      .withArgs(TOKEN_ID, seller.address, buyer.address, newPrice);
    await expect(buyTx).to.changeEtherBalances(
      ethers,
      [buyer, seller],
      [-newPrice, newPrice],
    );

    expect(await nft.ownerOf(TOKEN_ID)).to.equal(buyer.address);
    expect((await marketplace.getListing(TOKEN_ID)).seller).to.equal(
      "0x0000000000000000000000000000000000000000",
    );
    expect(await marketplace.getListedTokenIds()).to.deep.equal([]);
  });

  it("returns the escrowed token to the seller when cancelled", async function () {
    const { nft, marketplace, seller, buyer } = await networkHelpers.loadFixture(
      deployMarketplaceFixture,
    );

    await (await marketplace.connect(seller).list(TOKEN_ID, PRICE)).wait();

    await expect(marketplace.connect(seller).cancel(TOKEN_ID))
      .to.emit(marketplace, "Cancelled")
      .withArgs(TOKEN_ID, seller.address);

    expect(await nft.ownerOf(TOKEN_ID)).to.equal(seller.address);
    expect(await marketplace.getListedTokenIds()).to.deep.equal([]);

    // the buyer can no longer buy the cancelled listing
    await expect(
      marketplace.connect(buyer).buy(TOKEN_ID, { value: PRICE }),
    ).to.be.revertedWithCustomError(marketplace, "NotListed").withArgs(TOKEN_ID);
  });

  it("reverts on invalid marketplace actions", async function () {
    const { nft, marketplace, seller, buyer } = await networkHelpers.loadFixture(
      deployMarketplaceFixture,
    );

    // zero price
    await expect(
      marketplace.connect(seller).list(TOKEN_ID, 0n),
    ).to.be.revertedWithCustomError(marketplace, "ZeroPrice");

    // not the owner
    await expect(
      marketplace.connect(buyer).list(TOKEN_ID, PRICE),
    ).to.be.revertedWithCustomError(marketplace, "NotOwner");

    // owns the token but has not approved the marketplace
    await (await nft.connect(buyer).mint()).wait();
    await expect(
      marketplace.connect(buyer).list(2n, PRICE),
    ).to.be.revertedWithCustomError(nft, "ERC721InsufficientApproval");

    // insufficient payment on a valid listing
    await (
      await nft.connect(buyer).setApprovalForAll(await marketplace.getAddress(), true)
    ).wait();
    await (await marketplace.connect(buyer).list(2n, PRICE)).wait();
    await expect(
      marketplace.connect(seller).buy(2n, { value: 1n }),
    ).to.be.revertedWithCustomError(marketplace, "InsufficientPayment");
  });
});
