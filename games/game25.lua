-- Sevoice | Mount Nongs - Instant / Ultra Fast Fishing
-- Alur asli game (dari dump), semuanya di client:
--   lempar -> tunggu 3-6 dtk -> ResolveCatch(rod, power, hookPos) -> minigame tap -> FishGiver({name, weight, rarity, hookPosition})
-- Script ini melewati animasi, tunggu 3-6 dtk dan minigame: langsung ResolveCatch lalu FishGiver.
--   Instant    : tunggu singkat (default 0.8 dtk) lalu tangkap
--   Ultra Fast : tanpa tunggu, jeda antar tangkapan minimal
-- Kalau server menolak (jumlah ikan tidak bertambah), delay dinaikkan otomatis.
local BASE = "https://raw.githubusercontent.com/katssV7/Test/refs/heads/main/"
local UI = loadstring(game:HttpGet(BASE .. "ui.lua"))()

local W = UI:CreateWindow({
    Title     = "Sevoice",
    Version   = "v1.0",
    Game      = "Mount Nongs",
    Folder    = "Sevoice/MountNongs",
    ToggleKey = Enum.KeyCode.RightControl,
})
local function N(title, desc, color, dur)
    W:Notify({ Title = title, Desc = desc or "", Color = color or "#6495ED", Duration = dur or 3 })
end

local Players, RS = game:GetService("Players"), game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local LP = Players.LocalPlayer
local Cam = workspace.CurrentCamera
local Fishing = RS:WaitForChild("FishingSystem")

-- ===== remotes & modules =====
local R = {
    Giver   = Fishing:WaitForChild("FishGiver"),
    Cast    = Fishing:WaitForChild("CastReplication"),
    Cleanup = Fishing:WaitForChild("CleanupCast"),
    Hammer  = Fishing:WaitForChild("HammerStandPhase"),
    Resolve = Fishing:WaitForChild("ResolveCatch"),
}
local inv = Fishing:FindFirstChild("InventoryEvents")
local SellAllRF = inv and inv:FindFirstChild("Inventory_SellAll")

local CastMod
pcall(function() CastMod = require(Fishing:WaitForChild("FishingModules"):WaitForChild("CastingSystem")) end)

local Anim
pcall(function() Anim = require(Fishing:WaitForChild("FishingModules"):WaitForChild("AnimationController")) end)

local ROD_NAMES = { ["Basic Rod"] = true }
pcall(function()
    local cfg = require(RS:WaitForChild("Configs"):WaitForChild("Fishing"):WaitForChild("RodShopConfig"))
    for name in pairs(cfg) do ROD_NAMES[name] = true end
end)

-- ===== config =====
local CFG = {
    delay    = 2,    -- detik antara lempar dan ResolveCatch
    gap      = 1,    -- jeda setelah satu tangkapan
    threads  = 1,      -- jumlah worker paralel
    replicate = true,  -- kirim CastReplication/HammerStandPhase seperti game (orang lain melihat lemparan)
    adaptive = true,   -- naikkan delay otomatis kalau server tidak menghitung ikan
    anim     = true,   -- mainkan animasi lempar/tarik + kail + tali seperti game asli
}
local SELL = { enabled = false, every = 100 }
local PRESETS = {
    ["Instant (2 / 1)"]    = { delay = 2, gap = 1 },
    ["Ultra Fast (1 / 1)"] = { delay = 1, gap = 1 },
}
local stats = { sent = 0, credited = 0, fail = 0, sold = 0, status = "idle", delay = CFG.delay }
local rarity = {}
local run, running = 0, false
local sinceSell = 0

-- ikan yang benar-benar dihitung server (atribut pemain naik)
local lastTotal = LP:GetAttribute("TotalFishCaught")
LP:GetAttributeChangedSignal("TotalFishCaught"):Connect(function()
    local v = LP:GetAttribute("TotalFishCaught")
    if type(v) == "number" and type(lastTotal) == "number" and v > lastTotal then
        stats.credited = stats.credited + (v - lastTotal)
    end
    lastTotal = v
end)

-- ===== helpers =====
local function alive(id) return run == id end
local function wait(id, t)
    if t <= 0 then return alive(id) end
    local t0 = os.clock()
    while os.clock() - t0 < t do task.wait(0.03); if not alive(id) then return false end end
    return true
end
local function char() return LP.Character end
local function hrp() local c = char(); return c and c:FindFirstChild("HumanoidRootPart") end

local function isRod(t)
    return t:IsA("Tool") and t:FindFirstChild("Part") ~= nil and (ROD_NAMES[t.Name] or t.Name:lower():find("rod") ~= nil)
end
local function rodTool()
    local c = char()
    if not c then return nil end
    for _, t in ipairs(c:GetChildren()) do if isRod(t) then return t end end
end
local function ensureRod()
    local r = rodTool()
    if r then return r end
    local c = char()
    local hum = c and c:FindFirstChildOfClass("Humanoid")
    if not hum then return nil end
    for _, t in ipairs(LP.Backpack:GetChildren()) do
        if isRod(t) then hum:EquipTool(t); task.wait(0.6); return rodTool() end
    end
end

-- ===== titik air untuk hook =====
local function inCore(p)
    local z = workspace:FindFirstChild("Tempatmancingcore")
    if not z then return false end
    for _, part in ipairs(z:GetChildren()) do
        if part:IsA("BasePart") then
            local o = part.CFrame:PointToObjectSpace(p)
            local h = part.Size * 0.5
            if math.abs(o.X) <= h.X + 2 and math.abs(o.Y) <= h.Y + 6 and math.abs(o.Z) <= h.Z + 2 then return true end
        end
    end
    return false
end
local function surfaceY(x, z)
    if not CastMod then return nil end
    local ok, y = pcall(CastMod.GetWaterSurfaceY, CastMod, x, z, nil)
    return ok and y or nil
end

local manualHook, hookCache, hookFrom = nil, nil, nil
local function findHook()
    if manualHook then return manualHook end
    local h = hrp()
    if not h then return nil end
    local o = h.Position
    if hookCache and hookFrom and (o - hookFrom).Magnitude < 3 then return hookCache end
    local look = h.CFrame.LookVector
    local base = math.atan2(look.X, look.Z)
    for _, dist in ipairs({ 10, 14, 18, 8, 22, 6, 26 }) do
        for i = 0, 23 do
            local a = base + (i % 2 == 0 and 1 or -1) * math.ceil(i / 2) * math.rad(15)
            local x, z = o.X + math.sin(a) * dist, o.Z + math.cos(a) * dist
            local y = surfaceY(x, z)
            if y and math.abs(y - o.Y) < 12 then
                local p = Vector3.new(x, y + 0.15, z)
                -- Core bukan zona terlarang; ResolveCatch menentukan jenis spot.
                hookCache, hookFrom = p, o
                return p
            end
        end
    end
    return nil
end

-- ===== animasi & visual lempar (pakai modul game sendiri) =====
local function anim(method, ...)
    if CFG.anim and Anim then pcall(Anim[method], Anim, ...) end
end

-- AnimationController.Reload(humanoid, rod) adalah jalur yang dipakai game
-- saat rod di-equip; ini memuat animasi sesuai AppliedSkin/CustomAnimations.
local lastAnimRod, lastAnimSkin
local function reloadRodAnimations(rod)
    if not (CFG.anim and Anim and rod) then return end
    local c = char()
    local hum = c and c:FindFirstChildOfClass("Humanoid")
    if not hum then return end
    local skin = rod:FindFirstChild("AppliedSkin")
    local skinValue = skin and skin:IsA("StringValue") and skin.Value or ""
    if lastAnimRod == rod and lastAnimSkin == skinValue then return end
    local ok = pcall(function() Anim:Reload(hum, rod) end)
    if ok then
        lastAnimRod, lastAnimSkin = rod, skinValue
        pcall(function() Anim:Play("EquippedAnimation", 0.3) end)
    end
end

local function bindRodAnimationRefresh()
    local c = char()
    if not c then return end
    for _, tool in ipairs(c:GetChildren()) do
        if isRod(tool) then
            reloadRodAnimations(tool)
            local skin = tool:FindFirstChild("AppliedSkin")
            if skin and skin:IsA("StringValue") then
                skin:GetPropertyChangedSignal("Value"):Connect(function()
                    lastAnimRod, lastAnimSkin = nil, nil
                    task.defer(function() reloadRodAnimations(tool) end)
                end)
            end
        end
    end
end

LP.CharacterAdded:Connect(function(character)
    lastAnimRod, lastAnimSkin = nil, nil
    character.ChildAdded:Connect(function(tool)
        task.wait(0.15)
        if tool:IsA("Tool") and isRod(tool) then
            reloadRodAnimations(tool)
            local skin = tool:FindFirstChild("AppliedSkin")
            if skin and skin:IsA("StringValue") then
                skin:GetPropertyChangedSignal("Value"):Connect(function()
                    lastAnimRod, lastAnimSkin = nil, nil
                    task.defer(function() reloadRodAnimations(tool) end)
                end)
            end
        end
    end)
end)
local visual
local function tipAttachment(rod)
    local part = rod:FindFirstChild("Part")
    if not part then return nil end
    for _, d in ipairs(rod:GetDescendants()) do
        if d:IsA("Attachment") and d.Name:lower() == "tip" then return d end
    end
    local best, by = nil, -math.huge
    for _, d in ipairs(rod:GetDescendants()) do
        if d:IsA("Attachment") and d.Parent:IsA("BasePart") and d.Position.Y > by then best, by = d, d.Position.Y end
    end
    if best then return best end
    local a = Instance.new("Attachment")
    a.Name = "LineTip"; a.Parent = part
    return a
end
local function clearVisual(rod)
    if visual and visual.sinker then pcall(function() visual.sinker:Destroy() end) end
    pcall(function()
        local p = rod and rod:FindFirstChild("Part")
        local l = p and p:FindFirstChild("Line")
        if l then l:Destroy() end
    end)
    visual = nil
end
local function castVisual(rod, start, hook, flight)
    if not (CFG.anim and CastMod) then return end
    pcall(function()
        clearVisual(rod)
        local sinker = CastMod:CreateHook(start, rod.Name, rod)
        if not sinker then return end
        sinker.Anchored = true
        sinker.CanCollide = false
        sinker.CFrame = CFrame.new(start)
        local a1 = Instance.new("Attachment")
        a1.Parent = sinker
        local a0 = tipAttachment(rod)
        if a0 then CastMod:CreateBeam(rod.Part, a0, a1, rod.Name, rod) end
        visual = { sinker = sinker }
        -- busur sederhana: naik di tengah lalu turun ke titik air
        local t0 = os.clock()
        local arc = math.clamp((hook - start).Magnitude * 0.12, 1, 4)
        task.spawn(function()
            while sinker.Parent and os.clock() - t0 < flight do
                local a = (os.clock() - t0) / flight
                local p = start:Lerp(hook, a) + Vector3.new(0, math.sin(a * math.pi) * arc, 0)
                sinker.CFrame = CFrame.new(p)
                task.wait()
            end
            if sinker.Parent then sinker.CFrame = CFrame.new(hook) end
        end)
    end)
end

-- ===== satu tangkapan =====
local consecutiveBad = 0
local function once(id)
    local rod = ensureRod()
    if not rod then stats.status = "tidak ada rod"; wait(id, 1.5); return end
    reloadRodAnimations(rod)
    local hook = findHook()
    if not hook then stats.status = "air tidak ketemu (berdiri dekat air / pakai Set hook)"; wait(id, 1.5); return end

    local part = rod:FindFirstChild("Part")
    local h = hrp()
    local start = (part and h) and (part.Position + h.CFrame.LookVector * 1.5) or hook
    local flight = 0.35

    -- 1. lempar
    stats.status = "melempar"
    if CFG.replicate then pcall(R.Hammer.FireServer, R.Hammer, false) end
    anim("Play", "WaitingAnimation", 0.1)
    if not wait(id, 0.12) then return end
    anim("Play", "CastingAnimation", 0.1)
    if CFG.replicate and part and h and CastMod then
        pcall(function()
            local ok, vel = pcall(CastMod.CalculateVelocity, CastMod, start, hook, 45)
            if ok and vel then R.Cast:FireServer(start, vel, rod.Name, math.random(90, 100)) end
        end)
    end
    castVisual(rod, start, hook, flight)
    if not wait(id, flight) then clearVisual(rod); return end

    -- 2. tunggu di air
    if CFG.replicate then pcall(R.Hammer.FireServer, R.Hammer, true) end
    anim("Play", "WaitingAnimation", 0.2)
    stats.status = "menunggu " .. string.format("%.2f", stats.delay) .. "s"
    if not wait(id, math.max(0, stats.delay - flight - 0.12)) then clearVisual(rod); return end

    -- 3. tarik
    anim("PlaySequence", "ReelStart", "PullingAnimation", 0.1)

    stats.status = "ResolveCatch"
    local ok, res = pcall(R.Resolve.InvokeServer, R.Resolve, rod.Name, 1, hook)
    if not (ok and type(res) == "table") then
        stats.fail = stats.fail + 1
        stats.status = "ResolveCatch gagal"
        clearVisual(rod)
        hookCache = nil
        wait(id, 0.5)
        return
    end
    -- Jangan menolak hasil Core di client. Biarkan alur hasil game menentukan
    -- reward/jenis tangkapan berdasarkan hookPosition yang dipakai.
    pcall(R.Giver.FireServer, R.Giver, {
        name = res.name, weight = res.weight, rarity = res.rarity, hookPosition = hook,
    })
    stats.sent = stats.sent + 1
    sinceSell = sinceSell + 1
    rarity[res.rarity or "?"] = (rarity[res.rarity or "?"] or 0) + 1
    stats.status = string.format("%s (%s) %.1f kg", tostring(res.name), tostring(res.rarity), tonumber(res.weight) or 0)
    anim("TransitionTo", "FinishAnimation", 0.3)
    wait(id, 0.35)
    clearVisual(rod)
    pcall(R.Cleanup.FireServer, R.Cleanup)
    pcall(R.Hammer.FireServer, R.Hammer, false)
    anim("TransitionTo", "EquippedAnimation", 0.3)
end

-- ===== jual =====
local selling = false
local function sellNow(notify)
    if selling then return end
    if not SellAllRF then if notify then N("Sell", "remote Inventory_SellAll tidak ada", "#DC3232") end; return end
    selling = true
    task.spawn(function()
        local ok, a, b = pcall(SellAllRF.InvokeServer, SellAllRF)
        selling = false
        if ok then
            sinceSell = 0; stats.sold = stats.sold + 1
            if notify then N("Sell", "dikirim: " .. tostring(a) .. (b ~= nil and (" / " .. tostring(b)) or ""), "#50C864") end
        elseif notify then
            N("Sell gagal", tostring(a), "#DC3232", 5)
        end
    end)
end

-- ===== monitor server menerima atau tidak =====
local function monitor(id)
    local lastSent, lastCred = 0, 0
    local bad = 0
    while alive(id) do
        task.wait(1)
        if stats.sent - lastSent >= 6 then
            local dSent, dCred = stats.sent - lastSent, stats.credited - lastCred
            lastSent, lastCred = stats.sent, stats.credited
            if lastTotal ~= nil and CFG.adaptive then
                if dCred <= 0 then
                    bad = bad + 1
                    stats.delay = math.min(stats.delay * 1.5 + 0.2, 4)
                    N("Server belum menghitung ikan", string.format("delay dinaikkan ke %.2fs (%d/%d)", stats.delay, dCred, dSent), "#E6A23C", 4)
                    if bad >= 4 then
                        N("Server belum menerima tangkapan", "coba pindah ke titik air valid atau naikkan delay", "#DC3232", 8)
                        stats.status = "ditolak server"
                    end
                else
                    bad = 0
                end
            end
        end
    end
end

local function worker(id, k)
    task.wait(k * 0.15)
    while alive(id) do
        local ok, err = pcall(once, id)
        if not ok then stats.status = "error: " .. tostring(err):sub(1, 70); task.wait(1) end
        if k == 1 and SELL.enabled and sinceSell >= SELL.every then sellNow(false) end
        wait(id, CFG.gap)
        task.wait()
    end
end

local function start()
    run = run + 1; running = true
    stats.delay = CFG.delay
    local id = run
    for k = 1, math.clamp(math.floor(CFG.threads), 1, 5) do task.spawn(worker, id, k) end
    task.spawn(monitor, id)
end
local function stop()
    run = run + 1; running = false; stats.status = "idle"
    task.delay(0.2, function()
        clearVisual(rodTool())
        anim("TransitionTo", "EquippedAnimation", 0.3)
    end)
end

-- ===== UI =====
local HomePage   = W:AddPage({ Name = "Home", Icon = "house" })
local Main       = W:AddPage({ Name = "Main", Icon = "fish" })
local PlayerPage = W:AddPage({ Name = "Player", Icon = "user" })

local inputs = {}
local function numInput(card, title, key, ph, tbl, lo, hi, after, msAbove)
    local function set(v)
        local n = tonumber((tostring(v):gsub(",", ".")))
        if n then
            if msAbove and n > msAbove then n = n / 1000 end   -- kalau kotak tidak terima titik, "300" dibaca 300 ms
            tbl[key] = math.clamp(n, lo, hi)
            if after then after() end
        end
    end
    inputs[key] = card:Input({ Title = title, Value = tostring(tbl[key]), Placeholder = ph, ButtonText = "Set", id = "mn_" .. key,
        Callback = set, OnButton = set })
end

local cFish = Main:AddCard({ Title = "Fast Fishing", Icon = "fish", Column = 1 })
cFish:Toggle({ Title = "Auto Fish (Instant)", Desc = "Pegang rod, berdiri dekat air. Tanpa tunggu 3-6 dtk dan tanpa minigame.", id = "mn_auto",
    Callback = function(v)
        if v then start() else stop() end
        N("Auto Fish", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end })
cFish:Dropdown({ Title = "Mode", List = { "Instant (2 / 1)", "Ultra Fast (1 / 1)" }, Placeholder = "pilih mode",
    Callback = function(v)
        if type(v) == "table" then v = v[1] end
        local p = PRESETS[v]
        if p then
            CFG.delay, CFG.gap = p.delay, p.gap; stats.delay = p.delay
            for key, val in pairs({ delay = p.delay, gap = p.gap }) do   -- tampilkan juga di kotak input
                local box = inputs[key]
                if box then
                    for _, m in ipairs({ "SetValue", "Set", "SetText" }) do
                        if pcall(function() box[m](box, tostring(val)) end) then break end
                    end
                end
            end
            N("Mode", tostring(v) .. "  ·  delay " .. p.delay .. "s, jeda " .. p.gap .. "s", "#6495ED", 3)
        end
    end })
numInput(cFish, "Delay sebelum ambil ikan (dtk)", "delay", "2", CFG, 0, 6, function() stats.delay = CFG.delay end, 6)
numInput(cFish, "Jeda antar tangkapan (dtk)", "gap", "1", CFG, 0, 5, nil, 5)
numInput(cFish, "Worker paralel (1-5)", "threads", "1", CFG, 1, 5)
cFish:Toggle({ Title = "Kirim animasi lempar ke server", Desc = "CastReplication + HammerStandPhase seperti game asli", id = "mn_repl", Default = true,
    Callback = function(v) CFG.replicate = v end })
cFish:Toggle({ Title = "Animasi mancing", Desc = "Lempar, kail, tali, tarik pakai animasi game sendiri", id = "mn_anim", Default = true,
    Callback = function(v) CFG.anim = v end })
cFish:Toggle({ Title = "Delay otomatis naik", Desc = "Kalau server tidak menghitung ikan, delay dinaikkan sendiri", id = "mn_adapt", Default = true,
    Callback = function(v) CFG.adaptive = v end })

local cHook = Main:AddCard({ Title = "Titik Air", Icon = "waves", Column = 1 })
cHook:Button({ Title = "Set hook ke arah crosshair", Text = "Set", Callback = function()
    local ray = Cam:ViewportPointToRay(Cam.ViewportSize.X / 2, Cam.ViewportSize.Y / 2)
    local rp = RaycastParams.new()
    rp.FilterDescendantsInstances = { char() }
    rp.FilterType = Enum.RaycastFilterType.Exclude
    rp.IgnoreWater = false
    local hit = workspace:Raycast(ray.Origin, ray.Direction * 300, rp)
    if not hit then N("Hook", "tidak kena apa-apa", "#DC3232"); return end
    local y = surfaceY(hit.Position.X, hit.Position.Z)
    if not y then N("Hook", "titik itu bukan air", "#DC3232"); return end
    manualHook = Vector3.new(hit.Position.X, y + 0.15, hit.Position.Z)
    N("Hook", "titik air disimpan", "#50C864")
end })
cHook:Button({ Title = "Hook otomatis (cari air terdekat)", Text = "Reset", Callback = function()
    manualHook, hookCache = nil, nil
    N("Hook", "pakai pencarian otomatis", "#6495ED")
end })

local cSell = Main:AddCard({ Title = "Auto Sell", Icon = "coins", Column = 2 })
cSell:Toggle({ Title = "Auto Sell", Desc = "Inventory_SellAll tiap N ikan", id = "mn_sell",
    Callback = function(v) SELL.enabled = v; N("Auto Sell", v and "ON" or "OFF", v and "#50C864" or "#DC3232") end })
numInput(cSell, "Jual tiap N ikan", "every", "100", SELL, 5, 140)
cSell:Button({ Title = "Jual semua sekarang", Text = "Sell", Callback = function() sellNow(true) end })

local cStat = Main:AddCard({ Title = "Status", Icon = "activity", Column = 2 })
local stLbl = cStat:Label({ Text = "-", Size = 11, Color = "Text" })
task.spawn(function()
    while W.Alive do
        task.wait(0.3)
        pcall(function()
            local order = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythical", "Secret", "Forgotten" }
            local parts = {}
            for _, r in ipairs(order) do if rarity[r] then parts[#parts + 1] = r:sub(1, 3) .. " " .. rarity[r] end end
            stLbl:SetText("Status: " .. stats.status ..
                "\nDikirim: " .. stats.sent .. "   Dihitung server: " .. stats.credited .. "   Gagal: " .. stats.fail ..
                "\nDelay aktif: " .. string.format("%.2f", stats.delay) .. "s   Jual: " .. stats.sold .. "x" ..
                "\n" .. table.concat(parts, "  "))
        end)
    end
end)
W:OnUnload(function()
    run = run + 1
    lastAnimRod, lastAnimSkin = nil, nil
end)

for _, step in ipairs({
    function() W:BuildPlayer(PlayerPage) end,
    function() W:BuildHome({ Game = "Mount Nongs", Version = "v1.0" }, HomePage) end,
}) do
    local ok, err = pcall(step)
    if not ok then warn("[Sevoice] UI error: " .. tostring(err)); N("UI error", tostring(err), "#DC3232", 10) end
end

W:SelectPage("Main")
W:Ready()
W:OnBooted(function() N("Sevoice", "Mount Nongs loaded  ·  RCtrl to toggle", "#50C864", 4) end)
