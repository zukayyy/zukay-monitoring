--[[
    Zukay Monitoring  (ZukayRejoinMonitor.lua)
    ==========================================
    Bridge antara executor Roblox dan aplikasi "Zukay Rejoiner" (Android, root).

    Setiap HeartbeatInterval detik script ini menulis file penanda ke folder
    Workspace executor supaya aplikasi Android bisa membaca status sesi:

        <workspace>/<username>_hb.txt      counter heartbeat (monoton naik)
        <workspace>/<username>_kick.txt    dibuat saat terdeteksi kick/disconnect
        <workspace>/<username>_sid.txt     JobId server saat ini (DITULIS di sini;
                                           app membacanya untuk anti public server)
        <workspace>/<username>_target.txt  JobId server tujuan dari app (DIBACA di sini
                                           sebelum rejoin)
        <workspace>/<username>_job.txt     JobId server saat ini (cadangan)

    Identitas akun TIDAK ditulis oleh script ini: aplikasi membacanya langsung dari cookie
    .ROBLOSECURITY milik tiap clone (lihat RobloxAccounts di aplikasi), jadi tidak ada file
    `zukay_who_` maupun pelapor Lua terpisah.

    Catatan penamaan penanda: aplikasi menamai file penanda dengan `markerKey()` clone, yaitu
    label manual → username hasil deteksi cookie → nama package. Karena itu script menulis
    penanda untuk SEMUA alias yang relevan (`cfg.Username` dan `LocalPlayer.Name` bila beda),
    sehingga heartbeat tetap terbaca berapa pun label yang dipakai di aplikasi.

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

-- Sesi dijaga per (PlaceId, JobId): teleport/rejoin ke server lain harus memulai ulang monitor,
-- sedangkan double-inject di server yang sama diabaikan.
local sessionKey = tostring(game.PlaceId) .. "|" .. tostring(game.JobId)
if getgenv().ZukayMonitorRunning and getgenv().ZukaySessionKey == sessionKey then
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
getgenv().ZukaySessionKey = sessionKey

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

-- Service diambil lebih awal karena helper alias penanda butuh Players.LocalPlayer.
local Players     = game:GetService("Players")
local Teleport    = game:GetService("TeleportService")
local GuiService  = game:GetService("GuiService")
local LocalPlayer = Players.LocalPlayer

-- Semua alias penanda: cfg.Username (label dari aplikasi) DAN nama LocalPlayer. Aplikasi memakai
-- markerKey() = label manual → username hasil deteksi cookie → package, jadi menulis keduanya
-- membuat heartbeat tetap terbaca berapa pun label clone di aplikasi.
local function nameAliases()
    local out = {}
    local seen = {}
    local function add(name)
        if type(name) == "string" and name ~= "" and not seen[name] then
            seen[name] = true
            table.insert(out, name)
        end
    end
    add(cfg.Username)
    local lp = Players.LocalPlayer
    if lp and lp.Name then add(lp.Name) end
    if #out == 0 then add("unknown") end
    return out
end

-- Semua file penanda untuk satu jenis (mis. "_hb.txt") pada semua alias.
local function markerFiles(kind)
    local out = {}
    for _, name in ipairs(nameAliases()) do
        table.insert(out, name .. kind)
    end
    return out
end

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
    -- Buang newline di ujung: app mem-parse isi file sebagai angka/token tunggal.
    local text = tostring(content):gsub("[\r\n]+$", "")
    local written = 0
    for _, dir in ipairs(allWorkspaces()) do
        if dirExists(dir) then
            if pcall(writefile, dir .. name, text) then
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

-- Tulis satu jenis penanda untuk semua alias ke semua workspace.
local function writeMarker(kind, content)
    local written = 0
    for _, name in ipairs(markerFiles(kind)) do
        written = written + writeAll(name, content)
    end
    return written
end

-- Baca nilai pertama yang ditemukan dari semua alias satu jenis penanda.
local function readMarker(kind)
    for _, name in ipairs(markerFiles(kind)) do
        local value = readAll(name)
        if value and value ~= "" then
            return value
        end
    end
    return nil
end

-- Hapus satu jenis penanda untuk semua alias.
local function clearMarker(kind)
    local touched = 0
    for _, name in ipairs(markerFiles(kind)) do
        touched = touched + clearAll(name)
    end
    return touched
end

--------------------------------------------------------------------------------
-- State & service
--------------------------------------------------------------------------------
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

    writeMarker("_kick.txt", tostring(os.time()))
    log("kick marker:", reason or "manual")

    if not cfg.AutoRejoin then return end
    task.wait(cfg.RejoinDelay)

    local placeId = game.PlaceId
    -- Utamakan server tujuan dari aplikasi (_target.txt = hasil sebar _sid.txt antar clone);
    -- kalau tidak ada, tetap di server sendiri.
    local jobId = readMarker("_target.txt")
    if not jobId or jobId == "" then
        jobId = game.JobId
    end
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
task.spawn(function()
    while getgenv().ZukayMonitorRunning do
        State.counter = State.counter + 1

        -- _hb.txt: angka monoton; Android membandingkan dengan counter sebelumnya.
        -- math.floor + %d supaya yang tertulis "3", bukan "3.0" (Lua 5.1 menulis float).
        writeMarker("_hb.txt", string.format("%d", math.floor(State.counter)))

        -- _job.txt: JobId cadangan (beberapa versi aplikasi membacanya).
        if game.JobId and game.JobId ~= "" then
            writeMarker("_job.txt", game.JobId)

            -- _sid.txt adalah SUMBER anti-public-server: aplikasi membacanya lalu
            -- menyebarkannya menjadi _target.txt untuk clone lain. Jadi harus DITULIS
            -- di sini, bukan sekadar dibaca.
            writeMarker("_sid.txt", game.JobId)
        end

        local target = readMarker("_target.txt")

        log("hb", State.counter, "job:", game.JobId or "-", "target:", target or "-")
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
        clearMarker("_hb.txt")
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
