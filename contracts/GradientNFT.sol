// SPDX-License-Identifier: MIT
pragma solidity ^0.8.39;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {ERC721Enumerable} from "@openzeppelin/contracts/token/ERC721/extensions/ERC721Enumerable.sol";
import {Base64} from "@openzeppelin/contracts/utils/Base64.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

/// @title GradientNFT
/// @notice ERC-721 with fully on-chain generative gradient art.
///         Each token gets a random seed at mint time; the seed deterministically
///         derives an SVG gradient/pattern plus the token metadata, both served
///         on-chain through base64 data URIs.
contract GradientNFT is ERC721, ERC721Enumerable {
    using Strings for uint256;

    /// @dev Next token id to be minted. Starts at 1; token 0 is never used.
    uint256 private _nextTokenId = 1;

    /// @dev seed of each token, assigned once at mint and immutable afterwards.
    mapping(uint256 tokenId => uint256 seed) private _seeds;

    event Minted(uint256 indexed tokenId, address indexed to, uint256 seed);

    constructor() ERC721("Gradient Patterns", "GRAD") {}

    /// @notice Free public mint. The seed is derived from on-chain entropy, so
    ///         the artwork is random at mint time but deterministic forever after.
    function mint() external returns (uint256 tokenId) {
        tokenId = _nextTokenId++;
        uint256 seed = uint256(
            keccak256(abi.encodePacked(msg.sender, block.prevrandao, block.timestamp, tokenId))
        );
        _seeds[tokenId] = seed;

        _safeMint(msg.sender, tokenId);

        emit Minted(tokenId, msg.sender, seed);
    }

    /// @notice The generative seed of a token.
    function seedOf(uint256 tokenId) external view returns (uint256) {
        _requireOwned(tokenId);
        return _seeds[tokenId];
    }

    /// @notice On-chain metadata: a base64 JSON data URI embedding the generated SVG.
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);

        uint256 seed = _seeds[tokenId];
        Art memory art = _deriveArt(seed);

        string memory json = string.concat(
            '{"name":"',
            art.adjective,
            " ",
            art.patternName,
            " #",
            tokenId.toString(),
            '","description":"Fully on-chain generative gradient art. Every trait and pixel is derived from token seed ',
            seed.toString(),
            '.","image":"data:image/svg+xml;base64,',
            Base64.encode(bytes(_buildSvg(art))),
            '","attributes":[',
            _buildAttributes(art, seed),
            "]}"
        );

        return string.concat("data:application/json;base64,", Base64.encode(bytes(json)));
    }

    // --------------------------------------------------------------------
    // Seed -> art derivation
    // --------------------------------------------------------------------

    /// @dev All derived art parameters, kept in a struct to avoid stack too deep.
    struct Art {
        uint256 hueA; // base hue, 0..359
        uint256 hueB; // second hue, 0..359
        uint256 hueOff; // hueB - hueA before modulo
        uint256 angle; // gradient / pattern rotation, 0..359
        uint256 sat; // saturation, 60..100
        uint256 lightA; // lightness of end A, 35..65
        uint256 lightB; // lightness of end B (mirror of A)
        uint256 pattern; // 0 fade, 1 bloom, 2 stripes, 3 dots, 4 rings
        uint256 shapes; // number of overlay circles, 0..4
        string colorA;
        string colorB;
        string colorM;
        string colorC; // contrast color for strokes/dots
        string patternName;
        string paletteName;
        string adjective;
    }

    function _deriveArt(uint256 seed) private pure returns (Art memory a) {
        a.hueA = seed % 360;
        a.hueOff = 90 + (seed >> 9) % 156; // 90..245: analogous to complementary
        a.hueB = (a.hueA + a.hueOff) % 360;
        a.pattern = (seed >> 17) % 5;
        a.angle = (seed >> 20) % 360;
        a.sat = 60 + (seed >> 29) % 41; // 60..100
        a.lightA = 35 + (seed >> 35) % 30; // 35..65
        a.lightB = 100 - a.lightA;
        a.shapes = (seed >> 41) % 5;

        a.colorA = _hslToHex(a.hueA, a.sat, a.lightA);
        a.colorB = _hslToHex(a.hueB, a.sat, a.lightB);
        a.colorM = _hslToHex((a.hueA + a.hueOff / 2) % 360, (a.sat * 3) / 4, 50);
        a.colorC = _hslToHex(a.hueB, a.sat, a.lightA);

        a.patternName = _patternName(a.pattern);
        a.paletteName = a.hueOff < 150 ? "Analogous" : "Complementary";

        if (a.sat >= 90) {
            a.adjective = "Neon";
        } else if (a.lightA < 45) {
            a.adjective = "Deep";
        } else if (a.sat <= 70) {
            a.adjective = "Pastel";
        } else {
            a.adjective = "Vivid";
        }
    }

    function _patternName(uint256 pattern) private pure returns (string memory) {
        if (pattern == 0) return "Fade";
        if (pattern == 1) return "Bloom";
        if (pattern == 2) return "Stripes";
        if (pattern == 3) return "Dots";
        return "Rings";
    }

    // --------------------------------------------------------------------
    // SVG generation
    // --------------------------------------------------------------------

    function _buildSvg(Art memory a) private pure returns (string memory) {
        string memory svg = string.concat(
            "<svg xmlns='http://www.w3.org/2000/svg' width='400' height='400' viewBox='0 0 400 400'>",
            _buildDefs(a),
            "<rect width='400' height='400' fill='",
            a.colorA,
            "'/>",
            _buildBackground(),
            _buildPatternLayer(a),
            _buildOverlays(a),
            "</svg>"
        );
        return svg;
    }

    /// @dev Gradients used as the background layer.
    function _buildDefs(Art memory a) private pure returns (string memory) {
        if (a.pattern == 1) {
            // radial "bloom"
            return string.concat(
                "<defs><radialGradient id='g' cx='0.5' cy='0.5' r='0.8'>",
                "<stop offset='0' stop-color='",
                a.colorB,
                "'/><stop offset='1' stop-color='",
                a.colorA,
                "'/></radialGradient></defs>"
            );
        }
        return string.concat(
            "<defs><linearGradient id='g' gradientTransform='rotate(",
            a.angle.toString(),
            " 200 200)'>",
            "<stop offset='0' stop-color='",
            a.colorA,
            "'/><stop offset='0.5' stop-color='",
            a.colorM,
            "'/><stop offset='1' stop-color='",
            a.colorB,
            "'/></linearGradient></defs>"
        );
    }

    /// @dev The painted background rectangle.
    function _buildBackground() private pure returns (string memory) {
        return string.concat("<rect width='400' height='400' fill='url(#g)'/>");
    }

    /// @dev Foreground pattern, depends on the seed-selected type.
    function _buildPatternLayer(Art memory a) private pure returns (string memory) {
        if (a.pattern == 2) {
            // diagonal stripes
            return string.concat(
                "<pattern id='p' width='40' height='40' patternUnits='userSpaceOnUse'",
                " patternTransform='rotate(",
                a.angle.toString(),
                ")'>",
                "<rect width='20' height='40' fill='",
                a.colorC,
                "' fill-opacity='0.4'/></pattern>",
                "<rect width='400' height='400' fill='url(#p)'/>"
            );
        }
        if (a.pattern == 3) {
            // dot grid
            return string.concat(
                "<pattern id='p' width='46' height='46' patternUnits='userSpaceOnUse'",
                " patternTransform='rotate(",
                a.angle.toString(),
                ")'>",
                "<circle cx='11' cy='11' r='6' fill='",
                a.colorC,
                "' fill-opacity='0.7'/>",
                "<circle cx='34' cy='34' r='10' fill='",
                a.colorB,
                "' fill-opacity='0.4'/>",
                "</pattern><rect width='400' height='400' fill='url(#p)'/>"
            );
        }
        if (a.pattern == 4) {
            // concentric rings
            string memory rings = "";
            for (uint256 i = 0; i < 5; i++) {
                rings = string.concat(
                    rings,
                    "<circle cx='200' cy='200' r='",
                    (200 - i * 40).toString(),
                    "' fill='none' stroke='",
                    i % 2 == 0 ? a.colorC : a.colorB,
                    "' stroke-opacity='0.",
                    (75 - i * 10).toString(),
                    "' stroke-width='",
                    (14 - i * 2).toString(),
                    "'/>"
                );
            }
            return rings;
        }
        // patterns 0 and 1: the gradient background is the whole art
        return "";
    }

    /// @dev A few translucent overlay circles for depth, chained off the seed.
    function _buildOverlays(Art memory a) private pure returns (string memory) {
        if (a.shapes == 0) {
            return "";
        }
        string memory overlays = "";
        uint256 r = uint256(keccak256(abi.encodePacked("overlay")));
        for (uint256 i = 0; i < a.shapes; i++) {
            r = uint256(keccak256(abi.encodePacked(r)));
            overlays = string.concat(
                overlays,
                "<circle cx='",
                (r % 400).toString(),
                "' cy='",
                ((r >> 12) % 400).toString(),
                "' r='",
                (20 + (r >> 24) % 90).toString(),
                "' fill='#FFFFFF' fill-opacity='0.09'/>"
            );
        }
        return overlays;
    }

    // --------------------------------------------------------------------
    // Metadata helpers
    // --------------------------------------------------------------------

    function _buildAttributes(
        Art memory a,
        uint256 seed
    ) private pure returns (string memory) {
        return string.concat(
            '{"trait_type":"Pattern","value":"',
            a.patternName,
            '"},{"trait_type":"Palette","value":"',
            a.paletteName,
            '"},{"trait_type":"Hue","value":"',
            a.hueA.toString(),
            '"},{"trait_type":"Seed","value":"',
            seed.toString(),
            '"}'
        );
    }

    // --------------------------------------------------------------------
    // Color helpers
    // --------------------------------------------------------------------

    /// @dev Converts HSL (h 0..359, s/l 0..100) to an #RRGGBB string.
    function _hslToHex(uint256 h, uint256 s, uint256 l) private pure returns (string memory) {
        uint256 c = ((100 - _abs(2 * l, 100)) * s) / 100;
        uint256 hp = h / 60;
        uint256 rem = h % 60;
        uint256 x = hp % 2 == 0 ? (c * rem) / 60 : (c * (60 - rem)) / 60;
        uint256 m = l - c / 2;

        uint256 r;
        uint256 g;
        uint256 b;
        if (hp == 0) {
            (r, g, b) = (c, x, 0);
        } else if (hp == 1) {
            (r, g, b) = (x, c, 0);
        } else if (hp == 2) {
            (r, g, b) = (0, c, x);
        } else if (hp == 3) {
            (r, g, b) = (0, x, c);
        } else if (hp == 4) {
            (r, g, b) = (x, 0, c);
        } else {
            (r, g, b) = (c, 0, x);
        }

        return string.concat(
            "#",
            _toHex2(((r + m) * 255) / 100),
            _toHex2(((g + m) * 255) / 100),
            _toHex2(((b + m) * 255) / 100)
        );
    }

    function _abs(uint256 value, uint256 max) private pure returns (uint256) {
        if (value > max) {
            return value - max;
        }
        return max - value;
    }

    /// @dev Two uppercase hex digits for values 0..255.
    function _toHex2(uint256 value) private pure returns (string memory) {
        bytes memory digits = "0123456789ABCDEF";
        return string(abi.encodePacked(digits[value / 16], digits[value % 16]));
    }

    // --------------------------------------------------------------------
    // ERC-721 plumbing
    // --------------------------------------------------------------------

    function _update(
        address to,
        uint256 tokenId,
        address auth
    ) internal override(ERC721, ERC721Enumerable) returns (address) {
        return super._update(to, tokenId, auth);
    }

    function _increaseBalance(
        address account,
        uint128 value
    ) internal override(ERC721, ERC721Enumerable) {
        super._increaseBalance(account, value);
    }

    function supportsInterface(
        bytes4 interfaceId
    ) public view override(ERC721, ERC721Enumerable) returns (bool) {
        return super.supportsInterface(interfaceId);
    }
}
