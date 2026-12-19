-- Asylum Life speed toggle, v2
-- Active on load at 32. RightShift / F2 cycles 16 -> 24 -> 32 -> 48 -> 16.
-- Chat: ;speed 40  or  ;speed off
-- Keeps reapplying only when the game resets WalkSpeed.
-- No GUI, no hooks, no Instance.new, no service edits.

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local LP = Players.LocalPlayer

local LEVELS = { 16, 24, 32, 48 }
local target = 32
local hum = nil
local conn = nil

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

print("[speed] active 32 | RightShift/F2 cycle | ;speed N")

local function cycle()
    local nextTarget = nil
    for i, v in ipairs(LEVELS) do
        if v > target then
            nextTarget = v
            break
        end
    end
    target = nextTarget or LEVELS[1]
    if hum and hum.Parent then
        hum.WalkSpeed = target
    end
    print("[speed] " .. tostring(target))
end

UIS.InputBegan:Connect(function(input)
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    if input.KeyCode == Enum.KeyCode.RightShift or input.KeyCode == Enum.KeyCode.F2 then
        cycle()
    end
end)

LP.Chatted:Connect(function(msg)
    local low = msg:lower()
    if low:match("^[;!]speed%s+off") then
        target = 16
        if hum and hum.Parent then hum.WalkSpeed = target end
        print("[speed] 16")
        return
    end
    local n = tonumber(low:match("^[;!]speed%s+(%d+)"))
    if n then
        target = math.clamp(n, 16, 64)
        if hum and hum.Parent then hum.WalkSpeed = target end
        print("[speed] " .. tostring(target))
    end
end)
