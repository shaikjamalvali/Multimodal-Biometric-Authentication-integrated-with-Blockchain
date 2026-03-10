#!/bin/bash
export PATH=/home/jamal/fabric/fabric-samples/bin:/home/jamal/go121/bin:/usr/local/bin:/usr/bin:/bin
export FABRIC_CFG_PATH=/home/jamal/fabric/fabric-samples/config
export CORE_PEER_TLS_ENABLED=true

TESTNET=/home/jamal/fabric/fabric-samples/test-network
ORGS=$TESTNET/organizations
ORDERER_CA=$ORGS/ordererOrganizations/example.com/orderers/orderer.example.com/msp/tlscacerts/tlsca.example.com-cert.pem

export CORE_PEER_LOCALMSPID=Org1MSP
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp
export CORE_PEER_ADDRESS=localhost:7051

echo "=== Committed chaincode on mychannel ==="
peer lifecycle chaincode querycommitted --channelID mychannel 2>&1

echo ""
echo "=== Testing chaincode invoke: EnrollUser ==="
peer chaincode invoke \
  -o localhost:7050 \
  --ordererTLSHostnameOverride orderer.example.com \
  --tls \
  --cafile $ORDERER_CA \
  -C mychannel \
  -n biometric \
  --peerAddresses localhost:7051 \
  --tlsRootCertFiles $ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt \
  --peerAddresses localhost:9051 \
  --tlsRootCertFiles $ORGS/peerOrganizations/org2.example.com/peers/peer0.org2.example.com/tls/ca.crt \
  -c '{"function":"EnrollUser","Args":["testuser001","QmTestCID123","sha256hashoftemplate"]}' 2>&1

sleep 2

echo ""
echo "=== Testing chaincode query: GetUser ==="
peer chaincode query \
  -C mychannel \
  -n biometric \
  -c '{"function":"GetUser","Args":["testuser001"]}' 2>&1
