// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.39;

import {GradientNFT} from "./GradientNFT.sol";
import {IERC721Errors} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Test} from "forge-std/Test.sol";

contract GradientNFTTest is Test {
    GradientNFT nft;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    uint256 constant TOKEN_1 = 1;
    uint256 constant TOKEN_2 = 2;

    function setUp() public {
        nft = new GradientNFT();
    }

    // ------------------------------------------------------------------
    // minting
    // ------------------------------------------------------------------

    function test_Mint_AssignsSequentialIdsToTheCaller() public {
        vm.prank(alice);
        uint256 id1 = nft.mint();
        vm.prank(bob);
        uint256 id2 = nft.mint();

        assertEq(id1, TOKEN_1, "first mint should return token 1");
        assertEq(id2, TOKEN_2, "second mint should return token 2");
        assertEq(nft.ownerOf(TOKEN_1), alice);
        assertEq(nft.ownerOf(TOKEN_2), bob);
        assertEq(nft.totalSupply(), 2);
        assertEq(nft.balanceOf(alice), 1);
        assertEq(nft.balanceOf(bob), 1);
    }

    function test_Mint_EmitsMintedWithTheDerivedSeed() public {
        uint256 expectedSeed = uint256(
            keccak256(abi.encodePacked(alice, block.prevrandao, block.timestamp, TOKEN_1))
        );

        vm.prank(alice);
        vm.expectEmit(true, true, true, true);
        emit GradientNFT.Minted(TOKEN_1, alice, expectedSeed);
        nft.mint();
    }

    function test_Mint_SeedsAreDistinctAndNonZero() public {
        vm.startPrank(alice);
        for (uint256 i = 1; i <= 5; i++) {
            nft.mint();
        }
        vm.stopPrank();

        uint256[5] memory seeds;
        for (uint256 i = 1; i <= 5; i++) {
            seeds[i - 1] = nft.seedOf(i);
            assertTrue(seeds[i - 1] != 0, "seeds should never be zero");
        }
        for (uint256 i = 0; i < 5; i++) {
            for (uint256 j = i + 1; j < 5; j++) {
                assertTrue(seeds[i] != seeds[j], "seeds should be pairwise distinct");
            }
        }
    }

    function test_Mint_SeedDependsOnTheSender() public {
        vm.prank(alice);
        nft.mint(); // token 1
        vm.prank(bob);
        nft.mint(); // token 2

        assertTrue(
            nft.seedOf(TOKEN_1) != nft.seedOf(TOKEN_2),
            "different senders in the same block should get different seeds"
        );
    }

    // ------------------------------------------------------------------
    // seedOf
    // ------------------------------------------------------------------

    function test_SeedOf_ReturnsTheStoredSeed() public {
        vm.prank(alice);
        nft.mint();

        uint256 expectedSeed = uint256(
            keccak256(abi.encodePacked(alice, block.prevrandao, block.timestamp, TOKEN_1))
        );
        assertEq(nft.seedOf(TOKEN_1), expectedSeed);
    }

    function test_SeedOf_RevertsForUnmintedToken() public {
        vm.expectRevert(
            abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 99)
        );
        nft.seedOf(99);
    }

    // ------------------------------------------------------------------
    // tokenURI
    // ------------------------------------------------------------------

    function test_TokenURI_IsABase64JsonDataUri() public {
        vm.prank(alice);
        nft.mint();

        bytes memory uri = bytes(nft.tokenURI(TOKEN_1));
        bytes memory prefix = bytes("data:application/json;base64,");
        assertGt(uri.length, prefix.length, "uri should be longer than its prefix");
        for (uint256 i = 0; i < prefix.length; i++) {
            assertEq(uint8(uri[i]), uint8(prefix[i]), "uri prefix mismatch");
        }
    }

    function test_TokenURI_IsDeterministic() public {
        vm.prank(alice);
        nft.mint();

        assertEq(
            keccak256(bytes(nft.tokenURI(TOKEN_1))),
            keccak256(bytes(nft.tokenURI(TOKEN_1))),
            "tokenURI should be stable across reads"
        );
    }

    function test_TokenURI_DiffersBetweenTokens() public {
        vm.startPrank(alice);
        nft.mint();
        nft.mint();
        vm.stopPrank();

        assertTrue(
            keccak256(bytes(nft.tokenURI(TOKEN_1))) != keccak256(bytes(nft.tokenURI(TOKEN_2))),
            "different seeds should produce different art"
        );
    }

    function test_TokenURI_RevertsForUnmintedToken() public {
        vm.expectRevert(
            abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, 99)
        );
        nft.tokenURI(99);
    }

    // ------------------------------------------------------------------
    // ERC-721 plumbing
    // ------------------------------------------------------------------

    function test_SupportsErc721AndEnumerableInterfaces() public view {
        // ERC-165 interface ids
        assertTrue(nft.supportsInterface(0x80ac58cd), "ERC-721");
        assertTrue(nft.supportsInterface(0x780e9d63), "ERC-721 Enumerable");
        assertTrue(nft.supportsInterface(0x5b5e139f), "ERC-721 Metadata");
    }

    function test_TokenOfOwnerByIndex_EnumeratesOwnedTokens() public {
        vm.startPrank(alice);
        nft.mint();
        nft.mint();
        vm.stopPrank();
        vm.prank(bob);
        nft.mint();

        assertEq(nft.tokenOfOwnerByIndex(alice, 0), TOKEN_1);
        assertEq(nft.tokenOfOwnerByIndex(alice, 1), TOKEN_2);
        assertEq(nft.tokenOfOwnerByIndex(bob, 0), 3);
    }
}
