-- Asylum Life flinger v5
-- Passive at load. No hooks, no chat commands, no game-state writes while off.
-- F3 toggles, F4 hides/shows the panel, F5 flings you, F6 toggles the item gate.
-- Asylum Life only: NPCs are anchored with infinite mass, so the real targets are
-- players. Fling uses a PhysicsRepRootRef weld pulse on our own root, holds the
-- pulse until the target actually carries launch velocity, then restores our
-- root and retries with escalating power if the target did not move.
-- LEGIT GATE: while the gate is on, a held melee item (Glass Knife, knife, shiv,
-- blade, cleaver, etc.) is required for player flings and self flings.

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local LP = Players.LocalPlayer

local ASYLUM_PLACE = 132352755769957
local placeOk = game.PlaceId == ASYLUM_PLACE

-- Hot-reload guard: stop a previous copy before installing this one.
local sharedEnv = _G
if type(getgenv) == "function" then
    local ok, g = pcall(getgenv)
    if ok and type(g) == "table" then sharedEnv = g end
end
if type(sharedEnv.__asylumFlingerStop) == "function" then
    pcall(sharedEnv.__asylumFlingerStop)
end

local live = true
local enabled = false
local conns = {}
local screen = nil
local activeRestore = nil

local function track(conn)
    conns[#conns + 1] = conn
    return conn
end

local function stop()
    if not live then return end
    live = false
    enabled = false
    if activeRestore then
        pcall(activeRestore)
        activeRestore = nil
    end
    for i = 1, #conns do
        pcall(function() conns[i]:Disconnect() end)
    end
    if screen then
        pcall(function() screen:Destroy() end)
        screen = nil
    end
    if sharedEnv.__asylumFlingerStop == stop then
        sharedEnv.__asylumFlingerStop = nil
    end
end
sharedEnv.__asylumFlingerStop = stop
sharedEnv.__asylumFlingerDebug = {
    version = 5,
    placeOk = placeOk,
    lastSeen = 0,
    lastCount = 0,
    weldOk = false,
    lastVel = 0,
    lastAttempt = 0,
    selfFlings = 0,
    gateOn = true,
    enabled = false,
}

local MODES = { "players", "self", "all", "npc" }
local PROFILES = {
    stealth = {
        label = "STEALTH",
        gapMin = 0.24,
        gapMax = 0.40,
        firstMin = 0.16,
        firstMax = 0.30,
        perPulse = 2,
        cooldown = 1.10,
        duration = 0.22,
        maxDuration = 0.55,
        powerScale = 1.0,
        powerJitter = 0.08,
        angleJitter = 0.18,
        lift = 1.0,
        spin = 8,
        offset = 0.5,
        retries = 5,
        verifyVel = 110,
        verifyDelta = 70,
    },
    turbo = {
        label = "TURBO",
        gapMin = 0.05,
        gapMax = 0.09,
        firstMin = 0.04,
        firstMax = 0.08,
        perPulse = 14,
        cooldown = 0.22,
        duration = 0.10,
        maxDuration = 0.30,
        powerScale = 1.15,
        powerJitter = 0.06,
        angleJitter = 0.12,
        lift = 1.1,
        spin = 18,
        offset = 0.5,
        retries = 6,
        verifyVel = 110,
        verifyDelta = 70,
    },
}

-- Held melee items that satisfy the legit gate. Name match is case-insensitive.
local GATE_PATTERNS = {
    "glass knife", "knife", "shiv", "blade", "cleaver", "dagger",
    "scalpel", "machete", "katana", "sword", "axe", "hatchet",
    "crowbar", "sledge", "hammer", "wrench", "chainsaw", "glass shard",
}
local gateOn = true

local modeIndex = 1
local profileName = "stealth"
local radius = 20
local power = 600
local nextPulse = 0
local lastCount = 0
local lastSeen = 0
local busy = false

local tracked = {}
local lastHit = {}
local tracking = false

local panel
local toggleBtn, modeBtn, profileBtn, gateBtn, selfBtn, statusLbl, radiusBox, powerBox

local function findGateTool()
    local char = LP.Character
    if not char then return nil end
    for _, c in ipairs(char:GetChildren()) do
        if c:IsA("Tool") then
            local n = string.lower(c.Name)
            for i = 1, #GATE_PATTERNS do
                if string.find(n, GATE_PATTERNS[i], 1, true) then return c end
            end
        end
    end
    return nil
end

local function gateCheck()
    if not gateOn then return true, nil end
    local t = findGateTool()
    return t ~= nil, t
end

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
end

-- No workspace scan and no workspace connections until an NPC-inclusive mode is armed.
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

-- Only dead/missing characters block arming. PlatformStand/ragdoll is common in
-- Asylum Life (knockdowns, beds, restraints) and the root can still be driven.
local function getOrigin()
    local char = LP.Character
    if not char then return nil end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return nil end
    local root = char:FindFirstChild("HumanoidRootPart")
    if not root or root.Anchored then return nil end
    return root.Position
end

local function restoreRoot(myRoot, myHum, savedCF, savedCollide, useWeld)
    if not myRoot or not myRoot.Parent then return end
    -- Detach before moving our root back so the target is not dragged with us.
    if useWeld and InstanceHandle and sethiddenproperty then
        pcall(sethiddenproperty, myRoot, "PhysicsRepRootRef", InstanceHandle.new(myRoot))
    end
    pcall(function()
        myRoot.AssemblyLinearVelocity = Vector3.zero
        myRoot.AssemblyAngularVelocity = Vector3.zero
        myRoot.Velocity = Vector3.zero
        myRoot.RotVelocity = Vector3.zero
        myRoot.CFrame = savedCF
        myRoot.CanCollide = savedCollide
    end)
    if myHum and myHum.Parent and not myHum.PlatformStand then
        local st = myHum:GetState()
        if st == Enum.HumanoidStateType.FallingDown
        or st == Enum.HumanoidStateType.Ragdoll
        or st == Enum.HumanoidStateType.Physics then
            pcall(function() myHum:ChangeState(Enum.HumanoidStateType.GettingUp) end)
        end
    end
end

-- One weld pulse against one target. Own root is attached to the target root
-- (hidden PhysicsRepRootRef), placed on it, driven for a short window, then
-- detached and restored. After release the target root's velocity is checked:
-- if it did not pick up launch speed, the caller retries with more power.
-- No instances are created inside the character.
local function doPulse(entry, prof, attempt)
    local char = LP.Character
    if not char then return false, false, 0, false end
    local myRoot = char:FindFirstChild("HumanoidRootPart")
    local myHum = char:FindFirstChildOfClass("Humanoid")
    local tRoot = entry.root
    if not myRoot or not myHum or myHum.Health <= 0 or myRoot.Anchored then
        return false, false, 0, false
    end
    if not tRoot or not tRoot.Parent or tRoot.Anchored then
        return false, false, 0, false
    end

    local savedCF = myRoot.CFrame
    local savedCollide = myRoot.CanCollide
    local baseVel = 0
    pcall(function() baseVel = tRoot.AssemblyLinearVelocity.Magnitude end)

    local boost = 1 + 0.4 * (attempt - 1)
    local p = power * prof.powerScale * boost * (1 + (math.random() - 0.5) * 2 * prof.powerJitter)
    local vel = Vector3.new(entry.vx * p, p * prof.lift, entry.vz * p)
    local spin = prof.spin * boost
    local ang = Vector3.new(
        (math.random() - 0.5) * spin,
        (math.random() - 0.5) * spin,
        (math.random() - 0.5) * spin
    )

    local useWeld = false
    if InstanceHandle and sethiddenproperty and type(InstanceHandle.new) == "function" then
        local ok, res = pcall(sethiddenproperty, myRoot, "PhysicsRepRootRef", InstanceHandle.new(tRoot))
        useWeld = ok and res == true
    end

    local restored = false
    local function restore()
        if restored then return end
        restored = true
        restoreRoot(myRoot, myHum, savedCF, savedCollide, useWeld)
        if activeRestore == restore then activeRestore = nil end
    end
    activeRestore = restore

    pcall(function() myRoot.CanCollide = true end)

    local minDur = prof.duration * (0.7 + 0.15 * (attempt - 1))
    local maxDur = prof.maxDuration * (1 + 0.25 * (attempt - 1))
    local need = math.max(prof.verifyVel, baseVel + prof.verifyDelta)
    local t0 = os.clock()
    local peak = 0
    local ran = true
    while true do
        if not live or not enabled
        or not myRoot.Parent or not myHum.Parent or myHum.Health <= 0
        or not tRoot.Parent or tRoot.Anchored then
            ran = false
            break
        end
        local pos = tRoot.Position
        pcall(function()
            myRoot.CFrame = CFrame.new(pos + Vector3.new(0, prof.offset, 0)) * CFrame.Angles(-math.pi / 2, 0, 0)
            myRoot.AssemblyLinearVelocity = vel
            myRoot.AssemblyAngularVelocity = ang
            myRoot.Velocity = vel
            myRoot.RotVelocity = ang
        end)
        if useWeld and attempt >= 2 then
            -- Later attempts also drive the target's own assembly. Harmless if the
            -- server ignores it; it helps when the target client owns the parts.
            pcall(function()
                tRoot.AssemblyLinearVelocity = vel * 1.1
                tRoot.AssemblyAngularVelocity = ang
            end)
        end
        if useWeld then
            pcall(sethiddenproperty, myRoot, "PhysicsRepRootRef", InstanceHandle.new(tRoot))
        end
        pcall(function()
            local tv = tRoot.AssemblyLinearVelocity.Magnitude
            if tv > peak then peak = tv end
        end)
        local elapsed = os.clock() - t0
        if elapsed >= maxDur then break end
        if elapsed >= minDur then
            -- Keep the pulse going only while the target still needs drive.
            local cur = 0
            pcall(function() cur = tRoot.AssemblyLinearVelocity.Magnitude end)
            if cur >= need then break end
        end
        RunService.Heartbeat:Wait()
    end
    restore()

    local postVel = 0
    if ran and live and enabled and tRoot.Parent then
        RunService.Heartbeat:Wait()
        pcall(function() postVel = tRoot.AssemblyLinearVelocity.Magnitude end)
    end
    local success = ran and tRoot.Parent ~= nil and postVel >= need
    if postVel > peak then peak = postVel end
    return ran, useWeld, peak, success
end

-- Launch our own root along the camera look direction. No weld and no target:
-- this is the self-fling. Used by MODE SELF and by F5.
local function doSelfFling(prof, attempt, force)
    local char = LP.Character
    if not char then return false, 0, false end
    local root = char:FindFirstChild("HumanoidRootPart")
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not root or not hum or hum.Health <= 0 or root.Anchored then
        return false, 0, false
    end
    local function active()
        return live and (enabled or force)
    end

    local look = Vector3.new(0, 0, -1)
    local cam = workspace.CurrentCamera
    if cam then
        local lv = cam.CFrame.LookVector
        look = Vector3.new(lv.X, 0, lv.Z)
        if look.Magnitude < 0.05 then
            look = Vector3.new(0, 0, -1)
        else
            look = look.Unit
        end
    end

    local boost = 1 + 0.45 * (attempt - 1)
    local p = power * prof.powerScale * boost * (1 + (math.random() - 0.5) * 2 * prof.powerJitter)
    local vel = Vector3.new(look.X * p, p * 1.15, look.Z * p)
    local spin = prof.spin * 2.2 * boost
    local ang = Vector3.new(
        (math.random() - 0.5) * spin,
        (math.random() - 0.5) * spin,
        (math.random() - 0.5) * spin
    )
    local dur = math.max(0.12, prof.duration * (0.9 + 0.15 * (attempt - 1)))
    local t0 = os.clock()
    local peak = 0
    while active() and os.clock() - t0 < dur do
        if not root.Parent or not hum.Parent or hum.Health <= 0 or root.Anchored then break end
        pcall(function()
            root.AssemblyLinearVelocity = vel
            root.AssemblyAngularVelocity = ang
            root.Velocity = vel
            root.RotVelocity = ang
        end)
        pcall(function()
            local v = root.AssemblyLinearVelocity.Magnitude
            if v > peak then peak = v end
        end)
        RunService.Heartbeat:Wait()
    end
    local post = 0
    if active() and root.Parent then
        RunService.Heartbeat:Wait()
        pcall(function() post = root.AssemblyLinearVelocity.Magnitude end)
    end
    if post > peak then peak = post end
    return true, peak, post >= 90
end

local function collectCandidates(origin, prof, now, radiusSq, includePlayers, includeNpcs)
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

        local dx, dz = delta.X, delta.Z
        local planar = math.sqrt(dx * dx + dz * dz)
        if planar < 0.05 then
            local a = math.random() * math.pi * 2
            dx, dz, planar = math.cos(a), math.sin(a), 1
        end
        dx /= planar
        dz /= planar
        local turn = (math.random() - 0.5) * 2 * prof.angleJitter
        local c, s = math.cos(turn), math.sin(turn)
        list[#list + 1] = {
            model = model,
            root = root,
            d2 = d2,
            vx = dx * c - dz * s,
            vz = dx * s + dz * c,
        }
    end

    if includePlayers then
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LP and plr.Character then
                consider(plr.Character)
            end
        end
    end
    if includeNpcs then
        for model in pairs(tracked) do
            if model.Parent then
                consider(model)
            end
        end
    end

    table.sort(list, function(a, b)
        return a.d2 < b.d2
    end)
    return list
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
    if gateBtn then
        setText(gateBtn, gateOn and "ITEM GATE ON" or "ITEM GATE OFF")
        local col = gateOn
            and Color3.fromRGB(255, 210, 120)
            or Color3.fromRGB(140, 148, 160)
        if gateBtn.TextColor3 ~= col then gateBtn.TextColor3 = col end
    end
    if statusLbl then
        local head
        if not placeOk then
            head = "asylum only"
        elseif enabled then
            if lastCount == -3 then
                head = "need item"
            elseif lastSeen == 0 then
                head = "no targets"
            else
                head = "hit " .. tostring(lastCount) .. "/" .. tostring(lastSeen)
            end
        elseif lastCount == -3 then
            head = "need item"
        elseif lastCount < 0 then
            head = "downed"
        else
            head = "standby"
        end
        setText(statusLbl, head .. "  r" .. radius .. "  p" .. power)
    end
    local dbg = sharedEnv.__asylumFlingerDebug
    if type(dbg) == "table" then
        dbg.enabled = enabled
        dbg.lastSeen = lastSeen
        dbg.lastCount = lastCount
        dbg.gateOn = gateOn
    end
end

local function cycleGate()
    gateOn = not gateOn
    if enabled then nextPulse = os.clock() + 0.1 end
    paint()
end

local function scheduleArm(prof)
    nextPulse = os.clock() + prof.firstMin + math.random() * (prof.firstMax - prof.firstMin)
end

local function runBatch(list, prof)
    local limit = math.min(#list, prof.perPulse)
    local hits = 0
    for i = 1, limit do
        if not live or not enabled then break end
        local entry = list[i]
        if entry.root.Parent and not entry.root.Anchored then
            lastHit[entry.model] = os.clock()
            local flung = false
            for attempt = 1, prof.retries do
                if not live or not enabled then break end
                local okRun, weldOk, peak, success = doPulse(entry, prof, attempt)
                local dbg = sharedEnv.__asylumFlingerDebug
                if type(dbg) == "table" and okRun then
                    dbg.weldOk = weldOk and true or false
                    dbg.lastVel = peak or 0
                    dbg.lastAttempt = attempt
                end
                if success then
                    flung = true
                    break
                end
                if not okRun then break end
                -- Small breather between escalation attempts.
                local w = os.clock()
                while live and enabled and os.clock() - w < 0.04 do
                    RunService.Heartbeat:Wait()
                end
            end
            if flung then hits += 1 end
            lastCount = hits
            paint()
            local gap = prof.gapMin + math.random() * (prof.gapMax - prof.gapMin)
            local w0 = os.clock()
            while live and enabled and os.clock() - w0 < gap do
                RunService.Heartbeat:Wait()
            end
        end
    end
    busy = false
    if live and enabled then
        nextPulse = os.clock() + prof.gapMin + math.random() * (prof.gapMax - prof.gapMin)
    end
end

local function runSelfBatch(prof)
    local ok = false
    local attempts = math.max(2, prof.retries)
    for attempt = 1, attempts do
        if not live or not enabled then break end
        local ran, peak, success = doSelfFling(prof, attempt)
        local dbg = sharedEnv.__asylumFlingerDebug
        if type(dbg) == "table" and ran then
            dbg.lastVel = peak or 0
            dbg.lastAttempt = attempt
            dbg.selfFlings = (dbg.selfFlings or 0) + 1
        end
        if success then
            ok = true
            break
        end
        if not ran then break end
        RunService.Heartbeat:Wait()
    end
    lastSeen = 1
    lastCount = ok and 1 or 0
    paint()
    busy = false
    if live and enabled then
        nextPulse = os.clock() + prof.gapMin + math.random() * (prof.gapMax - prof.gapMin)
    end
end

local selfCooldownUntil = 0

local function selfFlingNow()
    if not live or not placeOk then return end
    if not gateCheck() then
        lastCount = -3
        paint()
        return
    end
    if os.clock() < selfCooldownUntil then return end
    if not getOrigin() then
        lastCount = -1
        paint()
        return
    end
    selfCooldownUntil = os.clock() + 0.8
    local prof = PROFILES[profileName]
    task.spawn(function()
        local ran, peak = doSelfFling(prof, 1, true)
        local dbg = sharedEnv.__asylumFlingerDebug
        if type(dbg) == "table" and ran then
            dbg.lastVel = peak or 0
            dbg.lastAttempt = 1
            dbg.selfFlings = (dbg.selfFlings or 0) + 1
        end
    end)
end

local function setEnabled(v)
    local want = v and true or false
    if want == enabled then
        paint()
        return
    end
    if want then
        if not placeOk then
            enabled = false
            lastCount = -2
            paint()
            return
        end
        if not getOrigin() then
            enabled = false
            lastCount = -1
            paint()
            return
        end
        local mode = MODES[modeIndex]
        if mode == "all" or mode == "npc" then ensureTracker() end
        enabled = true
        lastCount = 0
        lastSeen = 0
        scheduleArm(PROFILES[profileName])
    else
        enabled = false
        if activeRestore then
            pcall(activeRestore)
            activeRestore = nil
        end
        lastCount = 0
        lastSeen = 0
        busy = false
    end
    paint()
end

local function cycleMode()
    modeIndex = (modeIndex % #MODES) + 1
    if enabled then
        local mode = MODES[modeIndex]
        if mode == "all" or mode == "npc" then ensureTracker() end
        lastSeen = 0
        lastCount = 0
        scheduleArm(PROFILES[profileName])
    end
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
    if not live or not enabled or busy then return end
    local now = os.clock()
    if now < nextPulse then return end
    if not gateCheck() then
        lastSeen = 0
        lastCount = -3
        paint()
        nextPulse = now + 0.3
        return
    end
    local origin = getOrigin()
    if not origin then
        lastCount = -1
        paint()
        return
    end
    local prof = PROFILES[profileName]
    if not prof then return end
    local mode = MODES[modeIndex]
    if mode == "self" then
        busy = true
        task.spawn(function()
            local ok = pcall(runSelfBatch, prof)
            if not ok then
                busy = false
                nextPulse = os.clock() + prof.gapMin
            end
        end)
        return
    end
    local includePlayers = mode == "players" or mode == "all"
    local includeNpcs = mode == "npc" or mode == "all"
    local list = collectCandidates(origin, prof, now, radius * radius, includePlayers, includeNpcs)
    lastSeen = #list
    lastCount = 0
    if #list == 0 then
        nextPulse = now + prof.gapMin + math.random() * (prof.gapMax - prof.gapMin)
        paint()
        return
    end
    busy = true
    task.spawn(function()
        local ok, err = pcall(runBatch, list, prof)
        if not ok then
            busy = false
            if activeRestore then pcall(activeRestore) end
            nextPulse = os.clock() + prof.gapMin
        end
    end)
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
    p.Size = UDim2.fromOffset(164, 204)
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
    mb.Text = "MODE PLAYERS"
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

    local gb = Instance.new("TextButton")
    gb.Name = "Gate"
    gb.Active = true
    gb.Selectable = false
    gb.AutoButtonColor = false
    gb.Position = UDim2.fromOffset(6, 96)
    gb.Size = UDim2.new(1, -12, 0, 22)
    gb.BackgroundColor3 = Color3.fromRGB(26, 29, 36)
    gb.BorderSizePixel = 0
    gb.Font = Enum.Font.GothamBold
    gb.TextSize = 11
    gb.TextColor3 = Color3.fromRGB(255, 210, 120)
    gb.Text = "ITEM GATE ON"
    gb.Parent = p
    corner(gb, 6)
    gateBtn = gb

    local rb = Instance.new("TextBox")
    rb.Name = "Radius"
    rb.Active = true
    rb.ClearTextOnFocus = true
    rb.Position = UDim2.fromOffset(6, 122)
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
    wb.Position = UDim2.fromOffset(85, 122)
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

    local sb = Instance.new("TextButton")
    sb.Name = "SelfFling"
    sb.Active = true
    sb.Selectable = false
    sb.AutoButtonColor = false
    sb.Position = UDim2.fromOffset(6, 150)
    sb.Size = UDim2.new(1, -12, 0, 26)
    sb.BackgroundColor3 = Color3.fromRGB(26, 29, 36)
    sb.BorderSizePixel = 0
    sb.Font = Enum.Font.GothamBold
    sb.TextSize = 11
    sb.TextColor3 = Color3.fromRGB(255, 120, 190)
    sb.Text = "SELF FLING  F5"
    sb.Parent = p
    corner(sb, 6)
    selfBtn = sb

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

    gb.Activated:Connect(function()
        if not moved then cycleGate() end
        moved = false
    end)

    sb.Activated:Connect(function()
        if not moved then selfFlingNow() end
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
    elseif key == Enum.KeyCode.F5 then
        selfFlingNow()
    elseif key == Enum.KeyCode.F6 then
        cycleGate()
    end
end))

print("[flinger] v5 | passive | players/self | item gate ON | F3 arm | F4 panel | F5 self | F6 gate")
