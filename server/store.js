/** State in-memory + persist ke data/state.json. */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DATA_DIR = path.join(__dirname, "data");
const STATE_FILE = path.join(DATA_DIR, "state.json");

export const DEVICE_OFFLINE_MS = 90_000;
export const ACCOUNT_OFFLINE_MS = 60_000;
export const MAX_EVENTS = 5000;

export const state = { devices: {}, events: [] };
let dirty = false;

export function ensureDataDir() {
  if (!fs.existsSync(DATA_DIR)) fs.mkdirSync(DATA_DIR, { recursive: true });
}

export function loadState() {
  ensureDataDir();
  if (!fs.existsSync(STATE_FILE)) return;
  try {
    const parsed = JSON.parse(fs.readFileSync(STATE_FILE, "utf8"));
    if (parsed && typeof parsed === "object") {
      state.devices = parsed.devices || {};
      state.events = parsed.events || [];
    }
    console.log(`[state] dimuat: ${Object.keys(state.devices).length} device, ${state.events.length} event`);
  } catch (err) {
    console.warn("[state] gagal memuat:", err.message);
  }
}

export function saveState() {
  if (!dirty) return;
  try {
    ensureDataDir();
    fs.writeFileSync(STATE_FILE, JSON.stringify(state, null, 2));
    dirty = false;
  } catch (err) {
    console.warn("[state] gagal menyimpan:", err.message);
  }
}

export function touch() { dirty = true; }
export function now() { return Date.now(); }

export function addEvent(evt) {
  state.events.push({ t: now(), ...evt });
  if (state.events.length > MAX_EVENTS) {
    state.events = state.events.slice(-MAX_EVENTS);
  }
  touch();
}

export function getOrCreateDevice(hwid, name, ip) {
  let dev = state.devices[hwid];
  if (!dev) {
    dev = { hwid, name: name || "Device", ip: ip || "unknown", firstSeen: now(), accounts: {} };
    state.devices[hwid] = dev;
  }
  if (name && name !== dev.name) dev.name = name;
  dev.lastSeen = now();
  if (ip) dev.ip = ip;
  touch();
  return dev;
}

export function upsertAccount(hwid, account) {
  const dev = state.devices[hwid];
  if (!dev) return null;
  const username = account.username || "unknown";
  const nowTs = now();
  let acc = dev.accounts[username];
  if (!acc) {
    acc = {
      username,
      packageName: account.packageName || "unknown",
      placeId: account.placeId || "",
      jobId: account.jobId || "",
      firstSeen: nowTs,
      lastSeen: nowTs,
      kickCount: 0,
      lastKick: 0,
      lastReason: "",
    };
    addEvent({ hwid, username, packageName: acc.packageName, type: "login", reason: "heartbeat baru" });
  } else {
    const packageChanged = account.packageName && account.packageName !== acc.packageName;
    const jobChanged = account.jobId && account.jobId !== acc.jobId;
    acc.lastSeen = nowTs;
    if (account.packageName) acc.packageName = account.packageName;
    if (account.placeId) acc.placeId = account.placeId;
    if (account.jobId) acc.jobId = account.jobId;
    if (packageChanged || jobChanged) {
      addEvent({ hwid, username, packageName: acc.packageName, type: "session",
        reason: jobChanged ? "pindah server" : "ganti package" });
    }
  }
  dev.accounts[username] = acc;
  touch();
  return acc;
}

export function recordDisconnect(hwid, username, packageName, reason) {
  const dev = state.devices[hwid];
  if (dev && username) {
    const acc = dev.accounts[username];
    if (acc) {
      acc.kickCount += 1;
      acc.lastKick = now();
      acc.lastReason = reason || "";
    }
  }
  addEvent({ hwid, username, packageName, type: "disconnect", reason: reason || "unknown" });
}

/** Tandai akun offline bila heartbeat timeout. */
export function markOfflineDevices() {
  const nowTs = now();
  for (const dev of Object.values(state.devices)) {
    for (const acc of Object.values(dev.accounts)) {
      if (nowTs - acc.lastSeen > ACCOUNT_OFFLINE_MS &&
          nowTs - (acc.lastKick || 0) > ACCOUNT_OFFLINE_MS) {
        // tidak apa-apa: frontend yang menghitung active berdasar lastSeen.
      }
    }
  }
}

export function deleteDevice(hwid) {
  if (state.devices[hwid]) {
    delete state.devices[hwid];
    touch();
    return true;
  }
  return false;
}
