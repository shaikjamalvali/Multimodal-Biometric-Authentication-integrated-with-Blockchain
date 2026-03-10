#!/bin/bash
set -e
export PATH=/home/jamal/fabric/fabric-samples/bin:/home/jamal/go121/bin:/usr/local/bin:/usr/bin:/bin
export GOPATH=/home/jamal/gopath
export FABRIC_CFG_PATH=/home/jamal/fabric/fabric-samples/config
export CORE_PEER_TLS_ENABLED=true

TESTNET=/home/jamal/fabric/fabric-samples/test-network
ORGS=$TESTNET/organizations
ORDERER_CA=$ORGS/ordererOrganizations/example.com/orderers/orderer.example.com/msp/tlscacerts/tlsca.example.com-cert.pem
CC_NAME=biometric
CC_VERSION=1.0
CC_SEQ=1
CHANNEL_NAME=mychannel
CC_SRC=/home/jamal/fabric/chaincode/biometric

# Use Org1 context
export CORE_PEER_LOCALMSPID=Org1MSP
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp
export CORE_PEER_ADDRESS=localhost:7051

echo "==> Checking already committed chaincode..."
peer lifecycle chaincode querycommitted --channelID $CHANNEL_NAME 2>&1 || true

echo ""
echo "==> Packaging chaincode..."
peer lifecycle chaincode package /tmp/${CC_NAME}.tar.gz \
  --path $CC_SRC \
  --lang golang \
  --label ${CC_NAME}_${CC_VERSION}

echo "==> Installing on Org1..."
peer lifecycle chaincode install /tmp/${CC_NAME}.tar.gz 2>&1
PKG_ID=$(peer lifecycle chaincode queryinstalled 2>&1 | grep "${CC_NAME}_${CC_VERSION}" | sed 's/.*Package ID: \(.*\), Label.*/\1/')
echo "Package ID: $PKG_ID"

echo "==> Installing on Org2..."
export CORE_PEER_LOCALMSPID=Org2MSP
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org2.example.com/peers/peer0.org2.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org2.example.com/users/Admin@org2.example.com/msp
export CORE_PEER_ADDRESS=localhost:9051
peer lifecycle chaincode install /tmp/${CC_NAME}.tar.gz 2>&1

echo ""
echo "==> Approving for Org2..."
peer lifecycle chaincode approveformyorg \
  --channelID $CHANNEL_NAME \
  --name $CC_NAME \
  --version $CC_VERSION \
  --package-id "$PKG_ID" \
  --sequence $CC_SEQ \
  --orderer localhost:7050 \
  --ordererTLSHostnameOverride orderer.example.com \
  --tls \
  --cafile $ORDERER_CA \
  --peerAddresses localhost:9051 \
  --tlsRootCertFiles $ORGS/peerOrganizations/org2.example.com/peers/peer0.org2.example.com/tls/ca.crt
echo "Org2 approved"

echo ""
echo "==> Approving for Org1..."
export CORE_PEER_LOCALMSPID=Org1MSP
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp
export CORE_PEER_ADDRESS=localhost:7051
peer lifecycle chaincode approveformyorg \
  --channelID $CHANNEL_NAME \
  --name $CC_NAME \
  --version $CC_VERSION \
  --package-id "$PKG_ID" \
  --sequence $CC_SEQ \
  --orderer localhost:7050 \
  --ordererTLSHostnameOverride orderer.example.com \
  --tls \
  --cafile $ORDERER_CA \
  --peerAddresses localhost:7051 \
  --tlsRootCertFiles $ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt
echo "Org1 approved"

echo ""
echo "==> Checking commit readiness..."
peer lifecycle chaincode checkcommitreadiness \
  --channelID $CHANNEL_NAME \
  --name $CC_NAME \
  --version $CC_VERSION \
  --sequence $CC_SEQ \
  --tls \
  --cafile $ORDERER_CA \
  --output json 2>&1

echo ""
echo "==> Committing chaincode..."
peer lifecycle chaincode commit \
  --channelID $CHANNEL_NAME \
  --name $CC_NAME \
  --version $CC_VERSION \
  --sequence $CC_SEQ \
  --orderer localhost:7050 \
  --ordererTLSHostnameOverride orderer.example.com \
  --tls \
  --cafile $ORDERER_CA \
  --peerAddresses localhost:7051 \
  --tlsRootCertFiles $ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt \
  --peerAddresses localhost:9051 \
  --tlsRootCertFiles $ORGS/peerOrganizations/org2.example.com/peers/peer0.org2.example.com/tls/ca.crt
echo "Chaincode committed"

echo ""
echo "==> Verifying commitment..."
peer lifecycle chaincode querycommitted --channelID $CHANNEL_NAME --name $CC_NAME 2>&1

echo ""
echo "=== SUCCESS: Chaincode deployed ==="

# Write config file for web.py
cat > /mnt/d/Downloads/web_app/fabric_config.json << JEOF
{
  "channel": "$CHANNEL_NAME",
  "chaincode": "$CC_NAME",
  "msp_id": "Org1MSP",
  "peer_endpoint": "localhost:7051",
  "orderer_endpoint": "localhost:7050",
  "orderer_hostname": "orderer.example.com",
  "peer_tls_cert":   "$ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt",
  "orderer_tls_cert": "$ORDERER_CA",
  "admin_msp_path":  "$ORGS/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp",
  "user_key_path":   "$ORGS/peerOrganizations/org1.example.com/users/User1@org1.example.com/msp/keystore",
  "user_cert_path":  "$ORGS/peerOrganizations/org1.example.com/users/User1@org1.example.com/msp/signcerts"
}
JEOF
echo "fabric_config.json written."
