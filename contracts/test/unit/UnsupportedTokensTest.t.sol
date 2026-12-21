// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {FeeOnTransferToken} from "../mocks/FeeOnTransferToken.sol";
import {TokenVesting} from "../../src/TokenVesting.sol";
import {RebasingToken} from "../mocks/RebasingToken.sol";
import {IERC20Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";

contract UnsupportedTokensTest is Test {
    FeeOnTransferToken public feeOnTransferToken;
    TokenVesting public feeTokenVesting;
    RebasingToken public rebasingToken;
    TokenVesting public rebasingTokenVesting;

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
        feeTokenVesting = new TokenVesting(address(feeOnTransferToken));
        rebasingToken = new RebasingToken();
        rebasingTokenVesting = new TokenVesting(address(rebasingToken));

        vm.stopPrank();
    }

    function test_AddBeneficiary_Reverts_WhenFeeTokenLeavesContractUnderfunded() public {
        vm.startPrank(owner);

        bool success = feeOnTransferToken.transfer(address(feeTokenVesting), ALLOCATION);
        assertTrue(success, "token transfer should succeed");

        assertEq(
            feeOnTransferToken.balanceOf(address(feeTokenVesting)),
            990e18,
            "feeTokenVesting balance should equal 990e18"
        );

        vm.expectRevert(TokenVesting.TokenVesting__InsufficientFunding.selector);
        feeTokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.stopPrank();
    }

    function test_ClaimVestedTokens_BeneficiaryReceivesLessThanClaimed_WhenTokenChargesFee() public {
        vm.startPrank(owner);

        bool success = feeOnTransferToken.transfer(address(feeTokenVesting), 1100e18);
        assertTrue(success, "token transfer should succeed");

        feeTokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        vm.stopPrank();

        vm.warp(7_307_200);

        vm.prank(beneficiary1);
        feeTokenVesting.claimVestedTokens(beneficiary1);

        assertEq(feeOnTransferToken.balanceOf(beneficiary1), 198e18, "beneficiary's token balance should equal 198e18");

        assertEq(
            feeTokenVesting.getVestingSchedule(beneficiary1).amountClaimed,
            200e18,
            "beneficiary's amount claimed should equal 200e18"
        );
    }

    function test_ClaimVestedTokens_Reverts_WhenNegativeRebaseLeavesContractUnderfunded() public {
        vm.startPrank(owner);

        bool success = rebasingToken.transfer(address(rebasingTokenVesting), ALLOCATION);
        assertTrue(success, "token transfer should succeed");

        rebasingTokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        rebasingToken.simulateNegativeRebase(address(rebasingTokenVesting), 100e18);

        vm.stopPrank();

        vm.warp(32_536_000);

        vm.prank(beneficiary1);

        vm.expectRevert(
            abi.encodeWithSelector(
                IERC20Errors.ERC20InsufficientBalance.selector, address(rebasingTokenVesting), 900e18, 1000e18
            )
        );
        rebasingTokenVesting.claimVestedTokens(beneficiary1);
    }

    function test_WithdrawExcessTokens_SendsRebaseYieldToOwner_WhenPositiveRebase() public {
        vm.startPrank(owner);

        bool success = rebasingToken.transfer(address(rebasingTokenVesting), ALLOCATION);
        assertTrue(success, "token transfer should succeed");

        rebasingTokenVesting.addBeneficiary(beneficiary1, ALLOCATION, START_TIME, CLIFF_DURATION, VESTING_DURATION);

        rebasingToken.simulatePositiveRebase(address(rebasingTokenVesting), 100e18);

        vm.stopPrank();

        vm.warp(32_536_000);

        vm.prank(beneficiary1);
        rebasingTokenVesting.claimVestedTokens(beneficiary1);

        vm.prank(owner);
        rebasingTokenVesting.withdrawExcessTokens();

        uint256 ownerBalanceAfterExcessWithdrawal = rebasingToken.balanceOf(owner);

        assertEq(
            ownerBalanceAfterExcessWithdrawal,
            999_000e18 + 100e18, // ownerBalanceAfterTransfer + withdrawn excess tokens
            "owner balance should increase by 100e18 and total 999_100e18"
        );

        assertEq(
            rebasingToken.balanceOf(beneficiary1),
            1000e18,
            "beneficiary's token balance should equal 1000e18. Rebase yield of 100e18 is not passed to them but instead to owner"
        );
    }
}
