-- Asylum Life speed toggle
-- RightShift cycles 16 -> 24 -> 32 -> 48 -> 16
-- No GUI, no hooks, no Instance.new, no service edits.

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local LP = Players.LocalPlayer

local LEVELS = { 16, 24, 32, 48 }
local index = 1
local hum = nil
local active = false

local function setHumanoid(h)
    hum = h
    if active and hum and hum.Parent then
        hum.WalkSpeed = LEVELS[index]
    end
end

local function watch(char)
    local h = char:WaitForChild("Humanoid", 10)
    if h then setHumanoid(h) end
end

if LP.Character then
    task.spawn(watch, LP.Character)
end
LP.CharacterAdded:Connect(watch)

UIS.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.KeyCode ~= Enum.KeyCode.RightShift then return end

    active = true
    index = (index % #LEVELS) + 1
    if hum and hum.Parent then
        hum.WalkSpeed = LEVELS[index]
    end
    print("[speed] " .. tostring(LEVELS[index]))
end)
