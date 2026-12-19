-- Asylum Life flinger v1
-- Passive at load. F3 or click FLING to toggle.
-- Flings unanchored Humanoid characters within radius that this client can simulate.
-- No metatable hooks, no Instance.new hooks, no service edits, no game-state writes while off.

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local LP = Players.LocalPlayer

local MODES = { "npc", "players", "all" }
local mode = "npc"
local enabled = false
local radius = 18
local power = 450
local pulse = 0.12
local acc = 0
local flungNow = 0

local toggleBtn, modeBtn, statusLbl, radiusBox, powerBox, panel
local npcs = {}

local function addNpc(h)
    local m = h.Parent
    if m and m:IsA("Model") then npcs[m] = true end
end

pcall(function()
    for _, d in ipairs(workspace:GetDescendants()) do
        if d:IsA("Humanoid") then addNpc(d) end
    end
end)
workspace.DescendantAdded:Connect(function(d)
    if d:IsA("Humanoid") then addNpc(d) end
end)
workspace.DescendantRemoving:Connect(function(d)
    if d:IsA("Model") then npcs[d] = nil end
end)

local function getOrigin()
    local char = LP.Character
    local root = char and (char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Head"))
    return root and root.Position
end

local function flingPart(root, origin)
    local pos = root.Position
    local dir = pos - origin
    dir = Vector3.new(dir.X, 0, dir.Z)
    if dir.Magnitude < 0.05 then
        dir = Vector3.new(math.random(-100, 100) / 100, 0, math.random(-100, 100) / 100)
    end
    dir = dir.Unit
    local v = dir * power + Vector3.new(0, power, 0)

    pcall(function()
        if root.CanSetNetworkOwnership and root:CanSetNetworkOwnership() then
            root:SetNetworkOwner(LP)
        end
    end)
    pcall(function() root.AssemblyLinearVelocity = v end)
    pcall(function() root.Velocity = v end)
end

local function pulseNow()
    local origin = getOrigin()
    if not origin then return 0 end
    local count = 0
    local seen = {}

    if mode == "npc" or mode == "all" then
        for model in pairs(npcs) do
            if model.Parent then
                if model ~= LP.Character and Players:GetPlayerFromCharacter(model) == nil and not seen[model] then
                    seen[model] = true
                    local hum = model:FindFirstChildOfClass("Humanoid")
                    local root = model:FindFirstChild("HumanoidRootPart")
                    if hum and root and hum.Health > 0 then
                        if (root.Position - origin).Magnitude <= radius then
                            flingPart(root, origin)
                            count += 1
                        end
                    end
                end
            end
        end
    end

    if mode == "players" or mode == "all" then
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LP then
                local char = plr.Character
                if char and not seen[char] then
                    seen[char] = true
                    local hum = char:FindFirstChildOfClass("Humanoid")
                    local root = char:FindFirstChild("HumanoidRootPart")
                    if hum and root and hum.Health > 0 and (root.Position - origin).Magnitude <= radius then
                        flingPart(root, origin)
                        count += 1
                    end
                end
            end
        end
    end

    return count
end

RunService.Heartbeat:Connect(function(dt)
    if not enabled then
        acc = 0
        return
    end
    acc += dt
    if acc < pulse then return end
    acc = 0
    local ok, n = pcall(pulseNow)
    if ok then flungNow = n end
end)

local function paint()
    if toggleBtn then
        toggleBtn.Text = enabled and "FLING ON" or "FLING OFF"
        if enabled then
            toggleBtn.TextColor3 = Color3.fromRGB(255, 92, 122)
        else
            toggleBtn.TextColor3 = Color3.fromRGB(190, 195, 205)
        end
    end
    if modeBtn then
        modeBtn.Text = "MODE " .. string.upper(mode)
    end
    if statusLbl then
        local head = enabled and ("flung " .. tostring(flungNow)) or "idle"
        statusLbl.Text = head .. "   r" .. tostring(radius) .. "  p" .. tostring(power)
    end
    if radiusBox then
        radiusBox.PlaceholderText = "radius " .. tostring(radius)
    end
    if powerBox then
        powerBox.PlaceholderText = "power " .. tostring(power)
    end
end

local function setEnabled(v)
    enabled = v and true or false
    acc = 0
    if enabled then
        local ok, n = pcall(pulseNow)
        if ok then flungNow = n end
        print("[flinger] on | mode " .. mode .. " | radius " .. radius .. " | power " .. power)
    else
        print("[flinger] off")
    end
    paint()
end

local function cycleMode()
    local idx = 1
    for i, v in ipairs(MODES) do
        if v == mode then idx = i break end
    end
    idx = (idx % #MODES) + 1
    mode = MODES[idx]
    paint()
    print("[flinger] mode " .. mode)
end

local function setRadius(n)
    radius = math.clamp(math.floor(n + 0.5), 1, 200)
    paint()
    print("[flinger] radius " .. radius)
end

local function setPower(n)
    power = math.clamp(math.floor(n + 0.5), 50, 5000)
    paint()
    print("[flinger] power " .. power)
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

local function dropOldGui()
    local roots = {}
    local h = guiParent()
    if h then roots[#roots + 1] = h end
    local ok, cg = pcall(function() return game:GetService("CoreGui") end)
    if ok and cg then roots[#roots + 1] = cg end
    local pg = LP:FindFirstChild("PlayerGui")
    if pg then roots[#roots + 1] = pg end
    for i = 1, #roots do
        local kids = roots[i]:GetChildren()
        for j = 1, #kids do
            local c = kids[j]
            if c:IsA("ScreenGui") and c.Name == "Info" and c:FindFirstChild("FlingPanel") then
                pcall(function() c:Destroy() end)
            end
        end
    end
end

pcall(function()
    dropOldGui()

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
    p.Name = "FlingPanel"
    p.AnchorPoint = Vector2.new(0, 0.5)
    p.Position = UDim2.new(0, 14, 0.5, 140)
    p.Size = UDim2.fromOffset(156, 144)
    p.BackgroundColor3 = Color3.fromRGB(15, 17, 22)
    p.BackgroundTransparency = 0.06
    p.BorderSizePixel = 0
    p.Active = true
    p.Parent = gui
    corner(p, 10)
    panel = p

    local tb = Instance.new("TextButton")
    tb.Name = "Fling"
    tb.Active = true
    tb.Selectable = false
    tb.AutoButtonColor = false
    tb.Position = UDim2.fromOffset(6, 6)
    tb.Size = UDim2.new(1, -12, 0, 38)
    tb.BackgroundColor3 = Color3.fromRGB(26, 29, 36)
    tb.BorderSizePixel = 0
    tb.Font = Enum.Font.GothamBold
    tb.TextSize = 15
    tb.TextColor3 = Color3.fromRGB(190, 195, 205)
    tb.Text = "FLING OFF"
    tb.Parent = p
    corner(tb, 7)
    toggleBtn = tb

    local mb = Instance.new("TextButton")
    mb.Name = "Mode"
    mb.Active = true
    mb.Selectable = false
    mb.AutoButtonColor = false
    mb.Position = UDim2.fromOffset(6, 48)
    mb.Size = UDim2.new(1, -12, 0, 24)
    mb.BackgroundColor3 = Color3.fromRGB(26, 29, 36)
    mb.BorderSizePixel = 0
    mb.Font = Enum.Font.GothamBold
    mb.TextSize = 11
    mb.TextColor3 = Color3.fromRGB(80, 255, 160)
    mb.Text = "MODE NPC"
    mb.Parent = p
    corner(mb, 6)
    modeBtn = mb

    local rb = Instance.new("TextBox")
    rb.Name = "Radius"
    rb.Active = true
    rb.ClearTextOnFocus = true
    rb.Position = UDim2.fromOffset(6, 76)
    rb.Size = UDim2.new(1, -12, 0, 22)
    rb.BackgroundColor3 = Color3.fromRGB(26, 29, 36)
    rb.BorderSizePixel = 0
    rb.Font = Enum.Font.Gotham
    rb.TextSize = 11
    rb.TextColor3 = Color3.fromRGB(230, 235, 245)
    rb.PlaceholderText = "radius " .. tostring(radius)
    rb.PlaceholderColor3 = Color3.fromRGB(110, 118, 130)
    rb.Text = ""
    rb.Parent = p
    corner(rb, 5)
    radiusBox = rb

    local pb = Instance.new("TextBox")
    pb.Name = "Power"
    pb.Active = true
    pb.ClearTextOnFocus = true
    pb.Position = UDim2.fromOffset(6, 100)
    pb.Size = UDim2.new(1, -12, 0, 22)
    pb.BackgroundColor3 = Color3.fromRGB(26, 29, 36)
    pb.BorderSizePixel = 0
    pb.Font = Enum.Font.Gotham
    pb.TextSize = 11
    pb.TextColor3 = Color3.fromRGB(230, 235, 245)
    pb.PlaceholderText = "power " .. tostring(power)
    pb.PlaceholderColor3 = Color3.fromRGB(110, 118, 130)
    pb.Text = ""
    pb.Parent = p
    corner(pb, 5)
    powerBox = pb

    local sl = Instance.new("TextLabel")
    sl.Name = "Status"
    sl.BackgroundTransparency = 1
    sl.Position = UDim2.new(0, 0, 1, 2)
    sl.Size = UDim2.new(1, 0, 0, 12)
    sl.Font = Enum.Font.Gotham
    sl.TextSize = 9
    sl.TextColor3 = Color3.fromRGB(140, 148, 160)
    sl.Text = "idle"
    sl.Parent = p
    statusLbl = sl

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

    tb.InputBegan:Connect(dragBegin)
    tb.InputEnded:Connect(dragEnd)
    mb.InputBegan:Connect(dragBegin)
    mb.InputEnded:Connect(dragEnd)

    UIS.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
        and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local delta = input.Position - dragStart
        if math.abs(delta.X) + math.abs(delta.Y) > 4 then moved = true end
        p.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end)

    tb.Activated:Connect(function()
        if not moved then setEnabled(not enabled) end
        moved = false
    end)

    mb.Activated:Connect(function()
        if not moved then cycleMode() end
        moved = false
    end)

    rb.FocusLost:Connect(function()
        local n = tonumber((rb.Text or ""):match("%-?%d+%.?%d*") or "")
        if n then setRadius(n) end
        rb.Text = ""
    end)

    pb.FocusLost:Connect(function()
        local n = tonumber((pb.Text or ""):match("%-?%d+%.?%d*") or "")
        if n then setPower(n) end
        pb.Text = ""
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
    if radiusBox and radiusBox:IsFocused() then return end
    if powerBox and powerBox:IsFocused() then return end
    if input.KeyCode == Enum.KeyCode.F3 then
        setEnabled(not enabled)
    end
end)

LP.Chatted:Connect(function(msg)
    local low = msg:lower()
    local cmd, arg = low:match("^[;!]fling%s*(%a*)%s*(.-)%s*$")
    if not cmd and arg == nil then return end
    if cmd == "on" then
        setEnabled(true)
    elseif cmd == "off" then
        setEnabled(false)
    elseif cmd == "mode" then
        if arg == "npc" or arg == "players" or arg == "all" then
            mode = arg
            paint()
            print("[flinger] mode " .. mode)
        end
    else
        local rn = tonumber(low:match("^[;!]fling%s+radius%s+(%d+)"))
        if rn then setRadius(rn) return end
        local pn = tonumber(low:match("^[;!]fling%s+power%s+(%d+)"))
        if pn then setPower(pn) return end
    end
end)

print("[flinger] v1 loaded | passive | F3 toggles | mode " .. mode .. " | r" .. radius .. " p" .. power)
