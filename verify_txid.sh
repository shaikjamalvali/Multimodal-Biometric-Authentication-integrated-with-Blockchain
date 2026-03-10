#!/bin/bash
export PATH=/home/jamal/fabric/fabric-samples/bin:/usr/local/bin:/usr/bin:/bin
export FABRIC_CFG_PATH=/home/jamal/fabric/fabric-samples/config
export CORE_PEER_TLS_ENABLED=true
export CORE_PEER_LOCALMSPID=Org1MSP
ORGS=/home/jamal/fabric/fabric-samples/test-network/organizations
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp
export CORE_PEER_ADDRESS=localhost:7051
peer chaincode query -C mychannel -n biometric \
  -c '{"function":"GetUser","Args":["real_txid_test"]}' 2>/dev/null | python3 -m json.tool
