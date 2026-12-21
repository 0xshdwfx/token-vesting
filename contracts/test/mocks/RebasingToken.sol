// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract RebasingToken is ERC20 {
    constructor() ERC20("Rebasing Token", "RT") {
        _mint(msg.sender, 1_000_000e18);
    }

    function simulateNegativeRebase(address account, uint256 amount) external {
        _burn(account, amount);
    }

    function simulatePositiveRebase(address account, uint256 amount) external {
        _mint(account, amount);
    }
}
