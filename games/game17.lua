-- Sevoice | Mount Nestapa - Auto Fishing + Auto Summit (Nestapa, 41 CP + BACK BC)
-- Sidebar: Home / Main / Summit / Player / Settings (library: ui.lua)
-- Fishing loop: CastReplication -> RollFishFunction -> FishGiver -> CleanupCast
-- Summit loop : teleport CP 1 -> CP 41 -> BACK BC, ulang
local BASE = "https://raw.githubusercontent.com/katssV7/Test/refs/heads/main/"
local UI = loadstring(game:HttpGet(BASE .. "ui.lua"))()

local W = UI:CreateWindow({
    Title     = "Sevoice",
    Version   = "v1.0",
    Game      = "Mount Nestapa",
    Folder    = "Sevoice/MountNestapa",
    ToggleKey = Enum.KeyCode.RightControl,
})

local function N(title, desc, color, dur)
    W:Notify({ Title = title, Desc = desc or "", Color = color or "#6495ED", Duration = dur or 3 })
end

local Players, RS = game:GetService("Players"), game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer

-- ===== SETTINGS =====
local CFG = {
    delay   = 0.5,              -- seconds between each step (0.01 - 5)
    rod     = "Eternal Flower", -- rod name sent to the server
    power   = 100,              -- cast power
}
local stats = { casts = 0, fish = 0, fail = 0, status = "idle" }
local run, running = 0, false

-- summit settings
local TP_DELAY   = 0.1     -- jeda teleport antar CP (detik)
local STAY_CP1   = true    -- avatar terlihat diam di CP 1 (klon lokal)
local CHECK_LB   = true    -- cek leaderstats supaya CP yang kelewat diulang
local MAX_RETRY  = 6
local BACK_WAIT  = 5       -- tahan di BACK BC sebelum ulang ke CP 1 (detik)
local ANTI_PAUSE = true    -- matikan StreamingPauseMode (biar tidak "Game Paused")
local PRELOAD    = false   -- minta game stream area tujuan dulu sebelum teleport (cadangan)
local sumStats   = { status = "idle", cp = "-", rounds = 0 }
local eggStats   = { claimed = 0, count = 0, status = "idle" }
local lbDead     = false   -- true kalau stat leaderboard CP tidak responsif (pengecekan dilewati)
local eggRun, eggOn, claiming = 0, false, false
local sumRun, summitOn = 0, false

local function Root() local c = LP.Character; return c and c:FindFirstChild("HumanoidRootPart") end
local function wait(id, t)   -- cancellable sleep (fishing)
    local t0 = os.clock()
    while os.clock() - t0 < t do
        task.wait(math.min(0.05, math.max(t - (os.clock() - t0), 0.005)))
        if run ~= id then return false end
    end
    return run == id
end
local function sumWait(id, t)   -- cancellable sleep (summit)
    local t0 = os.clock()
    while os.clock() - t0 < t do
        task.wait(math.min(0.05, math.max(t - (os.clock() - t0), 0.005)))
        if sumRun ~= id then return false end
    end
    return sumRun == id
end

-- set nilai toggle dari kode (dicoba beberapa nama method, aman kalau gagal)
local silent = false
local function setToggle(obj, v)
    if not obj then return end
    silent = true
    for _, m in ipairs({ "SetValue", "Set", "SetState", "SetToggle" }) do
        if type(obj[m]) == "function" then
            if pcall(obj[m], obj, v) then break end
        end
    end
    silent = false
end

-- anti "Game Paused" (StreamingEnabled): matikan pause mode, dicoba beberapa cara
local function antiPause()
    local ok = pcall(function() workspace.StreamingPauseMode = Enum.StreamingPauseMode.Disabled end)
    if not ok and sethiddenproperty then
        pcall(function() sethiddenproperty(workspace, "StreamingPauseMode", Enum.StreamingPauseMode.Disabled) end)
    end
end
pcall(antiPause)
-- minta game load area tujuan dulu (cadangan kalau antiPause tidak mempan).
-- RequestStreamAroundAsync bisa hang, jadi dijalankan di thread terpisah dan ditunggu
-- paling lama 0.6 detik; teleport tetap lanjut walau belum selesai.
local preloadPending = 0
local function preload(pos)
    if not PRELOAD or preloadPending >= 3 then return end
    preloadPending += 1
    local done = false
    task.spawn(function()
        pcall(function() LP:RequestStreamAroundAsync(pos, 0.5) end)
        done = true
        preloadPending -= 1
    end)
    local t0 = os.clock()
    while not done and os.clock() - t0 < 0.6 do task.wait() end
end

-- ===== remotes =====
local FS = RS:WaitForChild("FishingSystem", 10)
local function remote(name) return FS and FS:WaitForChild(name, 10) end

-- ===== auto fishing =====
local function castArgs()
    local r = Root()
    local look = r and r.CFrame.LookVector or Vector3.new(0, 0, -1)
    local start = r and (r.Position + look * 2) or Vector3.zero
    local dir = Vector3.new(look.X * 16, 5, look.Z * 16)
    local hook = start + Vector3.new(dir.X * 0.45, -18, dir.Z * 0.45)
    return start, dir, hook
end

local function cycle(id)
    local Cast, Roll, Giver, Cleanup =
        remote("CastReplication"), remote("RollFishFunction"), remote("FishGiver"), remote("CleanupCast")
    if not (Cast and Roll and Giver and Cleanup) then
        stats.status = "remote tidak ketemu"; return false
    end

    -- 1) cast
    stats.status = "casting"
    local start, dir, hook = castArgs()
    local ok = pcall(function() Cast:FireServer(start, dir, CFG.rod, CFG.power, false) end)
    if not ok then stats.fail += 1; return true end
    stats.casts += 1
    if not wait(id, CFG.delay) then return false end

    -- 2) minigame
    stats.status = "minigame"
    local ok2, res = pcall(function() return Roll:InvokeServer(CFG.rod, 0) end)
    if not wait(id, CFG.delay) then return false end

    -- 3) fish giver (uses the fish returned by the server when available)
    stats.status = "fish giver"
    if ok2 then
        local info = {
            hookPosition = hook,
            name = "Unknown", rarity = "Common", weight = 1,
        }
        if type(res) == "table" then
            info.hookPosition = res.hookPosition or hook
            info.name   = res.name   or res.Name   or info.name
            info.rarity = res.rarity or res.Rarity or info.rarity
            info.weight = res.weight or res.Weight or info.weight
        end
        local ok3 = pcall(function() Giver:FireServer(info) end)
        if ok3 then stats.fish += 1 else stats.fail += 1 end
    else
        stats.fail += 1
    end
    if not wait(id, CFG.delay) then return false end

    -- 4) cleanup
    stats.status = "cleanup"
    pcall(function() Cleanup:FireServer() end)
    return wait(id, CFG.delay)
end

local function start()
    if running then return end
    running = true
    run += 1
    local id = run
    task.spawn(function()
        while running and run == id and W.Alive do
            local ok, cont = pcall(cycle, id)
            if not ok then stats.fail += 1; task.wait(0.5) end
            if ok and cont == false and run ~= id then break end
        end
    end)
end
local function stop()
    run += 1; running = false; stats.status = "idle"
end

-- ===== SUMMIT: NESTAPA (41 CP + BACK BC) =====
local WPS = {
    { "1",       Vector3.new(2063.42, -19.86, -7376.73) },
    { "2",       Vector3.new(2013.84, -411.98, -6415.20) },
    { "3",       Vector3.new(2371.66, -375.98, -5558.58) },
    { "4",       Vector3.new(2724.30, -375.25, -5102.88) },
    { "5",       Vector3.new(2950.16, -375.98, -4575.91) },
    { "6",       Vector3.new(3088.05, -370.76, -4014.19) },
    { "7",       Vector3.new(2581.91, -378.56, -4029.27) },
    { "8",       Vector3.new(2171.51, -378.56, -4086.04) },
    { "9",       Vector3.new(1752.93, -326.56, -4066.58) },
    { "10",      Vector3.new(1620.00, -470.57, -3629.64) },
    { "11",      Vector3.new(2072.47, -482.56, -3310.73) },
    { "12",      Vector3.new(2435.45, -478.56, -3053.06) },
    { "13",      Vector3.new(2655.41, -458.63, -2356.96) },
    { "14",      Vector3.new(2648.20, -434.56, -1615.94) },
    { "15",      Vector3.new(2007.60, -418.56, -1371.99) },
    { "16",      Vector3.new(1437.27, -398.56, -890.70) },
    { "17",      Vector3.new(1274.05, -366.56, -1279.78) },
    { "18",      Vector3.new(841.57, -240.73, -1399.02) },
    { "19",      Vector3.new(375.09, -242.25, -1042.65) },
    { "20",      Vector3.new(-389.01, -182.02, -1147.69) },
    { "21",      Vector3.new(-974.15, -208.85, -1782.22) },
    { "22",      Vector3.new(-1245.30, -74.91, -2209.42) },
    { "23",      Vector3.new(-1437.24, 5.12, -1696.82) },
    { "24",      Vector3.new(-2242.36, 1.44, -1937.32) },
    { "25",      Vector3.new(-2616.98, 89.44, -1581.69) },
    { "26",      Vector3.new(-2914.52, -2.56, -1295.93) },
    { "27",      Vector3.new(-2423.23, -6.56, -1443.13) },
    { "28",      Vector3.new(-2086.71, -14.19, -1211.02) },
    { "29",      Vector3.new(-2552.47, 9.44, -551.58) },
    { "30",      Vector3.new(-2854.76, 177.44, 185.50) },
    { "31",      Vector3.new(-3073.67, 222.02, 2063.70) },
    { "32",      Vector3.new(-1876.28, 213.44, 1818.04) },
    { "33",      Vector3.new(-900.85, 205.44, 1371.46) },
    { "34",      Vector3.new(-1328.10, 209.44, 554.80) },
    { "35",      Vector3.new(-2277.31, 205.44, 816.41) },
    { "36",      Vector3.new(-2394.58, 187.04, 302.02) },
    { "37",      Vector3.new(-2089.95, 45.44, -213.81) },
    { "38",      Vector3.new(-1637.75, 49.44, -719.26) },
    { "39",      Vector3.new(-1424.66, 49.44, -1220.70) },
    { "40",      Vector3.new(-913.94, 13.44, -1043.32) },
    { "41",      Vector3.new(-326.93, 27.05, -264.86) },
    { "BACK BC", Vector3.new(-294.71, 27.12, -249.44) },
}
local LAST_CP = #WPS - 1   -- CP terakhir sebelum BACK BC (41)

local function TP(p)
    local r = Root()
    if not r then return false end
    r.CFrame = CFrame.new(p)
    r.AssemblyLinearVelocity = Vector3.zero
    r.AssemblyAngularVelocity = Vector3.zero
    return true
end

-- klon lokal: avatar terlihat diam di CP 1, karakter asli yang teleport
local decoy
local function SetRealHidden(hide)
    local c = LP.Character
    if not c then return end
    for _, d in ipairs(c:GetDescendants()) do
        if d:IsA("BasePart") then pcall(function() d.LocalTransparencyModifier = hide and 1 or 0 end) end
    end
end
local function MakeDecoy()
    pcall(function()
        local c = LP.Character
        if not c or decoy then return end
        c.Archivable = true
        local cl = c:Clone()
        if not cl then return end
        for _, d in ipairs(cl:GetDescendants()) do
            if d:IsA("BaseScript") then d:Destroy()
            elseif d:IsA("BasePart") then d.Anchored = true; d.CanCollide = false; d.CanTouch = false end
        end
        local h = cl:FindFirstChildOfClass("Humanoid")
        if h then h.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end
        cl.Name = "_decoy"
        cl:PivotTo(CFrame.new(WPS[1][2]))
        cl.Parent = workspace
        decoy = cl
        SetRealHidden(true)
        if h then workspace.CurrentCamera.CameraSubject = h end
    end)
end
local function DropDecoy()
    pcall(function()
        if decoy then decoy:Destroy(); decoy = nil end
        SetRealHidden(false)
        local c = LP.Character
        local h = c and c:FindFirstChildOfClass("Humanoid")
        if h then workspace.CurrentCamera.CameraSubject = h end
    end)
end

-- baca CP dari leaderboard (leaderstats); nil kalau tidak ada stat yang cocok
local function ReadCP()
    local ls = LP:FindFirstChild("leaderstats")
    if not ls then return nil end
    local pick
    for _, v in ipairs(ls:GetChildren()) do
        if v:IsA("ValueBase") and type(v.Value) == "number" then
            local n = v.Name:lower()
            if n:find("checkpoint") then pick = v; break end
            if not pick and (n:find("cp") or n:find("summit") or n:find("stage")) then pick = v end
        end
    end
    return pick and pick.Value
end

-- ===== AUTO CLAIM EGG (workspace.SecretEggWorldEggs) =====
-- Telur = Model di dalam folder itu, ProximityPrompt-nya ada di dalam model.
-- Scan tiap 1 detik: telur masih ada -> coba ambil lagi, sudah hilang -> dilewati.
local EGG_FOLDER = "SecretEggWorldEggs"
local EGG_RETRY  = 1                                    -- jeda coba ulang per telur (detik)
local eggNext    = setmetatable({}, { __mode = "k" })   -- telur -> waktu boleh dicoba lagi

local function eggFolder() return workspace:FindFirstChild(EGG_FOLDER) end
local function eggPrompt(egg)
    if egg:IsA("ProximityPrompt") then return egg end
    for _, d in ipairs(egg:GetDescendants()) do
        if d:IsA("ProximityPrompt") and d.Enabled then return d end
    end
    return nil
end
local function promptPos(pr, egg)
    local p = pr.Parent
    if p and p:IsA("BasePart") then return p.Position end
    if p and p:IsA("Attachment") then return p.WorldPosition end
    if egg:IsA("Model") then return egg:GetPivot().Position end
    if egg:IsA("BasePart") then return egg.Position end
end
local function pendingEggs(force)
    local list = {}
    local f = eggFolder()
    if not f then return list end
    local now = os.clock()
    for _, egg in ipairs(f:GetChildren()) do
        if (force or (eggNext[egg] or 0) <= now) and eggPrompt(egg) then
            list[#list + 1] = egg
        end
    end
    return list
end

local function waitAlive(t, alive)
    local t0 = os.clock()
    while os.clock() - t0 < t do
        if not alive() then return false end
        task.wait()
    end
    return true
end

-- satu percobaan ambil telur: teleport -> tunggu posisi ke-replicate -> tekan prompt
local function claimOne(egg, alive)
    local pr = eggPrompt(egg)
    if not pr then return false end
    local function gone() return not egg.Parent or not pr.Parent or not pr.Enabled end

    local pos = promptPos(pr, egg)
    if pos then preload(pos); TP(pos + Vector3.new(0, 3, 0)) end
    -- server cek jarak ke prompt, jadi beri waktu posisi baru sampai ke server
    if not waitAlive(0.4, alive) then return false end
    if gone() then return true end

    -- cara 1: fireproximityprompt (instan)
    if fireproximityprompt then
        for _ = 1, 3 do
            pcall(fireproximityprompt, pr)
            if not waitAlive(0.2, alive) then return false end
            if gone() then return true end
        end
    end

    -- cara 2: tahan prompt beneran sesuai HoldDuration (seperti pemain menekan tombolnya)
    local hold = math.max(pr.HoldDuration, 0) + 0.25
    pcall(function() pr:InputHoldBegin() end)
    local ok = waitAlive(hold, alive)
    pcall(function() pr:InputHoldEnd() end)
    if not ok then return false end
    waitAlive(0.3, alive)
    return gone()
end

-- ambil semua telur yang siap dicoba; posisi karakter dikembalikan setelah selesai.
-- return true kalau ada telur yang diproses. force = abaikan jeda coba ulang.
local function ClaimEggs(alive, force)
    if claiming then return false end
    local list = pendingEggs(force)
    if #list == 0 then return false end
    claiming = true
    local r = Root()
    local back = r and r.CFrame
    local ok, err = pcall(function()
        for _, egg in ipairs(list) do
            if not alive() then break end
            if egg.Parent then
                eggStats.status = "ambil telur: " .. egg.Name
                local got = claimOne(egg, alive)
                if got then eggStats.claimed += 1 else eggNext[egg] = os.clock() + EGG_RETRY end
            end
        end
    end)
    if not ok then warn("[egg] " .. tostring(err)) end
    local r2 = Root()
    if back and r2 then
        r2.CFrame = back
        r2.AssemblyLinearVelocity = Vector3.zero
        r2.AssemblyAngularVelocity = Vector3.zero
    end
    eggStats.status = eggOn and "nunggu telur" or "idle"
    claiming = false
    return true
end

local function startEgg()
    if eggOn then return end
    eggOn = true
    eggRun += 1
    local id = eggRun
    eggStats.status = "nunggu telur"
    task.spawn(function()
        while eggOn and eggRun == id and W.Alive do
            -- scan folder tiap 1 detik
            local f = eggFolder()
            eggStats.count = f and #f:GetChildren() or 0
            if not summitOn then      -- kalau summit aktif, summit yang manggil (prioritas)
                pcall(ClaimEggs, function() return eggOn and eggRun == id end)
            end
            task.wait(1)
        end
    end)
end
local function stopEgg()
    eggRun += 1; eggOn = false; eggStats.status = "idle"
end

-- dipanggil di awal tiap langkah summit: telur selalu didahulukan
local function EggPriority(id)
    if not eggOn then return end
    while claiming and sumRun == id do task.wait(0.05) end
    if sumRun ~= id then return end
    ClaimEggs(function() return summitOn and sumRun == id end)
end

-- tahan di posisi sekarang selama `secs`, tapi tetap sempat ambil telur kalau muncul
local function holdAt(id, secs)
    local t0 = os.clock()
    while os.clock() - t0 < secs do
        if not sumWait(id, 0.25) then return false end
        EggPriority(id)
    end
    return sumRun == id
end

local startPos
local function SummitRound(id)
    if not Root() then sumStats.status = "menunggu karakter"; sumWait(id, 1); return end
    local i, retry = 1, 0
    local lbBase = (CHECK_LB and not lbDead) and ReadCP() or nil   -- nilai stat sebelum teleport
    local lbStrike = 0
    while i <= #WPS do
        if sumRun ~= id then return end
        EggPriority(id)
        if sumRun ~= id then return end
        local wp = WPS[i]
        sumStats.cp = wp[1] .. " (" .. i .. "/" .. #WPS .. ")"
        sumStats.status = "teleport checkpoint " .. wp[1]
        if STAY_CP1 and decoy then SetRealHidden(true) end
        preload(wp[2])
        TP(wp[2])
        if not sumWait(id, TP_DELAY) then return end
        -- cek leaderboard: CP harus sudah tercatat, kalau ada yang kelewat ulang dari situ
        local cur = (CHECK_LB and not lbDead) and ReadCP() or nil
        if cur and cur < i and cur == lbBase then
            -- stat tidak naik padahal sudah teleport: kemungkinan bukan stat CP -> jangan bolak-balik
            lbStrike += 1
            if lbStrike >= 2 then lbDead = true; cur = nil end
        elseif cur and cur ~= lbBase then
            lbStrike = 0
        end
        if cur and i <= LAST_CP and cur < i and retry < MAX_RETRY then
            retry += 1
            i = math.max(1, math.floor(cur) + 1)
            sumStats.status = "checkpoint kelewat, ulang dari CP " .. WPS[i][1]
            if not sumWait(id, 0.2) then return end
        else
            retry = 0
            if i == #WPS and BACK_WAIT > 0 then
                sumStats.status = "tahan di BACK BC " .. BACK_WAIT .. "s"
                if not holdAt(id, BACK_WAIT) then return end
            end
            i += 1
        end
    end
    sumStats.rounds += 1
end

local function startSummit()
    if summitOn then return end
    summitOn = true
    lbDead = false
    sumRun += 1
    local id = sumRun
    local r = Root()
    startPos = r and r.Position
    if STAY_CP1 then MakeDecoy() end
    task.spawn(function()
        while summitOn and sumRun == id and W.Alive do
            local ok, err = pcall(SummitRound, id)
            if not ok then warn("[summit] " .. tostring(err)) end
            if not sumWait(id, 0.02) then break end
        end
    end)
end
local function stopSummit(returnHome)
    local was = summitOn
    sumRun += 1; summitOn = false
    sumStats.status = "idle"
    DropDecoy()
    if was and returnHome and startPos then
        local p = startPos
        task.delay(0.15, function() TP(p) end)
    end
end

-- ===== UI =====
local HomePage   = W:AddPage({ Name = "Home", Icon = "house" })
local Main       = W:AddPage({ Name = "Main", Icon = "fish" })
local SummitPage = W:AddPage({ Name = "Summit", Icon = "mountain" })
local PlayerPage = W:AddPage({ Name = "Player", Icon = "user" })

local fishTog, sumTog

local cFish = Main:AddCard({ Title = "Auto Fishing", Icon = "fish", Column = 1 })
fishTog = cFish:Toggle({
    Title = "Auto Fishing", Desc = "Cast, minigame, fish giver, cleanup, repeat", id = "g14_autofish",
    Callback = function(v)
        if silent then return end
        if v then
            if summitOn then
                stopSummit(true)
                setToggle(sumTog, false)
                N("Auto Summit", "Dimatikan, fishing aktif", "#DC3232")
            end
            start()
        else
            stop()
        end
        N("Auto Fishing", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end,
})
cFish:Input({
    Title = "Rod Name", Value = CFG.rod, Placeholder = "Eternal Flower", ButtonText = "Set", id = "g14_rodname",
    Callback = function(v)
        if type(v) == "string" and #v > 0 then CFG.rod = v end
    end,
    OnButton = function(v)
        if type(v) == "string" and #v > 0 then CFG.rod = v end
        N("Rod", CFG.rod, "#50C864")
    end,
})

-- Delay: slider (drag, unit 0.01 s) + number box (type seconds) stay in sync.
-- "syncing" guard stops the two controls from calling each other forever.
local sliderObj, inputObj
local syncing = false
local function fmt(n) return string.format("%.2f", n) end
local function push(obj, val)
    if not obj then return end
    syncing = true
    for _, m in ipairs({ "SetValue", "Set", "SetText" }) do
        if type(obj[m]) == "function" then
            if pcall(obj[m], obj, val) then break end
        end
    end
    syncing = false
end
local function setDelay(v, from)
    if syncing then return end
    if type(v) == "table" then v = v[1] end
    local n = tonumber(v)
    if not n then return end
    if from == "slider" then n = n / 100 end          -- slider is in 0.01 s units
    n = math.clamp(math.floor(n * 100 + 0.5) / 100, 0.01, 5)
    CFG.delay = n
    if from == "slider" then push(inputObj, fmt(n))
    elseif from == "input" then push(sliderObj, math.floor(n * 100 + 0.5)) end
end

local okS, s = pcall(function()
    return cFish:Slider({
        Title = "Delay slider (1 = 0.01 detik, 500 = 5 detik)", id = "g14_delay",
        Min = 1, Max = 500, Default = 50, Value = 50,
        Step = 1, Increment = 1, Suffix = "",
        Callback = function(v) setDelay(v, "slider") end,
    })
end)
if okS then sliderObj = s end
inputObj = cFish:Input({
    Title = "Delay manual detik (0.01 - 5)", Value = fmt(CFG.delay), Placeholder = "0.50", ButtonText = "Set",
    id = "g14_delayInput",
    Callback = function(v) setDelay(v, "input") end,
    OnButton = function(v)
        setDelay(v, "input")
        N("Delay", fmt(CFG.delay) .. " detik", "#50C864")
    end,
})

local cEgg = Main:AddCard({ Title = "Auto Claim Egg", Icon = "pointer", Column = 1 })
cEgg:Toggle({
    Title = "Auto Claim Egg", id = "g14_egg",
    Desc = "Teleport ke telur + instant proximity prompt. Kalau Auto Summit aktif, telur didahulukan",
    Callback = function(v)
        if v then startEgg() else stopEgg() end
        N("Auto Claim Egg", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end,
})
cEgg:Button({
    Title = "Ambil telur sekarang", Text = "Claim sekali",
    Callback = function()
        task.spawn(function()
            local did = ClaimEggs(function() return true end, true)
            N("Telur", did and "Selesai diproses" or "Tidak ada telur / sedang proses", did and "#6495ED" or "#DC3232")
        end)
    end,
})

local cStat = Main:AddCard({ Title = "Status", Icon = "activity", Column = 2 })
local stLbl = cStat:Label({ Text = "-", Size = 11, Color = "Text" })

-- ---------- Summit ----------
local cSum = SummitPage:AddCard({ Title = "Auto Summit", Icon = "mountain", Column = 1 })
sumTog = cSum:Toggle({
    Title = "Auto Summit (CP 1 -> CP 41 -> BACK BC)", id = "g14_summit",
    Callback = function(v)
        if silent then return end
        if v then
            if running then
                stop()
                setToggle(fishTog, false)
                N("Auto Fishing", "Dimatikan, summit aktif", "#DC3232")
            end
            startSummit()
        else
            stopSummit(true)
        end
        N("Auto Summit", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end,
})
cSum:Toggle({
    Title = "Avatar diam di CP 1 (klon lokal)",
    Desc = "Hanya tampilan di layarmu; karakter asli tetap teleport. Pasang sebelum ON",
    Value = true, id = "g14_stay",
    Callback = function(v) if not silent then STAY_CP1 = v end end,
})
cSum:Toggle({
    Title = "Cek leaderboard (ulang CP yang kelewat)",
    Desc = "Matikan kalau stat CP di leaderstats tidak cocok / bikin loop nyangkut",
    Value = true, id = "g14_lbcheck",
    Callback = function(v) if not silent then CHECK_LB = v end end,
})
cSum:Toggle({
    Title = "Anti Game Paused",
    Desc = "Matikan StreamingPauseMode supaya game tidak pause saat teleport jauh",
    Value = true, id = "g14_antipause",
    Callback = function(v) if not silent then ANTI_PAUSE = v end end,
})
cSum:Toggle({
    Title = "Preload area sebelum teleport",
    Desc = "Cadangan kalau masih Game Paused. Bisa bikin tiap CP sedikit lebih lambat",
    Value = false, id = "g14_preload",
    Callback = function(v) if not silent then PRELOAD = v end end,
})
cSum:Input({
    Title = "Delay teleport (detik)", Value = tostring(TP_DELAY), Placeholder = "0.1", ButtonText = "Set", id = "g14_tpdelay",
    Callback = function(v) local n = tonumber(v); if n then TP_DELAY = math.max(0.03, n) end end,
    OnButton = function(v)
        local n = tonumber(v)
        if n then TP_DELAY = math.max(0.03, n); N("Delay", "Diset: " .. TP_DELAY, "#50C864") end
    end,
})

cSum:Input({
    Title = "Tahan di BACK BC (detik)", Value = tostring(BACK_WAIT), Placeholder = "5", ButtonText = "Set", id = "g14_backwait",
    Callback = function(v) local n = tonumber(v); if n then BACK_WAIT = math.max(0, n) end end,
    OnButton = function(v)
        local n = tonumber(v)
        if n then BACK_WAIT = math.max(0, n); N("BACK BC", "Tahan " .. BACK_WAIT .. " detik", "#50C864") end
    end,
})

local cTp = SummitPage:AddCard({ Title = "Teleport Manual", Icon = "map-pin", Column = 2 })
cTp:Input({
    Title = "Nomor CP (1-" .. #WPS .. ", " .. #WPS .. " = BACK BC)", Value = "1", Placeholder = "1-" .. #WPS,
    ButtonText = "TP", id = "g14_cp",
    OnButton = function(v)
        local n = math.floor(tonumber(v) or 0)
        local wp = WPS[n]
        if wp and TP(wp[2]) then N("Teleport", "CP " .. wp[1], "#6495ED")
        else N("Teleport", "Nomor tidak valid / karakter belum ada", "#DC3232") end
    end,
})
local cSumSt = SummitPage:AddCard({ Title = "Status Summit", Icon = "activity", Column = 2 })
local sumLbl = cSumSt:Label({ Text = "-", Size = 11, Color = "Text" })

task.spawn(function()
    while W.Alive do
        task.wait(0.3)
        pcall(function()
            stLbl:SetText("Status: " .. stats.status ..
                "\nCasts: " .. stats.casts .. "   Fish: " .. stats.fish .. "   Failed: " .. stats.fail ..
                "\nDelay: " .. fmt(CFG.delay) .. "s   Rod: " .. CFG.rod ..
                "\nTelur: " .. eggStats.claimed .. " diambil   Di folder: " .. eggStats.count ..
                "\n(" .. eggStats.status .. ")")
            local lb = ReadCP()
            sumLbl:SetText("Status: " .. sumStats.status ..
                "\nCP: " .. sumStats.cp .. "   Putaran: " .. sumStats.rounds ..
                "\nDelay: " .. TP_DELAY .. "s   Leaderboard CP: " .. (lb and tostring(lb) or "tidak ketemu") ..
                (lbDead and " (tidak responsif, dilewati)" or ""))
        end)
    end
end)

task.spawn(function()
    while W.Alive do
        if ANTI_PAUSE then pcall(antiPause) end
        task.wait(2)
    end
end)

W:OnUnload(function()
    run += 1; running = false
    sumRun += 1; summitOn = false
    eggRun += 1; eggOn = false
    DropDecoy()
end)

-- Player and Home (+ Settings) live in ui.lua; each part is wrapped against errors.
for _, step in ipairs({
    function() W:BuildPlayer(PlayerPage) end,
    function() W:BuildHome({ Game = "Mount Nestapa", Version = "v1.0" }, HomePage) end,
}) do
    local ok, err = pcall(step)
    if not ok then
        warn("[Sevoice] UI error: " .. tostring(err))
        N("UI error", tostring(err), "#DC3232", 10)
    end
end

W:SelectPage("Main")
W:Ready()
W:OnBooted(function() N("Sevoice", "Mount Nestapa loaded  ·  RCtrl to open/close", "#50C864", 4) end)
print("[Mount Nestapa] Auto Fishing + Auto Summit ready.")
