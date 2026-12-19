-- Asylum Life speed control v5
-- Active at 32 on load. Enforces WalkSpeed on three channels, auto-falls back
-- to velocity mode if the game keeps resetting WalkSpeed.
-- Panel: click the number to cycle 16/24/32/48/64. Type any number in the box,
-- press Enter. Right click the number: 16. Drag the panel to move it.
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
local numBtn, numLbl, liveLbl, box, panel
local fails = 0
local autoSwitched = false

local ACCENT = Color3.fromRGB(80, 255, 160)
local DIM = Color3.fromRGB(190, 195, 205)

local function wipe()
    for i = 1, #conns do
        pcall(function() conns[i]:Disconnect() end)
    end
    conns = {}
end

local function paint()
    if numLbl then
        numLbl.Text = "SPD " .. tostring(target)
        numLbl.TextColor3 = (target > 16) and ACCENT or DIM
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
    target = math.clamp(math.floor(n + 0.5), 1, 500)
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

local function corner(inst, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r)
    c.Parent = inst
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

    local p = Instance.new("Frame")
    p.Name = "SpeedPanel"
    p.AnchorPoint = Vector2.new(0, 0.5)
    p.Position = UDim2.new(0, 14, 0.5, 0)
    p.Size = UDim2.fromOffset(132, 92)
    p.BackgroundColor3 = Color3.fromRGB(15, 17, 22)
    p.BackgroundTransparency = 0.06
    p.BorderSizePixel = 0
    p.Active = true
    p.Parent = gui
    corner(p, 10)
    panel = p

    local nb = Instance.new("TextButton")
    nb.Name = "Speed"
    nb.Active = true
    nb.Selectable = false
    nb.AutoButtonColor = false
    nb.BackgroundTransparency = 1
    nb.Size = UDim2.new(1, 0, 0, 56)
    nb.Text = ""
    nb.Parent = p
    numBtn = nb

    local nl = Instance.new("TextLabel")
    nl.BackgroundTransparency = 1
    nl.Position = UDim2.new(0, 0, 0, 6)
    nl.Size = UDim2.new(1, 0, 0, 30)
    nl.Font = Enum.Font.GothamBold
    nl.TextSize = 18
    nl.TextColor3 = ACCENT
    nl.Text = "SPD " .. tostring(target)
    nl.Parent = nb
    numLbl = nl

    local ll = Instance.new("TextLabel")
    ll.BackgroundTransparency = 1
    ll.Position = UDim2.new(0, 0, 0, 36)
    ll.Size = UDim2.new(1, 0, 0, 14)
    ll.Font = Enum.Font.Gotham
    ll.TextSize = 10
    ll.TextColor3 = Color3.fromRGB(140, 148, 160)
    ll.Text = "live --   WS"
    ll.Parent = nb
    liveLbl = ll

    local tb = Instance.new("TextBox")
    tb.Name = "Custom"
    tb.Active = true
    tb.ClearTextOnFocus = true
    tb.Position = UDim2.new(0, 6, 1, -32)
    tb.Size = UDim2.new(1, -12, 0, 26)
    tb.BackgroundColor3 = Color3.fromRGB(26, 29, 36)
    tb.BackgroundTransparency = 0
    tb.BorderSizePixel = 0
    tb.Font = Enum.Font.Gotham
    tb.TextSize = 12
    tb.TextColor3 = Color3.fromRGB(230, 235, 245)
    tb.PlaceholderText = "type number"
    tb.PlaceholderColor3 = Color3.fromRGB(110, 118, 130)
    tb.Text = ""
    tb.Parent = p
    corner(tb, 6)
    box = tb

    paint()

    local dragging, moved = false, false
    local dragStart, startPos

    local function dragBegin(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            moved = false
            dragStart = input.Position
            startPos = p.Position
        end
    end

    local function dragEnd(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end

    p.InputBegan:Connect(dragBegin)
    nb.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton2 then
            setTarget(16)
            return
        end
        dragBegin(input)
    end)
    p.InputEnded:Connect(dragEnd)
    nb.InputEnded:Connect(dragEnd)

    UIS.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
        and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local delta = input.Position - dragStart
        if math.abs(delta.X) + math.abs(delta.Y) > 4 then moved = true end
        p.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end)

    nb.Activated:Connect(function()
        if not moved then cycle() end
        moved = false
    end)

    local function commit()
        local n = tonumber((tb.Text or ""):match("-?%d+%.?%d*") or "")
        if n then
            setTarget(n)
        end
        tb.Text = ""
    end

    tb.FocusLost:Connect(function(enterPressed)
        commit()
    end)

    tb.FocusLost:Connect(function()
        paint()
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

print("[speed] v5 loaded | target " .. tostring(target) .. " | type any number in the box")
