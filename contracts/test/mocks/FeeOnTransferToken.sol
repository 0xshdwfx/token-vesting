// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract FeeOnTransferToken is ERC20 {
    address public feeRecipient;
    uint256 public constant FEE_BPS = 100; // 1% (100 / 10,000)

    error FeeOnTransferToken__InvalidFeeRecipient();

    constructor(address _feeRecipient) ERC20("Fee on transfer token", "FOTT") {
        if (_feeRecipient == address(0)) revert FeeOnTransferToken__InvalidFeeRecipient();
        feeRecipient = _feeRecipient;
        _mint(msg.sender, 1_000_000e18);
    }

    function _update(address from, address to, uint256 value) internal override {
        if (from != address(0) && to != address(0) && from != feeRecipient && to != feeRecipient) {
            uint256 fee = (value * FEE_BPS) / 10_000;
            uint256 amountAfterFee = value - fee;

            super._update(from, feeRecipient, fee);
            super._update(from, to, amountAfterFee);
        } else {
            super._update(from, to, value);
        }
    }
}
