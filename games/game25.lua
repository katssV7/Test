-- Sevoice | Mount Nongs - Instant / Ultra Fast Fishing
-- Alur asli game (dari dump), semuanya di client:
--   lempar -> tunggu 3-6 dtk -> ResolveCatch(rod, power, hookPos) -> minigame tap -> FishGiver({name, weight, rarity, hookPosition})
-- Script ini melewati tunggu 3-6 dtk dan minigame, tapi lemparnya sama dengan game: charge, cast, kail benar-benar
-- mendarat di air (posisi itulah yang dikirim ke server), animasi/suara/VFX ikut skin rod, zona core lewat CoreSystem.
--   Instant    : tunggu singkat (default 0.8 dtk) lalu tangkap
--   Ultra Fast : tanpa tunggu, jeda antar tangkapan minimal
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
    anim     = true,   -- animasi, suara, VFX, kail dan tali sesuai skin rod (pakai modul game sendiri)
    notify   = true,   -- tampilkan notifikasi ikan (GUIManager game)
    core     = true,   -- boleh memancing di zona core (Tempatmancingcore) lewat CoreSystem
    coreTimeout = 25,  -- batas tunggu satu putaran core (detik)
    charge   = 0.25,   -- lama animasi charge sebelum lempar (detik)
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
local function surfaceY(x, z, ignore)
    if not CastMod then return nil end
    local ok, y = pcall(CastMod.GetWaterSurfaceY, CastMod, x, z, ignore)
    return ok and y or nil
end

local manualHook = nil

-- ===== animasi, suara, VFX (modul game sendiri, ikut skin rod) =====
local SoundMod
pcall(function() SoundMod = require(Fishing:WaitForChild("FishingModules"):WaitForChild("SoundManager")) end)
local R_Indicator = Fishing:FindFirstChild("ShowFishIndicator")
local Debris = game:GetService("Debris")
local GUIMod, FishCfg, ForgeVFX
pcall(function() GUIMod = require(Fishing:WaitForChild("FishingModules"):WaitForChild("GUIManager")) end)
pcall(function() FishCfg = require(Fishing:WaitForChild("FishingConfig")) end)
pcall(function()
    local f = Fishing:WaitForChild("FishingModules"):FindFirstChild("ForgeVFX")
    if f then ForgeVFX = require(f); ForgeVFX.init() end
end)
local AssetsF = Fishing:FindFirstChild("Assets")
local WaterFx = AssetsF and AssetsF:FindFirstChild("WaterEffects")
local SoundAssets = AssetsF and AssetsF:FindFirstChild("Sound")
local FishAssets = AssetsF and AssetsF:FindFirstChild("Fish")

local function anim(method, ...)
    if CFG.anim and Anim and Anim[method] then pcall(Anim[method], Anim, ...) end
end
local function sound(name, vol, rod)
    if CFG.anim and SoundMod and SoundMod.Play then pcall(SoundMod.Play, SoundMod, name, vol, rod) end
end
local function skinOf(rod)
    local v = rod and rod:FindFirstChild("AppliedSkin")
    return (v and v:IsA("StringValue")) and v.Value or ""
end
-- game memuat ulang animasi tiap rod/skin di-equip; kalau skin berubah setelah equip, muat ulang
local lastRod, lastSkin
local function syncAnimations(rod)
    local sk = skinOf(rod)
    if rod ~= lastRod or sk ~= lastSkin then
        lastRod, lastSkin = rod, sk
        local hum = char() and char():FindFirstChildOfClass("Humanoid")
        if Anim and Anim.Reload and hum then pcall(Anim.Reload, Anim, hum, rod); task.wait(0.15) end
    end
end
-- ===== efek air di kail (khusus skin), tiruan playWaterEffect milik game =====
local function waterTemplate(rod)
    if not WaterFx then return nil end
    local sk
    if CastMod and CastMod.GetAppliedSkinName then
        local ok, v = pcall(CastMod.GetAppliedSkinName, CastMod, rod)
        sk = ok and v or nil
    end
    if sk and sk ~= "" then
        local names = { sk, (sk:gsub("%s*[Ss]kin$", "")) }
        local cfg = FishCfg and FishCfg.RodSkins and FishCfg.RodSkins[sk]
        if cfg and cfg.customWaterSplash then table.insert(names, cfg.customWaterSplash) end
        for _, n in ipairs(names) do
            if n ~= "" then
                local t = WaterFx:FindFirstChild(n)
                if t then return t end
            end
        end
    end
    return rod and WaterFx:FindFirstChild(rod.Name) or nil
end
local function emitFallback(root)
    for _, e in ipairs(root:GetDescendants()) do
        if e:IsA("ParticleEmitter") then
            local cnt, dly, dur = e:GetAttribute("EmitCount"), e:GetAttribute("EmitDelay") or 0, e:GetAttribute("EmitDuration")
            if cnt then
                task.delay(dly, function() if e.Parent then e:Emit(cnt) end end)
            elseif dur then
                task.delay(dly, function()
                    if not e.Parent then return end
                    e.Enabled = true
                    task.delay(dur, function() if e.Parent then e.Enabled = false end end)
                end)
            end
        end
    end
end
local function playWaterEffect(pos, rod)
    if not CFG.anim then return nil end
    if SoundMod and SoundMod.PlaySplash then pcall(SoundMod.PlaySplash, SoundMod, rod, pos) end
    local tpl = waterTemplate(rod)
    if not tpl then
        local sp = Fishing:FindFirstChild("Splash")
        if not sp then return nil end
        local c = sp:Clone()
        local cv = c:FindFirstChild("Caster"); if cv then cv.Value = LP.Name end
        c.Parent = workspace; c.Position = pos
        return c
    end
    if LP:GetAttribute("HideRodEffect") then return nil end
    local fx = tpl:Clone()
    if fx:IsA("BasePart") then
        fx.Anchored = true; fx.CanCollide = false; fx.Position = pos
    else
        for _, d in ipairs(fx:GetDescendants()) do
            if d:IsA("BasePart") then d.Anchored = true; d.CanCollide = false; d.CanTouch = false; d.CanQuery = false end
        end
        if fx:IsA("Model") then fx:PivotTo(fx:GetPivot().Rotation + pos) end
    end
    fx.Parent = workspace
    -- efek khusus "Divine Judgement"
    if fx:IsA("Model") and fx:FindFirstChild("Sword") and fx:FindFirstChild("Placement") then
        local okm, fn = pcall(function()
            return require(Fishing:WaitForChild("FishingModules"):WaitForChild("Divine Judgement", 5))
        end)
        if okm and typeof(fn) == "function" then
            task.spawn(function() if not pcall(fn, fx) and fx.Parent then fx:Destroy() end end)
            Debris:AddItem(fx, 15)
        else
            emitFallback(fx); Debris:AddItem(fx, 4)
        end
        return fx
    end
    local sfx = tpl:GetAttribute("SFX")
    if sfx and sfx ~= "" then
        local id
        local sa = SoundAssets and SoundAssets:FindFirstChild(sfx)
        if sa and sa:IsA("Sound") then id = sa.SoundId
        else
            local cs = rod and rod:FindFirstChild("CustomSounds")
            local so = cs and cs:FindFirstChild(sfx)
            if so and so:IsA("Sound") then id = so.SoundId end
        end
        if not id and (tostring(sfx):match("^%d+$") or tostring(sfx):find("rbxassetid")) then
            id = tostring(sfx):find("rbxassetid") and sfx or ("rbxassetid://" .. sfx)
        end
        if id then
            local snd = Instance.new("Sound"); snd.SoundId = id; snd.Volume = 0.6; snd.Parent = fx; snd:Play()
        end
    end
    local used = false
    if ForgeVFX and ForgeVFX.emit then
        local ok, pr = pcall(ForgeVFX.emit, fx)
        if ok and pr and pr.Finished then
            local function cl() if fx.Parent then fx:Destroy() end end
            pr.Finished:andThen(cl):catch(cl)
            used = true
        end
    end
    if not used then emitFallback(fx) end
    Debris:AddItem(fx, tpl:GetAttribute("Duration") or (used and 15 or 2.5))
    return fx
end
-- percikan saat ikan menggigit (sama seperti game)
local function biteSplash(pos)
    local sp = Fishing:FindFirstChild("Splash")
    if not sp then return end
    for _ = 1, 3 do
        local c = sp:Clone()
        local cv = c:FindFirstChild("Caster"); if cv then cv.Value = LP.Name end
        c.Parent = workspace; c.Position = pos
        Debris:AddItem(c, 1)
        task.wait(0.1)
    end
end

-- ===== notifikasi ikan (GUIManager milik game) =====
local discovered
local function isNewSpecies(name)
    if type(name) ~= "string" or name == "" then return false end
    if discovered == nil then
        local ev = Fishing:FindFirstChild("FishIndexEvents")
        local rf = ev and ev:FindFirstChild("GetDiscoveredFish")
        if rf then
            local ok, list = pcall(rf.InvokeServer, rf)
            if ok and type(list) == "table" then
                discovered = {}
                for _, n in ipairs(list) do discovered[n] = true end
            end
        end
    end
    if not discovered then return false end
    local new = not discovered[name]
    discovered[name] = true
    return new
end
local function fishIcon(name)
    if name == "Withering Core" then return "rbxassetid://116659997697473" end
    if not FishAssets then return "" end
    for _, d in ipairs(FishAssets:GetDescendants()) do
        if d:IsA("Tool") and d.Name == name then
            local ok, t = pcall(function() return d.TextureId end)
            if ok and t and t ~= "" then
                t = tostring(t)
                if t:sub(1, 13) ~= "rbxassetid://" then t = "rbxassetid://" .. t end
                return t
            end
            return ""
        end
    end
    return ""
end
local function showCatch(res)
    if not (CFG.notify and GUIMod and GUIMod.ShowFishNotification) then return end
    task.spawn(function()
        local isNew = (res.name ~= "Withering Core") and isNewSpecies(res.name) or false
        local shown = res.name == "Withering Core" and "Secret" or res.rarity
        local color = FishCfg and FishCfg.GetRarityColor and FishCfg.GetRarityColor(res.rarity)
        pcall(GUIMod.ShowFishNotification, GUIMod, res.name, res.weight, shown, fishIcon(res.name), color, 4, res.mutation, isNew)
    end)
end

local function castVFX(rod)
    pcall(function()
        local at = rod:FindFirstChild("CastingEmitVFX", true)
        if at and at:IsA("Attachment") then
            for _, e in ipairs(at:GetChildren()) do
                if e:IsA("ParticleEmitter") then e:Emit(e.Name == "CastFlash" and 4 or 24) end
            end
        end
    end)
end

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

-- hook asli game (CreateHook/CreateBeam sudah ikut skin), dibersihkan persis seperti game
local current = nil   -- { sinker = Part, rod = Tool }
local function clearVisual(rod)
    local c = current
    current = nil
    if c and c.sinker then pcall(function() c.sinker:Destroy() end) end
    if c and c.splash then pcall(function() c.splash:Destroy() end) end
    rod = rod or (c and c.rod)
    pcall(function()
        local p = rod and rod:FindFirstChild("Part")
        local l = p and p:FindFirstChild("Line")
        if l then l:Destroy() end
    end)
end
local function cleanupCast()
    pcall(R.Cleanup.FireServer, R.Cleanup)
    pcall(R.Hammer.FireServer, R.Hammer, false)
    local c = char()
    if c then c:SetAttribute("FishingWaitActive", false) end
end

-- ===== remote core zone (CoreSystem) =====
local CoreFish, CoreMini
local function coreRemotes()
    if CoreFish then return true end
    local cs = RS:FindFirstChild("CoreSystem")
    local rem = cs and cs:FindFirstChild("Remotes")
    CoreFish = rem and rem:FindFirstChild("CoreFishingRemote")
    CoreMini = rem and rem:FindFirstChild("CoreMinigameRemote")
    return CoreFish ~= nil
end

-- ===== satu tangkapan =====
local consecutiveBad, waterFail = 0, 0
local function once(id)
    local rod = ensureRod()
    if not rod then stats.status = "tidak ada rod"; wait(id, 1.5); return end
    local part, h, hum = rod:FindFirstChild("Part"), hrp(), char() and char():FindFirstChildOfClass("Humanoid")
    if not (part and h and CastMod) then stats.status = "modul cast tidak siap"; wait(id, 1.5); return end
    syncAnimations(rod)

    -- 1. charge + lempar (urutan sama dengan performCast game)
    stats.status = "melempar"
    local c = char()
    if c then c:SetAttribute("FishingWaitActive", false) end
    if CFG.replicate then pcall(R.Hammer.FireServer, R.Hammer, false) end
    if CFG.anim and Anim then
        local okc, seq = pcall(Anim.StartCharge, Anim)        -- animasi charge khusus skin
        if not (okc and seq) then anim("Play", "WaitingAnimation", 0.1) end
        if not (rod.Name == "Whitering Rod" and skinOf(rod) == "") then sound("Cast", 0.5, rod) end
    end
    if not wait(id, CFG.charge) then return end

    local power = math.random(90, 100)
    anim("Play", "CastingAnimation", 0.1)
    castVFX(rod)
    local look = h.CFrame.LookVector
    local start = part.Position + look * 1.5
    local dist = math.clamp(power / 100 * 24, 12, 24)
    local flat = Vector3.new(look.X, 0, look.Z)
    if flat.Magnitude > 0.0001 then
        dist = math.max(dist - math.max((start - h.Position):Dot(flat.Unit), 0), 4)
    end
    local target
    if manualHook then
        target = manualHook
    else
        local okA, t = pcall(CastMod.GetAimTargetPosition, CastMod, start, look, dist, { c, rod })
        target = okA and t or (start + look * dist)
    end
    local okV, vel = pcall(CastMod.CalculateVelocity, CastMod, start, target, 45)
    if not (okV and vel) then stats.status = "velocity gagal"; wait(id, 0.5); return end

    pcall(R.Cast.FireServer, R.Cast, start, vel, rod.Name, power)
    local okH, sinker = pcall(CastMod.CreateHook, CastMod, start, rod.Name, rod)
    if not (okH and sinker) then stats.status = "CreateHook gagal"; cleanupCast(); wait(id, 0.5); return end
    sinker.AssemblyLinearVelocity = vel
    current = { sinker = sinker, rod = rod }
    pcall(function()
        local a0 = tipAttachment(rod)
        local a1 = Instance.new("Attachment"); a1.Parent = sinker
        if a0 then CastMod:CreateBeam(part, a0, a1, rod.Name, rod) end
    end)

    -- 2. tunggu kail mendarat: fisika asli, deteksi sama seperti game (Touched / jatuh ke air / 6 dtk)
    local landed, t0 = false, os.clock()
    local touch = sinker.Touched:Connect(function(hit)
        if landed then return end
        if hit:IsDescendantOf(rod) or hit:IsDescendantOf(c) then return end
        if hit ~= workspace.Terrain and not hit.CanCollide then return end
        landed = true
    end)
    while not landed do
        if not alive(id) or not sinker.Parent then touch:Disconnect(); clearVisual(rod); return end
        if sinker.AssemblyLinearVelocity.Y < 0 and CastMod:IsPositionInWater(sinker.Position, sinker) then
            landed = true
        elseif os.clock() - t0 > 6 then
            landed = true
        end
        task.wait()
    end
    touch:Disconnect()
    sinker.AssemblyLinearVelocity = Vector3.zero
    sinker.Anchored = true

    local inWater = CastMod:IsPositionInWater(sinker.Position, sinker)
    if not inWater then
        local near = CastMod:FindNearbyWaterPosition(sinker.Position, sinker.Position - h.Position, 8, sinker)
        if near then sinker.Position = near; inWater = true end
    end
    if not inWater then
        waterFail = waterFail + 1
        stats.status = "kail tidak kena air (hadap ke air). gagal " .. waterFail .. "x"
        clearVisual(rod); cleanupCast()
        anim("Play", "EquippedAnimation", 0.2)
        wait(id, math.min(2, 0.5 + waterFail * 0.3))
        return
    end
    waterFail = 0
    local sy = surfaceY(sinker.Position.X, sinker.Position.Z, sinker)
    if sy then sinker.Position = Vector3.new(sinker.Position.X, sy + 0.15, sinker.Position.Z) end
    local hook = sinker.Position            -- = savedHookPosition milik game
    if CFG.anim then
        if CastMod.GetAppliedSkinName and select(2, pcall(CastMod.GetAppliedSkinName, CastMod, rod)) == "Ethereal Sword" then
            pcall(function()
                local pe = Instance.new("ParticleEmitter")
                pe.Texture = "rbxasset://textures/particles/sparkles_main.dds"
                pe.Enabled = false; pe.LightEmission = 1; pe.LightInfluence = 0
                pe.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(155, 218, 255))
                pe.Size = NumberSequence.new(0.65, 0); pe.Transparency = NumberSequence.new(0, 1)
                pe.Lifetime = NumberRange.new(0.18, 0.38); pe.Speed = NumberRange.new(2, 5)
                pe.SpreadAngle = Vector2.new(75, 75); pe.Parent = sinker
                pe:Emit(14); Debris:AddItem(pe, 0.5)
            end)
        end
        local okw, fx = pcall(playWaterEffect, hook, rod)
        if okw and current then current.splash = fx end
    end

    if c then c:SetAttribute("FishingWaitActive", true) end
    if CFG.replicate then pcall(R.Hammer.FireServer, R.Hammer, true) end
    anim("Play", "WaitingAnimation", 0.2)

    -- 3a. zona core: alur terpisah lewat CoreSystem (sama seperti game)
    if inCore(hook) then
        if not (CFG.core and coreRemotes()) then
            stats.status = "kena zona core (nyalakan 'Core zone' atau hadap ke air biasa)"
            clearVisual(rod); cleanupCast()
            anim("Play", "EquippedAnimation", 0.2)
            wait(id, 1.5)
            return
        end
        stats.status = "core zone: menunggu server"
        local done, okFinish, lastEvt = false, false, ""
        local conn
        if CoreMini then
            conn = CoreMini.OnClientEvent:Connect(function(kind, a2, a3, a4)
                lastEvt = tostring(kind)
                if kind == "BeginMinigame" then
                    stats.status = "core zone: minigame"
                    anim("PlaySequence", "ReelStart", "PullingAnimation", 0.1)
                elseif kind == "Finished" or kind == "Hide" then
                    okFinish = (kind == "Finished" and a3) and true or false
                    done = true
                end
            end)
        end
        pcall(CoreFish.FireServer, CoreFish, "Start", { SpotPosition = hook })
        local tc = os.clock()
        while not done and os.clock() - tc < CFG.coreTimeout do
            if not alive(id) then break end
            task.wait(0.1)
        end
        if conn then conn:Disconnect() end
        if done then
            stats.sent = stats.sent + 1
            stats.status = okFinish and "core zone: dapat" or "core zone: selesai"
            anim("TransitionTo", okFinish and "FinishAnimation" or "EquippedAnimation", 0.3)
        else
            stats.fail = stats.fail + 1
            stats.status = "core zone: timeout (event terakhir: " .. (lastEvt ~= "" and lastEvt or "tidak ada") .. ")"
        end
        wait(id, 0.3)
        clearVisual(rod); cleanupCast()
        anim("TransitionTo", "EquippedAnimation", 0.3)
        return
    end

    -- 3b. spot biasa: tunggu singkat lalu ambil
    stats.status = "menunggu " .. string.format("%.2f", stats.delay) .. "s"
    if not wait(id, stats.delay) then clearVisual(rod); cleanupCast(); return end

    if CFG.anim then biteSplash(hook) end
    anim("PlaySequence", "ReelStart", "PullingAnimation", 0.1)
    sound("Reeling", 0.4, rod)
    stats.status = "ResolveCatch"
    local ok, res = pcall(R.Resolve.InvokeServer, R.Resolve, rod.Name, 1, hook)
    if not (ok and type(res) == "table") then
        stats.fail = stats.fail + 1
        stats.status = "ResolveCatch gagal"
        clearVisual(rod); cleanupCast()
        anim("Play", "EquippedAnimation", 0.2)
        wait(id, 0.5)
        return
    end
    if res.isCoreZone then
        stats.status = "server: titik ini zona core"
        clearVisual(rod); cleanupCast()
        anim("Play", "EquippedAnimation", 0.2)
        wait(id, 1)
        return
    end
    if R_Indicator then pcall(R_Indicator.FireServer, R_Indicator, res.rarity) end
    pcall(R.Giver.FireServer, R.Giver, {
        name = res.name, weight = res.weight, rarity = res.rarity, hookPosition = hook,
    })
    stats.sent = stats.sent + 1
    sinceSell = sinceSell + 1
    rarity[res.rarity or "?"] = (rarity[res.rarity or "?"] or 0) + 1
    stats.status = string.format("%s (%s) %.1f kg", tostring(res.name), tostring(res.rarity), tonumber(res.weight) or 0)
    if res.rarity ~= "Secret" and res.rarity ~= "Mythical" and res.rarity ~= "Forgotten" then
        sound("Success", 0.6, rod)
    end
    showCatch(res)
    anim("TransitionTo", "FinishAnimation", 0.3)
    clearVisual(rod)
    cleanupCast()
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
end
local function stop()
    run = run + 1; running = false; stats.status = "idle"
    task.delay(0.2, function()
        clearVisual(rodTool())
        cleanupCast()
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
cFish:Toggle({ Title = "Auto Fish (Instant)", Desc = "Pegang rod, berdiri menghadap air. Kail mendarat sungguhan, tanpa tunggu 3-6 dtk dan tanpa minigame.", id = "mn_auto",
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
cFish:Toggle({ Title = "Animasi mancing", Desc = "Animasi, suara, VFX, kail & tali ikut skin rod (sama seperti game)", id = "mn_anim", Default = true,
    Callback = function(v) CFG.anim = v end })
cFish:Toggle({ Title = "Notifikasi ikan", Desc = "Munculkan popup ikan yang didapat seperti game asli", id = "mn_notify", Default = true,
    Callback = function(v) CFG.notify = v end })
cFish:Toggle({ Title = "Core zone", Desc = "Kalau kail mendarat di Tempatmancingcore, jalankan alur core milik game", id = "mn_core", Default = true,
    Callback = function(v) CFG.core = v end })

local cHook = Main:AddCard({ Title = "Titik Air", Icon = "waves", Column = 1 })
cHook:Button({ Title = "Bidik ke arah crosshair", Text = "Set", Callback = function()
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
cHook:Button({ Title = "Bidik otomatis (lurus ke depan seperti game)", Text = "Reset", Callback = function()
    manualHook = nil
    N("Hook", "bidik otomatis ke arah karakter", "#6495ED")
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
W:OnUnload(function() run = run + 1 end)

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
