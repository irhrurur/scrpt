-- Asylum Life flinger v6
-- Passive at load. No hooks, no chat commands, no game-state writes while off.
-- F3 arm/disarm, F4 hide/show panel, F5 self fling, F6 item gate.
-- FLING tab: weld-pulse primitive with post-release velocity verification and
-- escalating retries; item gate requires a held melee tool (Glass Knife etc.).
-- EMOTE tab: FE emotes played on your own character's Animator, which Roblox
-- replicates to every other player in the server.

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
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
local stopEmoteRef = nil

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
    if stopEmoteRef then
        pcall(stopEmoteRef)
        stopEmoteRef = nil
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
    version = 6,
    placeOk = placeOk,
    lastSeen = 0,
    lastCount = 0,
    weldOk = false,
    lastVel = 0,
    lastAttempt = 0,
    selfFlings = 0,
    gateOn = true,
    emote = nil,
    enabled = false,
}

local MODES = { "players", "self", "all", "npc" }
local PROFILE_ORDER = { "stealth", "turbo", "rage" }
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
    rage = {
        label = "RAGE",
        gapMin = 0.02,
        gapMax = 0.05,
        firstMin = 0.02,
        firstMax = 0.05,
        perPulse = 40,
        cooldown = 0.15,
        duration = 0.08,
        maxDuration = 0.25,
        powerScale = 1.4,
        powerJitter = 0.10,
        angleJitter = 0.10,
        lift = 1.15,
        spin = 28,
        offset = 0.5,
        retries = 8,
        verifyVel = 110,
        verifyDelta = 60,
    },
}

-- Held melee items that satisfy the legit gate. Name match is case-insensitive.
local GATE_PATTERNS = {
    "glass knife", "knife", "shiv", "blade", "cleaver", "dagger",
    "scalpel", "machete", "katana", "sword", "axe", "hatchet",
    "crowbar", "sledge", "hammer", "wrench", "chainsaw", "glass shard",
}
local gateOn = true

-- Roblox official R15 emote animations (verified public Roblox assets, AssetType 24, Creator Roblox).
local EMOTES = {
    { name = "Wave", id = 507770239, loop = false },
    { name = "Point", id = 507770453, loop = false },
    { name = "Cheer", id = 507770677, loop = false },
    { name = "Laugh", id = 507770818, loop = false },
    { name = "Dance 1", id = 507771019, loop = true },
    { name = "Dance 1B", id = 507771955, loop = true },
    { name = "Dance 1C", id = 507772104, loop = true },
    { name = "Dance 2", id = 507776043, loop = true },
    { name = "Dance 2B", id = 507776720, loop = true },
    { name = "Dance 2C", id = 507776879, loop = true },
    { name = "Dance 3", id = 507777268, loop = true },
    { name = "Dance 3B", id = 507777451, loop = true },
    { name = "Walk", id = 507777826, loop = true },
}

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

-- Forward-declared UI/notification helpers (assigned after the GUI is built).
local refreshStatus, refreshEmoteUI, refreshFlingUI
local flashMsg, flashCol, flashUntil = nil, nil, 0
local function flash(msg, col, dur)
    flashMsg = msg
    flashCol = col
    flashUntil = os.clock() + (dur or 1.1)
    if refreshStatus then refreshStatus() end
end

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
                local w = os.clock()
                while live and enabled and os.clock() - w < 0.04 do
                    RunService.Heartbeat:Wait()
                end
            end
            if flung then hits += 1 end
            lastCount = hits
            if refreshStatus then refreshStatus() end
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
    if refreshStatus then refreshStatus() end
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
        if refreshStatus then refreshStatus() end
        return
    end
    if os.clock() < selfCooldownUntil then return end
    if not getOrigin() then
        lastCount = -1
        if refreshStatus then refreshStatus() end
        return
    end
    selfCooldownUntil = os.clock() + 0.8
    local prof = PROFILES[profileName]
    flash("SELF FLING", COL_MAGENTA, 0.7)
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
        if refreshStatus then refreshStatus() end
        return
    end
    if want then
        if not placeOk then
            enabled = false
            lastCount = -2
            if refreshStatus then refreshStatus() end
            return
        end
        if not getOrigin() then
            enabled = false
            lastCount = -1
            if refreshStatus then refreshStatus() end
            return
        end
        local mode = MODES[modeIndex]
        if mode == "all" or mode == "npc" then ensureTracker() end
        enabled = true
        lastCount = 0
        lastSeen = 0
        scheduleArm(PROFILES[profileName])
        flash("FLING ARMED", COL_GREEN)
    else
        enabled = false
        if activeRestore then
            pcall(activeRestore)
            activeRestore = nil
        end
        lastCount = 0
        lastSeen = 0
        busy = false
        flash("FLING OFF", COL_DIM)
    end
    if refreshStatus then refreshStatus() end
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
    if refreshStatus then refreshStatus() end
    flash("MODE " .. string.upper(MODES[modeIndex]), COL_CYAN)
end

local function cycleProfile()
    local idx = 1
    for i = 1, #PROFILE_ORDER do
        if PROFILE_ORDER[i] == profileName then
            idx = i
            break
        end
    end
    profileName = PROFILE_ORDER[(idx % #PROFILE_ORDER) + 1]
    if enabled then scheduleArm(PROFILES[profileName]) end
    if refreshStatus then refreshStatus() end
    flash("PROFILE " .. string.upper(profileName), COL_CYAN)
end

local function cycleGate()
    gateOn = not gateOn
    if enabled then nextPulse = os.clock() + 0.1 end
    if refreshStatus then refreshStatus() end
    flash(gateOn and "ITEM GATE ON" or "ITEM GATE OFF", gateOn and COL_AMBER or COL_DIM)
end

local function setRadius(n)
    radius = math.clamp(math.floor(n + 0.5), 1, 300)
    if refreshStatus then refreshStatus() end
end

local function setPower(n)
    power = math.clamp(math.floor(n + 0.5), 50, 5000)
    if refreshStatus then refreshStatus() end
end

track(RunService.Heartbeat:Connect(function()
    if not live or not enabled or busy then return end
    local now = os.clock()
    if now < nextPulse then return end
    if not gateCheck() then
        lastSeen = 0
        lastCount = -3
        if refreshStatus then refreshStatus() end
        nextPulse = now + 0.3
        return
    end
    local origin = getOrigin()
    if not origin then
        lastCount = -1
        if refreshStatus then refreshStatus() end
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
        if refreshStatus then refreshStatus() end
        return
    end
    busy = true
    task.spawn(function()
        local ok = pcall(runBatch, list, prof)
        if not ok then
            busy = false
            if activeRestore then pcall(activeRestore) end
            nextPulse = os.clock() + prof.gapMin
        end
    end)
end))

-- ============================ EMOTE SYSTEM ============================

local emoteState = { track = nil, anim = nil, name = nil, looped = false }
local emoteLoop = false

local function stopEmote()
    if emoteState.track then
        pcall(function() emoteState.track:Stop(0.12) end)
    end
    if emoteState.anim then
        pcall(function() emoteState.anim:Destroy() end)
    end
    emoteState.track = nil
    emoteState.anim = nil
    emoteState.name = nil
    emoteState.looped = false
    local dbg = sharedEnv.__asylumFlingerDebug
    if type(dbg) == "table" then dbg.emote = nil end
    if refreshEmoteUI then pcall(refreshEmoteUI) end
end
stopEmoteRef = stopEmote

local function playEmote(entry)
    if not entry then return end
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then
        flash("NO CHARACTER", COL_AMBER)
        return
    end
    local animator = hum:FindFirstChildOfClass("Animator")
    if not animator then
        local ok, a = pcall(function() return hum:FindFirstChildWhichIsA("Animator", true) end)
        if ok and a then animator = a end
    end
    if not animator then
        local ok, a = pcall(function()
            local made = Instance.new("Animator")
            made.Parent = hum
            return made
        end)
        if ok then animator = a end
    end
    if not animator then
        flash("NO ANIMATOR", COL_AMBER)
        return
    end

    stopEmote()
    local anim = Instance.new("Animation")
    anim.AnimationId = "rbxassetid://" .. tostring(entry.id)
    local ok, tr = pcall(function() return animator:LoadAnimation(anim) end)
    if not ok or not tr then
        anim:Destroy()
        flash("EMOTE FAILED", COL_RED)
        return
    end
    local looped = (entry.loop or emoteLoop) and true or false
    pcall(function()
        tr.Priority = Enum.AnimationPriority.Action4
        tr.Looped = looped
        tr:Play(0.12)
    end)
    emoteState.track = tr
    emoteState.anim = anim
    emoteState.name = entry.name
    emoteState.looped = looped
    local dbg = sharedEnv.__asylumFlingerDebug
    if type(dbg) == "table" then dbg.emote = entry.name end
    flash("EMOTE " .. string.upper(entry.name), COL_MAGENTA, 0.9)
    if refreshEmoteUI then refreshEmoteUI() end
end

local function toggleLoop()
    emoteLoop = not emoteLoop
    if emoteState.track then
        local entry
        for i = 1, #EMOTES do
            if EMOTES[i].name == emoteState.name then
                entry = EMOTES[i]
                break
            end
        end
        local looped = (emoteLoop or (entry and entry.loop)) and true or false
        emoteState.looped = looped
        pcall(function() emoteState.track.Looped = looped end)
    end
    if refreshEmoteUI then refreshEmoteUI() end
    flash("LOOP " .. (emoteLoop and "ON" or "OFF"), COL_CYAN)
end

-- ============================== GUI ==============================

local COL_BG = Color3.fromRGB(13, 15, 22)
local COL_CARD = Color3.fromRGB(22, 26, 36)
local COL_BTN = Color3.fromRGB(26, 30, 42)
local COL_BTN_HOVER = Color3.fromRGB(36, 42, 58)
local COL_STROKE = Color3.fromRGB(44, 52, 72)
local COL_TEXT = Color3.fromRGB(230, 235, 245)
local COL_DIM = Color3.fromRGB(140, 148, 165)
local COL_CYAN = Color3.fromRGB(0, 220, 255)
local COL_MAGENTA = Color3.fromRGB(255, 80, 180)
local COL_AMBER = Color3.fromRGB(255, 196, 87)
local COL_GREEN = Color3.fromRGB(80, 255, 160)
local COL_RED = Color3.fromRGB(255, 88, 112)
local PROFILE_COLORS = {
    stealth = COL_CYAN,
    turbo = COL_AMBER,
    rage = COL_RED,
}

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

local function mk(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props) do
        inst[k] = v
    end
    if parent then inst.Parent = parent end
    return inst
end

local function corner(inst, r)
    return mk("UICorner", { CornerRadius = UDim.new(0, r) }, inst)
end

local function stroke(inst, col, thick)
    return mk("UIStroke", {
        Color = col or COL_STROKE,
        Thickness = thick or 1,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, inst)
end

local function setStroke(btn, col)
    if not btn then return end
    local s = btn:FindFirstChildOfClass("UIStroke")
    if s and s.Color ~= col then s.Color = col end
end

local function makeButton(parent, name, text, x, y, w, h, accent, textSize)
    local b = mk("TextButton", {
        Name = name,
        Text = text,
        Active = true,
        Selectable = false,
        AutoButtonColor = false,
        Position = UDim2.fromOffset(x, y),
        Size = UDim2.fromOffset(w, h),
        BackgroundColor3 = COL_BTN,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        TextSize = textSize or 12,
        TextColor3 = accent or COL_TEXT,
    }, parent)
    corner(b, 8)
    stroke(b, COL_STROKE, 1)
    b.MouseEnter:Connect(function()
        TweenService:Create(b, TweenInfo.new(0.12), { BackgroundColor3 = COL_BTN_HOVER }):Play()
    end)
    b.MouseLeave:Connect(function()
        TweenService:Create(b, TweenInfo.new(0.12), { BackgroundColor3 = COL_BTN }):Play()
    end)
    return b
end

-- UI handles
local statusPill, statusPillLbl
local armBtn, modeBtn, profileBtn, gateBtn, selfBtn
local radiusValLbl, powerValLbl, statusLineLbl
local tabFling, tabEmote, pageFling, pageEmote
local emoteButtons = {}
local stopEmoteBtn, loopBtn, emoteNowLbl
local activeTab = "fling"

local function setPill(text, col)
    if not statusPill or not statusPillLbl then return end
    if statusPillLbl.Text ~= text then statusPillLbl.Text = text end
    if statusPillLbl.TextColor3 ~= col then statusPillLbl.TextColor3 = col end
    local bg = col
    if statusPill.BackgroundColor3 ~= bg then statusPill.BackgroundColor3 = bg end
    if statusPill.BackgroundTransparency ~= 0.84 then statusPill.BackgroundTransparency = 0.84 end
    setStroke(statusPill, col)
end

local function computeState()
    if not placeOk then
        return "ASYLUM ONLY", COL_RED
    end
    if enabled then
        if lastCount == -3 then return "NEED ITEM", COL_AMBER end
        if MODES[modeIndex] == "self" then
            if lastCount == 1 then return "LAUNCHING", COL_MAGENTA end
            return "SELF MODE", COL_MAGENTA
        end
        if lastSeen == 0 then return "SCANNING", COL_CYAN end
        if lastCount > 0 then
            return "HIT " .. tostring(lastCount) .. "/" .. tostring(lastSeen), COL_GREEN
        end
        return "TRYING 0/" .. tostring(lastSeen), COL_AMBER
    end
    if lastCount == -3 then return "NEED ITEM", COL_AMBER end
    if lastCount == -1 then return "DOWNED", COL_AMBER end
    return "STANDBY", COL_DIM
end

local function refreshTabs()
    if tabFling then
        tabFling.TextColor3 = activeTab == "fling" and COL_CYAN or COL_DIM
        setStroke(tabFling, activeTab == "fling" and COL_CYAN or COL_STROKE)
    end
    if tabEmote then
        tabEmote.TextColor3 = activeTab == "emote" and COL_MAGENTA or COL_DIM
        setStroke(tabEmote, activeTab == "emote" and COL_MAGENTA or COL_STROKE)
    end
    if pageFling then pageFling.Visible = activeTab == "fling" end
    if pageEmote then pageEmote.Visible = activeTab == "emote" end
end

local function switchTab(t)
    activeTab = t
    refreshTabs()
end

refreshFlingUI = function()
    if armBtn then
        armBtn.Text = enabled and "FLING: ON" or "FLING: OFF"
        local col = enabled and COL_RED or COL_TEXT
        if armBtn.TextColor3 ~= col then armBtn.TextColor3 = col end
        setStroke(armBtn, enabled and COL_RED or COL_STROKE)
    end
    if modeBtn then
        modeBtn.Text = "MODE  " .. string.upper(MODES[modeIndex])
    end
    if profileBtn then
        local prof = PROFILES[profileName]
        profileBtn.Text = prof and prof.label or "STEALTH"
        local col = PROFILE_COLORS[profileName] or COL_CYAN
        if profileBtn.TextColor3 ~= col then profileBtn.TextColor3 = col end
        setStroke(profileBtn, col)
    end
    if gateBtn then
        gateBtn.Text = gateOn and "GATE  ON" or "GATE  OFF"
        local col = gateOn and COL_AMBER or COL_DIM
        if gateBtn.TextColor3 ~= col then gateBtn.TextColor3 = col end
        setStroke(gateBtn, gateOn and COL_AMBER or COL_STROKE)
    end
    if radiusValLbl then radiusValLbl.Text = tostring(radius) end
    if powerValLbl then powerValLbl.Text = tostring(power) end
    if statusLineLbl then
        local v = 0
        local dbg = sharedEnv.__asylumFlingerDebug
        if type(dbg) == "table" then v = dbg.lastVel or 0 end
        statusLineLbl.Text = string.format("v6  r%d  p%d  vel %.0f", radius, power, v)
    end
end

refreshEmoteUI = function()
    for i = 1, #emoteButtons do
        local item = emoteButtons[i]
        local active = emoteState.name == item.entry.name
        local col = active and COL_MAGENTA or COL_TEXT
        if item.btn.TextColor3 ~= col then item.btn.TextColor3 = col end
        setStroke(item.btn, active and COL_MAGENTA or COL_STROKE)
    end
    if stopEmoteBtn then
        stopEmoteBtn.Text = "STOP EMOTE"
    end
    if loopBtn then
        loopBtn.Text = emoteLoop and "LOOP  ON" or "LOOP  OFF"
        local col = emoteLoop and COL_AMBER or COL_DIM
        if loopBtn.TextColor3 ~= col then loopBtn.TextColor3 = col end
        setStroke(loopBtn, emoteLoop and COL_AMBER or COL_STROKE)
    end
    if emoteNowLbl then
        local nowTxt = emoteState.name and ("now: " .. emoteState.name) or "now: none"
        local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
        local rigTxt = ""
        if hum then
            if hum.RigType == Enum.HumanoidRigType.R6 then
                rigTxt = "  ·  R6 rig (R15 emotes may fail)"
            else
                rigTxt = "  ·  R15 rig"
            end
        end
        emoteNowLbl.Text = nowTxt .. rigTxt
    end
end

refreshStatus = function()
    local now = os.clock()
    if flashMsg and now < flashUntil then
        setPill(flashMsg, flashCol or COL_CYAN)
    else
        local text, col = computeState()
        setPill(text, col)
    end
    refreshFlingUI()
    local dbg = sharedEnv.__asylumFlingerDebug
    if type(dbg) == "table" then
        dbg.enabled = enabled
        dbg.lastSeen = lastSeen
        dbg.lastCount = lastCount
        dbg.gateOn = gateOn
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
    p.Position = UDim2.new(0, 18, 0.5, 80)
    p.Size = UDim2.fromOffset(400, 388)
    p.BackgroundTransparency = 1
    p.BorderSizePixel = 0
    p.Active = true
    p.Parent = gui

    local backdrop = mk("Frame", {
        Name = "Backdrop",
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = COL_BG,
        BorderSizePixel = 0,
        Active = false,
    }, p)
    corner(backdrop, 14)
    stroke(backdrop, COL_STROKE, 1)
    mk("UIGradient", {
        Rotation = 90,
        Color = ColorSequence.new(Color3.fromRGB(20, 24, 36), Color3.fromRGB(9, 11, 17)),
    }, backdrop)

    -- Header (drag handle)
    local header = mk("Frame", {
        Name = "Header",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 0, 52),
        Active = true,
    }, p)

    mk("TextLabel", {
        Name = "TitleA",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(16, 9),
        Size = UDim2.fromOffset(112, 22),
        Font = Enum.Font.GothamBlack,
        TextSize = 18,
        TextColor3 = COL_TEXT,
        Text = "OVERDRIVE",
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
    }, header)

    mk("TextLabel", {
        Name = "TitleB",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(126, 9),
        Size = UDim2.fromOffset(100, 22),
        Font = Enum.Font.GothamBlack,
        TextSize = 18,
        TextColor3 = COL_MAGENTA,
        Text = "// FLING",
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
    }, header)

    mk("TextLabel", {
        Name = "Subtitle",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(17, 30),
        Size = UDim2.fromOffset(240, 14),
        Font = Enum.Font.Gotham,
        TextSize = 10,
        TextColor3 = COL_DIM,
        Text = "ASYLUM LIFE  ·  v6  ·  FE EMOTES",
        TextXAlignment = Enum.TextXAlignment.Left,
    }, header)

    statusPill = mk("Frame", {
        Name = "StatusPill",
        Position = UDim2.fromOffset(262, 12),
        Size = UDim2.fromOffset(122, 28),
        BackgroundColor3 = COL_DIM,
        BackgroundTransparency = 0.84,
        BorderSizePixel = 0,
    }, header)
    corner(statusPill, 14)
    stroke(statusPill, COL_DIM, 1)
    statusPillLbl = mk("TextLabel", {
        Name = "StatusText",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 1, 0),
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextColor3 = COL_DIM,
        Text = "STANDBY",
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
    }, statusPill)

    -- Accent line under the header
    local accent = mk("Frame", {
        Name = "Accent",
        Position = UDim2.fromOffset(0, 52),
        Size = UDim2.new(1, 0, 0, 2),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
    }, p)
    mk("UIGradient", {
        Rotation = 0,
        Color = ColorSequence.new(COL_CYAN, COL_MAGENTA),
    }, accent)

    -- Tabs
    tabFling = makeButton(p, "TabFling", "FLING", 12, 62, 184, 30, COL_CYAN, 12)
    tabEmote = makeButton(p, "TabEmote", "EMOTES", 204, 62, 184, 30, COL_DIM, 12)
    tabFling.Activated:Connect(function() switchTab("fling") end)
    tabEmote.Activated:Connect(function() switchTab("emote") end)

    -- ===== FLING PAGE =====
    pageFling = mk("Frame", {
        Name = "FlingPage",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 100),
        Size = UDim2.fromOffset(376, 278),
    }, p)

    armBtn = makeButton(pageFling, "Arm", "FLING: OFF", 0, 0, 376, 52, COL_TEXT, 16)
    corner(armBtn, 10)
    armBtn.Activated:Connect(function() setEnabled(not enabled) end)

    modeBtn = makeButton(pageFling, "Mode", "MODE  PLAYERS", 0, 60, 120, 30, COL_GREEN, 10)
    profileBtn = makeButton(pageFling, "Profile", "STEALTH", 128, 60, 120, 30, COL_CYAN, 10)
    gateBtn = makeButton(pageFling, "Gate", "GATE  ON", 256, 60, 120, 30, COL_AMBER, 10)
    modeBtn.Activated:Connect(cycleMode)
    profileBtn.Activated:Connect(cycleProfile)
    gateBtn.Activated:Connect(cycleGate)

    local function makeStepper(x, label, step, minusFn, plusFn)
        local card = mk("Frame", {
            Name = label .. "Card",
            Position = UDim2.fromOffset(x, 98),
            Size = UDim2.fromOffset(184, 48),
            BackgroundColor3 = COL_CARD,
            BorderSizePixel = 0,
        }, pageFling)
        corner(card, 8)
        stroke(card, COL_STROKE, 1)
        mk("TextLabel", {
            Name = "Label",
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(10, 5),
            Size = UDim2.fromOffset(164, 12),
            Font = Enum.Font.GothamBold,
            TextSize = 10,
            TextColor3 = COL_DIM,
            Text = label,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, card)
        local minus = makeButton(card, "Minus", "-", 8, 22, 28, 20, COL_CYAN, 14)
        local val = mk("TextLabel", {
            Name = "Value",
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(40, 22),
            Size = UDim2.fromOffset(104, 20),
            Font = Enum.Font.GothamBold,
            TextSize = 13,
            TextColor3 = COL_TEXT,
            Text = "0",
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
        }, card)
        local plus = makeButton(card, "Plus", "+", 148, 22, 28, 20, COL_CYAN, 14)
        minus.Activated:Connect(minusFn)
        plus.Activated:Connect(plusFn)
        return val
    end

    radiusValLbl = makeStepper(0, "RADIUS", 5,
        function() setRadius(radius - 5) end,
        function() setRadius(radius + 5) end)
    powerValLbl = makeStepper(192, "POWER", 50,
        function() setPower(power - 50) end,
        function() setPower(power + 50) end)

    selfBtn = makeButton(pageFling, "SelfFling", "SELF FLING  [F5]", 0, 156, 376, 38, COL_MAGENTA, 13)
    corner(selfBtn, 10)
    selfBtn.Activated:Connect(selfFlingNow)

    statusLineLbl = mk("TextLabel", {
        Name = "StatusLine",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(4, 202),
        Size = UDim2.fromOffset(368, 16),
        Font = Enum.Font.Gotham,
        TextSize = 10,
        TextColor3 = COL_DIM,
        Text = "v6",
        TextXAlignment = Enum.TextXAlignment.Left,
    }, pageFling)

    -- ===== EMOTE PAGE =====
    pageEmote = mk("Frame", {
        Name = "EmotePage",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(12, 100),
        Size = UDim2.fromOffset(376, 278),
        Visible = false,
    }, p)

    mk("TextLabel", {
        Name = "EmoteHeader",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromOffset(376, 16),
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        TextColor3 = COL_DIM,
        Text = "FE EMOTES  ·  PLAYED ON YOUR CHARACTER  ·  OTHERS SEE THEM",
        TextXAlignment = Enum.TextXAlignment.Left,
    }, pageEmote)

    local cellW, cellH, gapX, gapY, startY, cols = 120, 32, 8, 6, 22, 3
    local rows = 0
    for i = 1, #EMOTES do
        local e = EMOTES[i]
        local col = (i - 1) % cols
        local row = math.floor((i - 1) / cols)
        if row + 1 > rows then rows = row + 1 end
        local b = makeButton(pageEmote, "Emote_" .. e.name, e.name,
            col * (cellW + gapX), startY + row * (cellH + gapY), cellW, cellH, COL_TEXT, 11)
        b.Activated:Connect(function() playEmote(e) end)
        emoteButtons[#emoteButtons + 1] = { btn = b, entry = e }
    end

    local gridBottom = startY + rows * (cellH + gapY) - gapY
    local stopY = gridBottom + 10
    stopEmoteBtn = makeButton(pageEmote, "StopEmote", "STOP EMOTE", 0, stopY, 240, 32, COL_TEXT, 12)
    loopBtn = makeButton(pageEmote, "Loop", "LOOP  OFF", 248, stopY, 128, 32, COL_DIM, 11)
    stopEmoteBtn.Activated:Connect(function()
        stopEmote()
        flash("EMOTE STOPPED", COL_DIM, 0.8)
    end)
    loopBtn.Activated:Connect(toggleLoop)

    emoteNowLbl = mk("TextLabel", {
        Name = "EmoteNow",
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(4, stopY + 42),
        Size = UDim2.fromOffset(368, 14),
        Font = Enum.Font.Gotham,
        TextSize = 10,
        TextColor3 = COL_DIM,
        Text = "now: none",
        TextXAlignment = Enum.TextXAlignment.Left,
    }, pageEmote)

    -- Drag by header
    local dragging, dragStart, startPos = false, nil, nil
    header.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = p.Position
        end
    end)
    header.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
    track(UIS.InputChanged:Connect(function(input)
        if not live or not dragging then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
        and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local d = input.Position - dragStart
        p.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + d.X,
            startPos.Y.Scale, startPos.Y.Offset + d.Y
        )
    end))

    refreshTabs()
    refreshFlingUI()
    refreshEmoteUI()
    refreshStatus()
end)

task.spawn(function()
    while live do
        task.wait(0.15)
        if live and screen and screen.Enabled then
            refreshStatus()
            refreshEmoteUI()
        end
    end
end)

track(UIS.InputBegan:Connect(function(input, processed)
    if not live or processed then return end
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    local key = input.KeyCode
    if key == Enum.KeyCode.F3 then
        setEnabled(not enabled)
    elseif key == Enum.KeyCode.F4 and screen then
        screen.Enabled = not screen.Enabled
        if screen.Enabled then
            refreshStatus()
            refreshEmoteUI()
        end
    elseif key == Enum.KeyCode.F5 then
        selfFlingNow()
    elseif key == Enum.KeyCode.F6 then
        cycleGate()
    end
end))

print("[flinger] v6 | GUI tabs | FE emotes | players/self | item gate ON | F3 arm | F4 panel | F5 self | F6 gate")
