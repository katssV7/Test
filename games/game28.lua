-- Sevoice | Fish It (PlaceId 137126475912643) - Blatant Fishing + Calibration tests
-- Flow copied from the game's FishingController / remote log (nothing guessed):
--   RF/ChargeFishingRod(nil, nil, nil, serverTime)
--   RF/RequestFishingMinigameStarted(waterY, power, serverTime)   -> returns (ok, data{SelectedRarity,...})
--   (natural play: ~4.6 s until the bite, then the minigame clicks fill a bar)   -> RE/FishingCompleted() with NO arguments
--   server: RE/FishCaught, RE/CaughtFishVisual, RE/BaitDestroyed, RE/FishingStopped
-- The server rolls the fish, and its timing rules are NOT visible in the dump. So this script does not assume them:
--   "Run delay test"  finds the shortest wait between Request and Completed that the server still pays out.
--   "Run speed test"  finds the shortest gap between casts the server still pays out.
--   The blatant loop then uses those two numbers (you can also type them by hand).
-- Animations / sounds: cast animation + cast sound + bite sound are played here (we bypass the charge UI);
--   the success animation + success sound are played by the game itself when the server sends RE/FishCaught.
local BASE = "https://raw.githubusercontent.com/katssV7/Test/refs/heads/main/"
local UI = loadstring(game:HttpGet(BASE .. "ui.lua"))()

local W = UI:CreateWindow({
    Title     = "Sevoice",
    Version   = "v1.0",
    Game      = "Fish It",
    Folder    = "Sevoice/FishItBlatant",
    ToggleKey = Enum.KeyCode.RightControl,
})
local function N(title, desc, color, dur)
    W:Notify({ Title = title, Desc = desc or "", Color = color or "#6495ED", Duration = dur or 3 })
end

local Players, RS = game:GetService("Players"), game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer

-- ===== remotes (sleitnick Net: the remote instances are literally named "RF/..." / "RE/...") =====
local remoteCache = {}
local function remote(name)
    local r = remoteCache[name]
    if r and r.Parent then return r end
    for _, d in ipairs(RS:GetDescendants()) do
        if d.Name == name and (d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent")) then
            remoteCache[name] = d
            return d
        end
    end
end
local function req(path)   -- require a module by path below ReplicatedStorage, nil when missing
    local ok, res = pcall(function()
        local cur = RS
        for part in path:gmatch("[^%.]+") do cur = cur:WaitForChild(part, 10) end
        return require(cur)
    end)
    return ok and res or nil
end
local Constants = req("Shared.Constants")
local RaycastUtility = req("Shared.RaycastUtility")
local Soundbook = req("Shared.Soundbook")
local AnimationController = req("Controllers.AnimationController")
local Replion = req("Packages.Replion")

local function timeNow() return workspace:GetServerTimeNow() end

-- ===== settings =====
local CFG = {
    delay = 0.6,        -- seconds between "Request accepted" and FishingCompleted  (natural play ~6.5)
    gap = 1.0,          -- seconds between the end of one cast and the next cast
    workers = 1,        -- parallel cast loops (experimental: the server may keep only one active cast per player)
    waitPower = false,  -- wait until the charge power is high (more luck) before sending the request
    minPower = 0.9,
    castAnim = true, castSound = true, biteSound = true,
    sellAt = 0,         -- 0 = off; otherwise sell when the bag holds this many items
}
local stats = { cycles = 0, caught = 0, fail = 0, refused = 0, status = "idle", last = "-", rod = nil, sold = 0 }
local run = 0                          -- bumped to cancel every loop
local caughtTimes = {}                 -- timestamps of RE/FishCaught (for fish/sec)
local caughtCounter = 0

local function alive(id) return run == id and W.Alive end
local function nap(t, id)              -- cancellable sleep
    if t <= 0 then return alive(id) end
    local t0 = os.clock()
    while os.clock() - t0 < t do
        if not alive(id) then return false end
        task.wait()
    end
    return alive(id)
end

-- ===== server -> client listeners =====
do
    local rc = remote("RE/FishCaught")
    if rc then
        W.Conns[#W.Conns + 1] = rc.OnClientEvent:Connect(function()
            caughtCounter += 1
            stats.caught += 1
            caughtTimes[#caughtTimes + 1] = os.clock()
        end)
    end
    local bc = remote("RE/BaitCastVisual")   -- args: player, { RodName = ... }  (used to pick the right cast sound)
    if bc then
        W.Conns[#W.Conns + 1] = bc.OnClientEvent:Connect(function(plr, info)
            if plr == LP and type(info) == "table" and info.RodName then stats.rod = info.RodName end
        end)
    end
end
local function perSecond()
    local now, n = os.clock(), 0
    for i = #caughtTimes, 1, -1 do
        if now - caughtTimes[i] <= 10 then n += 1 else table.remove(caughtTimes, i) end
    end
    return n / 10
end

-- ===== animation / sound (copied from the game's own cast code) =====
local fxLast = {}
local function fxReady(key, gap)
    local t = os.clock()
    if fxLast[key] and t - fxLast[key] < gap then return false end
    fxLast[key] = t
    return true
end
local function playSound(name, vol)
    if not Soundbook then return end
    pcall(function()
        local s = Soundbook.Sounds[name]
        if s then
            local inst = s:Play()
            if inst and vol then inst.Volume = vol end
        end
    end)
end
local function fxCharge()
    if CFG.castAnim and AnimationController and fxReady("charge", 0.4) then
        pcall(function()
            AnimationController:StopAnimation("EquipIdle")
            AnimationController:PlayAnimation("StartRodCharge")
        end)
    end
end
local function fxThrow()
    if CFG.castAnim and AnimationController and fxReady("throw", 0.4) then
        pcall(function()
            AnimationController:DestroyActiveAnimationTracks()
            AnimationController:PlayAnimation("RodThrow")
        end)
    end
    if CFG.castSound and Soundbook and fxReady("throwsnd", 0.25) then
        local rodSound = stats.rod and Soundbook.Sounds[stats.rod]
        playSound(rodSound and stats.rod or "ThrowCast", 0.5 + math.random() * 0.75)
    end
end
local function fxBite(data)
    if CFG.castAnim and AnimationController and fxReady("reel", 0.4) then
        pcall(function()
            if not AnimationController:IsDisabled("ReelStart") then
                AnimationController:DestroyActiveAnimationTracks()
                AnimationController:PlayAnimation("ReelStart")
            end
        end)
    end
    if CFG.biteSound and fxReady("bitesnd", 0.25) then
        local rar = type(data) == "table" and tonumber(data.SelectedRarity) or 1
        playSound(rar <= 0.01 and "RareExclaim" or "Exclaim")
    end
end

-- ===== one fishing cycle =====
local function invoke(rf, timeout, ...)   -- InvokeServer with a timeout; returns done, ok, a, b
    local args = table.pack(...)
    local done, okc, ra, rb = false, false, nil, nil
    task.spawn(function()
        local ok, a, b = pcall(function() return rf:InvokeServer(table.unpack(args, 1, args.n)) end)
        okc, ra, rb, done = ok, a, b, true
    end)
    local t0 = os.clock()
    while not done and os.clock() - t0 < timeout do task.wait() end
    return done, okc, ra, rb
end

local function waterY(power)   -- same raycast as FishingController.SendFishingRequestToServer
    local char = LP.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not (hrp and Constants and RaycastUtility) then return nil, "character/modules not ready" end
    local cf = hrp.CFrame
    local from = cf.Position + cf.LookVector * (power * 15 + 10)
    local params = RaycastParams.new()
    params.IgnoreWater = true
    params.RespectCanCollide = false
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = RaycastUtility:getFilteredTargets(LP)
    local hit = workspace:Raycast(from, Vector3.new(0, -Constants.FishingDistance, 0), params)
    if not hit then return nil, "no ground/water below the cast point (face the water)" end
    return hit.Position.Y
end

-- returns: ok (request accepted), reason, caught (server paid a fish within the timeout)
local function cycle(id, delay)
    local charge, request, done = remote("RF/ChargeFishingRod"), remote("RF/RequestFishingMinigameStarted"), remote("RE/FishingCompleted")
    if not (charge and request and done) then return false, "remotes not found" end
    stats.cycles += 1

    fxCharge()
    local ts = timeNow()
    local okDone, okCall, accepted = invoke(charge, 5, nil, nil, nil, ts)
    if not alive(id) then return false, "cancelled" end
    if not (okDone and okCall and accepted) then
        stats.refused += 1
        return false, "charge refused (equip a rod, not in water/cooldown?)"
    end

    -- power: same function the game uses (oscillates with time since the charge started)
    local power = 1
    if Constants and Constants.GetPower then
        local t0 = os.clock()
        repeat
            local okP, p = pcall(function() return Constants:GetPower(ts) end)
            power = okP and tonumber(p) or 1
            if not CFG.waitPower or power >= CFG.minPower or os.clock() - t0 > 1.5 then break end
            task.wait()
        until not alive(id)
    end
    if not alive(id) then return false, "cancelled" end

    local y, why = waterY(power)
    if not y then
        local cancel = remote("RF/CancelFishingInputs")
        if cancel then invoke(cancel, 3) end
        return false, why
    end

    fxThrow()
    local before = caughtCounter
    local okD, okC, ok2, data = invoke(request, 5, y, power, timeNow())
    if not alive(id) then return false, "cancelled" end
    if not (okD and okC and ok2) then
        stats.refused += 1
        local cancel = remote("RF/CancelFishingInputs")
        if cancel then invoke(cancel, 3) end
        return false, "request refused: " .. tostring(type(data) == "string" and data or "server said no")
    end
    fxBite(data)

    if not nap(delay, id) then return false, "cancelled" end
    pcall(function() done:FireServer() end)

    -- wait for the server's answer (FishCaught) so callers know if this cycle was paid
    local t0 = os.clock()
    while os.clock() - t0 < 2.2 and caughtCounter == before do
        if not alive(id) then return true, "cancelled", false end
        task.wait()
    end
    local caught = caughtCounter > before
    if not caught then stats.fail += 1 end
    return true, caught and "caught" or "no fish paid (too fast?)", caught
end

-- ===== blatant loop =====
local Blatant = { on = false }
function Blatant.start()
    run += 1
    local id = run
    Blatant.on = true
    for i = 1, math.clamp(math.floor(CFG.workers), 1, 5) do
        task.spawn(function()
            if not nap((i - 1) * 0.15, id) then return end
            while alive(id) do
                stats.status = "fishing"
                local ok, reason = cycle(id, CFG.delay)
                stats.last = tostring(reason)
                if not ok then
                    stats.status = "blocked: " .. tostring(reason)
                    if not nap(1.5, id) then return end
                end
                if not nap(CFG.gap, id) then return end
            end
        end)
    end
end
function Blatant.stop()
    run += 1
    Blatant.on = false
    stats.status = "idle"
end

-- ===== calibration tests =====
local Probe = { running = false, lines = {}, text = "no test yet" }
local function probeLog(line)
    Probe.lines[#Probe.lines + 1] = line
    Probe.text = table.concat(Probe.lines, "\n")
end
local function runProbe(kind)
    if Probe.running then N("Test", "A test is already running", "#DC3232"); return end
    if Blatant.on then N("Test", "Turn Blatant off first", "#DC3232"); return end
    run += 1
    local id = run
    Probe.running = true
    Probe.lines = {}
    task.spawn(function()
        local savedPower = CFG.waitPower
        CFG.waitPower = false
        if kind == "delay" then
            probeLog("DELAY TEST (gap 1.5 s, 3 tries each)")
            local best
            for _, d in ipairs({ 0, 0.25, 0.5, 1, 2, 4, 6.5 }) do
                local paid = 0
                for _ = 1, 3 do
                    if not alive(id) then break end
                    stats.status = "delay test " .. d .. "s"
                    local ok, _, caught = cycle(id, d)
                    if ok and caught then paid += 1 end
                    nap(1.5, id)
                end
                probeLog(string.format("  wait %.2fs : %d/3 paid", d, paid))
                if paid == 3 and not best then best = d end
                if paid == 3 then break end   -- the shortest working delay is enough
            end
            if best then
                CFG.delay = best
                probeLog("=> shortest reliable delay: " .. best .. " s (applied)")
            else
                probeLog("=> no delay was reliably paid. The server probably needs a longer wait (or the rod / spot is wrong).")
            end
        else
            probeLog("SPEED TEST (delay " .. CFG.delay .. " s, 5 casts per gap)")
            local bestGap, bestRate
            for _, g in ipairs({ 1.5, 1.0, 0.7, 0.5, 0.35, 0.25, 0.15 }) do
                if not alive(id) then break end
                local paid, t0 = 0, os.clock()
                for _ = 1, 5 do
                    if not alive(id) then break end
                    stats.status = "speed test gap " .. g .. "s"
                    local ok, _, caught = cycle(id, CFG.delay)
                    if ok and caught then paid += 1 end
                    nap(g, id)
                end
                local rate = paid / math.max(os.clock() - t0, 0.001)
                probeLog(string.format("  gap %.2fs : %d/5 paid  (%.2f fish/s)", g, paid, rate))
                if paid >= 4 and (not bestRate or rate > bestRate) then bestGap, bestRate = g, rate end
                if paid < 3 then break end   -- faster gaps will not work either
            end
            if bestGap then
                CFG.gap = bestGap
                probeLog(string.format("=> best gap: %.2f s (%.2f fish/s) (applied)", bestGap, bestRate))
            else
                probeLog("=> no gap was reliably paid.")
            end
        end
        CFG.waitPower = savedPower
        Probe.running = false
        stats.status = "idle"
        N("Test finished", "See the result box (Copy results to share)", "#50C864", 5)
    end)
end

-- ===== auto sell =====
local function bagCount()
    if not (Replion and Constants and Constants.CountInventorySize) then return nil end
    local okR, rep = pcall(function() return Replion.Client:GetReplion("Data") end)
    if not (okR and rep) then return nil end
    local ok, n = pcall(function() return Constants:CountInventorySize(rep) end)
    return ok and tonumber(n) or nil
end
local function sellNow(manual)
    local rf = remote("RF/SellAllItems")
    if not rf then if manual then N("Sell", "RF/SellAllItems not found", "#DC3232") end; return false end
    local done, okc, a = invoke(rf, 6)
    if done and okc then
        stats.sold += 1
        if manual then N("Sell", "Server answered: " .. tostring(a), "#50C864") end
        return true
    end
    if manual then N("Sell", "No answer (you may need to stand near the fish merchant)", "#DC3232") end
    return false
end
task.spawn(function()
    while W.Alive do
        task.wait(2)
        if CFG.sellAt > 0 and Blatant.on then
            local n = bagCount()
            if n and n >= CFG.sellAt then
                local myRun = run
                stats.status = "selling"
                sellNow(false)
                task.wait(0.5)
                if run == myRun then stats.status = "fishing" end
            end
        end
    end
end)

-- ===== UI =====
local HomePage   = W:AddPage({ Name = "Home", Icon = "house" })
local Main       = W:AddPage({ Name = "Main", Icon = "fish" })
local PlayerPage = W:AddPage({ Name = "Player", Icon = "user" })

local function numInput(card, title, key, ph, lo, hi)
    local function set(v)
        local n = tonumber((tostring(v):gsub(",", ".")))
        if n then CFG[key] = math.clamp(n, lo, hi) end
    end
    return card:Input({ Title = title, Value = tostring(CFG[key]), Placeholder = ph, ButtonText = "Set", id = "fb_" .. key,
        Callback = set, OnButton = set })
end

local cB = Main:AddCard({ Title = "Blatant Fishing", Icon = "zap", Column = 1 })
cB:Toggle({ Title = "Auto Fish Blatant", Desc = "Equip your rod and face the water. Run the two tests first to get safe numbers.", id = "fb_on",
    Callback = function(v)
        if v then Blatant.start() else Blatant.stop() end
        N("Blatant", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end })
numInput(cB, "Wait before catching (s)", "delay", "0.6", 0, 8)
numInput(cB, "Gap between casts (s)", "gap", "1.0", 0, 5)
numInput(cB, "Parallel casts (1-5)", "workers", "1", 1, 5)
cB:Toggle({ Title = "Wait for high power (more luck)", Desc = "Slower: each cast waits until the charge power is above the minimum", id = "fb_power",
    Callback = function(v) CFG.waitPower = v end })
numInput(cB, "Minimum power (0-1)", "minPower", "0.9", 0, 1)

local cF = Main:AddCard({ Title = "Animation & Sound", Icon = "music", Column = 1 })
cF:Toggle({ Title = "Cast animation", Value = true, id = "fb_anim", Callback = function(v) CFG.castAnim = v end })
cF:Toggle({ Title = "Cast sound", Value = true, id = "fb_csnd", Callback = function(v) CFG.castSound = v end })
cF:Toggle({ Title = "Bite sound", Value = true, id = "fb_bsnd", Callback = function(v) CFG.biteSound = v end })
cF:Label({ Text = "Success animation and sound are played by the game itself for every fish the server pays.", Size = 11, Color = "Text" })

local cT = Main:AddCard({ Title = "Calibration", Icon = "flask-conical", Column = 2 })
cT:Label({ Text = "1) Delay test, 2) Speed test. They use real casts (a few fish are caught).", Size = 11, Color = "Text" })
cT:Button({ Title = "Run delay test", Text = "Find shortest wait", Callback = function() runProbe("delay") end })
cT:Button({ Title = "Run speed test", Text = "Find shortest gap", Callback = function() runProbe("speed") end })
cT:Button({ Title = "Stop test", Text = "Stop", Callback = function() run += 1; Probe.running = false; stats.status = "idle" end })
cT:Button({ Title = "Copy results", Text = "Copy", Callback = function()
    if setclipboard then setclipboard(Probe.text); N("Copied", "Test result copied", "#50C864") else N("Copy", "setclipboard not available", "#DC3232") end
end })
local probeLbl = cT:Label({ Text = Probe.text, Size = 11, Color = "Text" })

local cS = Main:AddCard({ Title = "Auto Sell", Icon = "coins", Column = 2 })
numInput(cS, "Sell when the bag has N items (0 = off)", "sellAt", "0", 0, 5000)
cS:Button({ Title = "Sell now", Text = "Sell all", Callback = function() sellNow(true) end })

local cSt = Main:AddCard({ Title = "Status", Icon = "activity", Column = 2 })
local stLbl = cSt:Label({ Text = "-", Size = 11, Color = "Text" })
task.spawn(function()
    while W.Alive do
        task.wait(0.3)
        pcall(function()
            stLbl:SetText("Status: " .. stats.status ..
                "\nCasts: " .. stats.cycles .. "   Fish paid: " .. stats.caught .. "   No fish: " .. stats.fail .. "   Refused: " .. stats.refused ..
                "\nSpeed (10 s): " .. string.format("%.2f", perSecond()) .. " fish/s" ..
                "\nLast: " .. stats.last .. "\nRod: " .. tostring(stats.rod) .. "   Sold: " .. stats.sold .. "x")
            probeLbl:SetText(Probe.text)
        end)
    end
end)

W:OnUnload(function()
    run += 1
    Blatant.on = false
end)

for _, step in ipairs({
    function() W:BuildPlayer(PlayerPage) end,
    function() W:BuildHome({ Game = "Fish It", Version = "v1.0" }, HomePage) end,
}) do
    local ok, err = pcall(step)
    if not ok then warn("[Sevoice] UI error: " .. tostring(err)); N("UI error", tostring(err), "#DC3232", 10) end
end

W:SelectPage("Main")
W:Ready()
W:OnBooted(function() N("Sevoice", "Fish It loaded  ·  RCtrl to toggle", "#50C864", 4) end)
