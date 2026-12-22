// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {CommonBase} from "forge-std/Base.sol";
import {StdUtils} from "forge-std/StdUtils.sol";
import {IMDPicks} from "../src/IMDPicks.sol";

/// @notice Drives the token with random transfers, approvals and pulls between a closed set of
/// holders. Every call is bounded to what the holder can actually do, so none of them reverts.
contract IMDPicksHandler is CommonBase, StdUtils {
    uint256 internal constant ACTORS = 6;

    IMDPicks internal immutable token;
    address[] internal actors;

    constructor(IMDPicks token_) {
        token = token_;
        for (uint256 i = 0; i < ACTORS; i++) {
            actors.push(address(uint160(uint256(keccak256(abi.encode("IMDPicks actor", i))))));
        }
    }

    function actorCount() external view returns (uint256) {
        return actors.length;
    }

    function actorAt(uint256 index) external view returns (address) {
        return actors[index];
    }

    function transfer(uint256 fromSeed, uint256 toSeed, uint256 amount) external {
        address from = _actor(fromSeed);
        address to = _actor(toSeed);
        amount = bound(amount, 0, token.balanceOf(from));
        vm.prank(from);
        token.transfer(to, amount);
    }

    function approve(uint256 ownerSeed, uint256 spenderSeed, uint256 amount) external {
        vm.prank(_actor(ownerSeed));
        token.approve(_actor(spenderSeed), amount);
    }

    function transferFrom(uint256 ownerSeed, uint256 spenderSeed, uint256 toSeed, uint256 amount) external {
        address owner = _actor(ownerSeed);
        address spender = _actor(spenderSeed);
        uint256 balance = token.balanceOf(owner);
        uint256 allowed = token.allowance(owner, spender);
        amount = bound(amount, 0, balance < allowed ? balance : allowed);
        vm.prank(spender);
        token.transferFrom(owner, _actor(toSeed), amount);
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }
}

/// @notice Whatever holders do, the supply stays exactly what the constructor minted and the
/// balances of the holders add up to it: no transfer creates, destroys or skims a token.
contract IMDPicksInvariantTest is Test {
    uint256 internal constant SUPPLY = 1_000_000_000 ether;

    IMDPicks internal token;
    IMDPicksHandler internal handler;

    function setUp() public {
        token = new IMDPicks();
        handler = new IMDPicksHandler(token);
        token.transfer(handler.actorAt(0), SUPPLY);
        targetContract(address(handler));
    }

    function invariant_supplyIsFixed() public view {
        assertEq(token.totalSupply(), SUPPLY);
        assertEq(token.totalSupply(), token.TOTAL_SUPPLY());
    }

    function invariant_balancesSumToTheSupply() public view {
        uint256 sum;
        uint256 count = handler.actorCount();
        for (uint256 i = 0; i < count; i++) {
            sum += token.balanceOf(handler.actorAt(i));
        }
        assertEq(sum, SUPPLY);
    }

    function invariant_tokenAndDeployerHoldNothing() public view {
        assertEq(token.balanceOf(address(token)), 0);
        assertEq(token.balanceOf(address(this)), 0);
        assertEq(token.balanceOf(address(handler)), 0);
    }
}
