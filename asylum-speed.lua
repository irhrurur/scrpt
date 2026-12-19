-- Asylum Life speed control v4
-- Active at 32 on load. Enforces WalkSpeed on three channels, auto-falls back
-- to velocity mode if the game keeps resetting WalkSpeed.
-- Left click pill: cycle 16/24/32/48/64.  Right click: 16.  Drag: move.
-- RightShift / F2: cycle.  Chat: ;speed N | ;speed off | ;speed mode vel|ws

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local LP = Players.LocalPlayer

local LEVELS = { 16, 24, 32, 48, 64 }
local target = 32
local mode = "ws"
local hum, hrp
local conns = {}
local btn, liveLbl
local fails = 0
local autoSwitched = false

local function wipe()
    for i = 1, #conns do
        pcall(function() conns[i]:Disconnect() end)
    end
    conns = {}
end

local function paint()
    if btn then
        btn.Text = "SPD " .. tostring(target)
        if target > 16 then
            btn.TextColor3 = Color3.fromRGB(80, 255, 160)
        else
            btn.TextColor3 = Color3.fromRGB(190, 195, 205)
        end
    end
    if liveLbl then
        local live = "--"
        if hum and hum.Parent then
            live = tostring(math.floor(hum.WalkSpeed + 0.5))
        end
        liveLbl.Text = "live " .. live .. "   " .. string.upper(mode)
    end
end

local function enforce()
    if hum and hum.Parent and hum.WalkSpeed ~= target then
        hum.WalkSpeed = target
    end
end

local function bind(char)
    wipe()
    hum = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 15)
    hrp = char:FindFirstChild("HumanoidRootPart") or char:WaitForChild("HumanoidRootPart", 15)
    if not hum then
        print("[speed] no humanoid in character")
        return
    end

    fails = 0
    enforce()

    conns[#conns + 1] = hum:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
        if hum.WalkSpeed ~= target then
            hum.WalkSpeed = target
        end
    end)

    conns[#conns + 1] = RunService.Heartbeat:Connect(function()
        if not hum.Parent then return end
        if hum.WalkSpeed ~= target then
            fails = fails + 1
            hum.WalkSpeed = target
            if fails > 90 and not autoSwitched and mode == "ws" then
                autoSwitched = true
                mode = "vel"
                print("[speed] WalkSpeed is being reset every frame, switched to velocity mode")
                paint()
            end
        else
            fails = 0
        end
    end)

    local stepSig = RunService.PreSimulation or RunService.Stepped
    if stepSig then
        conns[#conns + 1] = stepSig:Connect(function()
            if hum.Parent and hum.WalkSpeed ~= target then
                hum.WalkSpeed = target
            end
        end)
    end

    conns[#conns + 1] = RunService.Heartbeat:Connect(function()
        if mode ~= "vel" or not hrp or not hrp.Parent then return end
        local md = hum.MoveDirection
        if md.Magnitude > 0.05 then
            local v = hrp.AssemblyLinearVelocity
            local d = md.Unit * target
            hrp.AssemblyLinearVelocity = Vector3.new(d.X, v.Y, d.Z)
        end
    end)

    paint()
    print("[speed] bound humanoid, walkspeed " .. tostring(hum.WalkSpeed))
end

LP.CharacterAdded:Connect(function(char)
    task.spawn(bind, char)
end)

if LP.Character then
    task.spawn(bind, LP.Character)
end

local function setTarget(n)
    target = math.clamp(math.floor(n + 0.5), 16, 120)
    enforce()
    paint()
    print("[speed] target " .. tostring(target))
end

local function cycle()
    local nextTarget = nil
    for _, v in ipairs(LEVELS) do
        if v > target then
            nextTarget = v
            break
        end
    end
    setTarget(nextTarget or LEVELS[1])
end

local function guiParent()
    if type(gethui) == "function" then
        local ok, h = pcall(gethui)
        if ok and h then return h end
    end
    local ok, cg = pcall(function() return game:GetService("CoreGui") end)
    if ok and cg then return cg end
    return nil
end

pcall(function()
    local gui = Instance.new("ScreenGui")
    gui.Name = "Info"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 999
    gui.Enabled = true
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local parent = guiParent()
    if parent then
        local ok = pcall(function() gui.Parent = parent end)
        if not ok then parent = nil end
    end
    if not parent then
        gui.Parent = LP:WaitForChild("PlayerGui")
    end

    local b = Instance.new("TextButton")
    b.Name = "Speed"
    b.Active = true
    b.Selectable = false
    b.AnchorPoint = Vector2.new(0, 0.5)
    b.Position = UDim2.new(0, 14, 0.5, 0)
    b.Size = UDim2.fromOffset(118, 46)
    b.BackgroundColor3 = Color3.fromRGB(15, 17, 22)
    b.BackgroundTransparency = 0.06
    b.BorderSizePixel = 0
    b.AutoButtonColor = false
    b.Font = Enum.Font.GothamBold
    b.TextSize = 15
    b.TextColor3 = Color3.fromRGB(80, 255, 160)
    b.Text = "SPD " .. tostring(target)
    b.Parent = gui

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 10)
    corner.Parent = b

    local lbl = Instance.new("TextLabel")
    lbl.Name = "Live"
    lbl.BackgroundTransparency = 1
    lbl.Position = UDim2.new(0, 0, 1, -16)
    lbl.Size = UDim2.new(1, 0, 0, 14)
    lbl.Font = Enum.Font.Gotham
    lbl.TextSize = 10
    lbl.TextColor3 = Color3.fromRGB(140, 148, 160)
    lbl.Text = "live --   WS"
    lbl.Parent = b

    btn = b
    liveLbl = lbl
    paint()

    local dragging, moved = false, false
    local dragStart, startPos

    b.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            moved = false
            dragStart = input.Position
            startPos = b.Position
        elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
            setTarget(16)
        end
    end)

    UIS.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
        and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local delta = input.Position - dragStart
        if math.abs(delta.X) + math.abs(delta.Y) > 4 then moved = true end
        b.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end)

    UIS.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)

    b.Activated:Connect(function()
        if not moved then cycle() end
        moved = false
    end)
end)

task.spawn(function()
    while true do
        task.wait(0.2)
        paint()
    end
end)

UIS.InputBegan:Connect(function(input)
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    if input.KeyCode == Enum.KeyCode.RightShift or input.KeyCode == Enum.KeyCode.F2 then
        cycle()
    end
end)

LP.Chatted:Connect(function(msg)
    local low = msg:lower()
    if low:match("^[;!]speed%s+off") then
        setTarget(16)
        return
    end
    local m = low:match("^[;!]speed%s+mode%s+(%a+)")
    if m then
        if m == "vel" or m == "velocity" then
            mode = "vel"
        else
            mode = "ws"
        end
        paint()
        print("[speed] mode " .. mode)
        return
    end
    local n = tonumber(low:match("^[;!]speed%s+(%d+)"))
    if n then
        setTarget(n)
    end
end)

print("[speed] v4 loaded | target " .. tostring(target) .. " | right-click resets, ;speed mode vel for velocity")
