-- Sevoice | Mount Nongs - Fishing + Auto Summit (19 CP + SUMMIT + BACK BC) + Custom Name / Fake Avatar / Player Teleport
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
    replicate = true,  -- selalu aktif: CastReplication/HammerStandPhase seperti game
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
    local okA, target = pcall(CastMod.GetAimTargetPosition, CastMod, start, look, dist, { c, rod })
    if not (okA and target) then target = start + look * dist end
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
    sound("Success", 0.6, rod)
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

-- ===== auto summit: CP 1 -> 19 -> SUMMIT -> BACK BC, ulang =====
local Summit = {
    on = false, status = "idle", cp = "-", rounds = 0, lbDead = false,
    tpDelay = 0.1,      -- jeda teleport antar CP (detik)
    backWait = 5,       -- tahan di BACK BC sebelum ulang ke CP 1 (detik)
    stayCP1 = true,     -- avatar terlihat diam di CP 1 (klon lokal)
    checkLB = true,     -- cek leaderstats supaya CP yang kelewat diulang
    antiPause = true,   -- matikan StreamingPauseMode (biar tidak "Game Paused")
    preload = false,    -- minta game stream area tujuan dulu sebelum teleport
}
do
    local MAX_RETRY = 6
    local WPS = {
        { "1",       Vector3.new(27.21, 40.12, -573.10) },
        { "2",       Vector3.new(48.47, 76.12, -1154.26) },
        { "3",       Vector3.new(374.70, 80.12, -1482.37) },
        { "4",       Vector3.new(940.12, 84.12, -1701.04) },
        { "5",       Vector3.new(1323.42, 140.12, -1767.42) },
        { "6",       Vector3.new(1976.77, 188.12, -1781.28) },
        { "7",       Vector3.new(2486.91, 176.12, -1630.21) },
        { "8",       Vector3.new(2953.08, 272.12, -1405.23) },
        { "9",       Vector3.new(3289.42, 272.12, -1239.12) },
        { "10",      Vector3.new(3882.57, 248.07, -1012.63) },
        { "11",      Vector3.new(4513.52, 316.12, -894.60) },
        { "12",      Vector3.new(5155.25, 312.12, -945.16) },
        { "13",      Vector3.new(6088.99, 308.37, -1068.86) },
        { "14",      Vector3.new(6460.28, 324.12, -1155.64) },
        { "15",      Vector3.new(7849.71, 497.14, -2137.17) },
        { "16",      Vector3.new(8440.38, 492.02, -1935.60) },
        { "17",      Vector3.new(8194.28, 608.12, -1433.37) },
        { "18",      Vector3.new(7990.44, 778.72, -701.05) },
        { "19",      Vector3.new(8064.32, 704.12, -84.83) },
        { "SUMMIT",  Vector3.new(8327.48, 816.12, 301.98) },
        { "BACK BC", Vector3.new(8278.81, 816.41, 405.27) },
    }
    Summit.WPS = WPS
    local LAST_CP = #WPS - 1
    local sumRun, startPos, decoy = 0, nil, nil

    local function sumWait(id, t)
        local t0 = os.clock()
        while os.clock() - t0 < t do
            task.wait(math.min(0.05, math.max(t - (os.clock() - t0), 0.005)))
            if sumRun ~= id then return false end
        end
        return sumRun == id
    end

    local function antiPause()
        local ok = pcall(function() workspace.StreamingPauseMode = Enum.StreamingPauseMode.Disabled end)
        if not ok and sethiddenproperty then
            pcall(function() sethiddenproperty(workspace, "StreamingPauseMode", Enum.StreamingPauseMode.Disabled) end)
        end
    end
    Summit.applyAntiPause = antiPause
    pcall(antiPause)

    -- RequestStreamAroundAsync bisa hang, jadi ditunggu paling lama 0.6 detik
    local preloadPending = 0
    local function preload(pos)
        if not Summit.preload or preloadPending >= 3 then return end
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

    local function TP(p)
        local r = hrp()
        if not r then return false end
        r.CFrame = CFrame.new(p)
        r.AssemblyLinearVelocity = Vector3.zero
        r.AssemblyAngularVelocity = Vector3.zero
        return true
    end
    Summit.TP = TP

    local function setRealHidden(hide)
        local c = char()
        if not c then return end
        for _, d in ipairs(c:GetDescendants()) do
            if d:IsA("BasePart") then pcall(function() d.LocalTransparencyModifier = hide and 1 or 0 end) end
        end
    end
    local function makeDecoy()
        pcall(function()
            local c = char()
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
            setRealHidden(true)
            if h then workspace.CurrentCamera.CameraSubject = h end
        end)
    end
    local function dropDecoy()
        pcall(function()
            if decoy then decoy:Destroy(); decoy = nil end
            setRealHidden(false)
            local c = char()
            local h = c and c:FindFirstChildOfClass("Humanoid")
            if h then workspace.CurrentCamera.CameraSubject = h end
        end)
    end

    function Summit.readCP()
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

    local function summitRound(id)
        if not hrp() then Summit.status = "menunggu karakter"; sumWait(id, 1); return end
        local i, retry = 1, 0
        local lbBase = (Summit.checkLB and not Summit.lbDead) and Summit.readCP() or nil
        local lbStrike = 0
        while i <= #WPS do
            if sumRun ~= id then return end
            local wp = WPS[i]
            Summit.cp = wp[1] .. " (" .. i .. "/" .. #WPS .. ")"
            Summit.status = "teleport " .. wp[1]
            if Summit.stayCP1 and decoy then setRealHidden(true) end
            preload(wp[2])
            TP(wp[2])
            if not sumWait(id, Summit.tpDelay) then return end
            local cur = (Summit.checkLB and not Summit.lbDead) and Summit.readCP() or nil
            if cur and cur < i and cur == lbBase then
                -- stat tidak naik padahal sudah teleport: kemungkinan bukan stat CP, jangan bolak-balik
                lbStrike += 1
                if lbStrike >= 2 then Summit.lbDead = true; cur = nil end
            elseif cur and cur ~= lbBase then
                lbStrike = 0
            end
            if cur and i <= LAST_CP and cur < i and retry < MAX_RETRY then
                retry += 1
                i = math.max(1, math.floor(cur) + 1)
                Summit.status = "checkpoint kelewat, ulang dari " .. WPS[i][1]
                if not sumWait(id, 0.2) then return end
            else
                retry = 0
                if i == #WPS and Summit.backWait > 0 then
                    Summit.status = "tahan di BACK BC " .. Summit.backWait .. "s"
                    if not sumWait(id, Summit.backWait) then return end
                end
                i += 1
            end
        end
        Summit.rounds += 1
    end

    function Summit.start()
        if Summit.on then return end
        Summit.on = true
        Summit.lbDead = false
        sumRun += 1
        local id = sumRun
        local r = hrp()
        startPos = r and r.Position
        if Summit.stayCP1 then makeDecoy() end
        task.spawn(function()
            while Summit.on and sumRun == id and W.Alive do
                local ok, err = pcall(summitRound, id)
                if not ok then warn("[summit] " .. tostring(err)) end
                if not sumWait(id, 0.02) then break end
            end
        end)
    end
    function Summit.stop(returnHome)
        local was = Summit.on
        sumRun += 1; Summit.on = false
        Summit.status = "idle"
        dropDecoy()
        if was and returnHome and startPos then
            local p = startPos
            task.delay(0.15, function() TP(p) end)
        end
    end
end

-- ===== custom name (hanya tampil di layarmu) =====
local NameTag = { on = false, name = "Sevoice", level = "MAX", tag = "Sevoice | ID" }
do
    local saved = setmetatable({}, { __mode = "k" })     -- label -> { real, fake }
    local humOrig = setmetatable({}, { __mode = "k" })   -- humanoid -> DisplayName asli
    local gen = 0

    local function replacePlain(s, find, rep)
        if find == "" then return s end
        local out, i = {}, 1
        while true do
            local a, b = s:find(find, i, true)
            if not a then break end
            out[#out + 1] = s:sub(i, a - 1); out[#out + 1] = rep; i = b + 1
        end
        out[#out + 1] = s:sub(i)
        return table.concat(out)
    end
    local function mask(label, real)
        local a, b = LP.Name, LP.DisplayName
        if #b > #a then a, b = b, a end   -- yang panjang diganti dulu
        local s = replacePlain(replacePlain(real, a, "\1"), b, "\1")
        s = replacePlain(s, "\1", NameTag.name)
        local lv = (NameTag.level:gsub("%%", "%%%%"))
        for _, word in ipairs({ "[Ll][Vv][Ll]", "[Ll][Vv]", "[Ll][Ee][Vv][Ee][Ll]" }) do
            s = s:gsub("(" .. word .. "%.?%s*:?%s*)%d[%d,%.]*", "%1" .. lv)
        end
        if label.Name:lower():find("level") and s:match("^%s*%d[%d,%.]*%s*$") then s = NameTag.level end
        return s
    end
    local function apply(o)
        if not (o:IsA("TextLabel") or o:IsA("TextButton")) then return end
        local rec, cur = saved[o], o.Text
        local real = (rec and cur == rec.fake) and rec.real or cur   -- game bisa menulis ulang teksnya
        local fake = mask(o, real)
        if fake ~= real or rec then
            saved[o] = { real = real, fake = fake }
            if cur ~= fake then o.Text = fake end
        end
    end
    local function billboards()
        local list, c = {}, char()
        if not c then return list end
        for _, d in ipairs(c:GetDescendants()) do
            if d:IsA("BillboardGui") and d.Name ~= "SevoiceNameTag" then list[#list + 1] = d end
        end
        local pg = LP:FindFirstChildOfClass("PlayerGui")
        if pg then
            for _, d in ipairs(pg:GetChildren()) do
                if d:IsA("BillboardGui") and d.Adornee and d.Adornee:IsDescendantOf(c) then list[#list + 1] = d end
            end
        end
        return list
    end
    local function ensureTag()
        local c = char()
        local head = c and c:FindFirstChild("Head")
        if not head or head:FindFirstChild("SevoiceNameTag") then return end
        local bb = Instance.new("BillboardGui")
        bb.Name = "SevoiceNameTag"
        bb.Size = UDim2.fromOffset(180, 22)
        bb.StudsOffsetWorldSpace = Vector3.new(0, 3.2, 0)
        bb.MaxDistance = 80
        local t = Instance.new("TextLabel")
        t.Size = UDim2.fromScale(1, 1); t.BackgroundTransparency = 1
        t.Font = Enum.Font.GothamBold; t.TextScaled = true; t.Text = NameTag.tag
        t.TextColor3 = Color3.new(1, 1, 1); t.TextStrokeTransparency = 0.5
        t.Parent = bb
        local g = Instance.new("UIGradient")
        local dark, light = Color3.fromRGB(95, 110, 135), Color3.new(1, 1, 1)
        g.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, dark), ColorSequenceKeypoint.new(0.5, light), ColorSequenceKeypoint.new(1, dark) })
        g.Parent = t
        bb.Parent = head
        task.spawn(function()
            local off = -1
            while bb.Parent and NameTag.on do
                off = off + 0.03
                if off > 1 then off = -1 end
                g.Offset = Vector2.new(off, 0)
                task.wait(0.03)
            end
        end)
    end
    local function update()
        local c = char()
        local h = c and c:FindFirstChildOfClass("Humanoid")
        if h then
            if humOrig[h] == nil then humOrig[h] = h.DisplayName end
            if h.DisplayName ~= NameTag.name then h.DisplayName = NameTag.name end
        end
        for _, bb in ipairs(billboards()) do
            for _, d in ipairs(bb:GetDescendants()) do apply(d) end
        end
        ensureTag()
    end

    function NameTag.set(on)
        gen += 1; NameTag.on = on
        if on then
            local my = gen
            task.spawn(function()
                while NameTag.on and gen == my and W.Alive do pcall(update); task.wait(0.2) end
            end)
            return
        end
        for o, rec in pairs(saved) do pcall(function() if o.Text == rec.fake then o.Text = rec.real end end) end
        table.clear(saved)
        for h, n in pairs(humOrig) do pcall(function() h.DisplayName = n end) end
        table.clear(humOrig)
        local c = char()
        local head = c and c:FindFirstChild("Head")
        local bb = head and head:FindFirstChild("SevoiceNameTag")
        if bb then bb:Destroy() end
    end
end

-- ===== fake avatar (hanya tampil di layarmu) =====
local Avatar = { on = false, id = LP.UserId }
do
    local avatarOptions = {
        "Self Avatar", "Random 1", "Random 2", "Random 3", "Random 4", "Random 5",
        "Random 6", "Random 7", "WoozyNate", "Nicholas", "yvlyf", "traevp", "J0LLY",
        "LucashDev", "CEOofIsaac", "Stealthy", "Wildes", "Talon", "Relukt",
        "Sammy", "Diesel", "S4ans03", "Aura", "iJava", "White Guy",
        "Purple King", "Kachaaaa Gay", "Mpruyyy"
    }
    local avatarIds = {
        ["Self Avatar"] = LP.UserId,
        ["Random 1"] = 2888298851,
        ["Random 2"] = 10074747755,
        ["Random 3"] = 5209567453,
        ["Random 4"] = 8991982843,
        ["Random 5"] = 5796319029,
        ["Random 6"] = 9744452117,
        ["Random 7"] = 8476755006,
        ["WoozyNate"] = 146089324,
        ["Nicholas"] = 909635,
        ["yvlyf"] = 181751703,
        ["traevp"] = 471607078,
        ["J0LLY"] = 1073847038,
        ["LucashDev"] = 2525651744,
        ["CEOofIsaac"] = 63238912,
        ["Stealthy"] = 56602747,
        ["Wildes"] = 40397833,
        ["Talon"] = 75974130,
        ["Relukt"] = 65042011,
        ["Sammy"] = 2678001507,
        ["Diesel"] = 9123921576,
        ["S4ans03"] = 35439794,
        ["Aura"] = 2275806428,
        ["iJava"] = 276557820,
        ["White Guy"] = 8843268357,
        ["Purple King"] = 9070758608,
        ["Kachaaaa Gay"] = 8956318334,
        ["Mpruyyy"] = 8340163775
    }
    Avatar.options, Avatar.ids = avatarOptions, avatarIds

    local CLOTHES = { Shirt = true, Pants = true, ShirtGraphic = true, BodyColors = true, CharacterMesh = true }
    local stash, added = {}, {}   -- item asli disimpan (bukan dihapus) supaya bisa dikembalikan
    local token = 0

    local function restore()
        for _, o in ipairs(added) do pcall(function() o:Destroy() end) end
        for _, s in ipairs(stash) do pcall(function() s.obj.Parent = s.parent end) end
        stash, added = {}, {}
    end
    local function charAttachment(c, name)
        for _, p in ipairs(c:GetChildren()) do
            if p:IsA("BasePart") then
                local a = p:FindFirstChild(name)
                if a and a:IsA("Attachment") then return a end
            end
        end
    end
    local function wear(c, app)
        local head = c:FindFirstChild("Head")
        local function keep(o) stash[#stash + 1] = { obj = o, parent = o.Parent }; o.Parent = nil end
        local function add(o, parent) o.Parent = parent; added[#added + 1] = o end

        for _, o in ipairs(c:GetChildren()) do
            if o:IsA("Accessory") or CLOTHES[o.ClassName] then keep(o) end
        end
        if head then
            for _, o in ipairs(head:GetChildren()) do
                if o:IsA("SpecialMesh") or (o:IsA("Decal") and o.Name == "face") then keep(o) end
            end
        end

        local items = {}
        for _, o in ipairs(app:GetChildren()) do
            if o:IsA("Folder") or o:IsA("Model") then
                for _, s in ipairs(o:GetChildren()) do items[#items + 1] = s end
            else
                items[#items + 1] = o
            end
        end

        local classicHead = head and not head:IsA("MeshPart")
        local hasFace, hasMesh = false, false
        for _, item in ipairs(items) do
            if CLOTHES[item.ClassName] then
                add(item:Clone(), c)
            elseif item:IsA("SpecialMesh") and classicHead then
                add(item:Clone(), head); hasMesh = true
            elseif item:IsA("Decal") and item.Name == "face" and head then
                add(item:Clone(), head); hasFace = true
            elseif item:IsA("Accessory") then
                local acc = item:Clone()
                local handle = acc:FindFirstChild("Handle")
                local att = handle and handle:FindFirstChildOfClass("Attachment")
                local target = att and charAttachment(c, att.Name)
                if target then
                    handle.Anchored = false; handle.CanCollide = false; handle.CanTouch = false; handle.Massless = true
                    local weld = Instance.new("Weld")
                    weld.Part0, weld.Part1 = handle, target.Parent
                    weld.C0, weld.C1 = att.CFrame, target.CFrame
                    weld.Parent = handle
                    add(acc, c)
                end
            end
        end
        if classicHead and not hasMesh then
            local m = Instance.new("SpecialMesh")
            m.MeshType = Enum.MeshType.Head
            m.Scale = Vector3.new(1.25, 1.25, 1.25)
            add(m, head)
        end
        if head and not hasFace then
            local f = Instance.new("Decal")
            f.Name = "face"; f.Texture = "rbxasset://textures/face.png"
            add(f, head)
        end
    end
    local function apply()
        token += 1
        local my = token
        local userId, c = Avatar.id, char()
        if not (userId and c and c:FindFirstChildOfClass("Humanoid")) then
            N("Fake Avatar", "Karakter belum siap", "#DC3232"); return
        end
        task.spawn(function()
            local ok, app = pcall(Players.GetCharacterAppearanceAsync, Players, userId)
            if my ~= token or not Avatar.on or char() ~= c then return end
            if not (ok and app) then N("Fake Avatar", "Gagal load avatar ID " .. tostring(userId), "#DC3232", 5); return end
            restore()
            local okw, err = pcall(wear, c, app)
            pcall(function() app:Destroy() end)
            if okw then N("Fake Avatar", "Avatar diganti", "#50C864")
            else restore(); N("Fake Avatar", tostring(err):sub(1, 80), "#DC3232", 6) end
        end)
    end

    function Avatar.set(on)
        Avatar.on = on
        if on then apply() else token += 1; restore() end
    end
    function Avatar.pick(userId)
        Avatar.id = userId
        if Avatar.on then apply() end
    end
    W.Conns[#W.Conns + 1] = LP.CharacterAdded:Connect(function(c)
        stash, added = {}, {}
        if not Avatar.on then return end
        task.wait(1.5)   -- tunggu avatar asli selesai dimuat
        if Avatar.on and char() == c then apply() end
    end)
end

-- ===== Auto Fishing Blatant (v2) =====
-- Server cuma menerima koordinat kail, jadi kail tidak perlu dilempar untuk tiap ikan: titik air dicari sekali,
-- lalu ResolveCatch ditembak terus tanpa menunggu balasan sebelumnya.
local Blatant = { on = false, rate = 3, noWater = false, notify = false, info = "idle", reject = 0, ping = 0, perSec = 0, queue = 0 }
do
    local MAX_FLIGHT = 8   -- batas ResolveCatch yang belum dibalas server
    local gen = 0

    local function aim(rod)
        local h, part = hrp(), rod:FindFirstChild("Part")
        if not (h and part) then return nil end
        local look = h.CFrame.LookVector
        local flat = Vector3.new(look.X, 0, look.Z)
        flat = flat.Magnitude > 0.001 and flat.Unit or Vector3.new(0, 0, -1)
        local start = part.Position + flat * 1.5
        local target = start + flat * 18
        local vel = flat * 30 + Vector3.new(0, 25, 0)
        if CastMod then
            local ok, t = pcall(CastMod.GetAimTargetPosition, CastMod, start, look, 22, { char(), rod })
            if ok and t then target = t end
            local okv, v = pcall(CastMod.CalculateVelocity, CastMod, start, target, 45)
            if okv and v then vel = v end
        end
        return { rod = rod, from = h.Position, start = start, vel = vel, noWater = Blatant.noWater,
            hook = Vector3.new(target.X, h.Position.Y - 3, target.Z) }
    end

    -- satu lemparan kalibrasi untuk dapat titik air yang pasti
    local function findWater(spot, id)
        if not CastMod then return false end
        local ok, sinker = pcall(CastMod.CreateHook, CastMod, spot.start, spot.rod.Name, spot.rod)
        if not (ok and sinker) then return false end
        local function wet(p)
            local okw, w = pcall(CastMod.IsPositionInWater, CastMod, p, sinker)
            return okw and w
        end
        sinker.AssemblyLinearVelocity = spot.vel
        local t0 = os.clock()
        while gen == id and sinker.Parent and os.clock() - t0 < 4 do
            if sinker.AssemblyLinearVelocity.Y < 0 and wet(sinker.Position) then break end
            task.wait()
        end
        sinker.Anchored = true
        local pos = sinker.Position
        local found = wet(pos)
        if not found then
            local okn, near = pcall(CastMod.FindNearbyWaterPosition, CastMod, pos, pos - spot.from, 8, sinker)
            if okn and near then pos, found = near, true end
        end
        if found then
            local sy = surfaceY(pos.X, pos.Z, sinker)
            spot.hook = sy and Vector3.new(pos.X, sy + 0.15, pos.Z) or pos
        end
        pcall(function() sinker:Destroy() end)
        return found
    end

    local function catch(id, st, spot)
        st.flying += 1
        local t0 = os.clock()
        local ok, res = pcall(R.Resolve.InvokeServer, R.Resolve, spot.rod.Name, 1, spot.hook)
        st.flying -= 1
        if gen ~= id then return end
        Blatant.ping = os.clock() - t0
        if not (ok and type(res) == "table") then
            Blatant.reject += 1; stats.fail += 1
            Blatant.info = "ResolveCatch ditolak"
            return
        end
        if res.isCoreZone then Blatant.info = "titik ini zona core, pindah arah"; return end
        pcall(R.Giver.FireServer, R.Giver, { name = res.name, weight = res.weight, rarity = res.rarity, hookPosition = spot.hook })
        stats.sent += 1
        sinceSell += 1
        rarity[res.rarity or "?"] = (rarity[res.rarity or "?"] or 0) + 1
        Blatant.info = tostring(res.name) .. " (" .. tostring(res.rarity) .. ")"
        if Blatant.notify then showCatch(res) end
        if SELL.enabled and sinceSell >= SELL.every then sellNow(false) end
    end

    local function loop(id)
        local st = { flying = 0 }
        local spot, nextAt, since, base = nil, 0, 0, 0
        while gen == id and W.Alive do
            local rod = ensureRod()
            local h = hrp()
            if not (rod and h) then
                Blatant.info = "tidak ada rod / karakter"; task.wait(1)
            elseif not spot or spot.rod ~= rod or spot.noWater ~= Blatant.noWater or (h.Position - spot.from).Magnitude > 6 then
                spot = nil
                local s = aim(rod)
                Blatant.info = "cari titik air..."
                if s and (s.noWater or findWater(s, id)) then
                    if inCore(s.hook) then
                        Blatant.info = "titik ini zona core, hadap ke air biasa"; task.wait(1)
                    else
                        spot, nextAt, since, base = s, os.clock(), os.clock(), stats.credited
                    end
                else
                    Blatant.info = "kail tidak kena air (hadap ke air)"; task.wait(1)
                end
                task.wait()
            else
                local now = os.clock()
                if now >= nextAt and st.flying < MAX_FLIGHT then
                    local step = 1 / Blatant.rate
                    nextAt = math.max(nextAt + step, now - step)
                    pcall(R.Cleanup.FireServer, R.Cleanup)
                    pcall(R.Cast.FireServer, R.Cast, spot.start, spot.vel, spot.rod.Name, math.random(90, 100))
                    pcall(R.Hammer.FireServer, R.Hammer, true)
                    task.spawn(catch, id, st, spot)
                end
                Blatant.queue = st.flying
                if now - since > 1 then Blatant.perSec = (stats.credited - base) / (now - since) end
                task.wait()
            end
        end
    end

    function Blatant.start()
        if Blatant.on then return end
        Blatant.on, Blatant.reject, Blatant.perSec = true, 0, 0
        gen += 1
        local id = gen
        task.spawn(function()
            while gen == id and W.Alive do
                local ok, err = pcall(loop, id)
                if not ok then Blatant.info = "error: " .. tostring(err):sub(1, 70); task.wait(1) end
            end
        end)
    end
    function Blatant.stop()
        if not Blatant.on then return end
        Blatant.on = false; gen += 1; Blatant.info = "idle"; Blatant.queue = 0
        pcall(R.Cleanup.FireServer, R.Cleanup)
        pcall(R.Hammer.FireServer, R.Hammer, false)
    end
end

-- ===== UI =====
local HomePage   = W:AddPage({ Name = "Home", Icon = "house" })
local Main       = W:AddPage({ Name = "Main", Icon = "fish" })
local SummitPage = W:AddPage({ Name = "Summit", Icon = "mountain" })
local VisualPage = W:AddPage({ Name = "Visual", Icon = "eye" })
local PlayerPage = W:AddPage({ Name = "Player", Icon = "user" })
local fishTog, sumTog, blatTog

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
fishTog = cFish:Toggle({ Title = "Auto Fish (Instant)", Desc = "Pegang rod, berdiri menghadap air. Kail mendarat sungguhan, tanpa tunggu 3-6 dtk dan tanpa minigame.", id = "mn_auto",
    Callback = function(v)
        if v then
            if Summit.on then
                Summit.stop(true)
                sumTog:Set(false, true)
                N("Auto Summit", "Dimatikan, fishing aktif", "#DC3232")
            end
            if Blatant.on then
                Blatant.stop()
                blatTog:Set(false, true)
            end
            start()
        else
            stop()
        end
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

local cBlat = Main:AddCard({ Title = "Blatant v2", Icon = "zap", Column = 1 })
blatTog = cBlat:Toggle({ Title = "Auto Fish Blatant", Desc = "Kalibrasi sekali, lalu tembak terus. Pegang rod, hadap air", id = "mn_blat",
    Callback = function(v)
        if v then
            if running then stop(); fishTog:Set(false, true) end
            if Summit.on then Summit.stop(true); sumTog:Set(false, true) end
            Blatant.start()
        else
            Blatant.stop()
        end
        N("Blatant", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end })
numInput(cBlat, "Target ikan per detik (1-10)", "rate", "3", Blatant, 1, 10)
cBlat:Toggle({ Title = "Tanpa cek air (uji coba)", Desc = "Kirim titik di depan karakter walau bukan air", id = "mn_nowater",
    Callback = function(v) Blatant.noWater = v end })
cBlat:Toggle({ Title = "Notif ikan", id = "mn_blatnotif", Callback = function(v) Blatant.notify = v end })
local blatLbl = cBlat:Label({ Text = "-", Size = 11, Color = "Text" })
task.spawn(function()
    while W.Alive do
        task.wait(0.3)
        pcall(function()
            blatLbl:SetText("Status: " .. Blatant.info ..
                "\nDihitung server: " .. string.format("%.2f", Blatant.perSec) .. " ikan/dtk" ..
                "\nBalasan server: " .. math.floor(Blatant.ping * 1000) .. " ms   Antri: " .. Blatant.queue .. "   Ditolak: " .. Blatant.reject)
        end)
    end
end)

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
-- ---------- Summit ----------
local cSum = SummitPage:AddCard({ Title = "Auto Summit", Icon = "mountain", Column = 1 })
sumTog = cSum:Toggle({ Title = "Auto Summit (CP 1 -> SUMMIT -> BACK BC)", id = "mn_summit",
    Callback = function(v)
        if v then
            if running then
                stop()
                fishTog:Set(false, true)
                N("Auto Fishing", "Dimatikan, summit aktif", "#DC3232")
            end
            if Blatant.on then
                Blatant.stop()
                blatTog:Set(false, true)
            end
            Summit.start()
        else
            Summit.stop(true)
        end
        N("Auto Summit", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end })
cSum:Toggle({ Title = "Avatar diam di CP 1 (klon lokal)", Value = true, id = "mn_stay",
    Desc = "Hanya tampilan di layarmu; karakter asli tetap teleport. Pasang sebelum ON",
    Callback = function(v) Summit.stayCP1 = v end })
cSum:Toggle({ Title = "Cek leaderboard (ulang CP yang kelewat)", Value = true, id = "mn_lbcheck",
    Desc = "Matikan kalau stat CP di leaderstats tidak cocok / bikin loop nyangkut",
    Callback = function(v) Summit.checkLB = v end })
cSum:Toggle({ Title = "Anti Game Paused", Value = true, id = "mn_antipause",
    Desc = "Matikan StreamingPauseMode supaya game tidak pause saat teleport jauh",
    Callback = function(v) Summit.antiPause = v end })
cSum:Toggle({ Title = "Preload area sebelum teleport", Value = false, id = "mn_preload",
    Desc = "Cadangan kalau masih Game Paused. Tiap CP bisa sedikit lebih lambat",
    Callback = function(v) Summit.preload = v end })

local function sumInput(title, key, ph, lo, id)
    local function set(v)
        local n = tonumber((tostring(v):gsub(",", ".")))
        if n then Summit[key] = math.max(lo, n) end
    end
    cSum:Input({ Title = title, Value = tostring(Summit[key]), Placeholder = ph, ButtonText = "Set", id = id,
        Callback = set, OnButton = function(v) set(v); N(title, "Diset: " .. Summit[key], "#50C864") end })
end
sumInput("Delay teleport (detik)", "tpDelay", "0.1", 0.03, "mn_tpdelay")
sumInput("Tahan di BACK BC (detik)", "backWait", "5", 0, "mn_backwait")

local cTp = SummitPage:AddCard({ Title = "Teleport Manual", Icon = "map-pin", Column = 2 })
cTp:Input({ Title = "Nomor 1-21 (20 = SUMMIT, 21 = BACK BC)", Value = "1", Placeholder = "1-21", ButtonText = "TP", id = "mn_cp",
    OnButton = function(v)
        local wp = Summit.WPS[math.floor(tonumber(v) or 0)]
        if wp and Summit.TP(wp[2]) then N("Teleport", "CP " .. wp[1], "#6495ED")
        else N("Teleport", "Nomor tidak valid / karakter belum ada", "#DC3232") end
    end })
local cSumSt = SummitPage:AddCard({ Title = "Status Summit", Icon = "activity", Column = 2 })
local sumLbl = cSumSt:Label({ Text = "-", Size = 11, Color = "Text" })
task.spawn(function()
    while W.Alive do
        task.wait(0.3)
        pcall(function()
            local lb = Summit.readCP()
            sumLbl:SetText("Status: " .. Summit.status ..
                "\nCP: " .. Summit.cp .. "   Putaran: " .. Summit.rounds ..
                "\nDelay: " .. Summit.tpDelay .. "s   Leaderboard CP: " .. (lb and tostring(lb) or "tidak ketemu") ..
                (Summit.lbDead and " (tidak responsif, dilewati)" or ""))
        end)
    end
end)
task.spawn(function()
    while W.Alive do
        if Summit.antiPause then pcall(Summit.applyAntiPause) end
        task.wait(2)
    end
end)

-- ---------- Visual ----------
local cName = VisualPage:AddCard({ Title = "Custom Name", Icon = "user", Column = 1 })
cName:Input({ Title = "Nama samaran", Value = NameTag.name, Placeholder = "Input Name", id = "mn_fakename",
    Callback = function(v) if v ~= "" then NameTag.name = v end end })
cName:Input({ Title = "Level samaran", Value = NameTag.level, Placeholder = "100 / MAX", id = "mn_fakelevel",
    Callback = function(v) if v ~= "" then NameTag.level = v end end })
cName:Toggle({ Title = "Hide Identity", Desc = "Ganti nama & level, plus label Sevoice. Hanya di layarmu", id = "mn_hideid",
    Callback = function(v) NameTag.set(v) end })

local cAva = VisualPage:AddCard({ Title = "Fake Avatar", Icon = "user", Column = 2 })
cAva:Dropdown({ Title = "Select Avatar", List = Avatar.options, Value = "Self Avatar", id = "mn_avatar",
    Callback = function(v)
        if type(v) == "table" then v = v[1] end
        if Avatar.ids[v] then Avatar.pick(Avatar.ids[v]) end
    end })
cAva:Toggle({ Title = "Fake Avatar", Desc = "Hanya di layarmu. OFF = avatar asli balik", id = "mn_fakeava",
    Callback = function(v) Avatar.set(v) end })

local function buildPlayerTeleport()
    local card = PlayerPage:AddCard({ Title = "Player Teleport", Icon = "map-pin", Column = 2 })
    local selected, map, drop = nil, {}, nil
    local function playerList()
        local list = {}
        map = {}
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LP then
                local text = p.DisplayName .. " (@" .. p.Name .. ")"
                list[#list + 1] = text
                map[text] = p
            end
        end
        table.sort(list)
        if selected and not map[selected] then selected = nil end
        return list
    end
    local function refresh() drop:SetList(playerList()) end
    drop = card:Dropdown({ Title = "Select Player", List = playerList(), Placeholder = "pilih player",
        Callback = function(v)
            if type(v) == "table" then v = v[1] end
            selected = v
        end })
    card:Button({ Title = "Teleport to Player", Text = "Teleport", Callback = function()
        local p = selected and map[selected]
        if not (p and p.Parent) then refresh(); N("Teleport", "Pilih player dulu", "#DC3232"); return end
        local c = p.Character
        local target = c and (c:FindFirstChild("HumanoidRootPart") or c.PrimaryPart or c:FindFirstChild("Head"))
        local r = hrp()
        if not (target and r) then
            N("Teleport", p.DisplayName .. " belum spawn / terlalu jauh (belum ter-load)", "#DC3232", 5); return
        end
        r.CFrame = target.CFrame * CFrame.new(0, 2, 3)
        r.AssemblyLinearVelocity = Vector3.zero
        N("Teleport", "Ke " .. p.DisplayName, "#50C864")
    end })
    card:Button({ Title = "Refresh Players", Text = "Refresh", Callback = refresh })
    local function later() task.delay(0.5, refresh) end
    W.Conns[#W.Conns + 1] = Players.PlayerAdded:Connect(later)
    W.Conns[#W.Conns + 1] = Players.PlayerRemoving:Connect(later)
end

W:OnUnload(function()
    run = run + 1
    Blatant.stop()
    Summit.stop(false)
    NameTag.set(false)
    Avatar.set(false)
end)

for _, step in ipairs({
    function() W:BuildPlayer(PlayerPage) end,
    buildPlayerTeleport,
    function() W:BuildHome({ Game = "Mount Nongs", Version = "v1.0" }, HomePage) end,
}) do
    local ok, err = pcall(step)
    if not ok then warn("[Sevoice] UI error: " .. tostring(err)); N("UI error", tostring(err), "#DC3232", 10) end
end

W:SelectPage("Main")
W:Ready()
W:OnBooted(function() N("Sevoice", "Mount Nongs loaded  ·  RCtrl to toggle", "#50C864", 4) end)
