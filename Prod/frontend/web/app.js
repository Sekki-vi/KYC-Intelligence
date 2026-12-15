const app = document.getElementById("app");
let cfg;
let timer;

const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
const b64url = (buf) => btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const redirectUri = () => location.origin;

async function login() {
    const verifier = b64url(crypto.getRandomValues(new Uint8Array(32)));
    const challenge = b64url(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier)));
    sessionStorage.setItem("verifier", verifier);
    const q = new URLSearchParams({
        response_type: "code", client_id: cfg.clientId, redirect_uri: redirectUri(),
        scope: "openid email", code_challenge: challenge, code_challenge_method: "S256",
    });
    location.href = `${cfg.authHost}/oauth2/authorize?${q}`;
}

async function exchangeCode(code) {
    const res = await fetch(`${cfg.authHost}/oauth2/token`, {
        method: "POST",
        headers: { "content-type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({
            grant_type: "authorization_code", client_id: cfg.clientId, code,
            redirect_uri: redirectUri(), code_verifier: sessionStorage.getItem("verifier"),
        }),
    });
    if (!res.ok) throw new Error("Sign-in failed");
    sessionStorage.setItem("token", (await res.json()).id_token);
}

const claims = () => JSON.parse(atob(sessionStorage.getItem("token").split(".")[1].replace(/-/g, "+").replace(/_/g, "/")));

async function api(method, path, body) {
    const res = await fetch(cfg.apiUrl + path, {
        method,
        headers: { Authorization: sessionStorage.getItem("token"), "Content-Type": "application/json" },
        body: body && JSON.stringify(body),
    });
    if (res.status === 401) { sessionStorage.removeItem("token"); location.reload(); }
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || res.statusText);
    return data;
}

const badge = (s) => `<span class="badge ${esc(s)}">${esc(String(s).replace("_", " "))}</span>`;

async function casesPage() {
    const [rows, clients] = await Promise.all([api("GET", "/api/cases"), api("GET", "/api/clients")]);
    const mine = location.hash.includes("mine");
    const shown = rows.filter((c) => !mine || c.analyst === claims().email);
    app.innerHTML = `<div class="card"><h2>Cases</h2>
        <a href="#/">All</a> | <a href="#/?mine">Mine</a>
        <table><tr><th>Case</th><th>Client</th><th>Status</th><th>Analyst</th><th>Updated</th></tr>
        ${shown.map((c) => `<tr><td><a href="#/case/${c.sk}">${esc(c.name)}</a></td><td>${esc(c.client_name)}</td>
         <td>${badge(c.status)}</td><td>${esc(c.analyst)}</td><td>${esc(c.updated_at)}</td></tr>`).join("")}</table></div>
        <div class="card"><h2>New case</h2><form id="f"><select name="client_id" required>${clients.length ? "" : '<option value="">Create a client first</option>'}${clients.map((c) => `<option value="${c.sk}">${esc(c.name)}</option>`).join("")}</select>
        <input name="name" placeholder="Case name" required><button>Create</button> <span class="error" id="err"></span></form></div>`;
    app.querySelector("#f").onsubmit = async (e) => {
        e.preventDefault();
        const f = new FormData(e.target);
        try {
            const c = await api("POST", "/api/cases", { client_id: f.get("client_id"), name: f.get("name") });
            location.hash = `#/case/${c.sk}`;
        } catch (err) { app.querySelector("#err").textContent = err.message; }
    };
}

async function clientsPage() {
    const rows = await api("GET", "/api/clients");
    app.innerHTML = `<div class="card"><h2>Clients</h2><table><tr><th>Name</th><th>Email</th><th></th></tr>
     ${rows.map((c) => `<tr><td>${esc(c.name)}</td><td>${esc(c.email)}</td>
      <td><button class="danger" data-id="${c.sk}">Delete</button></td></tr>`).join("")}</table></div>
     <div class="card"><h2>New client</h2><form id="f"><input name="name" placeholder="Client name" required>
     <input name="email" type="email" placeholder="Email (optional)"><button>Create</button></form></div>`;
    app.querySelectorAll("button[data-id]").forEach((b) => (b.onclick = async () => { await api("DELETE", `/api/clients/${b.dataset.id}`); clientsPage(); }));
    app.querySelector("#f").onsubmit = async (e) => {
        e.preventDefault();
        const f = new FormData(e.target);
        await api("POST", "/api/clients", { name: f.get("name"), email: f.get("email") });
        clientsPage();
    };
}

async function casePage(id) {
    const c = await api("GET", `/api/cases/${id}`);
    const r = c.report;
    app.innerHTML = `<div class="card"><h1>${esc(c.name)}</h1><p>${esc(c.client_name)} ${badge(c.status)}</p>
        <button class="secondary" id="del">Delete case</button></div>
        <div class="card"><h2>Documents</h2><table>
        ${c.documents.map((d) => `<tr><td>${esc(d.name)}</td><td>${badge(d.status)}</td><td>${esc(d.extraction?.doc_type)}</td>
         <td><a href="#" data-open="${d.id}">View</a> <a href="#" data-rm="${d.id}">Remove</a></td></tr>
         ${d.extraction ? `<tr><td colspan="4"><pre>${esc(JSON.stringify(d.extraction.fields ?? d.extraction, null, 2))}</pre></td></tr>` : ""}`).join("")}</table>
        <p><input type="file" id="file" multiple accept=".pdf,.png,.jpg,.jpeg,.txt,.docx">
        <button id="analyze">Analyze documents</button> <span class="error" id="err"></span></p></div>
        ${r ? `<div class="card"><h2>Review</h2><p>${esc(r.summary)}</p>
         <table>${(r.findings || []).map((f) => `<tr><td>${badge(f.severity)}</td><td>${esc(f.message)}</td></tr>`).join("")}</table>
         ${r.specialists ? `<table>${Object.entries(r.specialists).map(([n, s]) => `<tr><td><b>${esc(n)}</b></td><td>${esc(s)}</td></tr>`).join("")}</table>` : ""}
         ${r.missing_documents?.length ? `<p><b>Missing:</b> ${r.missing_documents.map(esc).join(", ")}</p>` : ""}</div>` : ""}`;
    const fail = (e) => (app.querySelector("#err").textContent = e.message);
    app.querySelector("#del").onclick = async () => { if (confirm("Delete this case?")) { await api("DELETE", `/api/cases/${id}`); location.hash = "#/"; } };
    app.querySelectorAll("[data-rm]").forEach((a) => (a.onclick = async (e) => { e.preventDefault(); await api("DELETE", `/api/cases/${id}/documents/${a.dataset.rm}`); casePage(id); }));
    app.querySelectorAll("[data-open]").forEach((a) => (a.onclick = async (e) => { e.preventDefault(); window.open((await api("GET", `/api/cases/${id}/documents/${a.dataset.open}`)).url); }));
    app.querySelector("#file").onchange = async (e) => {
        try {
            for (const file of e.target.files) {
                if (file.size > 3 * 1024 * 1024) throw new Error(`${file.name} exceeds 3 MB`);
                const data = await new Promise((res, rej) => {
                    const fr = new FileReader();
                    fr.onload = () => res(String(fr.result).split(",")[1]);
                    fr.onerror = rej;
                    fr.readAsDataURL(file);
                });
                await api("POST", `/api/cases/${id}/documents`, { name: file.name, content_type: file.type, data });
            }
            casePage(id);
        } catch (err) { fail(err); }
    };
    app.querySelector("#analyze").onclick = async () => {
        try { await api("POST", `/api/cases/${id}/analyze`); casePage(id); } catch (err) { fail(err); }
    };
    if (c.status === "processing") timer = setTimeout(() => casePage(id), 5000);
}

async function route() {
    clearTimeout(timer);
    const [, page, id] = location.hash.replace(/\?.*/, "").split("/");
    try {
        if (page === "clients") await clientsPage();
        else if (page === "case") await casePage(id);
        else await casesPage();
    } catch (err) { app.innerHTML = `<p class="error">${esc(err.message)}</p>`; }
}

async function main() {
    cfg = await (await fetch("config.json")).json();
    const code = new URLSearchParams(location.search).get("code");
    if (code) {
        await exchangeCode(code);
        history.replaceState(null, "", location.pathname);
    }
    if (!sessionStorage.getItem("token")) {
        app.innerHTML = '<div class="card login"><h1>KYC Agentic Intelligence</h1><p>Sign in to continue.</p><button id="in">Sign in</button></div>';
        document.getElementById("in").onclick = login;
        return;
    }
    document.getElementById("bar").hidden = false;
    document.getElementById("user").textContent = claims().email;
    document.getElementById("logout").onclick = () => {
        sessionStorage.clear();
        location.href = `${cfg.authHost}/logout?${new URLSearchParams({ client_id: cfg.clientId, logout_uri: redirectUri() })}`;
    };
    window.onhashchange = route;
    route();
}

main().catch((e) => (app.innerHTML = `<p class="error">${esc(e.message)}</p>`));