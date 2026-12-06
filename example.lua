# Example konfigurasi
getgenv().ZukayConfig = {
    HeartbeatInterval = 2.0,
    AutoRejoin = true,
    Debug = true,
}
loadstring(game:HttpGet("https://raw.githubusercontent.com/zukayyy/zukay-monitoring/main/ZukayRejoinMonitor.lua"))()
