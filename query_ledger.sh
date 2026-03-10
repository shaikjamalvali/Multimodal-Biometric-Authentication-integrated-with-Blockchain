#!/bin/bash
export PATH=/home/jamal/fabric/fabric-samples/bin:/home/jamal/go121/bin:/usr/local/bin:/usr/bin:/bin
export FABRIC_CFG_PATH=/home/jamal/fabric/fabric-samples/config
export CORE_PEER_TLS_ENABLED=true

TESTNET=/home/jamal/fabric/fabric-samples/test-network
ORGS=$TESTNET/organizations

export CORE_PEER_LOCALMSPID=Org1MSP
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp
export CORE_PEER_ADDRESS=localhost:7051

echo "=== Querying fabric_user2 from ledger ==="
peer chaincode query -C mychannel -n biometric -c '{"function":"GetUser","Args":["fabric_user2"]}' 2>&1

echo ""
echo "=== Querying user exists check ==="
peer chaincode query -C mychannel -n biometric -c '{"function":"UserExists","Args":["fabric_user2"]}' 2>&1
