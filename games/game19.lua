-- Sevoice | Mount Forgotten - Auto Fishing (BETA) + Auto Summit + Auto Sell
-- TANPA HOOK (game ini kick kalau InvokeServer di-hook, kode 267).
-- Auto fishing memanggil fungsi controller game sendiri (FishingController), jadi remote
-- dikirim oleh game dengan argumen yang valid.
local BASE = "https://raw.githubusercontent.com/katssV7/Test/refs/heads/main/"
local UI = loadstring(game:HttpGet(BASE .. "ui.lua"))()

local W = UI:CreateWindow({
    Title     = "Sevoice",
    Version   = "v1.0",
    Game      = "Mount Forgotten",
    Folder    = "Sevoice/MountForgotten",
    ToggleKey = Enum.KeyCode.RightControl,
})

local function N(title, desc, color, dur)
    W:Notify({ Title = title, Desc = desc or "", Color = color or "#6495ED", Duration = dur or 3 })
end

local Players, RS = game:GetService("Players"), game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer

-- ===== SETTINGS =====
local TP_DELAY   = 0.15    -- jeda teleport antar CP (detik)
local BACK_WAIT  = 5       -- tahan di BACK BC sebelum ulang ke CP 1 (detik)
local STAY_CP1   = true    -- avatar terlihat diam di CP 1 (klon lokal)
local ANTI_PAUSE = true    -- matikan StreamingPauseMode (anti "Game Paused")

local POWER      = 0.97    -- lepas charge saat power >= ini (0-1)
local BITE_MAX   = 40      -- maks tunggu gigitan (detik)
local REEL_MAX   = 45      -- maks durasi reel (detik)
local REEL_SKIP_DELAY = 0  -- jeda sebelum reel di-skip (detik). Naikkan (mis. 0.5-1.5) kalau server sering balas "fast"
local BLATANT    = true   -- mode ultra cepat (seed charge tercepat, tanpa jeda ekstra), toggle di UI
local INSTANT_CAST = false -- (blatant) lempar tanpa nunggu bar charge; bonus luck dari charge hilang
local reelScale    = 0.6   -- (blatant) durasi tarik vs klik normal, naik sendiri kalau ditolak
local MIN_CYCLE   = 0.25   -- Cooldown server antar lemparan (Config.Fishing.Cooldown)
local CLICK_DELAY = 0.15   -- jeda klik saat reel (detik)
local CYCLE_DELAY = 0.6    -- jeda antar lemparan (detik)

local AUTO_SELL  = true    -- jual otomatis kalau ikan di tas >= SELL_AT
local SELL_AT    = 30

local FISH_DELAY = 0.1   -- jeda klik reel & antar lemparan (detik), diatur slider
local fst = { status = "idle", casts = 0, catches = 0, fail = 0 }
local sumStats = { status = "idle", cp = "-", rounds = 0 }
local sellStats = { status = "idle", sold = 0 }
local fishRun, fishOn = 0, false
local sumRun, summitOn = 0, false
local busy = false         -- mutex untuk jual (teleport ke NPC)

local function Root() local c = LP.Character; return c and c:FindFirstChild("HumanoidRootPart") end
local function TP(p)
    local r = Root()
    if not r then return false end
    r.CFrame = CFrame.new(p)
    r.AssemblyLinearVelocity = Vector3.zero
    r.AssemblyAngularVelocity = Vector3.zero
    return true
end

-- set toggle dari kode (aman kalau method tidak ada)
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

-- anti "Game Paused" (StreamingEnabled)
local function antiPause()
    local ok = pcall(function() workspace.StreamingPauseMode = Enum.StreamingPauseMode.Disabled end)
    if not ok and sethiddenproperty then
        pcall(function() sethiddenproperty(workspace, "StreamingPauseMode", Enum.StreamingPauseMode.Disabled) end)
    end
end
pcall(antiPause)

-- ===== modul game (hanya dibaca / dipanggil, tidak ada hook) =====
local Shared = RS:WaitForChild("Shared", 10)
local okA, AceLise = pcall(function() return require(Shared.Paket.AceLise) end)
local okC, CfgFish = pcall(function() return require(Shared.Game.Config.Fishing) end)
local okB, ChargeBar = pcall(function() return require(Shared.Sistem.Fishing.Core.ChargeBar) end)
local okR, ReelUI = pcall(function() return require(Shared.Sistem.Fishing.Ui.ReelUI) end)
local function getCtrl()
    if not okA or not AceLise then return nil end
    local ok, c = pcall(function() return AceLise.Client.GetController("FishingController") end)
    return ok and c or nil
end
local ROD_ATTR = (okC and CfgFish and CfgFish.ToolAttribute) or "FishingRod"
local STATE_ATTR = okC and CfgFish and CfgFish.StateAttribute or nil

-- ===== util data =====
local function leader(name)
    local ls = LP:FindFirstChild("leaderstats")
    local v = ls and ls:FindFirstChild(name)
    return v and v.Value or 0
end
local function fishCount()
    local n = 0
    local function scan(c)
        if not c then return end
        for _, t in ipairs(c:GetChildren()) do
            if t:IsA("Tool") and t:GetAttribute(ROD_ATTR) == nil and t:GetAttribute("SpeedTool") == nil
                and not t.Name:find("^Coil") then
                n += 1
            end
        end
    end
    scan(LP:FindFirstChildOfClass("Backpack")); scan(LP.Character)
    return n
end

-- ======================================================================
-- AUTO SELL (prompt "Jual Semua" di Mang ACE, lalu tombol konfirmasi "Jual")
-- ======================================================================
local SELL_SPOT = Vector3.new(7440, 1908, -9171)   -- dekat NPC jual ikan
local function dig(root, ...)
    local cur = root
    for _, n in ipairs({ ... }) do
        if not cur then return nil end
        cur = cur:FindFirstChild(n)
    end
    return cur
end
local function sellParts()
    local kit = workspace:FindFirstChild("SummitKitSistem")
    local npc = kit and kit:FindFirstChild(".Jual Ikan")
    local part = npc and npc:FindFirstChild("SellPromptPart")
    local pr = part and part:FindFirstChildWhichIsA("ProximityPrompt", true)
    return part, pr
end
local function press(btn)
    if not btn then return false end
    local fired = false
    if getconnections then
        for _, sig in ipairs({ "Activated", "MouseButton1Click", "MouseButton1Down", "MouseButton1Up" }) do
            pcall(function()
                for _, c in ipairs(getconnections(btn[sig])) do
                    c:Fire(); fired = true
                end
            end)
        end
    end
    return fired
end

local function doSell(alive)
    alive = alive or function() return true end
    if busy then return false end
    busy = true
    local ok, res = pcall(function()
        local r = Root()
        if not r then sellStats.status = "karakter belum ada"; return false end
        local back = r.CFrame
        sellStats.status = "ke NPC jual"
        TP(SELL_SPOT)
        local t0 = os.clock()
        local part, pr
        while os.clock() - t0 < 6 do                      -- tunggu area ke-stream
            part, pr = sellParts()
            if part and pr then break end
            task.wait(0.25)
        end
        if not (part and pr) then
            sellStats.status = "NPC jual tidak ketemu"
            r.CFrame = back
            return false
        end
        local before = leader("Coins")
        local sold = false
        for attempt = 1, 3 do
            if not alive() then break end
            TP(part.Position + Vector3.new(0, 3, 0))
            task.wait(0.5)
            sellStats.status = "jual (" .. attempt .. ")"
            if fireproximityprompt then pcall(fireproximityprompt, pr) end
            task.wait(0.9)
            local yes = dig(LP:FindFirstChildOfClass("PlayerGui"), "Root", "JualIkan", "Confirm", "Canvas", "Body", "Buttons", "Yes")
            press(yes)
            local tw = os.clock()
            while os.clock() - tw < 3 do
                if leader("Coins") > before then sold = true; break end
                task.wait(0.2)
            end
            if sold then break end
        end
        task.wait(0.3)
        local rr = Root()
        if rr then rr.CFrame = back end
        if sold then
            sellStats.sold += 1
            sellStats.status = "terjual (+" .. (leader("Coins") - before) .. " coins)"
        else
            sellStats.status = "tidak ada ikan / gagal jual"
        end
        return sold
    end)
    busy = false
    return ok and res or false
end

-- ======================================================================
-- AUTO FISHING (BETA) lewat FishingController milik game
-- ======================================================================
local function equipRod()
    local ctrl = getCtrl()
    if ctrl and ctrl:_rodEquipped() then return true end
    local bp = LP:FindFirstChildOfClass("Backpack")
    local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
    if not (bp and hum) then return false end
    for _, t in ipairs(bp:GetChildren()) do
        if t:IsA("Tool") and t:GetAttribute(ROD_ATTR) ~= nil then
            hum:EquipTool(t)
            task.wait(0.5)
            return true
        end
    end
    return false
end

-- Seed charge tercepat: kecepatan bar = f(seed) (ChargeBar.Power), jadi pilih seed yang
-- paling cepat mencapai POWER. Dihitung sekali lalu dipakai ulang tiap lemparan.
local fastSeeds, fastFor = nil, nil
local function buildFastSeeds(alive)
    if not (okB and okC and CfgFish and CfgFish.Charge) then return nil end
    local best = {}
    for i = 1, 400 do
        local seed = math.random(1, 999999)
        local tHit
        for k = 0, 300 do
            local t = k * 0.01
            local okp, p = pcall(ChargeBar.Power, 0, seed, CfgFish.Charge, t)
            if okp and type(p) == "number" and p >= POWER then tHit = t; break end
        end
        if tHit then best[#best + 1] = { seed = seed, t = tHit } end
        if i % 25 == 0 then task.wait(); if not alive() then return nil end end
    end
    table.sort(best, function(a, b) return a.t < b.t end)
    local out = {}
    for i = 1, math.min(15, #best) do out[i] = best[i] end
    return #out > 0 and out or nil
end

local function fishLoop(id)
    local lastCast = 0
    local function alive() return fishOn and fishRun == id and W.Alive end
    local function sl(t)
        local t0 = os.clock()
        while os.clock() - t0 < t do
            if not alive() then return false end
            task.wait(0.03)
        end
        return alive()
    end
    while alive() do
        local ok, err = pcall(function()
            local ctrl = getCtrl()
            if not ctrl or not okC then
                fst.status = "controller game tidak ketemu"; sl(2); return
            end
            if AUTO_SELL and fishCount() >= SELL_AT then
                fst.status = "jual ikan"
                doSell(alive)
                if not alive() then return end
            end
            if not equipRod() then fst.status = "rod tidak ketemu"; sl(2); return end

            -- bersihkan sisa lemparan sebelumnya lewat remote (tanpa nunggu animasi)
            if STATE_ATTR and LP:GetAttribute(STATE_ATTR) ~= nil and not ctrl._reel then
                pcall(ctrl._invoke, ctrl, "cancel")
                if not sl(BLATANT and 0.03 or 0.1) then return end
            end

            local before = leader("Tarikan")

            -- CHARGE langsung ke remote: kirim seed, hitung power sendiri, tanpa UI
            fst.status = "charge"
            local seed = math.random(1, 999999)
            local instant = BLATANT and INSTANT_CAST
            if BLATANT and not instant then
                if fastFor ~= POWER then fastSeeds = buildFastSeeds(alive); fastFor = POWER end
                if fastSeeds then seed = fastSeeds[math.random(1, #fastSeeds)].seed end
            end
            local startT = workspace:GetServerTimeNow()
            if ctrl._chargeSignal then pcall(function() ctrl._chargeSignal:Fire(seed) end) end
            if instant then
                task.wait(0.3)   -- beri waktu server mencatat charge
            elseif okB then
                local tc = os.clock()
                while os.clock() - tc < 4 do
                    local okp, p = pcall(ChargeBar.Power, startT, seed, CfgFish.Charge)
                    if okp and type(p) == "number" and p >= POWER then break end
                    task.wait()
                end
            end

            -- CAST langsung lewat remote game (argumen valid dari controller)
            fst.status = "lempar"
            local target = ctrl:_target(CfgFish.CastDistance)
            if not target then fst.status = "karakter belum ada"; sl(1); return end
            local okCast = ctrl:_invoke("cast", target)
            if not okCast then
                fst.fail += 1
                fst.status = "cast ditolak"
                if instant then INSTANT_CAST = false end   -- balik ke charge normal
                sl(BLATANT and 0.1 or math.max(FISH_DELAY, 0.3))
                return
            end
            fst.casts += 1
            lastCast = os.clock()

            -- tunggu gigitan (ctrl._reel diisi oleh game saat ikan menggigit)
            fst.status = "nunggu gigitan"
            local tb = os.clock()
            while not ctrl._reel and os.clock() - tb < BITE_MAX do
                task.wait()
                if not alive() then return end
            end
            local got = false
            if ctrl._reel then
                local biteT = os.clock() - tb
                local reelStart = os.clock()
                fst.status = "reel"
                local r = ctrl._reel
                -- tahan selama kira-kira durasi minigame, jangan langsung kirim "reel".
                -- Selama ditahan, progress dijaga supaya ikan tidak lepas di sisi klien.
                local rc = CfgFish.Reel
                local clicks = math.ceil((1 - (r.progress or 0.25)) / math.max(r.power or rc.ClickPower, 0.01))
                local hold = math.max(rc.ReelGrace, clicks * rc.ClickDelay) * (BLATANT and reelScale or 1) + REEL_SKIP_DELAY
                local th = os.clock()
                while os.clock() - th < hold and ctrl._reel == r and not r.done do
                    r.progress = math.max(r.progress, 0.8)
                    r.started = ctrl._clock
                    r.nextShift = math.huge
                    task.wait()
                    if not alive() then return end
                end
                if ctrl._reel == r and not r.done then
                    r.progress, r.shown, r.done = 1, 1, true
                    if okR and ReelUI then pcall(ReelUI.SetProgress, 1) end
                    local ts, res = os.clock(), nil
                    while alive() and ctrl._reel == r and os.clock() - ts < 6 do
                        local okReel
                        okReel, res = ctrl:_invoke("reel")
                        if okReel then got = true; break end
                        task.wait(0.35)   -- di atas cooldown server (0.25)
                    end
                    if got then
                        fst.reply = "berhasil"
                    else
                        fst.reply = "ditolak: " .. tostring(res)
                        fst.fail += 1
                        reelScale = math.min(1.5, reelScale + 0.25)   -- otomatis diperlambat
                    end
                    if ctrl._reel == r then pcall(ctrl._hideReel, ctrl) end
                end
                fst.times = string.format("gigit %.1fs, tarik %.2fs", biteT, os.clock() - reelStart)
            end
            if not BLATANT then task.wait(0.05) end
            if got or leader("Tarikan") > before then fst.catches += 1 end
            -- hormati Cooldown server supaya lemparan berikutnya tidak ditolak
            local gap = MIN_CYCLE - (os.clock() - lastCast)
            if gap > 0 then sl(gap) end
        end)
        if not ok then
            fst.status = "error: " .. tostring(err):sub(1, 60)
            warn("[fishing] " .. tostring(err))
            sl(1.5)
        end
    end
    fst.status = "idle"
end

local function startFish()
    if fishOn then return end
    fishOn = true
    fishRun += 1
    local id = fishRun
    task.spawn(fishLoop, id)
end
local function stopFish()
    fishRun += 1; fishOn = false; fst.status = "idle"
    local ctrl = getCtrl()
    if ctrl then pcall(ctrl._cancelCharge, ctrl) end
end

-- ======================================================================
-- AUTO SUMMIT: MOUNT FORGOTTEN (21 CP + BACK BC)
-- ======================================================================
local WPS = {
    { "1",       Vector3.new(3.00, 353.12, -269.00) },
    { "2",       Vector3.new(102.79, 349.93, -700.84) },
    { "3",       Vector3.new(758.00, 401.93, -738.00) },
    { "4",       Vector3.new(1410.45, 518.37, -752.49) },
    { "5",       Vector3.new(2033.23, 553.93, -892.46) },
    { "6",       Vector3.new(2025.01, 553.99, -1702.54) },
    { "7",       Vector3.new(2027.09, 731.62, -2566.86) },
    { "8",       Vector3.new(2023.08, 795.87, -3289.51) },
    { "9",       Vector3.new(2149.48, 842.51, -4013.82) },
    { "10",      Vector3.new(3026.52, 786.52, -3885.19) },
    { "11",      Vector3.new(4037.79, 802.81, -3993.07) },
    { "12",      Vector3.new(4912.93, 803.07, -4156.72) },
    { "13",      Vector3.new(4836.16, 954.45, -5180.12) },
    { "14",      Vector3.new(4925.61, 1027.59, -5911.17) },
    { "15",      Vector3.new(5708.16, 1154.48, -5921.83) },
    { "16",      Vector3.new(6732.07, 1172.46, -5908.07) },
    { "17",      Vector3.new(7662.26, 1283.92, -6090.27) },
    { "18",      Vector3.new(7544.15, 1407.18, -6791.36) },
    { "19",      Vector3.new(6872.99, 1501.52, -7037.81) },
    { "20",      Vector3.new(7451.00, 1548.61, -8138.66) },
    { "SUMMIT",  Vector3.new(7414.99, 1907.60, -9009.39) },
    { "BACK BC", Vector3.new(7392.57, 1907.60, -9305.09) },
}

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

local function sumWait(id, t)
    local t0 = os.clock()
    while os.clock() - t0 < t do
        task.wait(math.min(0.05, math.max(t - (os.clock() - t0), 0.005)))
        if sumRun ~= id then return false end
    end
    return sumRun == id
end

local startPos
local function SummitRound(id)
    if not Root() then sumStats.status = "menunggu karakter"; sumWait(id, 1); return end
    for i, wp in ipairs(WPS) do
        if sumRun ~= id then return end
        while busy and sumRun == id do task.wait(0.1) end      -- tunggu kalau lagi jual
        sumStats.cp = wp[1] .. " (" .. i .. "/" .. #WPS .. ")"
        sumStats.status = "teleport checkpoint " .. wp[1]
        if STAY_CP1 and decoy then SetRealHidden(true) end
        TP(wp[2])
        if not sumWait(id, TP_DELAY) then return end
        if i == #WPS then
            if BACK_WAIT > 0 then
                sumStats.status = "tahan di BACK BC " .. BACK_WAIT .. "s"
                if not sumWait(id, BACK_WAIT) then return end
            end
            if AUTO_SELL and fishCount() >= SELL_AT then
                sumStats.status = "jual ikan"
                doSell(function() return sumRun == id end)
            end
        end
    end
    sumStats.rounds += 1
end

local function startSummit()
    if summitOn then return end
    summitOn = true
    sumRun += 1
    local id = sumRun
    local r = Root()
    startPos = r and r.Position
    if STAY_CP1 then MakeDecoy() end
    task.spawn(function()
        while summitOn and sumRun == id and W.Alive do
            local ok, err = pcall(SummitRound, id)
            if not ok then warn("[summit] " .. tostring(err)) end
            if not sumWait(id, 0.05) then break end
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

-- ======================================================================
-- UI
-- ======================================================================
local HomePage   = W:AddPage({ Name = "Home", Icon = "house" })
local Main       = W:AddPage({ Name = "Main", Icon = "fish" })
local SummitPage = W:AddPage({ Name = "Summit", Icon = "mountain" })
local PlayerPage = W:AddPage({ Name = "Player", Icon = "user" })

local fishTog, sumTog

local cFish = Main:AddCard({ Title = "Auto Fishing (BETA)", Icon = "fish", Column = 1 })
fishTog = cFish:Toggle({
    Title = "Auto Fishing", id = "g19_autofish",
    Desc = "Hadap ke air, pegang/punya rod. Pakai controller game sendiri",
    Callback = function(v)
        if silent then return end
        if v then
            if summitOn then
                stopSummit(true)
                setToggle(sumTog, false)
                N("Auto Summit", "Dimatikan, fishing aktif", "#DC3232")
            end
            startFish()
        else
            stopFish()
        end
        N("Auto Fishing", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end,
})
cFish:Toggle({
    Title = "Blatant (ultra cepat)", id = "g19_blatant", Value = BLATANT,
    Desc = "Seed charge tercepat, tanpa jeda ekstra. Gigitan tetap ditentukan server",
    Callback = function(v) BLATANT = v and true or false end,
})
cFish:Toggle({
    Title = "Lempar instan (saat blatant)", id = "g19_instant", Value = INSTANT_CAST,
    Desc = "Tanpa nunggu bar charge. Lebih cepat, tapi bonus luck hilang",
    Callback = function(v) INSTANT_CAST = v and true or false end,
})
cFish:Input({
    Title = "Lepas charge saat power >= (0.5 - 1)", Value = tostring(POWER), Placeholder = "0.97", ButtonText = "Set", id = "g19_power",
    Callback = function(v) local n = tonumber(v); if n then POWER = math.clamp(n, 0.5, 1) end end,
    OnButton = function(v)
        local n = tonumber(v)
        if n then POWER = math.clamp(n, 0.5, 1); N("Power", tostring(POWER), "#50C864") end
    end,
})
-- Delay: slider (1 = 0.01 detik) + kotak angka (detik), saling sinkron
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
    if from == "slider" then n = n / 100 end
    n = math.clamp(math.floor(n * 100 + 0.5) / 100, 0.01, 5)
    FISH_DELAY = n
    if from == "slider" then push(inputObj, fmt(n))
    elseif from == "input" then push(sliderObj, math.floor(n * 100 + 0.5)) end
end
local okS, s = pcall(function()
    return cFish:Slider({
        Title = "Delay slider (1 = 0.01 detik, 500 = 5 detik)", id = "g19_delay",
        Min = 1, Max = 500, Default = 10, Value = 10,
        Step = 1, Increment = 1, Suffix = "",
        Callback = function(v) setDelay(v, "slider") end,
    })
end)
if okS then sliderObj = s end
inputObj = cFish:Input({
    Title = "Delay manual detik (0.01 - 5)", Value = fmt(FISH_DELAY), Placeholder = "0.10", ButtonText = "Set",
    id = "g19_delayInput",
    Callback = function(v) setDelay(v, "input") end,
    OnButton = function(v)
        setDelay(v, "input")
        N("Delay", fmt(FISH_DELAY) .. " detik", "#50C864")
    end,
})

local cSell = Main:AddCard({ Title = "Auto Sell", Icon = "pointer", Column = 1 })
cSell:Toggle({
    Title = "Jual otomatis", id = "g19_autosell", Value = true,
    Desc = "Teleport ke Mang ACE, tekan Jual Semua, lalu balik ke posisi semula",
    Callback = function(v) if not silent then AUTO_SELL = v end end,
})
cSell:Input({
    Title = "Jual kalau ikan di tas >=", Value = tostring(SELL_AT), Placeholder = "30", ButtonText = "Set", id = "g19_sellat",
    Callback = function(v) local n = tonumber(v); if n then SELL_AT = math.max(1, math.floor(n)) end end,
    OnButton = function(v)
        local n = tonumber(v)
        if n then SELL_AT = math.max(1, math.floor(n)); N("Jual", "Mulai dari " .. SELL_AT .. " ikan", "#50C864") end
    end,
})
cSell:Button({
    Title = "Jual sekarang", Text = "Jual",
    Callback = function()
        task.spawn(function()
            local ok = doSell()
            N("Jual ikan", ok and "Berhasil" or sellStats.status, ok and "#50C864" or "#DC3232")
        end)
    end,
})

local cStat = Main:AddCard({ Title = "Status", Icon = "activity", Column = 2 })
local stLbl = cStat:Label({ Text = "-", Size = 11, Color = "Text" })

-- ---------- Summit ----------
local cSum = SummitPage:AddCard({ Title = "Auto Summit", Icon = "mountain", Column = 1 })
sumTog = cSum:Toggle({
    Title = "Auto Summit (CP 1 -> SUMMIT -> BACK BC)", id = "g19_summit",
    Callback = function(v)
        if silent then return end
        if v then
            if fishOn then
                stopFish()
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
    Desc = "Hanya tampilan di layarmu. Pasang sebelum ON",
    Value = true, id = "g19_stay",
    Callback = function(v) if not silent then STAY_CP1 = v end end,
})
cSum:Toggle({
    Title = "Anti Game Paused",
    Desc = "Matikan StreamingPauseMode supaya tidak pause saat teleport jauh",
    Value = true, id = "g19_antipause",
    Callback = function(v) if not silent then ANTI_PAUSE = v end end,
})
cSum:Input({
    Title = "Delay teleport (detik)", Value = tostring(TP_DELAY), Placeholder = "0.15", ButtonText = "Set", id = "g19_tpdelay",
    Callback = function(v) local n = tonumber(v); if n then TP_DELAY = math.max(0.05, n) end end,
    OnButton = function(v)
        local n = tonumber(v)
        if n then TP_DELAY = math.max(0.05, n); N("Delay", "Diset: " .. TP_DELAY, "#50C864") end
    end,
})
cSum:Input({
    Title = "Tahan di BACK BC (detik)", Value = tostring(BACK_WAIT), Placeholder = "5", ButtonText = "Set", id = "g19_backwait",
    Callback = function(v) local n = tonumber(v); if n then BACK_WAIT = math.max(0, n) end end,
    OnButton = function(v)
        local n = tonumber(v)
        if n then BACK_WAIT = math.max(0, n); N("BACK BC", "Tahan " .. BACK_WAIT .. " detik", "#50C864") end
    end,
})

local cTp = SummitPage:AddCard({ Title = "Teleport Manual", Icon = "map-pin", Column = 2 })
cTp:Input({
    Title = "Nomor CP (1-" .. #WPS .. ", " .. #WPS .. " = BACK BC)", Value = "1", Placeholder = "1-" .. #WPS,
    ButtonText = "TP", id = "g19_cp",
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
            stLbl:SetText("Fishing: " .. fst.status ..
                "\nLempar: " .. fst.casts .. "   Dapat: " .. fst.catches .. "   Gagal: " .. fst.fail ..
                "\nWaktu terakhir: " .. (fst.times or "-") ..
                "\nBalasan reel: " .. (fst.reply or "-") ..
                "\nIkan di tas: " .. fishCount() .. "   Tarikan: " .. leader("Tarikan") ..
                "\nJual: " .. sellStats.status .. "  (" .. sellStats.sold .. "x)" ..
                "\nCoins: " .. leader("Coins") ..
                ((okA and okC and okB) and "" or "\n!! modul game tidak terbaca (fishing mati)"))
            sumLbl:SetText("Status: " .. sumStats.status ..
                "\nCP: " .. sumStats.cp .. "   Putaran: " .. sumStats.rounds ..
                "\nDelay: " .. TP_DELAY .. "s   Summit: " .. leader("Summit"))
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
    fishRun += 1; fishOn = false
    sumRun += 1; summitOn = false
    DropDecoy()
end)

for _, step in ipairs({
    function() W:BuildPlayer(PlayerPage) end,
    function() W:BuildHome({ Game = "Mount Forgotten", Version = "v1.0" }, HomePage) end,
}) do
    local ok, err = pcall(step)
    if not ok then
        warn("[Sevoice] UI error: " .. tostring(err))
        N("UI error", tostring(err), "#DC3232", 10)
    end
end

W:SelectPage("Main")
W:Ready()
W:OnBooted(function() N("Sevoice", "Mount Forgotten loaded  ·  RCtrl to open/close", "#50C864", 4) end)
print("[Mount Forgotten] Auto Fishing (BETA) + Auto Summit + Auto Sell ready.")
