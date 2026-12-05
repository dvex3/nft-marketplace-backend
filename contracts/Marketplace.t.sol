// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.39;

import {GradientNFT} from "./GradientNFT.sol";
import {Marketplace} from "./Marketplace.sol";
import {IERC721Errors} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Test} from "forge-std/Test.sol";

contract MarketplaceTest is Test {
    GradientNFT nft;
    Marketplace market;

    address seller = makeAddr("seller");
    address buyer = makeAddr("buyer");
    address stranger = makeAddr("stranger");

    uint256 constant PRICE = 1 ether;
    uint256 constant TOKEN_1 = 1;
    uint256 constant TOKEN_2 = 2;
    uint256 constant TOKEN_3 = 3;

    function setUp() public {
        nft = new GradientNFT();
        market = new Marketplace(address(nft));

        vm.startPrank(seller);
        nft.mint();
        nft.mint();
        nft.mint();
        nft.setApprovalForAll(address(market), true);
        vm.stopPrank();

        vm.deal(buyer, 10 ether);
        vm.deal(seller, 1 ether);
    }

    // ------------------------------------------------------------------
    // list
    // ------------------------------------------------------------------

    function test_List_EscrowsTheTokenAndStoresTheListing() public {
        vm.expectEmit(true, true, true, true);
        emit Marketplace.Listed(TOKEN_1, seller, PRICE);

        vm.prank(seller);
        market.list(TOKEN_1, PRICE);

        assertEq(nft.ownerOf(TOKEN_1), address(market), "marketplace should escrow the token");
        Marketplace.Listing memory listing = market.getListing(TOKEN_1);
        assertEq(listing.seller, seller);
        assertEq(listing.price, PRICE);

        uint256[] memory listed = market.getListedTokenIds();
        assertEq(listed.length, 1);
        assertEq(listed[0], TOKEN_1);
    }

    function test_List_RevertsOnZeroPrice() public {
        vm.prank(seller);
        vm.expectRevert(Marketplace.ZeroPrice.selector);
        market.list(TOKEN_1, 0);
    }

    function test_List_RevertsWhenCallerIsNotTheOwner() public {
        vm.prank(buyer);
        vm.expectRevert(
            abi.encodeWithSelector(Marketplace.NotOwner.selector, TOKEN_1, buyer, seller)
        );
        market.list(TOKEN_1, PRICE);
    }

    function test_List_RevertsWithoutApproval() public {
        vm.prank(stranger);
        nft.mint(); // token 4, owned by stranger, not approved

        vm.prank(stranger);
        vm.expectRevert(
            abi.encodeWithSelector(
                IERC721Errors.ERC721InsufficientApproval.selector,
                address(market),
                4
            )
        );
        market.list(4, PRICE);
    }

    function test_List_RevertsWhenAlreadyListed() public {
        vm.startPrank(seller);
        market.list(TOKEN_1, PRICE);
        vm.expectRevert(abi.encodeWithSelector(Marketplace.AlreadyListed.selector, TOKEN_1));
        market.list(TOKEN_1, PRICE);
        vm.stopPrank();
    }

    // ------------------------------------------------------------------
    // updatePrice
    // ------------------------------------------------------------------

    function test_UpdatePrice_UpdatesAndEmits() public {
        vm.prank(seller);
        market.list(TOKEN_1, PRICE);

        vm.expectEmit(true, true, true, true);
        emit Marketplace.PriceUpdated(TOKEN_1, seller, PRICE, 2 ether);

        vm.prank(seller);
        market.updatePrice(TOKEN_1, 2 ether);

        assertEq(market.getListing(TOKEN_1).price, 2 ether);
    }

    function test_UpdatePrice_RevertsWhenNotListed() public {
        vm.prank(seller);
        vm.expectRevert(abi.encodeWithSelector(Marketplace.NotListed.selector, TOKEN_1));
        market.updatePrice(TOKEN_1, PRICE);
    }

    function test_UpdatePrice_RevertsWhenNotTheSeller() public {
        vm.prank(seller);
        market.list(TOKEN_1, PRICE);

        vm.prank(buyer);
        vm.expectRevert(
            abi.encodeWithSelector(Marketplace.NotSeller.selector, TOKEN_1, buyer)
        );
        market.updatePrice(TOKEN_1, PRICE);
    }

    // ------------------------------------------------------------------
    // cancel
    // ------------------------------------------------------------------

    function test_Cancel_ReturnsTheTokenAndClearsTheListing() public {
        vm.prank(seller);
        market.list(TOKEN_1, PRICE);

        vm.expectEmit(true, true, true, true);
        emit Marketplace.Cancelled(TOKEN_1, seller);

        vm.prank(seller);
        market.cancel(TOKEN_1);

        assertEq(nft.ownerOf(TOKEN_1), seller, "token should be returned to the seller");
        Marketplace.Listing memory listing = market.getListing(TOKEN_1);
        assertEq(listing.seller, address(0));
        assertEq(listing.price, 0);
        assertEq(market.getListedTokenIds().length, 0);
    }

    function test_Cancel_RevertsWhenNotTheSeller() public {
        vm.prank(seller);
        market.list(TOKEN_1, PRICE);

        vm.prank(buyer);
        vm.expectRevert(
            abi.encodeWithSelector(Marketplace.NotSeller.selector, TOKEN_1, buyer)
        );
        market.cancel(TOKEN_1);
    }

    function test_TokenCanBeRelistedAfterCancel() public {
        vm.startPrank(seller);
        market.list(TOKEN_1, PRICE);
        market.cancel(TOKEN_1);
        market.list(TOKEN_1, 2 ether);
        vm.stopPrank();

        assertEq(market.getListing(TOKEN_1).price, 2 ether);
        assertEq(nft.ownerOf(TOKEN_1), address(market));
    }

    // ------------------------------------------------------------------
    // buy
    // ------------------------------------------------------------------

    function test_Buy_TransfersTheTokenAndPaysTheSeller() public {
        vm.prank(seller);
        market.list(TOKEN_1, PRICE);

        vm.expectEmit(true, true, true, true);
        emit Marketplace.Purchased(TOKEN_1, seller, buyer, PRICE);

        vm.prank(buyer);
        market.buy{value: PRICE}(TOKEN_1);

        assertEq(nft.ownerOf(TOKEN_1), buyer, "buyer should own the token");
        assertEq(seller.balance, 1 ether + PRICE, "seller should receive the full price");
        assertEq(buyer.balance, 10 ether - PRICE, "buyer should pay exactly the price");

        Marketplace.Listing memory listing = market.getListing(TOKEN_1);
        assertEq(listing.seller, address(0), "listing should be cleared");
        assertEq(market.getListedTokenIds().length, 0);
    }

    function test_Buy_RefundsOverpayment() public {
        vm.prank(seller);
        market.list(TOKEN_1, PRICE);

        vm.prank(buyer);
        market.buy{value: 3 ether}(TOKEN_1);

        assertEq(buyer.balance, 10 ether - PRICE, "buyer should only pay the price");
        assertEq(seller.balance, 1 ether + PRICE);
    }

    function test_Buy_RevertsOnInsufficientPayment() public {
        vm.prank(seller);
        market.list(TOKEN_1, PRICE);

        vm.prank(buyer);
        vm.expectRevert(
            abi.encodeWithSelector(Marketplace.InsufficientPayment.selector, PRICE, 0.5 ether)
        );
        market.buy{value: 0.5 ether}(TOKEN_1);
    }

    function test_Buy_RevertsWhenNotListed() public {
        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(Marketplace.NotListed.selector, TOKEN_1));
        market.buy{value: PRICE}(TOKEN_1);
    }

    function test_Buy_RevertsAfterTheListingIsCancelled() public {
        vm.startPrank(seller);
        market.list(TOKEN_1, PRICE);
        market.cancel(TOKEN_1);
        vm.stopPrank();

        vm.prank(buyer);
        vm.expectRevert(abi.encodeWithSelector(Marketplace.NotListed.selector, TOKEN_1));
        market.buy{value: PRICE}(TOKEN_1);
    }

    // ------------------------------------------------------------------
    // enumeration
    // ------------------------------------------------------------------

    function test_ListedTokenIdsTrackSwapAndPopCorrectly() public {
        vm.startPrank(seller);
        market.list(TOKEN_1, PRICE);
        market.list(TOKEN_2, PRICE);
        market.list(TOKEN_3, PRICE);
        vm.stopPrank();

        // [1, 2, 3] — cancel the middle one: token 3 swaps into its slot
        vm.prank(seller);
        market.cancel(TOKEN_2);

        uint256[] memory listed = market.getListedTokenIds();
        assertEq(listed.length, 2);
        assertEq(listed[0], TOKEN_1);
        assertEq(listed[1], TOKEN_3);

        // buy token 1: the last element (3) swaps into slot 0
        vm.prank(buyer);
        market.buy{value: PRICE}(TOKEN_1);

        listed = market.getListedTokenIds();
        assertEq(listed.length, 1);
        assertEq(listed[0], TOKEN_3);

        // cancel the remaining listing
        vm.prank(seller);
        market.cancel(TOKEN_3);
        assertEq(market.getListedTokenIds().length, 0);
    }

    function test_ListingsByDifferentSellersAreIndependent() public {
        vm.prank(stranger);
        nft.mint(); // token 4
        vm.startPrank(stranger);
        nft.setApprovalForAll(address(market), true);
        market.list(4, 2 ether);
        vm.stopPrank();

        vm.prank(seller);
        market.list(TOKEN_1, PRICE);

        uint256[] memory listed = market.getListedTokenIds();
        assertEq(listed.length, 2);

        vm.prank(buyer);
        market.buy{value: PRICE}(TOKEN_1);

        listed = market.getListedTokenIds();
        assertEq(listed.length, 1);
        assertEq(listed[0], 4);
        assertEq(market.getListing(4).seller, stranger);
    }
}
