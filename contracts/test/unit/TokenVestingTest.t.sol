// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {TokenVesting} from "../../src/TokenVesting.sol";
import {VestingToken} from "../../src/VestingToken.sol";
import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract TokenVestingTest is Test {
    TokenVesting public tokenVesting;
    VestingToken public vestingToken;

    address public owner = makeAddr("user");
    address public beneficiary1 = makeAddr("beneficiary1");
    address public beneficiary2 = makeAddr("beneficiary2");
    address public beneficiary3 = makeAddr("beneficiary3");
    address public nonOwner = makeAddr("nonOwner");
    address public pendingOwner = makeAddr("pendingOwner");

    uint256 public constant ALLOCATION = 1000e18;
    uint256 public constant START_TIME = 1_000_000;
    uint256 public constant CLIFF_DURATION = 30 days;
    uint256 public constant VESTING_DURATION = 365 days;

    // day 197.5 is halfway between the cliff (day 30) and the end (day 365)
    // START_TIME + 197.5 days = 1,000,000 + 17,064,000
    uint256 public constant MID_VESTING_TIME = 18_064_000;

    // 197.5 / 365 * 1000 tokens, rounded down
    uint256 public constant VESTED_AT_MID_VESTING = 541_095_890_410_958_904_109;

    // events
    event BeneficiaryAdded(
        address indexed beneficiary,
        uint256 totalAllocation,
        uint256 startTime,
        uint256 cliffDuration,
        uint256 vestingDuration
    );
    event BeneficiaryVestingScheduleRevoked(address indexed beneficiary, uint256 amountVestedAtRevocation);
    event TokensClaimed(address indexed beneficiary, uint256 tokenAmountClaimed);
    event UnvestedTokensReclaimed(address indexed beneficiary, uint256 amountReclaimed);
    event ExcessTokensWithdrawn(uint256 excessWithdrawn);

    // errors
    error TokenVestingTest__TransferFailed();

    // set up
    function setUp() public {
        vm.prank(owner);
        vestingToken = new VestingToken();

        vm.prank(owner);
        tokenVesting = new TokenVesting(address(vestingToken));

        vm.prank(owner);
        if (!vestingToken.transfer(address(tokenVesting), 1_000_000e18)) revert TokenVestingTest__TransferFailed();
    }

    ///////////////////
    /// Constructor ///
    ///////////////////

    function test_Constructor_Reverts_WhenVestingTokenAddressIsZero() public {
        vm.expectRevert(TokenVesting.TokenVesting__InvalidToken.selector);
        new TokenVesting(address(0));
    }

    //////////////////////
    /// addBeneficiary ///
    //////////////////////

    function test_AddBeneficiary_Reverts_WhenBeneficiaryIsZeroAddress() public {
        vm.prank(owner);
        vm.expectRevert(TokenVesting.TokenVesting__InvalidBeneficiaryAddress.selector);
        tokenVesting.addBeneficiary(address(0), ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);
    }

    function test_AddBeneficiary_Reverts_WhenBeneficiaryAlreadyExists() public {
        vm.startPrank(owner);

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.expectRevert(
            abi.encodeWithSelector(TokenVesting.TokenVesting__BeneficiaryAlreadyExists.selector, beneficiary1)
        );
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.stopPrank();
    }

    function test_AddBeneficiary_Reverts_WhenAllocationIsZero() public {
        vm.prank(owner);
        vm.expectRevert(TokenVesting.TokenVesting__InvalidAllocationAmount.selector);
        tokenVesting.addBeneficiary(beneficiary1, 0, START_TIME, CLIFF_DURATION, VESTING_DURATION);
    }

    function test_AddBeneficiary_Reverts_WhenStartTimeIsZero() public {
        vm.prank(owner);
        vm.expectRevert(TokenVesting.TokenVesting__InvalidStartTime.selector);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, 0, CLIFF_DURATION, VESTING_DURATION);
    }

    function test_AddBeneficiary_Reverts_WhenVestingDurationIsZero() public {
        vm.prank(owner);
        vm.expectRevert(TokenVesting.TokenVesting__InvalidVestingDuration.selector);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, 0);
    }

    function test_AddBeneficiary_Reverts_WhenCliffDurationIsGreaterThanVestingDuration() public {
        vm.prank(owner);
        vm.expectRevert(TokenVesting.TokenVesting__CliffDurationIsGreaterThanVestingDuration.selector);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, 10 days);
    }

    function test_AddBeneficiary_Reverts_WhenContractBalanceIsLessThanNewTotalOutstandingAllocation() public {
        vm.startPrank(owner);

        vm.expectRevert(TokenVesting.TokenVesting__InsufficientFunding.selector);

        tokenVesting.addBeneficiary(beneficiary1, 1_000_001e18, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.stopPrank();
    }

    function test_AddBeneficiary_StoresBeneficiary_WhenValid() public {
        vm.prank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);
        assertEq(tokenVesting.beneficiaries(0), beneficiary1, "First beneficiary at index 0");
        assertEq(tokenVesting.getBeneficiariesLength(), 1, "Total length is 1");
    }

    function test_AddBeneficiary_StoresMultipleBeneficiaries_WhenMultipleAdded() public {
        vm.startPrank(owner);

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);
        tokenVesting.addBeneficiary(beneficiary2, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);
        tokenVesting.addBeneficiary(beneficiary3, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.stopPrank();

        assertEq(tokenVesting.beneficiaries(0), beneficiary1, "First beneficiary at index 0");
        assertEq(tokenVesting.beneficiaries(1), beneficiary2, "Second beneficiary at index 1");
        assertEq(tokenVesting.beneficiaries(2), beneficiary3, "Third beneficiary at index 2");
        assertEq(tokenVesting.getBeneficiariesLength(), 3, "Total length is 3");
    }

    function test_AddBeneficiary_IncreasesTotalOutstandingAllocation_WhenBeneficiaryAdded() public {
        vm.startPrank(owner);

        uint256 totalOutstandingAllocationBeforeBeneficiaryAdded = tokenVesting.totalOutstandingAllocation();

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 totalOutstandingAllocationAfterBeneficiaryAdded = tokenVesting.totalOutstandingAllocation();

        vm.stopPrank();

        assertEq(
            totalOutstandingAllocationAfterBeneficiaryAdded,
            totalOutstandingAllocationBeforeBeneficiaryAdded + ALLOCATION,
            "totalOutstandingAllocation should increase by exactly ALLOCATION"
        );
    }

    function test_AddBeneficiary_EmitsBeneficiaryAddedEvent_WhenValidBeneficiaryAdded() public {
        vm.prank(owner);

        vm.expectEmit(true, true, true, true, address(tokenVesting));
        emit BeneficiaryAdded(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);
    }

    function test_AddBeneficiary_Reverts_WhenPaused() public {
        vm.prank(owner);
        tokenVesting.pause();

        vm.prank(owner);

        vm.expectRevert(Pausable.EnforcedPause.selector);

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);
    }

    function test_AddBeneficiary_Works_WhenUnpaused() public {
        vm.startPrank(owner);
        tokenVesting.pause();

        tokenVesting.unpause();

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.stopPrank();

        assertEq(
            tokenVesting.getVestingSchedule(beneficiary1).totalAllocation,
            ALLOCATION,
            "beneficiary schedule should be created after unpausing"
        );
    }

    function test_AddBeneficiary_Reverts_WhenStartTimeTooFarInFuture() public {
        vm.startPrank(owner);

        vm.warp(1_000_000_000);

        // block.timestamp + 365 days + 1 seconds;
        uint256 startTime = 1_031_536_001;

        vm.expectRevert(TokenVesting.TokenVesting__StartTimeTooFarInFuture.selector);

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, startTime, CLIFF_DURATION, VESTING_DURATION);

        vm.stopPrank();
    }

    function test_AddBeneficiary_Succeeds_WhenStartTimeExactlyAtMaxFutureLimit() public {
        vm.startPrank(owner);

        vm.warp(1_000_000_000);

        // block.timestamp + 365 days;
        uint256 startTime = 1_031_536_000;

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, startTime, CLIFF_DURATION, VESTING_DURATION);

        vm.stopPrank();

        TokenVesting.VestingSchedule memory schedule = tokenVesting.getVestingSchedule(beneficiary1);

        assertEq(
            schedule.startTime,
            1_031_536_000,
            "stored startTime should equal the max allowed future start (now + 365 days)"
        );
    }

    function test_AddBeneficiary_Reverts_WhenStartTimeTooFarInPast() public {
        vm.startPrank(owner);

        vm.warp(1_000_000_000);

        // block.timestamp - (365 days + 1 seconds);
        uint256 startTime = 968_463_999;

        vm.expectRevert(TokenVesting.TokenVesting__StartTimeTooFarInPast.selector);

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, startTime, CLIFF_DURATION, VESTING_DURATION);

        vm.stopPrank();
    }

    function test_AddBeneficiary_Succeeds_WhenStartTimeExactlyAtMaxBackdateLimit() public {
        vm.startPrank(owner);

        vm.warp(1_000_000_000);

        // block.timestamp - 365 days;
        uint256 startTime = 968_464_000;

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, startTime, CLIFF_DURATION, VESTING_DURATION);

        vm.stopPrank();

        TokenVesting.VestingSchedule memory schedule = tokenVesting.getVestingSchedule(beneficiary1);

        assertEq(
            schedule.startTime, 968_464_000, "stored startTime should equal the max allowed past start (now - 365 days)"
        );
    }

    function test_AddBeneficiary_Reverts_WhenVestingDurationTooLong() public {
        vm.prank(owner);

        vm.expectRevert(TokenVesting.TokenVesting__VestingDurationTooLong.selector);

        // 10 years + 1 second: 3,650 days * 86,400 + 1 = 315,360,001
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, 315_360_001);
    }

    function test_AddBeneficiary_Succeeds_WhenVestingDurationExactlyAtMax() public {
        vm.prank(owner);

        // 10 years: 3,650 days * 86,400 = 315,360,000
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, 315_360_000);

        TokenVesting.VestingSchedule memory schedule = tokenVesting.getVestingSchedule(beneficiary1);

        assertEq(
            schedule.vestingDuration, 315_360_000, "stored vestingDuration should equal the maximum allowed (3650 days)"
        );
    }

    function test_AddBeneficiary_Reverts_WhenBeneficiaryWasRevoked() public {
        vm.startPrank(owner);

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        // START_TIME + 73 days = 1,000,000 + 6,307,200
        vm.warp(7_307_200);

        tokenVesting.revokeSchedule(beneficiary1);
        tokenVesting.claimVestedTokens(beneficiary1);
        tokenVesting.reclaimUnvestedTokens(beneficiary1);

        assertEq(
            tokenVesting.totalOutstandingAllocation(),
            0,
            "nothing should be outstanding once the revoked schedule is settled"
        );

        vm.expectRevert(
            abi.encodeWithSelector(TokenVesting.TokenVesting__BeneficiaryAlreadyExists.selector, beneficiary1)
        );
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.stopPrank();
    }

    ////////////////////////
    /// getVestedAmount ///
    //////////////////////

    function test_GetVestedAmount_ReturnsZero_WhenBeneficiaryDoesNotExist() public view {
        uint256 vestedAmount = tokenVesting.getVestedAmount(beneficiary1);
        assertEq(vestedAmount, 0, "getVestedAmount should return 0 when does not exist");
    }

    function test_GetVestedAmount_ReturnsAmountVestedAtRevocation_WhenScheduleRevoked() public {
        vm.startPrank(owner);

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        // START_TIME + 73 days = 1,000,000 + 6,307,200
        vm.warp(7_307_200);

        tokenVesting.revokeSchedule(beneficiary1);

        // warp to day 146 = 1,000,000 + 12,614,400
        vm.warp(13_614_400);

        vm.stopPrank();

        assertEq(tokenVesting.getVestedAmount(beneficiary1), 200e18, "beneficiary's vested amount should equal 200e18");
    }

    function test_GetVestedAmount_ReturnsZero_WhenCliffHasNotExpired() public {
        vm.prank(owner);

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 cliffEnd = START_TIME + CLIFF_DURATION;
        vm.warp(cliffEnd - 1);

        uint256 vestedAmount = tokenVesting.getVestedAmount(beneficiary1);
        assertEq(vestedAmount, 0, "getVestedAmount should return 0 when cliff has not expired");
    }

    function test_GetVestedAmount_ReturnsTotalAllocation_WhenVestingDurationHasPassed() public {
        vm.prank(owner);

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 vestingPeriodEnd = START_TIME + VESTING_DURATION;
        vm.warp(vestingPeriodEnd + 1);

        uint256 vestedAmount = tokenVesting.getVestedAmount(beneficiary1);
        assertEq(
            vestedAmount, ALLOCATION, "getVestedAmount should return total allocation when vesting duration has passed"
        );
    }

    function test_GetVestedAmount_ReturnsLinearVestedAmount_WhenBetweenCliffAndEnd() public {
        vm.prank(owner);

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.warp(MID_VESTING_TIME);

        uint256 vestedAmount = tokenVesting.getVestedAmount(beneficiary1);
        assertEq(vestedAmount, VESTED_AT_MID_VESTING, "getVestedAmount should return the amount vested at this time");
    }

    ///////////////////////
    /// revokeSchedule ///
    /////////////////////

    function test_RevokeSchedule_Reverts_WhenBeneficiaryIsAlreadyRevoked() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        // initial revoke state = false
        // first call changes revoke state = true
        tokenVesting.revokeSchedule(beneficiary1);

        vm.expectRevert(TokenVesting.TokenVesting__ScheduleAlreadyRevoked.selector);

        // second call tests revert if revoke stake = true
        tokenVesting.revokeSchedule(beneficiary1);

        vm.stopPrank();
    }

    function test_RevokeSchedule_Reverts_WhenBeneficiaryDoesNotExist() public {
        vm.prank(owner);

        vm.expectRevert(
            abi.encodeWithSelector(TokenVesting.TokenVesting__BeneficiaryDoesNotExist.selector, beneficiary1)
        );

        tokenVesting.revokeSchedule(beneficiary1);
    }

    function test_RevokeSchedule_EmitsBeneficiaryVestingScheduleRevokedEvent_WhenScheduleRevoked() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 expectedAmountVestedAtRevocation = tokenVesting.getVestedAmount(beneficiary1);

        vm.expectEmit(true, false, false, true, address(tokenVesting));
        emit BeneficiaryVestingScheduleRevoked(beneficiary1, expectedAmountVestedAtRevocation);

        tokenVesting.revokeSchedule(beneficiary1);

        vm.stopPrank();
    }

    function test_RevokeSchedule_DoesNotChangeTotalOutstandingAllocation_WhenScheduleRevoked() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 totalOutstandingBeforeRevoke = tokenVesting.totalOutstandingAllocation();

        tokenVesting.revokeSchedule(beneficiary1);

        uint256 totalOutstandingAfterRevoke = tokenVesting.totalOutstandingAllocation();

        vm.stopPrank();

        assertEq(
            totalOutstandingAfterRevoke,
            totalOutstandingBeforeRevoke,
            "total outstanding allocation should not change after revocation"
        );
    }

    function test_RevokeSchedule_Reverts_WhenPaused() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        tokenVesting.pause();

        vm.expectRevert(Pausable.EnforcedPause.selector);

        tokenVesting.revokeSchedule(beneficiary1);

        vm.stopPrank();
    }

    function test_RevokeSchedule_RecordsZeroVestedAmount_WhenRevokedBeforeCliff() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 cliffEnd = START_TIME + CLIFF_DURATION;
        vm.warp(cliffEnd - 1);

        tokenVesting.revokeSchedule(beneficiary1);

        uint256 amountVestedAtRevocation = tokenVesting.getVestingSchedule(beneficiary1).amountVestedAtRevocation;

        vm.stopPrank();

        assertEq(amountVestedAtRevocation, 0, "amount vested at revocation should be zero before the cliff");
    }

    function test_RevokeSchedule_RecordsFullAllocation_WhenRevokedAfterVestingCompletion() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 vestingCompletionTime = START_TIME + VESTING_DURATION;
        vm.warp(vestingCompletionTime);

        tokenVesting.revokeSchedule(beneficiary1);

        uint256 amountVestedAtRevocation = tokenVesting.getVestingSchedule(beneficiary1).amountVestedAtRevocation;

        vm.stopPrank();

        assertEq(amountVestedAtRevocation, ALLOCATION, "amount vested at revocation should equal full allocation");
    }

    function test_RevokeSchedule_PreservesClaimedAmount_WhenPartiallyClaimedBeforeRevocation() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        uint256 claimedAmount = tokenVesting.claimVestedTokens(beneficiary1);

        uint256 amountVestedBeforeRevocation = tokenVesting.getVestedAmount(beneficiary1);

        tokenVesting.revokeSchedule(beneficiary1);

        vm.stopPrank();

        TokenVesting.VestingSchedule memory schedule = tokenVesting.getVestingSchedule(beneficiary1);

        assertEq(schedule.amountClaimed, claimedAmount, "amount claimed should remain unchanged after revocation");
        assertEq(
            schedule.amountVestedAtRevocation,
            amountVestedBeforeRevocation,
            "vested amount at revocation should match the amount vested before revocation"
        );
    }

    //////////////////////////
    /// claimVestedTokens ///
    ////////////////////////

    function test_ClaimVestedTokens_Reverts_WhenBeneficiaryDoesNotExist() public {
        vm.expectRevert(
            abi.encodeWithSelector(TokenVesting.TokenVesting__BeneficiaryDoesNotExist.selector, beneficiary1)
        );

        tokenVesting.claimVestedTokens(beneficiary1);
    }

    function test_ClaimVestedTokens_AllowsRevokedBeneficiary_ToClaimVestedAtRevocationAmount() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        tokenVesting.revokeSchedule(beneficiary1);

        uint256 vestingTokenBalanceBeforeTransfer = vestingToken.balanceOf(address(tokenVesting));
        uint256 revokedBeneficiaryBalanceBeforeTransfer = vestingToken.balanceOf(address(beneficiary1));

        tokenVesting.claimVestedTokens(beneficiary1);

        uint256 vestingTokenBalanceAfterTransfer = vestingToken.balanceOf(address(tokenVesting));
        uint256 revokedBeneficiaryBalanceAfterTransfer = vestingToken.balanceOf(address(beneficiary1));

        uint256 amountClaimed = (ALLOCATION * (midVestingTime - START_TIME)) / VESTING_DURATION;

        vm.stopPrank();

        assertEq(
            vestingTokenBalanceAfterTransfer,
            vestingTokenBalanceBeforeTransfer - amountClaimed,
            "contract vestingToken balance should decrease by amount claimed"
        );
        assertEq(
            revokedBeneficiaryBalanceAfterTransfer,
            revokedBeneficiaryBalanceBeforeTransfer + amountClaimed,
            "revoked beneficiary balance should increase by amount claimed"
        );
    }

    function test_ClaimVestedTokens_ReturnsCorrectAmount_WhenMidVesting() public {
        vm.prank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        uint256 fractionOfVested = (ALLOCATION * (midVestingTime - START_TIME)) / VESTING_DURATION;

        uint256 vestedAmountClaimed = tokenVesting.claimVestedTokens(beneficiary1);

        assertEq(fractionOfVested, vestedAmountClaimed, "claimVestedTokens should return correct vested fraction");
    }

    function test_ClaimVestedTokens_Reverts_WhenVestedTokensClaimedEqualsZero() public {
        vm.prank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        // attempting to claim before cliff expires - getVestedAmount() returns 0
        // already claimed is 0, so difference is 0
        uint256 cliffEnd = START_TIME + CLIFF_DURATION;
        vm.warp(cliffEnd - 1);

        vm.expectRevert(TokenVesting.TokenVesting__ZeroTokensToClaim.selector);

        tokenVesting.claimVestedTokens(beneficiary1);
    }

    function test_ClaimVestedTokens_UpdatesTotalOutstandingAllocation_WhenClaiming() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 totalOutstandingAllocationBeforeClaiming = tokenVesting.totalOutstandingAllocation();

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        tokenVesting.claimVestedTokens(beneficiary1);

        uint256 totalOutstandingAllocationAfterClaiming = tokenVesting.totalOutstandingAllocation();

        uint256 amountClaimed = (ALLOCATION * (midVestingTime - START_TIME)) / VESTING_DURATION;

        vm.stopPrank();

        assertEq(
            totalOutstandingAllocationAfterClaiming,
            totalOutstandingAllocationBeforeClaiming - amountClaimed,
            "total outstanding allocation should decrease by amount claimed"
        );
    }

    function test_ClaimVestedTokens_TransfersTokensToBeneficiary_WhenClaimingMidVesting() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        uint256 vestingTokenBalanceBeforeTransfer = vestingToken.balanceOf(address(tokenVesting));
        uint256 beneficiaryBalanceBeforeTransfer = vestingToken.balanceOf(address(beneficiary1));

        tokenVesting.claimVestedTokens(beneficiary1);

        uint256 vestingTokenBalanceAfterTransfer = vestingToken.balanceOf(address(tokenVesting));
        uint256 beneficiaryBalanceAfterTransfer = vestingToken.balanceOf(address(beneficiary1));

        uint256 amountClaimed = (ALLOCATION * (midVestingTime - START_TIME)) / VESTING_DURATION;

        vm.stopPrank();

        assertEq(
            vestingTokenBalanceAfterTransfer,
            vestingTokenBalanceBeforeTransfer - amountClaimed,
            "contract vestingToken balance should decrease by amount claimed"
        );
        assertEq(
            beneficiaryBalanceAfterTransfer,
            beneficiaryBalanceBeforeTransfer + amountClaimed,
            "beneficiary balance should increase by amount claimed"
        );
    }

    function test_ClaimVestedTokens_UpdatesAmountClaimed_WhenClaimingAtMidVesting() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        uint256 totalAmountClaimedBeforeBeneficiaryClaimed = tokenVesting.getVestingSchedule(beneficiary1).amountClaimed;

        tokenVesting.claimVestedTokens(beneficiary1);

        uint256 totalAmountClaimedAfterBeneficiaryClaimed = tokenVesting.getVestingSchedule(beneficiary1).amountClaimed;

        uint256 expectedClaimed = (ALLOCATION * (midVestingTime - START_TIME)) / VESTING_DURATION;

        vm.stopPrank();

        assertEq(
            totalAmountClaimedAfterBeneficiaryClaimed,
            totalAmountClaimedBeforeBeneficiaryClaimed + expectedClaimed,
            "amountClaimed should increase by claimed amount"
        );
    }

    function test_ClaimVestedTokens_DecreasesTotalOutstandingAllocation_WhenRevokedBeneficiaryClaims() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        tokenVesting.revokeSchedule(beneficiary1);

        uint256 totalOutstandingBeforeClaiming = tokenVesting.totalOutstandingAllocation();

        tokenVesting.claimVestedTokens(beneficiary1);

        uint256 totalOutstandingAfterClaiming = tokenVesting.totalOutstandingAllocation();

        uint256 expectedClaimed = (ALLOCATION * (midVestingTime - START_TIME)) / VESTING_DURATION;

        vm.stopPrank();

        assertEq(
            totalOutstandingAfterClaiming,
            totalOutstandingBeforeClaiming - expectedClaimed,
            "total outstanding allocation should decrease by claim amount when revoked beneficiary claims"
        );
    }

    function test_ClaimVestedTokens_EmitsTokensClaimedEvent_WhenVestedTokensClaimed() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        uint256 amountClaimed = (ALLOCATION * (midVestingTime - START_TIME)) / VESTING_DURATION;

        vm.expectEmit(true, false, false, true, address(tokenVesting));
        emit TokensClaimed(beneficiary1, amountClaimed);

        tokenVesting.claimVestedTokens(beneficiary1);

        vm.stopPrank();
    }

    function test_ClaimVestedTokens_ReturnsCorrectAmount_WhenClaimingAtCliff() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 claimAtCliffTime = START_TIME + CLIFF_DURATION;
        vm.warp(claimAtCliffTime);

        uint256 amountVestedAtCliff = (ALLOCATION * (claimAtCliffTime - START_TIME)) / VESTING_DURATION;

        uint256 vestedAmountToClaim = tokenVesting.claimVestedTokens(beneficiary1);

        vm.stopPrank();

        assertEq(
            amountVestedAtCliff,
            vestedAmountToClaim,
            "claimVestedTokens should return correct vested fraction when claiming exactly at cliff"
        );
    }

    function test_ClaimVestedTokens_ReturnsFullAllocation_WhenClaimingAtVestingCompletion() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 vestingCompletionTime = START_TIME + VESTING_DURATION;
        vm.warp(vestingCompletionTime);

        uint256 amountVestedAtCompletion = (ALLOCATION * (vestingCompletionTime - START_TIME)) / VESTING_DURATION;

        uint256 vestedAmountToClaim = tokenVesting.claimVestedTokens(beneficiary1);

        vm.stopPrank();

        assertEq(
            amountVestedAtCompletion,
            vestedAmountToClaim,
            "claimVestedTokens should return correct vested amount when claiming at vesting completion"
        );
    }

    function test_ClaimVestedTokens_Reverts_WhenClaimedAgainAtSameTimestamp() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        tokenVesting.claimVestedTokens(beneficiary1);

        vm.expectRevert(TokenVesting.TokenVesting__ZeroTokensToClaim.selector);

        tokenVesting.claimVestedTokens(beneficiary1);

        vm.stopPrank();
    }

    function test_ClaimVestedTokens_Succeeds_WhenPausedAndOwnershipRenounced() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        // 197.5 days / 365 days * 1000 tokens
        uint256 expectedClaimAmount = 541_095890410958904109;

        tokenVesting.pause();
        tokenVesting.renounceOwnership();

        vm.stopPrank();

        uint256 beneficiaryBalanceBeforeTransfer = vestingToken.balanceOf(beneficiary1);

        vm.prank(beneficiary1);
        uint256 vestedAmountToClaim = tokenVesting.claimVestedTokens(beneficiary1);

        uint256 beneficiaryBalanceAfterTransfer = vestingToken.balanceOf(beneficiary1);

        assertEq(
            vestedAmountToClaim,
            expectedClaimAmount,
            "claimVestedTokens should succeed when contract is paused and ownership has been renounced"
        );
        assertEq(
            beneficiaryBalanceAfterTransfer,
            beneficiaryBalanceBeforeTransfer + expectedClaimAmount,
            "beneficiary balance should increase by 541_095890410958904109"
        );
    }

    function test_ClaimVestedTokens_PaysImmediately_WhenStartIsBackdatedPastCliff() public {
        vm.warp(1_000_000_000);

        uint256 beneficiaryBalanceBeforeTransfer = vestingToken.balanceOf(beneficiary1);

        vm.prank(owner);
        // startTime: backdated by 73 days.  73 × 86,400 = 6,307,200 seconds. 1,000,000,000 − 6,307,200 = 993,692,800
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, 993_692_800, CLIFF_DURATION, VESTING_DURATION);

        vm.prank(beneficiary1);
        uint256 claimedAmount = tokenVesting.claimVestedTokens(beneficiary1);

        uint256 beneficiaryBalanceAfterTransfer = vestingToken.balanceOf(beneficiary1);

        assertEq(claimedAmount, 200e18, "backdated vestedAmount to claim after 73 days should equal 200e18");

        assertEq(
            beneficiaryBalanceAfterTransfer,
            beneficiaryBalanceBeforeTransfer + 200e18,
            "beneficiary balance should increase by 200e18"
        );
    }

    //////////////////////////////
    /// reclaimUnvestedTokens ///
    ////////////////////////////

    function test_ReclaimUnvestedTokens_Reverts_WhenBeneficiaryDoesNotExist() public {
        vm.startPrank(owner);

        vm.expectRevert(
            abi.encodeWithSelector(TokenVesting.TokenVesting__BeneficiaryDoesNotExist.selector, beneficiary1)
        );

        tokenVesting.reclaimUnvestedTokens(beneficiary1);

        vm.stopPrank();
    }

    function test_ReclaimUnvestedTokens_Reverts_WhenScheduleIsNotRevoked() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.expectRevert(TokenVesting.TokenVesting__ScheduleNotRevoked.selector);

        tokenVesting.reclaimUnvestedTokens(beneficiary1);

        vm.stopPrank();
    }

    function test_ReclaimUnvestedTokens_TransfersCorrectAmount_WhenRevokedAtMidVesting() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        tokenVesting.revokeSchedule(beneficiary1);

        uint256 expectedReclaimableAmount = tokenVesting.getVestingSchedule(beneficiary1).totalAllocation
            - tokenVesting.getVestingSchedule(beneficiary1).amountVestedAtRevocation;

        uint256 ownerTokenBalanceBeforeReclaim = vestingToken.balanceOf(address(owner));

        tokenVesting.reclaimUnvestedTokens(beneficiary1);

        uint256 ownerTokenBalanceAfterReclaim = vestingToken.balanceOf(address(owner));

        vm.stopPrank();

        assertEq(
            ownerTokenBalanceAfterReclaim,
            ownerTokenBalanceBeforeReclaim + expectedReclaimableAmount,
            "owner's token balance should increase by the expected reclaimable amount"
        );
    }

    function test_ReclaimUnvestedTokens_Reverts_WhenAmountToReclaimIsZero() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        // warp to 100% vested
        uint256 vestingPeriodEnd = START_TIME + VESTING_DURATION;
        vm.warp(vestingPeriodEnd);

        tokenVesting.revokeSchedule(beneficiary1);

        vm.expectRevert(TokenVesting.TokenVesting__NothingToReclaim.selector);

        tokenVesting.reclaimUnvestedTokens(beneficiary1);

        vm.stopPrank();
    }

    function test_ReclaimUnvestedTokens_Reverts_WhenUnvestedTokensAlreadyClaimed() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        tokenVesting.revokeSchedule(beneficiary1);

        tokenVesting.reclaimUnvestedTokens(beneficiary1);

        vm.expectRevert(TokenVesting.TokenVesting__UnvestedTokensAlreadyReclaimed.selector);

        tokenVesting.reclaimUnvestedTokens(beneficiary1);

        vm.stopPrank();
    }

    function test_ReclaimUnvestedTokens_EmitsUnvestedTokensReclaimedEvent_WhenReclaimingAtMidVesting() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        tokenVesting.revokeSchedule(beneficiary1);

        uint256 amountToReclaim = tokenVesting.getVestingSchedule(beneficiary1).totalAllocation
            - tokenVesting.getVestingSchedule(beneficiary1).amountVestedAtRevocation;

        vm.expectEmit(true, false, false, true, address(tokenVesting));
        emit UnvestedTokensReclaimed(beneficiary1, amountToReclaim);

        tokenVesting.reclaimUnvestedTokens(beneficiary1);

        vm.stopPrank();
    }

    function test_ReclaimUnvestedTokens_DecreasesTotalOutstandingAllocation_WhenUnvestedTokensReclaimed() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        uint256 totalOutstandingBeforeReclaiming = tokenVesting.totalOutstandingAllocation();

        tokenVesting.revokeSchedule(beneficiary1);

        uint256 amountToReclaim = tokenVesting.getVestingSchedule(beneficiary1).totalAllocation
            - tokenVesting.getVestingSchedule(beneficiary1).amountVestedAtRevocation;

        tokenVesting.reclaimUnvestedTokens(beneficiary1);

        uint256 totalOutstandingAfterReclaiming = tokenVesting.totalOutstandingAllocation();

        vm.stopPrank();

        assertEq(
            totalOutstandingAfterReclaiming,
            totalOutstandingBeforeReclaiming - amountToReclaim,
            "total outstanding allocation should decrease by reclaim amount"
        );
    }

    function test_ReclaimUnvestedTokens_Reverts_WhenPaused() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        tokenVesting.revokeSchedule(beneficiary1);

        tokenVesting.pause();

        vm.expectRevert(Pausable.EnforcedPause.selector);

        tokenVesting.reclaimUnvestedTokens(beneficiary1);

        vm.stopPrank();
    }

    /////////////////////////////
    /// withdrawExcessTokens ///
    ///////////////////////////

    function test_WithdrawExcessTokens_Reverts_WhenContractBalanceIsLessThanTotalOutstandingAllocation() public {
        vm.prank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 fundedAmount = 999e18;

        deal(address(vestingToken), address(tokenVesting), fundedAmount);

        vm.prank(owner);

        vm.expectRevert(TokenVesting.TokenVesting__ContractUnderfunded.selector);

        tokenVesting.withdrawExcessTokens();
    }

    function test_WithdrawExcessTokens_Reverts_WhenThereAreNoExcessTokensToWithdraw() public {
        uint256 exactAllocation = 1_000_000e18;

        vm.prank(owner);
        tokenVesting.addBeneficiary(beneficiary1, exactAllocation, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        assertEq(
            vestingToken.balanceOf(address(tokenVesting)),
            exactAllocation,
            "tokenVesting balance should equal the exact allocation"
        );

        assertEq(
            tokenVesting.totalOutstandingAllocation(),
            exactAllocation,
            "total outstanding allocation should equal the exact allocation"
        );

        vm.prank(owner);

        vm.expectRevert(TokenVesting.TokenVesting__NoExcessTokensToWithdraw.selector);

        tokenVesting.withdrawExcessTokens();
    }

    function test_WithdrawExcessTokens_TransfersExcessToOwner_WhenExcessExists() public {
        vm.prank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 contractBalanceBeforeWithdrawal = vestingToken.balanceOf(address(tokenVesting));

        uint256 outstandingAllocation = tokenVesting.totalOutstandingAllocation();

        uint256 excess = contractBalanceBeforeWithdrawal - outstandingAllocation;

        assertGt(excess, 0, "excess should be greater than zero");

        uint256 ownerBalanceBeforeWithdrawal = vestingToken.balanceOf(owner);

        vm.prank(owner);
        tokenVesting.withdrawExcessTokens();

        uint256 ownerBalanceAfterWithdrawal = vestingToken.balanceOf(owner);

        uint256 contractBalanceAfterWithdrawal = vestingToken.balanceOf(address(tokenVesting));

        assertEq(
            ownerBalanceAfterWithdrawal,
            ownerBalanceBeforeWithdrawal + excess,
            "owner balance should increase by excess amount"
        );

        assertEq(
            contractBalanceAfterWithdrawal,
            contractBalanceBeforeWithdrawal - excess,
            "contract balance should decrease by excess amount"
        );
    }

    function test_WithdrawExcessTokens_EmitsExcessTokensWithdrawn_WhenExcessWithdrawn() public {
        vm.prank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 contractBalanceBeforeWithdrawal = vestingToken.balanceOf(address(tokenVesting));
        uint256 outstandingAllocation = tokenVesting.totalOutstandingAllocation();

        uint256 excess = contractBalanceBeforeWithdrawal - outstandingAllocation;

        vm.prank(owner);

        vm.expectEmit(false, false, false, true);
        emit ExcessTokensWithdrawn(excess);

        tokenVesting.withdrawExcessTokens();
    }

    function test_WithdrawExcessTokens_WithdrawsUnsolicitedTokens_WhenSentDirectlyToContract() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 outstandingAllocationBefore = tokenVesting.totalOutstandingAllocation();

        uint256 additionalTokens = 100_000e18;
        deal(address(vestingToken), owner, additionalTokens);

        bool success = vestingToken.transfer(address(tokenVesting), additionalTokens);
        assertTrue(success, "token transfer should succeed");

        uint256 ownerBalanceBeforeWithdrawal = vestingToken.balanceOf(owner);
        uint256 expectedExcess = vestingToken.balanceOf(address(tokenVesting)) - outstandingAllocationBefore;

        tokenVesting.withdrawExcessTokens();

        uint256 outstandingAllocationAfter = tokenVesting.totalOutstandingAllocation();

        uint256 ownerBalanceAfterWithdrawal = vestingToken.balanceOf(owner);

        vm.stopPrank();

        assertEq(
            outstandingAllocationAfter, outstandingAllocationBefore, "outstanding allocation should remain unchanged"
        );

        assertGe(
            vestingToken.balanceOf(address(tokenVesting)),
            outstandingAllocationBefore,
            "contract should retain enough tokens to cover outstanding allocation"
        );

        assertEq(
            ownerBalanceAfterWithdrawal,
            ownerBalanceBeforeWithdrawal + expectedExcess,
            "owner should receive all excess tokens"
        );
    }

    function test_WithdrawExcessTokens_Works_WhenPaused() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 additionalTokens = 100_000e18;
        deal(address(vestingToken), owner, additionalTokens);

        bool success = vestingToken.transfer(address(tokenVesting), additionalTokens);
        assertTrue(success, "token transfer should succeed");

        tokenVesting.pause();

        uint256 outstandingAllocationBefore = tokenVesting.totalOutstandingAllocation();

        uint256 ownerBalanceBeforeWithdrawal = vestingToken.balanceOf(owner);
        uint256 expectedExcess = vestingToken.balanceOf(address(tokenVesting)) - outstandingAllocationBefore;

        tokenVesting.withdrawExcessTokens();

        uint256 ownerBalanceAfterWithdrawal = vestingToken.balanceOf(owner);

        vm.stopPrank();

        assertEq(
            ownerBalanceAfterWithdrawal,
            ownerBalanceBeforeWithdrawal + expectedExcess,
            "owner should receive all excess tokens when contract is paused"
        );
    }

    ///////////////////////////
    /// hasVestingSchedule ///
    /////////////////////////

    function test_HasVestingSchedule_ReturnsTrue_WhenBeneficiaryExists() public {
        vm.prank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        assertTrue(tokenVesting.hasVestingSchedule(beneficiary1), "function should return true");
    }

    function test_HasVestingSchedule_ReturnsFalse_WhenBeneficiaryDoesNotExist() public view {
        assertFalse(tokenVesting.hasVestingSchedule(beneficiary1), "function should return false");
    }

    function test_HasVestingSchedule_ReturnsFalse_WhenBeneficiaryIsZeroAddress() public view {
        assertFalse(tokenVesting.hasVestingSchedule(address(0)));
    }

    ///////////////////////////
    /// getClaimableAmount ///
    /////////////////////////

    function test_GetClaimableAmount_ReturnsZero_WhenBeneficiaryIsZeroAddress() public view {
        uint256 claimableAmount = tokenVesting.getClaimableAmount(address(0));
        assertEq(claimableAmount, 0, "getClaimableAmount should return 0 for the zero address");
    }

    function test_GetClaimableAmount_ReturnsZero_WhenBeneficiaryDoesNotExist() public view {
        uint256 claimableAmount = tokenVesting.getClaimableAmount(beneficiary1);
        assertEq(claimableAmount, 0, "getClaimableAmount should return 0 when beneficiary does not exist");
    }

    function test_GetClaimableAmount_ReturnsZero_BeforeCliffEnds() public {
        vm.prank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 cliffEnd = START_TIME + CLIFF_DURATION;
        vm.warp(cliffEnd - 1);

        uint256 claimableAmount = tokenVesting.getClaimableAmount(beneficiary1);
        assertEq(claimableAmount, 0, "getClaimableAmount should return 0 when cliff has not expired");
    }

    function test_GetClaimableAmount_ReturnsCorrectAmount_WhenMidVesting() public {
        vm.prank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        uint256 fractionOfVested = (ALLOCATION * (midVestingTime - START_TIME)) / VESTING_DURATION;
        uint256 claimableAmount = tokenVesting.getClaimableAmount(beneficiary1);

        assertEq(
            fractionOfVested,
            claimableAmount,
            "getClaimableAmount should return correct vested fraction amount at mid-vesting"
        );
    }

    function test_GetClaimableAmount_ReturnsOnlyUnclaimedAmount_AfterPartialClaim() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        uint256 firstClaimAmount = tokenVesting.getClaimableAmount(beneficiary1);

        tokenVesting.claimVestedTokens(beneficiary1);

        uint256 secondClaimTime = midVestingTime + 10 days;
        vm.warp(secondClaimTime);

        uint256 totalVestedAtSecondClaimTime = (ALLOCATION * (secondClaimTime - START_TIME)) / VESTING_DURATION;

        uint256 expectedClaimableAmount = totalVestedAtSecondClaimTime - firstClaimAmount;

        uint256 actualClaimableAmount = tokenVesting.getClaimableAmount(beneficiary1);

        vm.stopPrank();

        assertEq(
            actualClaimableAmount, expectedClaimableAmount, "claimable amount should exclude previously claimed tokens"
        );
    }

    function test_GetClaimableAmount_ReturnsRecordedVestedAmount_AfterScheduleRevoked() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        uint256 claimAmountBeforeRevoke = tokenVesting.getClaimableAmount(beneficiary1);

        tokenVesting.revokeSchedule(beneficiary1);

        uint256 claimAmountAfterRevoke = tokenVesting.getClaimableAmount(beneficiary1);

        vm.stopPrank();

        assertEq(
            claimAmountAfterRevoke,
            claimAmountBeforeRevoke,
            "claimable amount should return vested amount pre-revocation"
        );
    }

    function test_GetClaimableAmount_ReturnsZero_AfterAllVestedTokensClaimed() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.warp(START_TIME + VESTING_DURATION + 10 days);

        tokenVesting.claimVestedTokens(beneficiary1);

        uint256 claimableAmount = tokenVesting.getClaimableAmount(beneficiary1);

        vm.stopPrank();

        assertEq(claimableAmount, 0, "claimable amount should be 0 after all vested tokens have been claimed");
    }

    ///////////////////////////////
    /// getRemainingAllocation ///
    /////////////////////////////

    function test_GetRemainingAllocation_ReturnsZero_WhenBeneficiaryIsZeroAddress() public view {
        uint256 remainingAllocation = tokenVesting.getRemainingAllocation(address(0));
        assertEq(remainingAllocation, 0, "getRemainingAllocation should return 0 for the zero address");
    }

    function test_GetRemainingAllocation_ReturnsZero_WhenBeneficiaryDoesNotExist() public view {
        uint256 remainingAllocation = tokenVesting.getRemainingAllocation(beneficiary1);
        assertEq(remainingAllocation, 0, "getRemainingAllocation should return 0 when beneficiary does not exist");
    }

    function test_GetRemainingAllocation_ReturnsFullAllocation_BeforeAnyClaim() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 allocationBeforeClaim = tokenVesting.getRemainingAllocation(beneficiary1);

        vm.stopPrank();

        assertEq(allocationBeforeClaim, ALLOCATION);
    }

    function test_GetRemainingAllocation_ReturnsReducedAllocation_AfterPartialClaim() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        uint256 midVestingTime = START_TIME + CLIFF_DURATION + ((VESTING_DURATION - CLIFF_DURATION) / 2);
        vm.warp(midVestingTime);

        uint256 allocationBeforeClaim = tokenVesting.getRemainingAllocation(beneficiary1);

        tokenVesting.claimVestedTokens(beneficiary1);

        uint256 totalAllocationAtMidVesting = (ALLOCATION * (midVestingTime - START_TIME)) / VESTING_DURATION;

        uint256 remainingAllocationAfterPartialClaim = allocationBeforeClaim - totalAllocationAtMidVesting;

        uint256 allocationAfterClaim = tokenVesting.getRemainingAllocation(beneficiary1);

        vm.stopPrank();

        assertEq(
            allocationAfterClaim,
            remainingAllocationAfterPartialClaim,
            "remaining allocation should decrease by the claimed amount"
        );
    }

    function test_GetRemainingAllocation_ReturnsZero_AfterFullAllocationIsClaimed() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.warp(START_TIME + VESTING_DURATION + 10 days);

        tokenVesting.claimVestedTokens(beneficiary1);

        uint256 remainingAllocation = tokenVesting.getRemainingAllocation(beneficiary1);

        vm.stopPrank();

        assertEq(
            remainingAllocation, 0, "remaining allocation amount should be 0 after all vested tokens have been claimed"
        );
    }

    function test_GetRemainingAllocation_ReturnsOnlyVestedAmount_WhenScheduleRevoked() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        // START_TIME + 73 days = 1,000,000 + 6,307,200
        vm.warp(7_307_200);

        tokenVesting.revokeSchedule(beneficiary1);

        vm.stopPrank();

        assertEq(
            tokenVesting.getRemainingAllocation(beneficiary1),
            200e18,
            "beneficiary's remaining allocation should equal 200e18 (amount vested after 73 days)"
        );
    }

    function test_GetRemainingAllocation_ReturnsUnclaimedVestedAmount_WhenRevokedAfterPartialClaim() public {
        vm.startPrank(owner);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        // START_TIME + 73 days = 1,000,000 + 6,307,200
        vm.warp(7_307_200);
        tokenVesting.claimVestedTokens(beneficiary1);

        // warp to day 146 = 1,000,000 + 12,614,400
        vm.warp(13_614_400);
        tokenVesting.revokeSchedule(beneficiary1);

        vm.stopPrank();

        // 400 vested - 200 claimed = 200
        assertEq(
            tokenVesting.getRemainingAllocation(beneficiary1),
            200e18,
            "beneficiary's remaining allocation should equal 200e18 after partial claim"
        );
    }

    /////////////////////////
    /// transferOwnership ///
    ////////////////////////

    function test_TransferOwnership_KeepsCurrentOwner_WhenNewOwnerHasNotAccepted() public {
        vm.prank(owner);
        tokenVesting.transferOwnership(pendingOwner);

        assertEq(tokenVesting.owner(), owner, "owner should not change until the new owner accepts");

        assertEq(tokenVesting.pendingOwner(), pendingOwner, "new owner should be recorded as pending");
    }

    function test_AcceptOwnership_TransfersOwnership_WhenCalledByPendingOwner() public {
        vm.prank(owner);
        tokenVesting.transferOwnership(pendingOwner);

        vm.prank(pendingOwner);
        tokenVesting.acceptOwnership();

        assertEq(tokenVesting.owner(), pendingOwner, "pending owner should become owner after accepting");

        assertEq(tokenVesting.pendingOwner(), address(0), "pending owner should be cleared after accepting");
    }

    //////////////////////
    /// pause/unpause ///
    /////////////////////

    function test_Pause_SetsPausedStateToTrue_WhenCalledByOwner() public {
        vm.prank(owner);

        tokenVesting.pause();

        assertTrue(tokenVesting.paused(), "contract should be paused");
    }

    function test_Unpause_SetsPausedStateToFalse_WhenCalledByOwner() public {
        vm.prank(owner);
        tokenVesting.pause();

        vm.prank(owner);
        tokenVesting.unpause();

        assertFalse(tokenVesting.paused(), "contract should be unpaused");
    }

    function test_Pause_Reverts_WhenAlreadyPaused() public {
        vm.prank(owner);
        tokenVesting.pause();

        vm.prank(owner);

        vm.expectRevert(Pausable.EnforcedPause.selector);

        tokenVesting.pause();
    }

    function test_Unpause_Reverts_WhenContractIsNotPaused() public {
        vm.prank(owner);

        vm.expectRevert(Pausable.ExpectedPause.selector);

        tokenVesting.unpause();
    }

    function test_Pause_Reverts_WhenCalledByNonOwner() public {
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, nonOwner));

        vm.prank(nonOwner);

        tokenVesting.pause();
    }

    function test_Unpause_Reverts_WhenCalledByNonOwner() public {
        vm.prank(owner);
        tokenVesting.pause();

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, nonOwner));

        vm.prank(nonOwner);

        tokenVesting.unpause();
    }
}
