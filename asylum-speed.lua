-- Asylum Life speed toggle, v3
-- Active at 32. Click the pill to cycle. Right-click pill = 16.
-- RightShift / F2 also cycles. Chat: ;speed 40  or  ;speed off
-- Small draggable GUI in gethui. No hooks, no service edits.

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local LP = Players.LocalPlayer

local LEVELS = { 16, 24, 32, 48 }
local target = 32
local hum = nil
local conn = nil
local btn = nil

local function paint()
    if not btn then return end
    btn.Text = "SPD " .. tostring(target)
    if target > 16 then
        btn.TextColor3 = Color3.fromRGB(80, 255, 160)
    else
        btn.TextColor3 = Color3.fromRGB(190, 195, 205)
    end
end

local function setTarget(n)
    target = math.clamp(math.floor(n + 0.5), 16, 64)
    if hum and hum.Parent then
        hum.WalkSpeed = target
    end
    paint()
    print("[speed] " .. tostring(target))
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

local function attach(char)
    if conn then
        pcall(function() conn:Disconnect() end)
        conn = nil
    end

    local h = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 15)
    if not h then return end
    hum = h

    local step = RunService.PreSimulation or RunService.Stepped or RunService.RenderStepped
    conn = step:Connect(function()
        if hum and hum.Parent and hum.Health > 0 then
            if hum.WalkSpeed ~= target then
                hum.WalkSpeed = target
            end
        end
    end)
end

LP.CharacterAdded:Connect(function(char)
    task.spawn(attach, char)
end)

if LP.Character then
    task.spawn(attach, LP.Character)
end

local function guiParent()
    if type(gethui) == "function" then
        local ok, h = pcall(gethui)
        if ok and h then return h end
    end
    local ok, cg = pcall(function() return game:GetService("CoreGui") end)
    if ok and cg then return cg end
    return LP:WaitForChild("PlayerGui")
end

pcall(function()
    local gui = Instance.new("ScreenGui")
    gui.Name = "Info"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 999
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

    local parent = guiParent()
    local ok = pcall(function() gui.Parent = parent end)
    if not ok and parent ~= LP:FindFirstChild("PlayerGui") then
        gui.Parent = LP:WaitForChild("PlayerGui")
    end

    local b = Instance.new("TextButton")
    b.Name = "Speed"
    b.AnchorPoint = Vector2.new(1, 0.5)
    b.Position = UDim2.new(1, -14, 0.5, 0)
    b.Size = UDim2.fromOffset(86, 32)
    b.BackgroundColor3 = Color3.fromRGB(15, 17, 22)
    b.BackgroundTransparency = 0.08
    b.BorderSizePixel = 0
    b.AutoButtonColor = false
    b.Font = Enum.Font.GothamBold
    b.TextSize = 11
    b.TextColor3 = Color3.fromRGB(80, 255, 160)
    b.Text = "SPD " .. tostring(target)
    b.Parent = gui

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 8)
    corner.Parent = b

    btn = b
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
    local n = tonumber(low:match("^[;!]speed%s+(%d+)"))
    if n then
        setTarget(n)
    end
end)

print("[speed] active 32 | click pill | RightShift/F2 | ;speed N")
