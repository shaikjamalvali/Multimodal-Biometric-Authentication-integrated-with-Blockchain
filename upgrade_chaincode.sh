#!/bin/bash
# Upgrade biometric chaincode from v1.0 → v1.1 (sequence 1 → 2)
set -e
export PATH=/home/jamal/fabric/fabric-samples/bin:/home/jamal/go121/bin:/usr/local/bin:/usr/bin:/bin
export GOPATH=/home/jamal/gopath
export FABRIC_CFG_PATH=/home/jamal/fabric/fabric-samples/config
export CORE_PEER_TLS_ENABLED=true

TESTNET=/home/jamal/fabric/fabric-samples/test-network
ORGS=$TESTNET/organizations
ORDERER_CA=$ORGS/ordererOrganizations/example.com/orderers/orderer.example.com/msp/tlscacerts/tlsca.example.com-cert.pem
CC_NAME=biometric
CC_VERSION=1.1
CC_SEQ=2
CHANNEL_NAME=mychannel
CC_SRC=/home/jamal/fabric/chaincode/biometric

# --- copy updated source to WSL chaincode dir ---
cp /mnt/d/Downloads/web_app/chaincode/biometric/biometric.go $CC_SRC/biometric.go

# --- use Org1 context ---
export CORE_PEER_LOCALMSPID=Org1MSP
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp
export CORE_PEER_ADDRESS=localhost:7051

echo "==> Packaging v1.1..."
peer lifecycle chaincode package /tmp/${CC_NAME}_1.1.tar.gz \
  --path $CC_SRC \
  --lang golang \
  --label ${CC_NAME}_${CC_VERSION}

echo "==> Installing on Org1..."
peer lifecycle chaincode install /tmp/${CC_NAME}_1.1.tar.gz 2>&1
PKG_ID=$(peer lifecycle chaincode queryinstalled 2>&1 | grep "${CC_NAME}_${CC_VERSION}" | sed 's/.*Package ID: \(.*\), Label.*/\1/')
echo "Package ID: $PKG_ID"

echo "==> Installing on Org2..."
export CORE_PEER_LOCALMSPID=Org2MSP
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org2.example.com/peers/peer0.org2.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org2.example.com/users/Admin@org2.example.com/msp
export CORE_PEER_ADDRESS=localhost:9051
peer lifecycle chaincode install /tmp/${CC_NAME}_1.1.tar.gz 2>&1

echo "==> Approving for Org2 (v1.1 seq2)..."
peer lifecycle chaincode approveformyorg \
  --channelID $CHANNEL_NAME --name $CC_NAME \
  --version $CC_VERSION --package-id "$PKG_ID" \
  --sequence $CC_SEQ \
  --orderer localhost:7050 --ordererTLSHostnameOverride orderer.example.com \
  --tls --cafile $ORDERER_CA \
  --peerAddresses localhost:9051 \
  --tlsRootCertFiles $ORGS/peerOrganizations/org2.example.com/peers/peer0.org2.example.com/tls/ca.crt
echo "Org2 approved"

echo "==> Approving for Org1 (v1.1 seq2)..."
export CORE_PEER_LOCALMSPID=Org1MSP
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp
export CORE_PEER_ADDRESS=localhost:7051
peer lifecycle chaincode approveformyorg \
  --channelID $CHANNEL_NAME --name $CC_NAME \
  --version $CC_VERSION --package-id "$PKG_ID" \
  --sequence $CC_SEQ \
  --orderer localhost:7050 --ordererTLSHostnameOverride orderer.example.com \
  --tls --cafile $ORDERER_CA \
  --peerAddresses localhost:7051 \
  --tlsRootCertFiles $ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt
echo "Org1 approved"

echo "==> Committing v1.1..."
peer lifecycle chaincode commit \
  --channelID $CHANNEL_NAME --name $CC_NAME \
  --version $CC_VERSION --sequence $CC_SEQ \
  --orderer localhost:7050 --ordererTLSHostnameOverride orderer.example.com \
  --tls --cafile $ORDERER_CA \
  --peerAddresses localhost:7051 \
  --tlsRootCertFiles $ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt \
  --peerAddresses localhost:9051 \
  --tlsRootCertFiles $ORGS/peerOrganizations/org2.example.com/peers/peer0.org2.example.com/tls/ca.crt

echo ""
echo "=== Upgrade complete: biometric v1.1 (seq 2) ==="
peer lifecycle chaincode querycommitted --channelID $CHANNEL_NAME --name $CC_NAME 2>&1
