#!/bin/bash
# Deploy BiometricRegistry chaincode on the test network
set -e
export PATH=/home/jamal/fabric/fabric-samples/bin:/home/jamal/go121/bin:/usr/local/bin:/usr/bin:/bin
export GOPATH=/home/jamal/gopath
export FABRIC_CFG_PATH=/home/jamal/fabric/fabric-samples/config
export IMAGETAG=2.4
export DOCKER_SOCK=/var/run/docker.sock
export CORE_PEER_TLS_ENABLED=true
export CHANNEL_NAME=mychannel
export CC_NAME=biometric
export CC_SRC_PATH=/home/jamal/fabric/chaincode/biometric
export CC_VERSION=1.0
export CC_SEQ=1

TESTNET=/home/jamal/fabric/fabric-samples/test-network
ORGS=$TESTNET/organizations

cd $TESTNET

# ------ package ------
echo "==> Packaging chaincode..."
peer lifecycle chaincode package /tmp/${CC_NAME}.tar.gz \
  --path $CC_SRC_PATH \
  --lang golang \
  --label ${CC_NAME}_${CC_VERSION}

# ------ install on Org1 ------
echo "==> Installing on Org1..."
export CORE_PEER_LOCALMSPID=Org1MSP
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp
export CORE_PEER_ADDRESS=localhost:7051

peer lifecycle chaincode install /tmp/${CC_NAME}.tar.gz
PKG_ID=$(peer lifecycle chaincode queryinstalled 2>&1 | grep "${CC_NAME}_${CC_VERSION}" | sed 's/.*Package ID: \(.*\), Label.*/\1/')
echo "Package ID: $PKG_ID"

# ------ install on Org2 ------
echo "==> Installing on Org2..."
export CORE_PEER_LOCALMSPID=Org2MSP
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org2.example.com/peers/peer0.org2.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org2.example.com/users/Admin@org2.example.com/msp
export CORE_PEER_ADDRESS=localhost:9051

peer lifecycle chaincode install /tmp/${CC_NAME}.tar.gz

# ------ approve Org2 ------
echo "==> Approving for Org2..."
ORDERER_CA=$ORGS/ordererOrganizations/example.com/orderers/orderer.example.com/msp/tlscacerts/tlsca.example.com-cert.pem

peer lifecycle chaincode approveformyorg \
  --channelID $CHANNEL_NAME \
  --name $CC_NAME \
  --version $CC_VERSION \
  --package-id "$PKG_ID" \
  --sequence $CC_SEQ \
  --orderer localhost:7050 \
  --tls \
  --cafile $ORDERER_CA \
  --peerAddresses localhost:9051 \
  --tlsRootCertFiles $ORGS/peerOrganizations/org2.example.com/peers/peer0.org2.example.com/tls/ca.crt

# ------ approve Org1 ------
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
  --tls \
  --cafile $ORDERER_CA \
  --peerAddresses localhost:7051 \
  --tlsRootCertFiles $ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt

# ------ commit (use Org1 context) ------
echo "==> Committing chaincode..."
export CORE_PEER_LOCALMSPID=Org1MSP
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp
export CORE_PEER_ADDRESS=localhost:7051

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

echo ""
echo "=== Chaincode deployed successfully ==="
echo "Channel: $CHANNEL_NAME  |  Chaincode: $CC_NAME  |  Version: $CC_VERSION"

# Save connection profile path for web.py
cat > /mnt/d/Downloads/web_app/fabric_config.json << EOF
{
  "channel": "$CHANNEL_NAME",
  "chaincode": "$CC_NAME",
  "msp_id": "Org1MSP",
  "peer_endpoint": "localhost:7051",
  "orderer_endpoint": "localhost:7050",
  "peer_tls_cert":   "$ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt",
  "orderer_tls_cert": "$ORGS/ordererOrganizations/example.com/orderers/orderer.example.com/msp/tlscacerts/tlsca.example.com-cert.pem",
  "admin_msp_path":  "$ORGS/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp",
  "user_key_path":   "$ORGS/peerOrganizations/org1.example.com/users/User1@org1.example.com/msp/keystore",
  "user_cert_path":  "$ORGS/peerOrganizations/org1.example.com/users/User1@org1.example.com/msp/signcerts"
}
EOF
echo "fabric_config.json written to web_app/"
