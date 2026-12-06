-- Sevoice | Ribeira Fishing v2.0 - Instant Fish + NPC scan + Teleport Sell/Buy
-- Dari dump/log:
--   Cast(target, power, guid) -> S2C Cast(guid,true) -> Pescando=true
--   TrabalharIsca(lurePos) / MoverIsca(pos) -> S2C Bite -> FightProgress(lineOut,pos) ... Landed()
--   S2C Caught(..., guid) -> EscolhaCaptura(guid,"keep")
--   Sell:FireServer() jual semua | server cek posisi lewat LojaSetoresRibeira.InSection (CaixaVender jarak 3)
--   Buy(lure) / BuyEquipment(rod,reel,line,net) / BuyBackpack / BuyKayak / BuyCeva  + cek posisi seksi toko
local BASE = "https://raw.githubusercontent.com/katssV7/Test/refs/heads/main/"
local UI = loadstring(game:HttpGet(BASE .. "ui.lua"))()

local W = UI:CreateWindow({
    Title     = "Sevoice",
    Version   = "v2.0",
    Game      = "Ribeira Fishing",
    Folder    = "Sevoice/Ribeira",
    ToggleKey = Enum.KeyCode.RightControl,
})
local function N(title, desc, color, dur)
    W:Notify({ Title = title, Desc = desc or "", Color = color or "#6495ED", Duration = dur or 3 })
end

local Players, RS = game:GetService("Players"), game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local VIM = game:GetService("VirtualInputManager")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")
local Rem = RS:WaitForChild("PescaRemotes")

local okCfg, Cfg = pcall(require, RS:WaitForChild("PescaConfig"))
local okLoja, Loja = pcall(require, RS:WaitForChild("LojaSetoresRibeira"))
if not okCfg then Cfg = nil; warn("[Sevoice] PescaConfig gagal di-require") end
if not okLoja then Loja = nil; warn("[Sevoice] LojaSetoresRibeira gagal di-require") end

-- ===== CONFIG =====
local CFG = {
    castPower   = 100,
    tensionHigh = 88,
    tensionLow  = 72,
    twitchGap   = 1.2,
    reelEvery   = 2.5,
    reelPulse   = 0.25,
    biteTimeout = 45,
    castGap     = 0.8,
}
local INST = {
    cast  = false,   -- lempar langsung lewat remote (skip animasi)
    fight = false,   -- skip fight: FightProgress + Landed langsung
    fightSec = 3.2,  -- durasi "fight" palsu (client asli minimal ~3 dtk)
    fails = 0,
}
local SELL = { enabled = false, every = 10 }
local BUY = {
    auto = false, every = 60, reserve = 0,
    kinds = { rod = false, reel = false, line = false, net = false, bag = false, boat = false },
    bait = { on = false, id = "worm", target = 20 },
    ceva = { on = false, id = "", target = 5 },
}
local RET = { stay = false }       -- true = jangan balik ke posisi awal setelah trip
local stats = { casts = 0, fish = 0, fail = 0, sold = 0, bought = 0, status = "idle" }
local run, running, hold = 0, false, false
local S = { bite = false, caught = nil, choice = nil, castOk = false, fishCount = 0, last = "" }
local D = {}            -- data pemain terakhir dari server (Cash, Owned, Equipment, ...)
local lastCast = nil    -- {target, power} dari cast asli terakhir (ditangkap lewat hook)
local NPCS = {}         -- hasil scan NPC / titik interaksi
local nextSell, nextBuy = 0, 0

-- ===== server events =====
Rem.Bite.OnClientEvent:Connect(function(name, weight) S.bite = true; S.last = tostring(name) .. " " .. tostring(weight) end)
Rem.Caught.OnClientEvent:Connect(function(_, _, _, _, _, guid) S.caught = guid; stats.fish += 1 end)
Rem.EscolhaCaptura.OnClientEvent:Connect(function(guid) S.choice = guid end)
Rem.Cast.OnClientEvent:Connect(function() S.castOk = true end)
Rem.Data.OnClientEvent:Connect(function(d)
    if type(d) == "table" then
        D = d
        if type(d.Fish) == "table" then S.fishCount = #d.Fish end
    end
end)

-- tangkap argumen Cast asli (target air + power) supaya bisa dipakai ulang untuk instant cast
pcall(function()
    if hookmetamethod and getnamecallmethod then
        local wrap = newcclosure or function(f) return f end
        local old
        old = hookmetamethod(game, "__namecall", wrap(function(self, ...)
            if self == Rem.Cast and getnamecallmethod() == "FireServer" then
                local a, p = ...
                if typeof(a) == "Vector3" and type(p) == "number" then lastCast = { target = a, power = p } end
            end
            return old(self, ...)
        end))
    end
end)
pcall(function() Rem.RequestData:FireServer() end)

-- ===== helpers =====
local function alive(id) return run == id end
local function wait(id, t)
    local t0 = os.clock()
    while os.clock() - t0 < t do task.wait(0.05); if not alive(id) then return false end end
    return true
end
local function char() return LP.Character end
local function hrp() local c = char(); return c and c:FindFirstChild("HumanoidRootPart") end
local function pescando() local c = char(); return c and c:GetAttribute("Pescando") == true end

local function node(...)
    local n = PG
    for _, name in ipairs({ ... }) do n = n and n:FindFirstChild(name) end
    return n
end
local function shown(b)
    local o = b
    while o and o ~= game do
        if o:IsA("GuiObject") and not o.Visible then return false end
        if o:IsA("ScreenGui") and not o.Enabled then return false end
        o = o.Parent
    end
    return b ~= nil and b.AbsoluteSize.X > 0
end
local function ctl(name) return node("ControlesRibeira", name) end

-- tekan / lepas tombol layar asli
local held = {}
local function pos(b)
    local p, sz = b.AbsolutePosition, b.AbsoluteSize
    return p.X + sz.X / 2, p.Y + sz.Y / 2 + GuiService:GetGuiInset().Y
end
local function down(b)
    if not (b and shown(b)) or held[b] then return false end
    local x, y = pos(b)
    held[b] = { x, y }
    VIM:SendMouseButtonEvent(x, y, 0, true, game, 0)
    return true
end
local function up(b)
    local h = b and held[b]
    if not h then return end
    held[b] = nil
    VIM:SendMouseButtonEvent(h[1], h[2], 0, false, game, 0)
end
local function releaseAll() for b in pairs(held) do up(b) end end
local function tap(b)
    if down(b) then task.wait(0.06); up(b) end
end
local function restoreTouch()
    if not UIS.TouchEnabled then return end
    pcall(function() VIM:SendTouchEvent(9, 0, 2, 2); VIM:SendTouchEvent(9, 2, 2, 2) end)
end

local function pctIn(frame)
    if not frame then return nil end
    for _, d in ipairs(frame:GetDescendants()) do
        if d:IsA("TextLabel") then
            local n = d.Text:match("^%s*(%d+)%s*%%%s*$")
            if n then return tonumber(n) end
        end
    end
end
local function castPower() return pctIn(node("PescaHUD", "ForcaArremesso")) end
local function tension() return pctIn(node("PescaHUD", "CargaNaLinha")) end

local function ensureRod()
    local c = char()
    local hum = c and c:FindFirstChildOfClass("Humanoid")
    if not hum then return false end
    for _, t in ipairs(c:GetChildren()) do if t:IsA("Tool") and t.Name:find("Vara") then return true end end
    for _, t in ipairs(LP.Backpack:GetChildren()) do
        if t:IsA("Tool") and t.Name:find("Vara") then hum:EquipTool(t); task.wait(0.5); return true end
    end
    return false
end

-- ===== teleport =====
local function pivot() local c = char(); return c and c:GetPivot() end
local function tp(p)
    local c, r = char(), hrp()
    if not (c and r) then return false end
    local hum = c:FindFirstChildOfClass("Humanoid")
    if hum and hum.SeatPart then hum.Sit = false; task.wait(0.2) end
    r.AssemblyLinearVelocity = Vector3.zero
    c:PivotTo(typeof(p) == "CFrame" and p or CFrame.new(p))
    return true
end
local function back(origin)
    if origin and not RET.stay then tp(origin) end
end

-- ===== scan NPC / titik interaksi =====
local function scanNPCs()
    local out, seen = {}, {}
    local n = 0
    for _, d in ipairs(workspace:GetDescendants()) do
        n += 1
        if n % 4000 == 0 then task.wait() end
        if d:IsA("Humanoid") then
            local m = d.Parent
            if m and m:IsA("Model") and not Players:GetPlayerFromCharacter(m) and not seen[m] then
                local root = m:FindFirstChild("HumanoidRootPart") or m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart")
                if root then
                    seen[m] = true
                    out[#out + 1] = { name = m.Name, pos = root.Position, kind = "NPC" }
                end
            end
        elseif d:IsA("ProximityPrompt") then
            local p = d.Parent
            local part = p and (p:IsA("BasePart") and p or p:FindFirstChildWhichIsA("BasePart"))
            if part and not seen[d] then
                seen[d] = true
                local owner = d:FindFirstAncestorOfClass("Model")
                out[#out + 1] = {
                    name = (owner and owner.Name or part.Name) .. " [" .. d.Name .. "]",
                    pos = part.Position, kind = "Prompt",
                }
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    NPCS = out
    return out
end

-- ===== posisi seksi toko =====
local function secPos(secName)
    if not Loja then return nil end
    local s = Loja.Sections[secName]
    if not s then return nil end
    return Loja.World(s.X, s.Y, 1) + Vector3.new(0, 1, 0)
end

-- ===== sell via teleport =====
local function sellSpots()
    local out = {}
    local p = secPos("CaixaVender")
    if p then out[#out + 1] = { name = "Caixa Vender", pos = p } end
    local pri, rest = {}, {}
    for _, n in ipairs(NPCS) do
        local l = n.name:lower()
        local e = { name = n.name, pos = n.pos + Vector3.new(3, 1, 0) }
        if l:find("joao") or l:find("seu") or l:find("vend") or l:find("loja") then
            pri[#pri + 1] = e
        elseif n.kind == "NPC" then
            rest[#rest + 1] = e
        end
    end
    for _, e in ipairs(pri) do out[#out + 1] = e end
    for i, e in ipairs(rest) do if i <= 4 then out[#out + 1] = e end end
    return out
end

local function sellTrip(id)
    if S.fishCount <= 0 then return true end
    local origin = pivot()
    if not origin then return false end
    pcall(function() Rem.RequestData:FireServer() end)
    stats.status = "selling (teleport)"
    local ok = false
    for _, sp in ipairs(sellSpots()) do
        tp(sp.pos)
        if not wait(id, 0.6) then break end
        local before = S.fishCount
        Rem.Sell:FireServer()
        local t0 = os.clock()
        while os.clock() - t0 < 2 do
            if S.fishCount < before then ok = true; break end
            if not wait(id, 0.1) then break end
        end
        if ok then stats.sold += 1; break end
    end
    back(origin)
    task.wait(0.3)
    return ok
end

-- ===== katalog & auto buy =====
local function filter(list, fn)
    local out = {}
    for _, it in ipairs(list or {}) do if it.Id and fn(it) then out[#out + 1] = it end end
    return out
end
local KINDS = {
    { id = "rod",  name = "Rod",     src = function() return Cfg and filter(Cfg.Equipment, function(i) return i.Kind == "Rod" end) end,  buy = "BuyEquipment", equip = "EquipEquipment", slot = "Rod" },
    { id = "reel", name = "Reel",    src = function() return Cfg and filter(Cfg.Equipment, function(i) return i.Kind == "Reel" end) end, buy = "BuyEquipment", equip = "EquipEquipment", slot = "Reel" },
    { id = "line", name = "Line",    src = function() return Cfg and filter(Cfg.Equipment, function(i) return i.Kind == "Line" end) end, buy = "BuyEquipment", equip = "EquipEquipment", slot = "Line" },
    { id = "net",  name = "Net",     src = function() return Cfg and Cfg.Nets end,      buy = "BuyEquipment", equip = "EquipEquipment", slot = "Net" },
    { id = "bag",  name = "Backpack", src = function() return Cfg and Cfg.Backpacks end, buy = "BuyBackpack", extra = "backpack" },
    { id = "boat", name = "Boat",    src = function() return Cfg and Cfg.Kayaks end,    buy = "BuyKayak", extra = "boat" },
}
local function hasId(t, id)
    if type(t) ~= "table" then return false end
    if t[id] ~= nil and t[id] ~= false then return true end
    for _, v in pairs(t) do if v == id then return true end end
    return false
end
local function owns(it, kd)
    local id = it.Id
    if D.Rod == id or D.Reel == id or D.Line == id or D.Net == id or D.Lure == id then return true end
    if hasId(D.Equipment, id) or hasId(D.Kayaks, id) then return true end
    local attr = LP:GetAttribute("EquipamentosComprados")
    if type(attr) == "string" and attr:find('"' .. id .. '"', 1, true) then return true end
    if kd.id == "bag" and Cfg then
        local cur = Cfg.BackpackById and Cfg.BackpackById[D.BackpackId or "bag_basic"]
        if cur and it.Capacity and cur.Capacity >= it.Capacity then return true end
    end
    return false
end
local function usable(it)
    if it.RobuxOnly == true or it.Hidden == true then return false end
    local lvl = D.Level or 1
    if Cfg and Cfg.CanUse then
        local ok, res = pcall(Cfg.CanUse, it, lvl, D)
        if ok then return res and true or false end
    end
    return (it.MinLevel or 1) <= lvl
end
local function sectionOf(it, extra)
    if not Loja then return nil end
    local ok, s = pcall(Loja.Category, it, extra)
    return ok and s or nil
end

-- rencana belanja: daftar {it, remote, equip, sec, count}
local function makePlan()
    local plan = {}
    if not (Cfg and Loja) then return plan end
    local cash = (D.Cash or 0) - BUY.reserve
    local curRodType
    local cur = Cfg.EquipmentById and Cfg.EquipmentById[D.Rod]
    if cur then curRodType = cur.ReelType end

    for _, kd in ipairs(KINDS) do
        if BUY.kinds[kd.id] then
            local best
            for _, it in ipairs(kd.src() or {}) do
                local price = it.Price or 0
                local typeOk = true
                if (kd.id == "rod" or kd.id == "reel") and curRodType and it.ReelType and it.ReelType ~= curRodType then typeOk = false end
                if typeOk and price > 0 and price <= cash and usable(it) and not owns(it, kd) then
                    if not best or price > best.Price then best = it end
                end
            end
            if best then
                local sec = sectionOf(best, kd.extra)
                if sec then
                    plan[#plan + 1] = { it = best, remote = kd.buy, equip = kd.equip, sec = sec, count = 1, name = kd.name }
                    cash -= best.Price
                end
            end
        end
    end

    local function stock(cfgKey, byId, owned, extra, remote, equip, label)
        local b = BUY[cfgKey]
        if not (b.on and b.id ~= "") then return end
        local it = byId and byId[b.id]
        if not it or (it.Price or 0) <= 0 or not usable(it) then return end
        local have = type(owned) == "table" and (owned[b.id] or 0) or 0
        local need = math.min((b.target or 0) - have, 40)
        local afford = math.floor(cash / it.Price)
        local n = math.min(need, afford)
        local sec = sectionOf(it, extra)
        if n > 0 and sec then
            plan[#plan + 1] = { it = it, remote = remote, equip = equip, sec = sec, count = n, name = label }
            cash -= n * it.Price
        end
    end
    stock("bait", Cfg.LureById, D.Owned, "lure", "Buy", "EquipLure", "Bait")
    stock("ceva", Cfg.CevaById, D.Cevas, "ceva", "BuyCeva", nil, "Ceva")
    return plan
end

local function buyTrip(id, plan)
    if #plan == 0 then return 0 end
    local origin = pivot()
    if not origin then return 0 end
    pcall(function() Rem.RequestData:FireServer() end)
    stats.status = "shopping (teleport)"
    local bySec, order = {}, {}
    for _, e in ipairs(plan) do
        if not bySec[e.sec] then bySec[e.sec] = {}; order[#order + 1] = e.sec end
        table.insert(bySec[e.sec], e)
    end
    local total = 0
    for _, secName in ipairs(order) do
        local p = secPos(secName)
        if p then
            tp(p)
            if not wait(id, 0.7) then break end
            for _, e in ipairs(bySec[secName]) do
                local got = 0
                for _ = 1, e.count do
                    local before = D.Cash
                    Rem[e.remote]:FireServer(e.it.Id)
                    local t0 = os.clock()
                    while os.clock() - t0 < 2 and D.Cash == before do
                        if not wait(id, 0.1) then break end
                    end
                    if D.Cash and before and D.Cash < before then got += 1 else break end
                    wait(id, 0.12)
                end
                if got > 0 then
                    total += got
                    N("Bought", e.name .. ": " .. tostring(e.it.Name or e.it.Id) .. (got > 1 and (" x" .. got) or ""), "#50C864", 3)
                    if e.equip then Rem[e.equip]:FireServer(e.it.Id); wait(id, 0.3) end
                end
            end
        end
    end
    back(origin)
    stats.bought += total
    task.wait(0.3)
    return total
end

-- jalankan fungsi manual (tombol UI) dengan menghentikan mancing sebentar
local function manual(fn)
    if hold then N("Busy", "Trip lain masih berjalan", "#DC3232"); return end
    hold = true
    task.spawn(function()
        local t0 = os.clock()
        while pescando() and os.clock() - t0 < 8 do
            pcall(function() Rem.ReelIn:FireServer() end)
            releaseAll()
            task.wait(0.5)
        end
        local ok, err = pcall(fn, run)
        hold = false
        if not ok then N("Error", tostring(err):sub(1, 80), "#DC3232", 5) end
    end)
end

-- ===== sell =====
local function bagCap()
    if Cfg and Cfg.FishCapacity then
        local ok, c = pcall(Cfg.FishCapacity, D)
        if ok and type(c) == "number" then return c end
    end
    return 12
end

-- ===== bagian siklus =====
local function waitBite(id, lure)
    stats.status = "waiting for bite"
    local tw, lastTw, lastMv, lastReel, k = os.clock(), 0, 0, os.clock(), 0
    while not S.bite do
        if not alive(id) then return false end
        local now = os.clock()
        if now - tw > CFG.biteTimeout then break end
        if not pescando() and now - tw > 2 then break end
        if lure then
            -- kerja umpan lewat remote (tanpa tombol): sama seperti client asli
            if now - lastTw >= 0.8 then lastTw = now; Rem.TrabalharIsca:FireServer(lure) end
            if now - lastMv >= 0.22 then
                lastMv = now; k += 1
                Rem.MoverIsca:FireServer(lure + Vector3.new(0, 0, (k % 2 == 0) and 0.25 or -0.25))
            end
        else
            if now - lastTw >= CFG.twitchGap then lastTw = now; tap(ctl("TrabalharIsca")) end
            if now - lastReel >= CFG.reelEvery then
                lastReel = now
                local rb = ctl("Recolher")
                if down(rb) then task.wait(CFG.reelPulse); up(rb) end
            end
        end
        task.wait(0.05)
    end
    return S.bite
end

local function legitFight(id)
    stats.status = "fight: " .. S.last
    local tf = os.clock()
    local rb = ctl("Recolher")
    while not S.caught and os.clock() - tf < 90 do
        if not alive(id) then releaseAll(); return false end
        local t = tension()
        if t then
            if t >= CFG.tensionHigh then up(rb)
            elseif t <= CFG.tensionLow then down(rb) end
        else
            down(rb)
        end
        if not pescando() and os.clock() - tf > 3 and not S.caught then break end
        RunService.Heartbeat:Wait()
    end
    releaseAll()
    return S.caught ~= nil
end

local function instantFight(id, target)
    stats.status = "instant fight: " .. S.last
    local r = hrp()
    local from = target
    local to = r and r.Position or target
    local d = math.max(4, (Vector3.new(target.X, 0, target.Z) - Vector3.new(to.X, 0, to.Z)).Magnitude)
    local steps = math.max(3, math.floor(INST.fight / 0.18))
    for i = 1, steps do
        if not alive(id) then return false end
        if S.caught then return true end
        local a = i / steps
        local line = d + (3.5 - d) * a
        local p = from:Lerp(to, a * 0.9)
        Rem.FightProgress:FireServer(line, Vector3.new(p.X, 0, p.Z))
        task.wait(INST.fight / steps)
    end
    local p = from:Lerp(to, 0.9)
    Rem.FightProgress:FireServer(3.5, Vector3.new(p.X, 0, p.Z))
    Rem.Landed:FireServer()
    pcall(function() Rem.EquipRod:FireServer() end)
    local t0 = os.clock()
    while not S.caught and os.clock() - t0 < 3 do
        task.wait(0.05)
        if not alive(id) then return false end
    end
    return S.caught ~= nil
end

local function keepFish(id, fast)
    stats.status = "keeping fish"
    local guid = S.caught
    if fast then
        if not wait(id, 0.3) then return end
        pcall(function() Rem.GuardarVara:FireServer() end)
        for _ = 1, 6 do
            Rem.EscolhaCaptura:FireServer(guid, "keep")
            local t0 = os.clock()
            while S.choice ~= guid and os.clock() - t0 < 0.7 do task.wait(0.05); if not alive(id) then return end end
            if S.choice == guid then break end
        end
    else
        local hud = node("PescaHUD")
        local t2 = os.clock()
        while not (hud and hud:GetAttribute("EscolhaCapturaAberta")) and os.clock() - t2 < 4 do
            task.wait(0.05); if not alive(id) then return end
        end
        if not wait(id, 0.6) then return end
        Rem.EscolhaCaptura:FireServer(guid, "keep")
        local t3 = os.clock()
        while S.choice ~= guid and os.clock() - t3 < 4 do task.wait(0.05); if not alive(id) then return end end
    end
    stats.status = "caught " .. S.last
end

-- ===== satu siklus mancing =====
local function cycle(id)
    if hold then wait(id, 0.3); return end

    -- auto sell (teleport ke kotak jual / NPC, lalu balik)
    if SELL.enabled and os.clock() >= nextSell and S.fishCount >= math.min(SELL.every, bagCap()) then
        hold = true
        local ok = pcall(function()
            if #NPCS == 0 then scanNPCs() end
            if not sellTrip(id) then nextSell = os.clock() + 20; stats.status = "sell gagal" end
        end)
        hold = false
        if not ok then nextSell = os.clock() + 20 end
        if not alive(id) then return end
    end

    -- auto buy
    if BUY.auto and os.clock() >= nextBuy then
        nextBuy = os.clock() + math.max(5, BUY.every)
        hold = true
        pcall(function() buyTrip(id, makePlan()) end)
        hold = false
        if not alive(id) then return end
    end

    if not ensureRod() then stats.status = "no rod"; wait(id, 1.5); return end

    -- 1. cast
    S.bite, S.caught, S.choice, S.castOk = false, nil, nil, false
    local lureAt
    local casted = false
    if INST.cast and lastCast then
        stats.status = "instant cast"
        Rem.Cast:FireServer(lastCast.target, lastCast.power, HttpService:GenerateGUID(false))
        stats.casts += 1
        local t1 = os.clock()
        while not (S.castOk or pescando()) and os.clock() - t1 < 2 do task.wait(0.05); if not alive(id) then return end end
        if S.castOk or pescando() then
            casted = true; lureAt = lastCast.target; INST.fails = 0
        else
            INST.fails += 1
            if INST.fails >= 3 then lastCast = nil; INST.fails = 0 end   -- pelajari target baru dari cast asli
        end
    end
    if not casted then
        local lancar = ctl("Lancar")
        stats.status = "charging cast"
        if not down(lancar) then stats.status = "Lancar button not visible"; stats.fail += 1; wait(id, 1.5); return end
        local t0 = os.clock()
        while os.clock() - t0 < 4 and alive(id) do
            local p = castPower()
            if p and p >= CFG.castPower then break end
            RunService.Heartbeat:Wait()
        end
        up(lancar)
        stats.casts += 1
        local t1 = os.clock()
        while not (S.castOk or pescando()) and os.clock() - t1 < 3 do task.wait(0.05); if not alive(id) then return end end
        if not (S.castOk or pescando()) then stats.status = "cast not accepted (aim at water)"; stats.fail += 1; wait(id, 1.5); return end
        if INST.cast and lastCast then lureAt = lastCast.target end
    end

    -- 2. bite
    if not waitBite(id, INST.cast and lureAt or nil) then
        if not alive(id) then return end
        stats.status = "no bite, recasting"; stats.fail += 1
        pcall(function() Rem.ReelIn:FireServer() end)
        local rb = ctl("Recolher")
        if pescando() and down(rb) then wait(id, 3); up(rb) end
        wait(id, 1); return
    end

    -- 3. fight
    local caught
    if INST.fight and lureAt then
        caught = instantFight(id, lureAt)
        if not caught and alive(id) then caught = legitFight(id) end   -- server tolak -> lanjut fight biasa
        if not caught then INST.fails += 1 end
    elseif INST.fight and lastCast then
        caught = instantFight(id, lastCast.target)
        if not caught and alive(id) then caught = legitFight(id) end
    else
        caught = legitFight(id)
    end
    if not alive(id) then return end
    if not caught then stats.status = "fish lost"; stats.fail += 1; wait(id, 2); return end

    -- 4. keep
    keepFish(id, INST.fight)
    wait(id, (INST.fight and 0.5 or 1.8) + CFG.castGap)
end

local function start()
    run += 1; running = true
    local id = run
    task.spawn(function()
        while alive(id) do
            local ok, err = pcall(cycle, id)
            if not ok then stats.status = "error: " .. tostring(err):sub(1, 70); releaseAll(); task.wait(1) end
            task.wait()
        end
    end)
end
local function stop()
    run += 1; running = false; stats.status = "idle"
    releaseAll()
    task.delay(0.3, restoreTouch)
end

-- ===== UI =====
local HomePage   = W:AddPage({ Name = "Home", Icon = "house" })
local Main       = W:AddPage({ Name = "Main", Icon = "fish" })
local ShopPage   = W:AddPage({ Name = "Shop", Icon = "shopping-cart" })
local PlayerPage = W:AddPage({ Name = "Player", Icon = "user" })

local function numInput(card, title, key, ph, tbl, lo, hi)
    local function set(v)
        local n = tonumber(v)
        if n then tbl[key] = math.clamp(n, lo, hi) end
    end
    card:Input({ Title = title, Value = tostring(tbl[key]), Placeholder = ph, ButtonText = "Set", id = "rb_" .. key,
        Callback = set, OnButton = set })
end
local function txtInput(card, title, key, ph, tbl, idk)
    local function set(v) tbl[key] = tostring(v or ""):gsub("%s+", "") end
    card:Input({ Title = title, Value = tostring(tbl[key]), Placeholder = ph, ButtonText = "Set", id = idk,
        Callback = set, OnButton = set })
end
local function flag(card, title, desc, idk, tbl, key, extra)
    card:Toggle({ Title = title, Desc = desc, id = idk, Callback = function(v)
        tbl[key] = v
        if extra then extra(v) end
        N(title, v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end })
end

-- Main: Auto Fish + Instant
local cFish = Main:AddCard({ Title = "Auto Fishing", Icon = "fish", Column = 1 })
cFish:Toggle({ Title = "Auto Fish", Desc = "Hadap air dulu. Cast, bite, fight, keep.", id = "rb_auto",
    Callback = function(v)
        if v then start() else stop() end
        N("Auto Fish", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end })
flag(cFish, "Instant Cast", "Lempar lewat remote, tanpa animasi. Butuh 1x cast asli dulu (otomatis).", "rb_icast", INST, "cast")
flag(cFish, "Instant Fight", "Langsung FightProgress + Landed. Kalau ditolak server, lanjut fight biasa.", "rb_ifight", INST, "fight")
numInput(cFish, "Instant fight seconds", "fightSec", "3.2", INST, 0.5, 10)
numInput(cFish, "Cast power % (release at)", "castPower", "90", CFG, 30, 100)
numInput(cFish, "Tension: release reel at %", "tensionHigh", "88", CFG, 50, 99)
numInput(cFish, "Tension: hold reel again at %", "tensionLow", "72", CFG, 10, 90)

local cSell = Main:AddCard({ Title = "Auto Sell", Icon = "coins", Column = 2 })
flag(cSell, "Auto Sell Fish", "Teleport ke kotak jual / NPC, Sell(), lalu balik ke posisi awal", "rb_sell", SELL, "enabled",
    function() nextSell = 0 end)
numInput(cSell, "Sell when fish >=", "every", "10", SELL, 1, 200)
cSell:Button({ Title = "Sell all now", Text = "Sell now", Callback = function()
    manual(function(id)
        if #NPCS == 0 then scanNPCs() end
        local before = S.fishCount
        local ok = sellTrip(id)
        N("Sell", ok and ("sold " .. before .. " fish") or "tidak ada yang terjual", ok and "#50C864" or "#DC3232")
    end)
end })

local cStat = Main:AddCard({ Title = "Status", Icon = "activity", Column = 2 })
local stLbl = cStat:Label({ Text = "-", Size = 11, Color = "Text" })
task.spawn(function()
    while W.Alive do
        task.wait(0.3)
        pcall(function()
            stLbl:SetText("Status: " .. stats.status ..
                "\nCasts: " .. stats.casts .. "   Fish: " .. stats.fish .. "   Fail: " .. stats.fail ..
                "\nFish in bag: " .. S.fishCount .. "/" .. tostring(bagCap()) .. "   Sold: " .. stats.sold .. "x" ..
                "\nCash: " .. tostring(D.Cash or "?") .. "   Bought: " .. stats.bought ..
                "\nInstant cast target: " .. (lastCast and "ready" or "belum ada (cast 1x)"))
        end)
    end
end)

-- Shop page
local cNpc = ShopPage:AddCard({ Title = "Scan NPC", Icon = "users", Column = 1 })
local npcLbl = cNpc:Label({ Text = "Belum scan. Tekan Scan.", Size = 11, Color = "Text" })
local function showNPCs()
    local lines = {}
    for i, n in ipairs(NPCS) do
        if i > 30 then lines[#lines + 1] = "... +" .. (#NPCS - 30) .. " lagi"; break end
        lines[#lines + 1] = string.format("%d. %s (%s)", i, n.name, n.kind)
    end
    pcall(function() npcLbl:SetText(#NPCS == 0 and "Tidak ada NPC ketemu" or table.concat(lines, "\n")) end)
end
cNpc:Button({ Title = "Scan semua NPC", Text = "Scan", Callback = function()
    task.spawn(function()
        pcall(function() npcLbl:SetText("Scanning...") end)
        local list = scanNPCs()
        showNPCs()
        N("Scan NPC", #list .. " titik ketemu", "#50C864")
    end)
end })
local tpIdx = { n = 1 }
local function tpNPC(v)
    local n = tonumber(v)
    if n then tpIdx.n = math.floor(n) end
    local e = NPCS[tpIdx.n]
    if not e then N("Teleport", "Nomor tidak ada, scan dulu", "#DC3232"); return end
    manual(function()
        local origin = pivot()
        tp(e.pos + Vector3.new(3, 1, 0))
        N("Teleport", e.name, "#6495ED")
        if not RET.stay then
            task.wait(4)
            back(origin)
        end
    end)
end
cNpc:Input({ Title = "Teleport ke NPC # (balik otomatis 4 dtk)", Value = "1", Placeholder = "1", ButtonText = "TP", id = "rb_tpnpc",
    Callback = function() end, OnButton = tpNPC })
flag(cNpc, "Tetap di toko (jangan balik)", "Kalau ON, trip beli/jual/TP tidak kembali ke posisi awal", "rb_stay", RET, "stay")

local cBuy = ShopPage:AddCard({ Title = "Auto Buy Gear", Icon = "shopping-cart", Column = 2 })
flag(cBuy, "Auto Buy (master)", "Teleport ke seksi toko, beli, equip, lalu balik ke posisi awal", "rb_buy", BUY, "auto",
    function() nextBuy = 0 end)
numInput(cBuy, "Cek tiap (detik)", "every", "60", BUY, 5, 3600)
numInput(cBuy, "Sisakan cash minimal", "reserve", "0", BUY, 0, 1e9)
for _, kd in ipairs(KINDS) do
    flag(cBuy, "Beli " .. kd.name, "Beli " .. kd.name .. " terbaik yang mampu & level cukup", "rb_buy_" .. kd.id, BUY.kinds, kd.id)
end
cBuy:Button({ Title = "Beli sekarang", Text = "Buy now", Callback = function()
    manual(function(id)
        local plan = makePlan()
        if #plan == 0 then N("Buy", "Tidak ada yang bisa dibeli (cash/level/toggle)", "#DC3232"); return end
        local n = buyTrip(id, plan)
        N("Buy", n .. " item dibeli", n > 0 and "#50C864" or "#DC3232")
    end)
end })

local cBait = ShopPage:AddCard({ Title = "Bait & Ceva Restock", Icon = "package", Column = 1 })
flag(cBait, "Auto restock bait", "Jaga stok bait di tas sesuai target", "rb_bait", BUY.bait, "on")
txtInput(cBait, "Bait ID (mis. worm, cricket)", "id", "worm", BUY.bait, "rb_baitid")
numInput(cBait, "Target stok bait", "target", "20", BUY.bait, 1, 40)
flag(cBait, "Auto restock ceva", "Beli ceva sampai target", "rb_ceva", BUY.ceva, "on")
txtInput(cBait, "Ceva ID", "id", "", BUY.ceva, "rb_cevaid")
numInput(cBait, "Target stok ceva", "target", "5", BUY.ceva, 1, 40)

local cTp = ShopPage:AddCard({ Title = "Teleport Seksi Toko", Icon = "map-pin", Column = 2 })
local savedOrigin
cTp:Button({ Title = "Simpan posisi sekarang", Text = "Save", Callback = function()
    savedOrigin = pivot(); N("Posisi", savedOrigin and "tersimpan" or "gagal", "#6495ED")
end })
cTp:Button({ Title = "Kembali ke posisi tersimpan", Text = "Back", Callback = function()
    if savedOrigin then manual(function() tp(savedOrigin) end) else N("Posisi", "belum disimpan", "#DC3232") end
end })
if Loja then
    local names = {}
    for k in pairs(Loja.Sections) do names[#names + 1] = k end
    table.sort(names)
    for _, k in ipairs(names) do
        local s = Loja.Sections[k]
        cTp:Button({ Title = s.Name, Text = "TP", Callback = function()
            manual(function()
                local p = secPos(k)
                if p then
                    if not savedOrigin then savedOrigin = pivot() end
                    tp(p)
                end
            end)
        end })
    end
end

W:OnUnload(function() run += 1; releaseAll() end)

for _, step in ipairs({
    function() W:BuildPlayer(PlayerPage) end,
    function() W:BuildHome({ Game = "Ribeira Fishing", Version = "v2.0" }, HomePage) end,
}) do
    local ok, err = pcall(step)
    if not ok then warn("[Sevoice] UI error: " .. tostring(err)); N("UI error", tostring(err), "#DC3232", 10) end
end

task.spawn(function() pcall(scanNPCs); pcall(showNPCs) end)   -- scan NPC otomatis saat load

W:SelectPage("Main")
W:Ready()
W:OnBooted(function() N("Sevoice", "Ribeira Fishing v2 loaded  ·  RCtrl to toggle", "#50C864", 4) end)
