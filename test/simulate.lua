local testRoot = "/tmp/zukay-sim/"
local genv = {}
_G.getgenv = function() return genv end
function writefile(p, c) local fh = assert(io.open(p, "w")); fh:write(tostring(c)); fh:close() end
function readfile(p) local fh = io.open(p, "r"); if not fh then error("no file: "..p) end local d = fh:read("*a"); fh:close(); return d end
function isfile(p) local fh = io.open(p, "r"); if fh then fh:close(); return true end return false end
function isfolder(p) return p == testRoot end
local scheduled, waitCalls = {}, 0
task = { wait = function() waitCalls = waitCalls + 1; if waitCalls >= 3 then genv.ZukayMonitorRunning = nil end end,
         spawn = function(fn) table.insert(scheduled, fn) end }
local listeners = {}
local function sig(n) return { Connect = function(_, fn) listeners[n] = fn end } end
local lp = { Name = "akun1", UserId = 987654, AncestryChanged = sig("ancestry") }
local teleportTo = nil
game = { PlaceId = 12345, JobId = "job-abc",
  GetService = function(_, n)
    if n == "Players" then return { LocalPlayer = lp } end
    if n == "TeleportService" then return {
        TeleportToPlaceInstance = function(_, place, job) teleportTo = job end,
        Teleport = function() teleportTo = "(teleport)" end } end
    if n == "GuiService" then return { ErrorMessageChanged = sig("gui") } end
    error("unknown service "..tostring(n)) end }
os.execute("rm -f "..testRoot.."*")
-- Aplikasi menyebarkan server target antar clone lewat _target.txt.
writefile(testRoot.."akun1_target.txt", "job-target-999\n")
-- Skenario penting: aplikasi memakai label manual "Slot-A" yang BEDA dari LocalPlayer.Name.
-- Karena markerKey() memakai label itu, script harus tetap menulis penanda untuk "Slot-A".
genv.ZukayConfig = { Username = "Slot-A", WorkspaceDirs = { testRoot }, CloneCount = 0 }
dofile("/root/zukay-monitoring/ZukayRejoinMonitor.lua")
for _, fn in ipairs(scheduled) do fn() end
local function slurp(n) local fh = io.open(testRoot..n, "r"); if not fh then return nil end local d = fh:read("*a"); fh:close(); return d end
local hb, job, sid = slurp("akun1_hb.txt"), slurp("akun1_job.txt"), slurp("akun1_sid.txt")
local who = slurp("zukay_who_akun1.txt")
assert(hb and hb:match("%d"), "_hb.txt harus angka, dapat: "..tostring(hb))
assert(job == "job-abc", "_job.txt harus JobId, dapat: "..tostring(job))
assert(sid == "job-abc", "_sid.txt harus JobId server, dapat: "..tostring(sid))
-- Identitas kini murni dari cookie di aplikasi: script TIDAK boleh menulis zukay_who_*.txt.
assert(who == nil, "zukay_who_ harus tidak dibuat lagi, dapat: "..tostring(who))
print("OK  akun1_hb.txt      =", hb)
print("OK  akun1_job.txt     =", job)
print("OK  akun1_sid.txt     =", sid)
print("OK  zukay_who_akun1.txt = tidak dibuat (identitas dari cookie)")

-- Alias label manual harus ikut tertulis supaya heartbeat terbaca aplikasi (markerKey = label).
local aliasHb = slurp("Slot-A_hb.txt")
assert(aliasHb and aliasHb:match("%d"), "Slot-A_hb.txt (alias label) harus ada, dapat: "..tostring(aliasHb))
print("OK  Slot-A_hb.txt     =", aliasHb)

listeners["gui"]("Disconnected from the server")
local kick = slurp("akun1_kick.txt")
assert(kick and #kick > 0, "_kick.txt harus ditulis")
assert(teleportTo == "job-target-999", "rejoin harus memakai _target.txt, dapat: "..tostring(teleportTo))
print("OK  akun1_kick.txt    = true (rejoin ke "..teleportTo..")")
assert(type(genv.Zukay) == "table", "API Zukay harus ada")
local st = genv.Zukay.Status()
print("OK  Status counter="..st.counter.." user="..st.username.." canWrite="..tostring(st.canWrite))
print("SEMUA ASSERT LOLOS")
