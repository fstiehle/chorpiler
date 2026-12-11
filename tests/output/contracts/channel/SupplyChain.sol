//SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "hardhat/console.sol";

interface IChannelRoot {
  // TODO: Variable Packing
  // Registered State Channels
  struct Channel {
    bytes32 instanceID;
    address[] participants;
    address resolveContract;
  }

  // Submitted Proof
  struct Proof {
    bytes32 channelID;
    bytes[] signatures;
    uint version;
    bytes32 stateHash;
    bytes32 OP_RETURN;
  }

 /*
  Registers a new channel, its resolve contract address, and participating participants.
  */
  function register(Channel calldata _channel) external;
  function verify(Proof calldata _step) external view returns (bool);
}

interface IProcessInstance {
  // State of a process instance (these change as the process progresses)
  struct InstanceState {
    uint tokenState;
  }

  // Encapsulating static instance data (need not to be signed)
  struct InstanceData {
    address[5] participants;
    InstanceState state;
    uint disputeMadeAtUNIX;
    uint version; // state channel version index
  }
}

interface IChannelResolver {
  // A step can be submitted to start a dispute or as final state
  struct Step {
    bytes32 instanceID;
    uint newVersion;
    IProcessInstance.InstanceState newState;
    bytes[] signatures;
    bytes32 OP_RETURN;
  }

  function instance(uint _nonce, address[5] memory participants) external returns (bytes32);
  function submit(bytes32 _channelID, Step calldata _step) external;
  function enact(bytes32 _instanceID, uint id) external;
  function getInstanceData(bytes32 _instanceID) external view returns (IProcessInstance.InstanceData memory);
  function getTokenState(bytes32 _instanceID) external view returns (uint);
}

IChannelRoot constant Channel_Root = IChannelRoot(0x5FbDB2315678afecb367f032d93F642f64180aa3);

contract SupplyChain is IChannelResolver {
  uint public immutable disputeWindowInUNIX = 86400;

  mapping(bytes32 => IProcessInstance.InstanceData) private instanceData;
  event Task(uint id);

  function instance(uint _nonce, address[5] memory _participants) external returns (bytes32) {
    bytes32 id = keccak256(
      abi.encode(
        _nonce,
        _participants
      )
    );
    // write to channel if id doesn't exist yet
    require(
      instanceData[id].state.tokenState == 0,
      "instance already exists"
    );
    instanceData[id] = IProcessInstance.InstanceData({
      disputeMadeAtUNIX: 0,
      version: 0,
      participants: _participants,
      state: IProcessInstance.InstanceState({
        tokenState: 1    })
    });
    console.log("SupplyChain: new instance registered with ID (see below)"); console.logBytes32(id);
    return id;
  }

  /**
   * Trigger new dispute or submit new state to elapse current dispute state
   * @param _step Last unanimously signed step, or empty step if process is stuck in start event
   */
   function submit(bytes32 _channelID, Step calldata _step) external {
    uint _disputeMadeAtUNIX = instanceData[_step.instanceID].disputeMadeAtUNIX;
    if (0 == _step.newVersion && 0 == _disputeMadeAtUNIX) {
      // stuck in start event
      instanceData[_step.instanceID].disputeMadeAtUNIX = block.timestamp;
      console.log("SupplyChain: new dispute (stuck in start event) registered with channelID");
      console.logBytes32(_channelID);
    }
    else {
      if (checkStep(_channelID, _step)) {
        if (0 == _disputeMadeAtUNIX) {
          // new dispute or final state
          if (_step.newState.tokenState != 0) {
            // new dispute with state submission
            instanceData[_step.instanceID].disputeMadeAtUNIX = block.timestamp;
          }
          instanceData[_step.instanceID].version = _step.newVersion;
          instanceData[_step.instanceID].state = _step.newState;
        } else if (_disputeMadeAtUNIX + disputeWindowInUNIX >= block.timestamp) {
          // submission to existing dispute
          instanceData[_step.instanceID].state = _step.newState;
          instanceData[_step.instanceID].version = _step.newVersion;
        }
        console.log("SupplyChain: new dispute registered with channelID");
        console.logBytes32(_channelID);
      }
    }
  }

  function checkStep(bytes32 _channelID, Step calldata _step) private view returns (bool) {
    // Check that step is higher than previously recorded steps
    if (instanceData[_step.instanceID].version >= _step.newVersion) {
      return false;
    }

    return Channel_Root.verify(IChannelRoot.Proof({
      channelID: _channelID,
      signatures: _step.signatures,
      version: _step.newVersion,
      stateHash: keccak256(abi.encode(_step.newState)),
      OP_RETURN: _step.OP_RETURN
    }));
  }

  function getTokenState(bytes32 instanceID) external view returns (uint) {
    return instanceData[instanceID].state.tokenState;
  }

  function getInstanceData(bytes32 _instanceID) external view returns (IProcessInstance.InstanceData memory) {
    return instanceData[_instanceID];
  }

  function enact(bytes32 instanceID, uint id) external {
    uint _disputeMadeAtUNIX = instanceData[instanceID].disputeMadeAtUNIX;
    require(_disputeMadeAtUNIX != 0 && _disputeMadeAtUNIX + disputeWindowInUNIX < block.timestamp, "No elapsed dispute");
    
    uint _tokenState = instanceData[instanceID].state.tokenState;
    
    console.log(
      "SupplyChain: current token state is %d, sender %s trying to execute task %d",
      _tokenState,
      msg.sender,
      id
    );
    
    while(_tokenState != 0) {
      if (_tokenState & 1 == 1) {
        // <--- ChoreographyTask_0fs2cuu Order Goods --->
        if (1 == id && msg.sender == instanceData[instanceID].participants[0]) {
          // <--- custom code for task here --->
          _tokenState &= ~uint(1);
          _tokenState |= 2;
          emit Task(1);
          id = 0;
          continue;
        }
      }
      if (_tokenState & 2 == 2) {
        // <--- ChoreographyTask_006cwga Place Order for Supplies --->
        if (2 == id && msg.sender == instanceData[instanceID].participants[4]) {
          // <--- custom code for task here --->
          _tokenState &= ~uint(2);
          _tokenState |= 12;
          emit Task(2);
          id = 0;
          continue;
        }
      }
      if (_tokenState & 4 == 4) {
        // <--- ChoreographyTask_1cx0lht Forward Order for Supplies --->
        if (3 == id && msg.sender == instanceData[instanceID].participants[1]) {
          // <--- custom code for task here --->
          _tokenState &= ~uint(4);
          _tokenState |= 16;
          emit Task(3);
          id = 0;
          continue;
        }
      }
      if (_tokenState & 8 == 8) {
        // <--- ChoreographyTask_1lvykr0 Place Order for Transport --->
        if (4 == id && msg.sender == instanceData[instanceID].participants[1]) {
          // <--- custom code for task here --->
          _tokenState &= ~uint(8);
          _tokenState |= 32;
          emit Task(4);
          id = 0;
          continue;
        }
      }
      if (_tokenState & 48 == 48) {
        // <--- ChoreographyTask_16xqypd Request Details --->
        if (5 == id && msg.sender == instanceData[instanceID].participants[3]) {
          // <--- custom code for task here --->
          _tokenState &= ~uint(48);
          _tokenState |= 64;
          emit Task(5);
          id = 0;
          continue;
        }
      }
      if (_tokenState & 64 == 64) {
        // <--- ChoreographyTask_0uqv9gl Provide Details --->
        if (6 == id && msg.sender == instanceData[instanceID].participants[2]) {
          // <--- custom code for task here --->
          _tokenState &= ~uint(64);
          _tokenState |= 128;
          emit Task(6);
          id = 0;
          continue;
        }
      }
      if (_tokenState & 128 == 128) {
        // <--- ChoreographyTask_1pt59s6 Send Waybill --->
        if (7 == id && msg.sender == instanceData[instanceID].participants[2]) {
          // <--- custom code for task here --->
          _tokenState &= ~uint(128);
          _tokenState |= 256;
          emit Task(7);
          id = 0;
          continue;
        }
      }
      if (_tokenState & 256 == 256) {
        // <--- ChoreographyTask_0g98slq Deliver Supplies --->
        if (8 == id && msg.sender == instanceData[instanceID].participants[3]) {
          // <--- custom code for task here --->
          _tokenState &= ~uint(256);
          _tokenState |= 512;
          emit Task(8);
          id = 0;
          continue;
        }
      }
      if (_tokenState & 512 == 512) {
        // <--- ChoreographyTask_0c08h7c Report Start of Production --->
        if (9 == id && msg.sender == instanceData[instanceID].participants[4]) {
          // <--- custom code for task here --->
          _tokenState &= ~uint(512);
          _tokenState |= 1024;
          emit Task(9);
          id = 0;
          continue;
        }
      }
      if (_tokenState & 1024 == 1024) {
        // <--- ChoreographyTask_1mgz3z1 Deliver Goods --->
        if (10 == id && msg.sender == instanceData[instanceID].participants[4]) {
          // <--- custom code for task here --->
          _tokenState &= ~uint(1024);
          _tokenState |= 0;
          emit Task(10);
          break; // is end
        }
      }
      break;
    }
    
    instanceData[instanceID].state.tokenState = _tokenState;
    
    console.log(
      "SupplyChain: new token state is %d",
       _tokenState
    );
  }

}