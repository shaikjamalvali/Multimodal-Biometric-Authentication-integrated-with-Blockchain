#!/bin/bash
# Resume from approve step — chaincode already packaged and installed
export PATH=/home/jamal/fabric/fabric-samples/bin:/home/jamal/go121/bin:/usr/local/bin:/usr/bin:/bin
export GOPATH=/home/jamal/gopath
export FABRIC_CFG_PATH=/home/jamal/fabric/fabric-samples/config
export CORE_PEER_TLS_ENABLED=true
export CHANNEL_NAME=mychannel
export CC_NAME=biometric
export CC_VERSION=1.0
export CC_SEQ=1

TESTNET=/home/jamal/fabric/fabric-samples/test-network
ORGS=$TESTNET/organizations
ORDERER_CA=$ORGS/ordererOrganizations/example.com/orderers/orderer.example.com/msp/tlscacerts/tlsca.example.com-cert.pem
PKG_ID="biometric_1.0:2bd57c8fc052ae61e40faad8f57f7cc5ffc5743ad6a592cde6ab401c877c62d2"

cd $TESTNET

# ------ check what's already committed ------
echo "==> Querying already committed chaincode on channel..."
export CORE_PEER_LOCALMSPID=Org1MSP
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org1.example.com/peers/peer0.org1.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org1.example.com/users/Admin@org1.example.com/msp
export CORE_PEER_ADDRESS=localhost:7051
peer lifecycle chaincode querycommitted --channelID $CHANNEL_NAME 2>&1 || true

# ------ approve Org2 ------
echo ""
echo "==> Approving for Org2..."
export CORE_PEER_LOCALMSPID=Org2MSP
export CORE_PEER_TLS_ROOTCERT_FILE=$ORGS/peerOrganizations/org2.example.com/peers/peer0.org2.example.com/tls/ca.crt
export CORE_PEER_MSPCONFIGPATH=$ORGS/peerOrganizations/org2.example.com/users/Admin@org2.example.com/msp
export CORE_PEER_ADDRESS=localhost:9051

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
echo "Org2 approved: $?"

# ------ approve Org1 ------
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
echo "Org1 approved: $?"

# ------ check readiness ------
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

# ------ commit ------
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

echo ""
echo "=== Chaincode committed successfully ==="

# ------ verify ------
echo "==> Verifying committed chaincode..."
peer lifecycle chaincode querycommitted --channelID $CHANNEL_NAME --name $CC_NAME 2>&1

# Write connection config for web.py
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
