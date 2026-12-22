// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {CommonBase} from "forge-std/Base.sol";
import {StdUtils} from "forge-std/StdUtils.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IMDPicks} from "../src/IMDPicks.sol";

/// @notice The model starts with the original grant and changes only on successful calls.
/// Using it to bound inputs keeps a wrong token balance or allowance from restricting later calls.
contract IMDPicksHandler is CommonBase, StdUtils {
    uint256 internal constant ACTORS = 6;

    IMDPicks internal immutable token;
    address[] internal actors;

    mapping(address => uint256) public expectedBalance;
    mapping(address => mapping(address => uint256)) public expectedAllowance;

    constructor(IMDPicks token_, uint256 supply) {
        token = token_;
        for (uint256 i = 0; i < ACTORS; i++) {
            actors.push(address(uint160(uint256(keccak256(abi.encode("IMDPicks actor", i))))));
        }
        expectedBalance[actors[0]] = supply;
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
        amount = bound(amount, 0, expectedBalance[from]);
        vm.prank(from);
        vm.assertTrue(token.transfer(to, amount));
        _move(from, to, amount);
    }

    function approve(uint256 ownerSeed, uint256 spenderSeed, uint256 amount) public {
        address owner = _actor(ownerSeed);
        address spender = _actor(spenderSeed);
        vm.prank(owner);
        vm.assertTrue(token.approve(spender, amount));
        expectedAllowance[owner][spender] = amount;
    }

    function revoke(uint256 ownerSeed, uint256 spenderSeed) external {
        approve(ownerSeed, spenderSeed, 0);
    }

    function transferFrom(uint256 ownerSeed, uint256 spenderSeed, uint256 toSeed, uint256 amount, bool spendAll)
        external
    {
        address owner = _actor(ownerSeed);
        address spender = _actor(spenderSeed);
        address to = _actor(toSeed);
        uint256 balance = expectedBalance[owner];
        uint256 allowed = expectedAllowance[owner][spender];
        uint256 limit = balance < allowed ? balance : allowed;
        amount = spendAll ? limit : bound(amount, 0, limit);
        vm.prank(spender);
        vm.assertTrue(token.transferFrom(owner, to, amount));
        _move(owner, to, amount);
        if (allowed != type(uint256).max) expectedAllowance[owner][spender] -= amount;
    }

    /// @dev Try one unit beyond the tighter limit. Neither the grant nor the balances may change.
    function overspend(uint256 ownerSeed, uint256 spenderSeed, uint256 toSeed) external {
        address owner = _actor(ownerSeed);
        address spender = _actor(spenderSeed);
        uint256 balance = expectedBalance[owner];
        uint256 allowed = expectedAllowance[owner][spender];
        uint256 amount = (balance < allowed ? balance : allowed) + 1;
        if (balance < allowed) {
            vm.expectRevert(
                abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, owner, balance, amount)
            );
        } else {
            vm.expectRevert(
                abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, spender, allowed, amount)
            );
        }
        vm.prank(spender);
        token.transferFrom(owner, _actor(toSeed), amount);
    }

    function _move(address from, address to, uint256 amount) internal {
        if (from == to) return;
        expectedBalance[from] -= amount;
        expectedBalance[to] += amount;
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }
}

/// @notice Whatever holders do, the supply stays exactly what the constructor minted and the
/// balances of the holders add up to it: no transfer creates, destroys or skims a token.
/// forge-config: default.invariant.runs = 256
contract IMDPicksInvariantTest is Test {
    uint256 internal constant SUPPLY = 1_000_000_000 ether;

    IMDPicks internal token;
    IMDPicksHandler internal handler;

    function setUp() public {
        token = new IMDPicks();
        handler = new IMDPicksHandler(token, SUPPLY);
        assertTrue(token.transfer(handler.actorAt(0), SUPPLY));
        // Start with funded actors and a mix of finite, infinite and missing permissions.
        uint256 count = handler.actorCount();
        for (uint256 i; i < count; ++i) {
            if (i != 0) handler.transfer(0, i, SUPPLY / count);
            handler.approve(i, i + 1, SUPPLY / (2 * count));
            handler.approve(i, i + 2, type(uint256).max);
        }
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
            address actor = handler.actorAt(i);
            uint256 balance = token.balanceOf(actor);
            assertEq(balance, handler.expectedBalance(actor), "incorrect holder balance");
            sum += balance;
        }
        assertEq(sum, SUPPLY);
        assertEq(token.balanceOf(address(0)), 0);
    }

    function invariant_allowancesMatchEachOwnersRemainingGrants() public view {
        uint256 count = handler.actorCount();
        for (uint256 i; i < count; ++i) {
            address owner = handler.actorAt(i);
            for (uint256 j; j < count; ++j) {
                address spender = handler.actorAt(j);
                assertEq(
                    token.allowance(owner, spender), handler.expectedAllowance(owner, spender), "incorrect allowance"
                );
            }
        }
    }

    function invariant_tokenAndDeployerHoldNothing() public view {
        assertEq(token.balanceOf(address(token)), 0);
        assertEq(token.balanceOf(address(this)), 0);
        assertEq(token.balanceOf(address(handler)), 0);
    }

    /// @dev Pass each full balance to the next actor. The last transfer wraps back to actor zero.
    function afterInvariant() public {
        uint256 count = handler.actorCount();
        for (uint256 i; i < count; ++i) {
            address actor = handler.actorAt(i);
            handler.transfer(i, i + 1, handler.expectedBalance(actor));
            assertEq(token.balanceOf(actor), 0);
        }
        assertEq(token.balanceOf(handler.actorAt(0)), SUPPLY);
        assertEq(token.totalSupply(), SUPPLY);
    }
}
