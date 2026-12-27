-- SevoiceUI v2 (Glass) | sidebar + header search + Settings + Dynamic Island, responsif semua perangkat.
-- Pemakaian: local UI = loadstring(game:HttpGet(".../ui.lua"))()
-- Debug: CreateWindow({ Debug = true }) atau getgenv().SevoiceDebug = true -> semua error dicetak ke console
-- Opsi CreateWindow baru: ToggleLogo (logo tombol kotak), Background (foto latar), BackgroundOpacity (0-100), BackgroundTint (true = warna foto netral ikut tema). Isi: asset id / rbxassetid:// / URL gambar.
-- API tetap sama: CreateWindow / AddPage / AddCard / Toggle / Slider / Dropdown / Button(s) / Label / Input / Keybind / BuildHome / BuildPlayer / Ready

local Players       = game:GetService("Players")
local UIS           = game:GetService("UserInputService")
local TweenService  = game:GetService("TweenService")
local RunService    = game:GetService("RunService")
local __SV_G = (getgenv and getgenv()) or _G
if __SV_G.__SV_FITST then __SV_G.__SV_FITST.alive = false end
local __SV_FITS, __SV_FITST = {}, { alive = true }
__SV_G.__SV_FITST = __SV_FITST
-- Some executors run engine-fired callbacks (RunService / property-changed signals) with too few capabilities,
-- so GUI writes inside them fail (drag of the logo/island, wave, spinners). Drive them from normal threads instead.
local function __SV_LOOP(fn)
    if not (task and task.spawn and task.wait) then   -- very old executor: keep the original behaviour
        return game:GetService("RunService").Heartbeat:Connect(function(...) pcall(fn, ...) end)
    end
    local h = { alive = true, Connected = true }
    function h:Disconnect() self.alive = false; self.Connected = false end
    task.spawn(function()
        while h.alive do
            local dt = task.wait()
            if not h.alive then break end
            pcall(fn, dt)
        end
    end)
    return h
end
local __SV_HB, __SV_RS = __SV_LOOP, __SV_LOOP
task.spawn(function()   -- card height follows its content (replaces the AbsoluteSize signal where that signal is blocked)
    while __SV_FITST.alive do
        task.wait(0.2)
        for i = #__SV_FITS, 1, -1 do
            local e = __SV_FITS[i]
            local okIn, inside = pcall(function() return e[2]:IsDescendantOf(game) end)
            if okIn and inside then pcall(e[1]) else table.remove(__SV_FITS, i) end   -- drop cards of a destroyed UI
        end
    end
end)
local HttpService   = game:GetService("HttpService")
local Stats         = game:GetService("Stats")
local LP            = Players.LocalPlayer

-- Isi COMMIT dengan hash commit repo (GitHub > klik commit > Copy full SHA) supaya user tidak kena
-- perubahan yang belum diuji. "main" = selalu versi terbaru (kurang aman).
local COMMIT = "main"
local BASE = "https://raw.githubusercontent.com/katssV7/Test/" .. COMMIT .. "/"
-- LOGO = logo di sidebar (pojok kiri atas, tempat "N" di Nemesis), dynamic island, dan intro.
-- TOGGLE_LOGO = logo di tombol kotak saat UI di-hide (sementara sama dengan LOGO sampai ID-nya diisi).
-- DEFAULT_BG = foto latar bawaan. DEFAULT_BG_TINT = true kalau gambarnya putih/abu (netral) supaya warnanya ikut tema;
-- gambar yang sudah berwarna (misal merah) TIDAK bisa diganti hue-nya oleh Roblox, jadi biarkan false.
local LOGO = "rbxassetid://106149234534596"
local TOGGLE_LOGO = LOGO
local DEFAULT_BG = "rbxassetid://129469230516044"
local DEFAULT_BG_TINT = false
-- Foto latar per tema (satu foto per warna). Kalau accent bukan preset persis (custom), dipakai foto tema yang warnanya paling dekat.
-- Red = DEFAULT_BG di atas. Isi ID lain di sini kalau mau ganti.
local BG_BY_THEME = {
    Red      = DEFAULT_BG,
    Cyan     = "rbxassetid://83946423252760",
    Purple   = "rbxassetid://119996053211609",
    Pink     = "rbxassetid://129116794323570",
    Midnight = "rbxassetid://115748858197783",
    Lime     = "rbxassetid://126692309004772",
}

local Lib, Window = {}, {}
Window.__index = Window

local F, FB, FM = Enum.Font.Gotham, Enum.Font.GothamBold, Enum.Font.GothamMedium

local function C(h)
    local ok, r = pcall(Color3.fromHex, h)
    return ok and r or Color3.new(1, 1, 1)
end
local function has(f) return typeof(f) == "function" end

-- ===== error handling =====
local DEBUG = false          -- nyala lewat CreateWindow({Debug=true}) atau getgenv().SevoiceDebug = true
local errSink                -- diisi di CreateWindow (menampilkan toast error)
local lastErr = {}

local function logErr(ctx, err)
    warn(("[SevoiceUI] %s: %s"):format(ctx, tostring(err)))
end
local function traceback(e) return debug.traceback(tostring(e), 2) end

-- internal: diam saat normal, lapor kalau DEBUG
local function safe(ctx, fn, ...)
    local ok, res = xpcall(fn, traceback, ...)
    if not ok and DEBUG then logErr(ctx, res) end
    return ok, res
end

-- callback buatan user: SELALU dilaporkan (console + toast, maks 1x per 3 detik per konteks)
local function call(ctx, fn, ...)
    if type(fn) ~= "function" then return end
    local ok, res = xpcall(fn, traceback, ...)
    if not ok then
        logErr(ctx, res)
        local now = os.clock()
        if errSink and (not lastErr[ctx] or now - lastErr[ctx] > 3) then
            lastErr[ctx] = now
            errSink(ctx, (tostring(res):match("^[^\n]*")))
        end
    end
    return ok, res
end

-- ===== tema =====
local THEMES = {
    Lime     = { Accent = "#B7F34A", Background = "#131313", Surface = "#1B1B1B", Text = "#F3F3EE", Muted = "#8B8B85" },
    Midnight = { Accent = "#80A0F6", Background = "#0F121A", Surface = "#161A25", Text = "#E4E8F2", Muted = "#7F899D" },
    Pink     = { Accent = "#FF007F", Background = "#0B0B0B", Surface = "#141414", Text = "#EBEBEB", Muted = "#949494" },
    Purple   = { Accent = "#9955FF", Background = "#110E18", Surface = "#181423", Text = "#EDE8F7", Muted = "#8E86A3" },
    Red      = { Accent = "#E5484D", Background = "#120D0D", Surface = "#1B1414", Text = "#F3EDED", Muted = "#9A8888" },
    Cyan     = { Accent = "#22D3EE", Background = "#0B1114", Surface = "#121A1F", Text = "#E8F3F6", Muted = "#7F969E" },
}
local THEME_LIST = { "Lime", "Midnight", "Pink", "Purple", "Red", "Cyan" }
local PRESETS = {}
for k, v in pairs(THEMES) do PRESETS[k] = v.Accent end

local Th, Cur = {}, {}
local function setPalette(p)
    for k, v in pairs(p) do Cur[k] = (typeof(v) == "string") and C(v) or v end
    local W3, B3 = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
    local bg, sf = Cur.Background, Cur.Surface
    Th.Accent = Cur.Accent; Th.BG = bg; Th.Side = bg:Lerp(B3, 0.3)
    Th.Card = sf; Th.CardHd = sf:Lerp(W3, 0.05); Th.Row = sf:Lerp(W3, 0.08); Th.RowHi = sf:Lerp(W3, 0.15)
    Th.Field = bg:Lerp(B3, 0.3); Th.Stroke = sf:Lerp(W3, 0.1); Th.Off = sf:Lerp(W3, 0.2)
    Th.Knob = Cur.Muted; Th.Text = Cur.Text; Th.Muted = Cur.Muted; Th.OnKnob = bg
    Th.Danger = C("#E5484D"); Th.Good = C("#50C864")
end
setPalette(THEMES.Red)

-- pilih foto latar yang warnanya paling dekat dengan accent saat ini
local function themeBg()
    local best, bd = "Red", math.huge
    for name, t in pairs(THEMES) do
        local c = C(t.Accent)
        local dr, dg, db = c.R - Cur.Accent.R, c.G - Cur.Accent.G, c.B - Cur.Accent.B
        local d = dr * dr + dg * dg + db * db
        if d < bd then best, bd = name, d end
    end
    return BG_BY_THEME[best] or DEFAULT_BG
end

local Bind, Corners, DensLists = {}, {}, {}
local cornerMul = 1

-- ===== glass (transparan menyeluruh) =====
-- Transparansi efektif = hasil kali transparansi semua layer yang bertumpuk,
-- jadi layer di atas window dibuat lebih "tipis" supaya semuanya ikut tembus pandang.
local Surf, GlassOn, GlassT = {}, false, 0.3
local G3 = {}
local glassHook   -- diisi di CreateWindow: warna garis tepi + dekorasi glass
local LightingS = game:GetService("Lighting")
local GLASSKEY = { BG = true, Side = true, Card = true, CardHd = true, Row = true, RowHi = true, Field = true, Pop = true, Toast = true }
local function glassTr(key)
    if key == "BG" then return GlassT end
    if key == "Side" or key == "Card" then return 0.62 end
    if key == "CardHd" then return 0.8 end
    if key == "Row" or key == "RowHi" then return 0.5 end
    if key == "Field" then return 0.6 end
    if key == "Pop" then return 0.5 end
    if key == "Toast" then return 0.55 end
    return 0
end
local function applyGlassTo(e)
    local base = e[2]
    e[1].BackgroundTransparency = GlassOn and (base + (1 - base) * glassTr(e[3])) or base
end
local function reglass()
    for i = #Surf, 1, -1 do
        local e = Surf[i]
        if e[1].Parent == nil then table.remove(Surf, i) else applyGlassTo(e) end
    end
end
local function regGlass(o, key)
    local e = { o, o.BackgroundTransparency, key }
    Surf[#Surf + 1] = e
    if GlassOn then applyGlassTo(e) end
    task.defer(function() G3.add(o, key) end)
end

local function bind(o, prop, key)
    Bind[#Bind + 1] = { o, prop, key }
    o[prop] = Th[key]
end
local function reapply()
    if glassHook then safe("glassHook", glassHook) end
    for i = #Bind, 1, -1 do
        local b = Bind[i]
        if b[1].Parent == nil then table.remove(Bind, i) else safe("theme:" .. tostring(b[2]), function() b[1][b[2]] = Th[b[3]] end) end
    end
end

local function mk(class, props)
    local o = Instance.new(class)
    local parent, gkey
    props = props or {}
    for k, v in pairs(props) do
        if k == "Parent" then parent = v
        elseif k == "Glass" then gkey = v
        elseif type(v) == "string" and Th[v] and (k == "Color" or k:sub(-6) == "Color3") then bind(o, k, v)
        else o[k] = v end
    end
    if gkey ~= false and o:IsA("GuiObject") and o.BackgroundTransparency < 1 then
        local key = (type(gkey) == "string") and gkey or props.BackgroundColor3
        if type(key) == "string" and GLASSKEY[key] then regGlass(o, key) end
    end
    if parent then o.Parent = parent end
    return o
end

local function corner(o, r, fixed)
    local c = mk("UICorner", { Parent = o })
    if fixed then c.CornerRadius = UDim.new(0, r)
    else
        c.CornerRadius = UDim.new(0, math.floor(r * cornerMul + 0.5))
        Corners[#Corners + 1] = { c, r }
    end
    return c
end
local function round(o) return mk("UICorner", { CornerRadius = UDim.new(1, 0), Parent = o }) end
local function setCornerMul(m)
    cornerMul = m
    for i = #Corners, 1, -1 do
        local c = Corners[i]
        if c[1].Parent then c[1].CornerRadius = UDim.new(0, math.floor(c[2] * m + 0.5)) else table.remove(Corners, i) end
    end
end
local function stroke(o, col, th)
    return mk("UIStroke", { Color = col or "Stroke", Thickness = th or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = o })
end
local function pad(o, l, t, r, b)
    return mk("UIPadding", { PaddingLeft = UDim.new(0, l), PaddingTop = UDim.new(0, t or l), PaddingRight = UDim.new(0, r or l), PaddingBottom = UDim.new(0, b or t or l), Parent = o })
end
local function list(o, gap, dir)
    return mk("UIListLayout", { Padding = UDim.new(0, gap or 0), SortOrder = Enum.SortOrder.LayoutOrder, FillDirection = dir or Enum.FillDirection.Vertical, Parent = o })
end
local function dlist(o, gap)
    local l = list(o, gap)
    DensLists[#DensLists + 1] = { l, gap }
    return l
end

local function colArg(c, default)
    if c == nil then return default end
    if type(c) == "string" then
        if Th[c] then return c end
        return C(c)
    end
    return c
end
local function label(parent, text, size, col, font, xa)
    return mk("TextLabel", {
        BackgroundTransparency = 1, Text = tostring(text), TextSize = size or 12, TextColor3 = colArg(col, "Text"),
        Font = font or FM, TextXAlignment = xa or Enum.TextXAlignment.Left, Parent = parent,
    })
end
local function tw(o, t, props)
    local ok = pcall(function()
        TweenService:Create(o, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play()
    end)
    if not ok then for k, v in pairs(props) do pcall(function() o[k] = v end) end end
end

-- ===== icon (lucide, fallback teks) =====
local Lucide = {}
do
    -- hanya dari repo sendiri (tanpa fallback ke repo pihak ketiga); kalau gagal, icon jadi teks
    local ok, res = pcall(function() return loadstring(game:HttpGet(BASE .. "lucide.lua"))() end)
    if ok and type(res) == "table" then
        Lucide = res
    else
        warn("[SevoiceUI] lucide.lua gagal dimuat, memakai icon teks: " .. tostring(res))
    end
end
local LEGACY = {
    ["⌂"] = "house", ["▣"] = "gamepad-2", ["★"] = "star", ["◔"] = "gauge", ["▶"] = "play", ["▭"] = "monitor",
    ["▤"] = "folder", ["◐"] = "palette", ["◆"] = "pickaxe", ["▲"] = "arrow-up", ["$"] = "coins", ["●"] = "lock-open",
    ["◇"] = "gift", ["◉"] = "sliders-horizontal", ["•"] = "circle", ["home"] = "house",
}
local function resolveIcon(name)
    if type(name) ~= "string" then return nil end
    name = LEGACY[name] or name
    if name:find("^rbxassetid://") then return name end
    return Lucide[name]
end
local function icon(parent, name, size, col)
    local id = resolveIcon(name)
    if id then
        return mk("ImageLabel", { BackgroundTransparency = 1, Image = id, Size = UDim2.fromOffset(size, size), ImageColor3 = colArg(col, "Muted"), Parent = parent })
    end
    return mk("TextLabel", {
        BackgroundTransparency = 1, Text = (type(name) == "string" and #name <= 3) and name or "•", TextSize = size, Font = FB,
        TextColor3 = colArg(col, "Muted"), Size = UDim2.fromOffset(size, size), Parent = parent,
    })
end
local function setIc(o, c) pcall(function() o[o:IsA("ImageLabel") and "ImageColor3" or "TextColor3"] = c end) end

-- ===== base64 (share code) =====
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function b64e(data)
    return ((data:gsub(".", function(x)
        local r, b = "", x:byte()
        for i = 8, 1, -1 do r = r .. (b % 2 ^ i - b % 2 ^ (i - 1) > 0 and "1" or "0") end
        return r
    end) .. "0000"):gsub("%d%d%d?%d?%d?%d?", function(x)
        if #x < 6 then return "" end
        local c = 0
        for i = 1, 6 do c = c + (x:sub(i, i) == "1" and 2 ^ (6 - i) or 0) end
        return B64:sub(c + 1, c + 1)
    end) .. ({ "", "==", "=" })[#data % 3 + 1])
end
local function b64d(data)
    data = data:gsub("[^" .. B64 .. "=]", "")
    return (data:gsub(".", function(x)
        if x == "=" then return "" end
        local r, f = "", (B64:find(x, 1, true) - 1)
        for i = 6, 1, -1 do r = r .. (f % 2 ^ i - f % 2 ^ (i - 1) > 0 and "1" or "0") end
        return r
    end):gsub("%d%d%d?%d?%d?%d?%d?%d?", function(x)
        if #x ~= 8 then return "" end
        local c = 0
        for i = 1, 8 do c = c + (x:sub(i, i) == "1" and 2 ^ (8 - i) or 0) end
        return string.char(c)
    end))
end

-- ===== glass 3D: bevel tebal (tekstur 9-slice) + kilau tepi berputar =====
do
    local DATA = {
        up = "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",
        down = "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",
        ball = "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"
    }
    local cache = {}
    local function tex(k)
        if cache[k] == nil then
            cache[k] = false
            if has(writefile) and has(getcustomasset) then
                pcall(function()
                    local p = "SevoiceGlass_" .. k .. ".png"
                    writefile(p, b64d(DATA[k]))
                    cache[k] = getcustomasset(p)
                end)
            end
        end
        return cache[k]
    end
    local K = NumberSequenceKeypoint.new
    local SHINE = NumberSequence.new({ K(0, 0), K(0.22, 0.7), K(0.5, 0.35), K(0.78, 0.8), K(1, 0.05) })
    function G3.reset() G3.imgs, G3.rims = {}, {} end
    function G3.deco(o, kind, z)
        local src = tex(kind)
        if not src or not o.Parent or o:FindFirstChildWhichIsA("UIGridStyleLayout") then return end
        local img = mk("ImageLabel", { Name = "Glass3D", BackgroundTransparency = 1, Image = src, Active = false, ZIndex = z or 20, Visible = GlassOn, Size = UDim2.fromScale(1, 1) })
        local p = o:FindFirstChildOfClass("UIPadding")
        if p then
            img.Position = UDim2.fromOffset(-p.PaddingLeft.Offset, -p.PaddingTop.Offset)
            img.Size = UDim2.new(1, p.PaddingLeft.Offset + p.PaddingRight.Offset, 1, p.PaddingTop.Offset + p.PaddingBottom.Offset)
        end
        if kind ~= "ball" then
            img.ScaleType = Enum.ScaleType.Slice
            img.SliceCenter = Rect.new(40, 40, 56, 56)
            local c = o:FindFirstChildOfClass("UICorner")
            local function fit()
                local r = 8
                if c then r = c.CornerRadius.Scale > 0 and math.max(o.Size.Y.Offset, 8) / 2 or c.CornerRadius.Offset end
                img.SliceScale = math.max(r, 4) / 32
            end
            fit()
            if c then c:GetPropertyChangedSignal("CornerRadius"):Connect(fit) end
        end
        img.Parent = o
        G3.imgs[#G3.imgs + 1] = img
        return img
    end
    local function paint(e)
        e[2].Enabled = GlassOn
        e[1].Color = GlassOn and Color3.new(1, 1, 1) or Th.Stroke
        e[1].Thickness = GlassOn and 1.4 or 1
        if e[4] then e[1].Enabled = GlassOn end
    end
    function G3.rim(o)
        local s, new = o:FindFirstChildOfClass("UIStroke"), false
        if not s then s, new = mk("UIStroke", { ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = o }), true end
        for i = #Bind, 1, -1 do if Bind[i][1] == s then table.remove(Bind, i) end end
        local e = { s, s:FindFirstChildOfClass("UIGradient") or mk("UIGradient", { Parent = s }), o, new }
        e[2].Transparency = SHINE
        G3.rims[#G3.rims + 1] = e
        paint(e)
    end
    function G3.add(o, key)
        if not o.Parent or key == "CardHd" then return end
        local s = o.Size
        if (s.Y.Offset > 0 and s.Y.Offset < 12) or (s.X.Offset > 0 and s.X.Offset < 12) then return end
        G3.rim(o)
        if not o:FindFirstChild("Glass3D") and not o:FindFirstChildWhichIsA("UIListLayout") then
            G3.deco(o, o:IsA("TextBox") and "down" or "up")
        end
    end
    -- kartu pakai AutomaticSize, jadi tinggi overlay mengikuti isi
    function G3.card(cf, wrap)
        local img = G3.deco(cf, "up")
        if not img then return end
        local function fit() pcall(function() img.Size = UDim2.new(1, 0, 0, wrap.AbsoluteSize.Y / math.max(G3.scale.Scale, 0.01)) end) end
        wrap:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit); __SV_FITS[#__SV_FITS + 1] = { fit, wrap }
        fit()
    end
    function G3.refresh()
        for _, img in ipairs(G3.imgs) do img.Visible = GlassOn end
        for _, e in ipairs(G3.rims) do paint(e) end
    end
    function G3.spin()
        if not GlassOn or not G3.frame.Visible then return end
        local a = (os.clock() * 40) % 360
        for i = #G3.rims, 1, -1 do
            local e = G3.rims[i]
            if e[3].Parent then e[2].Rotation = a else table.remove(G3.rims, i) end
        end
    end
end

local function keyShort(n)
    n = tostring(n)
    return (n:gsub("RightControl", "RCtrl"):gsub("LeftControl", "LCtrl"):gsub("RightShift", "RShift"):gsub("LeftShift", "LShift"):gsub("RightAlt", "RAlt"):gsub("LeftAlt", "LAlt"))
end

local function viewport()
    local cam = workspace.CurrentCamera
    return cam and cam.ViewportSize or Vector2.new(1280, 720)
end
local function isTouch() return UIS.TouchEnabled end
local function isPointer(i)
    return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
end
local function isMove(i)
    return i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch
end

-- ===== Window =====
function Lib:CreateWindow(opts)
    opts = opts or {}
    Bind, Corners, DensLists = {}, {}, {}
    Surf, GlassOn, GlassT = {}, false, 0.3
    G3.reset()
    pcall(function() local old = LightingS:FindFirstChild("SevoiceBlur"); if old then old:Destroy() end end)
    cornerMul = 1
    setPalette(THEMES[opts.Theme] or THEMES.Red)
    if opts.Accent then setPalette({ Accent = opts.Accent }) end

    local W = setmetatable({}, Window)
    W.Opts = opts
    W.Elements, W.Pages, W.PageList, W.OnUnloads, W.Pending, W.hooks, W.Conns = {}, {}, {}, {}, {}, {}, {}
    W.ToggleKey  = opts.ToggleKey or Enum.KeyCode.RightControl
    W.UIScaleMul = 1
    W.Folder     = opts.Folder or "Sevoice"
    W.Mem        = {}
    W.Alive      = true
    DEBUG = (opts.Debug == true)
    pcall(function() if getgenv and getgenv().SevoiceDebug == true then DEBUG = true end end)
    errSink = function(ctx, msg)
        if W.Alive then W:Notify({ Title = "Error: " .. ctx, Desc = msg or "", Color = "#DC3232", Duration = 6 }) end
    end
    W.Adaptive   = true
    W.DragOutline = false
    W.ToggleMode = "Always"
    W.IslandMode = "Always"
    W.Notifs     = 0
    W.Accent     = Th.Accent
    W.Single     = false
    W.W, W.H     = 680, 380
    W.Themes     = {}
    W.DefaultTheme = nil

    local parent
    pcall(function() if gethui then parent = gethui() end end)
    if not parent then
        pcall(function()
            local t = Instance.new("Folder")
            t.Parent = game:GetService("CoreGui")
            t:Destroy()
            parent = game:GetService("CoreGui")
        end)
    end
    parent = parent or LP:WaitForChild("PlayerGui")
    local okg, genv = pcall(function() return getgenv() end)
    if not okg or type(genv) ~= "table" then genv = _G end
    pcall(function()
        local prev = genv.__SevoiceWin
        if prev and prev.Destroy then prev:Destroy() end
    end)
    for _, root in ipairs({ parent, LP:FindFirstChildOfClass("PlayerGui") }) do
        pcall(function()
            local old = root and root:FindFirstChild("SevoiceUI")
            if old then old:Destroy() end
        end)
    end

    local gui = mk("ScreenGui", {
        Name = "SevoiceUI", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 999999,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Parent = parent,
    })
    W.Gui = gui
    genv.__SevoiceWin = W
    W.Booting = true

    function W:_hook(fn) self.hooks[#self.hooks + 1] = fn end
    function W:ApplyTheme()
        reapply()
        self.Accent = Th.Accent
        for _, h in ipairs(self.hooks) do safe("hook", h) end
    end
    function W:SetPalette(p) setPalette(p); self:ApplyTheme() end
    function W:SetAccent(col)
        if typeof(col) == "string" then col = C(PRESETS[col] or col) end
        setPalette({ Accent = col }); self:ApplyTheme()
    end
    function W:GetPalette()
        local o = {}
        for _, k in ipairs({ "Accent", "Background", "Surface", "Text", "Muted" }) do o[k] = "#" .. Cur[k]:ToHex() end
        return o
    end

    -- dim (gelapkan game di belakang window)
    local dim = mk("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.55, BorderSizePixel = 0, Visible = false, ZIndex = 0, Parent = gui })
    W.DimOn = false

    -- ===== intro / loading (gaya Ouroboros) =====
    local introScale
    local introAPI = {}
    local bootT0 = os.clock()
    local function ico(parent, name, size, col, fb)
        local id = resolveIcon(name)
        if id then
            return mk("ImageLabel", { BackgroundTransparency = 1, Image = id, Size = UDim2.fromOffset(size, size), ImageColor3 = col, Parent = parent })
        end
        return mk("TextLabel", { BackgroundTransparency = 1, Text = fb, TextSize = size, Font = FB, TextColor3 = col, Size = UDim2.fromOffset(size, size), Parent = parent })
    end
    do
        local ib = mk("Frame", {
            Name = "Intro", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(340, 228),
            BackgroundColor3 = Color3.fromRGB(9, 9, 9), BorderSizePixel = 0, ZIndex = 300, Parent = gui,
        })
        corner(ib, 18, true); stroke(ib, Color3.fromRGB(30, 30, 30), 1)
        introScale = mk("UIScale", { Scale = 1, Parent = ib })
        mk("ImageLabel", { Position = UDim2.fromOffset(24, 22), Size = UDim2.fromOffset(44, 44), BackgroundTransparency = 1, Image = LOGO, ScaleType = Enum.ScaleType.Fit, Parent = ib })
        local t1 = label(ib, opts.Title or "Sevoice", 18, Color3.fromRGB(236, 236, 236), FM)
        t1.Position = UDim2.fromOffset(82, 24); t1.Size = UDim2.new(1, -170, 0, 22); t1.TextTruncate = Enum.TextTruncate.AtEnd
        local t2 = label(ib, opts.Version or "v1.0", 14, Color3.fromRGB(120, 120, 120), F)
        t2.Position = UDim2.fromOffset(82, 46); t2.Size = UDim2.new(1, -170, 0, 18)
        local pl = label(ib, "0%", 15, Color3.fromRGB(140, 140, 140), FM, Enum.TextXAlignment.Right)
        pl.AnchorPoint = Vector2.new(1, 0); pl.Position = UDim2.new(1, -24, 0, 33); pl.Size = UDim2.fromOffset(60, 24)
        mk("Frame", { Position = UDim2.fromOffset(24, 84), Size = UDim2.new(1, -48, 0, 1), BackgroundColor3 = Color3.fromRGB(34, 34, 34), BorderSizePixel = 0, Parent = ib })

        local names = { "Preparing interface", "Loading icons", "Almost there" }
        local rows = {}
        for i, nm in ipairs(names) do
            local y = 100 + (i - 1) * 34
            local h = mk("Frame", { Position = UDim2.fromOffset(24, y), Size = UDim2.fromOffset(20, 26), BackgroundTransparency = 1, Parent = ib })
            local chk = ico(h, "check", 17, "Accent", "✓")
            chk.AnchorPoint = Vector2.new(0.5, 0.5); chk.Position = UDim2.fromScale(0.5, 0.5)
            local spn = ico(h, "loader-circle", 17, "Accent", "◌")
            spn.AnchorPoint = Vector2.new(0.5, 0.5); spn.Position = UDim2.fromScale(0.5, 0.5)
            local dot = mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(7, 7), BackgroundColor3 = Color3.fromRGB(70, 70, 70), BorderSizePixel = 0, Parent = h })
            round(dot)
            local tx = label(ib, nm, 15, Color3.fromRGB(85, 85, 85), FM)
            tx.Position = UDim2.fromOffset(62, y); tx.Size = UDim2.new(1, -90, 0, 26)
            rows[i] = { chk = chk, spn = spn, dot = dot, tx = tx }
        end
        function introAPI.step(n)
            for i, r in ipairs(rows) do
                local done, act = i < n, i == n
                r.chk.Visible = done; r.spn.Visible = act; r.dot.Visible = (not done) and (not act)
                r.tx.TextColor3 = done and Color3.fromRGB(165, 165, 165) or (act and Color3.fromRGB(222, 222, 222) or Color3.fromRGB(85, 85, 85))
            end
        end
        local trk = mk("Frame", { Position = UDim2.new(0, 18, 1, -9), Size = UDim2.new(1, -36, 0, 3), BackgroundColor3 = Color3.fromRGB(28, 28, 28), BorderSizePixel = 0, Parent = ib })
        round(trk)
        local fill = mk("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = "Accent", BorderSizePixel = 0, Parent = trk })
        round(fill)
        local pct = 0
        function introAPI.pct(p)
            pct = math.clamp(p, 0, 100)
            pl.Text = math.floor(pct) .. "%"
            tw(fill, 0.25, { Size = UDim2.fromScale(pct / 100, 1) })
        end
        function introAPI.getPct() return pct end
        introAPI.step(1)

        local hb = __SV_HB(function(dt)
            for _, r in ipairs(rows) do
                if r.spn.Visible then r.spn.Rotation = (r.spn.Rotation + dt * 300) % 360 end
            end
        end)
        W.Conns[#W.Conns + 1] = hb

        function introAPI.fade()
            pcall(function() hb:Disconnect() end)
            local all = ib:GetDescendants(); all[#all + 1] = ib
            for _, o in ipairs(all) do
                local pr
                if o:IsA("UIStroke") then pr = { Transparency = 1 }
                elseif o:IsA("TextLabel") then pr = { TextTransparency = 1, BackgroundTransparency = 1 }
                elseif o:IsA("ImageLabel") then pr = { ImageTransparency = 1, BackgroundTransparency = 1 }
                elseif o:IsA("GuiObject") then pr = { BackgroundTransparency = 1 } end
                if pr then tw(o, 0.3, pr) end
            end
            tw(introScale, 0.3, { Scale = introScale.Scale * 0.94 })
            task.wait(0.35)
            pcall(function() ib:Destroy() end)
        end

        -- animasi progres sambil menunggu script game selesai membangun UI
        task.spawn(function()
            task.wait(0.35); if not W.Alive or not W.Booting then return end
            introAPI.step(2); introAPI.pct(35)
            task.wait(0.45); if not W.Alive or not W.Booting then return end
            introAPI.step(3); introAPI.pct(70)
            while W.Alive and W.Booting and not W._finishing do
                local c = introAPI.getPct()
                if c < 92 then introAPI.pct(c + 2) end
                task.wait(0.12)
            end
        end)
        -- pengaman: kalau Ready() tidak pernah dipanggil, tetap tampilkan UI
        task.delay(20, function() if W.Alive and W.Booting then W:_finishBoot() end end)
    end

    -- window
    local GL = (opts.Glass ~= false)   -- layout glass: sidebar & konten jadi panel melayang
    local frame = mk("Frame", {
        Name = "Window", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(680, 380), BackgroundColor3 = "BG", BorderSizePixel = 0, ClipsDescendants = true, ZIndex = 2, Parent = gui,
    })
    corner(frame, 12)
    local frameStroke = stroke(frame, "Stroke", 1)
    for i = #Bind, 1, -1 do if Bind[i][1] == frameStroke then table.remove(Bind, i) end end   -- warna diatur manual oleh glassHook
    W.Frame, G3.frame = frame, frame
    W.Conns[#W.Conns + 1] = __SV_HB(function() G3.spin() end)
    -- glass: garis tepi terang bergradasi (terang di sudut kiri-atas & kanan-bawah) + kilau diagonal
    local strokeGrad = mk("UIGradient", {
        Enabled = false, Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1)),
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(0.12, 0.72),
            NumberSequenceKeypoint.new(0.85, 0.86), NumberSequenceKeypoint.new(1, 0.68),
        }), Parent = frameStroke,
    })
    local sheen = mk("Frame", {
        Name = "GlassSheen", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
        Active = false, Visible = false, ZIndex = 30, Parent = frame,
    })
    corner(sheen, 12)
    mk("UIGradient", {
        Rotation = 35,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(0.3, 0.96),
            NumberSequenceKeypoint.new(0.5, 1), NumberSequenceKeypoint.new(0.8, 0.98), NumberSequenceKeypoint.new(1, 0.95),
        }), Parent = sheen,
    })
    local topLine = mk("Frame", {
        Name = "GlassTopLine", Size = UDim2.new(1, -36, 0, 1), Position = UDim2.fromOffset(18, 1),
        BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Active = false, ZIndex = 31, Parent = sheen,
    })
    mk("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0.7),
            NumberSequenceKeypoint.new(0.8, 0.7), NumberSequenceKeypoint.new(1, 1),
        }), Parent = topLine,
    })
    -- bevel kaca: garis tipis kedua di sisi dalam, terang di bagian bawah (kesan tepi tebal / refraksi)
    local bevel = mk("Frame", {
        Name = "GlassBevel", Position = UDim2.fromOffset(3, 3), Size = UDim2.new(1, -6, 1, -6),
        BackgroundTransparency = 1, Active = false, ZIndex = 29, Parent = sheen,
    })
    corner(bevel, 10)
    local bevelStroke = mk("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = bevel })
    mk("UIGradient", {
        Rotation = 90,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.95), NumberSequenceKeypoint.new(0.55, 0.93), NumberSequenceKeypoint.new(1, 0.6),
        }), Parent = bevelStroke,
    })
    local blur = Instance.new("BlurEffect")
    blur.Name = "SevoiceBlur"; blur.Size = 0; blur.Parent = LightingS
    W.BlurOn, W.BlurSize = true, 22
    glassHook = function()
        setPalette({})   -- hitung ulang palet dari tema, lalu (kalau glass) netralkan warna panel
        if GlassOn then
            for _, k in ipairs({ "BG", "Side", "Card", "CardHd", "Row", "RowHi", "Field", "Off" }) do
                local c = Th[k]
                local g = c.R * 0.3 + c.G * 0.59 + c.B * 0.11
                Th[k] = c:Lerp(Color3.new(g, g, g), 0.75):Lerp(Color3.new(1, 1, 1), 0.03)
            end
        end
        local base = Cur.Surface:Lerp(Color3.new(1, 1, 1), 0.1)
        Th.Stroke = GlassOn and Color3.new(1, 1, 1):Lerp(Th.Card, 0.8) or base
        strokeGrad.Enabled = GlassOn
        sheen.Visible = GlassOn
        if GlassOn then frameStroke.Color = Color3.new(1, 1, 1); frameStroke.Thickness = 1.2
        else frameStroke.Color = Th.Stroke; frameStroke.Thickness = 1 end
        G3.refresh()
    end
    frame.Visible = false   -- ditampilkan setelah intro selesai
    local uiscale = mk("UIScale", { Parent = frame })
    W.UIScale, G3.scale = uiscale, uiscale
    local bgImg = mk("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ImageTransparency = 1, ScaleType = Enum.ScaleType.Crop, Visible = false, ZIndex = 0, Parent = frame })
    corner(bgImg, 12)

    -- ghost (drag style: outline)
    local ghost = mk("Frame", { BackgroundTransparency = 1, Visible = false, ZIndex = 80, Parent = gui })
    corner(ghost, 12, true); stroke(ghost, "Accent", 2)

    -- ===== sidebar =====
    local side = mk("Frame", { Name = "Side", Position = GL and UDim2.fromOffset(8, 8) or UDim2.new(), Size = GL and UDim2.new(0, 160, 1, -16) or UDim2.new(0, 168, 1, 0), BackgroundColor3 = "Side", BorderSizePixel = 0, Parent = frame })
    corner(side, 12)
    if GL then
        local ss = stroke(side, "Stroke", 1)
        mk("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(0.25, 0.55), NumberSequenceKeypoint.new(1, 0.7),
        }), Parent = ss })
    end
    -- penutup sudut kanan sidebar (hanya sudut, supaya tidak menumpuk saat mode transparan)
    local covTop = mk("Frame", { Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -26, 0, 0), BackgroundColor3 = "Side", BorderSizePixel = 0, Glass = false, Visible = not GL, Parent = side })
    local covBot = mk("Frame", { Size = UDim2.fromOffset(26, 26), Position = UDim2.new(1, -26, 1, -26), BackgroundColor3 = "Side", BorderSizePixel = 0, Glass = false, Visible = not GL, Parent = side })

    local brand = mk("Frame", { Size = UDim2.new(1, 0, 0, 62), BackgroundTransparency = 1, Parent = side })
    local logo = mk("ImageLabel", { Size = UDim2.fromOffset(30, 30), Position = UDim2.fromOffset(13, 16), BackgroundTransparency = 1, Image = LOGO, ScaleType = Enum.ScaleType.Fit, Parent = brand })
    local bt = label(brand, opts.Title or "Sevoice", 13, "Text", FB)
    bt.Position = UDim2.fromOffset(52, 15); bt.Size = UDim2.new(1, -58, 0, 16); bt.TextTruncate = Enum.TextTruncate.AtEnd
    local bv = label(brand, opts.Version or "v1.0", 10, "Muted", F)
    bv.Position = UDim2.fromOffset(52, 32); bv.Size = UDim2.new(1, -58, 0, 12)

    -- daftar tab bisa di-scroll (geser jari / roda mouse) kalau jumlah halaman melebihi tinggi sidebar
    local nav = mk("ScrollingFrame", {
        Name = "Nav", Position = UDim2.fromOffset(8, 66), Size = UDim2.new(1, -16, 1, -140), BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 2, ScrollBarImageColor3 = "Stroke", CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y, Parent = side,
    })
    list(nav, 4)

    local foot = mk("TextButton", { Size = UDim2.new(1, -16, 0, 52), Position = UDim2.new(0, 8, 1, -60), BackgroundColor3 = "Card", BorderSizePixel = 0, Text = "", AutoButtonColor = false, Parent = side })
    corner(foot, 9); stroke(foot, "Stroke", 1)
    local av = mk("ImageLabel", {
        Size = UDim2.fromOffset(32, 32), Position = UDim2.fromOffset(6, 10), BackgroundColor3 = "Row", BorderSizePixel = 0,
        Image = "rbxthumb://type=AvatarHeadShot&id=" .. LP.UserId .. "&w=150&h=150", Parent = foot,
    })
    round(av)
    local avHide = label(foot, "?", 14, "Muted", FB, Enum.TextXAlignment.Center)
    avHide.Position = av.Position; avHide.Size = av.Size; avHide.BackgroundColor3 = Th.Row; avHide.BackgroundTransparency = 0; avHide.Visible = false
    round(avHide)
    local fn = label(foot, LP.DisplayName, 11, "Text", FB)
    fn.Position = UDim2.fromOffset(46, 10); fn.Size = UDim2.new(1, -72, 0, 14); fn.TextTruncate = Enum.TextTruncate.AtEnd
    local fg = label(foot, opts.Game or "", 10, "Muted", F)
    fg.Position = UDim2.fromOffset(46, 26); fg.Size = UDim2.new(1, -72, 0, 12); fg.TextTruncate = Enum.TextTruncate.AtEnd
    local fchev = icon(foot, "chevron-right", 14, "Muted")
    fchev.AnchorPoint = Vector2.new(1, 0.5); fchev.Position = UDim2.new(1, -8, 0.5, 0)
    W.FooterGame, W.FooterName, W.FooterAvatar, W.FooterAvatarHide = fg, fn, av, avHide

    -- ===== konten =====
    local content = mk("Frame", { Name = "Content", Position = UDim2.fromOffset(GL and 174 or 168, 0), Size = UDim2.new(1, -(GL and 174 or 168), 1, 0), BackgroundTransparency = 1, Parent = frame })
    local header = mk("Frame", { Size = UDim2.new(1, 0, 0, 52), BackgroundTransparency = 1, Parent = content })
    W.HeaderIconHolder = mk("Frame", { Position = UDim2.fromOffset(16, 15), Size = UDim2.fromOffset(22, 22), BackgroundTransparency = 1, Parent = header })
    W.HeaderTitle = label(header, "", 17, "Text", FM)
    W.HeaderTitle.Position = UDim2.fromOffset(46, GL and 10 or 0); W.HeaderTitle.Size = UDim2.new(0.4, 0, 1, GL and -10 or 0); W.HeaderTitle.TextTruncate = Enum.TextTruncate.AtEnd
    if GL then
        local greet = label(header, "WELCOME BACK, " .. string.upper(LP.DisplayName), 9, "Muted", FB)
        greet.Position = UDim2.fromOffset(46, 8); greet.Size = UDim2.new(0.5, 0, 0, 11); greet.TextTruncate = Enum.TextTruncate.AtEnd
        W.HeaderGreet = greet
    end

    local minBtn = mk("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(30, 30), BackgroundTransparency = 1, Text = "", Parent = header })
    local minIc = icon(minBtn, "minimize-2", 18, "Muted")
    minIc.AnchorPoint = Vector2.new(0.5, 0.5); minIc.Position = UDim2.fromScale(0.5, 0.5)
    local searchF = mk("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -46, 0.5, 0), Size = UDim2.fromOffset(160, 30),
        BackgroundColor3 = "Card", BorderSizePixel = 0, Text = "", AutoButtonColor = false, Parent = header,
    })
    corner(searchF, GL and 15 or 8, GL); stroke(searchF, "Stroke", 1)
    local sIc = icon(searchF, "search", 15, "Muted")
    sIc.AnchorPoint = Vector2.new(0, 0.5); sIc.Position = UDim2.new(0, 10, 0.5, 0)
    local sLbl = label(searchF, "Search", 12, "Muted", FM)
    sLbl.Position = UDim2.fromOffset(32, 0); sLbl.Size = UDim2.new(1, -36, 1, 0)

    local holder = mk("Frame", { Name = "Pages", Position = GL and UDim2.fromOffset(6, 58) or UDim2.fromOffset(0, 52), Size = GL and UDim2.new(1, -20, 1, -72) or UDim2.new(1, 0, 1, -52), BackgroundTransparency = 1, ClipsDescendants = true, Parent = content })
    W.Holder = holder

    -- AbsolutePosition dihitung di bawah topbar, sedangkan Position (IgnoreGuiInset) dari ujung layar.
    -- dim selalu ada di (0,0) layar, jadi dipakai sebagai titik nol supaya drag tidak loncat ke atas.
    local function screenPos(o) return o.AbsolutePosition - dim.AbsolutePosition end

    -- ===== drag window =====
    local function dragWin(handle)
        local dragging, startIn, startC, fs, active
        handle.InputBegan:Connect(function(i)
            if not isPointer(i) then return end
            if dragging then return end
            dragging = true
            active = i
            startIn = Vector2.new(i.Position.X, i.Position.Y)
            fs = frame.AbsoluteSize
            startC = screenPos(frame) + fs / 2
            if W.DragOutline then
                ghost.Position = UDim2.fromOffset(screenPos(frame).X, screenPos(frame).Y)
                ghost.Size = UDim2.fromOffset(fs.X, fs.Y); ghost.Visible = true
            end
            i.Changed:Connect(function()
                if i.UserInputState == Enum.UserInputState.End then
                    dragging = false
                    if ghost.Visible then
                        ghost.Visible = false
                        local vp = gui.AbsoluteSize
                        local c = screenPos(ghost) + fs / 2
                        frame.Position = UDim2.fromScale(c.X / vp.X, c.Y / vp.Y)
                    end
                end
            end)
        end)
        W.Conns[#W.Conns + 1] = UIS.InputChanged:Connect(function(i)
            if not dragging or not isMove(i) then return end
            -- di HP hanya ikuti jari yang memulai drag (bukan jari di joystick / kamera)
            if active.UserInputType == Enum.UserInputType.Touch and i ~= active then return end
            W.Moved = true
            local vp = gui.AbsoluteSize
            local c = startC + (Vector2.new(i.Position.X, i.Position.Y) - startIn)
            c = Vector2.new(math.clamp(c.X, fs.X / 2 - fs.X * 0.6, vp.X - fs.X / 2 + fs.X * 0.6), math.clamp(c.Y, fs.Y / 2, vp.Y - 30))
            if ghost.Visible then
                ghost.Position = UDim2.fromOffset(c.X - fs.X / 2, c.Y - fs.Y / 2)
            else
                frame.Position = UDim2.fromScale(c.X / vp.X, c.Y / vp.Y)
            end
        end)
    end
    dragWin(header); dragWin(brand)

    -- drag halus: melacak SATU input (jari / mouse) yang menyentuh objek, dibaca tiap frame,
    -- jadi tidak terpengaruh jari lain (joystick) dan posisinya selalu menempel di jari.
    local function trackDrag(obj, onStart, onMove)
        local active, startIn
        local function cur()
            if active.UserInputType == Enum.UserInputType.Touch then
                return Vector2.new(active.Position.X, active.Position.Y)
            end
            return UIS:GetMouseLocation()
        end
        obj.InputBegan:Connect(function(i)
            if active or not isPointer(i) then return end
            active = i
            startIn = cur()
            onStart()
            local ch
            ch = i.Changed:Connect(function()
                if i.UserInputState == Enum.UserInputState.End or i.UserInputState == Enum.UserInputState.Cancel then
                    if active == i then active = nil end
                    ch:Disconnect()
                end
            end)
        end)
        W.Conns[#W.Conns + 1] = __SV_RS(function()
            if active then onMove(cur() - startIn) end
        end)
        W.Conns[#W.Conns + 1] = UIS.InputEnded:Connect(function(i)
            if active and (i == active or (active.UserInputType == Enum.UserInputType.MouseButton1 and i.UserInputType == Enum.UserInputType.MouseButton1)) then active = nil end
        end)
    end

    -- ===== tombol melayang =====
    local fbtn = mk("TextButton", {
        Name = "Toggle", Position = UDim2.new(0, 14, 0.5, -22), Size = UDim2.fromOffset(46, 46),
        BackgroundColor3 = "Side", Glass = false, Text = "", AutoButtonColor = false, ZIndex = 60, Parent = gui,
    })
    corner(fbtn, 11, true); stroke(fbtn, "Stroke", 1)
    local fImg = mk("ImageLabel", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(28, 28), BackgroundTransparency = 1, Parent = fbtn })
    local moved = 0
    do
        local startPos
        trackDrag(fbtn, function()
            moved = 0; startPos = screenPos(fbtn)
        end, function(d)
            moved = math.max(moved, d.Magnitude)
            if moved > 6 then
                local vp = gui.AbsoluteSize
                local p = startPos + d
                fbtn.Position = UDim2.fromOffset(math.clamp(p.X, 0, vp.X - 46), math.clamp(p.Y, 0, vp.Y - 46))
            end
        end)
    end

    -- ===== dynamic island (gaya Ouroboros: logo bulat | judul | gelombang + jumlah notif) =====
    local ISL_BG   = Color3.fromRGB(14, 15, 19)
    local ISL_MUTE = Color3.fromRGB(138, 144, 158)
    local ISL_TXT2 = Color3.fromRGB(196, 200, 210)
    local ISL_H    = 36
    local islTitle = opts.Title or "Sevoice"
    local island = mk("TextButton", {
        Name = "Island", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 8), Size = UDim2.fromOffset(192, ISL_H),
        BackgroundColor3 = ISL_BG, Text = "", AutoButtonColor = false, ClipsDescendants = true, ZIndex = 60, Parent = gui,
    })
    round(island)
    local iLogoBg = mk("Frame", { Size = UDim2.fromOffset(28, 28), Position = UDim2.fromOffset(4, 4), BackgroundColor3 = Color3.fromRGB(30, 32, 40), BorderSizePixel = 0, Parent = island })
    round(iLogoBg); stroke(iLogoBg, Color3.fromRGB(44, 47, 58), 1)
    local iLogo = mk("ImageLabel", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(20, 20), BackgroundTransparency = 1, Image = LOGO, ScaleType = Enum.ScaleType.Fit, Parent = iLogoBg })
    local iTitle = label(island, islTitle, 12, ISL_MUTE, FM)
    iTitle.Position = UDim2.fromOffset(42, 0); iTitle.Size = UDim2.new(1, -104, 1, 0); iTitle.TextTruncate = Enum.TextTruncate.AtEnd; iTitle.RichText = false
    local iCount = label(island, "0", 13, ISL_TXT2, FM, Enum.TextXAlignment.Right)
    iCount.AnchorPoint = Vector2.new(1, 0.5); iCount.Position = UDim2.new(1, -12, 0.5, 0); iCount.Size = UDim2.fromOffset(18, 20)

    -- gelombang selalu tampil & bergerak -> island tidak berubah ukuran / berkedip
    local wave = mk("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -34, 0.5, 0), Size = UDim2.fromOffset(27, 18), BackgroundTransparency = 1, Parent = island })
    local IDLE_H = { 4, 4, 4, 4, 4 }
    local bars = {}
    for i = 1, 5 do
        bars[i] = mk("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, (i - 1) * 6, 0.5, 0), Size = UDim2.fromOffset(3, IDLE_H[i]), BackgroundColor3 = Th.Accent, BorderSizePixel = 0, Parent = wave })
        round(bars[i])
    end
    local hover, notifToken, notifOn = false, 0, false
    local function barColor()
        for _, b in ipairs(bars) do b.BackgroundColor3 = Th.Accent end
    end
    W:_hook(barColor)

    function W:_island()
        local vp = gui.AbsoluteSize
        island.Visible = (self.IslandMode ~= "Hidden") and not self.Booting
        local size, compact = nil, false
        if notifOn then size = UDim2.fromOffset(math.min(300, vp.X * 0.8), ISL_H)
        elseif self.IslandMode == "Always" or hover then size = UDim2.fromOffset(192, ISL_H)
        else size = UDim2.fromOffset(40, ISL_H); compact = true end
        tw(island, 0.22, { Size = size })
        iCount.Text = tostring(self.Notifs)
        iCount.Visible = not compact; wave.Visible = not compact; iTitle.Visible = not compact
    end
    island.MouseEnter:Connect(function() hover = true; W:_island() end)
    island.MouseLeave:Connect(function() hover = false; W:_island() end)

    -- drag island
    local imoved = 0
    do
        local startC
        trackDrag(island, function()
            imoved = 0
            startC = screenPos(island) + Vector2.new(island.AbsoluteSize.X / 2, 0)
        end, function(d)
            imoved = math.max(imoved, d.Magnitude)
            if imoved > 6 then
                local vp = gui.AbsoluteSize
                local half = math.min(island.AbsoluteSize.X / 2, vp.X / 2)
                local pp = startC + d
                island.Position = UDim2.new(math.clamp(pp.X, half, vp.X - half) / vp.X, 0, 0, math.clamp(pp.Y, 0, vp.Y - ISL_H - 4))
            end
        end)
    end

    -- gelombang: animasi murni (tidak membaca audio sama sekali) -> ringan, selalu bergelombang.
    -- hanya diperbarui saat island terlihat, ~30x/detik, dan Size hanya ditulis kalau berubah.
    do
        local wt2, acc = 0, 0
        local lastH = {}
        W.Conns[#W.Conns + 1] = __SV_HB(function(dt)
            if not (island.Visible and wave.Visible) then return end
            acc += dt
            if acc < 1 / 30 then return end
            wt2 += acc; acc = 0
            for i, b in ipairs(bars) do
                -- gelombang berjalan dari kiri ke kanan, tiap bar sedikit beda fase
                local h = math.floor(4 + 12 * (0.5 + 0.5 * math.sin(wt2 * 4.2 - i * 0.95)) + 0.5)
                if lastH[i] ~= h then lastH[i] = h; b.Size = UDim2.fromOffset(3, h) end
            end
        end)
    end
    -- teks manual "now playing" (opsional): W:SetNowPlaying("Judul lagu") / W:SetNowPlaying(nil)
    function W:SetNowPlaying(text)
        self.NowPlaying = text
        iTitle.Text = text or islTitle
    end
    function W:_islandNotify(title, col)
        notifToken += 1
        local tok = notifToken
        notifOn = true
        iTitle.Text = (tostring(title):gsub("<[^>]+>", ""))
        iTitle.TextColor3 = (typeof(col) == "Color3") and col or Th.Accent
        self:_island()
        task.delay(2.6, function()
            if tok ~= notifToken then return end
            notifOn = false
            iTitle.Text = W.NowPlaying or islTitle
            iTitle.TextColor3 = ISL_MUTE
            if W.Alive then W:_island() end
        end)
    end

    -- ikon logo: window tampil = ikon kotak, window disembunyikan = logo
    function W:_brand()
        -- logo tetap sama saat window dibuka maupun disembunyikan
        fImg.Image = self.ToggleLogo or TOGGLE_LOGO; fImg.ImageColor3 = Color3.new(1, 1, 1); fImg.Size = UDim2.fromOffset(34, 34)
        iLogo.Image = LOGO
    end
    -- ganti logo di tombol kotak (toggle). src: asset id / rbxassetid:// / nil = kembali ke bawaan
    function W:SetToggleLogo(src) self.ToggleLogo = src; self:_brand() end
    function W:SetToggleMode(m)
        self.ToggleMode = m
        fbtn.Visible = (not self.Booting) and ((m == "Always") or (m == "Mobile only" and isTouch()))
    end
    function W:SetIslandMode(m) self.IslandMode = m; self:_island() end
    function W:SetDim(v) self.DimOn = v and true or false; dim.Visible = self.DimOn and frame.Visible end
    function W:SetTransparent(v)
        GlassOn = v and true or false
        reglass()
        local t = GlassOn and 1 or 0
        covTop.BackgroundTransparency = t; covBot.BackgroundTransparency = t
        reapply()
        self:_blur()
        for _, p in ipairs(self.PageList) do
            for _, c in ipairs(p.Cards) do c.SyncHeader() end
        end
    end
    W.SetGlass = W.SetTransparent
    -- blur di belakang menu (efek kaca buram). Hanya aktif saat glass nyala dan menu terlihat.
    function W:_blur()
        local on = GlassOn and self.BlurOn and frame.Visible and self.Alive
        tw(blur, 0.25, { Size = on and self.BlurSize or 0 })
    end
    function W:SetBlur(v) self.BlurOn = v and true or false; self:_blur() end
    function W:SetBlurAmount(a) self.BlurSize = math.clamp(tonumber(a) or 14, 0, 40); self:_blur() end
    function W:SetTransparentAmount(a)
        GlassT = math.clamp(tonumber(a) or 0.3, 0.03, 0.7)
        if GlassOn then reglass() end
    end
    function W:SetDragStyle(s) self.DragOutline = (s == "Outline") end
    if opts.Glass ~= false then setCornerMul(1.5); W:SetTransparent(true) end   -- glass default nyala (CreateWindow({Glass=false}) untuk mematikan)

    function W:SetVisible(v)
        frame.Visible = v
        if self._blur then self:_blur() end
        dim.Visible = v and self.DimOn
        if not v then self:ClosePopup(); self:CloseFeatures() else self.Notifs = 0; self:_island() end
        self:_brand()
    end
    function W:IsVisible() return frame.Visible end

    fbtn.MouseButton1Click:Connect(function()
        if moved > 6 then return end
        W:SetVisible(not frame.Visible)
    end)
    island.MouseButton1Click:Connect(function()
        if imoved > 6 then return end
        W:SetVisible(not frame.Visible)
    end)
    minBtn.MouseButton1Click:Connect(function() W:SetVisible(false) end)

    W.Conns[#W.Conns + 1] = UIS.InputBegan:Connect(function(i, gp)
        if gp or not W.Alive or W.Booting then return end
        if i.KeyCode == W.ToggleKey then W:SetVisible(not frame.Visible) end
    end)

    -- ===== background image =====
    -- tint: hanya untuk foto latar bawaan yang netral (DEFAULT_BG_TINT); ImageColor3 mengalikan warna gambar dengan Accent tema
    function W:_bgTint() bgImg.ImageColor3 = self.BgTintOn and Th.Accent or Color3.new(1, 1, 1) end
    W:_hook(function() W:_bgTint() end)
    -- foto latar bawaan ikut tema: ganti ke versi warna yang cocok tiap tema berubah
    -- (tidak menyentuh foto buatan user / opts.Background)
    W:_hook(function()
        if not W.BgThemed then return end
        local id = themeBg()
        if id == W.DefaultBg then return end
        W.DefaultBg = id
        if W.BgIsDefault then bgImg.Image = id end
    end)
    function W:SetBackground(src, opacity)
        if opacity then bgImg.ImageTransparency = 1 - math.clamp(opacity / 100, 0, 1) end
        if src == nil then bgImg.Visible = false; return end
        self.BgIsDefault = (src == self.DefaultBg)
        self.BgTintOn = self.BgIsDefault and self.DefaultTint or false
        self:_bgTint()
        bgImg.Image = src; bgImg.Visible = true
        if opacity == nil then bgImg.ImageTransparency = 1 - math.clamp((self.BgOpacity or 40) / 100, 0, 1) end
    end
    function W:SetBackgroundOpacity(o)
        self.BgOpacity = o
        bgImg.ImageTransparency = 1 - math.clamp(o / 100, 0, 1)
    end

    -- ubah teks (angka / rbxassetid:// / URL) jadi sumber gambar yang bisa dipakai ImageLabel.
    -- URL butuh executor dengan writefile + getcustomasset. Return src, atau nil + pesan error.
    function W:ResolveImage(text, fname)
        text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if text == "" then return nil, "kosong" end
        if text:match("^%d+$") then return "rbxassetid://" .. text end
        if text:match("^rbxassetid://") or text:match("^rbxasset://") then return text end
        if text:match("^https?://") then
            if not (has(writefile) and has(getcustomasset)) then return nil, "executor tidak punya writefile/getcustomasset" end
            local ok, res = pcall(function()
                pcall(function() if has(isfolder) and has(makefolder) and not isfolder(W.Folder) then makefolder(W.Folder) end end)
                local data = game:HttpGet(text)
                local p = W.Folder .. "/" .. (fname or "img.png")
                writefile(p, data)
                return getcustomasset(p)
            end)
            if ok and res then return res end
            return nil, "gagal download gambar"
        end
        return nil, "pakai asset id (angka) atau URL"
    end

    -- opsi dari CreateWindow: ToggleLogo, Background, BackgroundOpacity
    if opts.BackgroundOpacity then W.BgOpacity = opts.BackgroundOpacity end
    if not opts.Background and DEFAULT_BG ~= "" then
        W.BgThemed = true
        W.DefaultBg, W.DefaultTint = themeBg(), DEFAULT_BG_TINT
        W:SetBackground(W.DefaultBg)
        task.spawn(function()
            local imgs = {}
            for _, id in pairs(BG_BY_THEME) do imgs[#imgs + 1] = id end
            pcall(function() game:GetService("ContentProvider"):PreloadAsync(imgs) end)
        end)
    end
    if opts.ToggleLogo or opts.Background then
        task.spawn(function()
            if opts.ToggleLogo then
                local src, err = W:ResolveImage(opts.ToggleLogo, "logo.png")
                if src and W.Alive then W:SetToggleLogo(src) else warn("[SevoiceUI] ToggleLogo: " .. tostring(err)) end
            end
            if opts.Background then
                local src, err = W:ResolveImage(opts.Background, "bg_default.png")
                if src and W.Alive then W.BgThemed = false; W.DefaultBg, W.DefaultTint = src, (opts.BackgroundTint == true); W:SetBackground(src) else warn("[SevoiceUI] Background: " .. tostring(err)) end
            end
        end)
    end

    -- ===== weather =====
    local wx = mk("Frame", { Name = "Weather", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 40, ClipsDescendants = true, Parent = frame })
    local parts, weather, wt = {}, "None", 0
    local function clearParts() for _, p in ipairs(parts) do p.f:Destroy() end parts = {} end
    function W:SetWeather(kind)
        weather = kind or "None"
        clearParts()
        if weather == "None" then return end
        local n = (weather == "Rain") and 60 or 42
        for i = 1, n do
            local f = mk("Frame", { BorderSizePixel = 0, Parent = wx })
            local p = { f = f, x = math.random(), y = math.random(), s = 0.5 + math.random() * 0.8, ph = math.random() * 6 }
            if weather == "Snow" then
                f.BackgroundColor3 = Color3.new(1, 1, 1); f.BackgroundTransparency = 0.25
                local d = math.random(3, 6); f.Size = UDim2.fromOffset(d, d); round(f)
            elseif weather == "Rain" then
                f.BackgroundColor3 = Color3.fromRGB(150, 190, 255); f.BackgroundTransparency = 0.5
                f.Size = UDim2.fromOffset(1, math.random(9, 15))
            else
                f.BackgroundColor3 = Color3.fromRGB(255, 160, 200); f.BackgroundTransparency = 0.2
                f.Size = UDim2.fromOffset(6, 4); round(f)
            end
            parts[i] = p
        end
    end
    function W:SetWeatherMode(m)
        wx.Parent = (m == "Screen") and gui or frame
        wx.ZIndex = (m == "Screen") and 40 or 40
    end
    W.Conns[#W.Conns + 1] = __SV_HB(function(dt)
        if weather == "None" or not frame.Visible and wx.Parent == frame then return end
        wt += dt
        for _, p in ipairs(parts) do
            if weather == "Snow" then
                p.y += (0.08 + p.s * 0.1) * dt; p.x += math.sin(wt * p.s + p.ph) * 0.02 * dt
            elseif weather == "Rain" then
                p.y += (0.9 + p.s * 0.5) * dt; p.x -= 0.05 * dt
            else
                p.y += (0.06 + p.s * 0.08) * dt; p.x += (0.03 + math.sin(wt + p.ph) * 0.04) * dt
            end
            if p.y > 1.02 then p.y = -0.03; p.x = math.random() end
            if p.x > 1.02 then p.x = -0.02 elseif p.x < -0.03 then p.x = 1.01 end
            p.f.Position = UDim2.fromScale(p.x, p.y)
        end
    end)

    -- ===== density =====
    function W:SetDensity(mode)
        local m = (mode == "Compact") and 0.6 or (mode == "Comfortable") and 1.5 or 1
        for i = #DensLists, 1, -1 do
            local d = DensLists[i]
            if d[1].Parent then d[1].Padding = UDim.new(0, math.floor(d[2] * m + 0.5)) else table.remove(DensLists, i) end
        end
    end
    function W:SetCorner(px) setCornerMul(px / 8) end

    -- ===== responsif =====
    local brandTexts = { bt, bv }
    function W:ApplyScale()
        local vp = gui.AbsoluteSize
        if vp.X < 10 or vp.Y < 10 then vp = viewport() end
        local s = math.clamp(math.min(vp.Y / 470, vp.X / 600), 0.55, 1.3) * self.UIScaleMul
        uiscale.Scale = s
        if introScale and introScale.Parent then introScale.Scale = math.clamp(math.min(vp.Y / 470, vp.X / 600), 0.6, 1.25) end
        local top = (self.IslandMode ~= "Hidden") and 50 or 6          -- sisakan ruang untuk dynamic island
        local availH = math.max(120, vp.Y - top - 6)
        local aw, ah = vp.X / s, availH / s
        local w, h
        if self.Adaptive then
            w = math.clamp(aw * 0.92, 380, 780); h = math.clamp(ah * 0.96, 270, 480)
        else
            w, h = 680, 380
        end
        w = math.min(w, aw - 6); h = math.min(h, ah - 2)
        frame.Size = UDim2.fromOffset(w, h)
        self.W, self.H = w, h
        if not self.Moved then
            frame.Position = UDim2.fromScale(0.5, (top + availH / 2) / vp.Y)
        end

        local compact = w < 560
        self.Compact = compact
        local sw = compact and 58 or 168
        if GL then
            side.Position = UDim2.fromOffset(8, 8); side.Size = UDim2.new(0, sw - 8, 1, -16)
            sw = sw + 6
        else
            side.Size = UDim2.new(0, sw, 1, 0)
        end
        content.Position = UDim2.fromOffset(sw, 0); content.Size = UDim2.new(1, -sw, 1, 0)
        for _, o in ipairs(brandTexts) do o.Visible = not compact end
        logo.Position = UDim2.fromOffset(compact and 14 or 13, 16)
        fn.Visible = not compact; fg.Visible = not compact; fchev.Visible = not compact
        av.Position = UDim2.fromOffset(compact and 5 or 6, 10); avHide.Position = av.Position
        for _, p in ipairs(self.PageList) do p.NavText.Visible = not compact end

        local cw = w - sw
        local small = cw < 340
        searchF.Size = small and UDim2.fromOffset(34, 30) or UDim2.fromOffset(math.clamp(cw * 0.34, 110, 200), 30)
        sLbl.Visible = not small
        sIc.Position = small and UDim2.new(0.5, -7, 0.5, 0) or UDim2.new(0, 10, 0.5, 0)
        W.HeaderTitle.Size = UDim2.new(1, -(searchF.Size.X.Offset + 100), 1, GL and -10 or 0)
        if W.HeaderGreet then W.HeaderGreet.Size = UDim2.new(1, -(searchF.Size.X.Offset + 100), 0, 11) end

        local single = cw < 470
        self.Single = single
        for _, p in ipairs(self.PageList) do p:Layout(single) end
        if self.Feat then self:CloseFeatures() end
    end
    W:ApplyScale()
    pcall(function()
        W.Conns[#W.Conns + 1] = workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function() W:ApplyScale(); W:_island() end)
    end)
    W.Conns[#W.Conns + 1] = gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() W:ApplyScale() end)
    W:SetToggleMode("Always")
    W:_island()
    W:_brand()
    W:_hook(function() W:_brand() end)

    -- ===== navigasi =====
    local function refreshNav()
        for _, p in ipairs(W.PageList) do
            local on = (p == W.Current)
            p.NavBtn.BackgroundTransparency = on and 0 or 1
            p.NavText.TextColor3 = on and Th.Text or Th.Muted
            setIc(p.NavIcon, on and Th.Text or Th.Muted)
        end
    end
    W:_hook(refreshNav)

    local function selectPage(page)
        for _, p in ipairs(W.PageList) do p.Scroll.Visible = (p == page) end
        W.Current = page
        for _, c in ipairs(W.HeaderIconHolder:GetChildren()) do c:Destroy() end
        local hi = icon(W.HeaderIconHolder, page.Icon, 22, "Accent")
        hi.Size = UDim2.fromScale(1, 1)
        W.HeaderTitle.Text = page.Name
        refreshNav()
        -- gulirkan daftar tab supaya tab aktif selalu kelihatan
        pcall(function()
            local b = page.NavBtn
            local sc = uiscale.Scale
            local top = (b.AbsolutePosition.Y - nav.AbsolutePosition.Y) / sc + nav.CanvasPosition.Y
            local bot = top + b.AbsoluteSize.Y / sc
            local viewH = nav.AbsoluteSize.Y / sc
            if top < nav.CanvasPosition.Y then
                nav.CanvasPosition = Vector2.new(0, top)
            elseif bot > nav.CanvasPosition.Y + viewH then
                nav.CanvasPosition = Vector2.new(0, bot - viewH)
            end
        end)
        W:ClosePopup()
    end
    W.SelectPage = function(self, name)
        local p = self.Pages[name]
        if p then selectPage(p) end
    end
    foot.MouseButton1Click:Connect(function()
        local home = W.Pages["Home"] or W.PageList[1]
        if home then selectPage(home) end
    end)

    -- sorotan ala tutorial: kotak + garis tebal warna Accent (ikut tema), berdenyut beberapa detik
    function W:_flash(f)
        if self._hl then
            pcall(function() self._hl.conn:Disconnect() end)
            pcall(function() self._hl.fill:Destroy() end)
            self._hl.dead = true
            self._hl = nil
        end
        local fill = mk("Frame", {
            Name = "Spotlight", Size = UDim2.new(1, 12, 1, 10), Position = UDim2.fromOffset(-6, -5),
            BackgroundColor3 = "Accent", BackgroundTransparency = 0.88, BorderSizePixel = 0, ZIndex = 8, Glass = false, Parent = f,
        })
        corner(fill, 9)
        local st = stroke(fill, "Accent", 2)
        local hl = { fill = fill, dead = false }
        self._hl = hl

        local function close()
            if hl.dead then return end
            hl.dead = true
            if self._hl == hl then self._hl = nil end
            pcall(function() hl.conn:Disconnect() end)
            tw(fill, 0.35, { BackgroundTransparency = 1 })
            tw(st, 0.35, { Transparency = 1 })
            task.delay(0.4, function() pcall(function() fill:Destroy() end) end)
        end
        -- tap di area sorotan = tutorial selesai
        hl.conn = UIS.InputBegan:Connect(function(i)
            if not isPointer(i) then return end
            local p, s2 = f.AbsolutePosition, f.AbsoluteSize
            local x, y = i.Position.X, i.Position.Y
            if x >= p.X and x <= p.X + s2.X and y >= p.Y and y <= p.Y + s2.Y then task.delay(0.25, close) end
        end)
        task.spawn(function()
            local t0 = os.clock()
            while not hl.dead and fill.Parent and os.clock() - t0 < 6 do
                tw(st, 0.55, { Transparency = 0.55 }); tw(fill, 0.55, { BackgroundTransparency = 0.94 })
                task.wait(0.55)
                if hl.dead then break end
                tw(st, 0.55, { Transparency = 0 }); tw(fill, 0.55, { BackgroundTransparency = 0.84 })
                task.wait(0.55)
            end
            close()
        end)
    end

    function W:CountFeatures()
        local total, tabs = 0, 0
        for _, p in ipairs(self.PageList) do
            local n = 0
            for _, card in ipairs(p.Cards) do
                for _, it in ipairs(card.Items) do
                    if it.Title and it.Title ~= "" and it.Type then n += 1 end
                end
            end
            if n > 0 then total += n; tabs += 1 end
        end
        return total, tabs
    end

    -- ===== overlay Features (search) =====
    local TYPE_ICON = { Toggle = "eye", Slider = "sliders-horizontal", Dropdown = "list", Button = "mouse-pointer-click", Input = "pencil-line", Keybind = "keyboard", Color = "palette" }
    function W:CloseFeatures()
        if self.Feat then pcall(function() self.Feat.blocker:Destroy() end); pcall(function() self.Feat.panel:Destroy() end); self.Feat = nil end
    end
    function W:OpenFeatures()
        self:ClosePopup()
        if self.Feat then return end
        local blocker = mk("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45, Text = "", AutoButtonColor = false, ZIndex = 60, Parent = frame })
        corner(blocker, 12)
        local pw, ph = math.min(self.W - 24, 540), self.H - 24
        local panel = mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(pw, ph), BackgroundColor3 = "Side", Glass = "Pop", BorderSizePixel = 0, ZIndex = 61, Parent = frame })
        corner(panel, 12); stroke(panel, "Stroke", 1)
        self.Feat = { blocker = blocker, panel = panel }

        local entries, total = {}, 0
        for _, p in ipairs(self.PageList) do
            local its = {}
            for _, card in ipairs(p.Cards) do
                for _, it in ipairs(card.Items) do
                    if it.Title and it.Title ~= "" and it.Type then its[#its + 1] = { it = it, card = card } end
                end
            end
            if #its > 0 then entries[#entries + 1] = { page = p, items = its }; total += #its end
        end

        local hic = icon(panel, "list-checks", 22, "Accent"); hic.Position = UDim2.fromOffset(16, 14)
        local ht = label(panel, "Features", 15, "Text", FB); ht.Position = UDim2.fromOffset(48, 12); ht.Size = UDim2.new(1, -100, 0, 18)
        local hs = label(panel, total .. " features across " .. #entries .. " tabs", 11, "Muted", F); hs.Position = UDim2.fromOffset(48, 30); hs.Size = UDim2.new(1, -100, 0, 14)
        local cl = mk("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 12), Size = UDim2.fromOffset(30, 30), BackgroundTransparency = 1, Text = "", Parent = panel })
        local cli = icon(cl, "x", 18, "Text"); cli.AnchorPoint = Vector2.new(0.5, 0.5); cli.Position = UDim2.fromScale(0.5, 0.5)
        cl.MouseButton1Click:Connect(function() W:CloseFeatures() end)
        blocker.MouseButton1Click:Connect(function() W:CloseFeatures() end)

        local sf = mk("Frame", { Position = UDim2.fromOffset(14, 56), Size = UDim2.new(1, -28, 0, 36), BackgroundColor3 = "Card", BorderSizePixel = 0, Parent = panel })
        corner(sf, 9); stroke(sf, "Stroke", 1)
        local si = icon(sf, "search", 16, "Muted"); si.AnchorPoint = Vector2.new(0, 0.5); si.Position = UDim2.new(0, 12, 0.5, 0)
        local sb = mk("TextBox", {
            Position = UDim2.fromOffset(38, 0), Size = UDim2.new(1, -46, 1, 0), BackgroundTransparency = 1, Text = "",
            PlaceholderText = "Search features", PlaceholderColor3 = "Muted", TextColor3 = "Text", Font = FM, TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false, Parent = sf,
        })
        local lst = mk("ScrollingFrame", {
            Position = UDim2.fromOffset(10, 100), Size = UDim2.new(1, -20, 1, -108), BackgroundTransparency = 1, BorderSizePixel = 0,
            ScrollBarThickness = 3, ScrollBarImageColor3 = "Stroke", CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, Parent = panel,
        })
        list(lst, 3)

        local groups = {}
        for gi, e in ipairs(entries) do
            local hdr = mk("Frame", { Size = UDim2.new(1, -4, 0, 28), BackgroundTransparency = 1, LayoutOrder = gi * 1000, Parent = lst })
            local gic = icon(hdr, e.page.Icon, 15, "Accent"); gic.Position = UDim2.fromOffset(8, 7)
            local gl = label(hdr, string.upper(e.page.Name), 11, "Muted", FM); gl.Position = UDim2.fromOffset(32, 0); gl.Size = UDim2.new(1, -70, 1, 0)
            local gn = label(hdr, tostring(#e.items), 11, "Muted", FM, Enum.TextXAlignment.Right); gn.Position = UDim2.new(1, -40, 0, 0); gn.Size = UDim2.fromOffset(34, 28)
            local g = { hdr = hdr, rows = {} }
            groups[#groups + 1] = g
            for ri, en in ipairs(e.items) do
                local b = mk("TextButton", { Size = UDim2.new(1, -4, 0, 46), BackgroundColor3 = "Row", BackgroundTransparency = 1, Text = "", AutoButtonColor = false, LayoutOrder = gi * 1000 + ri, Parent = lst })
                corner(b, 8)
                local ib = icon(b, TYPE_ICON[en.it.Type] or "circle", 17, "Muted"); ib.Position = UDim2.fromOffset(12, 14)
                local tl = label(b, en.it.Title, 13, "Text", FM); tl.Position = UDim2.fromOffset(44, 6); tl.Size = UDim2.new(1, -86, 0, 18); tl.TextTruncate = Enum.TextTruncate.AtEnd
                local cl2 = label(b, en.card.TitleRaw or "", 11, "Muted", F); cl2.Position = UDim2.fromOffset(44, 24); cl2.Size = UDim2.new(1, -86, 0, 14); cl2.TextTruncate = Enum.TextTruncate.AtEnd
                local ar = icon(b, "arrow-up-right", 16, "Muted"); ar.AnchorPoint = Vector2.new(1, 0.5); ar.Position = UDim2.new(1, -12, 0.5, 0)
                b.MouseEnter:Connect(function() b.BackgroundTransparency = 0.4 end)
                b.MouseLeave:Connect(function() b.BackgroundTransparency = 1 end)
                b.MouseButton1Click:Connect(function()
                    W:CloseFeatures()
                    selectPage(e.page)
                    if en.card.SetOpen then en.card.SetOpen(true) end
                    if en.it.Open then safe("feature-open", en.it.Open) end
                    task.spawn(function()
                        task.wait(0.15)
                        local sc = e.page.Scroll
                        local y = (en.it.Frame.AbsolutePosition.Y - sc.AbsolutePosition.Y) / uiscale.Scale + sc.CanvasPosition.Y - 10
                        sc.CanvasPosition = Vector2.new(0, math.max(0, y))
                        W:_flash(en.it.Frame)
                    end)
                end)
                g.rows[#g.rows + 1] = { b = b, t = string.lower(en.it.Title), c = string.lower(en.card.TitleRaw or "") }
            end
        end
        sb:GetPropertyChangedSignal("Text"):Connect(function()
            local q = string.lower(sb.Text)
            for _, g in ipairs(groups) do
                local any = false
                for _, r in ipairs(g.rows) do
                    local vis = (q == "") or r.t:find(q, 1, true) ~= nil or r.c:find(q, 1, true) ~= nil
                    r.b.Visible = vis
                    if vis then any = true end
                end
                g.hdr.Visible = any
            end
        end)
        -- tidak auto-focus: daftar fitur ditampilkan dulu, keyboard baru muncul kalau kotak Search diketuk
    end
    searchF.MouseButton1Click:Connect(function() W:OpenFeatures() end)

    -- ===== halaman =====
    function W:AddPage(o)
        local page = { Name = o.Name, Icon = o.Icon or "circle", Cards = {}, Win = W, NextCol = 1 }

        local btn = mk("TextButton", { Size = UDim2.new(1, 0, 0, 36), BackgroundColor3 = "Row", BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = nav })
        corner(btn, 8)
        local ic = icon(btn, page.Icon, 18, "Muted"); ic.Position = UDim2.fromOffset(12, 9)
        local tx = label(btn, o.Name, 13, Th.Muted, FM)
        tx.Position = UDim2.fromOffset(40, 0); tx.Size = UDim2.new(1, -44, 1, 0); tx.Visible = not W.Compact
        page.NavBtn, page.NavText, page.NavIcon = btn, tx, ic
        btn.MouseButton1Click:Connect(function() selectPage(page) end)

        local scroll = mk("ScrollingFrame", {
            Name = o.Name, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0,
            ScrollBarThickness = 3, ScrollBarImageColor3 = "Stroke", CanvasSize = UDim2.new(),
            AutomaticCanvasSize = Enum.AutomaticSize.Y, Visible = false, Parent = holder,
        })
        -- padding dipasang di frame biasa (bukan di ScrollingFrame) karena UIPadding di ScrollingFrame
        -- tidak mengurangi lebar scale anak -> kolom kanan melebihi kotak window.
        local root = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = scroll })
        pad(root, 14, 4, 16, 14)
        local cols = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = root })
        list(cols, 10, Enum.FillDirection.Horizontal)
        page.Cols = {}
        for i = 1, 2 do
            local c = mk("Frame", { Size = UDim2.new(0.5, -5, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = i, Parent = cols })
            list(c, 10)
            page.Cols[i] = c
        end
        page.Scroll = scroll

        function page:Layout(single)
            if single then
                self.Cols[2].Visible = false
                self.Cols[1].Size = UDim2.new(1, 0, 0, 0)
                for idx, card in ipairs(self.Cards) do card.Frame.Parent = self.Cols[1]; card.Frame.LayoutOrder = idx end
            else
                self.Cols[2].Visible = true
                self.Cols[1].Size = UDim2.new(0.5, -5, 0, 0)
                local n = { 0, 0 }
                for _, card in ipairs(self.Cards) do
                    n[card.Col] += 1
                    card.Frame.Parent = self.Cols[card.Col]; card.Frame.LayoutOrder = n[card.Col]
                end
            end
        end

        -- ===== kartu =====
        function page:AddCard(co)
            local colIdx = co.Column or self.NextCol
            self.NextCol = (colIdx == 1) and 2 or 1
            local card = { Win = W, Page = self, Items = {}, Col = colIdx, TitleRaw = co.Title or "", TitleLower = string.lower(co.Title or "") }
            local cf = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = "Card", BorderSizePixel = 0, ClipsDescendants = true, Parent = self.Cols[colIdx] })
            corner(cf, 10); stroke(cf, "Stroke", 1)
            local wrap = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = cf })
            list(wrap, 0)
            card.Frame = cf

            local hd = mk("TextButton", { Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = "CardHd", BorderSizePixel = 0, Text = "", AutoButtonColor = false, LayoutOrder = 1, Parent = wrap })
            corner(hd, 10)
            -- penutup sudut bawah header (hanya saat kartu terbuka) supaya sisi bawah tetap lurus
            local hdFill = mk("Frame", { Size = UDim2.new(1, 0, 0, 10), Position = UDim2.new(0, 0, 1, -10), BackgroundColor3 = "CardHd", BorderSizePixel = 0, Parent = hd })
            local hi = icon(hd, co.Icon or "circle", 17, "Accent"); hi.Position = UDim2.fromOffset(12, 11)
            local ht = label(hd, co.Title or "", 13, "Text", FB)
            ht.Position = UDim2.fromOffset(38, 0); ht.Size = UDim2.new(1, -72, 1, 0); ht.TextTruncate = Enum.TextTruncate.AtEnd
            local chev = icon(hd, "chevron-down", 16, "Muted"); chev.AnchorPoint = Vector2.new(1, 0.5); chev.Position = UDim2.new(1, -12, 0.5, 0)

            local body = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 2, Parent = wrap })
            G3.card(cf, wrap)
            pad(body, 14, 10, 14, 14)
            dlist(body, 9)
            card.Body = body
            local open = true
            local function setOpen(v)
                open = v
                body.Visible = v
                hdFill.Visible = v and not GlassOn
                local id = resolveIcon(v and "chevron-down" or "chevron-right")
                if id and chev:IsA("ImageLabel") then chev.Image = id end
            end
            card.SetOpen = setOpen
            card.SyncHeader = function() hdFill.Visible = open and not GlassOn end
            card.SyncHeader()
            hd.MouseButton1Click:Connect(function() setOpen(not open) end)
            if co.Collapsed then setOpen(false) end

            local function reg(f, title, typ)
                card.Items[#card.Items + 1] = { Frame = f, Text = string.lower(title or ""), Title = title, Type = typ, Open = card.CurOpen }
            end
            local function row(h, title, typ)
                local f = mk("Frame", { Size = UDim2.new(1, 0, 0, h), BackgroundTransparency = 1, LayoutOrder = #card.Items + 1, Parent = card.Cur or body })
                reg(f, title, typ)
                return f
            end
            local function register(o2, obj)
                pcall(function() obj.Default = obj:Get() end)
                if o2.id then W.Elements[o2.id] = obj end
            end

            -- ----- Toggle -----
            function card:Toggle(o2)
                local hasDesc = o2.Desc and o2.Desc ~= ""
                local rowH = hasDesc and 40 or 30
                local f = row(rowH, o2.Title, "Toggle")
                -- Expand = true: tanda v di sebelah switch untuk membuka panel (obj:Sub(fn) mengisi panel)
                local head, sub, sideW = f, nil, 56
                if o2.Expand then
                    sideW = 86
                    f.Size = UDim2.new(1, 0, 0, 0); f.AutomaticSize = Enum.AutomaticSize.Y
                    list(f, 6)
                    head = mk("Frame", { Size = UDim2.new(1, 0, 0, rowH), BackgroundTransparency = 1, LayoutOrder = 1, Parent = f })
                    sub = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false, LayoutOrder = 2, Parent = f })
                    pad(sub, 8, 0, 0, 2)
                    dlist(sub, 9)
                end
                local t = label(head, o2.Title or "", 13, "Text", FM)
                t.Size = UDim2.new(1, -sideW, 0, hasDesc and 20 or 30); t.TextTruncate = Enum.TextTruncate.AtEnd
                if hasDesc then
                    local d = label(head, o2.Desc, 11, "Muted", F)
                    d.Position = UDim2.fromOffset(0, 21); d.Size = UDim2.new(1, -sideW, 0, 14); d.TextTruncate = Enum.TextTruncate.AtEnd
                end
                local sw = mk("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(42, 24), BackgroundColor3 = Th.Off, BorderSizePixel = 0, Parent = head })
                round(sw)
                local knob = mk("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 3, 0.5, 0), Size = UDim2.fromOffset(18, 18), BackgroundColor3 = Th.Knob, BorderSizePixel = 0, Parent = sw })
                round(knob)
                knob.ZIndex = 3
                G3.rim(sw); G3.deco(sw, "down", 1); G3.deco(knob, "ball", 1)
                local click = mk("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", Parent = head })
                local cb = o2.Callback or function() end
                local obj = { Frame = f, Value = false, Id = o2.id }
                if sub then
                    local xb = mk("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -48, 0.5, 0), Size = UDim2.fromOffset(30, 26), BackgroundTransparency = 1, Text = "", Parent = head })
                    local xi = icon(xb, "chevron-down", 16, "Muted")
                    xi.AnchorPoint = Vector2.new(0.5, 0.5); xi.Position = UDim2.fromScale(0.5, 0.5)
                    local function setExp(v)
                        sub.Visible = v
                        local id = resolveIcon(v and "chevron-up" or "chevron-down")
                        if id and xi:IsA("ImageLabel") then xi.Image = id
                        elseif xi:IsA("TextLabel") then xi.Text = v and "^" or "v" end
                    end
                    if xi:IsA("TextLabel") then xi.Text = "v" end
                    xb.MouseButton1Click:Connect(function() setExp(not sub.Visible) end)
                    obj.SetExpanded = setExp
                    function obj:Sub(fn)
                        card.Cur, card.CurOpen = sub, function() setExp(true) end
                        local ok, err = pcall(fn, card)
                        card.Cur, card.CurOpen = nil, nil
                        if not ok then warn("[SevoiceUI] Sub: " .. tostring(err)) end
                    end
                end
                local function visual(v, instant)
                    local p1 = { BackgroundColor3 = v and Th.Accent or Th.Off }
                    local p2 = { Position = v and UDim2.new(1, -21, 0.5, 0) or UDim2.new(0, 3, 0.5, 0), BackgroundColor3 = v and Th.OnKnob or Th.Knob }
                    if instant then for k, x in pairs(p1) do sw[k] = x end; for k, x in pairs(p2) do knob[k] = x end
                    else tw(sw, 0.15, p1); tw(knob, 0.15, p2) end
                end
                function obj:Set(v, silent)
                    v = v and true or false
                    self.Value = v
                    visual(v)
                    if not silent then call("Toggle:" .. (o2.Title or "?"), cb, v) end
                end
                obj.SetValue = obj.Set
                function obj:Get() return self.Value end
                obj.GetValue = obj.Get
                function obj:SetVisible(v) f.Visible = v end
                W:_hook(function() visual(obj.Value, true) end)
                click.MouseButton1Click:Connect(function() obj:Set(not obj.Value) end)
                if o2.Value then
                    obj:Set(true, true)
                    W.Pending[#W.Pending + 1] = function() call("Init-Toggle:" .. (o2.Title or "?"), cb, true) end
                end
                register(o2, obj)
                return obj
            end

            -- ----- Slider -----
            function card:Slider(o2)
                local f = row(46, o2.Title, "Slider")
                local t = label(f, o2.Title or "", 13, "Text", FM)
                t.Size = UDim2.new(1, -74, 0, 24); t.TextTruncate = Enum.TextTruncate.AtEnd
                local box = mk("TextBox", {
                    AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.fromOffset(60, 24),
                    BackgroundColor3 = "Field", Text = "", TextColor3 = "Text", Font = FM, TextSize = 12, ClearTextOnFocus = false, Parent = f,
                })
                corner(box, 6); stroke(box, "Stroke", 1)
                local track = mk("Frame", { Position = UDim2.new(0, 0, 0, 34), Size = UDim2.new(1, 0, 0, 8), BackgroundColor3 = "Off", BorderSizePixel = 0, Parent = f })
                round(track)
                local fill = mk("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = "Accent", BorderSizePixel = 0, Parent = track })
                round(fill)
                local thumb = mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(18, 18), BackgroundColor3 = "Accent", BorderSizePixel = 0, ZIndex = 3, Parent = track })
                round(thumb)
                G3.deco(track, "down", 2); G3.deco(thumb, "ball", 1)
                local hit = mk("TextButton", { Position = UDim2.new(0, -6, 0, 26), Size = UDim2.new(1, 12, 0, 22), BackgroundTransparency = 1, Text = "", Parent = f })

                local min, max = o2.Min or 0, o2.Max or 100
                local dec = o2.Rounding or 0
                local suffix = o2.Suffix or ""
                local cb = o2.Callback or function() end
                local obj = { Frame = f, Value = min, Id = o2.id }
                local function fmt(v)
                    if dec <= 0 then return tostring(math.floor(v + 0.5)) .. suffix end
                    return string.format("%." .. dec .. "f", v) .. suffix
                end
                function obj:Set(v, silent)
                    v = tonumber(v) or min
                    v = math.clamp(v, min, max)
                    local m = 10 ^ dec
                    v = math.floor(v * m + 0.5) / m
                    self.Value = v
                    local r = (max > min) and ((v - min) / (max - min)) or 0
                    fill.Size = UDim2.fromScale(r, 1)
                    thumb.Position = UDim2.new(r, 0, 0.5, 0)
                    box.Text = fmt(v)
                    if not silent then call("Slider:" .. (o2.Title or "?"), cb, v) end
                end
                obj.SetValue = obj.Set
                function obj:Get() return self.Value end
                obj.GetValue = obj.Get
                function obj:SetVisible(v) f.Visible = v end

                local dragging = false
                local function fromX(x)
                    local w = track.AbsoluteSize.X
                    if w <= 0 then return end
                    obj:Set(min + (max - min) * math.clamp((x - track.AbsolutePosition.X) / w, 0, 1))
                end
                hit.InputBegan:Connect(function(i)
                    if isPointer(i) then
                        dragging = true
                        page.Scroll.ScrollingEnabled = false
                        fromX(i.Position.X)
                    end
                end)
                W.Conns[#W.Conns + 1] = UIS.InputChanged:Connect(function(i)
                    if dragging and isMove(i) then fromX(i.Position.X) end
                end)
                W.Conns[#W.Conns + 1] = UIS.InputEnded:Connect(function(i)
                    if dragging and isPointer(i) then dragging = false; page.Scroll.ScrollingEnabled = true end
                end)
                box.FocusLost:Connect(function()
                    local n = tonumber((box.Text:gsub("[^%d%.%-]", "")))
                    obj:Set(n or obj.Value)
                end)

                obj:Set(o2.Value or min, true)
                W.Pending[#W.Pending + 1] = function() call("Init-Slider:" .. (o2.Title or "?"), cb, obj.Value) end
                register(o2, obj)
                return obj
            end

            -- ----- Button -----
            local function styleButton(b, colr)
                regGlass(b, "Field")
                b.BackgroundColor3 = Th.Field
                b.TextColor3 = (colr and colArg(colr, Th.Text)) or Th.Text
                if typeof(b.TextColor3) ~= "Color3" then b.TextColor3 = Th.Text end
                b.MouseEnter:Connect(function() tw(b, 0.12, { BackgroundColor3 = Th.RowHi }) end)
                b.MouseLeave:Connect(function() tw(b, 0.12, { BackgroundColor3 = Th.Field }) end)
                W:_hook(function() b.BackgroundColor3 = Th.Field end)
            end

            function card:Button(o2)
                local f = row(34, o2.Title or o2.Text, "Button")
                local b = mk("TextButton", {
                    Size = UDim2.fromScale(1, 1), Text = o2.Text or o2.Title or "", Font = FM, TextSize = 13,
                    AutoButtonColor = false, BorderSizePixel = 0, Parent = f,
                })
                corner(b, 7); stroke(b, "Stroke", 1)
                local colr = o2.Color and (type(o2.Color) == "string" and C(o2.Color) or o2.Color) or nil
                styleButton(b, colr)
                if o2.Icon then
                    local ic2 = icon(b, o2.Icon, 16, "Muted"); ic2.AnchorPoint = Vector2.new(0, 0.5); ic2.Position = UDim2.new(0, 14, 0.5, 0)
                    if colr then setIc(ic2, colr) end
                end
                local cb = o2.Callback or function() end
                b.MouseButton1Click:Connect(function() call("Button:" .. (o2.Title or o2.Text or "?"), cb) end)
                local obj = { Frame = f }
                function obj:SetText(s) b.Text = s end
                function obj:SetVisible(v) f.Visible = v end
                return obj
            end

            function card:Buttons(o2)
                local f = row(34, "", nil)
                list(f, 8, Enum.FillDirection.Horizontal)
                local n = #o2.Buttons
                for i, bd in ipairs(o2.Buttons) do
                    local b = mk("TextButton", {
                        Size = UDim2.new(1 / n, -8 * (n - 1) / n, 1, 0), Text = bd.Text or "", Font = FM, TextSize = 12,
                        AutoButtonColor = false, BorderSizePixel = 0, LayoutOrder = i, Parent = f,
                    })
                    corner(b, 7); stroke(b, "Stroke", 1)
                    styleButton(b, bd.Color and (type(bd.Color) == "string" and C(bd.Color) or bd.Color) or nil)
                    b.MouseButton1Click:Connect(function() call("Button:" .. (bd.Text or "?"), bd.Callback) end)
                    card.Items[#card.Items + 1] = { Frame = b, Text = string.lower(bd.Text or ""), Title = bd.Text, Type = "Button" }
                end
                return { Frame = f }
            end

            function card:Label(o2)
                local f = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = #card.Items + 1, Parent = card.Cur or body })
                reg(f, o2.Title or o2.Text, nil)
                local t = label(f, o2.Text or o2.Title or "", o2.Size or 11, o2.Color or "Muted", F)
                t.Size = UDim2.new(1, 0, 0, 0); t.AutomaticSize = Enum.AutomaticSize.Y; t.TextWrapped = true; t.RichText = true
                local obj = { Frame = f }
                function obj:SetText(s) t.Text = s end
                function obj:SetVisible(v) f.Visible = v end
                return obj
            end

            function card:Custom(h) return row(h, "", nil) end

            function card:Divider(text)
                local f = row(16, "", nil)
                mk("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = "Stroke", BorderSizePixel = 0, Parent = f })
                if text and text ~= "" then
                    f:ClearAllChildren()
                    local l = mk("TextLabel", {
                        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 16),
                        BackgroundTransparency = 1, BorderSizePixel = 0, Text = text, TextColor3 = "Muted", Font = FM, TextSize = 11, Parent = f,
                    })
                    pad(l, 8, 0, 8, 0)
                    local l1 = mk("Frame", { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.new(0.5, -20, 0, 1), BackgroundColor3 = "Stroke", BorderSizePixel = 0, Parent = f })
                    local l2 = mk("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.new(0.5, -20, 0, 1), BackgroundColor3 = "Stroke", BorderSizePixel = 0, Parent = f })
                    local function fit()
                        local fw = f.AbsoluteSize.X
                        if fw <= 0 then return end
                        local r = l.AbsoluteSize.X / fw
                        local sz = UDim2.new((1 - r) / 2, -4, 0, 1)
                        l1.Size = sz; l2.Size = sz
                    end
                    l:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
                    f:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
                    task.defer(fit)
                end
                return { Frame = f }
            end

            -- ----- Input -----
            function card:Input(o2)
                local hasTitle = o2.Title and o2.Title ~= ""
                local f = row(hasTitle and 58 or 34, o2.Title, "Input")
                local y0 = 0
                if hasTitle then
                    local t = label(f, o2.Title, 13, "Text", FM); t.Size = UDim2.new(1, 0, 0, 20); y0 = 24
                end
                local btnW = o2.ButtonText and 64 or 0
                local bx = mk("TextBox", {
                    Position = UDim2.fromOffset(0, y0), Size = UDim2.new(1, -(btnW > 0 and btnW + 8 or 0), 0, 34), BackgroundColor3 = "Field", BorderSizePixel = 0,
                    Text = o2.Value or "", PlaceholderText = o2.Placeholder or "", PlaceholderColor3 = "Muted", TextColor3 = "Text",
                    Font = FM, TextSize = 13, ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left, Parent = f,
                })
                corner(bx, 7); stroke(bx, "Stroke", 1); pad(bx, 12, 0)
                local cb = o2.Callback or function() end
                local obj = { Frame = f, Id = o2.id }
                function obj:Set(v, silent) bx.Text = tostring(v or ""); if not silent then call("Input:" .. (o2.Title or "?"), cb, bx.Text) end end
                obj.SetValue = obj.Set
                function obj:Get() return bx.Text end
                obj.GetValue = obj.Get
                function obj:SetVisible(v) f.Visible = v end
                bx.FocusLost:Connect(function() call("Input:" .. (o2.Title or "?"), cb, bx.Text) end)
                if btnW > 0 then
                    local b = mk("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, y0), Size = UDim2.fromOffset(btnW, 34), Text = o2.ButtonText, Font = FM, TextSize = 12, AutoButtonColor = false, BorderSizePixel = 0, Parent = f })
                    corner(b, 7); stroke(b, "Stroke", 1); styleButton(b)
                    b.MouseButton1Click:Connect(function() call("InputButton:" .. (o2.Title or "?"), o2.OnButton, bx.Text) end)
                end
                register(o2, obj)
                return obj
            end

            -- ----- Keybind -----
            function card:Keybind(o2)
                local f = row(34, o2.Title, "Keybind")
                local t = label(f, o2.Title or "", 13, "Text", FM)
                t.Size = UDim2.new(1, -90, 1, 0)
                local kb = mk("TextButton", {
                    AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(84, 28),
                    BackgroundColor3 = "Field", Text = "", TextColor3 = "Text", Font = FM, TextSize = 12, AutoButtonColor = false, Parent = f,
                })
                corner(kb, 7); stroke(kb, "Stroke", 1)
                local key = o2.Value or Enum.KeyCode.Unknown
                local cb, onChanged = o2.Callback or function() end, o2.OnChanged or function() end
                local obj = { Frame = f, Id = o2.id }
                local function show() kb.Text = keyShort(key.Name) end
                function obj:Set(v, silent)
                    if type(v) == "string" then
                        local ok, k = pcall(function() return Enum.KeyCode[v] end)
                        if ok and k then v = k else return end
                    end
                    key = v; show()
                    if not silent then call("Keybind:" .. (o2.Title or "?"), onChanged, key) end
                end
                obj.SetValue = obj.Set
                function obj:Get() return key.Name end
                obj.GetValue = obj.Get
                function obj:Key() return key end
                function obj:SetVisible(v) f.Visible = v end
                local listening = false
                kb.MouseButton1Click:Connect(function()
                    if listening then return end
                    listening = true; kb.Text = "..."
                    local c
                    c = UIS.InputBegan:Connect(function(i)
                        if i.UserInputType == Enum.UserInputType.Keyboard then
                            listening = false; c:Disconnect()
                            obj:Set(i.KeyCode)
                        end
                    end)
                end)
                W.Conns[#W.Conns + 1] = UIS.InputBegan:Connect(function(i, gp)
                    if gp or listening or not W.Alive then return end
                    if i.KeyCode == key and key ~= Enum.KeyCode.Unknown then call("Keybind:" .. (o2.Title or "?"), cb, key) end
                end)
                show()
                register(o2, obj)
                return obj
            end

            -- ----- Color (picker HSV) -----
            function card:Color(o2)
                local f = row(34, o2.Title, "Color")
                local t = label(f, o2.Title or "", 13, "Text", FM); t.Size = UDim2.new(1, -150, 0, 34)
                local hexL = label(f, "", 11, "Muted", F, Enum.TextXAlignment.Right)
                hexL.AnchorPoint = Vector2.new(1, 0); hexL.Position = UDim2.new(1, -92, 0, 0); hexL.Size = UDim2.fromOffset(70, 34)
                local sw = mk("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -30, 0, 5), Size = UDim2.fromOffset(52, 24), BorderSizePixel = 0, Text = "", AutoButtonColor = false, Parent = f })
                corner(sw, 6); stroke(sw, "Stroke", 1)
                local ch = icon(f, "chevron-down", 16, "Muted"); ch.AnchorPoint = Vector2.new(1, 0); ch.Position = UDim2.new(1, -4, 0, 9)

                local pk = mk("Frame", { Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 0, 100), BackgroundTransparency = 1, Visible = false, Parent = f })
                local svBox = mk("Frame", { Size = UDim2.new(1, 0, 0, 74), BackgroundColor3 = Color3.new(1, 0, 0), BorderSizePixel = 0, Parent = pk })
                corner(svBox, 6)
                local wh = mk("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = svBox })
                corner(wh, 6)
                mk("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }), Parent = wh })
                local bl = mk("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, Parent = svBox })
                corner(bl, 6)
                mk("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }), Parent = bl })
                local svCur = mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(10, 10), BackgroundTransparency = 1, Parent = svBox })
                round(svCur); stroke(svCur, Color3.new(1, 1, 1), 2)
                local hueBar = mk("Frame", { Position = UDim2.fromOffset(0, 82), Size = UDim2.new(1, 0, 0, 14), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = pk })
                round(hueBar)
                local seq = {}
                for i = 0, 6 do seq[#seq + 1] = ColorSequenceKeypoint.new(i / 6, Color3.fromHSV(i / 6, 1, 1)) end
                mk("UIGradient", { Color = ColorSequence.new(seq), Parent = hueBar })
                local hueCur = mk("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(6, 18), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = hueBar })
                corner(hueCur, 3, true)

                local h, s, v = 0, 1, 1
                local cb = o2.Callback or function() end
                local obj = { Frame = f, Id = o2.id }
                local function paint()
                    local col = Color3.fromHSV(h, s, v)
                    sw.BackgroundColor3 = col
                    hexL.Text = "#" .. col:ToHex():upper()
                    svBox.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
                    svCur.Position = UDim2.fromScale(s, 1 - v)
                    hueCur.Position = UDim2.fromScale(h, 0.5)
                    return col
                end
                function obj:Set(val, silent)
                    local col = (typeof(val) == "Color3") and val or C(tostring(val))
                    h, s, v = col:ToHSV()
                    local c = paint()
                    if not silent then call("Color:" .. (o2.Title or "?"), cb, c) end
                end
                obj.SetValue = obj.Set
                function obj:Get() return "#" .. Color3.fromHSV(h, s, v):ToHex() end
                obj.GetValue = obj.Get
                function obj:SetVisible(x) f.Visible = x end

                local openPk = false
                local function toggle()
                    openPk = not openPk
                    pk.Visible = openPk
                    f.Size = UDim2.new(1, 0, 0, openPk and 144 or 34)
                    local id = resolveIcon(openPk and "chevron-up" or "chevron-down")
                    if id and ch:IsA("ImageLabel") then ch.Image = id end
                end
                sw.MouseButton1Click:Connect(toggle)
                local hdBtn = mk("TextButton", { Size = UDim2.new(1, -100, 0, 34), BackgroundTransparency = 1, Text = "", Parent = f })
                hdBtn.MouseButton1Click:Connect(toggle)

                local mode
                local function upd(pos)
                    if mode == "sv" then
                        s = math.clamp((pos.X - svBox.AbsolutePosition.X) / math.max(1, svBox.AbsoluteSize.X), 0, 1)
                        v = 1 - math.clamp((pos.Y - svBox.AbsolutePosition.Y) / math.max(1, svBox.AbsoluteSize.Y), 0, 1)
                    elseif mode == "hue" then
                        h = math.clamp((pos.X - hueBar.AbsolutePosition.X) / math.max(1, hueBar.AbsoluteSize.X), 0, 0.999)
                    end
                    call("Color:" .. (o2.Title or "?"), cb, paint())
                end
                local function startDrag(m, i)
                    mode = m; page.Scroll.ScrollingEnabled = false; upd(i.Position)
                end
                svBox.InputBegan:Connect(function(i) if isPointer(i) then startDrag("sv", i) end end)
                hueBar.InputBegan:Connect(function(i) if isPointer(i) then startDrag("hue", i) end end)
                W.Conns[#W.Conns + 1] = UIS.InputChanged:Connect(function(i) if mode and isMove(i) then upd(i.Position) end end)
                W.Conns[#W.Conns + 1] = UIS.InputEnded:Connect(function(i) if mode and isPointer(i) then mode = nil; page.Scroll.ScrollingEnabled = true end end)

                obj:Set(o2.Value or "#FFFFFF", true)
                register(o2, obj)
                return obj
            end

            -- ----- Dropdown (single / multi) -----
            function card:Dropdown(o2)
                local f = row(62, o2.Title, "Dropdown")
                local t = label(f, o2.Title or "", 13, "Text", FM)
                t.Size = UDim2.new(1, 0, 0, 20)
                local btn = mk("TextButton", {
                    Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 0, 36), BackgroundColor3 = "Field", BorderSizePixel = 0,
                    Text = "", AutoButtonColor = false, Parent = f,
                })
                corner(btn, 7); stroke(btn, "Stroke", 1)
                local vt = label(btn, "", 13, "Text", FM)
                vt.Position = UDim2.fromOffset(12, 0); vt.Size = UDim2.new(1, -40, 1, 0); vt.TextTruncate = Enum.TextTruncate.AtEnd
                local arrow = icon(btn, "chevron-down", 16, "Muted"); arrow.AnchorPoint = Vector2.new(1, 0.5); arrow.Position = UDim2.new(1, -10, 0.5, 0)

                local items = o2.List or {}
                local multi = o2.Multi == true or type(o2.Value) == "table"
                local sel = {}
                local cb = o2.Callback or function() end
                local obj = { Frame = f, Id = o2.id, Multi = multi }

                local function indexOf(x) for i, y in ipairs(items) do if y == x then return i end end end
                local function ordered()
                    local out = {}
                    for _, x in ipairs(items) do if sel[x] then out[#out + 1] = x end end
                    return out
                end
                local function refreshText()
                    local o3 = ordered()
                    if multi then vt.Text = (#o3 > 0) and table.concat(o3, ", ") or "None"
                    else vt.Text = o3[1] and tostring(o3[1]) or (o2.Placeholder or "Select") end
                    local empty = (vt.Text == "None" or vt.Text == (o2.Placeholder or "Select"))
                    vt.TextColor3 = empty and Th.Muted or Th.Text
                end
                W:_hook(refreshText)
                function obj:Get()
                    local o3 = ordered()
                    if multi then return o3 end
                    return o3[1]
                end
                obj.GetValue = obj.Get
                function obj:Set(x, silent)
                    sel = {}
                    if type(x) == "table" then
                        for _, y in ipairs(x) do if indexOf(y) then sel[y] = true end end
                    elseif x ~= nil and indexOf(x) then sel[x] = true end
                    refreshText()
                    if not silent then call("Dropdown:" .. (o2.Title or "?"), cb, self:Get()) end
                end
                obj.SetValue = obj.Set
                function obj:SetList(l)
                    items = l or {}
                    local keep = {}
                    for _, x in ipairs(items) do if sel[x] then keep[x] = true end end
                    sel = keep
                    refreshText()
                end
                function obj:SetVisible(x) f.Visible = x end

                local function openPopup()
                    if W.Popup and W.PopupOwner == obj then W:ClosePopup() return end
                    W:ClosePopup(); W:CloseFeatures()
                    W.PopupOwner = obj
                    local blocker = mk("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, ZIndex = 50, Parent = frame })
                    local sc = uiscale.Scale
                    local rel = (btn.AbsolutePosition - frame.AbsolutePosition) / sc
                    local width = btn.AbsoluteSize.X / sc
                    local height = math.min(#items * 30 + 58, 230)
                    local y = rel.Y + btn.AbsoluteSize.Y / sc + 4
                    if y + height > W.H - 6 then y = math.max(6, rel.Y - height - 4) end
                    local pop = mk("Frame", {
                        Position = UDim2.fromOffset(rel.X, y), Size = UDim2.fromOffset(width, height),
                        BackgroundColor3 = "Side", Glass = "Pop", BorderSizePixel = 0, ZIndex = 51, Parent = frame,
                    })
                    corner(pop, 9); stroke(pop, "Stroke", 1)
                    local sf = mk("Frame", { Position = UDim2.fromOffset(8, 8), Size = UDim2.new(1, -16, 0, 30), BackgroundColor3 = "Field", BorderSizePixel = 0, Parent = pop })
                    corner(sf, 7); stroke(sf, "Stroke", 1)
                    local sb = mk("TextBox", {
                        Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -16, 1, 0), BackgroundTransparency = 1, Text = "",
                        PlaceholderText = "Search", PlaceholderColor3 = "Muted", TextColor3 = "Text", Font = FM, TextSize = 12,
                        TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false, Parent = sf,
                    })
                    local lst = mk("ScrollingFrame", {
                        Position = UDim2.fromOffset(6, 44), Size = UDim2.new(1, -12, 1, -50), BackgroundTransparency = 1, BorderSizePixel = 0,
                        ScrollBarThickness = 2, ScrollBarImageColor3 = "Stroke", CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, Parent = pop,
                    })
                    list(lst, 2)
                    local rows = {}
                    local function paint(r, name)
                        local on = sel[name] == true
                        r.txt.TextColor3 = on and Th.Accent or Th.Text
                        r.bar.Visible = on
                        r.btn.BackgroundTransparency = on and 0.5 or 1
                    end
                    for i, name in ipairs(items) do
                        local b = mk("TextButton", { Size = UDim2.new(1, -4, 0, 28), BackgroundColor3 = "Row", BackgroundTransparency = 1, Text = "", AutoButtonColor = false, LayoutOrder = i, Parent = lst })
                        corner(b, 6)
                        local bar = mk("Frame", { Size = UDim2.new(0, 3, 1, -12), Position = UDim2.fromOffset(3, 6), BackgroundColor3 = "Accent", BorderSizePixel = 0, Parent = b })
                        round(bar)
                        local tx = label(b, tostring(name), 13, Th.Text, FM)
                        tx.Position = UDim2.fromOffset(14, 0); tx.Size = UDim2.new(1, -18, 1, 0); tx.TextTruncate = Enum.TextTruncate.AtEnd
                        local r = { btn = b, bar = bar, txt = tx, name = name }
                        rows[#rows + 1] = r
                        paint(r, name)
                        b.MouseButton1Click:Connect(function()
                            if multi then
                                sel[name] = (not sel[name]) or nil
                                refreshText(); paint(r, name)
                                call("Dropdown:" .. (o2.Title or "?"), cb, obj:Get())
                            else
                                sel = { [name] = true }
                                refreshText()
                                call("Dropdown:" .. (o2.Title or "?"), cb, obj:Get())
                                W:ClosePopup()
                            end
                        end)
                    end
                    sb:GetPropertyChangedSignal("Text"):Connect(function()
                        local q = string.lower(sb.Text)
                        for _, r in ipairs(rows) do r.btn.Visible = (q == "") or (string.lower(tostring(r.name)):find(q, 1, true) ~= nil) end
                    end)
                    blocker.MouseButton1Click:Connect(function() W:ClosePopup() end)
                    W.Popup = { blocker, pop }
                    local up = resolveIcon("chevron-up")
                    if up and arrow:IsA("ImageLabel") then arrow.Image = up end
                    W.PopupArrow = arrow
                end
                btn.MouseButton1Click:Connect(openPopup)

                obj:Set(o2.Value, true)
                if multi or o2.Value ~= nil then
                    W.Pending[#W.Pending + 1] = function() call("Init-Dropdown:" .. (o2.Title or "?"), cb, obj:Get()) end
                end
                register(o2, obj)
                return obj
            end

            self.Cards[#self.Cards + 1] = card
            self:Layout(W.Single)
            return card
        end

        self.Pages[o.Name] = page
        self.PageList[#self.PageList + 1] = page
        page:Layout(self.Single)
        if self.Compact then tx.Visible = false end
        if #self.PageList == 1 then selectPage(page) end
        return page
    end

    function W:ClosePopup()
        if self.Popup then
            for _, o in ipairs(self.Popup) do pcall(function() o:Destroy() end) end
            self.Popup = nil
            self.PopupOwner = nil
        end
        if self.PopupArrow then
            pcall(function()
                local dn = resolveIcon("chevron-down")
                if dn and self.PopupArrow:IsA("ImageLabel") then self.PopupArrow.Image = dn end
            end)
            self.PopupArrow = nil
        end
    end

    -- ===== notifikasi =====
    local toasts = mk("Frame", {
        AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -14, 1, -14), Size = UDim2.fromOffset(260, 400),
        BackgroundTransparency = 1, ZIndex = 70, Parent = gui,
    })
    mk("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, VerticalAlignment = Enum.VerticalAlignment.Bottom, HorizontalAlignment = Enum.HorizontalAlignment.Right, Parent = toasts })

    function W:Notify(o)
        o = o or {}
        local dur = o.Duration or 3
        local col = o.Color and (typeof(o.Color) == "string" and C(o.Color) or o.Color) or Th.Accent
        local tf = mk("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = "Card", Glass = "Toast", BorderSizePixel = 0, Parent = toasts })
        corner(tf, 9); stroke(tf, "Stroke", 1)
        pad(tf, 12, 10, 12, 0)
        list(tf, 3)
        local tt = label(tf, o.Title or "", 13, col, FB)
        tt.Size = UDim2.new(1, 0, 0, 16); tt.LayoutOrder = 1; tt.RichText = true
        if o.Desc and o.Desc ~= "" then
            local td = label(tf, o.Desc, 11, "Muted", F)
            td.Size = UDim2.new(1, 0, 0, 0); td.AutomaticSize = Enum.AutomaticSize.Y; td.TextWrapped = true; td.LayoutOrder = 2; td.RichText = true
        end
        local pb = mk("Frame", { Size = UDim2.new(1, 0, 0, 3), BackgroundColor3 = col, BorderSizePixel = 0, LayoutOrder = 3, Parent = tf })
        mk("Frame", { Size = UDim2.new(1, 0, 0, 6), BackgroundTransparency = 1, LayoutOrder = 4, Parent = tf })
        pcall(function() TweenService:Create(pb, TweenInfo.new(dur, Enum.EasingStyle.Linear), { Size = UDim2.new(0, 0, 0, 3) }):Play() end)
        task.delay(dur, function() pcall(function() tf:Destroy() end) end)
        self.Notifs += 1
        self:_islandNotify(o.Title or "", col)
    end

    -- ===== config =====
    local canFS = has(writefile) and has(readfile) and has(isfile) and has(makefolder) and has(isfolder)
    W.CanFS = canFS
    if canFS then
        pcall(function()
            local cur = ""
            for p in string.gmatch(W.Folder, "[^/]+") do
                cur = (cur == "") and p or (cur .. "/" .. p)
                if not isfolder(cur) then makefolder(cur) end
            end
        end)
    end
    local function cfgPath(name) return W.Folder .. "/" .. name .. ".json" end
    local function rf(p)
        if not canFS then return nil end
        local ok, r = pcall(function() if isfile(p) then return readfile(p) end end)
        return ok and r or nil
    end
    local function wf(p, s) if canFS then return pcall(writefile, p, s) end return false end

    function W:Collect()
        local data = {}
        for id, el in pairs(self.Elements) do
            if not id:find("^ui_") then
                local ok, v = safe("collect:" .. tostring(id), el.Get, el)
                if ok and v ~= nil then data[id] = v end
            end
        end
        return data
    end

    function W:ListConfigs()
        local out = {}
        if canFS and has(listfiles) then
            pcall(function()
                for _, p in ipairs(listfiles(W.Folder)) do
                    local nm = tostring(p):match("([^/\\]+)%.json$")
                    if nm and nm ~= "themes" and nm ~= "_ui" then out[#out + 1] = nm end
                end
            end)
        else
            for nm in pairs(self.Mem) do out[#out + 1] = nm end
        end
        table.sort(out)
        return out
    end

    function W:SaveConfig(name)
        if not name or name == "" then return false end
        local json = HttpService:JSONEncode(self:Collect())
        if canFS then return (pcall(writefile, cfgPath(name), json)) end
        self.Mem[name] = json
        return true
    end

    function W:_readCfg(name)
        if canFS then return rf(cfgPath(name)) end
        return self.Mem[name]
    end

    function W:_applyData(data)
        for id, v in pairs(data) do
            local el = self.Elements[id]
            if el then safe("config:" .. tostring(id), el.Set, el, v) end
        end
    end

    function W:LoadConfig(name)
        if not name or name == "" then return false end
        local json = self:_readCfg(name)
        if not json then return false end
        local ok, data = pcall(function() return HttpService:JSONDecode(json) end)
        if not ok or type(data) ~= "table" then return false end
        self:_applyData(data)
        self.LoadedCfg = name
        return true
    end

    function W:DeleteConfig(name)
        if canFS and has(delfile) then pcall(delfile, cfgPath(name)) else self.Mem[name] = nil end
        if self:GetAutoload() == name then self:SetAutoload(nil) end
        if self.LoadedCfg == name then self.LoadedCfg = nil end
    end

    function W:RenameConfig(old, new)
        if not old or not new or new == "" or old == new then return false end
        local json = self:_readCfg(old)
        if not json then return false end
        if canFS then wf(cfgPath(new), json) else self.Mem[new] = json end
        self:DeleteConfig(old)
        if self.LoadedCfg == nil then self.LoadedCfg = new end
        return true
    end

    function W:ResetAll()
        for id, el in pairs(self.Elements) do
            if not id:find("^ui_") and el.Default ~= nil then safe("reset:" .. tostring(id), el.Set, el, el.Default) end
        end
    end

    function W:ExportCode() return "KH1:" .. b64e(HttpService:JSONEncode(self:Collect())) end
    function W:ImportCode(code)
        code = tostring(code or ""):gsub("%s", ""):gsub("^KH1:", "")
        if code == "" then return false end
        local ok, data = pcall(function() return HttpService:JSONDecode(b64d(code)) end)
        if not ok or type(data) ~= "table" then return false end
        self:_applyData(data)
        return true
    end

    function W:GetAutoMode()
        return (canFS and rf(W.Folder .. "/_automode.txt")) or self.MemAutoMode or "All accounts"
    end
    function W:SetAutoMode(m)
        if canFS then wf(W.Folder .. "/_automode.txt", m) else self.MemAutoMode = m end
    end
    function W:GetAutoload()
        if canFS then
            local a = rf(W.Folder .. "/_autoload_" .. LP.UserId .. ".txt")
            if a and a ~= "" then return a end
            local g = rf(W.Folder .. "/_autoload.txt")
            if g and g ~= "" then return g end
            return nil
        end
        return self.MemAuto
    end
    function W:SetAutoload(name)
        local acct = (self:GetAutoMode() == "This account")
        if canFS then
            wf(W.Folder .. "/_autoload.txt", (not acct and name) or "")
            wf(W.Folder .. "/_autoload_" .. LP.UserId .. ".txt", (acct and name) or "")
        else
            self.MemAuto = name
        end
    end

    -- ----- simpan pengaturan UI (id berawalan ui_) -----
    function W:SaveUI()
        if self.LoadingUI then return end
        local d = {}
        for id, el in pairs(self.Elements) do
            if id:find("^ui_") then
                local ok, v = safe("collect:" .. tostring(id), el.Get, el)
                if ok and v ~= nil then d[id] = v end
            end
        end
        wf(W.Folder .. "/_ui.json", HttpService:JSONEncode(d))
    end
    function W:LoadUI()
        local json = rf(W.Folder .. "/_ui.json")
        if not json then return end
        local ok, d = pcall(function() return HttpService:JSONDecode(json) end)
        if not ok or type(d) ~= "table" then return end
        self.LoadingUI = true
        self:_applyData(d)
        self.LoadingUI = false
    end

    -- ----- tema kustom -----
    function W:LoadThemes()
        local json = rf(W.Folder .. "/themes.json")
        if not json then return end
        local ok, d = pcall(function() return HttpService:JSONDecode(json) end)
        if ok and type(d) == "table" then
            self.Themes = d.list or {}
            self.DefaultTheme = d.default
        end
    end
    function W:SaveThemes()
        wf(W.Folder .. "/themes.json", HttpService:JSONEncode({ list = self.Themes, default = self.DefaultTheme }))
    end
    function W:ThemeNames()
        local o = {}
        for k in pairs(self.Themes) do o[#o + 1] = k end
        table.sort(o)
        return o
    end
    W:LoadThemes()

    -- pakai tema terakhir/default SEBELUM game script membangun UI (tidak ada kilatan tema lain)
    do
        local pal
        if W.DefaultTheme and W.Themes[W.DefaultTheme] then
            pal = W.Themes[W.DefaultTheme]
        else
            local j = rf(W.Folder .. "/_ui.json")
            if j then
                local ok, d = pcall(function() return HttpService:JSONDecode(j) end)
                if ok and type(d) == "table" and type(d.ui_palette) == "table" then pal = d.ui_palette end
            end
        end
        if pal then pcall(function() W:SetPalette(pal) end) end
    end

    -- dijalankan SETELAH intro selesai dan window tampil: nilai awal script + config tersimpan + autoload
    function W:_runStartup()
        if self._started or not self.Alive then return end
        self._started = true
        for _, fn in ipairs(self.Pending) do call("Init", fn) end
        self.Pending = {}
        if self.DefaultTheme and self.Themes[self.DefaultTheme] then self:SetPalette(self.Themes[self.DefaultTheme]) end
        local auto = self:GetAutoload()
        if auto and auto ~= "" then
            if self:LoadConfig(auto) then self:Notify({ Title = "Config", Desc = "Autoload: " .. auto, Color = "#50C864" }) end
        end
        self:_brand(); self:_island()
        for _, fn in ipairs(self.BootedFns or {}) do call("OnBooted", fn) end
    end

    function W:OnBooted(fn)
        if self._started then call("OnBooted", fn) return end
        self.BootedFns = self.BootedFns or {}
        self.BootedFns[#self.BootedFns + 1] = fn
    end

    function W:_finishBoot()
        if not self.Booting or self._finishing then return end
        self._finishing = true
        task.spawn(function()
            local wait0 = 2.2 - (os.clock() - bootT0)
            if wait0 > 0 then task.wait(wait0) end
            if not self.Alive then return end
            introAPI.step(4); introAPI.pct(100)
            task.wait(0.5)
            if not self.Alive then return end
            introAPI.fade()
            if not self.Alive then return end
            self.Booting = false
            self:SetToggleMode(self.ToggleMode)
            self:ApplyScale()
            self:SetVisible(not self.MinimizeOnStart)
            self:_island()
            self:_runStartup()
        end)
    end

    -- Ready(): script game selesai membangun UI. Config/autoload baru dijalankan setelah intro selesai.
    function W:Ready()
        self._ready = true
        self:_finishBoot()
    end

    function W:OnUnload(fn) self.OnUnloads[#self.OnUnloads + 1] = fn end

    function W:Destroy()
        self.Alive = false
        pcall(function() __SV_FITST.alive = false end) -- __SV_STOPFITS
        errSink = nil
        pcall(function() if genv.__SevoiceWin == self then genv.__SevoiceWin = nil end end)
        for _, fn in ipairs(self.OnUnloads) do call("OnUnload", fn) end
        for _, c in ipairs(self.Conns) do pcall(function() c:Disconnect() end) end
        pcall(function() blur:Destroy() end)
        pcall(function() gui:Destroy() end)
    end

    return W
end

-- ===== Home =====
function Window:BuildHome(info, existing)
    info = info or {}
    local W = self
    local page = existing or W:AddPage({ Name = "Home", Icon = "house" })

    local function try(name, fn)
        local ok, err = pcall(fn)
        if not ok then
            warn("[SevoiceUI] Home/" .. name .. ": " .. tostring(err))
            W:Notify({ Title = "Home: " .. name, Desc = tostring(err), Color = "#DC3232", Duration = 10 })
        end
    end

    ----- Welcome -----
    try("Welcome", function()
        local c1 = page:AddCard({ Title = "Welcome", Icon = "star", Column = 1 })
        local wf = c1:Custom(104)
        local avWrap = mk("Frame", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(92, 92), BackgroundTransparency = 1, Parent = wf })
        local av = mk("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = "rbxthumb://type=AvatarBust&id=" .. LP.UserId .. "&w=150&h=150", Parent = avWrap })
        local avP = mk("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = "Row", BorderSizePixel = 0, Visible = false, Parent = avWrap })
        corner(avP, 12)
        local avPi = icon(avP, "user", 34, "Muted"); avPi.AnchorPoint = Vector2.new(0.5, 0.5); avPi.Position = UDim2.fromScale(0.5, 0.5)

        local l1 = label(wf, "WELCOME BACK", 10, "Muted", FB); l1.Size = UDim2.new(1, -100, 0, 12)
        local nm = label(wf, LP.DisplayName, 22, "Text", FB); nm.Position = UDim2.fromOffset(0, 16); nm.Size = UDim2.new(1, -100, 0, 28); nm.TextTruncate = Enum.TextTruncate.AtEnd
        local un = label(wf, "@" .. LP.Name, 12, "Muted", F); un.Position = UDim2.fromOffset(0, 46); un.Size = UDim2.new(1, -100, 0, 14); un.TextTruncate = Enum.TextTruncate.AtEnd

        local hiddenName, hiddenAvatar = false, false
        local chips = mk("Frame", { Position = UDim2.fromOffset(0, 70), Size = UDim2.new(1, -100, 0, 28), BackgroundTransparency = 1, Parent = wf })
        list(chips, 6, Enum.FillDirection.Horizontal)
        local function chip(text, order)
            local b = mk("TextButton", { Size = UDim2.fromOffset(text == info.Version and 54 or 64, 28), BackgroundColor3 = "Field", BorderSizePixel = 0, Text = text, TextColor3 = "Text", Font = FM, TextSize = 11, AutoButtonColor = false, LayoutOrder = order, Parent = chips })
            corner(b, 7); local st = stroke(b, "Stroke", 1)
            return b, st
        end
        local vChip = chip(info.Version or "v1.0", 1)
        local nChip, nSt = chip("Name", 2)
        local aChip, aSt = chip("Avatar", 3)
        local function applyHide()
            nm.Text = hiddenName and "Hidden" or LP.DisplayName
            un.Text = hiddenName and "@hidden" or ("@" .. LP.Name)
            W.FooterName.Text = hiddenName and "Hidden" or LP.DisplayName
            av.Visible = not hiddenAvatar; avP.Visible = hiddenAvatar
            W.FooterAvatar.Visible = not hiddenAvatar; W.FooterAvatarHide.Visible = hiddenAvatar
            nChip.TextColor3 = hiddenName and Th.Accent or Th.Text; nSt.Color = hiddenName and Th.Accent or Th.Stroke
            aChip.TextColor3 = hiddenAvatar and Th.Accent or Th.Text; aSt.Color = hiddenAvatar and Th.Accent or Th.Stroke
        end
        nChip.MouseButton1Click:Connect(function() hiddenName = not hiddenName; applyHide() end)
        aChip.MouseButton1Click:Connect(function() hiddenAvatar = not hiddenAvatar; applyHide() end)
        W:_hook(applyHide)
        W.Elements["hide_name"] = { Default = false, Get = function() return hiddenName end, Set = function(_, v) hiddenName = v and true or false; applyHide() end }
        W.Elements["hide_avatar"] = { Default = false, Get = function() return hiddenAvatar end, Set = function(_, v) hiddenAvatar = v and true or false; applyHide() end }
        applyHide()
    end)

    ----- Performance (real-time) -----
    try("Performance", function()
        local c2 = page:AddCard({ Title = "Performance", Icon = "gauge", Column = 1 })
        local pf = c2:Custom(156)
        local N = 36
        local function half(x, title, color)
            local h = mk("Frame", { Position = UDim2.new(x, x == 0 and 0 or 6, 0, 0), Size = UDim2.new(0.5, -6, 1, 0), BackgroundTransparency = 1, Parent = pf })
            local tl = label(h, title, 11, "Muted", FB); tl.Size = UDim2.new(1, 0, 0, 14)
            local big = label(h, "-", 24, "Text", FB); big.Position = UDim2.fromOffset(0, 14); big.Size = UDim2.new(1, 0, 0, 30); big.TextTruncate = Enum.TextTruncate.AtEnd
            local mm = label(h, "", 10, "Muted", F); mm.Position = UDim2.fromOffset(0, 44); mm.Size = UDim2.new(1, 0, 0, 12); mm.TextTruncate = Enum.TextTruncate.AtEnd
            local g = mk("Frame", { Position = UDim2.fromOffset(0, 62), Size = UDim2.new(1, 0, 0, 50), BackgroundTransparency = 1, ClipsDescendants = true, Parent = h })
            local bars = {}
            for i = 1, N do
                bars[i] = mk("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new((i - 1) / N, 0, 1, 0), Size = UDim2.new(1 / N, -1, 0, 0), BorderSizePixel = 0, BackgroundColor3 = color, Parent = g })
            end
            return big, mm, bars, h
        end
        local fpsBig, fpsMM, fpsBars, fh = half(0, "FPS", C("#F59E0B"))
        local pingBig, pingMM, pingBars, ph = half(0.5, "PING", C("#34D399"))
        local function foot(h, y)
            local a = label(h, "-", 13, "Text", FB); a.Position = UDim2.fromOffset(0, y); a.Size = UDim2.new(1, 0, 0, 16)
            return a
        end
        local plLbl = foot(fh, 118); local ssLbl = foot(ph, 118)
        local plSub = label(fh, "Players", 10, "Muted", F); plSub.Position = UDim2.fromOffset(0, 134); plSub.Size = UDim2.new(1, 0, 0, 12)
        local ssSub = label(ph, "Session", 10, "Muted", F); ssSub.Position = UDim2.fromOffset(0, 134); ssSub.Size = UDim2.new(1, 0, 0, 12)

        -- FPS: dihitung dari selisih waktu antar frame (bukan stat Roblox)
        local acc, frames = 0, 0
        W.Conns[#W.Conns + 1] = __SV_RS(function(dt) acc += dt; frames += 1 end)

        -- Ping: sampel langsung 4x/detik, nilai mentah (bukan angka tetap dari menu Roblox)
        local lastPing
        local function samplePing()
            local v
            pcall(function() v = Stats.Network.ServerStatsItem["Data Ping"]:GetValue() end)
            if type(v) ~= "number" or v <= 0 then pcall(function() v = LP:GetNetworkPing() * 1000 end) end
            if type(v) == "number" and v > 0 then
                lastPing = lastPing and (lastPing * 0.4 + v * 0.6) or v
            end
            return lastPing
        end

        local fpsH, pingH = {}, {}
        local t0 = os.clock()
        local function stat(h)
            if #h == 0 then return 0, 0, 0 end
            local mn, mx, sum = math.huge, 0, 0
            for _, v in ipairs(h) do mn = math.min(mn, v); mx = math.max(mx, v); sum += v end
            return mn, math.floor(sum / #h + 0.5), mx
        end
        local function paintBars(bars, h, cap)
            local off = N - #h
            for i, b in ipairs(bars) do
                local v = h[i - off]
                b.Size = UDim2.new(1 / N, -1, v and math.clamp(v / cap, 0.05, 1) or 0, 0)
            end
        end
        task.spawn(function()
            while W.Alive do
                task.wait(0.25)
                local fps = (acc > 0) and math.floor(frames / acc + 0.5) or 0
                acc, frames = 0, 0
                local ping = samplePing()
                ping = ping and math.floor(ping + 0.5) or 0
                fpsH[#fpsH + 1] = fps; pingH[#pingH + 1] = ping
                if #fpsH > N then table.remove(fpsH, 1) end
                if #pingH > N then table.remove(pingH, 1) end
                if W.Frame.Visible then
                    pcall(function()
                        local a, b, c = stat(fpsH)
                        fpsBig.Text = fps .. " fps"; fpsMM.Text = "min " .. a .. "  avg " .. b .. "  max " .. c
                        local a2, b2, c2 = stat(pingH)
                        pingBig.Text = ping .. " ms"; pingMM.Text = "min " .. a2 .. "  avg " .. b2 .. "  max " .. c2
                        paintBars(fpsBars, fpsH, math.max(60, c))
                        paintBars(pingBars, pingH, math.max(100, c2))
                        plLbl.Text = #Players:GetPlayers() .. "/" .. Players.MaxPlayers
                        local s = math.floor(os.clock() - t0)
                        ssLbl.Text = (s >= 3600) and (math.floor(s / 3600) .. "h " .. math.floor(s % 3600 / 60) .. "m") or (s >= 60) and (math.floor(s / 60) .. "m " .. (s % 60) .. "s") or (s .. "s")
                    end)
                end
            end
        end)
    end)

    ----- Features (daftar semua fitur + pencarian) -----
    try("Features", function()
        local cf = page:AddCard({ Title = "Features", Icon = "list-checks", Column = 1 })
        local ff = cf:Custom(82)
        local info2 = label(ff, "Lihat semua fitur dan cari dengan cepat. Tap fiturnya, kamu langsung diarahkan ke sana dan fiturnya disorot.", 11, "Muted", F)
        info2.Size = UDim2.new(1, 0, 0, 30); info2.TextWrapped = true; info2.TextYAlignment = Enum.TextYAlignment.Top
        local cnt = label(ff, "", 11, "Accent", FM)
        cnt.Position = UDim2.fromOffset(0, 32); cnt.Size = UDim2.new(1, 0, 0, 12)
        local b = mk("TextButton", {
            Position = UDim2.fromOffset(0, 48), Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = "Field", BorderSizePixel = 0,
            Text = "Open Feature List", TextColor3 = "Text", Font = FM, TextSize = 13, AutoButtonColor = false, Parent = ff,
        })
        corner(b, 7); stroke(b, "Stroke", 1)
        local bi = icon(b, "list-checks", 16, "Accent"); bi.AnchorPoint = Vector2.new(0, 0.5); bi.Position = UDim2.new(0, 14, 0.5, 0)
        b.MouseEnter:Connect(function() tw(b, 0.12, { BackgroundColor3 = Th.RowHi }) end)
        b.MouseLeave:Connect(function() tw(b, 0.12, { BackgroundColor3 = Th.Field }) end)
        W:_hook(function() b.BackgroundColor3 = Th.Field end)
        b.MouseButton1Click:Connect(function() W:OpenFeatures() end)
        -- hitung setelah semua halaman (termasuk Settings) selesai dibuat
        task.delay(0.6, function()
            pcall(function()
                local n, t = W:CountFeatures()
                cnt.Text = n .. " features across " .. t .. " tabs"
            end)
        end)
    end)

    ----- Game -----
    try("Game", function()
        local c3 = page:AddCard({ Title = "Game", Icon = "play", Column = 2 })
        local gf = c3:Custom(56)
        local gname, gcreator = info.Game or "Game", ""
        pcall(function()
            local pi = game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
            gname = pi.Name or gname
            gcreator = pi.Creator and pi.Creator.Name or ""
        end)
        local gi = mk("ImageLabel", { Size = UDim2.fromOffset(52, 52), BackgroundColor3 = "Row", BorderSizePixel = 0, Image = "rbxthumb://type=GameIcon&id=" .. game.GameId .. "&w=150&h=150", Parent = gf })
        corner(gi, 9)
        local gn = label(gf, gname, 14, "Text", FB); gn.Position = UDim2.fromOffset(62, 8); gn.Size = UDim2.new(1, -64, 0, 18); gn.TextTruncate = Enum.TextTruncate.AtEnd
        local gs = label(gf, (gcreator ~= "" and ("by " .. gcreator) or "Roblox"), 11, "Muted", F)
        gs.Position = UDim2.fromOffset(62, 28); gs.Size = UDim2.new(1, -64, 0, 14); gs.TextTruncate = Enum.TextTruncate.AtEnd
        W.FooterGame.Text = gname

        local TS = game:GetService("TeleportService")
        local function servers(sort)
            local url = "https://games.roblox.com/v1/games/" .. game.PlaceId .. "/servers/Public?sortOrder=" .. sort .. "&limit=100"
            local ok, res = pcall(function() return HttpService:JSONDecode(game:HttpGet(url)) end)
            if not ok or type(res) ~= "table" or not res.data then return nil end
            local out = {}
            for _, s in ipairs(res.data) do
                if s.id ~= game.JobId and s.playing and s.maxPlayers and s.playing < s.maxPlayers then out[#out + 1] = s end
            end
            return out
        end
        local function hop(sort, random)
            W:Notify({ Title = "Server", Desc = "Mencari server...", Color = "#6495ED" })
            task.spawn(function()
                local l = servers(sort)
                if not l or #l == 0 then
                    W:Notify({ Title = "Server", Desc = "Tidak ada server yang cocok / API tidak bisa diakses", Color = "#DC3232", Duration = 4 })
                    return
                end
                local s = random and l[math.random(1, #l)] or l[1]
                pcall(function() TS:TeleportToPlaceInstance(game.PlaceId, s.id, LP) end)
            end)
        end
        c3:Buttons({ Buttons = {
            { Text = "Rejoin", Callback = function()
                pcall(function()
                    if #Players:GetPlayers() <= 1 then TS:Teleport(game.PlaceId, LP) else TS:TeleportToPlaceInstance(game.PlaceId, game.JobId, LP) end
                end)
            end },
            { Text = "Server Hop", Callback = function() hop("Desc", true) end },
        } })
        c3:Buttons({ Buttons = {
            { Text = "Lowest Server", Callback = function() hop("Asc", false) end },
            { Text = "Copy Job ID", Callback = function()
                if has(setclipboard) then setclipboard(game.JobId); W:Notify({ Title = "Job ID", Desc = "Disalin ke clipboard", Color = "#50C864" })
                else W:Notify({ Title = "Job ID", Desc = game.JobId, Color = "#6495ED", Duration = 6 }) end
            end },
        } })
    end)

    ----- Info -----
    try("Info", function()
        local c4 = page:AddCard({ Title = "Info", Icon = "activity", Column = 2 })
        local function kv(k, v)
            local f = c4:Custom(18)
            local a = label(f, k, 12, "Muted", F); a.Size = UDim2.new(0.4, 0, 1, 0)
            local b = label(f, v, 12, "Text", FM, Enum.TextXAlignment.Right); b.Position = UDim2.fromScale(0.4, 0); b.Size = UDim2.fromScale(0.6, 1); b.TextTruncate = Enum.TextTruncate.AtEnd
            return b
        end
        kv("Executor", (W.ExecName or (identifyexecutor and select(1, identifyexecutor())) or "Unknown"))
        kv("Place ID", tostring(game.PlaceId))
        kv("Job ID", string.sub(game.JobId, 1, 13) .. (#game.JobId > 13 and "…" or ""))
        kv("Device", isTouch() and "Mobile" or "PC")
        local scr = kv("Screen", "")
        local function upd() local vp = viewport(); scr.Text = math.floor(vp.X) .. "×" .. math.floor(vp.Y) end
        upd()
        pcall(function() W.Conns[#W.Conns + 1] = workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(upd) end)
    end)

    try("Settings", function() W:BuildSettings() end)
    return page
end

-- ===== Player =====
-- Halaman Player (Movement / Fly / Client). Dipakai: local pg = W:AddPage({Name="Player", Icon="user"}); W:BuildPlayer(pg)
function Window:BuildPlayer(existing)
    local W = self
    local page = existing or W:AddPage({ Name = "Player", Icon = "user" })
    local TS = game:GetService("TeleportService")
    local GuiService = game:GetService("GuiService")
    local Lighting = game:GetService("Lighting")
    local function N(t, d, c, dur) W:Notify({ Title = t, Desc = d or "", Color = c or "#6495ED", Duration = dur or 3 }) end
    local function hum() local c = LP.Character; return c and c:FindFirstChildOfClass("Humanoid") end
    local function hrp() local c = LP.Character; return c and c:FindFirstChild("HumanoidRootPart") end
    local function conn(c) W.Conns[#W.Conns + 1] = c; return c end
    local undo = {}
    W:OnUnload(function() for _, fn in ipairs(undo) do safe("undo", fn) end end)

    ----- Movement -----
    local cMove = page:AddCard({ Title = "Movement", Icon = "move", Column = 1 })

    -- WalkSpeed
    local wsOn, wsVal = false, 32
    local wsOrig = setmetatable({}, { __mode = "k" })
    conn(__SV_HB(function()
        if not wsOn then return end
        local h = hum()
        if h then
            if wsOrig[h] == nil then wsOrig[h] = h.WalkSpeed end
            if h.WalkSpeed ~= wsVal then h.WalkSpeed = wsVal end
        end
    end))
    local function wsRestore()
        local h = hum()
        if h and wsOrig[h] then h.WalkSpeed = wsOrig[h]; wsOrig[h] = nil end
    end
    undo[#undo + 1] = function() wsOn = false; wsRestore() end
    cMove:Toggle({ Title = "WalkSpeed", id = "pl_walkspeed", Callback = function(v)
        wsOn = v
        if not v then wsRestore() end
    end })
    cMove:Slider({ Title = "Speed", Min = 16, Max = 250, Value = 32, Rounding = 0, id = "pl_speed", Callback = function(v) wsVal = v end })

    -- Infinite Jump
    local ijOn = false
    conn(UIS.JumpRequest:Connect(function()
        if not ijOn then return end
        local h = hum()
        if h then h:ChangeState(Enum.HumanoidStateType.Jumping) end
    end))
    undo[#undo + 1] = function() ijOn = false end
    cMove:Toggle({ Title = "Infinite Jump", id = "pl_infjump", Callback = function(v) ijOn = v end })

    -- Noclip
    local ncOn = false
    local ncParts = {}
    local ncList, ncT, ncChar = {}, 0, nil
    conn(RunService.Stepped:Connect(function(_, dt)
        if not ncOn then return end
        local c = LP.Character
        if not c then return end
        -- daftar part di-scan ulang 2x/detik (atau saat karakter ganti), bukan tiap frame
        ncT -= (dt or 0)
        if c ~= ncChar or ncT <= 0 then
            ncChar, ncT = c, 0.5
            table.clear(ncList)
            for _, p in ipairs(c:GetDescendants()) do
                if p:IsA("BasePart") then ncList[#ncList + 1] = p end
            end
        end
        for i = 1, #ncList do
            local p = ncList[i]
            if p.CanCollide then ncParts[p] = true; p.CanCollide = false end
        end
    end))
    local function ncRestore()
        for p in pairs(ncParts) do pcall(function() p.CanCollide = true end) end
        table.clear(ncParts); table.clear(ncList); ncChar = nil
    end
    undo[#undo + 1] = function() ncOn = false; ncRestore() end
    cMove:Toggle({ Title = "Noclip", id = "pl_noclip", Callback = function(v)
        ncOn = v
        if not v then ncRestore() end
    end })

    -- Instant ProximityPrompt
    local ppOn = false
    local ppOrig = setmetatable({}, { __mode = "k" })
    local function ppApply(d)
        if d:IsA("ProximityPrompt") then
            if ppOrig[d] == nil then ppOrig[d] = d.HoldDuration end
            d.HoldDuration = 0
        end
    end
    conn(workspace.DescendantAdded:Connect(function(d) if ppOn then ppApply(d) end end))
    local function ppRestore()
        for d, hd in pairs(ppOrig) do pcall(function() d.HoldDuration = hd end) end
        table.clear(ppOrig)
    end
    undo[#undo + 1] = function() ppOn = false; ppRestore() end
    cMove:Toggle({ Title = "Instant ProximityPrompt", id = "pl_instantpp", Callback = function(v)
        ppOn = v
        if v then
            task.spawn(function()
                local n = 0
                for _, d in ipairs(workspace:GetDescendants()) do
                    if not ppOn then return end
                    ppApply(d)
                    n += 1
                    if n % 800 == 0 then task.wait() end
                end
            end)
        else
            ppRestore()
        end
    end })

    ----- Fly -----
    local cFly = page:AddCard({ Title = "Fly", Icon = "plane", Column = 2 })
    local flyOn, flySpeed = false, 60
    local bv, bg
    local controls
    local function moveVec()
        if controls == nil then
            controls = false
            pcall(function() controls = require(LP.PlayerScripts:FindFirstChild("PlayerModule")):GetControls() end)
        end
        if controls then
            local ok, v = pcall(function() return controls:GetMoveVector() end)
            if ok and v then return v end
        end
        local h, cam = hum(), workspace.CurrentCamera
        if h and cam then return cam.CFrame:VectorToObjectSpace(h.MoveDirection) end
        return Vector3.zero
    end
    local function flyStop()
        if bv then pcall(function() bv:Destroy() end); bv = nil end
        if bg then pcall(function() bg:Destroy() end); bg = nil end
        local h = hum()
        if h then h.PlatformStand = false end
    end
    conn(__SV_HB(function()
        if not flyOn then return end
        local r, h, cam = hrp(), hum(), workspace.CurrentCamera
        if not (r and h and cam) then return end
        if not bv or bv.Parent ~= r then
            if bv then pcall(function() bv:Destroy() end) end
            if bg then pcall(function() bg:Destroy() end) end
            bv = Instance.new("BodyVelocity")
            bv.MaxForce = Vector3.new(1e9, 1e9, 1e9); bv.Velocity = Vector3.zero; bv.Parent = r
            bg = Instance.new("BodyGyro")
            bg.MaxTorque = Vector3.new(1e9, 1e9, 1e9); bg.P = 9e4; bg.CFrame = cam.CFrame; bg.Parent = r
        end
        h.PlatformStand = true
        local mv = moveVec()
        local dir = cam.CFrame:VectorToWorldSpace(Vector3.new(mv.X, 0, mv.Z))
        local vert = 0
        if UIS:IsKeyDown(Enum.KeyCode.Space) or h.Jump then vert += 1 end
        if UIS:IsKeyDown(Enum.KeyCode.LeftShift) or UIS:IsKeyDown(Enum.KeyCode.LeftControl) then vert -= 1 end
        bv.Velocity = dir * flySpeed + Vector3.new(0, vert * flySpeed, 0)
        bg.CFrame = cam.CFrame
    end))
    undo[#undo + 1] = function() flyOn = false; flyStop() end
    cFly:Toggle({ Title = "Fly", id = "pl_fly", Callback = function(v)
        flyOn = v
        if not v then flyStop() end
    end })
    cFly:Slider({ Title = "Fly Speed", Min = 10, Max = 300, Value = 60, Rounding = 0, id = "pl_flyspeed", Callback = function(v) flySpeed = v end })
    cFly:Label({ Text = "Arah mengikuti kamera. Naik: Space / tombol lompat. Turun: Shift / Ctrl (PC)." })

    ----- Client -----
    local cClient = page:AddCard({ Title = "Client", Icon = "monitor", Column = 1 })

    -- No Gameplay Paused
    local npOrig
    local function setStream(mode)
        local ok = pcall(function() workspace.StreamingIntegrityMode = mode end)
        if not ok and has(sethiddenproperty) then pcall(sethiddenproperty, workspace, "StreamingIntegrityMode", mode) end
    end
    local function npRestore()
        if npOrig ~= nil then setStream(npOrig); npOrig = nil end
    end
    undo[#undo + 1] = npRestore
    cClient:Toggle({ Title = "No Gameplay Paused", id = "pl_nopause", Callback = function(v)
        if v then
            if npOrig == nil then pcall(function() npOrig = workspace.StreamingIntegrityMode end) end
            local ok, mode = pcall(function() return Enum.StreamingIntegrityMode.Disabled end)
            if ok and mode then setStream(mode) end
        else
            npRestore()
        end
    end })

    -- Auto Reconnect on Kick
    local arOn, arBusy = false, false
    local function reconnect()
        if arBusy or not W.Alive then return end
        arBusy = true
        N("Auto Reconnect", "Terputus dari server, mencoba masuk lagi...", "#FFA500", 5)
        task.wait(2)
        pcall(function() TS:TeleportToPlaceInstance(game.PlaceId, game.JobId, LP) end)
        task.wait(8)
        pcall(function() TS:Teleport(game.PlaceId, LP) end)   -- cadangan: server mana saja
        task.wait(8)
        arBusy = false
    end
    conn(GuiService.ErrorMessageChanged:Connect(function(msg)
        if arOn and msg and msg ~= "" then task.spawn(reconnect) end
    end))
    pcall(function()
        local po = game:GetService("CoreGui").RobloxPromptGui.promptOverlay
        conn(po.ChildAdded:Connect(function(c)
            if arOn and c.Name == "ErrorPrompt" then task.spawn(reconnect) end
        end))
    end)
    undo[#undo + 1] = function() arOn = false end
    cClient:Toggle({ Title = "Auto Reconnect on Kick", id = "pl_reconnect", Callback = function(v) arOn = v end })

    -- Disable 3D Rendering
    undo[#undo + 1] = function() pcall(function() RunService:Set3dRenderingEnabled(true) end) end
    cClient:Toggle({ Title = "Disable 3D Rendering", id = "pl_no3d", Callback = function(v)
        pcall(function() RunService:Set3dRenderingEnabled(not v) end)
    end })

    -- FPS Boost (semua perubahan bisa dikembalikan saat dimatikan)
    local fbOn, fbToken = false, 0
    local fbOrig = {}
    local lightOrig, qualOrig, decoOrig
    local function boost(d)
        local rec
        if d:IsA("BasePart") and not d:IsA("Terrain") then
            rec = { Material = d.Material, Reflectance = d.Reflectance, CastShadow = d.CastShadow }
            d.Material = Enum.Material.SmoothPlastic; d.Reflectance = 0; d.CastShadow = false
        elseif d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") or d:IsA("Fire") or d:IsA("Smoke") or d:IsA("Sparkles") or d:IsA("PostEffect") then
            rec = { Enabled = d.Enabled }
            d.Enabled = false
        end
        if rec and fbOrig[d] == nil then fbOrig[d] = rec end
    end
    conn(workspace.DescendantAdded:Connect(function(d) if fbOn then pcall(boost, d) end end))
    local function fbRestore()
        for inst, rec in pairs(fbOrig) do
            pcall(function() for k, val in pairs(rec) do inst[k] = val end end)
        end
        fbOrig = {}
        if lightOrig ~= nil then pcall(function() Lighting.GlobalShadows = lightOrig end); lightOrig = nil end
        if qualOrig ~= nil then pcall(function() settings().Rendering.QualityLevel = qualOrig end); qualOrig = nil end
        if decoOrig ~= nil then pcall(function() workspace.Terrain.Decoration = decoOrig end); decoOrig = nil end
    end
    undo[#undo + 1] = function() fbOn = false; fbToken += 1; fbRestore() end
    cClient:Toggle({ Title = "FPS Boost", id = "pl_fpsboost", Callback = function(v)
        fbOn = v
        fbToken += 1
        if v then
            local tk = fbToken
            pcall(function() lightOrig = Lighting.GlobalShadows; Lighting.GlobalShadows = false end)
            pcall(function() qualOrig = settings().Rendering.QualityLevel; settings().Rendering.QualityLevel = Enum.QualityLevel.Level01 end)
            pcall(function() decoOrig = workspace.Terrain.Decoration; workspace.Terrain.Decoration = false end)
            task.spawn(function()
                local n = 0
                for _, d in ipairs(game:GetService("Lighting"):GetDescendants()) do pcall(boost, d) end
                for _, d in ipairs(workspace:GetDescendants()) do
                    if fbToken ~= tk then return end
                    pcall(boost, d)
                    n += 1
                    if n % 600 == 0 then task.wait() end
                end
            end)
        else
            fbRestore()
        end
    end })

    return page
end

-- ===== Settings =====
function Window:BuildSettings()
    local W = self
    if W.Pages["Settings"] then return W.Pages["Settings"] end
    local page = W:AddPage({ Name = "Settings", Icon = "settings" })
    local function ui(cb) return function(v) call("Settings", cb, v); W:SaveUI() end end
    local function N(t, d, c, dur) W:Notify({ Title = t, Desc = d or "", Color = c or "#6495ED", Duration = dur or 3 }) end

    ----- Menu -----
    local cm = page:AddCard({ Title = "Menu", Icon = "monitor", Column = 1 })
    cm:Keybind({ Title = "Toggle UI", Value = W.ToggleKey, id = "ui_key", OnChanged = ui(function(k) W.ToggleKey = k end) })
    cm:Dropdown({ Title = "Toggle button", List = { "Always", "Mobile only", "Hidden" }, Value = "Always", id = "ui_togglebtn",
        Callback = ui(function(v) if v then W:SetToggleMode(v) end end) })
    local afkOn = false
    pcall(function()
        LP.Idled:Connect(function()
            if not afkOn then return end
            local vu = game:GetService("VirtualUser")
            vu:CaptureController(); vu:ClickButton2(Vector2.new())
        end)
    end)
    cm:Toggle({ Title = "Anti AFK", Value = false, id = "anti_afk", Callback = function(v) afkOn = v end })
    cm:Toggle({ Title = "Minimize UI on Start", Value = false, id = "ui_minstart", Callback = ui(function(v) W.MinimizeOnStart = v end) })
    cm:Button({ Text = "Unload", Icon = "power", Color = "#E5484D", Callback = function() W:Destroy() end })

    ----- Configs -----
    local cc = page:AddCard({ Title = "Configs", Icon = "folder", Column = 1 })
    local lf = cc:Custom(112)
    local box = mk("ScrollingFrame", {
        Size = UDim2.fromScale(1, 1), BackgroundColor3 = "Field", BorderSizePixel = 0, ScrollBarThickness = 2, ScrollBarImageColor3 = "Stroke",
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, Parent = lf,
    })
    corner(box, 8); stroke(box, "Stroke", 1); pad(box, 4); list(box, 2)
    local status = cc:Label({ Text = "-" })
    local cname = cc:Input({ Title = "Config Name:", Placeholder = "Type config name here..." })
    local selCfg
    local tgAuto
    local function refresh()
        for _, c in ipairs(box:GetChildren()) do if c:IsA("TextButton") or c:IsA("TextLabel") then c:Destroy() end end
        local l = W:ListConfigs()
        if #l == 0 then
            local e = label(box, "no configs yet", 12, "Muted", FM, Enum.TextXAlignment.Center)
            e.Size = UDim2.new(1, 0, 0, 40)
        end
        for i, nm in ipairs(l) do
            local on = (nm == selCfg)
            local b = mk("TextButton", { Size = UDim2.new(1, -4, 0, 26), BackgroundColor3 = "Row", BackgroundTransparency = on and 0 or 1, Text = "", AutoButtonColor = false, LayoutOrder = i, Parent = box })
            corner(b, 6)
            local t = label(b, nm, 12, on and Th.Accent or Th.Text, FM); t.Position = UDim2.fromOffset(10, 0); t.Size = UDim2.new(1, -14, 1, 0)
            b.MouseButton1Click:Connect(function() selCfg = nm; cname:Set(nm, true); refresh() end)
        end
        status:SetText(#l .. " saved  ·  loaded: " .. (W.LoadedCfg or "none") .. "  ·  auto: " .. (W:GetAutoload() or "none"))
        if tgAuto then tgAuto:Set(W:GetAutoload() ~= nil, true) end
    end
    local function pick()
        local n = cname:Get()
        if n ~= "" then return n end
        return selCfg
    end
    cc:Buttons({ Buttons = {
        { Text = "Save", Callback = function()
            local n = pick()
            if not n or n == "" then N("Config", "Isi nama atau pilih config", "#FFA500") return end
            local ok = W:SaveConfig(n); selCfg = n; refresh()
            N(ok and "Saved" or "Gagal", n .. (W.CanFS and "" or " (sementara, executor tanpa writefile)"), ok and "#50C864" or "#DC3232")
        end },
        { Text = "Load", Callback = function()
            local n = selCfg or cname:Get()
            if not n or n == "" then N("Config", "Pilih config dulu", "#FFA500") return end
            local ok = W:LoadConfig(n); refresh()
            N(ok and "Loaded" or "Gagal", n, ok and "#50C864" or "#DC3232")
        end },
    } })
    cc:Buttons({ Buttons = {
        { Text = "Delete", Color = "#E5484D", Callback = function()
            if not selCfg then return end
            local n = selCfg; W:DeleteConfig(n); selCfg = nil; refresh()
            N("Deleted", n, "#DC3232")
        end },
        { Text = "Refresh", Callback = refresh },
    } })
    tgAuto = cc:Toggle({ Title = "Auto Load Config", Desc = "Loads the selected config on launch", Callback = function(v)
        if v then
            local n = selCfg or W.LoadedCfg
            if not n then N("Auto Load", "Pilih / load config dulu", "#FFA500"); tgAuto:Set(false, true) return end
            W:SetAutoload(n); N("Auto Load", n, "#50C864")
        else
            W:SetAutoload(nil)
        end
        refresh()
    end })
    cc:Divider("more")
    cc:Buttons({ Buttons = {
        { Text = "Rename", Callback = function()
            local n = cname:Get()
            if not selCfg or n == "" or n == selCfg then N("Rename", "Pilih config lalu ketik nama baru", "#FFA500") return end
            local ok = W:RenameConfig(selCfg, n)
            if ok then selCfg = n end
            refresh(); N(ok and "Renamed" or "Gagal", n, ok and "#50C864" or "#DC3232")
        end },
        { Text = "Reset", Color = "#E5484D", Callback = function() W:ResetAll(); N("Reset", "Semua fitur dikembalikan ke default", "#FFA500") end },
    } })
    cc:Dropdown({ Title = "Autoload mode", List = { "All accounts", "This account" }, Value = W:GetAutoMode(), id = "ui_automode",
        Callback = ui(function(v)
            if not v then return end
            local cur = W:GetAutoload()
            W:SetAutoMode(v)
            if cur then W:SetAutoload(cur) end
        end) })
    cc:Divider("share")
    cc:Button({ Text = "Copy code", Icon = "copy", Callback = function()
        local code = W:ExportCode()
        if has(setclipboard) then setclipboard(code); N("Config code", "Disalin ke clipboard", "#50C864")
        else N("Config code", code, "#6495ED", 8) end
    end })
    local pasted = cc:Input({ Placeholder = "paste a config code..." })
    cc:Button({ Text = "Import code", Icon = "download", Callback = function()
        local ok = W:ImportCode(pasted:Get())
        N(ok and "Imported" or "Gagal", ok and "Config code diterapkan" or "Kode tidak valid", ok and "#50C864" or "#DC3232")
    end })
    refresh()

    ----- Themes -----
    local ct = page:AddCard({ Title = "Themes", Icon = "palette", Column = 2 })
    local colorEls = {}
    local function syncColors()
        local p = W:GetPalette()
        for k, el in pairs(colorEls) do el:Set(p[k], true) end
    end
    ct:Dropdown({ Title = "Preset", List = THEME_LIST, Placeholder = "Select preset", Callback = ui(function(v)
        if v and THEMES[v] then W:SetPalette(THEMES[v]); syncColors() end
    end) })
    local ddTheme
    local defLbl
    local function refreshThemes()
        ddTheme:SetList(W:ThemeNames())
        defLbl:SetText("Default theme: " .. (W.DefaultTheme or "none"))
    end
    ct:Input({ Placeholder = "theme name", ButtonText = "Create", id = nil, OnButton = function(name)
        name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if name == "" then N("Theme", "Isi nama theme", "#FFA500") return end
        W.Themes[name] = W:GetPalette(); W:SaveThemes(); refreshThemes(); ddTheme:Set(name, true)
        N("Theme", "Dibuat: " .. name, "#50C864")
    end })
    ddTheme = ct:Dropdown({ Title = "Theme", List = W:ThemeNames(), Placeholder = "no themes" })
    ct:Buttons({ Buttons = {
        { Text = "Save", Callback = function()
            local n = ddTheme:Get()
            if not n then N("Theme", "Pilih theme dulu", "#FFA500") return end
            W.Themes[n] = W:GetPalette(); W:SaveThemes(); N("Theme", "Disimpan: " .. n, "#50C864")
        end },
        { Text = "Load", Callback = function()
            local n = ddTheme:Get()
            if not n or not W.Themes[n] then N("Theme", "Pilih theme dulu", "#FFA500") return end
            W:SetPalette(W.Themes[n]); syncColors(); W:SaveUI()
        end },
    } })
    ct:Buttons({ Buttons = {
        { Text = "Delete", Color = "#E5484D", Callback = function()
            local n = ddTheme:Get()
            if not n then return end
            W.Themes[n] = nil
            if W.DefaultTheme == n then W.DefaultTheme = nil end
            W:SaveThemes(); ddTheme:Set(nil, true); refreshThemes()
        end },
        { Text = "Set Default", Callback = function()
            local n = ddTheme:Get()
            if not n then N("Theme", "Pilih theme dulu", "#FFA500") return end
            W.DefaultTheme = n; W:SaveThemes(); refreshThemes(); N("Theme", "Default: " .. n, "#50C864")
        end },
    } })
    defLbl = ct:Label({ Text = "Default theme: " .. (W.DefaultTheme or "none"), Size = 12 })
    local P = W:GetPalette()
    for _, k in ipairs({ "Accent", "Background", "Surface", "Text", "Muted" }) do
        colorEls[k] = ct:Color({ Title = k == "Muted" and "Muted text" or k, Value = P[k], Callback = ui(function(c) W:SetPalette({ [k] = c }) end) })
    end
    W.Elements["ui_palette"] = {
        Get = function() return W:GetPalette() end,
        Set = function(_, v) if type(v) == "table" then W:SetPalette(v); syncColors() end end,
    }

    ----- Display -----
    local cd = page:AddCard({ Title = "Display", Icon = "layout-dashboard", Column = 2 })
    cd:Dropdown({ Title = "Weather", List = { "None", "Snow", "Rain", "Sakura" }, Value = "None", id = "ui_weather", Callback = ui(function(v) W:SetWeather(v) end) })
    cd:Dropdown({ Title = "Weather Mode", List = { "Window", "Screen" }, Value = "Window", id = "ui_weathermode", Callback = ui(function(v) if v then W:SetWeatherMode(v) end end) })
    cd:Toggle({ Title = "Dim", Value = false, id = "ui_dim", Callback = ui(function(v) W:SetDim(v) end) })
    cd:Toggle({ Title = "Glass", Desc = "Menu kaca: tembus pandang, garis tepi terang, kilau", Value = (W.Opts.Glass ~= false), id = "ui_glass", Callback = ui(function(v) W:SetTransparent(v) end) })
    cd:Slider({ Title = "Glass Transparency", Min = 5, Max = 60, Value = 30, Rounding = 0, Suffix = "%", id = "ui_transamt", Callback = ui(function(v) W:SetTransparentAmount(v / 100) end) })
    cd:Toggle({ Title = "Blur Behind", Desc = "Buramkan layar di belakang menu saat glass nyala", Value = true, id = "ui_blur", Callback = ui(function(v) W:SetBlur(v) end) })
    cd:Slider({ Title = "Blur Amount", Min = 2, Max = 30, Value = 22, Rounding = 0, Suffix = "", id = "ui_bluramt", Callback = ui(function(v) W:SetBlurAmount(v) end) })
    cd:Dropdown({ Title = "Drag Style", List = { "Normal", "Outline" }, Value = "Normal", id = "ui_drag", Callback = ui(function(v) if v then W:SetDragStyle(v) end end) })
    cd:Dropdown({ Title = "Dynamic Island", List = { "Always", "Show on Hover", "Hidden" }, Value = "Always", id = "ui_island", Callback = ui(function(v) if v then W:SetIslandMode(v) end end) })
    cd:Toggle({ Title = "Adaptive Size", Value = true, id = "ui_adaptive", Callback = ui(function(v) W.Adaptive = v; W:ApplyScale() end) })
    cd:Slider({ Title = "UI Scale", Min = 50, Max = 150, Value = 100, Rounding = 0, Suffix = "%", id = "ui_scale", Callback = ui(function(v) W.UIScaleMul = v / 100; W:ApplyScale() end) })
    cd:Dropdown({ Title = "Density", List = { "Compact", "Default", "Comfortable" }, Value = "Default", id = "ui_density", Callback = ui(function(v) if v then W:SetDensity(v) end end) })
    cd:Slider({ Title = "Corner Radius", Min = 0, Max = 16, Value = (W.Opts.Glass ~= false) and 12 or 8, Rounding = 0, Suffix = "px", id = "ui_corner", Callback = ui(function(v) W:SetCorner(v) end) })

    local ddBg, inBg
    local function applyBg()
        local mode, text = ddBg:Get(), (inBg:Get() or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if mode ~= "Image" or text == "" then W:SetBackground(W.DefaultBg) return end
        local src, err = W:ResolveImage(text, "bg.png")
        if not src then N("Background", tostring(err), "#DC3232") return end
        W:SetBackground(src)
    end
    ddBg = cd:Dropdown({ Title = "Background", List = { "None", "Image" }, Value = "None", id = "ui_bg", Callback = ui(function() applyBg() end) })
    inBg = cd:Input({ Placeholder = "image id or url", ButtonText = "Set", id = "ui_bgsrc", Callback = ui(function() applyBg() end), OnButton = function() applyBg(); W:SaveUI() end })
    cd:Slider({ Title = "Background Opacity", Min = 0, Max = 100, Value = W.BgOpacity or 40, Rounding = 0, Suffix = "%", id = "ui_bgop", Callback = ui(function(v) W:SetBackgroundOpacity(v) end) })

    W:LoadUI()
    return page
end

Lib.Presets = PRESETS
Lib.Themes = THEMES
Lib.Logo = LOGO
return Lib


