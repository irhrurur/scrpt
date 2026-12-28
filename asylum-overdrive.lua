--[[
    ASYLUM // OVERDRIVE  v2.3.1
    game : Asylum Life (place 132352755769957)
    exec : Madium PC / Delta mobile — touch UI, single file, loadstring-ready
    parts: 1 (this) state+UI  2 ESP+combat  3 movement+auto+boot
]]

-- ── services ──────────────────────────────────────────────────────────
local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService     = game:GetService("TweenService")
local Lighting         = game:GetService("Lighting")
local ReplicatedStorage= game:GetService("ReplicatedStorage")
local TeleportService  = game:GetService("TeleportService")
local HttpService      = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
local Camera      = workspace.CurrentCamera
local VERSION     = "2.3.1"
local PLACE_ID    = 132352755769957

local function getGuiParent()
    if gethui then
        local ok, h = pcall(gethui)
        if ok and h then return h end
    end
    local ok, cg = pcall(function() return game:GetService("CoreGui") end)
    if ok and cg then return cg end
    return LocalPlayer:WaitForChild("PlayerGui")
end
local GuiParent = getGuiParent()

-- ── state ─────────────────────────────────────────────────────────────
local DEFAULTS = {
    -- visuals
    esp = false, espBox = true, espName = true, espDist = true,
    espHealth = true, espTracer = false, espSkeleton = false,
    espTeam = true, espItems = false, fullbright = false, antiBlur = false,
    -- combat
    aim = false, aimPart = "Head", aimFov = 120, aimTeam = true,
    aura = false, auraRadius = 14, instantSwing = false,
    hitbox = false, hitboxSize = 12,
    -- movement
    speed = false, speedValue = 32, jump = false, jumpValue = 80,
    infJump = false, fly = false, flySpeed = 55, noclip = false, invis = false,
    -- auto
    autoEscape = false, serverHop = false, autoScav = false, antiAfk = false,
}
local SAVE_FILE = "asylum_overdrive_v3.json"
local State = {}
for k, v in pairs(DEFAULTS) do State[k] = v end

local saveQueued = false
local function saveConfig()
    if type(writefile) ~= "function" then return end
    if saveQueued then return end
    saveQueued = true
    task.delay(0.6, function()
        saveQueued = false
        pcall(function() writefile(SAVE_FILE, HttpService:JSONEncode(State)) end)
    end)
end

if type(isfile) == "function" and type(readfile) == "function" then
    pcall(function()
        if isfile(SAVE_FILE) then
            local data = HttpService:JSONDecode(readfile(SAVE_FILE))
            for k, v in pairs(DEFAULTS) do
                if type(data[k]) == type(v) then State[k] = data[k] end
            end
        end
    end)
end

-- Never resume an active feature on injection. Load preferences only, so the
-- first observable action is always the user flipping a switch.
State.esp = false
State.aim = false
State.aura = false
State.hitbox = false
State.instantSwing = false
State.speed = false
State.jump = false
State.infJump = false
State.fly = false
State.noclip = false
State.invis = false
State.autoScav = false
State.autoEscape = false
State.antiAfk = false
State.fullbright = false
State.antiBlur = false

-- ── anticheat bypass ──────────────────────────────────────────────────
-- Boot stays passive: no metatable hooks, no Instance.new hooks, no service
-- tampering. Combat hooks are installed lazily only when a feature needs them.

-- ── ui toolkit ────────────────────────────────────────────────────────
local Theme = {
    bg      = Color3.fromRGB(14, 16, 22),
    panel   = Color3.fromRGB(22, 25, 34),
    raised  = Color3.fromRGB(30, 34, 46),
    stroke  = Color3.fromRGB(46, 52, 68),
    accent  = Color3.fromRGB(63, 224, 255),
    accent2 = Color3.fromRGB(255, 61, 127),
    text    = Color3.fromRGB(232, 236, 245),
    dim     = Color3.fromRGB(138, 146, 166),
    good    = Color3.fromRGB(110, 231, 160),
    off     = Color3.fromRGB(52, 58, 74),
    font    = Enum.Font.Gotham,
    fontB   = Enum.Font.GothamBold,
}

local function mk(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props or {}) do inst[k] = v end
    if parent then inst.Parent = parent end
    return inst
end

local function corner(parent, r)
    return mk("UICorner", { CornerRadius = UDim.new(0, r or 6) }, parent)
end

local function stroke(parent, color, thickness, transparency)
    return mk("UIStroke", {
        Color = color or Theme.stroke,
        Thickness = thickness or 1,
        Transparency = transparency or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, parent)
end

local function pad(parent, top, bottom, left, right)
    return mk("UIPadding", {
        PaddingTop = UDim.new(0, top or 0),
        PaddingBottom = UDim.new(0, bottom or 0),
        PaddingLeft = UDim.new(0, left or 0),
        PaddingRight = UDim.new(0, right or 0),
    }, parent)
end

-- ── notifications ─────────────────────────────────────────────────────
local notifyLayer = mk("ScreenGui", {
    Name = "Notifications", ResetOnSpawn = false,
    IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    DisplayOrder = 999,
}, GuiParent)
local notifyHost = mk("Frame", {
    AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 12),
    Size = UDim2.fromOffset(230, 0), AutomaticSize = Enum.AutomaticSize.Y,
    BackgroundTransparency = 1,
}, notifyLayer)
mk("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, notifyHost)

local notifyOrder = 0
local function notify(text, kind)
    notifyOrder += 1
    local accent = Theme.accent
    if kind == "good" then accent = Theme.good
    elseif kind == "bad" then accent = Theme.accent2 end
    local card = mk("Frame", {
        LayoutOrder = notifyOrder, Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = Theme.panel,
        BackgroundTransparency = 0.04, BorderSizePixel = 0,
    }, notifyHost)
    corner(card, 8); stroke(card, Theme.stroke)
    mk("Frame", {
        Size = UDim2.new(0, 3, 1, 0), BackgroundColor3 = accent, BorderSizePixel = 0,
    }, card)
    local label = mk("TextLabel", {
        Size = UDim2.new(1, -18, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        Position = UDim2.fromOffset(12, 0), BackgroundTransparency = 1,
        Font = Theme.font, TextSize = 12, TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, Text = text,
    }, card)
    pad(card, 8, 8, 6, 8)
    task.delay(4, function()
        local tween = TweenService:Create(card, TweenInfo.new(0.25), { BackgroundTransparency = 1 })
        TweenService:Create(label, TweenInfo.new(0.2), { TextTransparency = 1 }):Play()
        tween:Play(); tween.Completed:Wait(); if card then card:Destroy() end
    end)
end

-- ── window ────────────────────────────────────────────────────────────
local gui = mk("ScreenGui", {
    Name = "Interface", ResetOnSpawn = false,
    IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    DisplayOrder = 999,
}, GuiParent)

local window = mk("Frame", {
    Name = "Window", Size = UDim2.fromOffset(330, 360),
    Position = UDim2.new(0.5, 0, 0.5, 0), AnchorPoint = Vector2.new(0.5, 0.5),
    BackgroundColor3 = Theme.bg, BorderSizePixel = 0, ClipsDescendants = true,
}, gui)
corner(window, 10); stroke(window, Theme.stroke)

local header = mk("Frame", {
    Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = Theme.panel, BorderSizePixel = 0,
}, window)
mk("Frame", {
    Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, 0),
    BackgroundColor3 = Theme.stroke, BorderSizePixel = 0,
}, header)
mk("TextLabel", {
    Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -70, 1, 0),
    BackgroundTransparency = 1, Font = Theme.fontB, TextSize = 13,
    TextColor3 = Theme.text, TextXAlignment = Enum.TextXAlignment.Left,
    Text = "ASYLUM // OVERDRIVE",
}, header)
mk("TextLabel", {
    Position = UDim2.new(1, -108, 0, 0), Size = UDim2.fromOffset(74, 34),
    BackgroundTransparency = 1, Font = Theme.font, TextSize = 9,
    TextColor3 = Theme.accent, TextXAlignment = Enum.TextXAlignment.Right,
    Text = "v" .. VERSION,
}, header)

local minBtn = mk("TextButton", {
    Size = UDim2.fromOffset(30, 34), Position = UDim2.new(1, -30, 0, 0),
    BackgroundTransparency = 1, Text = "-", Font = Theme.fontB, TextSize = 16,
    TextColor3 = Theme.dim, AutoButtonColor = false,
}, header)

local bubble = mk("TextButton", {
    Size = UDim2.fromOffset(44, 44), AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -14, 0.5, 0), BackgroundColor3 = Theme.panel,
    Text = "A", Font = Theme.fontB, TextSize = 18, TextColor3 = Theme.accent,
    BorderSizePixel = 0, AutoButtonColor = false, Visible = false,
}, gui)
corner(bubble, 22); stroke(bubble, Theme.accent, 1, 0.55)

local function setMinimized(min)
    window.Visible = not min
    bubble.Visible = min
end
minBtn.Activated:Connect(function() setMinimized(true) end)
bubble.Activated:Connect(function() setMinimized(false) end)

local dragging, dragInput, dragStart, startPos = false, nil, nil, nil
header.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
    or input.UserInputType == Enum.UserInputType.Touch then
        dragging, dragInput = true, input
        dragStart, startPos = input.Position, window.Position
    end
end)
UserInputService.InputChanged:Connect(function(input)
    if dragging and (input == dragInput or input.UserInputType == Enum.UserInputType.MouseMovement) then
        local d = input.Position - dragStart
        window.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
            startPos.Y.Scale, startPos.Y.Offset + d.Y)
    end
end)
UserInputService.InputEnded:Connect(function(input)
    if input == dragInput then dragging, dragInput = false, nil end
end)

-- ── tabs + pages ──────────────────────────────────────────────────────
local TABS = { "Visuals", "Combat", "Motion", "Auto", "Misc" }
local tabBar = mk("Frame", {
    Size = UDim2.new(1, 0, 0, 26), Position = UDim2.fromOffset(0, 34),
    BackgroundColor3 = Theme.panel, BorderSizePixel = 0,
}, window)
local pages, tabBtns = {}, {}

local function selectTab(name)
    for n, btn in pairs(tabBtns) do
        btn.label.TextColor3 = (n == name) and Theme.accent or Theme.dim
        btn.underline.Visible = (n == name)
    end
    for n, p in pairs(pages) do p.Visible = (n == name) end
end

for i, name in ipairs(TABS) do
    local btn = mk("TextButton", {
        Size = UDim2.new(1 / #TABS, 0, 1, 0),
        Position = UDim2.new((i - 1) / #TABS, 0, 0, 0),
        BackgroundTransparency = 1, Text = "", AutoButtonColor = false,
    }, tabBar)
    local lbl = mk("TextLabel", {
        Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
        Font = Theme.fontB, TextSize = 10, Text = name:upper(), TextColor3 = Theme.dim,
    }, btn)
    local underline = mk("Frame", {
        Size = UDim2.new(1, -12, 0, 2), Position = UDim2.new(0, 6, 1, -2),
        BackgroundColor3 = Theme.accent, BorderSizePixel = 0, Visible = false,
    }, btn)
    tabBtns[name] = { label = lbl, underline = underline }
    btn.Activated:Connect(function() selectTab(name) end)

    local page = mk("ScrollingFrame", {
        Name = name, Size = UDim2.new(1, 0, 1, -60), Position = UDim2.fromOffset(0, 60),
        BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false,
        ScrollBarThickness = 3, ScrollBarImageColor3 = Theme.accent,
        CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y, ClipsDescendants = true,
    }, window)
    mk("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, page)
    pad(page, 6, 16, 12, 12)
    pages[name] = page
end
selectTab("Visuals")

-- ── components ────────────────────────────────────────────────────────
local UI = {}
local painters = {}

function UI.Section(pageName, text)
    local row = mk("Frame", { Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1 }, pages[pageName])
    mk("TextLabel", {
        Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1,
        Font = Theme.fontB, TextSize = 10, TextColor3 = Theme.accent,
        TextXAlignment = Enum.TextXAlignment.Left, Text = text:upper(),
    }, row)
    return row
end

function UI.Note(pageName, text)
    return mk("TextLabel", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1, Font = Theme.font, TextSize = 10,
        TextColor3 = Theme.dim, TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left, Text = text,
    }, pages[pageName])
end

function UI.Toggle(pageName, key, text, callback)
    local row = mk("Frame", { Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1 }, pages[pageName])
    mk("TextLabel", {
        Size = UDim2.new(1, -46, 1, 0), BackgroundTransparency = 1,
        Font = Theme.font, TextSize = 12, TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left, Text = text,
    }, row)
    local bg = mk("Frame", {
        Size = UDim2.fromOffset(36, 18), Position = UDim2.new(1, -36, 0.5, -9),
        BackgroundColor3 = Theme.off, BorderSizePixel = 0,
    }, row)
    corner(bg, 9)
    local knob = mk("Frame", {
        Size = UDim2.fromOffset(14, 14), BackgroundColor3 = Theme.text, BorderSizePixel = 0,
    }, bg)
    corner(knob, 7)

    local function paint(instant)
        local on = State[key] and true or false
        local bgColor = on and Theme.accent or Theme.off
        local knobPos = on and UDim2.new(1, -16, 0.5, -7) or UDim2.new(0, 2, 0.5, -7)
        if instant then
            bg.BackgroundColor3 = bgColor; knob.Position = knobPos
        else
            local info = TweenInfo.new(0.14)
            TweenService:Create(bg, info, { BackgroundColor3 = bgColor }):Play()
            TweenService:Create(knob, info, { Position = knobPos }):Play()
        end
    end
    paint(true)
    painters[key] = paint

    local hit = mk("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "" }, row)
    hit.Activated:Connect(function()
        State[key] = not State[key]
        paint(false); saveConfig()
        if callback then task.spawn(callback, State[key]) end
    end)
    return row
end

function UI.Slider(pageName, key, text, minV, maxV, step, callback, fmt)
    local row = mk("Frame", { Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1 }, pages[pageName])
    mk("TextLabel", {
        Size = UDim2.new(1, -50, 0, 16), BackgroundTransparency = 1,
        Font = Theme.font, TextSize = 12, TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left, Text = text,
    }, row)
    local valueLabel = mk("TextLabel", {
        Size = UDim2.fromOffset(50, 16), Position = UDim2.new(1, -50, 0, 0),
        BackgroundTransparency = 1, Font = Theme.fontB, TextSize = 11,
        TextColor3 = Theme.accent, TextXAlignment = Enum.TextXAlignment.Right,
    }, row)
    local track = mk("Frame", {
        Size = UDim2.new(1, 0, 0, 14), Position = UDim2.fromOffset(0, 22),
        BackgroundColor3 = Theme.off, BorderSizePixel = 0,
    }, row)
    corner(track, 7)
    local fill = mk("Frame", { Size = UDim2.new(0, 0, 1, 0), BackgroundColor3 = Theme.accent, BorderSizePixel = 0 }, track)
    corner(fill, 7)
    local knob = mk("Frame", {
        Size = UDim2.fromOffset(14, 14), Position = UDim2.new(0, 0, 0.5, -7),
        BackgroundColor3 = Theme.text, BorderSizePixel = 0, ZIndex = 2,
    }, track)
    corner(knob, 7)

    local function format(v)
        if fmt then return fmt(v) end
        if step < 1 then
            local s = tostring(step)
            local dot = s:find("%.")
            local dec = dot and (#s - dot) or 1
            return string.format("%." .. math.min(3, math.max(1, dec)) .. "f", v)
        end
        return tostring(math.floor(v + 0.5))
    end

    local function paint()
        local rel = 0
        if maxV > minV then rel = math.clamp((State[key] - minV) / (maxV - minV), 0, 1) end
        fill.Size = UDim2.new(rel, 0, 1, 0)
        knob.Position = UDim2.new(rel, 0, 0.5, -7)
        valueLabel.Text = format(State[key])
    end
    paint()

    local draggingSlider, activeInput = false, nil
    local function applyAt(pos)
        local rel = math.clamp((pos.X - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        local raw = minV + (maxV - minV) * rel
        local v = math.clamp(math.floor(raw / step + 0.5) * step, minV, maxV)
        if step >= 1 then v = math.floor(v + 0.5) end
        if v ~= State[key] then
            State[key] = v; paint(); saveConfig()
            if callback then task.spawn(callback, v) end
        end
    end

    local hit = mk("TextButton", {
        Size = UDim2.new(1, 12, 1, 12), Position = UDim2.fromOffset(-6, -6),
        BackgroundTransparency = 1, Text = "", ZIndex = 3,
    }, track)
    hit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
            draggingSlider, activeInput = true, input
            applyAt(input.Position)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if draggingSlider and (input == activeInput or input.UserInputType == Enum.UserInputType.MouseMovement) then
            applyAt(input.Position)
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input == activeInput then draggingSlider, activeInput = false, nil end
    end)
    return row
end

function UI.Cycle(pageName, key, text, options, callback)
    local row = mk("Frame", { Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1 }, pages[pageName])
    mk("TextLabel", {
        Size = UDim2.new(1, -110, 1, 0), BackgroundTransparency = 1,
        Font = Theme.font, TextSize = 12, TextColor3 = Theme.text,
        TextXAlignment = Enum.TextXAlignment.Left, Text = text,
    }, row)
    local btn = mk("TextButton", {
        Size = UDim2.fromOffset(100, 22), Position = UDim2.new(1, -100, 0.5, -11),
        BackgroundColor3 = Theme.raised, Text = "", AutoButtonColor = false, BorderSizePixel = 0,
    }, row)
    corner(btn, 6); stroke(btn, Theme.stroke)
    local lbl = mk("TextLabel", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Font = Theme.fontB,
        TextSize = 10, TextColor3 = Theme.accent, Text = tostring(State[key]),
    }, btn)
    btn.Activated:Connect(function()
        local idx = 1
        for i, v in ipairs(options) do
            if v == State[key] then idx = i break end
        end
        idx = (idx % #options) + 1
        State[key] = options[idx]
        lbl.Text = tostring(State[key])
        saveConfig()
        if callback then task.spawn(callback, State[key]) end
    end)
    return row
end

function UI.Button(pageName, text, callback, color)
    local btn = mk("TextButton", {
        Size = UDim2.new(1, 0, 0, 28), BackgroundColor3 = Theme.raised, BorderSizePixel = 0,
        AutoButtonColor = false, Font = Theme.fontB, TextSize = 11,
        TextColor3 = color or Theme.text, Text = text:upper(),
    }, pages[pageName])
    corner(btn, 7); stroke(btn, Theme.stroke)
    btn.Activated:Connect(function() task.spawn(callback) end)
    return btn
end

-- [part 2 attaches here: Drawing adapter + ESP + silent aim + kill aura + hitbox]

-- ════════════════════════════════════════════════════════════════════
-- PART 2 — ESP, silent aim, kill aura, hitbox
-- paste directly under part 1
-- ════════════════════════════════════════════════════════════════════
DEFAULTS.espNPC = true
if State.espNPC == nil then
    State.espNPC = true
    if type(readfile) == "function" and type(isfile) == "function" then
        pcall(function()
            if isfile(SAVE_FILE) then
                local data = HttpService:JSONDecode(readfile(SAVE_FILE))
                if type(data.espNPC) == "boolean" then State.espNPC = data.espNPC end
            end
        end)
    end
end

local espGui = mk("ScreenGui", {
    Name = "Overlay", ResetOnSpawn = false, IgnoreGuiInset = true,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 5,
}, GuiParent)

-- ── esp primitives ──────────────────────────────────────────────────
local DRAW = false
pcall(function()
    if type(Drawing) == "table" and type(Drawing.new) == "function" then
        local probe = Drawing.new("Square")
        if probe then
            pcall(function() probe:Remove() end)
            DRAW = true
        end
    end
end)

local function project(v)
    local p = Camera:WorldToViewportPoint(v)
    if p.Z <= 0 then return nil end
    return Vector2.new(p.X, p.Y)
end

local SIGNS = { -1, 1 }
local function boxFromCF(cf, size)
    local minX, minY, maxX, maxY, n = math.huge, math.huge, -math.huge, -math.huge, 0
    local hx, hy, hz = size.X * 0.5, size.Y * 0.5, size.Z * 0.5
    for _, sx in ipairs(SIGNS) do
        for _, sy in ipairs(SIGNS) do
            for _, sz in ipairs(SIGNS) do
                local p = project(cf:PointToWorldSpace(Vector3.new(sx * hx, sy * hy, sz * hz)))
                if p then
                    n += 1
                    if p.X < minX then minX = p.X end
                    if p.Y < minY then minY = p.Y end
                    if p.X > maxX then maxX = p.X end
                    if p.Y > maxY then maxY = p.Y end
                end
            end
        end
    end
    if n < 2 then return nil end
    local vp = Camera.ViewportSize
    if maxX < 0 or minX > vp.X or maxY < 0 or minY > vp.Y then return nil end
    return minX, minY, maxX, maxY
end

local function boundsOf(inst)
    if inst:IsA("BasePart") then
        return boxFromCF(inst.CFrame, inst.Size)
    elseif inst:IsA("Model") then
        local ok, cf, size = pcall(inst.GetBoundingBox, inst)
        if ok and cf and size then return boxFromCF(cf, size) end
    end
end

-- ── roster + rows ───────────────────────────────────────────────────
local ESP = { rows = {}, npcs = {}, byModel = {} }
local humans, items = {}, {}
local lastScan = 0

local function sameTeam(plr)
    if not plr or plr == LocalPlayer then return false end
    local ok, res = pcall(function()
        return plr.Team ~= nil and plr.Team == LocalPlayer.Team
    end)
    return ok and res
end

local function colorFor(kind, plr)
    if kind == "player" then
        local ok, c = pcall(function() return plr and plr.Team and plr.TeamColor.Color end)
        if ok and c then return c end
        return Theme.accent
    elseif kind == "npc" then
        return Theme.accent2
    end
    return Color3.fromRGB(255, 214, 102)
end

local function newRow()
    local r = {}

    r.box = Drawing.new("Square")
    r.box.Thickness = 1.5
    r.box.Filled = false
    r.box.Color = Theme.accent
    r.box.ZIndex = 2
    r.box.Visible = false

    r.hpBg = Drawing.new("Square")
    r.hpBg.Filled = true
    r.hpBg.Color = Color3.fromRGB(8, 9, 12)
    r.hpBg.ZIndex = 2
    r.hpBg.Visible = false

    r.hp = Drawing.new("Square")
    r.hp.Filled = true
    r.hp.Color = Theme.good
    r.hp.ZIndex = 3
    r.hp.Visible = false

    r.name = Drawing.new("Text")
    r.name.Size = 13
    r.name.Center = true
    r.name.Outline = true
    r.name.OutlineColor = Color3.new(0, 0, 0)
    r.name.Color = Theme.text
    r.name.ZIndex = 4
    r.name.Visible = false

    r.dist = Drawing.new("Text")
    r.dist.Size = 12
    r.dist.Center = true
    r.dist.Outline = true
    r.dist.OutlineColor = Color3.new(0, 0, 0)
    r.dist.Color = Theme.dim
    r.dist.ZIndex = 4
    r.dist.Visible = false

    r.tracer = Drawing.new("Line")
    r.tracer.Thickness = 1
    r.tracer.ZIndex = 1
    r.tracer.Visible = false

    r.lines = {}
    for i = 1, 16 do
        local l = Drawing.new("Line")
        l.Thickness = 1.5
        l.ZIndex = 2
        l.Visible = false
        r.lines[i] = l
    end

    return r
end

local function destroyRow(r)
    local objs = { r.box, r.hpBg, r.hp, r.name, r.dist, r.tracer }
    for i = 1, #objs do
        local o = objs[i]
        if o then pcall(function() o:Remove() end) end
    end
    for i = 1, #r.lines do
        local l = r.lines[i]
        if l then pcall(function() l:Remove() end) end
    end
end

local function hideRow(r)
    r.box.Visible = false
    r.hpBg.Visible = false
    r.hp.Visible = false
    r.name.Visible = false
    r.dist.Visible = false
    r.tracer.Visible = false
    for i = 1, #r.lines do r.lines[i].Visible = false end
end

local function considerHumanoid(h)
    local m = h.Parent
    if m and m:IsA("Model") and m ~= LocalPlayer.Character and Players:GetPlayerFromCharacter(m) == nil then
        ESP.npcs[m] = true
    end
end
pcall(function()
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("Humanoid") then considerHumanoid(d) end
    end
end)
workspace.DescendantAdded:Connect(function(d)
    if d:IsA("Humanoid") then considerHumanoid(d) end
end)
workspace.DescendantRemoving:Connect(function(d)
    if d:IsA("Model") then ESP.npcs[d] = nil
    elseif d:IsA("Humanoid") and d.Parent then ESP.npcs[d.Parent] = nil end
end)

local function refreshRoster(now, force)
    if not force and now - lastScan < 0.2 then return end
    lastScan = now
    local newHumans, newItems = {}, {}
    local byModel = {}
    local seen = {}
    local function addHuman(model, kind, plr)
        if not model or seen[model] or model == LocalPlayer.Character then return end
        local hum = model:FindFirstChildOfClass("Humanoid")
        if not hum or hum.Health <= 0 then return end
        if not (model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Head")) then return end
        seen[model] = true
        local entry = { inst = model, kind = kind, player = plr, hum = hum }
        newHumans[#newHumans + 1] = entry
        byModel[model] = entry
    end
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then addHuman(plr.Character, "player", plr) end
    end
    for model in pairs(ESP.npcs) do
        if model.Parent then addHuman(model, "npc", nil) end
    end
    if State.espItems then
        local folder = workspace:FindFirstChild("ScavengerHunt")
        if folder then
            for _, child in ipairs(folder:GetChildren()) do
                if child:IsA("Model") or child:IsA("BasePart") then
                    newItems[#newItems + 1] = { inst = child, kind = "item" }
                end
            end
        end
    end
    humans, items = newHumans, newItems
    ESP.byModel = byModel
end

-- ── skeleton ────────────────────────────────────────────────────────
local R15_BONES = {
    { "Head", "UpperTorso" }, { "UpperTorso", "LowerTorso" },
    { "UpperTorso", "LeftUpperArm" }, { "LeftUpperArm", "LeftLowerArm" },
    { "LeftLowerArm", "LeftHand" },
    { "UpperTorso", "RightUpperArm" }, { "RightUpperArm", "RightLowerArm" },
    { "RightLowerArm", "RightHand" },
    { "LowerTorso", "LeftUpperLeg" }, { "LeftUpperLeg", "LeftLowerLeg" },
    { "LeftLowerLeg", "LeftFoot" },
    { "LowerTorso", "RightUpperLeg" }, { "RightUpperLeg", "RightLowerLeg" },
    { "RightLowerLeg", "RightFoot" },
}
local R6_BONES = {
    { "Head", "Torso" }, { "Torso", "Left Arm" }, { "Torso", "Right Arm" },
    { "Torso", "Left Leg" }, { "Torso", "Right Leg" },
}

local function drawSkeleton(r, char, col)
    local bones = char:FindFirstChild("UpperTorso") and R15_BONES or R6_BONES
    local idx = 0
    for _, pair in ipairs(bones) do
        local a, b = char:FindFirstChild(pair[1]), char:FindFirstChild(pair[2])
        local pa = (a and a:IsA("BasePart")) and project(a.Position) or nil
        local pb = (b and b:IsA("BasePart")) and project(b.Position) or nil
        if pa and pb then
            idx += 1
            local l = r.lines[idx]
            if l then
                l.From = pa
                l.To = pb
                l.Color = col
                l.Visible = true
            end
        end
    end
    for i = idx + 1, #r.lines do r.lines[i].Visible = false end
end

-- ── esp update ──────────────────────────────────────────────────────
function ESP.Update(now)
    Camera = workspace.CurrentCamera
    refreshRoster(now)

    if not State.esp or not DRAW then
        if next(ESP.rows) then
            for k, r in pairs(ESP.rows) do destroyRow(r); ESP.rows[k] = nil end
        end
        return
    end

    local active = {}
    local vp = Camera.ViewportSize
    local bottom = Vector2.new(vp.X * 0.5, vp.Y)

    local function renderEntry(entry)
        local inst, kind, plr = entry.inst, entry.kind, entry.player
        if not inst.Parent then return end
        active[inst] = true
        local row = ESP.rows[inst]
        if not row then row = newRow(); ESP.rows[inst] = row end
        if kind == "npc" and not State.espNPC then hideRow(row); return end
        if kind == "player" and not State.espTeam and sameTeam(plr) then hideRow(row); return end

        local minX, minY, maxX, maxY = boundsOf(inst)
        if not minX then hideRow(row); return end

        local col = colorFor(kind, plr)
        local bw = math.max(maxX - minX, 1)
        local bh = math.max(maxY - minY, 1)
        local cx = (minX + maxX) * 0.5

        row.box.Position = Vector2.new(minX, minY)
        row.box.Size = Vector2.new(bw, bh)
        row.box.Color = col
        row.box.Visible = State.espBox

        local hum = entry.hum
        if State.espHealth and hum and hum.Parent then
            local frac = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
            row.hpBg.Position = Vector2.new(minX - 6, minY)
            row.hpBg.Size = Vector2.new(3, bh)
            row.hpBg.Visible = true
            local fh = math.max(bh * frac, 1)
            row.hp.Position = Vector2.new(minX - 6, minY + bh - fh)
            row.hp.Size = Vector2.new(3, fh)
            row.hp.Color = Theme.accent2:Lerp(Theme.good, frac)
            row.hp.Visible = true
        else
            row.hpBg.Visible = false
            row.hp.Visible = false
        end

        if State.espName then
            local label = inst.Name
            if kind == "player" and plr then
                label = (plr.DisplayName ~= "" and plr.DisplayName) or plr.Name
            end
            row.name.Text = label
            row.name.Color = col
            row.name.Position = Vector2.new(cx, minY - 16)
            row.name.Visible = true
        else
            row.name.Visible = false
        end

        if State.espDist then
            local root = inst:FindFirstChild("HumanoidRootPart") or inst:FindFirstChild("Head")
            local pos = root and root.Position or inst:GetPivot().Position
            local dist = (Camera.CFrame.Position - pos).Magnitude
            row.dist.Text = string.format("%d studs", math.floor(dist + 0.5))
            row.dist.Position = Vector2.new(cx, maxY + 2)
            row.dist.Visible = true
        else
            row.dist.Visible = false
        end

        if State.espTracer then
            row.tracer.From = bottom
            row.tracer.To = Vector2.new(cx, maxY)
            row.tracer.Color = col
            row.tracer.Visible = true
        else
            row.tracer.Visible = false
        end

        if State.espSkeleton and kind ~= "item" then
            drawSkeleton(row, inst, col)
        else
            for i = 1, #row.lines do row.lines[i].Visible = false end
        end
    end

    for _, entry in ipairs(humans) do renderEntry(entry) end
    for _, entry in ipairs(items) do renderEntry(entry) end

    for key, row in pairs(ESP.rows) do
        if not active[key] then destroyRow(row); ESP.rows[key] = nil end
    end
end

-- ── lighting ────────────────────────────────────────────────────────
local fbSaved = nil
local function applyFullbright(on)
    if on then
        if not fbSaved then
            fbSaved = {
                Brightness = Lighting.Brightness, ClockTime = Lighting.ClockTime,
                Ambient = Lighting.Ambient, OutdoorAmbient = Lighting.OutdoorAmbient,
                FogEnd = Lighting.FogEnd, GlobalShadows = Lighting.GlobalShadows,
            }
        end
        Lighting.Brightness = 2
        Lighting.ClockTime = 14
        Lighting.Ambient = Color3.fromRGB(190, 190, 190)
        Lighting.OutdoorAmbient = Color3.fromRGB(190, 190, 190)
        Lighting.GlobalShadows = false
        Lighting.FogEnd = 100000
    elseif fbSaved then
        for k, v in pairs(fbSaved) do pcall(function() Lighting[k] = v end) end
        fbSaved = nil
    end
end

local function applyAntiBlur()
    if not State.antiBlur then return end
    for _, d in ipairs(Lighting:GetDescendants()) do
        if d:IsA("BlurEffect") then
            if d.Size ~= 0 then d.Size = 0 end
            if d.Enabled then d.Enabled = false end
        end
    end
end
Lighting.DescendantAdded:Connect(function(d)
    if State.antiBlur and d:IsA("BlurEffect") then
        d.Size = 0
        d.Enabled = false
    end
end)

-- ── combat ──────────────────────────────────────────────────────────
local fovRing = mk("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1, Visible = false, ZIndex = 4,
}, espGui)
mk("UICorner", { CornerRadius = UDim.new(1, 0) }, fovRing)
stroke(fovRing, Theme.accent, 1, 0.55)

local Combat = { target = nil, lastSwing = 0, lastTame = 0 }
local indexInstalled, namecallInstalled, installHooks = false, false, nil

local function partFor(char, partName)
    if partName == "Head" then
        return char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart")
    elseif partName == "Torso" then
        return char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso") or char:FindFirstChild("HumanoidRootPart")
    end
    return char:FindFirstChild(partName) or char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart")
end

local function originPos()
    local char = LocalPlayer.Character
    local root = char and (char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Head"))
    return root and root.Position or Camera.CFrame.Position
end

local function pickAim()
    local vp = Camera.ViewportSize
    local cx, cy = vp.X * 0.5, vp.Y * 0.5
    local fov = math.max(State.aimFov, 1)
    local bestD = fov * fov
    local best = nil
    for _, t in ipairs(humans) do
        if t.hum.Health > 0 and not (State.aimTeam and sameTeam(t.player)) then
            local part = partFor(t.inst, State.aimPart)
            local p = part and project(part.Position)
            if p then
                local dx, dy = p.X - cx, p.Y - cy
                local d = dx * dx + dy * dy
                if d <= bestD then
                    bestD = d
                    best = { char = t.inst, part = part, pos = part.Position, player = t.player, hum = t.hum }
                end
            end
        end
    end
    return best
end

local function pickAura()
    local origin = originPos()
    local bestD = math.max(State.auraRadius, 1)
    local best = nil
    for _, t in ipairs(humans) do
        if t.hum.Health > 0 and not (State.aimTeam and sameTeam(t.player)) then
            local root = t.inst:FindFirstChild("HumanoidRootPart") or t.inst:FindFirstChild("Head")
            if root then
                local d = (root.Position - origin).Magnitude
                if d <= bestD then
                    bestD = d
                    local part = partFor(t.inst, State.aimPart) or root
                    best = { char = t.inst, root = root, part = part, pos = part.Position, player = t.player, hum = t.hum }
                end
            end
        end
    end
    return best
end

local function tameCooldowns(tool)
    for _, d in ipairs(tool:GetDescendants()) do
        if d:IsA("NumberValue") or d:IsA("IntValue") then
            local n = d.Name:lower()
            if n:find("cool") or n:find("delay") or n:find("swing") or n:find("rate") then
                if d.Value ~= 0 then pcall(function() d.Value = 0 end) end
            end
        end
    end
end

-- Tools handed out by Asylum Life are not always "equipped" in the engine's
-- eyes, so Tool:Activate() only warns and does nothing. Prefer firing the
-- game's own Activated listeners with firesignal; fall back to Activate().
local function triggerTool(tool)
    local fired = false
    if type(getconnections) == "function" and type(firesignal) == "function" then
        local ok, conns = pcall(getconnections, tool.Activated)
        if ok and type(conns) == "table" and #conns > 0 then
            fired = pcall(firesignal, tool.Activated)
        end
    end
    if not fired then pcall(function() tool:Activate() end) end
end

function Combat.Update(dt, now)
    Camera = workspace.CurrentCamera
    refreshRoster(now)

    if State.aim then
        local r = math.max(State.aimFov, 4)
        fovRing.Size = UDim2.fromOffset(r * 2, r * 2)
        fovRing.Position = UDim2.fromOffset(Camera.ViewportSize.X * 0.5, Camera.ViewportSize.Y * 0.5)
        fovRing.Visible = true
    else
        fovRing.Visible = false
    end

    local target = nil
    if State.aim then target = pickAim() end

    local auraTarget = nil
    if State.aura then auraTarget = pickAura() end
    if auraTarget then
        target = {
            char = auraTarget.char, part = auraTarget.part, pos = auraTarget.pos,
            player = auraTarget.player, hum = auraTarget.hum,
        }
    end
    Combat.target = target

    if (State.aim or State.hitbox or State.aura) and installHooks then
        pcall(installHooks)
    end

    if State.aura and auraTarget then
        local char = LocalPlayer.Character
        local tool = char and char:FindFirstChildOfClass("Tool")
        if tool then
            local interval = State.instantSwing and 0.055 or 0.22
            if now - Combat.lastSwing >= interval then
                Combat.lastSwing = now
                if State.instantSwing and now - Combat.lastTame >= 0.5 then
                    Combat.lastTame = now
                    tameCooldowns(tool)
                end
                triggerTool(tool)
            end
        end
    end
end

-- ── metamethod hooks: silent aim + hitbox ───────────────────────────
local function isHitboxTarget(part)
    local model = part:FindFirstAncestorOfClass("Model")
    if not model or model == LocalPlayer.Character then return false end
    local n = part.Name
    if n ~= "Head" and n ~= "HumanoidRootPart" and n ~= "UpperTorso" and n ~= "Torso" then
        return false
    end
    local entry = ESP.byModel[model]
    if not entry then return false end
    return not (State.aimTeam and sameTeam(entry.player))
end

installHooks = function()
    local needNamecall = State.aim or State.aura
    if indexInstalled and (namecallInstalled or not needNamecall) then return end
    if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function" then return end
    local wrap = (type(newcclosure) == "function") and newcclosure or function(f) return f end
    local gameMt = (type(getrawmetatable) == "function") and getrawmetatable(game) or nil
    local rawIndex = gameMt and gameMt.__index or nil
    local rawNamecall = gameMt and gameMt.__namecall or nil

    if not indexInstalled then
        indexInstalled = true
        pcall(function()
            -- Madium invokes the freshly installed hook once during hookmetamethod itself,
            -- before it has returned the old function. Seed the upvalue with the raw
            -- metamethod so that reentrant call never reaches a nil upvalue.
            local oldIndex = rawIndex
            local ret = hookmetamethod(game, "__index", wrap(function(self, key)
                -- This hook runs for every property read in the game. Keep the idle
                -- path to a couple of table reads so it costs almost nothing.
                if State.hitbox or State.aim or State.aura then
                    if typeof(self) == "Instance" then
                        if State.hitbox and key == "Size" and self:IsA("BasePart") and isHitboxTarget(self) then
                            local s = math.max(State.hitboxSize, 1)
                            return Vector3.new(s, s, s)
                        end
                        if (State.aim or State.aura) and self:IsA("Mouse") then
                            local t = Combat.target
                            if t and t.part and t.part.Parent then
                                local eye = Camera.CFrame.Position
                                if key == "Hit" then
                                    local d = t.pos - eye
                                    if d.Magnitude > 1e-3 then return CFrame.lookAt(eye, t.pos) end
                                elseif key == "Target" then
                                    return t.part
                                elseif key == "UnitRay" then
                                    local d = t.pos - eye
                                    if d.Magnitude > 1e-3 then return Ray.new(eye, d.Unit) end
                                end
                            end
                        end
                    end
                end
                if type(oldIndex) == "function" then
                    return oldIndex(self, key)
                end
                error("OVERDRIVE: missing __index fallback", 2)
            end))
            if type(ret) == "function" then oldIndex = ret end
        end)
    end

    if needNamecall and not namecallInstalled then
        namecallInstalled = true
        pcall(function()
            local oldNamecall = rawNamecall
            local ret = hookmetamethod(game, "__namecall", wrap(function(self, ...)
                -- Idle path: when silent aim is off or there is no target, forward
                -- straight through without touching getnamecallmethod or allocating.
                local t = Combat.target
                if not ((State.aim or State.aura) and t and t.part and t.part.Parent) then
                    if type(oldNamecall) == "function" then return oldNamecall(self, ...) end
                    error("OVERDRIVE: missing __namecall fallback", 2)
                end
                local method = getnamecallmethod()
                if typeof(self) == "Instance" then
                    if method == "FindPartOnRay" or method == "FindPartOnRayWithIgnoreList" or method == "FindPartOnRayWithWhitelist" then
                        local args = { ... }
                        local ray = args[1]
                        if typeof(ray) == "Ray" and self:IsA("WorldRoot") then
                            local d = t.pos - ray.Origin
                            if d.Magnitude > 1e-3 then
                                args[1] = Ray.new(ray.Origin, d.Unit * math.max(d.Magnitude, 1000))
                                if type(oldNamecall) == "function" then
                                    return oldNamecall(self, table.unpack(args))
                                end
                            end
                        end
                    elseif method == "Raycast" then
                        local args = { ... }
                        local origin, dir = args[1], args[2]
                        if typeof(origin) == "Vector3" and typeof(dir) == "Vector3" then
                            local d = t.pos - origin
                            if d.Magnitude > 1e-3 then
                                args[2] = d.Unit * math.max(d.Magnitude, 1000)
                                if type(oldNamecall) == "function" then
                                    return oldNamecall(self, table.unpack(args))
                                end
                            end
                        end
                    end
                end
                if type(oldNamecall) == "function" then
                    return oldNamecall(self, ...)
                end
                error("OVERDRIVE: missing __namecall fallback", 2)
            end))
            if type(ret) == "function" then oldNamecall = ret end
        end)
    end
end
-- ── runtime loop ────────────────────────────────────────────────────
local visAcc, fbApplied = 0, nil

RunService.RenderStepped:Connect(function(dt)
    if State.unloaded then return end
    local now = os.clock()
    visAcc += dt
    if State.fullbright ~= fbApplied then
        applyFullbright(State.fullbright)
        fbApplied = State.fullbright
    end
    if visAcc >= 0.25 then
        visAcc = 0
        applyAntiBlur()
    end
    ESP.Update(now)
    Combat.Update(dt, now)
end)

-- [part 3 attaches here: tab wiring, movement, auto, boot]

-- ════════════════════════════════════════════════════════════════════
-- PART 3 — settings UI, movement, auto, boot
-- paste directly under part 2
-- ════════════════════════════════════════════════════════════════════

-- ── movement + auto helpers ─────────────────────────────────────────
local flyBV, flyBG, flyChar = nil, nil, nil
local lastSpeedSet, lastJumpSet = false, false
local savedSpeed, savedJump, speedHum = nil, nil, nil
local noclipped = {}
local scavAcc = 0
local noclipAcc = 0

local function getHum()
    local char = LocalPlayer.Character
    if not char then return nil, nil, nil end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    return hum, root, char
end

local function stopFly()
    if flyBV then pcall(function() flyBV:Destroy() end); flyBV = nil end
    if flyBG then pcall(function() flyBG:Destroy() end); flyBG = nil end
    flyChar = nil
end

local function updateSpeedJump(hum)
    if not hum then return end
    if hum ~= speedHum then
        speedHum = hum
        savedSpeed, savedJump = nil, nil
        lastSpeedSet, lastJumpSet = false, false
    end
    -- Never boost a downed / ragdolled character; let the game's crawl speed stand.
    -- WalkSpeed is re-applied from Stepped (speedConn) because the game pins it
    -- back to base every frame; savedSpeed here is only for restoring on toggle off.
    local downed = hum.Health <= 0 or hum.PlatformStand
    if State.speed then
        if not downed then
            if savedSpeed == nil then savedSpeed = hum.WalkSpeed end
            lastSpeedSet = true
        end
    elseif lastSpeedSet then
        hum.WalkSpeed = savedSpeed or 16
        savedSpeed = nil
        lastSpeedSet = false
    end
    if State.jump then
        if not downed then
            if savedJump == nil then savedJump = hum.JumpPower end
            if not hum.UseJumpPower then hum.UseJumpPower = true end
            if hum.JumpPower ~= State.jumpValue then hum.JumpPower = State.jumpValue end
            lastJumpSet = true
        end
    elseif lastJumpSet then
        hum.JumpPower = savedJump or 50
        savedJump = nil
        lastJumpSet = false
    end
end

-- invisibility: fully client-side stealth (no remotes, nothing reaches the
-- server, so SanityChecks has nothing to see). Writes Transparency on every
-- character part / accessory / equipped tool and decal, disables particles,
-- trails, beams, lights and overhead guis, zeroes Humanoid name/health display,
-- and sets the game's own "Invisible" attribute on HumanoidRootPart (mutes
-- RbxCharacterSounds) plus TagHidden / TypingIndicatorDisabled on LocalPlayer
-- (hides the game's OverheadHandler nametag). Originals are saved once per
-- instance/property and restored on toggle off, respawn or unload. Runs only
-- while toggled on, on a jittered 0.14-0.26s cadence, and writes only values
-- that differ - no per-frame property traffic and no instances created.
-- NOTE: Roblox does not replicate property changes from a client to other
-- clients; this hides you on your own screen only. Other players keep seeing
-- your character unless the server itself hides it.
local invisSaved = setmetatable({}, { __mode = "k" })
local invisChar = nil
local invisNext = 0

local function invisAttrs(char, on)
    if char then
        local root = char:FindFirstChild("HumanoidRootPart")
        if root then
            pcall(function() root:SetAttribute("Invisible", on or nil) end)
        end
    end
    pcall(function()
        LocalPlayer:SetAttribute("TagHidden", on and true or false)
        LocalPlayer:SetAttribute("TypingIndicatorDisabled", on and true or false)
    end)
end

local function invisRestore()
    for inst, rec in pairs(invisSaved) do
        if inst.Parent then
            for prop, val in pairs(rec) do
                pcall(function() inst[prop] = val end)
            end
        end
    end
    invisSaved = setmetatable({}, { __mode = "k" })
    invisAttrs(invisChar, false)
end

local function invisSave(inst, prop, val)
    local rec = invisSaved[inst]
    if not rec then rec = {}; invisSaved[inst] = rec end
    if rec[prop] == nil then rec[prop] = val end
end

local function invisApply(char, hum)
    invisAttrs(char, true)
    local list = char:GetDescendants()
    for i = 1, #list do
        local d = list[i]
        if d:IsA("BasePart") then
            if d.Transparency ~= 1 then
                invisSave(d, "Transparency", d.Transparency)
                d.Transparency = 1
            end
            if d.LocalTransparencyModifier ~= 1 then
                d.LocalTransparencyModifier = 1
            end
        elseif d:IsA("Decal") or d:IsA("Texture") then
            if d.Transparency ~= 1 then
                invisSave(d, "Transparency", d.Transparency)
                d.Transparency = 1
            end
        elseif d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam")
            or d:IsA("BillboardGui") or d:IsA("Highlight") or d:IsA("SurfaceGui")
            or d:IsA("Fire") or d:IsA("Smoke") or d:IsA("Sparkles")
            or d:IsA("SelectionBox") or d:IsA("BoxHandleAdornment")
            or d:IsA("PointLight") or d:IsA("SpotLight") or d:IsA("SurfaceLight") then
            if d.Enabled then
                invisSave(d, "Enabled", d.Enabled)
                d.Enabled = false
            end
        elseif d:IsA("ForceField") then
            if d.Visible then
                invisSave(d, "Visible", d.Visible)
                d.Visible = false
            end
        end
    end
    if hum then
        if hum.DisplayDistanceType ~= Enum.HumanoidDisplayDistanceType.None then
            invisSave(hum, "DisplayDistanceType", hum.DisplayDistanceType)
            hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
        end
        if hum.NameDisplayDistance ~= 0 then
            invisSave(hum, "NameDisplayDistance", hum.NameDisplayDistance)
            hum.NameDisplayDistance = 0
        end
        if hum.HealthDisplayDistance ~= 0 then
            invisSave(hum, "HealthDisplayDistance", hum.HealthDisplayDistance)
            hum.HealthDisplayDistance = 0
        end
    end
end

local function updateInvisibility(hum, char, now)
    if not State.invis then
        if invisChar then
            invisRestore()
            invisChar = nil
            invisNext = 0
        end
        return
    end
    if not char then return end
    if char ~= invisChar then
        -- respawn: old parts are gone; restore any survivor, then rebind
        invisRestore()
        invisChar = char
        invisNext = 0
    end
    if now < invisNext then return end
    invisNext = now + 0.14 + math.random() * 0.12
    invisApply(char, hum)
end

local function updateNoclip(char, dt)
    if not char then return end
    if State.noclip then
        noclipAcc += dt or 0
        if noclipAcc < 0.2 then return end
        noclipAcc = 0
        for _, d in ipairs(char:GetDescendants()) do
            if d:IsA("BasePart") and d.CanCollide then
                noclipped[d] = true
                d.CanCollide = false
            end
        end
    elseif next(noclipped) then
        for part in pairs(noclipped) do
            if part.Parent then pcall(function() part.CanCollide = true end) end
        end
        noclipped = {}
    end
end

local function updateFly(char, root, hum)
    if not State.fly then
        if flyBV or flyBG then stopFly() end
        return
    end
    if not root or not hum then stopFly(); return end
    if hum.PlatformStand or hum.Health <= 0 then stopFly(); return end
    if flyChar ~= char or not flyBV or not flyBV.Parent or not flyBG or not flyBG.Parent then
        stopFly()
        flyChar = char
        local bv = Instance.new("BodyVelocity")
        bv.Name = "PHYSICS_VELOCITY"
        bv.MaxForce = Vector3.new(100000, 100000, 100000)
        bv.P = 1250
        bv.Velocity = Vector3.zero
        bv.Parent = root
        local bg = Instance.new("BodyGyro")
        bg.Name = "PHYSICS_VELOCITY"
        bg.MaxTorque = Vector3.new(100000, 100000, 100000)
        bg.P = 3000
        bg.D = 100
        bg.CFrame = root.CFrame
        bg.Parent = root
        flyBV, flyBG = bv, bg
    end
    local cam = workspace.CurrentCamera
    local md = hum.MoveDirection
    local up = 0
    if UserInputService:IsKeyDown(Enum.KeyCode.Space) then up += 1 end
    if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then up -= 1 end
    local speed = math.max(State.flySpeed, 1)
    local vel = Vector3.zero
    if md.Magnitude > 0.05 then
        vel = Vector3.new(md.X, 0, md.Z).Unit * speed
        local pitch = cam.CFrame.LookVector.Y
        vel += Vector3.new(0, pitch * speed * 1.4, 0)
    end
    vel += Vector3.new(0, up * speed, 0)
    local maxSpeed = speed * 1.6
    if vel.Magnitude > maxSpeed then vel = vel.Unit * maxSpeed end
    flyBV.Velocity = vel
    local look = cam.CFrame.LookVector
    flyBG.CFrame = CFrame.lookAt(root.Position, root.Position + look)
end

local function updateAutoScav(dt, root)
    if not State.autoScav then scavAcc = 0; return end
    scavAcc += dt
    if scavAcc < 0.4 then return end
    scavAcc = 0
    if not root then return end
    local folder = workspace:FindFirstChild("ScavengerHunt")
    if not folder then return end
    local bestPos, bestDist = nil, math.huge
    for _, child in ipairs(folder:GetChildren()) do
        local pos
        if child:IsA("BasePart") then
            pos = child.Position
        elseif child:IsA("Model") then
            local ok, cf = pcall(function() return child:GetPivot() end)
            if ok and cf then pos = cf.Position end
        end
        if pos then
            local d = (pos - root.Position).Magnitude
            if d < bestDist then bestDist = d; bestPos = pos end
        end
    end
    if bestPos then
        pcall(function()
            root.Velocity = Vector3.zero
            root.CFrame = CFrame.new(bestPos + Vector3.new(0, 3, 0))
        end)
    end
end

-- ── auto escape ─────────────────────────────────────────────────────
local ESCAPE_WAYPOINTS = {
    Vector3.new(180.77767944335938, 279.8816833496094, -480.2005310058594),
    Vector3.new(14.035196304321289, 287.36865234375, -420.35418701171875),
    Vector3.new(-82.18074798583984, 291.15850830078125, -420.96453857421875),
    Vector3.new(-76.2624740600586, 292.92645263671875, -399.64434814453125),
    Vector3.new(-76.2624740600586, 524.6904907226562, -399.64434814453125),
    Vector3.new(2.3468916416168213, 520.1138305664062, -271.34210205078125),
    Vector3.new(0.6772763133049011, 525.689208984375, 400.3138122558594),
}

local function fireGuiButton(btn)
    if not (btn and btn:IsA("TextButton")) then return end
    pcall(function() btn.Activated:Fire() end)
    if type(firesignal) == "function" then pcall(firesignal, btn.Activated) end
end

local function clickEscapeGuis()
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local teamGui = pg and pg:FindFirstChild("team")
    local bg = teamGui and teamGui:FindFirstChild("Background")
    if not bg then return end
    local main = bg:FindFirstChild("MainBody", true)
    if main then
        local patient = main:FindFirstChild("PATIENT")
        fireGuiButton(patient and patient:FindFirstChild("Join"))
    end
    task.wait(0.5)
    local sub = bg:FindFirstChild("SubTeamsBody", true)
    if sub then
        local patient = sub:FindFirstChild("Patient")
        fireGuiButton(patient and patient:FindFirstChild("Join"))
    end
end

local function flyToAsync(target, speed)
    local conn
    local finished = false
    local deadline = os.clock() + 30
    conn = RunService.RenderStepped:Connect(function()
        if State.unloaded or not State.autoEscape then finished = true; return end
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        if not root or os.clock() > deadline then finished = true; return end
        local dir = target - root.Position
        local dist = dir.Magnitude
        if dist < 5 then
            root.Velocity = Vector3.zero
            finished = true
            return
        end
        root.Velocity = dir.Unit * speed
        root.RotVelocity = Vector3.zero
        root.CFrame = CFrame.lookAt(root.Position, target)
    end)
    while not finished do
        task.wait(0.05)
    end
    if conn then conn:Disconnect() end
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if root then pcall(function() root.Velocity = Vector3.zero end) end
end

-- ── connections ─────────────────────────────────────────────────────
-- Infinite jump. Tool input cannot rely on Humanoid.Jump while airborne (the
-- humanoid ignores it in Freefall), so an air press gives the root part an
-- upward impulse instead. Debounced so JumpRequest + Space InputBegan firing
-- for the same press only acts once.
local lastInfJump = 0
local function infJumpBoost()
    if State.unloaded or not State.infJump then return end
    local hum, root = getHum()
    if not (hum and root) or hum.Health <= 0 or hum.PlatformStand then return end
    local now = os.clock()
    if now - lastInfJump < 0.09 then return end
    lastInfJump = now
    local okState, st = pcall(function() return hum:GetState() end)
    if okState and (st == Enum.HumanoidStateType.Landed
        or st == Enum.HumanoidStateType.Running
        or st == Enum.HumanoidStateType.RunningNoPhysics) then
        hum.Jump = true
    else
        local v = root.AssemblyLinearVelocity
        local up = (hum.UseJumpPower and math.max(hum.JumpPower, 46)) or 46
        root.AssemblyLinearVelocity = Vector3.new(v.X, up, v.Z)
    end
end

local jumpConn = UserInputService.JumpRequest:Connect(infJumpBoost)
local infJumpKeyConn = UserInputService.InputBegan:Connect(function(input, processed)
    if State.unloaded then return end
    if input.KeyCode == Enum.KeyCode.Space then infJumpBoost() end
end)

local idleConn = LocalPlayer.Idled:Connect(function()
    if State.unloaded or not State.antiAfk then return end
    local ok, vu = pcall(function() return game:GetService("VirtualUser") end)
    if ok and vu then
        pcall(function()
            vu:CaptureController()
            vu:ClickButton2(Vector2.new(0, 0))
        end)
    else
        local hum = getHum()
        if hum and hum.Health > 0 then hum.Jump = true end
    end
end)

local moveConn = RunService.Heartbeat:Connect(function(dt)
    if State.unloaded then return end
    local hum, root, char = getHum()
    if hum and root then
        updateSpeedJump(hum)
        updateNoclip(char, dt)
        updateInvisibility(hum, char, os.clock())
        updateFly(char, root, hum)
        updateAutoScav(dt, root)
    else
        stopFly()
    end
end)

-- Asylum Life pins WalkSpeed back to its base value every RenderStepped, so a
-- Heartbeat write is overwritten before the physics step. Stepped runs after
-- that reset and right before physics, so the boosted value actually moves the
-- character. Runs only while Walk Speed is toggled on.
local speedConn = RunService.Stepped:Connect(function()
    if State.unloaded or not State.speed then return end
    local hum, root = getHum()
    if not hum or not root then return end
    if hum.Health <= 0 or hum.PlatformStand then return end
    local target = State.speedValue
    if hum.WalkSpeed ~= target then hum.WalkSpeed = target end
end)

local invisKeyConn = UserInputService.InputBegan:Connect(function(input, processed)
    if State.unloaded then return end
    if input.KeyCode == Enum.KeyCode.F7 then
        State.invis = not State.invis
        if painters.invis then painters.invis(false) end
        saveConfig()
        notify("Invisibility " .. (State.invis and "ON" or "OFF"), State.invis and "good" or "bad")
        print("[Asylum Overdrive] invis:", State.invis)
    end
end)

-- ── Visuals tab ─────────────────────────────────────────────────────
UI.Section("Visuals", "Player ESP")
UI.Toggle("Visuals", "esp", "Master ESP", function(on)
    if on then
        print("[OD] ESP on | targets " .. tostring(#humans) .. " | drawing " .. tostring(DRAW))
    end
end)
UI.Toggle("Visuals", "espBox", "Boxes")
UI.Toggle("Visuals", "espHealth", "Health Bars")
UI.Toggle("Visuals", "espName", "Names")
UI.Toggle("Visuals", "espDist", "Distance")
UI.Toggle("Visuals", "espTracer", "Tracers")
UI.Toggle("Visuals", "espSkeleton", "Skeleton")
UI.Toggle("Visuals", "espTeam", "Show Teammates")
UI.Toggle("Visuals", "espNPC", "NPC ESP")
UI.Toggle("Visuals", "espItems", "Scavenger Items")
UI.Section("Visuals", "Lighting")
UI.Toggle("Visuals", "fullbright", "Fullbright")
UI.Toggle("Visuals", "antiBlur", "Anti-Blur")

-- ── Combat tab ──────────────────────────────────────────────────────
UI.Section("Combat", "Silent Aim")
UI.Toggle("Combat", "aim", "Silent Aim")
UI.Cycle("Combat", "aimPart", "Hit Part", { "Head", "Torso", "HumanoidRootPart" })
UI.Slider("Combat", "aimFov", "FOV Radius (px)", 40, 600, 5)
UI.Toggle("Combat", "aimTeam", "Ignore Teammates")
UI.Section("Combat", "Melee")
UI.Toggle("Combat", "aura", "Kill Aura")
UI.Slider("Combat", "auraRadius", "Aura Radius (studs)", 4, 40, 1)
UI.Toggle("Combat", "instantSwing", "Instant Swing")
UI.Note("Combat", "Kill Aura silently aims at the nearest target and fires the equipped tool's Activated event (falls back to Tool:Activate). Instant Swing raises the swing rate and zeros cooldown/delay values inside the tool.")
UI.Section("Combat", "Hitbox")
UI.Toggle("Combat", "hitbox", "Hitbox Expander")
UI.Slider("Combat", "hitboxSize", "Hitbox Size (studs)", 4, 30, 1)
UI.Note("Combat", "Spoofs Size on Head, HumanoidRootPart and torso parts of valid targets for ray checks. Client-side only.")

-- ── Motion tab ──────────────────────────────────────────────────────
UI.Section("Motion", "Stealth")
UI.Toggle("Motion", "invis", "Invisibility")
UI.Note("Motion", "Invisibility: hides every character part, accessory, equipped tool, decal, particle, light and overhead on your screen, and sets the game's own Invisible / TagHidden attributes so your character sounds and nametag go quiet. 100% local (no remotes, nothing for SanityChecks to see) - other players still see you unless the server hides you. F7 toggles. No hooks; re-applies on a jittered 0.14-0.26s pass only while on.")
UI.Section("Motion", "Ground")
UI.Toggle("Motion", "speed", "Walk Speed")
UI.Slider("Motion", "speedValue", "Speed Value", 16, 120, 1)
UI.Toggle("Motion", "jump", "Jump Power")
UI.Slider("Motion", "jumpValue", "Jump Value", 50, 250, 5)
UI.Toggle("Motion", "infJump", "Infinite Jump")
UI.Toggle("Motion", "noclip", "Noclip")
UI.Section("Motion", "Flight")
UI.Toggle("Motion", "fly", "Fly")
UI.Slider("Motion", "flySpeed", "Fly Speed", 20, 150, 1)
UI.Note("Motion", "Fly: push the thumbstick to move; tilt the camera up or down to climb or dive. PC keys: Space up, LeftCtrl / LeftShift down.")

-- ── Auto tab ────────────────────────────────────────────────────────
UI.Section("Auto", "Farming")
UI.Toggle("Auto", "autoScav", "Auto Collect Scavenger Items")
UI.Note("Auto", "Hops the HumanoidRootPart to the nearest workspace.ScavengerHunt item every 0.4s.")
UI.Toggle("Auto", "antiAfk", "Anti-AFK")
UI.Section("Auto", "Escape")
UI.Button("Auto", "Run / Cancel Auto Escape", function()
    if State.autoEscape then
        State.autoEscape = false
        notify("Auto escape cancelled", "bad")
        return
    end
    State.autoEscape = true
    task.spawn(function()
        notify("Auto escape started", "good")
        pcall(clickEscapeGuis)
        local prevNoclip = State.noclip
        State.noclip = true
        for _, wp in ipairs(ESCAPE_WAYPOINTS) do
            if not State.autoEscape or State.unloaded then break end
            flyToAsync(wp, 45)
            task.wait(0.05)
        end
        if not prevNoclip then State.noclip = false end
        if State.autoEscape and not State.unloaded then
            notify("Escape route done — hopping in 18s", "good")
            task.wait(18)
            if State.autoEscape and not State.unloaded then
                State.autoEscape = false
                saveConfig()
                pcall(function() TeleportService:Teleport(PLACE_ID, LocalPlayer) end)
                return
            end
        end
        State.autoEscape = false
    end)
end, Theme.accent)
UI.Button("Auto", "Server Hop (New Server)", function()
    notify("Hopping server...", "good")
    pcall(function() TeleportService:Teleport(PLACE_ID, LocalPlayer) end)
end)

-- ── Misc tab ────────────────────────────────────────────────────────
UI.Section("Misc", "Core")
UI.Note("Misc", "Passive boot: no metatable hooks, no Instance.new hooks, no service edits. Silent Aim / Kill Aura install the mouse + namecall hooks, Hitbox installs the Size hook; Invisibility installs nothing.")
UI.Button("Misc", "Unload Hub", function()
    State.esp = false; State.aim = false; State.aura = false; State.hitbox = false
    State.speed = false; State.jump = false; State.infJump = false
    State.fly = false; State.noclip = false; State.invis = false; State.autoScav = false
    State.autoEscape = false; State.antiAfk = false
    if State.fullbright then State.fullbright = false; pcall(applyFullbright, false) end
    stopFly()
    pcall(invisRestore); invisChar = nil; invisNext = 0
    Combat.target = nil
    for k, r in pairs(ESP.rows) do destroyRow(r); ESP.rows[k] = nil end
    if type(cleardrawcache) == "function" then pcall(cleardrawcache) end
    State.unloaded = true
    saveConfig()
    for _, c in ipairs({ moveConn, jumpConn, idleConn, invisKeyConn, infJumpKeyConn, speedConn }) do
        if c then pcall(function() c:Disconnect() end) end
    end
    if gui then gui:Destroy() end
    if espGui then espGui:Destroy() end
    if notifyLayer then notifyLayer:Destroy() end
    print("[Asylum Overdrive] unloaded")
end, Theme.accent2)
UI.Section("Misc", "Info")
UI.Note("Misc", "Asylum Overdrive v" .. VERSION .. " — built for Asylum Life (place " .. PLACE_ID .. "), Madium / Delta touch UI. Config autosaves to asylum_overdrive_v3.json.")

-- ── boot ────────────────────────────────────────────────────────────
selectTab("Visuals")
saveConfig()
notify("Asylum Overdrive v" .. VERSION .. " loaded", "good")
print("[Asylum Overdrive] v" .. VERSION .. " loaded — place " .. PLACE_ID)
