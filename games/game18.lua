-- Sevoice | Ribeira Fishing - Auto Fish (mobile UI driven)
-- Flow (from logs):
--   hold Lancar -> release at power -> Cast(target, power, guid)      [client sends]
--   lure works (TrabalharIsca tap / Recolher reel) -> S2C Bite(...)   [fight starts automatically]
--   hold Recolher, keep tension < ~90% -> client sends FightProgress + Landed itself
--   S2C Caught(..., guid) -> client opens choice UI -> EscolhaCaptura(guid, "keep")
--   Sell:FireServer() = sell all
-- Input is done by pressing the real on-screen buttons (ControlesRibeira.*) with VirtualInputManager.
local BASE = "https://raw.githubusercontent.com/katssV7/Test/refs/heads/main/"
local UI = loadstring(game:HttpGet(BASE .. "ui.lua"))()

local W = UI:CreateWindow({
    Title     = "Sevoice",
    Version   = "v1.0",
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

-- ===== CONFIG =====
local CFG = {
    castPower   = 100,     -- release Lancar when power % >= this
    tensionHigh = 88,     -- let go of Recolher when tension >= this
    tensionLow  = 72,     -- hold Recolher again when tension <= this
    twitchGap   = 1.2,    -- seconds between TrabalharIsca taps while waiting
    reelEvery   = 2.5,    -- seconds between short Recolher pulses while waiting
    reelPulse   = 0.25,
    biteTimeout = 45,
    castGap     = 0.8,
}
local SELL = { enabled = false, every = 10 }
local stats = { casts = 0, fish = 0, fail = 0, sold = 0, status = "idle" }
local run, running = 0, false
local S = { bite = false, caught = nil, choice = nil, castOk = false, fishCount = 0, last = "" }

-- ===== server events =====
Rem.Bite.OnClientEvent:Connect(function(name, weight) S.bite = true; S.last = tostring(name) .. " " .. tostring(weight) end)
Rem.Caught.OnClientEvent:Connect(function(_, _, _, _, _, guid) S.caught = guid; stats.fish += 1 end)
Rem.EscolhaCaptura.OnClientEvent:Connect(function(guid) S.choice = guid end)
Rem.Cast.OnClientEvent:Connect(function() S.castOk = true end)
Rem.Data.OnClientEvent:Connect(function(d)
    if type(d) == "table" and type(d.Fish) == "table" then S.fishCount = #d.Fish end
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
local function ctl(name) return node("ControlesRibeira", name) end

-- press / release a real on-screen button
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
local function restoreTouch()   -- mouse events make Roblox think PC input; this brings the mobile stick back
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

-- ===== sell =====
local function sellAll(id)
    stats.status = "selling"
    local before = S.fishCount
    Rem.Sell:FireServer()
    local t0 = os.clock()
    while os.clock() - t0 < 3 do
        if S.fishCount < before then stats.sold += 1; return true end
        if not wait(id, 0.1) then return false end
    end
    return false
end

-- ===== one fishing cycle =====
local nextSell = 0
local function cycle(id)
    if SELL.enabled and os.clock() >= nextSell and S.fishCount >= SELL.every then
        if not sellAll(id) then nextSell = os.clock() + 20; stats.status = "sell failed (maybe must be near the shop)" end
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
    if not (S.castOk or pescando()) then stats.status = "cast not accepted (aim at water)"; stats.fail += 1; wait(id, 1.5); return end

    -- 2. wait for bite, working the lure
    stats.status = "waiting for bite"
    local tw, lastTw, lastReel = os.clock(), 0, os.clock()
    while not S.bite do
        if not alive(id) then return end
        if os.clock() - tw > CFG.biteTimeout then break end
        if not pescando() and os.clock() - tw > 2 then break end   -- lure already retrieved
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

    -- 3. fight: hold Recolher, keep tension in band
    stats.status = "fight: " .. S.last
    local tf = os.clock()
    local rb = ctl("Recolher")
    while not S.caught and os.clock() - tf < 90 do
        if not alive(id) then releaseAll(); return end
        local t = tension()
        if t then
            if t >= CFG.tensionHigh then up(rb)
            elseif t <= CFG.tensionLow then down(rb) end
        else
            down(rb)
        end
        if not pescando() and os.clock() - tf > 3 and not S.caught then break end   -- line lost
        RunService.Heartbeat:Wait()
    end
    releaseAll()
    if not S.caught then stats.status = "fish lost"; stats.fail += 1; wait(id, 2); return end

    -- 4. keep the fish (client opens the choice UI ~1.7s after Caught)
    stats.status = "keeping fish"
    local guid = S.caught
    local hud = node("PescaHUD")
    local t2 = os.clock()
    while not (hud and hud:GetAttribute("EscolhaCapturaAberta")) and os.clock() - t2 < 4 do
        task.wait(0.05); if not alive(id) then return end
    end
    if not wait(id, 0.6) then return end
    Rem.EscolhaCaptura:FireServer(guid, "keep")
    local t3 = os.clock()
    while S.choice ~= guid and os.clock() - t3 < 4 do task.wait(0.05); if not alive(id) then return end end
    stats.status = "caught " .. S.last
    wait(id, 1.8 + CFG.castGap)   -- client re-equips the rod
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
local PlayerPage = W:AddPage({ Name = "Player", Icon = "user" })

local cFish = Main:AddCard({ Title = "Auto Fishing", Icon = "fish", Column = 1 })
cFish:Toggle({ Title = "Auto Fish", Desc = "Face the water first. Cast, bite, fight, keep.", id = "rb_auto",
    Callback = function(v)
        if v then start() else stop() end
        N("Auto Fish", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end })
local function numInput(card, title, key, ph, tbl, lo, hi)
    local function set(v)
        local n = tonumber(v)
        if n then tbl[key] = math.clamp(n, lo, hi) end
    end
    card:Input({ Title = title, Value = tostring(tbl[key]), Placeholder = ph, ButtonText = "Set", id = "rb_" .. key,
        Callback = set, OnButton = set })
end
numInput(cFish, "Cast power % (release at)", "castPower", "90", CFG, 30, 100)
numInput(cFish, "Tension: release reel at %", "tensionHigh", "88", CFG, 50, 99)
numInput(cFish, "Tension: hold reel again at %", "tensionLow", "72", CFG, 10, 90)

local cSell = Main:AddCard({ Title = "Auto Sell", Icon = "coins", Column = 2 })
cSell:Toggle({ Title = "Auto Sell Fish", Desc = "Sell(): sell all when the bag has N fish", id = "rb_sell",
    Callback = function(v) SELL.enabled = v; nextSell = 0; N("Auto Sell", v and "ON" or "OFF", v and "#50C864" or "#DC3232") end })
numInput(cSell, "Sell when fish >=", "every", "10", SELL, 1, 200)
cSell:Button({ Title = "Sell all now", Text = "Sell now", Callback = function()
    task.spawn(function()
        local before = S.fishCount
        Rem.Sell:FireServer()
        task.wait(1.5)
        N("Sell", S.fishCount < before and "sold" or "nothing sold (go near the shop?)", S.fishCount < before and "#50C864" or "#DC3232")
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
                "\nFish in bag: " .. S.fishCount .. "   Sold: " .. stats.sold .. "x")
        end)
    end
end)
W:OnUnload(function() run += 1; releaseAll() end)

for _, step in ipairs({
    function() W:BuildPlayer(PlayerPage) end,
    function() W:BuildHome({ Game = "Ribeira Fishing", Version = "v1.0" }, HomePage) end,
}) do
    local ok, err = pcall(step)
    if not ok then warn("[Sevoice] UI error: " .. tostring(err)); N("UI error", tostring(err), "#DC3232", 10) end
end

W:SelectPage("Main")
W:Ready()
W:OnBooted(function() N("Sevoice", "Ribeira Fishing loaded  ·  RCtrl to toggle", "#50C864", 4) end)
