// SPDX-License-Identifier: AGPL-3.0-or-later
pragma solidity >=0.8.0;

import "./IntegrationBase.t.sol";

import { ArbitrumBridgeTesting } from "src/testing/bridges/ArbitrumBridgeTesting.sol";
import { ArbitrumForwarder }     from "src/forwarders/ArbitrumForwarder.sol";
import { ArbitrumReceiver }      from "src/receivers/ArbitrumReceiver.sol";

interface IArbitrumBridge {
    function activeOutbox() external view returns (address);
}

interface IOutbox {
    function l2ToL1Sender() external view returns (address);
}

contract L2ToL1SenderRecorder {

    IArbitrumBridge public immutable bridge;

    address public l2Sender;
    uint256 public count;

    constructor(address _bridge) {
        bridge = IArbitrumBridge(_bridge);
    }

    function record() external {
        require(msg.sender == address(bridge), "only-bridge");

        l2Sender = IOutbox(bridge.activeOutbox()).l2ToL1Sender();
        count++;
    }

}

contract ArbitrumIntegrationTest is IntegrationBaseTest {

    using ArbitrumBridgeTesting for *;
    using DomainHelpers         for *;

    function initBaseContracts(Domain memory _destination) internal override {
        super.initBaseContracts(_destination);

        // Needed for arbitrum cross-chain messages
        deal(sourceAuthority, 100 ether);
        deal(randomAddress,   100 ether);
    }

    // Use Arbitrum One for failure test as the code logic is the same

    function test_invalidSourceAuthority() public {
        initBaseContracts(getChain("arbitrum_one").createFork());

        destination.selectFork();
        vm.expectRevert("ArbitrumReceiver/invalid-l1Authority");
        vm.prank(randomAddress);
        MessageOrdering(destinationReceiver).push(1);
    }

    function test_arbitrumOne() public {
        runCrossChainTests(getChain("arbitrum_one").createFork());
    }

    function test_arbitrumNova() public {
        runCrossChainTests(getChain("arbitrum_nova").createFork());
    }

    function test_robinhoodChain() public {
        runCrossChainTests(getChain("robinhood_chain").createFork());
    }

    function test_l2ToL1Sender() public {
        initBaseContracts(getChain("arbitrum_one").createFork());

        ( address underlyingBridge, ) = abi.decode(bridge.extraData, (address, address));
        L2ToL1SenderRecorder recorder = new L2ToL1SenderRecorder(underlyingBridge);

        destination.selectFork();
        vm.prank(destinationAuthority);
        ArbitrumForwarder.sendMessageL2toL1(
            address(recorder),
            abi.encodeCall(L2ToL1SenderRecorder.record, ())
        );

        relayDestinationToSource();

        assertEq(recorder.count(),    1);
        assertEq(recorder.l2Sender(), destinationAuthority);
    }

    function initSourceReceiver() internal override pure returns (address) {
        return address(0);
    }

    function initDestinationReceiver() internal override returns (address) {
        return address(new ArbitrumReceiver(sourceAuthority, address(moDestination)));
    }

    function initBridgeTesting() internal override returns (Bridge memory) {
        return ArbitrumBridgeTesting.createNativeBridge(source, destination);
    }

    function queueSourceToDestination(bytes memory message) internal override {
        ArbitrumForwarder.sendMessageL1toL2(
            bridge.sourceCrossChainMessenger,
            destinationReceiver,
            message,
            100000,
            1 gwei,
            block.basefee + 10 gwei
        );
    }

    function queueDestinationToSource(bytes memory message) internal override {
        ArbitrumForwarder.sendMessageL2toL1(
            address(moSource),  // No receiver so send directly to the message ordering contract
            message
        );
    }

    function relaySourceToDestination() internal override {
        bridge.relayMessagesToDestination(true);
    }

    function relayDestinationToSource() internal override {
        bridge.relayMessagesToSource(true);
    }

}
