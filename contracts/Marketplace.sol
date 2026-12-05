// SPDX-License-Identifier: MIT
pragma solidity ^0.8.39;

import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title Marketplace
/// @notice Simple fixed-price marketplace for a single ERC-721 collection, paid in ETH.
///         Listings escrow the NFT inside the marketplace: when a token is listed the
///         marketplace holds it, `buy` releases it to the buyer and forwards the full
///         price to the seller, and `cancel` returns it to the seller. No fees.
contract Marketplace is ReentrancyGuard {
    /// @notice The NFT collection this marketplace trades.
    IERC721 public immutable nft;

    struct Listing {
        address seller;
        uint256 price;
    }

    /// @dev tokenId => listing. A listing is active iff `seller != address(0)`.
    mapping(uint256 tokenId => Listing) private _listings;

    /// @dev Enumeration of the active listings (unordered).
    uint256[] private _listedTokenIds;
    mapping(uint256 tokenId => uint256 index) private _listedIndex;

    event Listed(uint256 indexed tokenId, address indexed seller, uint256 price);
    event PriceUpdated(
        uint256 indexed tokenId,
        address indexed seller,
        uint256 oldPrice,
        uint256 newPrice
    );
    event Cancelled(uint256 indexed tokenId, address indexed seller);
    event Purchased(
        uint256 indexed tokenId,
        address indexed seller,
        address indexed buyer,
        uint256 price
    );

    error ZeroPrice();
    error AlreadyListed(uint256 tokenId);
    error NotListed(uint256 tokenId);
    error NotSeller(uint256 tokenId, address caller);
    error NotOwner(uint256 tokenId, address caller, address owner);
    error InsufficientPayment(uint256 required, uint256 provided);
    error EthTransferFailed(address to);

    constructor(address nft_) {
        nft = IERC721(nft_);
    }

    // --------------------------------------------------------------------
    // Actions
    // --------------------------------------------------------------------

    /// @notice List a token for sale at a fixed price. The NFT is escrowed in the
    ///         marketplace until it is bought or the listing is cancelled.
    ///         The caller must own the token and have approved the marketplace
    ///         (setApprovalForAll).
    function list(uint256 tokenId, uint256 price) external {
        if (price == 0) revert ZeroPrice();
        if (_listings[tokenId].seller != address(0)) revert AlreadyListed(tokenId);

        address owner = nft.ownerOf(tokenId);
        if (owner != msg.sender) revert NotOwner(tokenId, msg.sender, owner);

        // Escrow the NFT. transferFrom is safe from reentrancy: it performs no
        // callbacks on plain ERC-721 and no ETH is moved here.
        nft.transferFrom(msg.sender, address(this), tokenId);

        _listings[tokenId] = Listing({seller: msg.sender, price: price});
        _add(tokenId);

        emit Listed(tokenId, msg.sender, price);
    }

    /// @notice Change the price of your active listing.
    function updatePrice(uint256 tokenId, uint256 newPrice) external {
        _requireSeller(tokenId);
        if (newPrice == 0) revert ZeroPrice();

        uint256 oldPrice = _listings[tokenId].price;
        _listings[tokenId].price = newPrice;

        emit PriceUpdated(tokenId, msg.sender, oldPrice, newPrice);
    }

    /// @notice Cancel your listing; the escrowed NFT is returned to you.
    function cancel(uint256 tokenId) external nonReentrant {
        _requireSeller(tokenId);

        delete _listings[tokenId];
        _remove(tokenId);

        nft.transferFrom(address(this), msg.sender, tokenId);

        emit Cancelled(tokenId, msg.sender);
    }

    /// @notice Buy a listed token. Overpayment is refunded to the buyer.
    function buy(uint256 tokenId) external payable nonReentrant {
        Listing memory listing = _listings[tokenId];
        if (listing.seller == address(0)) revert NotListed(tokenId);
        if (msg.value < listing.price) revert InsufficientPayment(listing.price, msg.value);

        delete _listings[tokenId];
        _remove(tokenId);

        emit Purchased(tokenId, listing.seller, msg.sender, listing.price);

        nft.transferFrom(address(this), msg.sender, tokenId);

        _sendEth(listing.seller, listing.price);
        uint256 refund = msg.value - listing.price;
        if (refund > 0) {
            _sendEth(msg.sender, refund);
        }
    }

    // --------------------------------------------------------------------
    // Views
    // --------------------------------------------------------------------

    /// @notice The listing of a token (seller == 0 when it is not listed).
    function getListing(uint256 tokenId) external view returns (Listing memory) {
        return _listings[tokenId];
    }

    /// @notice All currently listed token ids (unordered).
    function getListedTokenIds() external view returns (uint256[] memory) {
        return _listedTokenIds;
    }

    // --------------------------------------------------------------------
    // Internals
    // --------------------------------------------------------------------

    function _requireSeller(uint256 tokenId) private view {
        address seller = _listings[tokenId].seller;
        if (seller == address(0)) revert NotListed(tokenId);
        if (seller != msg.sender) revert NotSeller(tokenId, msg.sender);
    }

    function _add(uint256 tokenId) private {
        _listedIndex[tokenId] = _listedTokenIds.length;
        _listedTokenIds.push(tokenId);
    }

    /// @dev Swap-and-pop removal, keeps the array compact.
    function _remove(uint256 tokenId) private {
        uint256 index = _listedIndex[tokenId];
        uint256 lastIndex = _listedTokenIds.length - 1;
        uint256 lastTokenId = _listedTokenIds[lastIndex];

        if (tokenId != lastTokenId) {
            _listedTokenIds[index] = lastTokenId;
            _listedIndex[lastTokenId] = index;
        }
        _listedTokenIds.pop();
        delete _listedIndex[tokenId];
    }

    function _sendEth(address to, uint256 amount) private {
        (bool ok, ) = to.call{value: amount}("");
        if (!ok) revert EthTransferFailed(to);
    }
}
