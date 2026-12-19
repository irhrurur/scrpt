-- Asylum Life flinger v2
-- Passive at load. No hooks, no chat commands, no game-state writes while off.
-- F3 toggles, F4 hides/shows the panel. STEALTH is default; TURBO is opt-in.
-- Targets unanchored live Humanoids in range. Ownership is only touched once armed.

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local LP = Players.LocalPlayer

-- Hot-reload guard: stop a previous copy before installing this one.
local shared = _G
if type(getgenv) == "function" then
    local ok, g = pcall(getgenv)
    if ok and type(g) == "table" then shared = g end
end
if type(shared.__asylumFlingerStop) == "function" then
    pcall(shared.__asylumFlingerStop)
end
local live = true
local conns = {}
local function track(conn)
    conns[#conns + 1] = conn
    return conn
end
local function stop()
    if not live then return end
    live = false
    for i = 1, #conns do
        pcall(function() conns[i]:Disconnect() end)
    end
end
shared.__asylumFlingerStop = stop

local MODES = { "npc", "players", "all" }
local PROFILES = {
    stealth = {
        label = "STEALTH",
        gapMin = 0.19,
        gapMax = 0.31,
        firstMin = 0.24,
        firstMax = 0.40,
        perPulse = 4,
        cooldown = 0.85,
        powerScale = 0.92,
        powerJitter = 0.10,
        angleJitter = 0.24,
        lift = 0.90,
        spin = 7,
        ownRetry = 3.0,
    },
    turbo = {
        label = "TURBO",
        gapMin = 0.065,
        gapMax = 0.095,
        firstMin = 0.06,
        firstMax = 0.10,
        perPulse = 24,
        cooldown = 0.18,
        powerScale = 1.0,
        powerJitter = 0.05,
        angleJitter = 0.12,
        lift = 0.95,
        spin = 20,
        ownRetry = 1.0,
    },
}

local modeIndex = 1
local profileName = "stealth"
local enabled = false
local radius = 20
local power = 450
local nextPulse = 0
local lastCount = 0

local tracked = {}
local lastHit = {}
local ownerAt = {}
local owned = {}
local tracking = false

local screen, panel
local toggleBtn, modeBtn, profileBtn, statusLbl, radiusBox, powerBox

local function addModel(model)
    if model and model:IsA("Model") then tracked[model] = true end
end

local function addHumanoid(h)
    local m = h.Parent
    if m and m:IsA("Model") then tracked[m] = true end
end

local function forgetModel(model)
    if model == nil then return end
    tracked[model] = nil
    lastHit[model] = nil
    ownerAt[model] = nil
    owned[model] = nil
end

-- No workspace scan and no workspace connections until first arm.
local function ensureTracker()
    if tracking then return end
    tracking = true
    pcall(function()
        for _, d in ipairs(workspace:GetDescendants()) do
            if d:IsA("Humanoid") then addHumanoid(d) end
        end
    end)
    track(workspace.DescendantAdded:Connect(function(d)
        if d:IsA("Humanoid") then
            addHumanoid(d)
        elseif d:IsA("Model") and d:FindFirstChildOfClass("Humanoid") then
            addModel(d)
        end
    end))
    track(workspace.DescendantRemoving:Connect(function(d)
        if d:IsA("Model") then
            forgetModel(d)
        elseif d:IsA("Humanoid") then
            forgetModel(d.Parent)
        end
    end))
end

local function getOrigin()
    local char = LP.Character
    if not char then return nil end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum and (hum.Health <= 0 or hum.PlatformStand) then return nil end
    local root = char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Head")
    return root and root.Position or nil
end

local function ensureOwnership(model, root, now, prof)
    if owned[model] then return end
    local t = ownerAt[model]
    if t and now - t < prof.ownRetry then return end
    ownerAt[model] = now
    local ok, can = pcall(function()
        return root:CanSetNetworkOwnership()
    end)
    if ok and can then
        local claimed = pcall(function()
            root:SetNetworkOwner(LP)
        end)
        if claimed then owned[model] = true end
    end
end

local function flingRoot(root, origin, prof)
    local pos = root.Position
    local dx = pos.X - origin.X
    local dz = pos.Z - origin.Z
    local planar = math.sqrt(dx * dx + dz * dz)
    if planar < 0.05 then
        local a = math.random() * math.pi * 2
        dx, dz, planar = math.cos(a), math.sin(a), 1
    end
    dx /= planar
    dz /= planar

    local turn = (math.random() - 0.5) * 2 * prof.angleJitter
    local c, s = math.cos(turn), math.sin(turn)
    local ux = dx * c - dz * s
    local uz = dx * s + dz * c

    local p = power * prof.powerScale * (1 + (math.random() - 0.5) * 2 * prof.powerJitter)
    local v = Vector3.new(ux * p, p * prof.lift, uz * p)
    local spin = prof.spin
    local av = Vector3.new(
        (math.random() - 0.5) * spin,
        (math.random() - 0.5) * spin,
        (math.random() - 0.5) * spin
    )

    local ok = pcall(function()
        root.AssemblyLinearVelocity = v
    end)
    if ok then
        pcall(function()
            root.AssemblyAngularVelocity = av
        end)
    end
    return ok
end

local function collectCandidates(origin, prof, now, playerChars, radiusSq)
    local list = {}

    local function consider(model)
        if model == nil or model == LP.Character then return end
        local last = lastHit[model]
        if last and now - last < prof.cooldown then return end
        local hum = model:FindFirstChildOfClass("Humanoid")
        if not hum or hum.Health <= 0 then return end
        local root = model:FindFirstChild("HumanoidRootPart")
        if not root or root.Anchored then return end
        local delta = root.Position - origin
        local d2 = delta.X * delta.X + delta.Y * delta.Y + delta.Z * delta.Z
        if d2 > radiusSq then return end
        list[#list + 1] = { model = model, root = root, d2 = d2 }
    end

    local mode = MODES[modeIndex]
    if mode == "npc" or mode == "all" then
        for model in pairs(tracked) do
            if model.Parent and not playerChars[model] then
                consider(model)
            end
        end
    end
    if mode == "players" or mode == "all" then
        for char in pairs(playerChars) do
            consider(char)
        end
    end

    table.sort(list, function(a, b)
        return a.d2 < b.d2
    end)
    return list
end

local function pulseNow()
    local origin = getOrigin()
    if not origin then return 0 end
    local prof = PROFILES[profileName]
    if not prof then return 0 end

    local now = os.clock()
    local playerChars = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LP then
            local char = plr.Character
            if char then playerChars[char] = true end
        end
    end

    local list = collectCandidates(origin, prof, now, playerChars, radius * radius)
    local limit = math.min(#list, prof.perPulse)
    local count = 0
    for i = 1, limit do
        local entry = list[i]
        local model = entry.model
        local root = entry.root
        lastHit[model] = now
        ensureOwnership(model, root, now, prof)
        if flingRoot(root, origin, prof) then
            count += 1
        end
    end
    return count
end

local function scheduleArm(prof)
    nextPulse = os.clock() + prof.firstMin + math.random() * (prof.firstMax - prof.firstMin)
end

local function setText(inst, value)
    if inst and inst.Text ~= value then inst.Text = value end
end

local function paint()
    local prof = PROFILES[profileName]
    if not prof then return end
    if toggleBtn then
        setText(toggleBtn, enabled and "FLING ON" or "FLING OFF")
        local col = enabled and Color3.fromRGB(255, 92, 122) or Color3.fromRGB(190, 195, 205)
        if toggleBtn.TextColor3 ~= col then toggleBtn.TextColor3 = col end
    end
    if modeBtn then
        setText(modeBtn, "MODE " .. string.upper(MODES[modeIndex]))
    end
    if profileBtn then
        setText(profileBtn, prof.label)
        local col = profileName == "stealth"
            and Color3.fromRGB(110, 200, 255)
            or Color3.fromRGB(255, 184, 90)
        if profileBtn.TextColor3 ~= col then profileBtn.TextColor3 = col end
    end
    if statusLbl then
        local head
        if enabled then
            head = "armed " .. tostring(lastCount)
        elseif lastCount < 0 then
            head = "downed"
        else
            head = "standby"
        end
        setText(statusLbl, head .. "  r" .. radius .. "  p" .. power)
    end
end

local function setEnabled(v)
    local want = v and true or false
    if want == enabled then
        paint()
        return
    end
    if want then
        if not getOrigin() then
            enabled = false
            lastCount = -1
            paint()
            return
        end
        ensureTracker()
        enabled = true
        lastCount = 0
        scheduleArm(PROFILES[profileName])
    else
        enabled = false
        lastCount = 0
    end
    paint()
end

local function cycleMode()
    modeIndex = (modeIndex % #MODES) + 1
    paint()
end

local function cycleProfile()
    profileName = profileName == "stealth" and "turbo" or "stealth"
    if enabled then scheduleArm(PROFILES[profileName]) end
    paint()
end

local function setRadius(n)
    radius = math.clamp(math.floor(n + 0.5), 1, 200)
    if radiusBox then radiusBox.PlaceholderText = "r " .. radius end
    paint()
end

local function setPower(n)
    power = math.clamp(math.floor(n + 0.5), 50, 5000)
    if powerBox then powerBox.PlaceholderText = "p " .. power end
    paint()
end

track(RunService.Heartbeat:Connect(function()
    if not live or not enabled then return end
    local now = os.clock()
    if now < nextPulse then return end
    local prof = PROFILES[profileName]
    if not prof then return end
    local ok, n = pcall(pulseNow)
    lastCount = ok and n or 0
    nextPulse = os.clock() + prof.gapMin + math.random() * (prof.gapMax - prof.gapMin)
end))

local function guiParent()
    if type(gethui) == "function" then
        local ok, h = pcall(gethui)
        if ok and h then return h end
    end
    local ok, cg = pcall(function()
        return game:GetService("CoreGui")
    end)
    if ok and cg then return cg end
    return LP:FindFirstChild("PlayerGui")
end

local function corner(inst, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r)
    c.Parent = inst
end

local function dropOldGui()
    local roots = {}
    local seen = {}
    local function addRoot(root)
        if root and not seen[root] then
            seen[root] = true
            roots[#roots + 1] = root
        end
    end
    addRoot(guiParent())
    local ok, cg = pcall(function()
        return game:GetService("CoreGui")
    end)
    if ok then addRoot(cg) end
    addRoot(LP:FindFirstChild("PlayerGui"))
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
    local attached = false
    if parent then
        attached = pcall(function() gui.Parent = parent end)
    end
    if not attached then
        gui.Parent = LP:WaitForChild("PlayerGui")
    end
    screen = gui

    local p = Instance.new("Frame")
    p.Name = "FlingPanel"
    p.AnchorPoint = Vector2.new(0, 0.5)
    p.Position = UDim2.new(0, 14, 0.5, 140)
    p.Size = UDim2.fromOffset(164, 144)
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
    tb.Size = UDim2.new(1, -12, 0, 34)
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
    mb.Position = UDim2.fromOffset(6, 44)
    mb.Size = UDim2.new(1, -12, 0, 22)
    mb.BackgroundColor3 = Color3.fromRGB(26, 29, 36)
    mb.BorderSizePixel = 0
    mb.Font = Enum.Font.GothamBold
    mb.TextSize = 11
    mb.TextColor3 = Color3.fromRGB(80, 255, 160)
    mb.Text = "MODE NPC"
    mb.Parent = p
    corner(mb, 6)
    modeBtn = mb

    local pb = Instance.new("TextButton")
    pb.Name = "Profile"
    pb.Active = true
    pb.Selectable = false
    pb.AutoButtonColor = false
    pb.Position = UDim2.fromOffset(6, 70)
    pb.Size = UDim2.new(1, -12, 0, 22)
    pb.BackgroundColor3 = Color3.fromRGB(26, 29, 36)
    pb.BorderSizePixel = 0
    pb.Font = Enum.Font.GothamBold
    pb.TextSize = 11
    pb.TextColor3 = Color3.fromRGB(110, 200, 255)
    pb.Text = "STEALTH"
    pb.Parent = p
    corner(pb, 6)
    profileBtn = pb

    local rb = Instance.new("TextBox")
    rb.Name = "Radius"
    rb.Active = true
    rb.ClearTextOnFocus = true
    rb.Position = UDim2.fromOffset(6, 96)
    rb.Size = UDim2.fromOffset(71, 22)
    rb.BackgroundColor3 = Color3.fromRGB(26, 29, 36)
    rb.BorderSizePixel = 0
    rb.Font = Enum.Font.Gotham
    rb.TextSize = 11
    rb.TextColor3 = Color3.fromRGB(230, 235, 245)
    rb.PlaceholderText = "r " .. radius
    rb.PlaceholderColor3 = Color3.fromRGB(110, 118, 130)
    rb.Text = ""
    rb.Parent = p
    corner(rb, 5)
    radiusBox = rb

    local wb = Instance.new("TextBox")
    wb.Name = "Power"
    wb.Active = true
    wb.ClearTextOnFocus = true
    wb.Position = UDim2.fromOffset(85, 96)
    wb.Size = UDim2.fromOffset(71, 22)
    wb.BackgroundColor3 = Color3.fromRGB(26, 29, 36)
    wb.BorderSizePixel = 0
    wb.Font = Enum.Font.Gotham
    wb.TextSize = 11
    wb.TextColor3 = Color3.fromRGB(230, 235, 245)
    wb.PlaceholderText = "p " .. power
    wb.PlaceholderColor3 = Color3.fromRGB(110, 118, 130)
    wb.Text = ""
    wb.Parent = p
    corner(wb, 5)
    powerBox = wb

    local sl = Instance.new("TextLabel")
    sl.Name = "Status"
    sl.BackgroundTransparency = 1
    sl.Position = UDim2.new(0, 8, 1, -20)
    sl.Size = UDim2.new(1, -16, 0, 12)
    sl.Font = Enum.Font.Gotham
    sl.TextSize = 9
    sl.TextColor3 = Color3.fromRGB(140, 148, 160)
    sl.Text = "standby"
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

    local function bindDrag(btn)
        btn.InputBegan:Connect(dragBegin)
        btn.InputEnded:Connect(dragEnd)
    end

    bindDrag(tb)
    bindDrag(mb)
    bindDrag(pb)

    track(UIS.InputChanged:Connect(function(input)
        if not live or not dragging then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
        and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local delta = input.Position - dragStart
        if math.abs(delta.X) + math.abs(delta.Y) > 4 then moved = true end
        p.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y
        )
    end))

    tb.Activated:Connect(function()
        if not moved then setEnabled(not enabled) end
        moved = false
    end)

    mb.Activated:Connect(function()
        if not moved then cycleMode() end
        moved = false
    end)

    pb.Activated:Connect(function()
        if not moved then cycleProfile() end
        moved = false
    end)

    rb.FocusLost:Connect(function()
        local n = tonumber((rb.Text or ""):match("%-?%d+%.?%d*") or "")
        if n then setRadius(n) end
        rb.Text = ""
    end)

    wb.FocusLost:Connect(function()
        local n = tonumber((wb.Text or ""):match("%-?%d+%.?%d*") or "")
        if n then setPower(n) end
        wb.Text = ""
    end)
end)

task.spawn(function()
    while live do
        task.wait(0.2)
        if live and screen and screen.Enabled then paint() end
    end
end)

track(UIS.InputBegan:Connect(function(input, processed)
    if not live or processed then return end
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    if radiusBox and radiusBox:IsFocused() then return end
    if powerBox and powerBox:IsFocused() then return end
    local key = input.KeyCode
    if key == Enum.KeyCode.F3 then
        setEnabled(not enabled)
    elseif key == Enum.KeyCode.F4 and screen then
        screen.Enabled = not screen.Enabled
        if screen.Enabled then paint() end
    end
end))

print("[flinger] v2 | passive | stealth | F3 arm | F4 panel")
