// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {FeeOnTransferToken} from "../mocks/FeeOnTransferToken.sol";
import {TokenVesting} from "../../src/TokenVesting.sol";

contract UnsupportedTokensTest is Test {
    FeeOnTransferToken public feeOnTransferToken;
    TokenVesting public tokenVesting;

    address public owner = makeAddr("owner");
    address public feeRecipient = makeAddr("feeRecipient");
    address public beneficiary1 = makeAddr("beneficiary1");

    uint256 public constant ALLOCATION = 1000e18;
    uint256 public constant START_TIME = 1_000_000;
    uint256 public constant CLIFF_DURATION = 30 days;
    uint256 public constant VESTING_DURATION = 365 days;

    function setUp() public {
        vm.startPrank(owner);
        feeOnTransferToken = new FeeOnTransferToken(feeRecipient);

        tokenVesting = new TokenVesting(address(feeOnTransferToken));

        vm.stopPrank();
    }

    function test_AddBeneficiary_Reverts_WhenFeeTokenLeavesContractUnderfunded() public {
        vm.startPrank(owner);

        bool success = feeOnTransferToken.transfer(address(tokenVesting), ALLOCATION);
        assertTrue(success, "token transfer should succeed");

        assertEq(
            feeOnTransferToken.balanceOf(address(tokenVesting)), 990e18, "tokenVesting balance should equal 990e18"
        );

        vm.expectRevert(TokenVesting.TokenVesting__InsufficientFunding.selector);
        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.stopPrank();
    }

    function test_ClaimVestedTokens_BeneficiaryReceivesLessThanClaimed_WhenTokenChargesFee() public {
        vm.startPrank(owner);

        bool success = feeOnTransferToken.transfer(address(tokenVesting), 1100e18);
        assertTrue(success, "token transfer should succeed");

        tokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.stopPrank();

        vm.warp(7_307_200);

        vm.prank(beneficiary1);
        tokenVesting.claimVestedTokens(beneficiary1);

        assertEq(feeOnTransferToken.balanceOf(beneficiary1), 198e18, "beneficiary's token balance should equal 198e18");

        assertEq(
            tokenVesting.getVestingSchedule(beneficiary1).amountClaimed,
            200e18,
            "beneficiary's amount claimed should equal 200e18"
        );
    }
}
