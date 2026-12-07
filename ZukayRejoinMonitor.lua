--[[
    Zukay Monitoring (ZukayRejoinMonitor.lua)
    ==========================================
    Mengirim heartbeat & log disconnect ke Zukay Heartbeat Server (HTTP).

    Tiap HeartbeatInterval detik script ini POST ke server:
        POST {server}/api/heartbeat
        { hwid, name, accounts: [{ username, packageName, placeId, jobId }] }

    Saat terdeteksi kick/disconnect:
        POST {server}/api/disconnect
        { hwid, username, packageName, reason }

    HWID dipakai sebagai identitas device (bukan key). Set Hwid sebelum loadstring:
        getgenv().ZukayConfig = { ServerUrl="http://IP:PORT", Hwid="HW-XXXX", Name="HP-1" }
]]

local sessionKey = tostring(game.PlaceId) .. "|" .. tostring(game.JobId)
if getgenv().ZukayMonitorRunning and getgenv().ZukaySessionKey == sessionKey then
    warn("[Zukay] Monitor sudah berjalan di sesi ini.")
    return
end

local DEFAULTS = {
    HeartbeatInterval = 5.0,
    RejoinDelay       = 5.0,
    AutoRejoin        = true,
    Debug             = false,
    ServerUrl         = "http://159.223.90.207:3000",
    Hwid              = nil,
    Name              = nil,
}

local cfg = {}
for k, v in pairs(DEFAULTS) do cfg[k] = v end
if type(getgenv().ZukayConfig) == "table" then
    for k, v in pairs(getgenv().ZukayConfig) do cfg[k] = v end
end

if not cfg.Hwid then
    cfg.Hwid = (type(getgenv().ZukayHwid) == "string" and getgenv().ZukayHwid)
        or ("HW-" .. tostring(math.floor((os.clock() or 0) * 1000)))
end
if not cfg.Name then
    local ok, cid = pcall(function() return game:GetService("RbxAnalyticsService"):GetClientId() end)
    cfg.Name = ok and cid or "Device"
end
if cfg.ServerUrl:sub(-1) == "/" then cfg.ServerUrl = cfg.ServerUrl:sub(1, -2) end

getgenv().ZukayMonitorRunning = true
getgenv().ZukaySessionKey = sessionKey

local function log(...) if cfg.Debug then print("[Zukay]", ...) end end

local Players     = game:GetService("Players")
local Teleport    = game:GetService("TeleportService")
local GuiService  = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

local State = { counter = 0, kicked = false, rejoins = 0 }

local function currentAccounts()
    local accs = {}
    if LocalPlayer then
        table.insert(accs, {
            username    = LocalPlayer.Name or "unknown",
            packageName = getgenv().ZukayPkg or "unknown",
            placeId     = tostring(game.PlaceId),
            jobId       = game.JobId or "",
        })
    end
    return accs
end

local function postJson(path, body)
    local ok, err = pcall(function()
        local data = HttpService:JSONEncode(body)
        HttpService:PostAsync(cfg.ServerUrl .. path, data, Enum.HttpContentType.ApplicationJson)
    end)
    if not ok then log("POST gagal:", path, err) end
    return ok
end

local function sendHeartbeat() postJson("/api/heartbeat", { hwid = cfg.Hwid, name = cfg.Name, accounts = currentAccounts() }) end
local function sendDisconnect(reason) if LocalPlayer then postJson("/api/disconnect", { hwid = cfg.Hwid, username = LocalPlayer.Name or "unknown", packageName = getgenv().ZukayPkg or "unknown", reason = reason or "unknown" }) end end

local function doRejoin(reason)
    if State.kicked then return end
    State.kicked = true
    State.rejoins = State.rejoins + 1
    sendDisconnect(reason)
    log("disconnect:", reason or "manual")
    if not cfg.AutoRejoin then return end
    task.wait(cfg.RejoinDelay)
    local placeId = game.PlaceId
    local jobId = game.JobId
    local ok, err = pcall(function()
        if jobId and jobId ~= "" then
            Teleport:TeleportToPlaceInstance(placeId, jobId, LocalPlayer)
        else
            Teleport:Teleport(placeId, LocalPlayer)
        end
    end)
    if not ok then
        warn("[Zukay] Teleport gagal:", err)
        State.kicked = false
    end
end

GuiService.ErrorMessageChanged:Connect(function(message)
    if message and message ~= "" then
        log("error:", message)
        doRejoin("disconnect: " .. tostring(message))
    end
end)

if LocalPlayer then
    LocalPlayer.AncestryChanged:Connect(function(_, parent)
        if not parent then doRejoin("player removed") end
    end)
end

task.spawn(function()
    while getgenv().ZukayMonitorRunning do
        State.counter = State.counter + 1
        sendHeartbeat()
        log("hb", State.counter, "hwid:", cfg.Hwid)
        task.wait(cfg.HeartbeatInterval)
    end
end)

getgenv().Zukay = {
    Rejoin = function() doRejoin("manual") end,
    Stop = function() getgenv().ZukayMonitorRunning = nil end,
    Status = function() return { counter = State.counter, rejoins = State.rejoins, hwid = cfg.Hwid, name = cfg.Name, placeId = game.PlaceId, jobId = game.JobId } end,
    Config = cfg,
}

print(("[Zukay] Monitor aktif · hwid=%s · server=%s"):format(cfg.Hwid, cfg.ServerUrl))
