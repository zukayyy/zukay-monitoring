import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import {
  state, loadState, saveState, now,
  DEVICE_OFFLINE_MS, ACCOUNT_OFFLINE_MS,
  getOrCreateDevice, upsertAccount, recordDisconnect, deleteDevice,
} from "./store.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PUBLIC_DIR = path.join(__dirname, "public");
const PORT = Number(process.env.PORT || 3000);
const HOST = process.env.HOST || "0.0.0.0";

function readBody(req, limit = 256 * 1024) {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks = [];
    req.on("data", (chunk) => {
      size += chunk.length;
      if (size > limit) { reject(new Error("body terlalu besar")); req.destroy(); return; }
      chunks.push(chunk);
    });
    req.on("end", () => resolve(Buffer.concat(chunks).toString("utf8")));
    req.on("error", reject);
  });
}

function json(res, status, body) {
  const payload = JSON.stringify(body);
  res.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store",
  });
  res.end(payload);
}

const MIME = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".svg": "image/svg+xml",
  ".ico": "image/x-icon",
};

function serveStatic(res, url) {
  const rel = url.pathname === "/" ? "/index.html" : url.pathname;
  const resolved = path.join(PUBLIC_DIR, path.normalize(rel));
  if (!resolved.startsWith(PUBLIC_DIR)) {
    res.writeHead(403, { "Content-Type": "text/plain" });
    res.end("403");
    return;
  }
  if (!fs.existsSync(resolved) || !fs.statSync(resolved).isFile()) {
    res.writeHead(404, { "Content-Type": "text/plain; charset=utf-8" });
    res.end("404 Not Found");
    return;
  }
  const ext = path.extname(resolved).toLowerCase();
  res.writeHead(200, {
    "Content-Type": MIME[ext] || "application/octet-stream",
    "Cache-Control": "no-cache",
  });
  res.end(fs.readFileSync(resolved));
}

async function handleApi(req, res, url, ip) {
  const method = req.method;

  if (method === "POST" && url.pathname === "/api/heartbeat") {
    let body;
    try { body = JSON.parse(await readBody(req)); }
    catch { return json(res, 400, { ok: false, error: "body JSON tidak valid" }); }
    const hwid = String(body.hwid || "").trim();
    if (!hwid) return json(res, 400, { ok: false, error: "hwid wajib" });
    getOrCreateDevice(hwid, String(body.name || "unknown").slice(0, 120), ip);
    const accounts = Array.isArray(body.accounts) ? body.accounts : [];
    for (const acc of accounts) {
      if (acc && typeof acc.username === "string") upsertAccount(hwid, acc);
    }
    return json(res, 200, { ok: true, devices: Object.keys(state.devices).length });
  }

  if (method === "POST" && url.pathname === "/api/disconnect") {
    let body;
    try { body = JSON.parse(await readBody(req)); }
    catch { return json(res, 400, { ok: false, error: "body JSON tidak valid" }); }
    const hwid = String(body.hwid || "").trim();
    const username = String(body.username || "").trim();
    if (!hwid || !username) {
      return json(res, 400, { ok: false, error: "hwid & username wajib" });
    }
    recordDisconnect(hwid, username, String(body.packageName || "unknown"),
      String(body.reason || "unknown"));
    return json(res, 200, { ok: true });
  }

  if (method === "GET" && url.pathname === "/api/devices") {
    const nowTs = now();
    const devices = Object.values(state.devices)
      .map((dev) => ({
        hwid: dev.hwid,
        name: dev.name,
        ip: dev.ip,
        firstSeen: dev.firstSeen,
        lastSeen: dev.lastSeen,
        online: nowTs - dev.lastSeen < DEVICE_OFFLINE_MS,
        accounts: Object.values(dev.accounts)
          .map((acc) => ({
            username: acc.username,
            packageName: acc.packageName,
            placeId: acc.placeId,
            jobId: acc.jobId,
            lastSeen: acc.lastSeen,
            active: nowTs - acc.lastSeen < ACCOUNT_OFFLINE_MS,
            kickCount: acc.kickCount,
            lastKick: acc.lastKick,
            lastReason: acc.lastReason,
          }))
          .sort((a, b) => b.lastSeen - a.lastSeen),
      }))
      .sort((a, b) => b.lastSeen - a.lastSeen);
    return json(res, 200, { ok: true, devices });
  }

  if (method === "GET" && url.pathname === "/api/events") {
    const limit = Math.min(Number(url.searchParams.get("limit") || 200), 2000);
    return json(res, 200, { ok: true, events: state.events.slice(-limit).reverse() });
  }

  if (method === "DELETE" && url.pathname.startsWith("/api/devices/")) {
    const hwid = decodeURIComponent(url.pathname.split("/")[3] || "");
    const removed = deleteDevice(hwid);
    return json(res, removed ? 200 : 404, { ok: removed });
  }

  json(res, 404, { ok: false, error: "endpoint tidak ditemukan" });
}

const server = http.createServer(async (req, res) => {
  const ip = (req.headers["x-forwarded-for"] || req.socket.remoteAddress || "unknown")
    .split(",")[0].trim();
  const url = new URL(req.url, `http://${req.headers.host || "localhost"}`);
  try {
    if (url.pathname.startsWith("/api/")) {
      await handleApi(req, res, url, ip);
    } else if (req.method === "GET") {
      serveStatic(res, url);
    } else {
      res.writeHead(405, { "Content-Type": "text/plain" });
      res.end("405 Method Not Allowed");
    }
  } catch (err) {
    console.error("[http] error:", err.message);
    if (!res.headersSent) {
      res.writeHead(500, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ ok: false, error: "internal error" }));
    }
  }
});

loadState();
server.listen(PORT, HOST, () => {
  console.log(`[server] Zukay Heartbeat berjalan di http://${HOST}:${PORT}`);
});

setInterval(saveState, 5000).unref();

process.on("SIGINT", () => {
  console.log("\n[server] shut down, menyimpan state...");
  saveState();
  process.exit(0);
});
