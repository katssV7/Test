-- Sevoice | DeagleArena
-- ESP + Target Scanner (visual only)
-- Silent aim / raycast redirection / auto-fire sengaja tidak disertakan.

local BASE = "https://raw.githubusercontent.com/katssV7/Test/refs/heads/main/"
local UI = loadstring(game:HttpGet(BASE .. "ui.lua"))()

local W = UI:CreateWindow({
    Title = "Sevoice",
    Version = "v1.0",
    Game = "DeagleArena",
    Folder = "Sevoice/DeagleArena",
    ToggleKey = Enum.KeyCode.RightControl,
})

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local LP = Players.LocalPlayer
local Camera = workspace.CurrentCamera

local CFG = {
    ESP = false,
    Boxes = true,
    Names = true,
    Health = true,
    Distance = true,
    TeamCheck = true,
    Bots = true,
    Players = true,
    MaxDistance = 2000,
    ColorEnemy = Color3.fromRGB(255, 65, 65),
    ColorTeam = Color3.fromRGB(80, 200, 120),
    ColorBot = Color3.fromRGB(255, 190, 60),
}
local alive = true
local objects = {}
local scanText = nil

local function notify(title, desc, color)
    pcall(function()
        W:Notify({Title=title, Desc=desc, Color=color or "#6495ED", Duration=3})
    end)
end

local function getCharacter(model)
    if not model or not model:IsA("Model") then return end
    local hum = model:FindFirstChildOfClass("Humanoid")
    local root = model:FindFirstChild("HumanoidRootPart")
    if hum and root and hum.Health > 0 then
        return hum, root
    end
end

local function isBot(model)
    return model:GetAttribute("IsBot") == true
end

local function isEnemyPlayer(player)
    if player == LP then return false end
    if not CFG.TeamCheck then return true end
    if player.Neutral or LP.Neutral then return true end
    if player.Team == nil or LP.Team == nil then return true end
    return player.Team ~= LP.Team
end

local function collectTargets()
    local out = {}
    local myChar = LP.Character
    local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
    local origin = myRoot and myRoot.Position or Camera.CFrame.Position

    if CFG.Players then
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LP and isEnemyPlayer(p) then
                local c = p.Character
                local h, r = getCharacter(c)
                if h and r then
                    local d = (r.Position - origin).Magnitude
                    if d <= CFG.MaxDistance then
                        table.insert(out, {model=c, hum=h, root=r, name=p.DisplayName, kind="PLAYER", distance=d})
                    end
                end
            end
        end
    end

    if CFG.Bots then
        for _, model in ipairs(workspace:GetChildren()) do
            if model:IsA("Model") and isBot(model) then
                local h, r = getCharacter(model)
                if h and r then
                    local d = (r.Position - origin).Magnitude
                    if d <= CFG.MaxDistance then
                        table.insert(out, {model=model, hum=h, root=r, name=model.Name, kind="BOT", distance=d})
                    end
                end
            end
        end
    end
    table.sort(out, function(a,b) return a.distance < b.distance end)
    return out
end

local function clearObject(model)
    local obj = objects[model]
    if not obj then return end
    pcall(function() obj.highlight:Destroy() end)
    pcall(function() obj.billboard:Destroy() end)
    objects[model] = nil
end

local function makeObject(target)
    clearObject(target.model)
    local h = Instance.new("Highlight")
    h.Name = "SevoiceESP"
    h.Adornee = target.model
    h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    h.FillTransparency = 0.82
    h.OutlineTransparency = 0
    h.Parent = W.ScreenGui or game:GetService("CoreGui")

    local b = Instance.new("BillboardGui")
    b.Name = "SevoiceInfo"
    b.Adornee = target.model:FindFirstChild("Head") or target.root
    b.AlwaysOnTop = true
    b.Size = UDim2.fromOffset(190, 52)
    b.StudsOffset = Vector3.new(0, 2.8, 0)
    b.Parent = h.Parent

    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Size = UDim2.fromScale(1,1)
    label.Font = Enum.Font.GothamBold
    label.TextSize = 12
    label.TextStrokeTransparency = 0.35
    label.TextWrapped = true
    label.Parent = b

    objects[target.model] = {highlight=h, billboard=b, label=label}
    return objects[target.model]
end

local function updateESP()
    local targets = collectTargets()
    local seen = {}
    for _, t in ipairs(targets) do
        seen[t.model] = true
        local obj = objects[t.model] or makeObject(t)
        local color = t.kind == "BOT" and CFG.ColorBot or CFG.ColorEnemy
        obj.highlight.Enabled = CFG.ESP and CFG.Boxes
        obj.highlight.FillColor = color
        obj.highlight.OutlineColor = color
        obj.billboard.Enabled = CFG.ESP and (CFG.Names or CFG.Health or CFG.Distance)
        local lines = {}
        if CFG.Names then table.insert(lines, t.name .. " [" .. t.kind .. "]") end
        if CFG.Health then table.insert(lines, "HP: " .. math.floor(t.hum.Health)) end
        if CFG.Distance then table.insert(lines, math.floor(t.distance) .. " studs") end
        obj.label.Text = table.concat(lines, "\n")
        obj.label.TextColor3 = color
    end
    for model in pairs(objects) do
        if not seen[model] then clearObject(model) end
    end
    return targets
end

local function destroyAll()
    for model in pairs(objects) do clearObject(model) end
end

local pageHome = W:AddPage({Name="Home", Icon="house"})
local pageMain = W:AddPage({Name="Main", Icon="eye"})
local pagePlayer = W:AddPage({Name="Player", Icon="user"})

local espCard = pageMain:AddCard({Title="ESP", Icon="eye", Column=1})
espCard:Toggle({Title="ESP ON/OFF", id="sv_esp", Callback=function(v)
    CFG.ESP = v
    if not v then
        for _, o in pairs(objects) do
            o.highlight.Enabled = false
            o.billboard.Enabled = false
        end
    end
    notify("ESP", v and "ON" or "OFF")
end})
espCard:Toggle({Title="Box / Outline", Value=true, id="sv_box", Callback=function(v) CFG.Boxes=v end})
espCard:Toggle({Title="Player / Bot Name", Value=true, id="sv_name", Callback=function(v) CFG.Names=v end})
espCard:Toggle({Title="Health", Value=true, id="sv_hp", Callback=function(v) CFG.Health=v end})
espCard:Toggle({Title="Distance", Value=true, id="sv_dist", Callback=function(v) CFG.Distance=v end})
espCard:Toggle({Title="Team Check", Value=true, id="sv_team", Callback=function(v) CFG.TeamCheck=v end})
espCard:Toggle({Title="Show Players", Value=true, id="sv_players", Callback=function(v) CFG.Players=v end})
espCard:Toggle({Title="Show Bots (IsBot)", Value=true, id="sv_bots", Callback=function(v) CFG.Bots=v end})
espCard:Slider({Title="Max Distance", Min=100, Max=5000, Value=2000, Rounding=0, Suffix=" studs", id="sv_maxdist",
    Callback=function(v) CFG.MaxDistance=v end})

local scanCard = pageMain:AddCard({Title="Target Scanner", Icon="scan", Column=2})
scanText = scanCard:Label({Text="Scanner: menunggu...", Size=11, Color="Text"})

task.spawn(function()
    while alive and W.Alive do
        task.wait(0.2)
        local ok, targets = pcall(updateESP)
        if ok then
            local t = targets[1]
            if t then
                pcall(function()
                    scanText:SetText(string.format(
                        "Target terdekat: %s\nJenis: %s\nHP: %d\nJarak: %d studs\nTotal terdeteksi: %d",
                        t.name, t.kind, math.floor(t.hum.Health), math.floor(t.distance), #targets
                    ))
                end)
            else
                pcall(function() scanText:SetText("Tidak ada target valid dalam jarak.") end)
            end
        end
    end
end)

W:OnUnload(function()
    alive = false
    destroyAll()
end)

pcall(function() W:BuildPlayer(pagePlayer) end)
pcall(function() W:BuildHome({Game="DeagleArena", Version="v1.0"}, pageHome) end)
W:SelectPage("Main")
W:Ready()
W:OnBooted(function()
    notify("Sevoice", "DeagleArena loaded · RightControl buka/tutup", "#50C864")
end)

print("[Sevoice] DeagleArena ESP + Target Scanner loaded.")
