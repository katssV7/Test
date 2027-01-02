-- Sevoice | Mount Gerimis (game25) - Instant Fishing, Blatant Fishing, Auto Sell, Player
-- Alur game (dari rekaman remote): charge(seed) -> FishingAction "cast" -> server menentukan kapan ikan gigit
-- (atribut FishingState) -> FishingAction "reel". Minigame klik hanya ada di client.
local BASE = "https://raw.githubusercontent.com/katssV7/Test/refs/heads/main/"
local UI = loadstring(game:HttpGet(BASE .. "ui.lua"))()

local W = UI:CreateWindow({
    Title     = "Sevoice",
    Version   = "v1.0",
    Game      = "Mount Gerimis",
    Folder    = "Sevoice/MountGerimis",
    ToggleKey = Enum.KeyCode.RightControl,
})
local function N(title, desc, color, dur)
    W:Notify({ Title = title, Desc = desc or "", Color = color or "#6495ED", Duration = dur or 3 })
end

local Players, RS = game:GetService("Players"), game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer

local function path(...)
    local node = RS
    for _, name in ipairs({ ... }) do
        node = node and node:WaitForChild(name, 10)
    end
    return node
end
local Services = path("_AceliseRemotes", "Services")
local RF = Services and path("_AceliseRemotes", "Services", "Global", "RF", "FishingAction")
local RE_Charge = Services and path("_AceliseRemotes", "Services", "Global", "RE", "FishingActionCharge")
local RE_Data = Services and path("_AceliseRemotes", "Services", "FishingData", "RE", "FishingData_Event")
if not (RF and RE_Charge) then
    N("Sevoice", "Remote mancing tidak ada. Jalankan di map Mount Gerimis.", "#DC3232", 8)
    return
end

local function hrp()
    local c = LP.Character
    return c and c:FindFirstChild("HumanoidRootPart")
end

-- ===== status =====
local stats = { mode = nil, status = "idle", casts = 0, caught = 0, last = "-", sold = 0 }
local CFG = {
    instant = { perfect = true,  reel = 0.2, gap = 0.4 },
    blatant = { perfect = false, reel = 0,   gap = 0.3 },
    early = false,      -- tarik sebelum ikan gigit (uji coba)
    distance = 18,      -- jarak lempar, sama dengan game
}
local SELL = { on = false, every = 20, tier = "<=Legendary", since = 0, busy = false }

-- ===== remote =====
local chargeStart
W.Conns[#W.Conns + 1] = RE_Charge.OnClientEvent:Connect(function(t)
    if type(t) == "number" then chargeStart = t end
end)

local function action(name, arg, timeout)
    local done, a, b = false, nil, nil
    task.spawn(function()
        local ok, r1, r2 = pcall(RF.InvokeServer, RF, name, arg, nil, nil, nil, nil)
        if ok then a, b = r1, r2 end
        done = true
    end)
    local t0 = os.clock()
    while not done and os.clock() - t0 < (timeout or 5) do task.wait() end
    return a, b
end

-- ===== jual =====
local function sellNow(manual)
    if SELL.busy then return end
    SELL.busy = true
    task.spawn(function()
        action("sellpreview", SELL.tier)
        task.wait(0.4)
        action("sell", SELL.tier)
        SELL.since, SELL.busy = 0, false
        stats.sold = stats.sold + 1
        if manual then N("Sell", "Perintah jual " .. SELL.tier .. " terkirim", "#50C864") end
    end)
end

-- server menaikkan "Catches" kalau ikan benar-benar masuk
local lastCatches
if RE_Data then
    W.Conns[#W.Conns + 1] = RE_Data.OnClientEvent:Connect(function(key, value)
        if key == "__batch__" and type(value) == "table" and value.Catches then
            lastCatches = value.Catches
        elseif key == "Catches" and type(value) == "number" then
            local add = lastCatches and math.max(value - lastCatches, 0) or 1
            lastCatches = value
            stats.caught = stats.caught + add
            SELL.since = SELL.since + add
            if SELL.on and SELL.since >= SELL.every then sellNow(false) end
        elseif key == "Items" and type(value) == "table" then
            local item = value[#value]
            if item and item.Key then stats.last = tostring(item.Key) end
        end
    end)
end

-- ===== rod =====
local function isRod(t) return t:IsA("Tool") and t:GetAttribute("FishingRod") ~= nil end
local function ensureRod()
    local c = LP.Character
    local hum = c and c:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return false end
    for _, t in ipairs(c:GetChildren()) do
        if isRod(t) then return true end
    end
    local pack = LP:FindFirstChildOfClass("Backpack")
    for _, t in ipairs(pack and pack:GetChildren() or {}) do
        if isRod(t) then
            hum:EquipTool(t)
            task.wait(0.3)
            return t.Parent == c
        end
    end
    return false
end

local function fishState()
    local a = LP:GetAttribute("FishingState")
    return type(a) == "string" and a or ""
end

-- ===== satu siklus mancing =====
local run, printed = 0, {}
local function alive(id) return run == id and W.Alive end

local function once(id)
    local mode = stats.mode
    local cfg = CFG[mode]
    if not ensureRod() then stats.status = "rod tidak ditemukan"; task.wait(1) return end
    local h = hrp()
    if not h then task.wait(0.5) return end

    if fishState() == "" then
        -- charge: server mengirim balik waktu mulainya
        local seed = math.random(1, 999999)
        chargeStart = nil
        RE_Charge:FireServer(seed)
        local t0 = os.clock()
        while not chargeStart and os.clock() - t0 < 1 do task.wait() end
        if cfg.perfect and chargeStart then
            -- rumus ChargeBar game: tenaga penuh saat waktu = pi / kecepatan
            local speed = (0.4 + Random.new(seed):NextNumber() * 0.6) * 10
            local release = chargeStart + math.pi / speed - LP:GetNetworkPing()
            while alive(id) and workspace:GetServerTimeNow() < release do task.wait() end
        else
            task.wait(0.1)
        end
        if not alive(id) then return end

        local look = h.CFrame.LookVector
        local flat = Vector3.new(look.X, 0, look.Z)
        if flat.Magnitude < 0.01 then return end
        stats.status = "melempar"
        local res = action("cast", h.Position + flat.Unit * CFG.distance)
        if not printed.cast then printed.cast = true; print("[MG] cast ->", res) end

        t0 = os.clock()
        while alive(id) and fishState() == "" and os.clock() - t0 < 2 do task.wait() end
        if fishState() == "" then
            stats.status = "lemparan ditolak, hadap ke air"
            task.wait(1.5)
            return
        end
        stats.casts = stats.casts + 1
    end

    -- tunggu gigit (ditentukan server), lalu tarik
    local t0, lastTry = os.clock(), 0
    while alive(id) and fishState() ~= "" do
        local s = fishState()
        if not printed[s:match("^%a+") or s] then
            printed[s:match("^%a+") or s] = true
            print("[MG] FishingState:", s)
        end
        local bite = s:lower():find("bite", 1, true) ~= nil
        local waited = os.clock() - t0
        stats.status = bite and "menarik" or string.format("menunggu gigit %.1fs", waited)
        -- cadangan: kalau sudah lewat 10 dtk tanpa tanda "bite", tetap coba tarik
        if (bite or (CFG.early and mode == "blatant") or waited > 10) and os.clock() - lastTry >= 0.25 then
            if bite and cfg.reel > 0 then task.wait(cfg.reel) end
            lastTry = os.clock()
            local res = action("reel")
            if not printed.reel then printed.reel = true; print("[MG] reel ->", res) end
        end
        if waited > 25 then
            action("cancel")
            break
        end
        task.wait()
    end
    task.wait(cfg.gap)
end

local function stop()
    run = run + 1
    stats.mode, stats.status = nil, "idle"
    task.spawn(action, "cancel")
end
local function start(mode)
    run = run + 1
    local id = run
    stats.mode, stats.casts, stats.caught = mode, 0, 0
    task.spawn(function()
        while alive(id) do
            local ok, err = pcall(once, id)
            if not ok then stats.status = "error: " .. tostring(err):sub(1, 70); warn("[MG] " .. tostring(err)); task.wait(1) end
            task.wait()
        end
    end)
end

-- ===== UI =====
local HomePage   = W:AddPage({ Name = "Home", Icon = "house" })
local Main       = W:AddPage({ Name = "Main", Icon = "fish" })
local PlayerPage = W:AddPage({ Name = "Player", Icon = "user" })

local instTog, blatTog

local cInst = Main:AddCard({ Title = "Instant Fishing", Icon = "fish", Column = 1 })
instTog = cInst:Toggle({ Title = "Instant Fishing", Desc = "Langsung tarik begitu ikan gigit, tanpa minigame. Hadap ke air", id = "mg_inst",
    Callback = function(v)
        if v then blatTog:Set(false, true); start("instant")
        elseif stats.mode == "instant" then stop() end
        N("Instant Fishing", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end })
cInst:Toggle({ Title = "Lemparan PERFECT", Value = true, id = "mg_perfect",
    Callback = function(v) CFG.instant.perfect = v end })
cInst:Slider({ Title = "Jeda tarik setelah gigit", Min = 0, Max = 3, Value = 0.2, Rounding = 2, id = "mg_reel",
    Callback = function(v) CFG.instant.reel = v end })
cInst:Slider({ Title = "Jeda antar lemparan", Min = 0.25, Max = 3, Value = 0.4, Rounding = 2, id = "mg_gap",
    Callback = function(v) CFG.instant.gap = v end })

local cBlat = Main:AddCard({ Title = "Blatant Fishing", Icon = "zap", Column = 1 })
blatTog = cBlat:Toggle({ Title = "Blatant Fishing", Desc = "Tanpa charge, tarik seketika, langsung lempar lagi", id = "mg_blat",
    Callback = function(v)
        if v then instTog:Set(false, true); start("blatant")
        elseif stats.mode == "blatant" then stop() end
        N("Blatant Fishing", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end })
cBlat:Toggle({ Title = "Tarik sebelum gigit (uji coba)", Desc = "Kalau Dapet jadi 0, matikan lagi", id = "mg_early",
    Callback = function(v) CFG.early = v end })
cBlat:Slider({ Title = "Jeda antar lemparan", Min = 0.1, Max = 2, Value = 0.3, Rounding = 2, id = "mg_bgap",
    Callback = function(v) CFG.blatant.gap = v end })

local cSell = Main:AddCard({ Title = "Auto Sell", Icon = "coins", Column = 2 })
cSell:Toggle({ Title = "Auto Sell", Desc = "Jual tiap N ikan", id = "mg_sell",
    Callback = function(v) SELL.on, SELL.since = v, 0 end })
cSell:Dropdown({ Title = "Jual sampai rarity", List = { "Common", "Rare", "Epic", "Legendary", "Mitos", "Secret" }, Value = "Legendary", id = "mg_tier",
    Callback = function(v)
        if type(v) == "table" then v = v[1] end
        if v then SELL.tier = "<=" .. v end
    end })
cSell:Slider({ Title = "Jual tiap N ikan", Min = 1, Max = 200, Value = 20, Rounding = 0, id = "mg_every",
    Callback = function(v) SELL.every = v end })
cSell:Button({ Title = "Jual sekarang", Text = "Sell", Callback = function() sellNow(true) end })

local cStat = Main:AddCard({ Title = "Status", Icon = "activity", Column = 2 })
local stLbl = cStat:Label({ Text = "-", Size = 11, Color = "Text" })
task.spawn(function()
    while W.Alive do
        task.wait(0.3)
        pcall(function()
            stLbl:SetText(string.format("Mode: %s\nStatus: %s\nLemparan: %d   Dapet: %d\nTerakhir: %s\nJual: %dx",
                stats.mode or "mati", stats.status, stats.casts, stats.caught, stats.last, stats.sold))
        end)
    end
end)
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
    SELL.on = false
    if stats.mode then stop() end
end)

for _, step in ipairs({
    function() W:BuildPlayer(PlayerPage) end,
    buildPlayerTeleport,
    function() W:BuildHome({ Game = "Mount Gerimis", Version = "v1.0" }, HomePage) end,
}) do
    local ok, err = pcall(step)
    if not ok then warn("[Sevoice] UI error: " .. tostring(err)); N("UI error", tostring(err), "#DC3232", 10) end
end

W:SelectPage("Main")
W:Ready()
W:OnBooted(function() N("Sevoice", "Mount Gerimis loaded  ·  RCtrl to toggle", "#50C864", 4) end)
