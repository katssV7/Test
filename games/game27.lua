-- Sevoice | game27 - Auto Fish (lempar tarik) + Auto Sell + Custom Name / Fake Avatar / Player Teleport
-- PlaceId 137921740887571. Alur asli game (dari dump):
--   FishRequest -> server: FishingStarted -> FishCast(power 0..100) -> server tunggu ikan (di rekaman 4.7-9.7 dtk)
--   -> server: FishingMinigameStart -> FishCaught -> server: FishResult(nama, rarity, ...) + FishingFinished
-- Jual: ProximityPrompt Workspace.NPC.SellNPC.SellPart.SellAllPrompt
local BASE = "https://raw.githubusercontent.com/katssV7/Test/refs/heads/main/"
local UI = loadstring(game:HttpGet(BASE .. "ui.lua"))()

local W = UI:CreateWindow({
    Title     = "Sevoice",
    Version   = "v1.0",
    Game      = "Fishing",
    Folder    = "Sevoice/Game27",
    ToggleKey = Enum.KeyCode.RightControl,
})
local function N(title, desc, color, dur)
    W:Notify({ Title = title, Desc = desc or "", Color = color or "#6495ED", Duration = dur or 3 })
end

local Players, RS = game:GetService("Players"), game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer

-- ===== remotes =====
local Remotes = RS:WaitForChild("Remotes")
local R = {}
for _, n in ipairs({ "FishRequest", "FishCast", "FishCaught", "FishEscaped",
    "FishingStarted", "FishingMinigameStart", "FishResult", "FishingFinished" }) do
    R[n] = Remotes:WaitForChild(n)
end

local ROD_NAMES = { Wood = true, WoodenRod = true }
pcall(function()
    for name in pairs(require(RS:WaitForChild("Modules"):WaitForChild("RodData"))) do ROD_NAMES[name] = true end
end)

-- ===== config =====
local CFG = {
    castDelay = 0.2,   -- jeda dari FishingStarted ke lempar
    power     = 100,   -- 100 = PERFECT
    turbo     = true,  -- coba tarik langsung setelah lempar (tanpa nunggu gigitan)
    turboWait = 0.3,
    reelDelay = 0.1,   -- jeda dari gigitan ke tarik
    gap       = 0.3,   -- jeda antar tangkapan
}
local SELL = { enabled = false, every = 20, keepRare = true }
local RARE = { Mythic = true, Secret = true, Limited = true }
local stats = { status = "idle", caught = 0, fail = 0, sold = 0, last = "-", cycle = 0, turbo = "belum dicoba" }
local rarity = {}
local run, running = 0, false
local sinceSell, holdSell, selling, sellRequested = 0, false, false, false
local turboMiss, turboDead = 0, false

-- ===== helpers =====
local function alive(id) return run == id end
local function wait(id, t)
    local t0 = os.clock()
    while os.clock() - t0 < t do task.wait(); if not alive(id) then return false end end
    return alive(id)
end
local function char() return LP.Character end
local function hrp() local c = char(); return c and c:FindFirstChild("HumanoidRootPart") end
local function humanoid() local c = char(); return c and c:FindFirstChildOfClass("Humanoid") end

local function isRod(t)
    return t:IsA("Tool") and (ROD_NAMES[t.Name] or t.Name:lower():find("rod") ~= nil)
end
local function rodTool()
    local c = char()
    if not c then return nil end
    for _, t in ipairs(c:GetChildren()) do if isRod(t) then return t end end
end
local function ensureRod()
    local r = rodTool()
    if r then return r end
    local hum = humanoid()
    if not hum then return nil end
    for _, t in ipairs(LP.Backpack:GetChildren()) do
        if isRod(t) then hum:UnequipTools(); hum:EquipTool(t); task.wait(0.3); return rodTool() end
    end
end

-- ===== event server (pakai penghitung supaya balasan cepat tidak terlewat) =====
local seq = { started = 0, bite = 0, result = 0, finished = 0 }
local function listen(remote, fn) W.Conns[#W.Conns + 1] = remote.OnClientEvent:Connect(fn) end
listen(R.FishingStarted, function() seq.started += 1 end)
listen(R.FishingMinigameStart, function() seq.bite += 1 end)
listen(R.FishingFinished, function() seq.finished += 1 end)
listen(R.FishResult, function(name, rar)
    seq.result += 1
    stats.caught += 1
    sinceSell += 1
    stats.last = tostring(name) .. " (" .. tostring(rar) .. ")"
    rarity[tostring(rar)] = (rarity[tostring(rar)] or 0) + 1
    if RARE[rar] then
        N("Dapet " .. tostring(rar), tostring(name), "#FFD700", 6)
        if SELL.keepRare then holdSell = true end
    end
end)

local function waitFor(id, timeout, cond)
    local t0 = os.clock()
    while os.clock() - t0 < timeout do
        if not alive(id) then return false end
        if cond() then return true end
        task.wait()
    end
    return false
end

-- ===== satu tangkapan =====
local function catchOne(id)
    if not ensureRod() then stats.status = "rod tidak ketemu"; wait(id, 1); return end
    local t0 = os.clock()

    local s0 = seq.started
    stats.status = "minta lempar"
    R.FishRequest:FireServer()
    if not waitFor(id, 2.5, function() return seq.started > s0 end) then
        if alive(id) then
            stats.status = "server tidak balas, berdiri di area mancing"
            R.FishEscaped:FireServer()   -- bersihkan sisa lemparan sebelumnya
            wait(id, 1)
        end
        return
    end
    if not wait(id, CFG.castDelay) then return end

    local b0, r0, f0 = seq.bite, seq.result, seq.finished
    local function done() return seq.result > r0 or seq.finished > f0 end
    stats.status = "lempar"
    R.FishCast:FireServer(CFG.power)

    local tried = CFG.turbo and not turboDead
    if tried then
        if not wait(id, CFG.turboWait) then return end
        if seq.bite == b0 and not done() then R.FishCaught:FireServer() end
    end

    stats.status = "nunggu gigitan"
    if not waitFor(id, 30, function() return seq.bite > b0 or done() end) then
        if alive(id) then stats.fail += 1; R.FishEscaped:FireServer() end
        return
    end

    local instant = seq.bite == b0 and seq.result > r0
    if not done() then
        if not wait(id, CFG.reelDelay) then return end
        stats.status = "tarik"
        -- ulangi kalau server punya waktu tarik minimal
        for _ = 1, 12 do
            R.FishCaught:FireServer()
            if waitFor(id, 0.45, done) or not alive(id) then break end
        end
    end
    waitFor(id, 1, function() return seq.finished > f0 end)
    if not alive(id) then return end

    if seq.result > r0 then stats.cycle = os.clock() - t0 else stats.fail += 1; R.FishEscaped:FireServer() end

    if tried then
        if instant then
            turboMiss = 0; stats.turbo = "tembus"
        else
            turboMiss += 1
            stats.turbo = "tidak tembus " .. turboMiss .. "x"
            if turboMiss >= 3 then
                turboDead = true
                stats.turbo = "ditolak server, pakai mode normal"
                N("Turbo", "Server tetap nunggu gigitan. Lanjut mode normal.", "#FFA500", 5)
            end
        end
    end
end

-- ===== jual =====
local sellPos
local function sellPrompt()
    local npc = workspace:FindFirstChild("NPC")
    local s = npc and npc:FindFirstChild("SellNPC")
    local part = s and s:FindFirstChild("SellPart")
    if part then sellPos = part.CFrame end
    return part and part:FindFirstChild("SellAllPrompt")
end
sellPrompt()

local function money()
    local ls = LP:FindFirstChild("leaderstats")
    local m = ls and ls:FindFirstChild("Money")
    return m and m.Value
end

local function sellNow()
    if selling then return end
    local root, hum = hrp(), humanoid()
    local prompt = sellPrompt()
    if not (root and hum and sellPos) then
        N("Sell", "NPC sell belum ter-load, deketin sekali dulu", "#DC3232", 5); return
    end
    selling = true
    local back, before = root.CFrame, money()
    local ok, err = pcall(function()
        hum:UnequipTools()
        root.CFrame = sellPos * CFrame.new(0, 3, 0)
        root.AssemblyLinearVelocity = Vector3.zero
        local t0 = os.clock()
        repeat task.wait(0.1); prompt = sellPrompt() until prompt or os.clock() - t0 > 3
        assert(prompt, "SellAllPrompt tidak ketemu")
        task.wait(0.5)
        if fireproximityprompt then
            fireproximityprompt(prompt)
        else
            prompt:InputHoldBegin(); task.wait(prompt.HoldDuration + 0.1); prompt:InputHoldEnd()
        end
        t0 = os.clock()
        repeat task.wait(0.1) until money() ~= before or os.clock() - t0 > 2
    end)
    if root.Parent then root.CFrame = back; root.AssemblyLinearVelocity = Vector3.zero end
    task.wait(0.5)
    selling = false
    sinceSell = 0
    if ok and money() ~= before then
        stats.sold += 1
        N("Sell", "Terjual. Money: " .. tostring(money()), "#50C864")
    else
        N("Sell", ok and "Money tidak berubah (inventory kosong / prompt ditolak)" or tostring(err):sub(1, 80), "#DC3232", 5)
    end
end

-- ===== loop fishing =====
local warnedHold = false
local function start()
    if running then return end
    running = true
    run += 1
    local id = run
    turboMiss, turboDead = 0, false
    task.spawn(function()
        while alive(id) and W.Alive do
            local due = SELL.enabled and sinceSell >= SELL.every
            if due and holdSell then
                if not warnedHold then
                    warnedHold = true
                    N("Auto Sell ditahan", "Ada ikan rare. Amankan dulu, lalu klik Jual semua.", "#FFA500", 10)
                end
                due = false
            end
            if sellRequested or due then
                sellRequested = false
                stats.status = "jual"
                sellNow()
            else
                local ok, err = pcall(catchOne, id)
                if not ok then warn("[fish] " .. tostring(err)); wait(id, 1) end
                wait(id, CFG.gap)
            end
        end
    end)
end
local function stop()
    if not running then return end
    running = false
    run += 1
    stats.status = "idle"
    R.FishEscaped:FireServer()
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

-- ===== UI =====
local HomePage   = W:AddPage({ Name = "Home", Icon = "house" })
local Main       = W:AddPage({ Name = "Main", Icon = "fish" })
local VisualPage = W:AddPage({ Name = "Visual", Icon = "eye" })
local PlayerPage = W:AddPage({ Name = "Player", Icon = "user" })

local function numInput(card, title, key, ph, tbl, lo, hi)
    local function set(v)
        local n = tonumber((tostring(v):gsub(",", ".")))
        if n then tbl[key] = math.clamp(n, lo, hi) end
    end
    card:Input({ Title = title, Value = tostring(tbl[key]), Placeholder = ph, ButtonText = "Set", id = "g27_" .. key,
        Callback = set, OnButton = set })
end

local cFish = Main:AddCard({ Title = "Fast Fishing", Icon = "fish", Column = 1 })
cFish:Toggle({ Title = "Auto Fish (Lempar Tarik)", Desc = "Berdiri di area mancing, rod dipasang otomatis", id = "g27_auto",
    Callback = function(v)
        if v then start() else stop() end
        N("Auto Fish", v and "ON" or "OFF", v and "#50C864" or "#DC3232")
    end })
cFish:Toggle({ Title = "Turbo (coba skip nunggu)", Desc = "Kalau server nolak 3x, otomatis balik normal", Value = true, id = "g27_turbo",
    Callback = function(v) CFG.turbo = v; turboMiss, turboDead = 0, false end })
numInput(cFish, "Jeda sebelum lempar (dtk)", "castDelay", "0.2", CFG, 0, 3)
numInput(cFish, "Delay tarik setelah gigit (dtk)", "reelDelay", "0.1", CFG, 0, 6)
numInput(cFish, "Jeda antar tangkapan (dtk)", "gap", "0.3", CFG, 0, 5)

local cSell = Main:AddCard({ Title = "Auto Sell", Icon = "coins", Column = 2 })
cSell:Toggle({ Title = "Auto Sell", Desc = "Teleport ke NPC, Sell All, balik lagi", id = "g27_sell",
    Callback = function(v) SELL.enabled = v; N("Auto Sell", v and "ON" or "OFF", v and "#50C864" or "#DC3232") end })
numInput(cSell, "Jual tiap N ikan", "every", "20", SELL, 1, 500)
cSell:Toggle({ Title = "Tahan kalau dapet rare", Desc = "Mythic / Secret / Limited: auto sell berhenti dulu", Value = true, id = "g27_keeprare",
    Callback = function(v) SELL.keepRare = v; if not v then holdSell, warnedHold = false, false end end })
cSell:Button({ Title = "Jual semua sekarang", Text = "Sell", Callback = function()
    holdSell, warnedHold = false, false
    if running then sellRequested = true; N("Sell", "Dijual setelah tangkapan ini") else task.spawn(sellNow) end
end })

local cStat = Main:AddCard({ Title = "Status", Icon = "activity", Column = 2 })
local stLbl = cStat:Label({ Text = "-", Size = 11, Color = "Text" })
task.spawn(function()
    while W.Alive do
        task.wait(0.3)
        pcall(function()
            local parts = {}
            for _, r in ipairs({ "Common", "Rare", "Epic", "Legendary", "Mythic", "Secret", "Limited" }) do
                if rarity[r] then parts[#parts + 1] = r .. " " .. rarity[r] end
            end
            stLbl:SetText("Status: " .. stats.status ..
                "\nDapet: " .. stats.caught .. "   Gagal: " .. stats.fail .. "   Jual: " .. stats.sold .. "x" ..
                "\nTerakhir: " .. stats.last ..
                "\nSatu putaran: " .. string.format("%.1f", stats.cycle) .. "s   Turbo: " .. stats.turbo ..
                "\n" .. table.concat(parts, "  "))
        end)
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
    stop()
    NameTag.set(false)
    Avatar.set(false)
end)

for _, step in ipairs({
    function() W:BuildPlayer(PlayerPage) end,
    buildPlayerTeleport,
    function() W:BuildHome({ Game = "Fishing", Version = "v1.0" }, HomePage) end,
}) do
    local ok, err = pcall(step)
    if not ok then warn("[Sevoice] UI error: " .. tostring(err)); N("UI error", tostring(err), "#DC3232", 10) end
end

W:SelectPage("Main")
W:Ready()
W:OnBooted(function() N("Sevoice", "game27 loaded  ·  RCtrl to toggle", "#50C864", 4) end)
