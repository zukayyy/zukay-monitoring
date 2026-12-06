--[[
    Zukay Monitoring  (ZukayRejoinMonitor.lua)
    ==========================================
    Bridge antara executor Roblox dan aplikasi "Zukay Rejoiner" (Android, root).

    Setiap HeartbeatInterval detik script ini menulis file penanda ke folder
    Workspace executor supaya aplikasi Android bisa membaca status sesi:

        <workspace>/<username>_hb.txt      counter heartbeat (monoton naik)
        <workspace>/<username>_kick.txt    dibuat saat terdeteksi kick/disconnect
        <workspace>/<username>_sid.txt     token server (dibaca, untuk anti public server)
        <workspace>/<username>_job.txt     JobId server saat ini

    Workspace yang dipakai (sama dengan yang dibaca aplikasi):
        /storage/emulated/0/Delta/Workspace/
        /storage/emulated/0/LimeHub/workspace/
        /storage/emulated/0/Arceus X/Workspace/
        /storage/emulated/0/RobloxClone001..012/Arceus X/Workspace/

    Konfigurasi opsional, set sebelum loadstring:
        getgenv().ZukayConfig = {
            Username          = "akun1",
            WorkspaceDirs     = { "/storage/emulated/0/Delta/Workspace/" },
            HeartbeatInterval = 2.0,
            AutoRejoin        = true,
            RejoinDelay       = 5.0,
            Debug             = false,
        }

    Tidak ada key, tidak ada HWID, tidak ada request jaringan.
]]

if getgenv().ZukayMonitorRunning then
    warn("[Zukay] Monitor sudah berjalan di sesi ini.")
    return
end

local DEFAULTS = {
    HeartbeatInterval = 2.0,
    RejoinDelay       = 5.0,
    AutoRejoin        = true,
    Debug             = false,
    Username          = nil,
    WorkspaceDirs     = {
        "/storage/emulated/0/Delta/Workspace/",
        "/storage/emulated/0/LimeHub/workspace/",
        "/storage/emulated/0/Arceus X/Workspace/",
    },
    CloneRootPattern  = "/storage/emulated/0/RobloxClone%03d/Arceus X/Workspace/",
    CloneCount        = 12,
}

local cfg = {}
for k, v in pairs(DEFAULTS) do cfg[k] = v end
if type(getgenv().ZukayConfig) == "table" then
    for k, v in pairs(getgenv().ZukayConfig) do cfg[k] = v end
end
getgenv().ZukayMonitorRunning = true

local function log(...)
    if cfg.Debug then print("[Zukay]", ...) end
end

local hasWrite  = (type(writefile) == "function")
local hasRead   = (type(readfile) == "function")
local hasList   = (type(listfiles) == "function")
local hasIsFile = (type(isfile) == "function")

if not hasWrite then
    warn("[Zukay] Executor ini tidak menyediakan writefile(). File heartbeat TIDAK akan dibuat, "
        .. "sehingga Zukay Rejoiner tidak bisa membaca status sesi.")
end

local function marker(kind)
    return (cfg.Username or "unknown") .. kind
end

local HB_FILE   = function() return marker("_hb.txt") end
local KICK_FILE = function() return marker("_kick.txt") end
local SID_FILE  = function() return marker("_sid.txt") end
local JOB_FILE  = function() return marker("_job.txt") end

local function allWorkspaces()
    local out = {}
    for _, dir in ipairs(cfg.WorkspaceDirs or {}) do
        table.insert(out, dir)
    end
    if cfg.CloneCount and cfg.CloneCount > 0 then
        for i = 1, cfg.CloneCount do
            table.insert(out, string.format(cfg.CloneRootPattern, i))
        end
    end
    return out
end

local function dirExists(dir)
    if type(isfolder) == "function" then
        local ok, value = pcall(isfolder, dir)
        if ok then return value end
    end
    if hasList then
        local ok, files = pcall(listfiles, dir)
        return ok and type(files) == "table"
    end
    return true -- tidak bisa dicek; writefile akan gagal sendiri bila tidak ada
end

local function writeAll(name, content)
    if not hasWrite then return 0 end
    local written = 0
    for _, dir in ipairs(allWorkspaces()) do
        if dirExists(dir) then
            if pcall(writefile, dir .. name, tostring(content)) then
                written = written + 1
            end
        end
    end
    return written
end

local function readAll(name)
    if not hasRead then return nil end
    for _, dir in ipairs(allWorkspaces()) do
        local ok, content = pcall(readfile, dir .. name)
        if ok and type(content) == "string" and content ~= "" then
            return (content:gsub("%s+$", ""))
        end
    end
    return nil
end

local function clearAll(name)
    local touched = 0
    for _, dir in ipairs(allWorkspaces()) do
        local path = dir .. name
        if hasIsFile and isfile and isfile(path) then
            if type(delfile) == "function" then
                if pcall(delfile, path) then touched = touched + 1 end
            elseif hasWrite then
                if pcall(writefile, path, "") then touched = touched + 1 end
            end
        end
    end
    return touched
end

--------------------------------------------------------------------------------
-- State & service
--------------------------------------------------------------------------------
local Players     = game:GetService("Players")
local Teleport    = game:GetService("TeleportService")
local GuiService  = game:GetService("GuiService")
local LocalPlayer = Players.LocalPlayer

if not cfg.Username then
    cfg.Username = (LocalPlayer and LocalPlayer.Name) or "unknown"
end

local State = {
    counter    = 0,
    startedAt  = os.time(),
    rejoins    = 0,
    lastRejoin = nil,
    kicked     = false,
}

--------------------------------------------------------------------------------
-- Rejoin: tulis _kick.txt lebih dulu supaya aplikasi Android langsung tahu
--------------------------------------------------------------------------------
local function doRejoin(reason)
    if State.kicked then return end
    State.kicked = true
    State.rejoins = State.rejoins + 1
    State.lastRejoin = os.time()

    writeAll(KICK_FILE(), tostring(os.time()))
    log("kick marker:", reason or "manual")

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
        if not parent then
            doRejoin("player removed")
        end
    end)
end

--------------------------------------------------------------------------------
-- Loop heartbeat
--------------------------------------------------------------------------------
local cachedSid = nil

task.spawn(function()
    while getgenv().ZukayMonitorRunning do
        State.counter = State.counter + 1

        -- _hb.txt: angka monoton; Android membandingkan dengan counter sebelumnya.
        writeAll(HB_FILE(), State.counter)

        -- _job.txt: JobId supaya aplikasi bisa rejoin ke server yang sama.
        if game.JobId and game.JobId ~= "" then
            writeAll(JOB_FILE(), game.JobId)
        end

        -- _sid.txt dipakai fitur anti-public-server aplikasi; kita hanya membacanya.
        cachedSid = cachedSid or readAll(SID_FILE())

        log("hb", State.counter, "sid:", cachedSid or "-")
        task.wait(cfg.HeartbeatInterval)
    end
end)

--------------------------------------------------------------------------------
-- API publik
--------------------------------------------------------------------------------
getgenv().Zukay = {
    Rejoin = function() doRejoin("manual") end,
    Stop = function()
        getgenv().ZukayMonitorRunning = nil
        clearAll(HB_FILE())
        print("[Zukay] Monitor dihentikan.")
    end,
    Status = function()
        return {
            counter  = State.counter,
            rejoins  = State.rejoins,
            username = cfg.Username,
            placeId  = game.PlaceId,
            jobId    = game.JobId,
            canWrite = hasWrite,
        }
    end,
    Config = cfg,
}

print(("[Zukay] Monitor aktif untuk '%s' (tulis file: %s)")
    :format(cfg.Username, hasWrite and "ya" or "TIDAK"))
