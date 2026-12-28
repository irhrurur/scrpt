-- Asylum Life — standalone invisibility (client-side, zero remotes)
-- Load: loadstring(game:HttpGet("https://cdn.jsdelivr.net/gh/irhrurur/scrpt@<pin>/invis.lua"))()
-- Toggle: F7 key, the small INVIS pill on screen, or _G.AsylumInvis.off()/on()/toggle().
--
-- What it does (all local, nothing is sent to the server, so there is nothing
-- for SanityChecks to see): every BasePart / Decal / Texture on your character,
-- accessories and equipped tools gets Transparency 1; particles, trails, beams,
-- lights, SurfaceGui / BillboardGui / Highlight are disabled; Humanoid overhead
-- distances are zeroed; HumanoidRootPart gets the game's own "Invisible"
-- attribute (makes the default RbxCharacterSounds script mute footsteps / jump /
-- land sounds) and LocalPlayer gets "TagHidden" + "TypingIndicatorDisabled"
-- (makes the game's OverheadHandler hide your overhead). Originals are saved once
-- and restored on toggle off. A light 0.3-0.5s Heartbeat pass re-applies only
-- values the game changed, and new descendants (accessories, tools, respawns)
-- are caught immediately.
--
-- Limits: Roblox never replicates instance property changes from a client to
-- the server or to other clients. This hides you on your own screen only; other
-- players still see your character unless the server itself hides it.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer

local env = (getgenv and getgenv()) or _G
if env.AsylumInvis and env.AsylumInvis.destroy then
    pcall(env.AsylumInvis.destroy)
end

local saved = setmetatable({}, { __mode = "k" })
local S = {
    on = false,
    char = nil,
    conn = nil,
    sig = nil,
    loop = nil,
    key = nil,
    gui = nil,
    pill = nil,
    pillLabel = nil,
    pillActivated = nil,
    nextPass = 0,
    destroyed = false,
}

local function remember(inst, prop, orig)
    local rec = saved[inst]
    if not rec then
        rec = {}
        saved[inst] = rec
    end
    if rec[prop] == nil then
        rec[prop] = orig
    end
end

local function hideInstance(d)
    if d:IsA("BasePart") then
        if d.Transparency ~= 1 then
            remember(d, "Transparency", d.Transparency)
            d.Transparency = 1
        end
    elseif d:IsA("Decal") then
        if d.Transparency ~= 1 then
            remember(d, "Transparency", d.Transparency)
            d.Transparency = 1
        end
    elseif d:IsA("ParticleEmitter") then
        if d.Enabled then
            remember(d, "Enabled", true)
            d.Enabled = false
            pcall(function()
                d:Clear()
            end)
        end
    elseif d:IsA("Trail") or d:IsA("Beam") or d:IsA("Fire") or d:IsA("Smoke") or d:IsA("Sparkles") then
        if d.Enabled then
            remember(d, "Enabled", true)
            d.Enabled = false
        end
    elseif d:IsA("BillboardGui") or d:IsA("SurfaceGui") or d:IsA("Highlight")
        or d:IsA("SelectionBox") or d:IsA("BoxHandleAdornment") then
        if d.Enabled then
            remember(d, "Enabled", true)
            d.Enabled = false
        end
    elseif d:IsA("PointLight") or d:IsA("SpotLight") or d:IsA("SurfaceLight") then
        if d.Enabled then
            remember(d, "Enabled", true)
            d.Enabled = false
        end
    elseif d:IsA("ForceField") then
        if d.Visible then
            remember(d, "Visible", true)
            d.Visible = false
        end
    end
end

local function hideHum(h)
    if h.DisplayDistanceType ~= Enum.HumanoidDisplayDistanceType.None then
        remember(h, "DisplayDistanceType", h.DisplayDistanceType)
        h.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
    end
    if h.NameDisplayDistance ~= 0 then
        remember(h, "NameDisplayDistance", h.NameDisplayDistance)
        h.NameDisplayDistance = 0
    end
    if h.HealthDisplayDistance ~= 0 then
        remember(h, "HealthDisplayDistance", h.HealthDisplayDistance)
        h.HealthDisplayDistance = 0
    end
end

local function hideAttrs(char)
    if not char then
        return
    end
    local root = char:FindFirstChild("HumanoidRootPart")
    if root and root:GetAttribute("Invisible") ~= true then
        pcall(function()
            root:SetAttribute("Invisible", true)
        end)
    end
    if LocalPlayer:GetAttribute("TagHidden") ~= true then
        pcall(function()
            LocalPlayer:SetAttribute("TagHidden", true)
        end)
    end
    if LocalPlayer:GetAttribute("TypingIndicatorDisabled") ~= true then
        pcall(function()
            LocalPlayer:SetAttribute("TypingIndicatorDisabled", true)
        end)
    end
end

local function clearAttrs(char)
    if char then
        local root = char:FindFirstChild("HumanoidRootPart")
        if root then
            pcall(function()
                root:SetAttribute("Invisible", nil)
            end)
        end
    end
    pcall(function()
        LocalPlayer:SetAttribute("TagHidden", false)
        LocalPlayer:SetAttribute("TypingIndicatorDisabled", false)
    end)
end

local function applyAll(char)
    if not char then
        return
    end
    local list = char:GetDescendants()
    for i = 1, #list do
        hideInstance(list[i])
    end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum then
        hideHum(hum)
    end
    hideAttrs(char)
end

local function restoreAll()
    for inst, rec in pairs(saved) do
        for prop, orig in pairs(rec) do
            pcall(function()
                inst[prop] = orig
            end)
        end
    end
    saved = setmetatable({}, { __mode = "k" })
    clearAttrs(S.char or LocalPlayer.Character)
end

local function updatePill()
    local label = S.pillLabel
    if not label then
        return
    end
    if S.on then
        label.Text = "INVIS  ON"
        label.TextColor3 = Color3.fromRGB(120, 255, 170)
    else
        label.Text = "INVIS  OFF"
        label.TextColor3 = Color3.fromRGB(210, 214, 222)
    end
end

local function makePill()
    local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 15)
    if not pg then
        return
    end
    local gui = Instance.new("ScreenGui")
    gui.Name = "QuickInvisPill"
    gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.DisplayOrder = 50
    gui.Parent = pg

    local btn = Instance.new("TextButton")
    btn.Name = "Pill"
    btn.AutoButtonColor = false
    btn.Text = ""
    btn.Size = UDim2.new(0, 104, 0, 34)
    btn.Position = UDim2.new(0, 12, 0.5, 0)
    btn.AnchorPoint = Vector2.new(0, 0.5)
    btn.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
    btn.BackgroundTransparency = 0.2
    btn.BorderSizePixel = 0
    btn.Parent = gui

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 17)
    corner.Parent = btn

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(70, 76, 90)
    stroke.Thickness = 1
    stroke.Transparency = 0.35
    stroke.Parent = btn

    local label = Instance.new("TextLabel")
    label.Name = "Label"
    label.BackgroundTransparency = 1
    label.Size = UDim2.fromScale(1, 1)
    label.Font = Enum.Font.GothamBold
    label.TextSize = 13
    label.Text = "INVIS  OFF"
    label.TextColor3 = Color3.fromRGB(210, 214, 222)
    label.Parent = btn

    S.gui = gui
    S.pill = btn
    S.pillLabel = label
    updatePill()
end

local function bindChar(char)
    if S.conn then
        S.conn:Disconnect()
        S.conn = nil
    end
    if not char then
        return
    end
    S.conn = char.DescendantAdded:Connect(function(d)
        if S.on and not S.destroyed and S.char == char then
            hideInstance(d)
        end
    end)
end

local function setOn(v)
    v = v and true or false
    if S.destroyed or v == S.on then
        return
    end
    S.on = v
    if v then
        S.char = LocalPlayer.Character
        saved = setmetatable({}, { __mode = "k" })
        bindChar(S.char)
        S.nextPass = 0
        applyAll(S.char)
    else
        restoreAll()
    end
    updatePill()
    print("[invis] " .. (v and "ON" or "OFF"))
end

local function tick()
    if S.destroyed or not S.on then
        return
    end
    local char = LocalPlayer.Character
    if char ~= S.char then
        S.char = char
        saved = setmetatable({}, { __mode = "k" })
        bindChar(char)
        S.nextPass = 0
    end
    if not char then
        return
    end
    local now = os.clock()
    if now < S.nextPass then
        return
    end
    S.nextPass = now + 0.30 + math.random() * 0.20
    applyAll(char)
end

local function destroy()
    if S.destroyed then
        return
    end
    if S.on then
        restoreAll()
    end
    S.destroyed = true
    S.on = false
    if S.loop then S.loop:Disconnect() end
    if S.key then S.key:Disconnect() end
    if S.sig then S.sig:Disconnect() end
    if S.conn then S.conn:Disconnect() end
    if S.pillActivated then S.pillActivated:Disconnect() end
    if S.gui then S.gui:Destroy() end
    if env.AsylumInvis and env.AsylumInvis.destroy == destroy then
        env.AsylumInvis = nil
    end
end

local api = {
    on = function() setOn(true) end,
    off = function() setOn(false) end,
    toggle = function() setOn(not S.on) end,
    isOn = function() return S.on end,
    set = setOn,
    destroy = destroy,
}
env.AsylumInvis = api
if _G ~= env then
    _G.AsylumInvis = api
end

local okPill = pcall(makePill)
if not okPill then
    S.gui = nil
    S.pill = nil
    S.pillLabel = nil
end

S.sig = LocalPlayer.CharacterAdded:Connect(function(ch)
    if S.destroyed then
        return
    end
    S.char = ch
    saved = setmetatable({}, { __mode = "k" })
    bindChar(ch)
    S.nextPass = 0
    if S.on then
        task.defer(function()
            if S.on and not S.destroyed and S.char == ch then
                applyAll(ch)
            end
        end)
    end
end)

S.key = UserInputService.InputBegan:Connect(function(input)
    if S.destroyed then
        return
    end
    if input.KeyCode == Enum.KeyCode.F7 then
        setOn(not S.on)
    end
end)

if S.pill then
    S.pillActivated = S.pill.Activated:Connect(function()
        setOn(not S.on)
    end)
end

S.loop = RunService.Heartbeat:Connect(tick)

setOn(true)
