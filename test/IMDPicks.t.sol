// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {IMDPicks} from "../src/IMDPicks.sol";

/// @notice Unit and fuzz tests for IMDPicks: metadata, the single mint, exact transfers, allowances,
/// the failure paths, the absence of any privileged surface, and the launch split as the factory
/// performs it.
contract IMDPicksTest is Test {
    uint256 internal constant SUPPLY = 1_000_000_000 ether;

    /// @dev The launch's split of the supply, in basis points (see README, "Allocation").
    uint256 internal constant SWARM_BPS = 1_000;
    uint256 internal constant POOL_BPS = 8_000;
    uint256 internal constant CREATOR_BPS = 1_000;

    /// @dev The requester's creator wallet (economics.remainderTo).
    address internal constant CREATOR = 0x612a9bB008e16ef2D24f41DAe9Fc661831d93367;

    IMDPicks internal token;
    address internal factory;
    address internal alice;
    address internal bob;
    address internal carol;

    function setUp() public {
        factory = makeAddr("factory");
        alice = makeAddr("alice");
        bob = makeAddr("bob");
        carol = makeAddr("carol");
        // The factory deploys the token, so it is the constructor's msg.sender.
        vm.prank(factory);
        token = new IMDPicks();
    }

    // ------------------------------------------------------------------ metadata and supply

    function test_metadata() public view {
        assertEq(token.name(), "IMDPicks");
        assertEq(token.symbol(), "PICKS");
        assertEq(uint256(token.decimals()), 18);
        assertEq(token.TWITTER(), "@imdpicks");
        assertEq(token.WEBSITE(), "https://imdpicks.com");
    }

    function test_supplyIsOneBillionWith18Decimals() public view {
        assertEq(token.TOTAL_SUPPLY(), SUPPLY);
        assertEq(token.TOTAL_SUPPLY(), 1_000_000_000 * 10 ** uint256(token.decimals()));
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_constructorMintsWholeSupplyToDeployer() public view {
        assertEq(token.balanceOf(factory), SUPPLY);
        assertEq(token.balanceOf(address(this)), 0);
        assertEq(token.balanceOf(address(token)), 0);
        assertEq(token.balanceOf(CREATOR), 0);
    }

    function test_constructorEmitsTheMintTransfer() public {
        vm.expectEmit(true, true, true, true);
        emit IERC20.Transfer(address(0), alice, SUPPLY);
        vm.prank(alice);
        IMDPicks other = new IMDPicks();
        assertEq(other.balanceOf(alice), SUPPLY);
        assertEq(other.totalSupply(), SUPPLY);
    }

    function testFuzz_anyDeployerReceivesTheWholeSupply(address deployer) public {
        vm.assume(deployer != address(0));
        vm.prank(deployer);
        IMDPicks other = new IMDPicks();
        assertEq(other.balanceOf(deployer), SUPPLY);
        assertEq(other.totalSupply(), SUPPLY);
    }

    /// @dev Prank the excluded boundary explicitly to exercise the constructor's mint guard.
    function test_RevertWhen_zeroAddressWouldReceiveTheMint() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        vm.prank(address(0));
        new IMDPicks();
    }

    function test_runtimeFitsEip170() public view {
        assertGt(address(token).code.length, 0);
        assertLe(address(token).code.length, 24_576);
    }

    // ------------------------------------------------------------------ transfers

    function test_transferMovesExactlyTheAmount() public {
        vm.expectEmit(true, true, true, true);
        emit IERC20.Transfer(factory, alice, 123 ether);
        vm.prank(factory);
        assertTrue(token.transfer(alice, 123 ether));
        assertEq(token.balanceOf(alice), 123 ether);
        assertEq(token.balanceOf(factory), SUPPLY - 123 ether);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_transferOfWholeBalanceAndOfZero() public {
        vm.startPrank(factory);
        assertTrue(token.transfer(alice, SUPPLY));
        assertTrue(token.transfer(bob, 0));
        vm.stopPrank();
        assertEq(token.balanceOf(factory), 0);
        assertEq(token.balanceOf(alice), SUPPLY);
        assertEq(token.balanceOf(bob), 0);
    }

    function test_transferToSelfChangesNothing() public {
        vm.prank(factory);
        assertTrue(token.transfer(factory, 5 ether));
        assertEq(token.balanceOf(factory), SUPPLY);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_zeroTransfersStillEmitFromAnEmptyAccount() public {
        vm.expectEmit(address(token));
        emit IERC20.Transfer(alice, bob, 0);
        vm.prank(alice);
        assertTrue(token.transfer(bob, 0));

        vm.expectEmit(address(token));
        emit IERC20.Transfer(alice, bob, 0);
        vm.prank(carol);
        assertTrue(token.transferFrom(alice, bob, 0));

        assertEq(token.allowance(alice, carol), 0);
        assertEq(token.balanceOf(alice), 0);
        assertEq(token.balanceOf(bob), 0);
        assertEq(token.balanceOf(factory), SUPPLY);
    }

    function test_RevertWhen_zeroValueHasAnInvalidRecipientOrSpender() public {
        bytes memory badReceiver = abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0));
        vm.expectRevert(badReceiver);
        vm.prank(factory);
        token.transfer(address(0), 0);

        vm.expectRevert(badReceiver);
        vm.prank(bob);
        token.transferFrom(factory, address(0), 0);

        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSpender.selector, address(0)));
        vm.prank(factory);
        token.approve(address(0), 0);
        assertEq(token.balanceOf(address(0)), 0);
        assertEq(token.balanceOf(factory), SUPPLY);
    }

    function test_RevertWhen_zeroSenderTriesToTransferOrApprove() public {
        vm.startPrank(address(0));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSender.selector, address(0)));
        token.transfer(alice, 1);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidApprover.selector, address(0)));
        token.approve(alice, 1);
        vm.stopPrank();
        assertEq(token.allowance(address(0), alice), 0);
        assertEq(token.balanceOf(alice), 0);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_RevertWhen_transferExceedsBalance() public {
        vm.prank(factory);
        token.transfer(alice, 10 ether);
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, alice, 10 ether, 10 ether + 1)
        );
        vm.prank(alice);
        token.transfer(bob, 10 ether + 1);
        assertEq(token.balanceOf(alice), 10 ether);
        assertEq(token.balanceOf(bob), 0);
    }

    function test_RevertWhen_transferFromEmptyAccount() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, alice, 0, 1));
        vm.prank(alice);
        token.transfer(bob, 1);
    }

    function test_RevertWhen_transferToZeroAddress() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        vm.prank(factory);
        token.transfer(address(0), 1 ether);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function testFuzz_transferIsExactAndConservesSupply(address to, uint256 amount) public {
        vm.assume(to != address(0));
        amount = bound(amount, 0, SUPPLY);
        uint256 toBefore = token.balanceOf(to);
        vm.prank(factory);
        assertTrue(token.transfer(to, amount));
        if (to == factory) {
            assertEq(token.balanceOf(factory), SUPPLY);
        } else {
            assertEq(token.balanceOf(to), toBefore + amount);
            assertEq(token.balanceOf(factory), SUPPLY - amount);
        }
        assertEq(token.totalSupply(), SUPPLY);
    }

    function testFuzz_RevertWhen_transferExceedsBalance(uint256 held, uint256 amount) public {
        held = bound(held, 0, SUPPLY);
        amount = bound(amount, held + 1, type(uint256).max);
        vm.prank(factory);
        token.transfer(alice, held);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, alice, held, amount));
        vm.prank(alice);
        token.transfer(bob, amount);
    }

    // ------------------------------------------------------------------ allowances

    function test_approveAndTransferFrom() public {
        vm.prank(factory);
        token.transfer(alice, 100 ether);

        vm.expectEmit(true, true, true, true);
        emit IERC20.Approval(alice, bob, 60 ether);
        vm.prank(alice);
        assertTrue(token.approve(bob, 60 ether));
        assertEq(token.allowance(alice, bob), 60 ether);

        vm.expectEmit(true, true, true, true);
        emit IERC20.Transfer(alice, carol, 40 ether);
        vm.prank(bob);
        assertTrue(token.transferFrom(alice, carol, 40 ether));
        assertEq(token.balanceOf(alice), 60 ether);
        assertEq(token.balanceOf(carol), 40 ether);
        assertEq(token.balanceOf(bob), 0);
        assertEq(token.allowance(alice, bob), 20 ether);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_approveOverwritesThePreviousAllowance() public {
        vm.startPrank(alice);
        token.approve(bob, 5 ether);
        token.approve(bob, 2 ether);
        assertEq(token.allowance(alice, bob), 2 ether);
        token.approve(bob, 0);
        vm.stopPrank();
        assertEq(token.allowance(alice, bob), 0);
    }

    function test_unlimitedAllowanceIsNotSpent() public {
        vm.prank(factory);
        token.transfer(alice, 100 ether);
        vm.prank(alice);
        token.approve(bob, type(uint256).max);
        vm.prank(bob);
        token.transferFrom(alice, carol, 100 ether);
        assertEq(token.allowance(alice, bob), type(uint256).max);
        assertEq(token.balanceOf(carol), 100 ether);
    }

    function test_delegatedSelfTransferSpendsEvenTheLargestFiniteAllowance() public {
        uint256 finite = type(uint256).max - 1;
        vm.prank(factory);
        assertTrue(token.approve(bob, finite));

        vm.expectEmit(address(token));
        emit IERC20.Transfer(factory, factory, SUPPLY);
        vm.prank(bob);
        assertTrue(token.transferFrom(factory, factory, SUPPLY));
        assertEq(token.balanceOf(factory), SUPPLY);
        assertEq(token.balanceOf(bob), 0);
        assertEq(token.allowance(factory, bob), finite - SUPPLY);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_revokingUnlimitedApprovalLeavesOtherSpendersGrantIntact() public {
        vm.startPrank(factory);
        assertTrue(token.approve(bob, type(uint256).max));
        assertTrue(token.approve(carol, 1));
        vm.stopPrank();

        vm.prank(bob);
        assertTrue(token.transferFrom(factory, alice, SUPPLY - 1));
        assertEq(token.allowance(factory, bob), type(uint256).max);

        vm.expectEmit(address(token));
        emit IERC20.Approval(factory, bob, 0);
        vm.prank(factory);
        assertTrue(token.approve(bob, 0));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, bob, 0, 1));
        vm.prank(bob);
        token.transferFrom(factory, bob, 1);

        assertEq(token.allowance(factory, bob), 0);
        assertEq(token.allowance(factory, carol), 1);
        vm.prank(carol);
        assertTrue(token.transferFrom(factory, alice, 1));
        assertEq(token.allowance(factory, carol), 0);
        assertEq(token.balanceOf(factory), 0);
        assertEq(token.balanceOf(alice), SUPPLY);
    }

    function test_RevertWhen_transferFromWithoutAllowance() public {
        vm.prank(factory);
        token.transfer(alice, 100 ether);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, bob, 0, 1 ether));
        vm.prank(bob);
        token.transferFrom(alice, bob, 1 ether);
        assertEq(token.balanceOf(alice), 100 ether);
    }

    function test_RevertWhen_transferFromExceedsAllowance() public {
        vm.prank(factory);
        token.transfer(alice, 100 ether);
        vm.prank(alice);
        token.approve(bob, 10 ether);
        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, bob, 10 ether, 10 ether + 1)
        );
        vm.prank(bob);
        token.transferFrom(alice, bob, 10 ether + 1);
    }

    function test_RevertWhen_transferFromExceedsBalance() public {
        vm.prank(factory);
        token.transfer(alice, 5 ether);
        vm.prank(alice);
        token.approve(bob, 50 ether);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, alice, 5 ether, 6 ether));
        vm.prank(bob);
        token.transferFrom(alice, bob, 6 ether);
        // A reverted pull spends no allowance.
        assertEq(token.allowance(alice, bob), 50 ether);
    }

    function test_RevertWhen_maximumPullExceedsBalanceDespiteUnlimitedApproval() public {
        uint256 maximum = type(uint256).max;
        vm.prank(factory);
        assertTrue(token.approve(bob, maximum));

        vm.expectRevert(
            abi.encodeWithSelector(IERC20Errors.ERC20InsufficientBalance.selector, factory, SUPPLY, maximum)
        );
        vm.prank(bob);
        token.transferFrom(factory, carol, maximum);
        assertEq(token.balanceOf(factory), SUPPLY);
        assertEq(token.balanceOf(carol), 0);
        assertEq(token.allowance(factory, bob), maximum);

        vm.prank(bob);
        assertTrue(token.transferFrom(factory, carol, SUPPLY));
        assertEq(token.balanceOf(factory), 0);
        assertEq(token.balanceOf(carol), SUPPLY);
        assertEq(token.allowance(factory, bob), maximum);
    }

    function test_RevertWhen_transferFromToZeroAddress() public {
        vm.prank(factory);
        token.approve(bob, 1 ether);
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidReceiver.selector, address(0)));
        vm.prank(bob);
        token.transferFrom(factory, address(0), 1 ether);
        assertEq(token.balanceOf(factory), SUPPLY);
        assertEq(token.totalSupply(), SUPPLY);
        assertEq(token.allowance(factory, bob), 1 ether);
        vm.prank(bob);
        assertTrue(token.transferFrom(factory, alice, 1 ether));
        assertEq(token.balanceOf(alice), 1 ether);
        assertEq(token.allowance(factory, bob), 0);
    }

    function test_RevertWhen_approveZeroSpender() public {
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InvalidSpender.selector, address(0)));
        vm.prank(alice);
        token.approve(address(0), 1 ether);
    }

    function testFuzz_transferFromSpendsExactlyTheAllowance(uint256 held, uint256 approved, uint256 amount) public {
        held = bound(held, 0, SUPPLY);
        approved = bound(approved, 0, type(uint256).max - 1);
        amount = bound(amount, 0, held < approved ? held : approved);
        vm.prank(factory);
        token.transfer(alice, held);
        vm.prank(alice);
        token.approve(bob, approved);
        vm.prank(bob);
        assertTrue(token.transferFrom(alice, carol, amount));
        assertEq(token.balanceOf(alice), held - amount);
        assertEq(token.balanceOf(carol), amount);
        assertEq(token.allowance(alice, bob), approved - amount);
        assertEq(token.totalSupply(), SUPPLY);
    }

    /// @dev The owner can afford the extra unit, so only the cumulative limit can block the pull.
    /// forge-config: default.fuzz.runs = 1000
    function testFuzz_partialPullCannotReuseSpentAllowance(uint256 grant, uint256 first) public {
        grant = bound(grant, 2, SUPPLY - 1);
        first = bound(first, 1, grant - 1);
        uint256 left = grant - first;
        vm.prank(factory);
        assertTrue(token.approve(bob, grant));

        vm.startPrank(bob);
        assertTrue(token.transferFrom(factory, alice, first));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, bob, left, left + 1));
        token.transferFrom(factory, carol, left + 1);
        assertEq(token.allowance(factory, bob), left);
        assertEq(token.balanceOf(factory), SUPPLY - first);
        assertEq(token.balanceOf(carol), 0);

        assertTrue(token.transferFrom(factory, carol, left));
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, bob, 0, 1));
        token.transferFrom(factory, bob, 1);
        vm.stopPrank();

        assertEq(token.allowance(factory, bob), 0);
        assertEq(token.balanceOf(factory), SUPPLY - grant);
        assertEq(token.balanceOf(alice), first);
        assertEq(token.balanceOf(carol), left);
        assertEq(token.balanceOf(bob), 0);
    }

    // ------------------------------------------------------------------ the launch split

    /// @dev The factory pays the supply out as the launch describes: 10% to the swarm's distributor,
    /// 80% to the pool manager, and the remaining 10% to the creator wallet. Every leg arrives whole
    /// and the three add up to the supply, with nothing left behind.
    function test_launchSplitArrivesWholeAndSumsToTheSupply() public {
        address distributor = makeAddr("distributor");
        address poolManager = makeAddr("poolManager");
        assertEq(SWARM_BPS + POOL_BPS + CREATOR_BPS, 10_000);

        uint256 swarm = (SUPPLY * SWARM_BPS) / 10_000;
        uint256 pool = (SUPPLY * POOL_BPS) / 10_000;
        uint256 creator = SUPPLY - swarm - pool;

        vm.startPrank(factory);
        assertTrue(token.transfer(distributor, swarm));
        assertTrue(token.transfer(poolManager, pool));
        assertTrue(token.transfer(CREATOR, creator));
        vm.stopPrank();

        assertEq(token.balanceOf(distributor), 100_000_000 ether);
        assertEq(token.balanceOf(poolManager), 800_000_000 ether);
        assertEq(token.balanceOf(CREATOR), 100_000_000 ether);
        assertEq(creator, (SUPPLY * CREATOR_BPS) / 10_000);
        assertEq(token.balanceOf(factory), 0);
        assertEq(token.totalSupply(), SUPPLY);

        // A claim out of the distributor and a trade out of the pool manager are untaxed too.
        vm.prank(distributor);
        token.transfer(alice, swarm);
        vm.prank(poolManager);
        token.transfer(bob, 1 ether);
        assertEq(token.balanceOf(alice), swarm);
        assertEq(token.balanceOf(bob), 1 ether);
        assertEq(token.balanceOf(distributor), 0);
        assertEq(token.totalSupply(), SUPPLY);
    }

    // ------------------------------------------------------------------ no privileged surface

    /// @dev The token has no mint, owner, upgrade or initializer entry point: each of these calls
    /// reverts for a stranger and for the deployer alike, and the supply never moves.
    function test_RevertWhen_callingAnySupplyOrOwnershipFunction() public {
        string[10] memory signatures = [
            "mint(address,uint256)",
            "mint(uint256)",
            "mint()",
            "issue(uint256)",
            "setOwner(address)",
            "transferOwnership(address)",
            "upgradeTo(address)",
            "initialize(address)",
            "unpause()",
            "setMinter(address)"
        ];
        for (uint256 i = 0; i < signatures.length; i++) {
            bytes memory data = abi.encodeWithSignature(signatures[i], alice, type(uint128).max);
            vm.prank(alice);
            (bool ok,) = address(token).call(data);
            assertFalse(ok, signatures[i]);
            vm.prank(factory);
            (ok,) = address(token).call(data);
            assertFalse(ok, signatures[i]);
            assertEq(token.totalSupply(), SUPPLY, signatures[i]);
            assertEq(token.balanceOf(alice), 0, signatures[i]);
        }
    }

    /// @dev Nor is there a pause, blocklist, freeze, seize or burn that the deployer could turn on a
    /// holder: each call reverts, and the holder keeps its balance and its ability to transfer.
    function test_RevertWhen_callingAnyFreezeOrSeizeFunction() public {
        vm.prank(factory);
        token.transfer(alice, 1_000 ether);
        string[12] memory signatures = [
            "pause()",
            "blacklist(address)",
            "blocklist(address)",
            "freeze(address)",
            "freezeAccount(address)",
            "setBlacklist(address,bool)",
            "setBlocked(address,bool)",
            "lock(address)",
            "disableTransfers()",
            "burnFrom(address,uint256)",
            "seize(address)",
            "owner()"
        ];
        for (uint256 i = 0; i < signatures.length; i++) {
            vm.prank(factory);
            (bool ok,) = address(token).call(abi.encodeWithSignature(signatures[i], alice, true));
            assertFalse(ok, signatures[i]);
        }
        // A non-boolean first argument would fail ABI decoding even if this switch existed.
        vm.prank(factory);
        (bool disabled,) = address(token).call(abi.encodeWithSignature("setTransfersEnabled(bool)", false));
        assertFalse(disabled, "setTransfersEnabled(bool)");
        vm.expectRevert(abi.encodeWithSelector(IERC20Errors.ERC20InsufficientAllowance.selector, factory, 0, 1));
        vm.prank(factory);
        token.transferFrom(alice, factory, 1);

        assertEq(token.balanceOf(alice), 1_000 ether);
        vm.prank(alice);
        assertTrue(token.transfer(bob, 500 ether));
        assertEq(token.balanceOf(bob), 500 ether);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_RevertWhen_holderOrApprovedSpenderTriesToBurnOneUnit() public {
        vm.startPrank(factory);
        (bool burned,) = address(token).call(abi.encodeWithSignature("burn(uint256)", 1));
        assertFalse(burned, "burn(uint256)");
        assertTrue(token.approve(bob, 1));
        vm.stopPrank();

        vm.prank(bob);
        (bool burnedFrom,) = address(token).call(abi.encodeWithSignature("burnFrom(address,uint256)", factory, 1));
        assertFalse(burnedFrom, "burnFrom(address,uint256)");
        assertEq(token.allowance(factory, bob), 1);
        assertEq(token.balanceOf(factory), SUPPLY);
        assertEq(token.totalSupply(), SUPPLY);
    }

    function test_RevertWhen_sendingEtherOrUnknownCalldata() public {
        vm.deal(alice, 1 ether);
        vm.startPrank(alice);
        (bool ok,) = address(token).call{value: 1 ether}("");
        assertFalse(ok, "the token accepted ether");
        (ok,) = address(token).call(hex"deadbeef");
        assertFalse(ok, "the token has a fallback");
        vm.stopPrank();
        assertEq(address(token).balance, 0);
    }

    /// @dev The reachable runtime code holds no DELEGATECALL, CALLCODE or SELFDESTRUCT. Bytes that
    /// follow a terminating instruction are data until the next JUMPDEST, and push data is skipped.
    function test_runtimeHasNoDelegatecallCallcodeOrSelfdestruct() public view {
        bytes memory runtime = address(token).code;
        bool reachable = true;
        for (uint256 i = 0; i < runtime.length; i++) {
            uint8 op = uint8(runtime[i]);
            if (op == 0x5B) reachable = true;
            if (op >= 0x60 && op <= 0x7F) {
                i += (op - 0x5F);
                continue;
            }
            if (reachable) {
                assertTrue(op != 0xF4, "DELEGATECALL");
                assertTrue(op != 0xF2, "CALLCODE");
                assertTrue(op != 0xFF, "SELFDESTRUCT");
            }
            if (op == 0x00 || op == 0x56 || op == 0xF3 || op == 0xFD || op == 0xFE || op == 0xFF) reachable = false;
        }
    }
}
