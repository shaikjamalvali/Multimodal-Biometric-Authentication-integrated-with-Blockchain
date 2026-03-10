const API_BASE = "http://localhost:8080";

/* ── Tab switching ── */
function switchTab(tab) {
    document.getElementById("panel-reg").hidden  = (tab !== "reg");
    document.getElementById("panel-auth").hidden = (tab !== "auth");
    document.getElementById("tab-reg").classList.toggle("active",  tab === "reg");
    document.getElementById("tab-auth").classList.toggle("active", tab === "auth");
}

/* ── Upload card — show file name on selection ── */
function setHint(id, input) {
    const hint = document.getElementById("hint-" + id);
    const card = input.closest(".upload-card");
    if (input.files[0]) {
        hint.textContent = input.files[0].name;
        card.classList.add("has-file");
    } else {
        hint.textContent = "Click to upload";
        card.classList.remove("has-file");
    }
}

/* ── Render a result box ── */
function showResult(prefix, type, title, rows) {
    // type: "success" | "error" | "info"
    const box    = document.getElementById(prefix + "Result");
    const header = document.getElementById(prefix + "ResultHeader");
    const rowsEl = document.getElementById(prefix + "ResultRows");
    const icon   = type === "success" ? "✅" : type === "error" ? "❌" : "ℹ️";

    header.className   = "result-header " + type;
    header.innerHTML   = `<span>${icon}</span><span>${title}</span>`;
    rowsEl.innerHTML   = rows.map(([k, v]) =>
        `<div class="result-row">
            <span class="result-key">${k}</span>
            <span class="result-val">${v}</span>
         </div>`
    ).join("");
    box.hidden = false;
}

/* ── Button loading state ── */
function setLoading(btnId, loading) {
    const btn     = document.getElementById(btnId);
    const txt     = btn.querySelector(".btn-text");
    const spinner = btn.querySelector(".btn-spinner");
    btn.disabled      = loading;
    spinner.hidden    = !loading;
    txt.style.opacity = loading ? "0.6" : "1";
}

/* ════════════════════════════════════════
   REGISTRATION
════════════════════════════════════════ */
async function registerUser() {
    const userId      = document.getElementById("regUserId").value.trim();
    const fingerprint = document.getElementById("regFingerprint").files[0];
    const face        = document.getElementById("regFace").files[0];
    const iris        = document.getElementById("regIris").files[0];
    const voice       = document.getElementById("regVoice").files[0];

    if (!userId || !fingerprint || !face || !iris || !voice) {
        alert("Please fill in User ID and upload all four biometric files.");
        return;
    }

    const formData = new FormData();
    formData.append("user_id",     userId);
    formData.append("fingerprint", fingerprint);
    formData.append("face",        face);
    formData.append("iris",        iris);
    formData.append("voice",       voice);

    setLoading("regBtn", true);
    document.getElementById("regResult").hidden = true;

    try {
        const res    = await fetch(`${API_BASE}/register`, { method: "POST", body: formData });
        const result = await res.json();

        const rows = [["Status", result.message || "Enrolled"]];
        if (result.cid)           rows.push(["IPFS CID",       result.cid]);
        if (result.tx_hash)       rows.push(["Fabric Tx ID",   result.tx_hash]);
        if (result.template_hash) rows.push(["Template Hash",  result.template_hash]);

        const ok = result.message && result.message.toLowerCase().includes("success");
        showResult("reg", ok ? "success" : "error", ok ? "Enrolled successfully" : "Registration failed", rows);
    } catch (err) {
        console.error(err);
        showResult("reg", "error", "Network error", [["Detail", err.message]]);
    } finally {
        setLoading("regBtn", false);
    }
}

/* ════════════════════════════════════════
   AUTHENTICATION
════════════════════════════════════════ */
async function authenticateUser() {
    const userId      = document.getElementById("authUserId").value.trim();
    const fingerprint = document.getElementById("authFingerprint").files[0];
    const face        = document.getElementById("authFace").files[0];
    const iris        = document.getElementById("authIris").files[0];
    const voice       = document.getElementById("authVoice").files[0];

    if (!userId || !fingerprint || !face || !iris || !voice) {
        alert("Please fill in User ID and upload all four biometric files.");
        return;
    }

    const formData = new FormData();
    formData.append("user_id",     userId);
    formData.append("fingerprint", fingerprint);
    formData.append("face",        face);
    formData.append("iris",        iris);
    formData.append("voice",       voice);

    setLoading("authBtn", true);
    document.getElementById("authResult").hidden = true;

    try {
        const res    = await fetch(`${API_BASE}/authenticate`, { method: "POST", body: formData });
        const result = await res.json();

        if (result.success) {
            const rows = [["User ID", result.user_id]];
            if (result.cid)         rows.push(["Blockchain CID",  result.cid]);
            if (result.tx_id)       rows.push(["Fabric Tx ID",    result.tx_id]);
            if (result.enrolled_at) rows.push(["Enrolled At",     result.enrolled_at]);
            if (result.source)      rows.push(["Data Source",     result.source]);
            showResult("auth", "success", "Access Granted", rows);
        } else {
            showResult("auth", "error", "Access Denied",
                [["Reason", result.message || "Biometric match failed"]]);
        }
    } catch (err) {
        console.error(err);
        showResult("auth", "error", "Network error", [["Detail", err.message]]);
    } finally {
        setLoading("authBtn", false);
    }
}
