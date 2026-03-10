"""
web.py — Entry point for `uvicorn web:app`

Registration pipeline (WSL):
  1. Compute perceptual hashes of biometric images + SHA-256 of voice
  2. Encrypt the template JSON with AES-256-GCM (random key per registration)
  3. Compute IPFS CIDv0  (SHA-256 multihash → base58) of the ciphertext
     — this is the same CID the IPFS network would assign; no daemon needed
  4. Save the encrypted blob to  ipfs_store/<CID>  (local content-addressed store)
  5. Call  EnrollUser(userId, cid, templateHash)  on Hyperledger Fabric (biometric chaincode)
  6. Return { message, cid, tx_id }

Authentication: decrypts stored blob, compares perceptual hashes + voice SHA-256.
"""

import json
import hashlib
import os
import pathlib
import struct
import base64
import subprocess
import time

from fastapi import FastAPI, UploadFile, File, Form
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
BASE_DIR         = pathlib.Path(__file__).parent
MODEL_PATH       = BASE_DIR.parent / "multimodal" / "multimodal_embedding_model.keras"
SCALER_PATH      = BASE_DIR.parent / "multimodal" / "scaler.pkl"
DATABASE_FILE    = BASE_DIR / "biometric_database.json"
IPFS_STORE       = BASE_DIR / "ipfs_store"          # local content-addressed store
FABRIC_CONFIG    = BASE_DIR / "fabric_config.json"  # written by full_deploy.sh
IPFS_STORE.mkdir(exist_ok=True)

# Hamming distance ≤ this → same biometric (out of 64 bits)
PHASH_THRESHOLD = 10

# ---------------------------------------------------------------------------
# Optional deps: cv2 (perceptual hash), base58 (CID), cryptography (AES-GCM)
# ---------------------------------------------------------------------------
try:
    import cv2
    import numpy as np
    _CV2_AVAILABLE = True
except ImportError:
    _CV2_AVAILABLE = False

try:
    import base58 as _base58_mod
    _BASE58_AVAILABLE = True
except ImportError:
    _BASE58_AVAILABLE = False

try:
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    _CRYPTO_AVAILABLE = True
except ImportError:
    _CRYPTO_AVAILABLE = False

# ---------------------------------------------------------------------------
# Hyperledger Fabric connection config (loaded once at startup)
# ---------------------------------------------------------------------------
_fabric_cfg: dict | None = None

def _get_fabric_cfg() -> dict | None:
    global _fabric_cfg
    if _fabric_cfg is not None:
        return _fabric_cfg
    if FABRIC_CONFIG.exists():
        try:
            _fabric_cfg = json.loads(FABRIC_CONFIG.read_text())
            print(f"[web.py] Fabric config loaded: channel={_fabric_cfg['channel']}, chaincode={_fabric_cfg['chaincode']}")
        except Exception as exc:
            print(f"[web.py] Could not load fabric_config.json: {exc}")
    else:
        print("[web.py] fabric_config.json not found — Fabric enrollment disabled.")
    return _fabric_cfg

# ---------------------------------------------------------------------------
# Perceptual hash helpers
# ---------------------------------------------------------------------------
def _image_phash(img_bytes: bytes) -> str:
    """8×8 average-hash → 16-char hex string (64-bit hash)."""
    if not _CV2_AVAILABLE:
        return hashlib.sha256(img_bytes).hexdigest()
    arr   = np.frombuffer(img_bytes, np.uint8)
    img   = cv2.imdecode(arr, cv2.IMREAD_GRAYSCALE)
    if img is None:
        return hashlib.sha256(img_bytes).hexdigest()
    small = cv2.resize(img, (8, 8), interpolation=cv2.INTER_AREA).astype(float)
    bits  = (small > small.mean()).flatten()
    return np.packbits(bits).tobytes().hex()

def _hamming(h1: str, h2: str) -> int:
    return bin(int(h1, 16) ^ int(h2, 16)).count("1")

def _fingerprint_image(img_bytes: bytes) -> str:
    return _image_phash(img_bytes)

def _fingerprint_voice(voice_bytes: bytes) -> str:
    return hashlib.sha256(voice_bytes).hexdigest()

def _images_match(h1: str, h2: str) -> bool:
    if _CV2_AVAILABLE:
        try:
            return _hamming(h1, h2) <= PHASH_THRESHOLD
        except Exception:
            pass
    return h1 == h2

# ---------------------------------------------------------------------------
# AES-256-GCM encryption / decryption
# ---------------------------------------------------------------------------
def _encrypt_template(template_json: bytes) -> tuple[bytes, bytes]:
    """Returns (key_hex_bytes, ciphertext).  key is 32 random bytes."""
    key = os.urandom(32)
    if _CRYPTO_AVAILABLE:
        nonce      = os.urandom(12)
        ciphertext = AESGCM(key).encrypt(nonce, template_json, None)
        blob       = nonce + ciphertext          # nonce(12) || ciphertext+tag
    else:
        # Fallback: XOR with key stream (not production-safe, demo only)
        key_stream = (key * (len(template_json) // 32 + 1))[:len(template_json)]
        blob       = bytes(a ^ b for a, b in zip(template_json, key_stream))
    return key, blob


def _decrypt_template(key: bytes, blob: bytes) -> dict:
    if _CRYPTO_AVAILABLE:
        nonce      = blob[:12]
        ciphertext = blob[12:]
        plaintext  = AESGCM(key).decrypt(nonce, ciphertext, None)
    else:
        key_stream = (key * (len(blob) // 32 + 1))[:len(blob)]
        plaintext  = bytes(a ^ b for a, b in zip(blob, key_stream))
    return json.loads(plaintext)

# ---------------------------------------------------------------------------
# IPFS CIDv0 computation (no daemon needed)
# SHA-256 multihash (0x12 0x20 <32-byte-hash>) → base58btc → "Qm…"
# ---------------------------------------------------------------------------
def _compute_cid_v0(data: bytes) -> str:
    sha256_digest = hashlib.sha256(data).digest()
    multihash     = b"\x12\x20" + sha256_digest   # 0x12=sha2-256  0x20=32 bytes
    if _BASE58_AVAILABLE:
        return _base58_mod.b58encode(multihash).decode("utf-8")
    # Fallback: hex representation (not a real CID, but unique)
    return "0x" + multihash.hex()

# ---------------------------------------------------------------------------
# Local IPFS content store helpers
# ---------------------------------------------------------------------------
def _ipfs_add(data: bytes) -> str:
    """Store blob locally, return CID."""
    cid  = _compute_cid_v0(data)
    path = IPFS_STORE / cid
    path.write_bytes(data)
    return cid

def _ipfs_get(cid: str) -> bytes:
    return (IPFS_STORE / cid).read_bytes()

# ---------------------------------------------------------------------------
# Hyperledger Fabric chaincode enrollment via peer CLI (subprocess)
# ---------------------------------------------------------------------------
FABRIC_BIN      = "/home/jamal/fabric/fabric-samples/bin"
FABRIC_CFG_PATH = "/home/jamal/fabric/fabric-samples/config"
_ON_WINDOWS     = os.name == "nt"

def _enroll_on_fabric(user_id: str, cid: str, template_hash_hex: str) -> str | None:
    """Invokes EnrollUser on the biometric Fabric chaincode.
    Returns the transaction ID on success, None on failure.
    Works whether uvicorn is running on Windows (via wsl prefix) or Linux.
    """
    cfg = _get_fabric_cfg()
    if cfg is None:
        return None
    try:
        orgs_base   = "/home/jamal/fabric/fabric-samples/test-network/organizations"
        invoke_args = json.dumps({
            "function": "EnrollUser",
            "Args": [user_id, cid, template_hash_hex]
        })
        peer_bin = f"{FABRIC_BIN}/peer"

        # Build the peer chaincode invoke shell command as a string so it can
        # be passed through `wsl bash -c "..."` on Windows or run directly on Linux.
        shell_cmd = (
            f'export PATH="{FABRIC_BIN}:/usr/local/bin:/usr/bin:/bin" && '
            f'export FABRIC_CFG_PATH="{FABRIC_CFG_PATH}" && '
            f'export CORE_PEER_TLS_ENABLED=true && '
            f'export CORE_PEER_LOCALMSPID="{cfg["msp_id"]}" && '
            f'export CORE_PEER_TLS_ROOTCERT_FILE="{cfg["peer_tls_cert"]}" && '
            f'export CORE_PEER_MSPCONFIGPATH="{cfg["admin_msp_path"]}" && '
            f'export CORE_PEER_ADDRESS="{cfg["peer_endpoint"]}" && '
            f'{peer_bin} chaincode invoke '
            f'-o {cfg["orderer_endpoint"]} '
            f'--ordererTLSHostnameOverride {cfg["orderer_hostname"]} '
            f'--tls --cafile "{cfg["orderer_tls_cert"]}" '
            f'-C {cfg["channel"]} -n {cfg["chaincode"]} '
            f'--peerAddresses {cfg["peer_endpoint"]} '
            f'--tlsRootCertFiles "{cfg["peer_tls_cert"]}" '
            f'--peerAddresses localhost:9051 '
            f'--tlsRootCertFiles "{orgs_base}/peerOrganizations/org2.example.com/peers/peer0.org2.example.com/tls/ca.crt" '
            f"-c '{invoke_args}'"
        )

        if _ON_WINDOWS:
            # Run inside WSL from Windows
            cmd = ["wsl", "bash", "-c", shell_cmd]
            result = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
        else:
            cmd = ["bash", "-c", shell_cmd]
            result = subprocess.run(cmd, capture_output=True, text=True, timeout=30)

        output = result.stdout + result.stderr
        print(f"[fabric] invoke output: {output.strip()}")

        if "invoke successful" not in output and "status:200" not in output:
            print(f"[fabric] invoke failed (rc={result.returncode})")
            return None

        # The peer CLI does not emit the txid in plain text — the txid is stored
        # in the ledger by the chaincode via GetTxID().  Query it back now.
        time.sleep(2)  # allow the block to commit before querying

        query_args = json.dumps({"function": "GetUser", "Args": [user_id]})
        query_cmd = (
            f'export PATH="{FABRIC_BIN}:/usr/local/bin:/usr/bin:/bin" && '
            f'export FABRIC_CFG_PATH="{FABRIC_CFG_PATH}" && '
            f'export CORE_PEER_TLS_ENABLED=true && '
            f'export CORE_PEER_LOCALMSPID="{cfg["msp_id"]}" && '
            f'export CORE_PEER_TLS_ROOTCERT_FILE="{cfg["peer_tls_cert"]}" && '
            f'export CORE_PEER_MSPCONFIGPATH="{cfg["admin_msp_path"]}" && '
            f'export CORE_PEER_ADDRESS="{cfg["peer_endpoint"]}" && '
            f'{peer_bin} chaincode query '
            f'-C {cfg["channel"]} -n {cfg["chaincode"]} '
            f"-c '{query_args}'"
        )
        if _ON_WINDOWS:
            qcmd = ["wsl", "bash", "-c", query_cmd]
        else:
            qcmd = ["bash", "-c", query_cmd]

        try:
            qres   = subprocess.run(qcmd, capture_output=True, text=True, timeout=20)
            record = json.loads(qres.stdout.strip())
            tx_id  = record.get("tx_id", "")
            if tx_id:
                print(f"[fabric] real tx_id from ledger: {tx_id}")
                return tx_id
        except Exception as qexc:
            print(f"[fabric] query-after-invoke failed: {qexc}")

        # Fallback: return a sentinel to signal success without a real txid
        return "fabric_tx_ok"
    except Exception as exc:
        print(f"[fabric] invoke exception: {exc}")
        return None

# ---------------------------------------------------------------------------
# Hyperledger Fabric chaincode query helper
# ---------------------------------------------------------------------------
def _query_fabric_user(user_id: str) -> dict | None:
    """Queries GetUser on the biometric chaincode.
    Returns the parsed ledger record dict, or None if missing / Fabric unavailable.
    """
    cfg = _get_fabric_cfg()
    if cfg is None:
        return None
    try:
        peer_bin   = f"{FABRIC_BIN}/peer"
        query_args = json.dumps({"function": "GetUser", "Args": [user_id]})
        query_cmd  = (
            f'export PATH="{FABRIC_BIN}:/usr/local/bin:/usr/bin:/bin" && '
            f'export FABRIC_CFG_PATH="{FABRIC_CFG_PATH}" && '
            f'export CORE_PEER_TLS_ENABLED=true && '
            f'export CORE_PEER_LOCALMSPID="{cfg["msp_id"]}" && '
            f'export CORE_PEER_TLS_ROOTCERT_FILE="{cfg["peer_tls_cert"]}" && '
            f'export CORE_PEER_MSPCONFIGPATH="{cfg["admin_msp_path"]}" && '
            f'export CORE_PEER_ADDRESS="{cfg["peer_endpoint"]}" && '
            f'{peer_bin} chaincode query '
            f'-C {cfg["channel"]} -n {cfg["chaincode"]} '
            f"-c '{query_args}'"
        )
        if _ON_WINDOWS:
            cmd = ["wsl", "bash", "-c", query_cmd]
        else:
            cmd = ["bash", "-c", query_cmd]
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=20)
        raw = res.stdout.strip()
        if not raw:
            print(f"[fabric] GetUser({user_id}) returned no data (rc={res.returncode})")
            return None
        record = json.loads(raw)
        print(f"[fabric] GetUser({user_id}) → cid={record.get('cid')}, tx_id={record.get('tx_id')}")
        return record
    except Exception as exc:
        print(f"[fabric] _query_fabric_user exception: {exc}")
        return None

# ---------------------------------------------------------------------------
# Database helpers
# ---------------------------------------------------------------------------
def _load_db() -> dict:
    if DATABASE_FILE.exists():
        with open(DATABASE_FILE, "r") as f:
            try:
                return json.load(f)
            except json.JSONDecodeError:
                return {}
    return {}

def _save_db(db: dict):
    with open(DATABASE_FILE, "w") as f:
        json.dump(db, f, indent=2)

# ---------------------------------------------------------------------------
# Try to use the full ML server if model files are present
# ---------------------------------------------------------------------------
_ml_available = False
_server_app   = None

if MODEL_PATH.exists() and SCALER_PATH.exists():
    try:
        from server import app as _server_app  # noqa: F401
        _ml_available = True
        print("[web.py] ML model found — using full biometric server.")
    except Exception as exc:
        print(f"[web.py] Could not load server.py ({exc}). Using hash-based pipeline.")

# ---------------------------------------------------------------------------
# Build the FastAPI app
# ---------------------------------------------------------------------------
if _ml_available and _server_app is not None:
    app = _server_app
else:
    app = FastAPI(
        title="Multimodal Biometric System",
        description="Encrypt → IPFS → Hyperledger Fabric enrollment pipeline.",
    )

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# ---------------------------------------------------------------------------
# Static frontend routes
# ---------------------------------------------------------------------------

@app.get("/", include_in_schema=False)
async def index():
    return FileResponse(str(BASE_DIR / "index.html"))

@app.get("/app.js", include_in_schema=False)
async def serve_js():
    return FileResponse(str(BASE_DIR / "app.js"), media_type="application/javascript")

@app.get("/styles.css", include_in_schema=False)
async def serve_css():
    return FileResponse(str(BASE_DIR / "styles.css"), media_type="text/css")

# ---------------------------------------------------------------------------
# Registration & Authentication — active only when ML model is absent
# ---------------------------------------------------------------------------
if not _ml_available:

    @app.post("/register")
    async def register(
        user_id:     str        = Form(...),
        fingerprint: UploadFile = File(...),
        face:        UploadFile = File(...),
        iris:        UploadFile = File(...),
        voice:       UploadFile = File(...),
    ):
        db = _load_db()
        if user_id in db:
            return JSONResponse({"message": f"User '{user_id}' already exists"})

        fp_bytes    = await fingerprint.read()
        face_bytes  = await face.read()
        iris_bytes  = await iris.read()
        voice_bytes = await voice.read()

        if not fp_bytes or not face_bytes or not iris_bytes or not voice_bytes:
            return JSONResponse({"message": "One or more files are empty"})

        # --- Step 1: build template dict of perceptual hashes ----------------
        template = {
            "fingerprint": _fingerprint_image(fp_bytes),
            "face":        _fingerprint_image(face_bytes),
            "iris":        _fingerprint_image(iris_bytes),
            "voice":       _fingerprint_voice(voice_bytes),
        }
        template_json  = json.dumps(template, separators=(",", ":")).encode()
        template_hash  = hashlib.sha256(template_json).hexdigest()

        # --- Step 2: encrypt -------------------------------------------------
        aes_key, ciphertext = _encrypt_template(template_json)
        aes_key_b64         = base64.b64encode(aes_key).decode()

        # --- Step 3 & 4: compute CID + store in local IPFS -------------------
        cid = _ipfs_add(ciphertext)
        print(f"[register] CID: {cid}")

        # --- Step 5: enroll on Hyperledger Fabric chaincode ------------------
        tx_id = _enroll_on_fabric(user_id, cid, template_hash)
        if tx_id:
            print(f"[register] Fabric tx_id: {tx_id}")
        else:
            print("[register] Fabric not available — storing locally only.")

        # --- Step 6: persist to local DB (store CID + encrypted key) ---------
        db[user_id] = {
            "cid":           cid,
            "aes_key_b64":   aes_key_b64,   # in production: store in a KMS
            "template_hash": template_hash,
            "tx_id":         tx_id,
        }
        _save_db(db)

        return JSONResponse({
            "message":       f"User '{user_id}' enrolled successfully",
            "cid":           cid,
            "tx_hash":       tx_id or "Fabric network not available",
            "template_hash": template_hash,
        })


    @app.post("/authenticate")
    async def authenticate(
        user_id:     str        = Form(...),
        fingerprint: UploadFile = File(...),
        face:        UploadFile = File(...),
        iris:        UploadFile = File(...),
        voice:       UploadFile = File(...),
    ):
        """
        Authentication pipeline:
          1. Query Hyperledger Fabric (GetUser) → fetch CID + template_hash from blockchain
          2. Retrieve encrypted template blob from local IPFS store via the blockchain CID
          3. Decrypt blob with AES-256-GCM key stored in local DB
          4. Integrity check: SHA-256(decrypted template) must equal blockchain template_hash
          5. Compare perceptual hashes — grant if all biometrics match, deny otherwise
        """
        db = _load_db()
        if user_id not in db:
            return JSONResponse({"success": False, "message": f"User '{user_id}' not registered"})

        local_rec = db[user_id]
        if not isinstance(local_rec, dict) or "aes_key_b64" not in local_rec:
            return JSONResponse({"success": False, "message": "Corrupted local record"})

        # ── Step 1: fetch CID from Hyperledger Fabric blockchain ─────────────
        chain_record = _query_fabric_user(user_id)
        if chain_record:
            cid_from_chain   = chain_record.get("cid", "")
            hash_from_chain  = chain_record.get("template_hash", "")
            tx_id_on_chain   = chain_record.get("tx_id", "")
            enrolled_at      = chain_record.get("enrolled_at", "")
            print(f"[auth] Blockchain CID: {cid_from_chain}")
        else:
            # Fabric unavailable — fall back to local DB CID (degraded mode)
            print("[auth] Fabric unavailable — falling back to local DB CID")
            cid_from_chain  = local_rec.get("cid", "")
            hash_from_chain = local_rec.get("template_hash", "")
            tx_id_on_chain  = local_rec.get("tx_id", "")
            enrolled_at     = ""

        if not cid_from_chain:
            return JSONResponse({"success": False, "message": "No CID found for user"})

        # ── Step 2: retrieve encrypted blob from IPFS using blockchain CID ───
        try:
            ciphertext = _ipfs_get(cid_from_chain)
        except FileNotFoundError:
            return JSONResponse({"success": False, "message": f"IPFS blob not found for CID {cid_from_chain}"})

        # ── Step 3: decrypt with AES key from local DB ────────────────────────
        try:
            aes_key     = base64.b64decode(local_rec["aes_key_b64"])
            stored_tmpl = _decrypt_template(aes_key, ciphertext)
        except Exception as exc:
            print(f"[auth] Decryption failed for {user_id}: {exc}")
            return JSONResponse({"success": False, "message": "Decryption failed"})

        # ── Step 4: blockchain integrity check ────────────────────────────────
        recomputed_hash = hashlib.sha256(
            json.dumps(stored_tmpl, separators=(",", ":"), sort_keys=True).encode()
        ).hexdigest()
        if hash_from_chain and recomputed_hash != hash_from_chain:
            # Also try without sort_keys (original registration order)
            tmpl_json_orig = json.dumps(stored_tmpl, separators=(",", ":")).encode()
            if hashlib.sha256(tmpl_json_orig).hexdigest() != hash_from_chain:
                print(f"[auth] Integrity check FAILED for {user_id}: "
                      f"expected {hash_from_chain}, got {recomputed_hash}")
                return JSONResponse({
                    "success": False,
                    "message": "Template integrity check failed — blockchain hash mismatch",
                })
        print(f"[auth] Integrity check passed for {user_id}")

        # ── Step 5: read probe biometrics ─────────────────────────────────────
        fp_bytes    = await fingerprint.read()
        face_bytes  = await face.read()
        iris_bytes  = await iris.read()
        voice_bytes = await voice.read()

        q_fp    = _fingerprint_image(fp_bytes)
        q_face  = _fingerprint_image(face_bytes)
        q_iris  = _fingerprint_image(iris_bytes)
        q_voice = _fingerprint_voice(voice_bytes)

        # ── Step 6: match biometric hashes ────────────────────────────────────
        if (
            _images_match(stored_tmpl["fingerprint"], q_fp)
            and _images_match(stored_tmpl["face"],    q_face)
            and _images_match(stored_tmpl["iris"],    q_iris)
            and stored_tmpl["voice"] == q_voice
        ):
            return JSONResponse({
                "success":    True,
                "user_id":    user_id,
                "cid":        cid_from_chain,
                "tx_id":      tx_id_on_chain,
                "enrolled_at": enrolled_at,
                "source":     "blockchain" if chain_record else "local_db",
            })

        return JSONResponse({"success": False, "message": "Biometric match failed"})
