// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {Test, console2} from "forge-std/Test.sol";
import {MyGovernor} from "../src/MyGovernor.sol";
import {Box} from "../src/Box.sol";
import {TimeLock} from "../src/TimeLock.sol";
import {GovToken} from "../src/GovToken.sol";

contract MyGovernorTest is Test {
    MyGovernor governor;
    Box box;
    TimeLock timeLock;
    GovToken govToken;

    uint256 public constant MIN_DELAY = 3600 seconds; // 1 hour - after a vote passes, you have 1 hour before you can enact
    uint256 public constant QUORUM_PERCENTAGE = 4; // Need 4% of voters to pass
    uint256 public constant VOTING_PERIOD = 50400; // This is how long voting lasts
    uint256 public constant VOTING_DELAY = 1; // How many blocks till a proposal vote becomes active

    //address public user = makeAddr("user");
    address public user = address(1);
    uint256 public constant INITIAL_SUPPLY = 100 ether;

    address[] proposers; //array blank means anyone can propose
    address[] executors;

    bytes[] functionCalls;
    address[] addressesToCall;
    uint256[] values;

    function setUp() public {
        govToken = new GovToken(user, INITIAL_SUPPLY);

        vm.startPrank(user);
        govToken.delegate(user); //delegate those 100 token voting power to user

        timeLock = new TimeLock(MIN_DELAY, proposers, executors, user);

        governor = new MyGovernor(govToken, timeLock);

        bytes32 proposersRole = timeLock.PROPOSER_ROLE();
        bytes32 executorsRole = timeLock.EXECUTOR_ROLE();
        bytes32 adminRole = timeLock.DEFAULT_ADMIN_ROLE();

        timeLock.grantRole(proposersRole, address(governor));
        timeLock.grantRole(executorsRole, address(0)); //anybody can execute a passed proposal
        timeLock.revokeRole(adminRole, address(this));

        vm.stopPrank();

        box = new Box();
        box.transferOwnership(address(timeLock));
    }

    function test_CantUpdateBoxWithoutGovernance() public {
        vm.expectRevert();
        box.store(1);
    }

    function testGovernanceUpdatesBox() public {
        uint256 valueToStore = 777;
        string memory description = "Store 1 in Box";
        bytes memory encodedFunctionCall = abi.encodeWithSignature(
            "store(uint256)",
            valueToStore
        );
        addressesToCall.push(address(box));
        values.push(0);
        functionCalls.push(encodedFunctionCall);
        // 1. Propose to the DAO
        uint256 proposalId = governor.propose(
            addressesToCall,
            values,
            functionCalls,
            description
        );

        console2.log("Proposal State:", uint256(governor.state(proposalId))); //Pending, 0
        assertEq(uint256(governor.state(proposalId)), 0);
        // governor.proposalSnapshot(proposalId)
        // governor.proposalDeadline(proposalId)

        vm.warp(block.timestamp + MIN_DELAY + 1);
        vm.roll(block.number + MIN_DELAY + 1);

        console2.log("Proposal State:", uint256(governor.state(proposalId))); //Active, 1
        assertEq(uint256(governor.state(proposalId)), 1);

        // 2. Vote
        string memory reason = "I like a do da cha cha";
        // 0 = Against, 1 = For, 2 = Abstain for this example
        uint8 voteWay = 1;
        vm.prank(user);
        governor.castVoteWithReason(proposalId, voteWay, reason);

        vm.warp(block.timestamp + VOTING_PERIOD + 1);
        vm.roll(block.number + VOTING_PERIOD + 1);

        console2.log("Proposal State:", uint256(governor.state(proposalId))); //Succeeded, 4
        assertEq(uint256(governor.state(proposalId)), 4);
        // 3. Queue
        bytes32 descriptionHash = keccak256(abi.encodePacked(description));
        governor.queue(addressesToCall, values, functionCalls, descriptionHash);

        vm.warp(block.timestamp + MIN_DELAY + 1);
        vm.roll(block.number + MIN_DELAY + 1);

        console2.log("Proposal State:", uint256(governor.state(proposalId))); //Queued, 5
        assertEq(uint256(governor.state(proposalId)), 5);
        // 4. Execute
        governor.execute(
            addressesToCall,
            values,
            functionCalls,
            descriptionHash
        );
        console2.log("Proposal State:", uint256(governor.state(proposalId))); //Executed, 7
        assertEq(uint256(governor.state(proposalId)), 7);
        assert(box.getNumber() == valueToStore);
    }
}
