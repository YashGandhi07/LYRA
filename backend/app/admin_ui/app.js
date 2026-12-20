"use strict";
// Tokens live in memory only: closing or reloading the page signs out. Every value is inserted as text, never HTML.
const $ = (id) => document.getElementById(id);
let token = null, mfaToken = null;
const device = { name: "Administration dashboard", platform: "web" };

async function api(method, path, body) {
  const r = await fetch(path, { method, headers: { "Content-Type": "application/json", ...(token ? { Authorization: "Bearer " + token } : {}) },
                                body: body ? JSON.stringify(body) : undefined, credentials: "omit", cache: "no-store" });
  const data = r.status === 204 ? null : await r.json().catch(() => null);
  if (!r.ok) { const e = new Error((data && typeof data.detail === "string") ? data.detail : "Request failed (" + r.status + ")"); e.status = r.status; throw e; }
  return data;
}
function say(id, text, err) { const el = $(id); el.textContent = text || ""; el.classList.toggle("err", !!err); }
function show(id) { for (const s of ["signin", "setup", "dash"]) $(s).hidden = s !== id; $("signout").hidden = id === "signin"; }
function cell(tr, text, small) { const td = tr.insertCell(); td.textContent = text ?? ""; if (small) { const d = document.createElement("div"); d.className = "small"; d.textContent = small; td.appendChild(d); } return td; }
const when = (iso) => iso ? new Date(iso).toLocaleString() : "";

function signedIn(out) {
  if (out.mfa_required) { mfaToken = out.mfa_token; $("f-code").hidden = true; $("f-mfa").hidden = false; $("mfa").focus(); return; }
  token = out.access_token; enter();
}
$("f-email").onsubmit = async (e) => { e.preventDefault(); try { await api("POST", "/v1/auth/email", { email: $("email").value.trim() });
  $("f-email").hidden = true; $("f-code").hidden = false; $("code").focus(); say("signin-msg", "If that address can be used, a code is on its way."); } catch (x) { say("signin-msg", x.message, true); } };
$("f-code").onsubmit = async (e) => { e.preventDefault(); try { signedIn(await api("POST", "/v1/auth/email/verify", { email: $("email").value.trim(), code: $("code").value.trim(), device })); } catch (x) { say("signin-msg", x.message, true); } };
$("f-mfa").onsubmit = async (e) => { e.preventDefault(); try { signedIn(await api("POST", "/v1/auth/mfa", { mfa_token: mfaToken, code: $("mfa").value.trim() })); } catch (x) { say("signin-msg", x.message, true); } };
$("signout").onclick = async () => { try { await api("POST", "/v1/auth/logout"); } catch (_) {} token = null; location.reload(); };

async function enter() {
  try { await loadHealth(); show("dash"); }
  catch (x) {
    if (x.message === "admin_mfa_required") { await startSetup(); return; }
    token = null; show("signin"); say("signin-msg", x.status === 403 ? "This account isn't an administrator." : x.message, true);
  }
}
async function startSetup() {
  show("setup");
  try { const s = await api("POST", "/v1/me/mfa/setup"); $("otp-secret").textContent = s.secret.replace(/(.{4})/g, "$1 ").trim(); $("otp-link").href = s.otpauth_uri; }
  catch (x) { say("setup-msg", x.message, true); }
}
$("f-setup").onsubmit = async (e) => { e.preventDefault(); try { const r = await api("POST", "/v1/me/mfa/confirm", { code: $("setup-code").value.trim() });
  $("recovery-codes").textContent = r.recovery_codes.join("\n"); $("recovery").hidden = false; $("f-setup").hidden = true; } catch (x) { say("setup-msg", x.message, true); } };
$("setup-done").onclick = () => { $("recovery-codes").textContent = ""; enter(); };

for (const b of document.querySelectorAll("nav button")) b.onclick = () => {
  for (const o of document.querySelectorAll("nav button")) o.classList.toggle("on", o === b);
  for (const t of document.querySelectorAll(".tab")) t.hidden = t.id !== "tab-" + b.dataset.tab;
  ({ health: loadHealth, accounts: loadAccounts, events: loadEvents, audit: loadAudit, settings: loadSettings })[b.dataset.tab]().catch((x) => say("dash-msg", x.message, true));
};

async function loadHealth() {
  const h = await api("GET", "/v1/admin/health"), g = $("health"); g.textContent = "";
  const b = h.last_backup;
  const tiles = [["Database", h.database ? "Healthy" : "Down"], ["Accounts", h.accounts], ["Verified", h.verified], ["Two-factor", h.two_factor],
    ["Suspended", h.suspended], ["Active sessions (24 h)", h.active_sessions_24h], ["Failed sign-ins (24 h)", h.failed_sign_ins_24h],
    ["Email", h.email], ["Environment", h.environment], ["Last encrypted backup", b && b.finished_at ? when(b.finished_at) : "None recorded"]];
  for (const [k, v] of tiles) { const d = document.createElement("div"); d.className = "tile";
    const kv = document.createElement("div"); kv.className = "k"; kv.textContent = k; const vv = document.createElement("div"); vv.className = "v"; vv.textContent = String(v);
    d.append(kv, vv); g.appendChild(d); }
}
async function act(path, label) {
  const reason = window.prompt(label + ": reason (kept in the audit log)");
  if (!reason || reason.trim().length < 3) return;
  try { await api("POST", path, { reason: reason.trim() }); say("dash-msg", label + " done."); loadAccounts(); } catch (x) { say("dash-msg", x.message, true); }
}
async function loadAccounts() {
  const rows = await api("GET", "/v1/admin/accounts?q=" + encodeURIComponent($("q").value)), tb = $("accounts"); tb.textContent = "";
  for (const a of rows) {
    const tr = tb.insertRow();
    cell(tr, a.name || "(no name)", (a.email || "Sign in with Apple") + (a.role === "admin" ? " · administrator" : ""));
    cell(tr, when(a.created_at));
    cell(tr, a.suspended_at ? "Suspended" : (a.verified ? "Active" : "Unverified"), a.two_factor ? "Two-factor on" : "Two-factor off");
    cell(tr, String(a.active_sessions), a.last_seen ? "Seen " + when(a.last_seen) : "");
    const td = tr.insertCell(), btn = (t, path, cls) => { const b = document.createElement("button"); b.textContent = t; if (cls) b.className = cls; b.onclick = () => act(path, t); td.appendChild(b); };
    btn("Sign out", "/v1/admin/accounts/" + a.id + "/sign-out");
    if (a.suspended_at) btn("Reinstate", "/v1/admin/accounts/" + a.id + "/reinstate"); else if (a.role !== "admin") btn("Suspend", "/v1/admin/accounts/" + a.id + "/suspend", "danger");
  }
}
$("f-search").onsubmit = (e) => { e.preventDefault(); loadAccounts().catch((x) => say("dash-msg", x.message, true)); };
async function loadEvents() { const tb = $("events"); tb.textContent = ""; for (const e of await api("GET", "/v1/admin/events")) { const tr = tb.insertRow(); cell(tr, e.kind.replaceAll("_", " ")); cell(tr, e.user_id ? e.user_id.slice(0, 8) : "—"); cell(tr, when(e.at)); } }
async function loadAudit() { const tb = $("audit"); tb.textContent = ""; for (const a of await api("GET", "/v1/admin/audit")) { const tr = tb.insertRow(); cell(tr, a.action.replaceAll("_", " ")); cell(tr, a.target_user_id ? a.target_user_id.slice(0, 8) : "—"); cell(tr, JSON.stringify(a.detail)); cell(tr, when(a.at)); } }
async function loadSettings() { const s = await api("GET", "/v1/admin/settings"); $("s-reg").checked = s.registration_open !== false; $("s-notice").value = s.maintenance_notice || ""; }
$("f-settings").onsubmit = async (e) => { e.preventDefault(); try { await api("PATCH", "/v1/admin/settings", { registration_open: $("s-reg").checked, maintenance_notice: $("s-notice").value });
  say("settings-msg", "Saved."); } catch (x) { say("settings-msg", x.message, true); } };
show("signin");
