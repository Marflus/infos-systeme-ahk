#Requires AutoHotkey v2.0
#SingleInstance Force
A_MaxHotkeysPerInterval := 1000

; ===== configuration (config.ini, cree au premier lancement a partir de config.exemple.ini) =====
global cfgFile := A_ScriptDir "\config.ini"
if !FileExist(cfgFile)
    FileCopy(A_ScriptDir "\config.exemple.ini", cfgFile)
global cfgKey := Trim(IniRead(cfgFile, "touche", "raccourci", "#+i"))
global cfgMode := Trim(IniRead(cfgFile, "touche", "mode", "maintenir"))

; ===== icone dans la barre des taches =====
A_IconTip := "Infos systeme  (" cfgKey ")"
A_TrayMenu.Insert("1&", "Modifier la config", (*) => Run('notepad.exe "' cfgFile '"'))
A_TrayMenu.Insert("2&", "Lancer au demarrage", StartupToggle)
A_TrayMenu.Insert("3&")
if FileExist(StartupLnk())
    A_TrayMenu.Check("Lancer au demarrage")

StartupLnk() => A_Startup "\" RegExReplace(A_ScriptName, "i)\.ahk$") ".lnk"

StartupToggle(name, pos, menu)
{
    lnk := StartupLnk()
    if FileExist(lnk)
        FileDelete(lnk), menu.Uncheck(name)
    else
        FileCreateShortcut(A_ScriptFullPath, lnk, A_ScriptDir), menu.Check(name)
}

; ===== raccourci choisi dans config.ini =====
try Hotkey(cfgKey, OverlayKey)
catch
{
    MsgBox("Raccourci invalide dans config.ini : " cfgKey "`n`nExemples : #+e (Win+Maj+E), ^+F1, +#F23 (touche Copilot)", "Infos systeme", "Icon!")
    Run('notepad.exe "' cfgFile '"')
    ExitApp()
}

~Esc::OverlayOff()

; maintenir = visible tant que la touche est enfoncee ; basculer = un appui affiche, un autre cache
OverlayKey(hk)
{
    global cfgMode
    k := KeyBase(hk)
    if (cfgMode = "basculer")
    {
        if OverlayVisible()
            OverlayOff()
        else
            OverlayOn()
        KeyWait(k)
        return
    }
    if OverlayVisible()
        return
    OverlayOn()
    KeyWait(k, "T60")
    OverlayOff()
}

; touche a surveiller pour le relachement : "#+e" -> "e", "+#F23" -> "F23", "CapsLock & x" -> "x"
KeyBase(hk) => RegExReplace(Trim(RegExReplace(RegExReplace(hk, "i)\s+up$"), ".*&")), "^[\^!+#<>*~$]+(?=.)")

OverlayOn() => StatsShow()
OverlayVisible() => StatsVisible()
OverlayOff()
{
    if OverlayVisible()
        StatsHide()
}

; ===== GDI+ (dessin) =====
DllCall("LoadLibrary", "Str", "gdiplus", "Ptr")
gdipIn := Buffer(24, 0), NumPut("UInt", 1, gdipIn)
DllCall("gdiplus\GdiplusStartup", "UPtr*", &gdipTok := 0, "Ptr", gdipIn, "Ptr", 0)

; ===== infos systeme (CPU, GPU, RAM, temperature, reseau, batterie, applis, stockage, Claude) =====
global statsGui := 0, statsAlpha := 0, statsW := 680, statsH := 624, statsTop := []
global statsVal := Map("cpu", 0, "ram", 0, "ramTxt", "", "gpu", 0, "temp", "", "down", 0, "up", 0, "wifi", -1, "bat", "", "batW", 0, "batAC", 0, "batTime", "", "batFull", 0, "batHealth", "", "batCycles", 0)
global statsHist := Map("cpu", [], "ram", [], "gpu", [], "temp", [], "down", [], "up", [])
global claudePct := "", claudeWeek := "", claudeReset := "", claudeWeekReset := "", claudeTxt := "", claudeReq := 0, claudeStep := "", claudeAt := 0
for dll in ["pdh", "wlanapi", "setupapi"]
    DllCall("LoadLibrary", "Str", dll, "Ptr")
global gpuName := DetectGpu(), diskNoPwsh := false
global claudeKickAt := 0, claudeKickPid := 0
; carte Claude : seulement si Claude Code est installe et connecte (claude=non dans config.ini pour la cacher)
global claudeOn := IniRead(cfgFile, "options", "claude", "auto") != "non" && FileExist(EnvGet("USERPROFILE") "\.claude\.credentials.json")
SetTimer(StatsSample, 1000)
if claudeOn
    SetTimer(ClaudeBoot, -20000)
; stockage par categorie : analyse en arriere-plan 1 min apres le lancement puis toutes les 6 h (PowerShell 7)
SetTimer(() => DiskScan(), -60000)
SetTimer(DiskScan, 21600000)

StatsVisible()
{
    global statsGui
    return statsGui && DllCall("IsWindowVisible", "Ptr", statsGui.Hwnd)
}

; nom court de la carte graphique (la dediee si il y en a une)
DetectGpu()
{
    best := ""
    try for v in ComObjGet("winmgmts:").ExecQuery("SELECT Name FROM Win32_VideoController")
    {
        n := v.Name
        if InStr(n, "Microsoft") || InStr(n, "Virtual")
            continue
        if (best = "" || RegExMatch(n, "i)NVIDIA|Radeon RX|Arc A"))
            best := n
    }
    best := RegExReplace(best, "i)\((R|TM)\)|NVIDIA|GeForce|AMD|Laptop|GPU|Graphics|Corporation")
    return SubStr(Trim(RegExReplace(best, "\s+", " ")), 1, 16)
}

StatsShow()
{
    global statsGui, statsAlpha, statsW, statsH, claudeOn
    if !statsGui
        statsGui := Gui("+AlwaysOnTop -Caption +ToolWindow +E0x80020 -DPIScale")
    if claudeOn
        try ClaudeStart()
    try StatsTopApps()
    try StatsTopCpu()
    statsAlpha := 0
    MonitorGetWorkArea(MonitorGetPrimary(), &l, &t, &r, &b)
    pw := Round(statsW * A_ScreenDPI / 96), ph := Round(statsH * A_ScreenDPI / 96)
    statsGui.Show("NoActivate x" (l + (r - l - pw) // 2) " y" (t + (b - t - ph) // 2) " w" pw " h" ph)
    StatsDraw()
    StatsFade(255)
}

StatsHide()
{
    global statsGui
    StatsFade(0)
    statsGui.Hide()
}

StatsFade(target)
{
    global statsGui, statsAlpha
    loop 6
    {
        statsAlpha := Round(statsAlpha + (target - statsAlpha) / (7 - A_Index))
        DllCall("UpdateLayeredWindow", "Ptr", statsGui.Hwnd, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr", 0, "UInt", 0, "UInt*", 0x01000000 | statsAlpha << 16, "UInt", 2)
        Sleep(12)
    }
}

StatsSample()
{
    global statsGui, statsVal, statsHist
    static pdh := PdhStart(), tick := 0
    DllCall("pdh\PdhCollectQueryData", "Ptr", pdh.q)
    v := statsVal
    v["cpu"] := CpuSample()
    ms := Buffer(64, 0), NumPut("UInt", 64, ms)
    DllCall("GlobalMemoryStatusEx", "Ptr", ms)
    tot := NumGet(ms, 8, "Int64")
    v["ram"] := NumGet(ms, 4, "UInt")
    v["ramTxt"] := StrReplace(Round((tot - NumGet(ms, 16, "Int64")) / 2**30, 1), ".", ",") " / " Round(tot / 2**30) " Go"
    v["gpu"] := Round(Min(PdhVal(pdh.gpu, false), 100))
    t := PdhVal(pdh.temp, true)
    v["temp"] := t > 0 ? Round(t / 10 - 273.15) : ""
    v["down"] := PdhVal(pdh.down, true), v["up"] := PdhVal(pdh.up, true)
    if !Mod(tick, 5)
        v["wifi"] := WifiSignal()
    if !Mod(tick, 2)
        try BatteryRead(v)
    tick++
    for k, a in statsHist
    {
        a.Push(v[k] = "" ? 0 : v[k])
        if (a.Length > 60)
            a.RemoveAt(1)
    }
    try ClaudePoll()
    if (statsGui && DllCall("IsWindowVisible", "Ptr", statsGui.Hwnd))
    {
        if !Mod(tick, 2)
            try StatsTopApps()
            try StatsTopCpu()
        StatsDraw()
    }
}

CpuSample()
{
    static prev := [0, 0]
    DllCall("GetSystemTimes", "Int64*", &idle := 0, "Int64*", &kern := 0, "Int64*", &user := 0)
    d := kern + user - prev[2], i := idle - prev[1]
    prev := [idle, kern + user]
    return d > 0 ? Round(100 * (d - i) / d) : 0
}

PdhStart()
{
    DllCall("pdh\PdhOpenQueryW", "Ptr", 0, "UPtr", 0, "Ptr*", &q := 0)
    o := {q: q}
    for k, p in Map("gpu", "\GPU Engine(*engtype_3D)\Utilization Percentage", "temp", "\Thermal Zone Information(*)\High Precision Temperature", "down", "\Network Interface(*)\Bytes Received/sec", "up", "\Network Interface(*)\Bytes Sent/sec")
    {
        DllCall("pdh\PdhAddEnglishCounterW", "Ptr", q, "Str", p, "UPtr", 0, "Ptr*", &c := 0)
        o.%k% := c
    }
    return o
}

PdhVal(c, useMax)
{
    size := 0, n := 0
    DllCall("pdh\PdhGetFormattedCounterArrayW", "Ptr", c, "UInt", 0x8200, "UInt*", &size, "UInt*", &n, "Ptr", 0)
    if !size
        return 0
    buf := Buffer(size, 0)
    if DllCall("pdh\PdhGetFormattedCounterArrayW", "Ptr", c, "UInt", 0x8200, "UInt*", &size, "UInt*", &n, "Ptr", buf)
        return 0
    r := 0
    loop n
        x := NumGet(buf, (A_Index - 1) * 24 + 16, "Double"), r := useMax ? Max(r, x) : r + x
    return r
}

; 3 applis qui prennent le plus de RAM (memoire privee, regroupee par nom comme le Gestionnaire des taches)
StatsTopApps()
{
    global statsTop
    static q := 0, c := 0
    if !q
    {
        DllCall("pdh\PdhOpenQueryW", "Ptr", 0, "UPtr", 0, "Ptr*", &q)
        DllCall("pdh\PdhAddEnglishCounterW", "Ptr", q, "Str", "\Process(*)\Working Set - Private", "UPtr", 0, "Ptr*", &c)
    }
    DllCall("pdh\PdhCollectQueryData", "Ptr", q)
    size := 0, n := 0
    DllCall("pdh\PdhGetFormattedCounterArrayW", "Ptr", c, "UInt", 0x8400, "UInt*", &size, "UInt*", &n, "Ptr", 0)
    if !size
        return
    buf := Buffer(size, 0)
    if DllCall("pdh\PdhGetFormattedCounterArrayW", "Ptr", c, "UInt", 0x8400, "UInt*", &size, "UInt*", &n, "Ptr", buf)
        return
    m := Map()
    loop n
    {
        name := RegExReplace(StrGet(NumGet(buf, (A_Index - 1) * 24, "Ptr")), "#\d+$")
        if (name = "_Total" || name = "Idle")
            continue
        m[name] := (m.Has(name) ? m[name] : 0) + NumGet(buf, (A_Index - 1) * 24 + 16, "Int64")
    }
    top := []
    loop 3
    {
        best := "", bv := 0
        for k, val in m
            if (val > bv)
                best := k, bv := val
        if (best = "")
            break
        top.Push([StrUpper(SubStr(best, 1, 1)) SubStr(best, 2), bv])
        m.Delete(best)
    }
    statsTop := top
}

WifiSignal()
{
    static h := 0
    if !h
        DllCall("wlanapi\WlanOpenHandle", "UInt", 2, "Ptr", 0, "UInt*", &ver := 0, "Ptr*", &h)
    q := -1
    if !DllCall("wlanapi\WlanEnumInterfaces", "Ptr", h, "Ptr", 0, "Ptr*", &list := 0)
    {
        if (NumGet(list, 0, "UInt") && !DllCall("wlanapi\WlanQueryInterface", "Ptr", h, "Ptr", list + 8, "Int", 7, "Ptr", 0, "UInt*", &sz := 0, "Ptr*", &d := 0, "Ptr", 0))
        {
            q := NumGet(d, 576, "UInt")
            DllCall("wlanapi\WlanFreeMemory", "Ptr", d)
        }
        DllCall("wlanapi\WlanFreeMemory", "Ptr", list)
    }
    return q
}

; batterie : % et secteur via Windows, watts / capacite / sante / cycles via le pilote de batterie
BatteryRead(v)
{
    static h := "", tag := 0
    sps := Buffer(12, 0)
    DllCall("GetSystemPowerStatus", "Ptr", sps)
    pct := NumGet(sps, 2, "UChar"), life := NumGet(sps, 4, "UInt")
    v["batAC"] := NumGet(sps, 0, "UChar") = 1
    v["bat"] := pct = 255 ? "" : pct
    v["batTime"] := life = 0xFFFFFFFF ? "" : life // 60, v["batW"] := 0
    if (h = "")
        h := BatteryOpen(&tag, v)
    if (h = -1)
        return
    ws := Buffer(20, 0), NumPut("UInt", tag, ws), st := Buffer(16, 0)
    if !DllCall("DeviceIoControl", "Ptr", h, "UInt", 0x29404C, "Ptr", ws, "UInt", 20, "Ptr", st, "UInt", 16, "UInt*", &n := 0, "Ptr", 0)
    {
        DllCall("CloseHandle", "Ptr", h), h := ""
        return
    }
    cap := NumGet(st, 4, "UInt"), rate := NumGet(st, 12, "Int")
    if (rate = -2147483648)
        return
    v["batW"] := rate / 1000
    full := v["batFull"]
    v["batTime"] := rate < 0 ? Round(cap / -rate * 60) : (rate > 0 && full > cap) ? Round((full - cap) / rate * 60) : ""
}

BatteryOpen(&tag, v)
{
    guid := Buffer(16)
    DllCall("ole32\CLSIDFromString", "Str", "{72631E54-78A4-11D0-BCF7-00AA00B7B32A}", "Ptr", guid)
    hdev := DllCall("setupapi\SetupDiGetClassDevsW", "Ptr", guid, "Ptr", 0, "Ptr", 0, "UInt", 0x12, "Ptr")
    if (hdev = -1)
        return -1
    h := -1, did := Buffer(32, 0), NumPut("UInt", 32, did)
    if DllCall("setupapi\SetupDiEnumDeviceInterfaces", "Ptr", hdev, "Ptr", 0, "Ptr", guid, "UInt", 0, "Ptr", did)
    {
        DllCall("setupapi\SetupDiGetDeviceInterfaceDetailW", "Ptr", hdev, "Ptr", did, "Ptr", 0, "UInt", 0, "UInt*", &need := 0, "Ptr", 0)
        det := Buffer(Max(need, 8), 0), NumPut("UInt", 8, det)
        if DllCall("setupapi\SetupDiGetDeviceInterfaceDetailW", "Ptr", hdev, "Ptr", did, "Ptr", det, "UInt", det.Size, "Ptr", 0, "Ptr", 0)
            h := DllCall("CreateFileW", "Ptr", det.Ptr + 4, "UInt", 0xC0000000, "UInt", 3, "Ptr", 0, "UInt", 3, "UInt", 0x80, "Ptr", 0, "Ptr")
    }
    DllCall("setupapi\SetupDiDestroyDeviceInfoList", "Ptr", hdev)
    if (h = -1)
        return -1
    if (!DllCall("DeviceIoControl", "Ptr", h, "UInt", 0x294040, "UInt*", 0, "UInt", 4, "UInt*", &t := 0, "UInt", 4, "UInt*", &n := 0, "Ptr", 0) || !t)
    {
        DllCall("CloseHandle", "Ptr", h)
        return -1
    }
    tag := t
    q := Buffer(12, 0), NumPut("UInt", t, q), bi := Buffer(36, 0)
    if DllCall("DeviceIoControl", "Ptr", h, "UInt", 0x294044, "Ptr", q, "UInt", 12, "Ptr", bi, "UInt", 36, "UInt*", &n, "Ptr", 0)
    {
        design := NumGet(bi, 12, "UInt"), full := NumGet(bi, 16, "UInt")
        v["batFull"] := full, v["batHealth"] := design ? Round(100 * full / design) : "", v["batCycles"] := NumGet(bi, 32, "UInt")
    }
    return h
}

Gp(fn, args*) => DllCall("gdiplus\Gdip" fn, args*)

FmtRate(b) => b < 1048576 ? Round(b / 1024) " Ko/s" : StrReplace(Round(b / 1048576, 1), ".", ",") " Mo/s"

FmtGo(b) => b >= 1000 * 2**30 ? StrReplace(Round(b / 2**40, 2), ".", ",") " To" : b >= 2**30 ? StrReplace(Round(b / 2**30, 1), ".", ",") " Go" : Round(b / 2**20) " Mo"

FmtDur(m) => m >= 1440 ? m // 1440 " j " Mod(m // 60, 24) " h" : m >= 60 ? m // 60 " h " Format("{:02}", Mod(m, 60)) : m " min"

StatsDraw()
{
    global statsGui, statsAlpha, statsW, statsH, statsVal, statsHist, gpuName, claudeOn
    v := statsVal, h := statsHist, s := A_ScreenDPI / 96
    pw := Round(statsW * s), ph := Round(statsH * s)
    bi := Buffer(40, 0), NumPut("UInt", 40, "Int", pw, "Int", -ph, "UShort", 1, "UShort", 32, bi)
    hbm := DllCall("CreateDIBSection", "Ptr", 0, "Ptr", bi, "UInt", 0, "Ptr*", 0, "Ptr", 0, "UInt", 0, "Ptr")
    hdc := DllCall("CreateCompatibleDC", "Ptr", 0, "Ptr"), obm := DllCall("SelectObject", "Ptr", hdc, "Ptr", hbm, "Ptr")
    Gp("CreateFromHDC", "Ptr", hdc, "Ptr*", &g := 0)
    Gp("SetSmoothingMode", "Ptr", g, "Int", 4)
    Gp("SetTextRenderingHint", "Ptr", g, "Int", 4)
    Gp("ScaleWorldTransform", "Ptr", g, "Float", s, "Float", s, "Int", 0)
    Gp("GraphicsClear", "Ptr", g, "UInt", 0)
    FillRound(g, 0xFF2C2C2C, 0, 0, statsW, statsH, 14)
    FillRound(g, 0xFF141414, 1, 1, statsW - 2, statsH - 2, 13)

    DrawHeader(g)
    Tile(g, 16, 64, "CPU", 0x60A5FA, v["cpu"] " %", v.Get("cpuTop", ""), h["cpu"], 0, 100, v["cpu"], 60, 85)
    Tile(g, 236, 64, "GPU", 0x34D399, v["gpu"] " %", gpuName, h["gpu"], 0, 100, v["gpu"], 60, 85)
    Tile(g, 456, 64, "Temp" Chr(0xE9) "rature CPU", 0xFB923C, v["temp"] = "" ? Chr(0x2014) : v["temp"] " " Chr(0xB0) "C", "", h["temp"], 30, 90, v["temp"], 70, 85)
    Tile(g, 16, 180, "RAM", 0xA78BFA, v["ram"] " %", v["ramTxt"], h["ram"], 0, 100, v["ram"], 80, 90)
    DrawNet(g, 236, 180, v, h)
    DrawBattery(g, 456, 180, v)
    if claudeOn
        DrawApps(g, 16, 296), DrawClaude(g, 236, 296)
    else
        DrawApps(g, 16, 296, 648)
    DrawStorage(g, 16, 438)

    sz := Buffer(8), NumPut("Int", pw, "Int", ph, sz)
    DllCall("UpdateLayeredWindow", "Ptr", statsGui.Hwnd, "Ptr", 0, "Ptr", 0, "Ptr", sz, "Ptr", hdc, "Int64*", 0, "UInt", 0, "UInt*", 0x01000000 | statsAlpha << 16, "UInt", 2)
    Gp("DeleteGraphics", "Ptr", g)
    DllCall("SelectObject", "Ptr", hdc, "Ptr", obm), DllCall("DeleteObject", "Ptr", hbm), DllCall("DeleteDC", "Ptr", hdc)
}

DrawHeader(g)
{
    global statsW
    Txt(g, FormatTime(, "HH:mm"), 18, 12, 90, 26, 0xFFFFFFFF, "Segoe UI Semibold")
    Txt(g, FormatTime(, "dddd d MMMM"), 98, 25, 240, 13, 0xFF9CA3AF)
    Txt(g, StrLower(A_ComputerName), statsW - 236, 15, 220, 13, 0xFFFFFFFF, , 2)
    Txt(g, "allum" Chr(0xE9) " depuis " FmtDur(DllCall("GetTickCount64", "Int64") // 60000), statsW - 236, 33, 220, 11, 0xFF6B7280, , 2)
}

Card(g, x, y, w, h, name, rgb, info := "")
{
    FillRound(g, 0xFF1E1E1E, x, y, w, h, 12)
    FillRound(g, 0xFF000000 | rgb, x + 14, y + 15, 6, 6, 3)
    Txt(g, name, x + 26, y + 10, 140, 12, 0xFF9CA3AF)
    Txt(g, info, x + w - 124, y + 10, 110, 12, 0xFF6B7280, , 2)
}

Tile(g, x, y, name, rgb, val, info, hist, lo, hi, cur, warn, crit)
{
    Card(g, x, y, 208, 104, name, rgb, info)
    col := (cur = "") ? 0xFFFFFFFF : cur >= crit ? 0xFFF87171 : cur >= warn ? 0xFFFBBF24 : 0xFFFFFFFF
    Txt(g, val, x + 12, y + 26, 184, 24, col, "Segoe UI Semibold")
    Spark(g, hist, x + 14, y + 64, 180, 28, lo, hi, rgb)
}

DrawNet(g, x, y, v, h)
{
    Card(g, x, y, 208, 104, "R" Chr(0xE9) "seau", 0x22D3EE)
    q := v["wifi"]
    if (q >= 0)
    {
        Txt(g, "Wi-Fi " q " %", x + 64, y + 10, 100, 12, 0xFF6B7280, , 2)
        loop 4
            FillRound(g, q >= A_Index * 25 - 10 ? 0xFF22D3EE : 0xFF3A3A3A, x + 172 + (A_Index - 1) * 6, y + 20 - A_Index * 3, 4, A_Index * 3 + 2, 1)
    }
    Txt(g, Chr(0x2193) " " FmtRate(v["down"]), x + 12, y + 28, 130, 20, 0xFFFFFFFF, "Segoe UI Semibold")
    Txt(g, Chr(0x2191) " " FmtRate(v["up"]), x + 104, y + 33, 90, 12, 0xFFF472B6, , 2)
    Txt(g, "pic " FmtRate(MaxArr(h["down"])), x + 104, y + 49, 90, 10, 0xFF6B7280, , 2)
    dl := [], ul := []
    for z in h["down"]
        dl.Push(Log(1 + z / 1024))
    for z in h["up"]
        ul.Push(Log(1 + z / 1024))
    hi := Max(2.5, MaxArr(dl), MaxArr(ul)) * 1.1
    Spark(g, dl, x + 14, y + 64, 180, 28, 0, hi, 0x22D3EE)
    Spark(g, ul, x + 14, y + 64, 180, 28, 0, hi, 0xF472B6, false)
}

DrawBattery(g, x, y, v)
{
    b := v["bat"], w := v["batW"], t := v["batTime"]
    bc := b = "" ? 0x9CA3AF : b <= 15 ? 0xF87171 : b <= 30 ? 0xFBBF24 : 0x4ADE80
    Card(g, x, y, 208, 104, "Batterie", bc, v["batHealth"] = "" ? "" : "sant" Chr(0xE9) " " v["batHealth"] " %")
    Txt(g, b = "" ? Chr(0x2014) : b " %", x + 12, y + 26, 110, 24, (b != "" && b <= 15) ? 0xFFF87171 : 0xFFFFFFFF, "Segoe UI Semibold")
    Txt(g, !v["batAC"] ? "sur batterie" : w > 0.1 ? "en charge" : "branch" Chr(0xE9), x + 104, y + 35, 90, 12, v["batAC"] ? 0xFF4ADE80 : 0xFF9CA3AF, , 2)
    Bar(g, x + 14, y + 64, 180, 6, b, 0xFF000000 | bc)
    ws := Abs(w) < 0.1 ? "" : (w > 0 ? "+" : Chr(0x2212)) StrReplace(Round(Abs(w), 1), ".", ",") " W"
    tt := t = "" ? "" : w > 0.1 ? "plein dans " FmtDur(t) : FmtDur(t)
    Txt(g, ws (ws != "" && tt != "" ? "  " Chr(0xB7) "  " : "") tt, x + 14, y + 78, 150, 11, 0xFF9CA3AF)
    Txt(g, (v["batCycles"] && w <= 0.1) ? v["batCycles"] " cycles" : "", x + 134, y + 78, 60, 11, 0xFF6B7280, , 2)
}

DrawApps(g, x, y, w := 208)
{
    global statsTop
    Card(g, x, y, w, 130, "Applis  " Chr(0xB7) "  RAM", 0xA78BFA)
    top1 := statsTop.Length ? statsTop[1][2] : 1
    for i, p in statsTop
    {
        yy := y + 34 + (i - 1) * 31
        Txt(g, SubStr(p[1], 1, 18), x + 14, yy, 120, 12, 0xFFE5E7EB)
        Txt(g, FmtGo(p[2]), x + w - 84, yy, 70, 12, 0xFF9CA3AF, , 2)
        Bar(g, x + 14, yy + 19, w - 28, 4, 100 * p[2] / top1, 0xFFA78BFA)
    }
}

DrawClaude(g, x, y)
{
    global claudePct, claudeWeek, claudeReset, claudeWeekReset, claudeTxt
    sMin := claudeReset != "" ? DateDiff(claudeReset, A_NowUTC, "Minutes") : -1
    wMin := claudeWeekReset != "" ? DateDiff(claudeWeekReset, A_NowUTC, "Minutes") : -1
    Card(g, x, y, 428, 130, "Claude", 0xD97757, claudeTxt)
    off := Round(DateDiff(A_Now, A_NowUTC, "Seconds") / 60)
    ClaudeGauge(g, x + 16, y + 40, claudePct, sMin >= 0 ? (300 - sMin) / 3 : "", 0xD97757, "Session 5 h", sMin >= 0 ? FmtDur(sMin) : Chr(0x2014), "avant reset")
    ClaudeGauge(g, x + 218, y + 40, claudeWeek, wMin >= 0 ? (10080 - wMin) / 100.8 : "", 0xF2A65A, "Semaine", wMin >= 0 ? FormatTime(DateAdd(claudeWeekReset, off, "Minutes"), "ddd HH:mm") : Chr(0x2014), "reset")
}

ClaudeGauge(g, x, y, pct, expect, rgb, title, big, small)
{
    expect := ""
    Ring(g, x, y, 76, pct, expect, rgb)
    Txt(g, pct = "" ? Chr(0x2014) : pct " %", x, y + 25, 76, 17, 0xFFFFFFFF, "Segoe UI Semibold", 1)
    Txt(g, title, x + 90, y + 6, 110, 12, 0xFF9CA3AF)
    Txt(g, big, x + 90, y + 24, 110, 17, 0xFFFFFFFF, "Segoe UI Semibold")
    Txt(g, small, x + 90, y + 48, 110, 11, 0xFF6B7280)
    if (expect != "")
        Txt(g, "temps " Chr(0xE9) "coul" Chr(0xE9) " " Round(expect) " %", x + 90, y + 62, 110, 11, 0xFF6B7280)
}

Ring(g, x, y, d, pct, expect, rgb)
{
    Gp("CreatePen1", "UInt", 0xFF2A2A2A, "Float", 8, "Int", 0, "Ptr*", &p := 0)
    Gp("DrawEllipse", "Ptr", g, "Ptr", p, "Float", x + 4, "Float", y + 4, "Float", d - 8, "Float", d - 8)
    Gp("DeletePen", "Ptr", p)
    if (pct != "" && pct > 0)
    {
        Gp("CreatePen1", "UInt", 0xFF000000 | rgb, "Float", 8, "Int", 0, "Ptr*", &p := 0)
        Gp("SetPenStartCap", "Ptr", p, "Int", 2), Gp("SetPenEndCap", "Ptr", p, "Int", 2)
        Gp("DrawArc", "Ptr", g, "Ptr", p, "Float", x + 4, "Float", y + 4, "Float", d - 8, "Float", d - 8, "Float", -90, "Float", Max(1, Min(pct, 100) * 3.6))
        Gp("DeletePen", "Ptr", p)
    }
    if (expect != "")
    {
        a := (expect * 3.6 - 90) * 0.0174533, r := (d - 8) / 2, cx := x + d / 2 + r * Cos(a), cy := y + d / 2 + r * Sin(a)
        FillRound(g, 0xFF1E1E1E, cx - 4.5, cy - 4.5, 9, 9, 4.5)
        FillRound(g, 0xFFFFFFFF, cx - 2.5, cy - 2.5, 5, 5, 2.5)
    }
}

Spark(g, hist, x, y, w, h, lo, hi, rgb, fill := true)
{
    n := hist.Length
    if (n < 2)
        return
    step := w / 59, pts := Buffer(8 * (n + 2))
    for i, val in hist
        NumPut("Float", x + w - (n - i) * step, "Float", y + h - Min(Max((val - lo) / (hi - lo), 0), 1) * h, pts, (i - 1) * 8)
    if fill
    {
        NumPut("Float", x + w, "Float", y + h, "Float", x + w - (n - 1) * step, "Float", y + h, pts, n * 8)
        rc := Buffer(16), NumPut("Float", x, "Float", y - 1, "Float", w, "Float", h + 2, rc)
        Gp("CreateLineBrushFromRect", "Ptr", rc, "UInt", 0x66000000 | rgb, "UInt", rgb, "Int", 1, "Int", 3, "Ptr*", &b := 0)
        Gp("FillPolygon", "Ptr", g, "Ptr", b, "Ptr", pts, "Int", n + 2, "Int", 0)
        Gp("DeleteBrush", "Ptr", b)
    }
    Gp("CreatePen1", "UInt", 0xFF000000 | rgb, "Float", 1.6, "Int", 0, "Ptr*", &p := 0)
    Gp("SetPenLineJoin", "Ptr", p, "Int", 2)
    Gp("DrawLines", "Ptr", g, "Ptr", p, "Ptr", pts, "Int", n)
    Gp("DeletePen", "Ptr", p)
}

Bar(g, x, y, w, h, pct, argb)
{
    FillRound(g, 0xFF2A2A2A, x, y, w, h, h / 2)
    if (pct != "" && pct > 0)
        FillRound(g, argb, x, y, Max(h, w * Min(pct, 100) / 100), h, h / 2)
}

FillRound(g, argb, x, y, w, h, r)
{
    d := r * 2
    Gp("CreatePath", "Int", 0, "Ptr*", &p := 0)
    Gp("AddPathArc", "Ptr", p, "Float", x, "Float", y, "Float", d, "Float", d, "Float", 180, "Float", 90)
    Gp("AddPathArc", "Ptr", p, "Float", x + w - d, "Float", y, "Float", d, "Float", d, "Float", 270, "Float", 90)
    Gp("AddPathArc", "Ptr", p, "Float", x + w - d, "Float", y + h - d, "Float", d, "Float", d, "Float", 0, "Float", 90)
    Gp("AddPathArc", "Ptr", p, "Float", x, "Float", y + h - d, "Float", d, "Float", d, "Float", 90, "Float", 90)
    Gp("ClosePathFigure", "Ptr", p)
    Gp("CreateSolidFill", "UInt", argb, "Ptr*", &b := 0)
    Gp("FillPath", "Ptr", g, "Ptr", b, "Ptr", p)
    Gp("DeleteBrush", "Ptr", b), Gp("DeletePath", "Ptr", p)
}

Txt(g, str, x, y, w, size, argb, fam := "Segoe UI", align := 0)
{
    if (str = "")
        return
    if Gp("CreateFontFamilyFromName", "WStr", fam, "Ptr", 0, "Ptr*", &ff := 0)
        Gp("CreateFontFamilyFromName", "WStr", "Segoe UI", "Ptr", 0, "Ptr*", &ff := 0)
    Gp("CreateFont", "Ptr", ff, "Float", size, "Int", 0, "Int", 2, "Ptr*", &f := 0)
    Gp("CreateStringFormat", "Int", 0x1000, "Int", 0, "Ptr*", &sf := 0)
    Gp("SetStringFormatAlign", "Ptr", sf, "Int", align)
    Gp("CreateSolidFill", "UInt", argb, "Ptr*", &b := 0)
    rc := Buffer(16), NumPut("Float", x, "Float", y, "Float", w, "Float", size * 2, rc)
    Gp("DrawString", "Ptr", g, "WStr", str, "Int", -1, "Ptr", f, "Ptr", rc, "Ptr", sf, "Ptr", b)
    Gp("DeleteBrush", "Ptr", b), Gp("DeleteStringFormat", "Ptr", sf), Gp("DeleteFont", "Ptr", f), Gp("DeleteFontFamily", "Ptr", ff)
}

MaxArr(a)
{
    m := 0
    for x in a
        m := Max(m, x)
    return m
}

ClaudeStart()
{
    global claudeReq, claudeStep, claudeAt, claudeTxt
    if (claudeReq || (claudeAt && A_TickCount - claudeAt < 120000))
        return
    cred := EnvGet("USERPROFILE") "\.claude\.credentials.json"
    if !FileExist(cred)
        return claudeTxt := "non installe"
    j := FileRead(cred, "UTF-8")
    nowMs := DateDiff(A_NowUTC, "19700101", "Seconds") * 1000
    if (RegExMatch(j, '"accessToken"\s*:\s*"([^"]+)"', &a) && RegExMatch(j, '"expiresAt"\s*:\s*(\d+)', &e) && e[1] > nowMs + 300000)
        return ClaudeUsage(a[1])
    if !RegExMatch(j, '"refreshToken"\s*:\s*"([^"]+)"', &r)
        return claudeTxt := "non connecte"
    return ClaudeKick()
}

ClaudeUsage(token)
{
    global claudeReq, claudeStep
    claudeStep := "usage"
    claudeReq := ComObject("WinHttp.WinHttpRequest.5.1")
    claudeReq.Open("GET", "https://api.anthropic.com/api/oauth/usage", true)
    claudeReq.SetRequestHeader("Authorization", "Bearer " token)
    claudeReq.SetRequestHeader("anthropic-beta", "oauth-2025-04-20")
    claudeReq.Send()
}

ClaudePoll()
{
    global claudeReq, claudeStep, claudeAt, claudeTxt, claudePct, claudeWeek, claudeReset, claudeWeekReset
    if !claudeReq
        return
    req := claudeReq
    try
    {
        if !req.WaitForResponse(0)
            return
        status := req.Status, body := req.ResponseText
    }
    catch
        status := 0, body := ""
    claudeReq := 0, claudeAt := A_TickCount
    if (status != 200)
        return claudeTxt := status ? "erreur " status : "hors ligne"
    claudePct := 0, claudeReset := "", claudeWeek := 0, claudeWeekReset := ""
    if RegExMatch(body, 's)"five_hour"\s*:\s*\{([^}]*)\}', &m)
        claudePct := ClaudeWin(m[1], &claudeReset)
    if RegExMatch(body, 's)"seven_day"\s*:\s*\{([^}]*)\}', &m)
        claudeWeek := ClaudeWin(m[1], &claudeWeekReset)
    claudeTxt := ""
}

ClaudeWin(s, &reset)
{
    reset := RegExMatch(s, '"resets_at"\s*:\s*"(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)', &t) ? t[1] t[2] t[3] t[4] t[5] t[6] : ""
    return RegExMatch(s, '"utilization"\s*:\s*([\d.]+)', &u) ? Round(u[1]) : 0
}

ClaudeBoot()
{
    try ClaudeStart()
}

ClaudeKick()
{
    global claudeKickAt, claudeKickPid, claudeTxt
    if (claudeKickAt && A_TickCount - claudeKickAt < 600000)
        return claudeTxt := "connexion" Chr(0x2026)
    claudeKickAt := A_TickCount
    try
    {
        Run(A_ComSpec " /c claude", EnvGet("USERPROFILE"), "Hide", &pid)
        claudeKickPid := pid
        SetTimer(ClaudeKickEnd, -15000)
    }
    claudeTxt := "connexion" Chr(0x2026)
}

ClaudeKickEnd()
{
    global claudeKickPid, claudeAt, claudeTxt
    if claudeKickPid
        try Run("taskkill /PID " claudeKickPid " /T /F", , "Hide")
    claudeKickPid := 0, claudeAt := 0, claudeTxt := ""
    try ClaudeStart()
}

StatsTopCpu()
{
    global statsVal
    static q := 0, c := 0, ncpu := EnvGet("NUMBER_OF_PROCESSORS") + 0
    if !q
    {
        DllCall("pdh\PdhOpenQueryW", "Ptr", 0, "UPtr", 0, "Ptr*", &q)
        DllCall("pdh\PdhAddEnglishCounterW", "Ptr", q, "Str", "\Process(*)\% Processor Time", "UPtr", 0, "Ptr*", &c)
        DllCall("pdh\PdhCollectQueryData", "Ptr", q)
        return
    }
    DllCall("pdh\PdhCollectQueryData", "Ptr", q)
    size := 0, n := 0
    DllCall("pdh\PdhGetFormattedCounterArrayW", "Ptr", c, "UInt", 0x8200, "UInt*", &size, "UInt*", &n, "Ptr", 0)
    if !size
        return
    buf := Buffer(size, 0)
    if DllCall("pdh\PdhGetFormattedCounterArrayW", "Ptr", c, "UInt", 0x8200, "UInt*", &size, "UInt*", &n, "Ptr", buf)
        return
    m := Map()
    loop n
    {
        name := RegExReplace(StrGet(NumGet(buf, (A_Index - 1) * 24, "Ptr")), "#\d+$")
        if (name = "_Total" || name = "Idle")
            continue
        m[name] := (m.Has(name) ? m[name] : 0) + NumGet(buf, (A_Index - 1) * 24 + 16, "Double")
    }
    best := "", bv := 0
    for k, val in m
        if (val > bv)
            best := k, bv := val
    statsVal["cpuTop"] := best = "" ? "" : StrUpper(SubStr(best, 1, 1)) SubStr(best, 2, 11) "  " Round(bv / Max(1, ncpu)) " %"
}

DiskScan()
{
    global diskNoPwsh
    try
        Run('pwsh -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' A_ScriptDir '\disk-scan.ps1"', A_ScriptDir, "Hide", &pid)
    catch
        return diskNoPwsh := true
    try ProcessSetPriority("Low", pid)
}

DiskData()
{
    static key := "", data := Map()
    f := A_ScriptDir "\stockage.ini"
    if !FileExist(f)
        return data
    fixed := DriveGetList("FIXED"), k := FileGetTime(f) fixed
    if (k != key)
    {
        key := k, data := Map()
        ; [cats] = C:, [drive_D] = 2e disque... (seulement les disques branches)
        for sec in StrSplit(IniRead(f), "`n")
            if (sec = "cats" || (RegExMatch(sec, "^drive_([A-Z])$", &m) && InStr(fixed, m[1])))
                for cat in ["apps", "games", "img", "vid", "mus", "docs", "dl"]
                    data[cat] := (data.Has(cat) ? data[cat] : 0) + IniRead(f, sec, cat, 0)
        data["time"] := IniRead(f, "cats", "time", "")
    }
    return data
}

DrawStorage(g, x, y)
{
    global diskNoPwsh
    dd := DiskData(), w := 648, h := 170, free := 0, tot := 0, names := "", per := ""
    ; C: + les autres disques internes (2e SSD) : un seul anneau commun
    for l in StrSplit(DriveGetList("FIXED"))
    {
        try
        {
            fr := DriveGetSpaceFree(l ":\") * 1048576, cp := DriveGetCapacity(l ":\") * 1048576
            if (cp > 0)
                free += fr, tot += cp, names .= (names = "" ? "" : " + ") l ":", per .= (per = "" ? "" : "     ") l ":  " FmtGo(fr) " libres"
        }
    }
    used := tot - free, multi := InStr(names, "+")
    Card(g, x, y, w, h, "Stockage  " Chr(0xB7) "  " names, 0x60A5FA)
    if !tot
        return
    tm := (dd.Has("time") && dd["time"] != "") ? "analys" Chr(0xE9) " " Chr(0xE0) " " FormatTime(dd["time"], "HH:mm") : diskNoPwsh ? "d" Chr(0xE9) "tail : installe PowerShell 7" : "analyse en cours" Chr(0x2026)
    Txt(g, multi ? per "     " Chr(0xB7) "     " tm : tm, x + w - 474, y + 10, 460, 11, 0xFF6B7280, , 2)
    cats := [["sys", "Syst" Chr(0xE8) "me" (multi ? " et autres" : ""), 0x94A3B8], ["apps", "Applications", 0x60A5FA], ["games", "Jeux", 0x34D399], ["img", "Images", 0xF472B6]
        , ["vid", "Vid" Chr(0xE9) "os", 0xA78BFA], ["mus", "Musique", 0xFBBF24], ["docs", "Documents", 0x22D3EE], ["dl", "T" Chr(0xE9) "l" Chr(0xE9) "chargements", 0xFB923C]]
    s := 0
    for it in cats
        it.Push(it[1] = "sys" ? 0 : (dd.Has(it[1]) ? dd[it[1]] : 0)), s += it[4]
    cats[1][4] := Max(0, used - s)
    loop cats.Length - 1
        loop cats.Length - A_Index
            if (cats[A_Index][4] < cats[A_Index + 1][4])
                tmp := cats[A_Index], cats[A_Index] := cats[A_Index + 1], cats[A_Index + 1] := tmp

    ; anneau
    d := 128, dx := x + 22, dy := y + 32, th := 16
    Gp("CreatePen1", "UInt", 0xFF2A2A2A, "Float", th, "Int", 0, "Ptr*", &pn := 0)
    Gp("DrawEllipse", "Ptr", g, "Ptr", pn, "Float", dx + th / 2, "Float", dy + th / 2, "Float", d - th, "Float", d - th)
    Gp("DeletePen", "Ptr", pn)
    a := -90
    for it in cats
    {
        sw := 360 * it[4] / tot
        if (sw >= 0.8)
        {
            Gp("CreatePen1", "UInt", 0xFF000000 | it[3], "Float", th, "Int", 0, "Ptr*", &pn := 0)
            Gp("DrawArc", "Ptr", g, "Ptr", pn, "Float", dx + th / 2, "Float", dy + th / 2, "Float", d - th, "Float", d - th, "Float", a, "Float", Max(0.5, sw - 1.2))
            Gp("DeletePen", "Ptr", pn)
        }
        a += sw
    }
    Txt(g, FmtGo(free), dx, dy + d / 2 - 20, d, 15, 0xFFFFFFFF, "Segoe UI Semibold", 1)
    Txt(g, "libres sur " FmtGo(tot), dx, dy + d / 2 + 2, d, 9.5, 0xFF9CA3AF, , 1)

    ; liste sur 2 colonnes, triee par taille
    lx0 := x + 176, colW := (w - 176 - 14 - 16) / 2, big := Max(1, cats[1][4])
    for i, it in cats
    {
        cx := lx0 + (i - 1) // 4 * (colW + 16), cy := y + 34 + Mod(i - 1, 4) * 32
        FillRound(g, 0xFF000000 | it[3], cx, cy + 4, 8, 8, 4)
        Txt(g, it[2], cx + 14, cy, colW - 80, 11, 0xFFE5E7EB)
        Txt(g, FmtGo(it[4]), cx + colW - 70, cy, 70, 11, 0xFFFFFFFF, "Segoe UI Semibold", 2)
        FillRound(g, 0xFF2A2A2A, cx + 14, cy + 19, colW - 14, 4, 2)
        if (it[4] > 0)
            FillRound(g, 0xFF000000 | it[3], cx + 14, cy + 19, Max(4, (colW - 14) * it[4] / big), 4, 2)
    }
}
