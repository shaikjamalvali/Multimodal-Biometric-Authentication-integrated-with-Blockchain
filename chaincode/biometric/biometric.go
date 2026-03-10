package main

import (
	"encoding/json"
	"fmt"
	"time"

	"github.com/hyperledger/fabric-contract-api-go/contractapi"
)

// BiometricRecord stored on-ledger per user.
type BiometricRecord struct {
	UserID        string `json:"user_id"`
	CID           string `json:"cid"`            // IPFS CIDv0 of the encrypted template
	TemplateHash  string `json:"template_hash"`  // SHA-256 of unencrypted template JSON
	TxID          string `json:"tx_id"`          // Fabric transaction ID of the enroll transaction
	EnrolledAt    string `json:"enrolled_at"`    // RFC3339 timestamp
}

// BiometricContract is the Fabric chaincode.
type BiometricContract struct {
	contractapi.Contract
}

// EnrollUser stores a new biometric record (CID + template hash). Reverts if user already exists.
// Returns the Fabric transaction ID so the caller can confirm on-chain storage.
func (c *BiometricContract) EnrollUser(
	ctx contractapi.TransactionContextInterface,
	userID, cid, templateHash string,
) error {
	exists, err := c.UserExists(ctx, userID)
	if err != nil {
		return err
	}
	if exists {
		return fmt.Errorf("user '%s' is already enrolled", userID)
	}

	txID := ctx.GetStub().GetTxID()

	record := BiometricRecord{
		UserID:       userID,
		CID:          cid,
		TemplateHash: templateHash,
		TxID:         txID,
		EnrolledAt:   time.Now().UTC().Format(time.RFC3339),
	}
	data, err := json.Marshal(record)
	if err != nil {
		return err
	}
	return ctx.GetStub().PutState(userID, data)
}

// GetUser retrieves a biometric record by userID.
func (c *BiometricContract) GetUser(
	ctx contractapi.TransactionContextInterface,
	userID string,
) (*BiometricRecord, error) {
	data, err := ctx.GetStub().GetState(userID)
	if err != nil {
		return nil, fmt.Errorf("failed to read ledger: %v", err)
	}
	if data == nil {
		return nil, fmt.Errorf("user '%s' not found", userID)
	}

	var record BiometricRecord
	if err := json.Unmarshal(data, &record); err != nil {
		return nil, err
	}
	return &record, nil
}

// UserExists returns true if userID is enrolled.
func (c *BiometricContract) UserExists(
	ctx contractapi.TransactionContextInterface,
	userID string,
) (bool, error) {
	data, err := ctx.GetStub().GetState(userID)
	if err != nil {
		return false, err
	}
	return data != nil, nil
}

func main() {
	cc, err := contractapi.NewChaincode(&BiometricContract{})
	if err != nil {
		panic(fmt.Sprintf("error creating chaincode: %v", err))
	}
	if err := cc.Start(); err != nil {
		panic(fmt.Sprintf("error starting chaincode: %v", err))
	}
}
