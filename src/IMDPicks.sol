// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/// @title IMDPicks (PICKS)
/// @notice A fixed-supply ERC-20. The whole supply of 1,000,000,000 PICKS (18 decimals) is minted
/// once, in the constructor, to the deployer. Nothing can mint more afterwards.
/// @dev The token has no owner, no fee or tax on transfer, no pause, no blocklist, no burn hook and
/// no upgrade path: every transfer moves exactly the amount it names, and only a holder (or a
/// spender the holder approved) can move a balance.
///
/// The deployer is the launch factory. It distributes the supply it receives: 10% to the swarm's
/// MerkleDistributor, 80% into the PICKS/IMD liquidity pool and 10% to the creator wallet. That
/// split is carried out by the factory from the launch manifest; this contract does not encode or
/// enforce it, and it holds no tokens itself.
contract IMDPicks is ERC20 {
    /// @notice The entire supply, in minor units: 1,000,000,000 tokens with 18 decimals.
    uint256 public constant TOTAL_SUPPLY = 1_000_000_000 * 10 ** 18;

    /// @notice The project's official Twitter (X) handle. Informational and immutable.
    string public constant TWITTER = "@imdpicks";

    /// @notice The project's official website. Informational and immutable.
    string public constant WEBSITE = "https://imdpicks.com";

    /// @notice Mints `TOTAL_SUPPLY` to the deployer. This is the only mint the token ever performs.
    constructor() ERC20("IMDPicks", "PICKS") {
        _mint(msg.sender, TOTAL_SUPPLY);
    }
}
