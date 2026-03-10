// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * BiometricRegistry
 * Stores an encrypted biometric template CID (IPFS) per user.
 * Only the contract owner (deployer) can enroll users.
 */
contract BiometricRegistry {

    address public owner;

    struct UserRecord {
        string  cid;          // IPFS CID of the encrypted template
        bytes32 templateHash; // SHA-256 of the raw (pre-encrypt) template JSON
        uint256 enrolledAt;   // block timestamp
        bool    exists;
    }

    mapping(string => UserRecord) private records;   // userId => record
    string[] private userIds;

    event UserEnrolled(string indexed userId, string cid, bytes32 templateHash, uint256 timestamp);

    modifier onlyOwner() {
        require(msg.sender == owner, "Not authorised");
        _;
    }

    constructor() {
        owner = msg.sender;
    }

    /**
     * @dev Enroll a user. Reverts if user already exists.
     * @param userId      Plain-text user identifier
     * @param cid         IPFS CID of the AES-GCM encrypted template
     * @param templateHash  keccak256 / sha256 of the unencrypted template (for audit)
     */
    function enrollUser(
        string calldata userId,
        string calldata cid,
        bytes32         templateHash
    ) external onlyOwner {
        require(!records[userId].exists, "User already enrolled");
        records[userId] = UserRecord({
            cid:          cid,
            templateHash: templateHash,
            enrolledAt:   block.timestamp,
            exists:       true
        });
        userIds.push(userId);
        emit UserEnrolled(userId, cid, templateHash, block.timestamp);
    }

    /**
     * @dev Look up a user record.
     */
    function getUser(string calldata userId)
        external view returns (string memory cid, bytes32 templateHash, uint256 enrolledAt)
    {
        require(records[userId].exists, "User not found");
        UserRecord storage r = records[userId];
        return (r.cid, r.templateHash, r.enrolledAt);
    }

    /**
     * @dev Check if a user is enrolled.
     */
    function isEnrolled(string calldata userId) external view returns (bool) {
        return records[userId].exists;
    }

    /**
     * @dev Return total number of enrolled users.
     */
    function userCount() external view returns (uint256) {
        return userIds.length;
    }
}
