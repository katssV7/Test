-- Sevoice | Ribeira Fishing v2.2 - Auto Fish (HP + PC) + Auto Net + Skip weight GUI + Auto Sell teleport
-- Alur (dari log):
--   tahan Lancar / klik kiri -> lepas di power -> Cast(target, power, guid)
--   umpan dikerjakan (TrabalharIsca / Recolher) -> S2C Bite -> fight otomatis
--   tahan Recolher / klik kiri, jaga tension < ~90% -> client kirim FightProgress + Landed sendiri
--   ikan >= 8 kg: dekatkan ke tepi lalu pakai jaring (Space / tombol PassarRede)
--   S2C Caught(..., guid) -> GUI berat ikan (klik layar utk skip) -> EscolhaCaptura(guid, "keep")
--   Sell:FireServer() = jual semua (server cek posisi: seksi CaixaVender)
-- Input:
--   HP : tekan tombol layar asli (ControlesRibeira.*)
--   PC : klik kiri = lempar / recolher, klik kanan = kerjakan umpan (tengah layar)
local BASE = "https://raw.githubusercontent.com/katssV7/Test/refs/heads/main/"
local UI = loadstring(game:HttpGet(BASE .. "ui.lua"))()

local W = UI:CreateWindow({
    Title     = "Sevoice",
    Version   = "v2.2",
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
local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")
local Rem = RS:WaitForChild("PescaRemotes")

local okCfg, Cfg = pcall(require, RS:WaitForChild("PescaConfig"))
local okLoja, Loja = pcall(require, RS:WaitForChild("LojaSetoresRibeira"))
if not okCfg then Cfg = nil end
if not okLoja then Loja = nil end

local MOBILE = UIS.TouchEnabled   -- sama seperti pengecekan di client game

-- ===== CONFIG =====
local CFG = {
    castPower   = 100,    -- lepas Lancar saat power % >= ini
    tensionHigh = 88,     -- lepas Recolher saat tension >= ini
    tensionLow  = 72,     -- tahan Recolher lagi saat tension <= ini
    twitchGap   = 1.2,    -- jeda antar kerja umpan (detik)
    reelEvery   = 2.5,
    reelPulse   = 0.25,
    biteTimeout = 45,
    castGap     = 0.8,
}
local SELL = { enabled = false, every = 10 }
local stats = { casts = 0, fish = 0, fail = 0, sold = 0, status = "idle" }
local run, hold = 0, false
local S = { bite = false, caught = nil, choice = nil, castOk = false, fishCount = 0, last = "" }
local nextSell = 0

-- ===== server events =====
Rem.Bite.OnClientEvent:Connect(function(name, weight) S.bite = true; S.last = tostring(name) .. " " .. tostring(weight) end)
Rem.Caught.OnClientEvent:Connect(function(_, _, _, _, _, guid) S.caught = guid; stats.fish += 1 end)
Rem.EscolhaCaptura.OnClientEvent:Connect(function(guid) S.choice = guid end)
Rem.Cast.OnClientEvent:Connect(function() S.castOk = true end)
local bagData = {}
Rem.Data.OnClientEvent:Connect(function(d)
    if type(d) == "table" then
        bagData = { BackpackId = d.BackpackId, InfiniteBag = d.InfiniteBag }
        if type(d.Fish) == "table" then S.fishCount = #d.Fish end
    end
end)

-- ===== helpers =====
local function alive(id) return run == id end
local function wait(id, t)
    local t0 = os.clock()
    while os.clock() - t0 < t do task.wait(0.05); if not alive(id) then return false end end
    return true
end
local function char() return LP.Character end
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

-- tombol: HP = objek GUI asli, PC = nama (dipetakan ke mouse)
local MBTN = { Lancar = 0, Recolher = 0, TrabalharIsca = 1 }   -- 0 = klik kiri, 1 = klik kanan
local function ctl(name)
    if MOBILE then return node("ControlesRibeira", name) end
    return name
end

local held = {}
local function aim()
    local cam = workspace.CurrentCamera
    local s = cam and cam.ViewportSize or Vector2.new(800, 600)
    return s.X * 0.5, s.Y * 0.5
end
local function guiPos(b)
    local p, sz = b.AbsolutePosition, b.AbsoluteSize
    return p.X + sz.X / 2, p.Y + sz.Y / 2 + GuiService:GetGuiInset().Y
end
local function down(b)
    if not b or held[b] then return false end
    if type(b) == "string" then                         -- PC
        local x, y = aim()
        local btn = MBTN[b] or 0
        held[b] = { x, y, btn }
        VIM:SendMouseMoveEvent(x, y, game)
        VIM:SendMouseButtonEvent(x, y, btn, true, game, 0)
        return true
    end
    if not shown(b) then return false end               -- HP
    local x, y = guiPos(b)
    held[b] = { x, y, 0 }
    VIM:SendMouseButtonEvent(x, y, 0, true, game, 0)
    return true
end
local function up(b)
    local h = b and held[b]
    if not h then return end
    held[b] = nil
    VIM:SendMouseButtonEvent(h[1], h[2], h[3] or 0, false, game, 0)
end
local function releaseAll() for b in pairs(held) do up(b) end end
local function tap(b)
    if down(b) then task.wait(0.06); up(b) end
end
local function clickScreen()   -- skip GUI berat ikan: klik layar di mana saja
    local x, y = aim()
    VIM:SendMouseButtonEvent(x, y, 0, true, game, 0)
    task.wait(0.03)
    VIM:SendMouseButtonEvent(x, y, 0, false, game, 0)
end
local lastNet = 0
local function tryNet()   -- ikan besar (>= 8 kg) harus pakai jaring: Space di PC, tombol USAR REDE di HP
    local nb = node("PescaHUD", "PassarRede")
    if not (nb and shown(nb)) then return end
    if tostring(nb.Text):find("PASSANDO") then return end
    if os.clock() - lastNet < 1.5 then return end
    lastNet = os.clock()
    stats.status = "using net"
    if MOBILE then
        task.spawn(tap, nb)
    else
        task.spawn(function()
            VIM:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
            task.wait(0.05)
            VIM:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
        end)
    end
end
local function restoreTouch()   -- event mouse bikin Roblox kira input PC; ini mengembalikan stick HP
    if not MOBILE then return end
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
    return nil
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

-- ===== sell (teleport ke kotak jual, lalu balik) =====
local function bagCap()
    if Cfg and Cfg.FishCapacity then
        local ok, c = pcall(Cfg.FishCapacity, bagData)
        if ok and type(c) == "number" and c < 1e9 then return c end
    end
    return 12
end
local function sellPos()
    if not Loja then return nil end
    local s = Loja.Sections and Loja.Sections.CaixaVender
    if not s then return nil end
    return Loja.World(s.X, s.Y, 1) + Vector3.new(0, 1, 0)
end
local function sellTrip(id)
    if S.fishCount <= 0 then return true end
    local c = char()
    local r = c and c:FindFirstChild("HumanoidRootPart")
    if not r then return false end
    local origin = c:GetPivot()
    local spot = sellPos()
    stats.status = "selling (teleport)"
    if spot then
        local hum = c:FindFirstChildOfClass("Humanoid")
        if hum and hum.SeatPart then hum.Sit = false; task.wait(0.2) end
        r.AssemblyLinearVelocity = Vector3.zero
        c:PivotTo(CFrame.new(spot))
        wait(id, 0.7)
    end
    local before = S.fishCount
    Rem.Sell:FireServer()
    local ok = false
    local t0 = os.clock()
    while os.clock() - t0 < 2.5 do
        if S.fishCount < before then ok = true; break end
        if not wait(id, 0.1) then break end
    end
    if spot then
        r.AssemblyLinearVelocity = Vector3.zero
        c:PivotTo(origin)
    end
    if ok then stats.sold += 1 end
    task.wait(0.3)
    return ok
end

-- ===== satu siklus mancing =====
local function cycle(id)
    if hold then wait(id, 0.3); return end

    if SELL.enabled and os.clock() >= nextSell and S.fishCount >= math.min(SELL.every, bagCap()) then
        hold = true
        local ok, res = pcall(sellTrip, id)
        hold = false
        if not (ok and res) then nextSell = os.clock() + 20; stats.status = "sell gagal" end
        if not alive(id) then return end
    end

    if not ensureRod() then stats.status = "no rod"; wait(id, 1.5); return end

    -- 1. cast
    S.bite, S.caught, S.choice, S.castOk = false, nil, nil, false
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
    if not (S.castOk or pescando()) then
        stats.status = "cast not accepted (hadap air, pegang vara)"; stats.fail += 1; wait(id, 1.5); return
    end

    -- 2. tunggu bite sambil kerja umpan
    stats.status = "waiting for bite"
    local tw, lastTw, lastReel = os.clock(), 0, os.clock()
    while not S.bite do
        if not alive(id) then return end
        if os.clock() - tw > CFG.biteTimeout then break end
        if not pescando() and os.clock() - tw > 2 then break end
        local now = os.clock()
        if now - lastTw >= CFG.twitchGap then lastTw = now; tap(ctl("TrabalharIsca")) end
        if now - lastReel >= CFG.reelEvery then
            lastReel = now
            local rb = ctl("Recolher")
            if down(rb) then task.wait(CFG.reelPulse); up(rb) end
        end
        task.wait(0.05)
    end
    if not S.bite then
        stats.status = "no bite, recasting"; stats.fail += 1
        local rb = ctl("Recolher")
        if pescando() and down(rb) then wait(id, 3); up(rb) end
        wait(id, 1); return
    end

    -- 3. fight: tahan Recolher, jaga tension di band
    stats.status = "fight: " .. S.last
    local tf = os.clock()
    local rb = ctl("Recolher")
    while not S.caught and os.clock() - tf < 90 do
        if not alive(id) then releaseAll(); return end
        tryNet()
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
    if not S.caught then stats.status = "fish lost"; stats.fail += 1; wait(id, 2); return end

    -- 4. keep: skip GUI berat ikan (klik layar) + kirim "keep" berulang sampai server konfirmasi
    stats.status = "keeping fish"
    local guid = S.caught
    local t2, lastKeep = os.clock(), 0
    while S.choice ~= guid and os.clock() - t2 < 8 do
        if not alive(id) then return end
        local c = char()
        if c and c:GetAttribute("ApresentandoPeixe") == true then clickScreen() end
        if os.clock() - lastKeep >= 0.4 then
            lastKeep = os.clock()
            Rem.EscolhaCaptura:FireServer(guid, "keep")
        end
        task.wait(0.05)
    end
    stats.status = "caught " .. S.last
    -- tunggu animasi simpan selesai (vara dipasang lagi), lalu lempar lagi
    local t3 = os.clock()
    while os.clock() - t3 < 3 do
        local c = char()
        if not (c and c:GetAttribute("ApresentandoPeixe") == true) then break end
        if not wait(id, 0.1) then return end
    end
    wait(id, 0.3)
end

local function start()
    run += 1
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
    run += 1; stats.status = "idle"
    releaseAll()
    task.delay(0.3, restoreTouch)
end

-- ===== UI =====
local HomePage   = W:AddPage({ Name = "Home", Icon = "house" })
local Main       = W:AddPage({ Name = "Main", Icon = "fish" })
local PlayerPage = W:AddPage({ Name = "Player", Icon = "user" })

local function numInput(card, title, key, ph, tbl, lo, hi)
    local function set(v)
        local n = tonumber(v)
        if n then tbl[key] = math.clamp(n, lo, hi) end
    end
    card:Input({ Title = title, Value = tostring(tbl[key]), Placeholder = ph, ButtonText = "Set", id = "rb_" .. key,
        Callback = set, OnButton = set })
end

local cFish = Main:AddCard({ Title = "Auto Fishing", Icon = "fish", Column = 1 })
cFish:Toggle({ Title = "Auto Fish", Desc = (MOBILE and "Mode HP" or "Mode PC (klik kiri/kanan di tengah layar)") .. ". Hadap air, pegang vara.", id = "rb_auto",
    Callback = function(v)
        if v then start() else stop() end
        N("Auto Fish", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end })
numInput(cFish, "Cast power % (release at)", "castPower", "90", CFG, 30, 100)
numInput(cFish, "Tension: release reel at %", "tensionHigh", "88", CFG, 50, 99)
numInput(cFish, "Tension: hold reel again at %", "tensionLow", "72", CFG, 10, 90)

local cSell = Main:AddCard({ Title = "Auto Sell", Icon = "coins", Column = 2 })
cSell:Toggle({ Title = "Auto Sell Fish", Desc = "Teleport ke kotak jual, Sell(), lalu balik ke posisi awal", id = "rb_sell",
    Callback = function(v) SELL.enabled = v; nextSell = 0; N("Auto Sell", v and "ON" or "OFF", v and "#50C864" or "#DC3232") end })
numInput(cSell, "Sell when fish >=", "every", "10", SELL, 1, 200)
cSell:Button({ Title = "Sell all now", Text = "Sell now", Callback = function()
    if hold then N("Sell", "masih sibuk", "#DC3232"); return end
    hold = true
    task.spawn(function()
        local t0 = os.clock()
        while pescando() and os.clock() - t0 < 8 do
            pcall(function() Rem.ReelIn:FireServer() end)
            releaseAll()
            task.wait(0.5)
        end
        local before = S.fishCount
        local ok, res = pcall(sellTrip, run)
        hold = false
        local sold = ok and res
        N("Sell", sold and ("terjual " .. before .. " ikan") or "tidak ada yang terjual", sold and "#50C864" or "#DC3232")
    end)
end })

local cStat = Main:AddCard({ Title = "Status", Icon = "activity", Column = 2 })
local stLbl = cStat:Label({ Text = "-", Size = 11, Color = "Text" })
task.spawn(function()
    while W.Alive do
        task.wait(0.3)
        pcall(function()
            stLbl:SetText("Status: " .. stats.status ..
                "\nMode: " .. (MOBILE and "HP" or "PC") ..
                "\nCasts: " .. stats.casts .. "   Fish: " .. stats.fish .. "   Fail: " .. stats.fail ..
                "\nFish in bag: " .. S.fishCount .. "   Sold: " .. stats.sold .. "x")
        end)
    end
end)
W:OnUnload(function() run += 1; releaseAll() end)

for _, step in ipairs({
    function() W:BuildPlayer(PlayerPage) end,
    function() W:BuildHome({ Game = "Ribeira Fishing", Version = "v2.2" }, HomePage) end,
}) do
    local ok, err = pcall(step)
    if not ok then warn("[Sevoice] UI error: " .. tostring(err)); N("UI error", tostring(err), "#DC3232", 10) end
end

W:SelectPage("Main")
W:Ready()
W:OnBooted(function() N("Sevoice", "Ribeira Fishing v2.2 loaded  ·  RCtrl to toggle", "#50C864", 4) end)
