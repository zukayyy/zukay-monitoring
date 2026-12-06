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
local lp = { Name = "akun1", AncestryChanged = sig("ancestry") }
game = { PlaceId = 12345, JobId = "job-abc",
  GetService = function(_, n)
    if n == "Players" then return { LocalPlayer = lp } end
    if n == "TeleportService" then return { TeleportToPlaceInstance = function() end, Teleport = function() end } end
    if n == "GuiService" then return { ErrorMessageChanged = sig("gui") } end
    error("unknown service "..tostring(n)) end }
os.execute("rm -f "..testRoot.."*")
writefile(testRoot.."akun1_sid.txt", "server-token-XYZ\n")
genv.ZukayConfig = { WorkspaceDirs = { testRoot }, CloneCount = 0 }
dofile("/root/zukay-monitoring/ZukayRejoinMonitor.lua")
for _, fn in ipairs(scheduled) do fn() end
local function slurp(n) local fh = io.open(testRoot..n, "r"); if not fh then return nil end local d = fh:read("*a"); fh:close(); return d end
local hb, job = slurp("akun1_hb.txt"), slurp("akun1_job.txt")
assert(hb and hb:match("%d"), "_hb.txt harus angka, dapat: "..tostring(hb))
assert(job == "job-abc", "_job.txt harus JobId, dapat: "..tostring(job))
print("OK  akun1_hb.txt   =", hb)
print("OK  akun1_job.txt  =", job)
listeners["gui"]("Disconnected from the server")
local kick = slurp("akun1_kick.txt")
assert(kick and #kick > 0, "_kick.txt harus ditulis")
print("OK  akun1_kick.txt = true")
assert(type(genv.Zukay) == "table", "API Zukay harus ada")
local st = genv.Zukay.Status()
print("OK  Status counter="..st.counter.." user="..st.username.." canWrite="..tostring(st.canWrite))
print("SEMUA ASSERT LOLOS")
