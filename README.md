# Zukay Monitoring

Script Lua untuk **Zukay Rejoiner** (aplikasi Android). Script ini menjembatani sesi Roblox
di executor dengan aplikasi Android lewat **file penanda** di folder Workspace.

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/zukayyy/zukay-monitoring/main/ZukayRejoinMonitor.lua"))()
```

## File yang ditulis

| File | Isi | Dibaca oleh aplikasi |
|---|---|---|
| `<username>_hb.txt` | counter heartbeat, naik terus | `RejoinCore.readHeartbeat` |
| `<username>_kick.txt` | dibuat saat kick/disconnect | `RejoinCore.runMonitoring` |
| `<username>_sid.txt` | `game.JobId` server saat ini | `RejoinCore.spreadServerTarget` |
| `<username>_job.txt` | `game.JobId` (cadangan) | (cadangan rejoin) |
| `<username>_target.txt` | **dibaca** oleh script (bukan ditulis) | dari aplikasi, isi = JobId tujuan |

`<username>` = alias penanda. Script menulis untuk **semua** alias yang relevan: `cfg.Username`
(label manual dari aplikasi) **dan** `LocalPlayer.Name` bila berbeda. Ini penting karena aplikasi
menamai file penanda dengan `CloneData.markerKey()` = label manual → username hasil deteksi cookie →
nama package; kalau label manual berbeda dari username Roblox, heartbeat harus tetap terbaca.

Identitas akun TIDAK ditulis oleh script ini: aplikasi membacanya langsung dari cookie
`.ROBLOSECURITY` tiap clone (lihat `RobloxAccounts`), jadi tidak ada file `zukay_who_` maupun
pelapor Lua terpisah.

Sesi dijaga per `(PlaceId, JobId)`: inject ulang di server yang sama diabaikan, tetapi setelah
rejoin/teleport ke server lain monitor otomatis bisa jalan lagi (flag tidak "nyangkut").

## Folder Workspace

```
/storage/emulated/0/Delta/Workspace/
/storage/emulated/0/LimeHub/workspace/
/storage/emulated/0/Arceus X/Workspace/
/storage/emulated/0/RobloxClone001..012/Arceus X/Workspace/
```

Script hanya menulis ke folder yang **sudah ada** (tidak membuat folder baru).

## Konfigurasi

```lua
getgenv().ZukayConfig = {
    Username          = "akun1",   -- paksa nama, default LocalPlayer.Name
    WorkspaceDirs     = { "/storage/emulated/0/Delta/Workspace/" },
    HeartbeatInterval = 2.0,       -- detik
    AutoRejoin        = true,      -- teleport sendiri saat disconnect
    RejoinDelay       = 5.0,
    CloneCount        = 12,        -- 0 = jangan sentuh folder RobloxCloneNNN
    Debug             = false,
}
loadstring(game:HttpGet(".../ZukayRejoinMonitor.lua"))()
```

API runtime: `getgenv().Zukay.Rejoin()`, `.Stop()`, `.Status()`, `.Config`.

## Syarat di sisi executor

- Butuh `writefile()` / `readfile()` (dan opsional `isfile`, `delfile`, `isfolder`).
- Bila executor tidak menyediakan `writefile`, script tetap jalan tapi akan memberi
  peringatan bahwa file heartbeat tidak bisa dibuat — aplikasi lalu menganggap sesi mati.
- Aplikasi menjalankan `chmod 666` pada file penanda agar bisa dibaca lintas proses.

## Test lokal

Tanpa Roblox, logika bisa diuji dengan simulator yang men-stub `game`, `task`, dan
`writefile`:

```bash
lua5.4 /tmp/zukay-runner/simulate.lua   # butuh repo dieksekusi dari foldernya
```

## Catatan

- Tidak ada key, HWID, atau request jaringan.
- `_kick.txt` sengaja ditulis **sebelum** teleport agar aplikasi sempat menandai restart.
