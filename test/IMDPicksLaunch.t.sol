// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Vm} from "forge-std/Vm.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IMDPicks} from "../src/IMDPicks.sol";
import {WalletGas} from "./WalletGas.sol";

/// @dev Exercise just the token side of the launch, with deployment and payouts in one call.
contract PicksLaunchHarness {
    function launch(uint64 launchNumber, address distributor, address poolManager, address creator)
        external
        returns (IMDPicks token)
    {
        token = new IMDPicks{salt: bytes32(uint256(launchNumber))}();
        uint256 issued = token.totalSupply();
        require(token.balanceOf(address(this)) == issued, "incomplete mint to factory");
        require(token.transfer(distributor, issued / 10), "swarm transfer failed");
        require(token.transfer(poolManager, issued * 8 / 10), "pool transfer failed");
        require(token.transfer(creator, token.balanceOf(address(this))), "creator transfer failed");
    }
}

contract IMDPicksLaunchTest is WalletGas {
    address internal constant CREATOR = 0x612a9bB008e16ef2D24f41DAe9Fc661831d93367;
    uint256 internal constant SUPPLY = 1_000_000_000 ether;
    uint256 internal constant SWARM = 100_000_000 ether;
    uint256 internal constant POOL = 800_000_000 ether;
    uint256 internal constant CREATOR_SHARE = 100_000_000 ether;

    PicksLaunchHarness internal factory;
    address internal distributor;
    address internal poolManager;
    address internal trader;
    address internal router;

    function setUp() public {
        factory = new PicksLaunchHarness();
        distributor = makeAddr("distributor");
        poolManager = makeAddr("poolManager");
        trader = makeAddr("trader");
        router = makeAddr("router");
    }

    function testFuzz_create2LaunchEmitsOneMintAndThreeExactPayouts(uint64 launchNumber) public {
        vm.recordLogs();
        IMDPicks token = factory.launch(launchNumber, distributor, poolManager, CREATOR);
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 4);
        _assertTransfer(logs[0], token, address(0), address(factory), SUPPLY);
        _assertTransfer(logs[1], token, address(factory), distributor, SWARM);
        _assertTransfer(logs[2], token, address(factory), poolManager, POOL);
        _assertTransfer(logs[3], token, address(factory), CREATOR, CREATOR_SHARE);

        assertEq(token.totalSupply(), SUPPLY);
        assertEq(token.balanceOf(address(factory)), 0);
        assertEq(token.balanceOf(distributor), SWARM);
        assertEq(token.balanceOf(poolManager), POOL);
        assertEq(token.balanceOf(CREATOR), CREATOR_SHARE);
    }

    function _assertTransfer(Vm.Log memory entry, IMDPicks token, address from, address to, uint256 amount)
        internal
        pure
    {
        assertEq(entry.emitter, address(token));
        assertEq(entry.topics.length, 3);
        assertEq(entry.topics[0], IERC20.Transfer.selector);
        assertEq(entry.topics[1], bytes32(uint256(uint160(from))));
        assertEq(entry.topics[2], bytes32(uint256(uint160(to))));
        assertEq(entry.data, abi.encode(amount));
    }

    function testFuzz_lastSwarmClaimReceivesEveryRemainingUnit(uint64 launchNumber, uint256 first) public {
        IMDPicks token = factory.launch(launchNumber, distributor, poolManager, CREATOR);
        address claimant = makeAddr("claimant");
        address lastClaimant = makeAddr("lastClaimant");
        first = bound(first, 1, SWARM - 1);
        uint256 remaining = SWARM - first;

        vm.startPrank(distributor);
        assertTrue(token.transfer(claimant, first));
        vm.expectRevert(
            abi.encodeWithSelector(
                IERC20Errors.ERC20InsufficientBalance.selector, distributor, remaining, remaining + 1
            )
        );
        token.transfer(lastClaimant, remaining + 1);
        assertTrue(token.transfer(lastClaimant, remaining));
        vm.stopPrank();

        assertEq(token.balanceOf(claimant), first);
        assertEq(token.balanceOf(lastClaimant), remaining);
        assertEq(token.balanceOf(distributor), 0);
        assertEq(token.balanceOf(CREATOR), CREATOR_SHARE);
        assertEq(token.balanceOf(poolManager), POOL);
        assertEq(token.totalSupply(), SUPPLY);
    }

    /// @dev A trader receives PICKS, returns part directly and lets a router settle the rest.
    function testFuzz_poolRoundTripIsExact(uint64 launchNumber, uint256 bought, uint256 direct) public {
        IMDPicks token = factory.launch(launchNumber, distributor, poolManager, CREATOR);
        bought = bound(bought, 1, POOL);
        direct = bound(direct, 0, bought);
        uint256 routed = bought - direct;

        vm.prank(poolManager);
        assertTrue(token.transfer(trader, bought));
        assertEq(token.balanceOf(trader), bought);
        assertEq(token.balanceOf(poolManager), POOL - bought);

        vm.startPrank(trader);
        assertTrue(token.transfer(poolManager, direct));
        assertTrue(token.approve(router, routed));
        vm.stopPrank();
        assertEq(token.balanceOf(trader), routed);
        assertEq(token.balanceOf(poolManager), POOL - routed);

        vm.prank(router);
        assertTrue(token.transferFrom(trader, poolManager, routed));
        assertEq(token.allowance(trader, router), 0);
        assertEq(token.balanceOf(router), 0);
        assertEq(token.balanceOf(trader), 0);
        assertEq(token.balanceOf(poolManager), POOL);
        assertEq(token.balanceOf(distributor), SWARM);
        assertEq(token.balanceOf(CREATOR), CREATOR_SHARE);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_walletGasForTransferApprovalAndDelegatedPayment() public {
        IMDPicks token = new IMDPicks();
        assertSameAtWalletGas(address(this), address(token), abi.encodeCall(token.transfer, (CREATOR, CREATOR_SHARE)));
        assertTrue(token.transfer(CREATOR, CREATOR_SHARE));

        assertSameAtWalletGas(CREATOR, address(token), abi.encodeCall(token.approve, (router, CREATOR_SHARE)));
        vm.prank(CREATOR);
        assertTrue(token.approve(router, CREATOR_SHARE));

        assertSameAtWalletGas(
            router, address(token), abi.encodeCall(token.transferFrom, (CREATOR, poolManager, CREATOR_SHARE))
        );
    }
}
