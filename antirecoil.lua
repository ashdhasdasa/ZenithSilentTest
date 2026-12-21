-- ============================================================
-- Zenith Main v2.0.0 — Rob Rush
-- Silent aim (base v36.5.2, overlay icons removed) +
-- anti-recoil screen hold from Anti-Recoil v1.4.0.
-- Silent aim: snap camera to target head for the shot, restore the view
--   before the frame is drawn (Camera-1 / Camera+0.5 -> Last-2 / Last-1).
-- Anti-recoil: while LMB is held, camera rotation = rotation at trigger
--   press + your own mouse movement. Recoil can not move the view and you
--   can still aim with the mouse. Pixels -> radians factor is measured
--   while you are not firing.
-- Keys: F = ON/OFF   J = full close
-- ============================================================
local CURRENT_VERSION = "2.0.0"
print("[ZEN-v" .. CURRENT_VERSION .. "] ==== LOAD ====")

local Players = game:GetService("Players")
local UIS     = game:GetService("UserInputService")
local CAS     = game:GetService("ContextActionService")
local RunSrv  = game:GetService("RunService")
local VIM     = game:GetService("VirtualInputManager")
local WS      = workspace
local plr     = Players.LocalPlayer
local pg      = plr:WaitForChild("PlayerGui")

-- Close previous copies (this script and old separate ones).
local prevEnv = getgenv and getgenv() or nil
for _, key in ipairs({ "__zenMainClose", "__zenAntiRecoilClose", "__zenSilentV36Close" }) do
    if prevEnv and type(prevEnv[key]) == "function" then
        pcall(prevEnv[key])
    end
end
for _, old in ipairs(pg:GetChildren()) do
    if old.Name == "AR_UI" or old.Name == "SA_V36" then
        pcall(function() old:Destroy() end)
    end
end

local CFG = {
    enabled     = true,
    fireButton  = Enum.UserInputType.MouseButton1,
    fov         = 300,
    distance    = 1000,
    part        = "Head",
    holdAim     = true,
    fireWindow  = 0.08,  -- window after a click (sec)
}

-- ============================================================
-- AIM HOLD (RMB — lowers the game's spread)
-- ============================================================
local rmbDown = false
local function sendRmb(isDown)
    local cam = workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(1920, 1080)
    pcall(function()
        VIM:SendMouseButtonEvent(vp.X * 0.5, vp.Y * 0.5, 1, isDown, game, 0)
    end)
end
local function setAimHold(on)
    if not CFG.holdAim then return end
    if on and not rmbDown then
        rmbDown = true
        sendRmb(true)
    elseif not on and rmbDown then
        rmbDown = false
        sendRmb(false)
        task.delay(0.05, function()
            sendRmb(true)
            task.delay(0.05, function() sendRmb(false) end)
        end)
    end
end

-- ============================================================
-- UI (status panel only, no overlay icons)
-- ============================================================
local gui = Instance.new("ScreenGui")
gui.Name = "AR_UI"; gui.ResetOnSpawn = false; gui.IgnoreGuiInset = true
gui.DisplayOrder = 9999; gui.Parent = pg

local toast = Instance.new("Frame")
toast.Size = UDim2.fromOffset(880, 52); toast.Position = UDim2.new(0.5, -440, 0, 20)
toast.BackgroundColor3 = Color3.fromRGB(15, 18, 30); toast.BackgroundTransparency = 0.06
toast.BorderSizePixel = 0; toast.Parent = gui
Instance.new("UICorner", toast).CornerRadius = UDim.new(0, 8)

local toastText = Instance.new("TextLabel")
toastText.Size = UDim2.new(1, -110, 1, 0); toastText.Position = UDim2.fromOffset(10, 0)
toastText.BackgroundTransparency = 1
toastText.Text = "ZEN-v" .. CURRENT_VERSION .. " init..."
toastText.TextColor3 = Color3.fromRGB(223, 249, 107); toastText.Font = Enum.Font.GothamBold
toastText.TextSize = 10; toastText.TextWrapped = true
toastText.TextXAlignment = Enum.TextXAlignment.Left; toastText.Parent = toast

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(30, 30); closeBtn.Position = UDim2.new(1, -38, 0, 11)
closeBtn.BackgroundColor3 = Color3.fromRGB(40, 20, 26); closeBtn.BorderSizePixel = 0
closeBtn.Text = "X"; closeBtn.TextColor3 = Color3.fromRGB(255, 100, 100)
closeBtn.Font = Enum.Font.GothamBold; closeBtn.TextSize = 14
closeBtn.AutoButtonColor = false; closeBtn.Parent = toast
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 6)

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.fromOffset(64, 30); toggleBtn.Position = UDim2.new(1, -104, 0, 11)
toggleBtn.BackgroundColor3 = Color3.fromRGB(28, 60, 30); toggleBtn.BorderSizePixel = 0
toggleBtn.Text = "ON"; toggleBtn.TextColor3 = Color3.fromRGB(160, 255, 160)
toggleBtn.Font = Enum.Font.GothamBold; toggleBtn.TextSize = 12
toggleBtn.AutoButtonColor = false; toggleBtn.Parent = toast
Instance.new("UICorner", toggleBtn).CornerRadius = UDim.new(0, 6)

-- ============================================================
-- Connection registry
-- ============================================================
local conns = {}
local function track(c) conns[#conns + 1] = c; return c end

-- ============================================================
-- STATE
-- ============================================================
local lmbHeld     = false
local lastClickAt = 0

local stats = {
    snaps = 0, cas = 0, target = "-",
    hits = 0, heads = 0, kills = 0, lastHit = "-",
    cam = 0,
}

-- ============================================================
-- HELPERS
-- ============================================================
local function getCam() return WS.CurrentCamera end

local function isAlive(char)
    if not char then return false end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return false end
    if char:GetAttribute("RRState") == "Dead" then return false end
    return true
end

local function isVisible(fromPos, targetPart)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local filter = {}
    if plr.Character then filter[#filter + 1] = plr.Character end
    if targetPart.Parent then filter[#filter + 1] = targetPart.Parent end
    params.FilterDescendantsInstances = filter
    return WS:Raycast(fromPos, targetPart.Position - fromPos, params) == nil
end

local function getTargetPart(char)
    local head = char:FindFirstChild(CFG.part) or char:FindFirstChild("Head")
    if head then
        if head:IsA("BasePart") then return head end
        if head:IsA("Bone") then
            local p = head.Parent
            while p and not p:IsA("BasePart") do p = p.Parent end
            if p then return p end
        end
    end
    local bone = char:FindFirstChild("Head", true)
    if bone and bone:IsA("Bone") then
        local p = bone.Parent
        while p and not p:IsA("BasePart") do p = p.Parent end
        if p then return p end
    end
    return char:FindFirstChild("HumanoidRootPart")
end

local function getHeadPosition(char)
    if not char then return nil end
    local head = char:FindFirstChild("Head")
    if head then
        if head:IsA("Bone") then return head.WorldPosition end
        if head:IsA("BasePart") then
            local bone = head:FindFirstChild("Head", true)
            if bone and bone:IsA("Bone") then return bone.WorldPosition end
            return head.Position
        end
    end
    local bone = char:FindFirstChild("Head", true)
    if bone and bone:IsA("Bone") then return bone.WorldPosition end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if hrp and hrp:IsA("BasePart") then
        return hrp.Position + Vector3.new(0, 1.5, 0)
    end
    return nil
end

local function getAimPos(char, part)
    return getHeadPosition(char) or (part and part.Position) or nil
end

local function getClosestTarget()
    local cam = getCam(); if not cam then return nil end
    local vp = cam.ViewportSize; local center = Vector2.new(vp.X / 2, vp.Y / 2)
    local myPos = cam.CFrame.Position
    local best, bestDist = nil, CFG.fov

    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= plr then
            local char = p.Character
            if isAlive(char) then
                local part = getTargetPart(char)
                if part then
                    local aimPos = getAimPos(char, part)
                    if aimPos then
                        local d = (aimPos - myPos).Magnitude
                        if d <= CFG.distance and d > 1 then
                            local sp, onScreen = cam:WorldToViewportPoint(aimPos)
                            if onScreen and sp.Z > 0 then
                                local dist = (Vector2.new(sp.X, sp.Y) - center).Magnitude
                                if dist < bestDist and isVisible(myPos, part) then
                                    bestDist = dist
                                    best = { part = part, aimPos = aimPos, char = char }
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end

-- ============================================================
-- HIT FEEDBACK
-- ============================================================
local RS = game:GetService("ReplicatedStorage")
local weapons = RS:FindFirstChild("RobRushWeapons")
local combatRemote = weapons and weapons:FindFirstChild("Combat")
if combatRemote and combatRemote:IsA("RemoteEvent") then
    track(combatRemote.OnClientEvent:Connect(function(action, victim, dmg, pos, part, shooter, a6, a7, a8)
        if action == "hit" and shooter == plr then
            stats.hits = stats.hits + 1
            stats.lastHit = tostring(part) .. ":" .. tostring(dmg)
            if part == "head" then stats.heads = stats.heads + 1 end
            if a8 == true then stats.kills = stats.kills + 1 end
        end
    end))
else
    stats.lastHit = "no remote"
end

-- ============================================================
-- ANTI-RECOIL: CAMERA ANCHOR WITH FREE AIM
-- ============================================================
-- While firing: camera rotation = anchor (at trigger press) + own mouse movement.
-- The game's recoil rotation is dropped. Factor pixels -> radians is measured
-- while not firing: game yaw/pitch change per mouse pixel.
local fire = { held = false, anchor = nil, yaw = 0, pitch = 0, basePitch = 0 }
local cal  = { yaw = 0.0045, pitch = 0.0045, n = 0 }
local prevAng = { yaw = nil, pitch = nil }
local mouseAcc = Vector2.zero

local function anglesOf(cf)
    local l = cf.LookVector
    return math.atan2(-l.X, -l.Z), math.asin(math.clamp(l.Y, -1, 1))
end

local function wrapPi(a)
    return (a + math.pi) % (2 * math.pi) - math.pi
end

local function setAnchor()
    local cam = getCam()
    if cam and not fire.anchor then
        fire.anchor = cam.CFrame.Rotation
        fire.yaw = 0
        fire.pitch = 0
        local _, bp = anglesOf(cam.CFrame)
        fire.basePitch = bp
    end
end

-- ============================================================
-- PER-FRAME SILENT SNAP (v36.5.2)
-- ============================================================
local frameSnap = {
    savedCF     = nil,
    active      = false,
    snappedTo   = nil,
    seriesStart = false,
}

local function snapWanted()
    return lmbHeld or (os.clock() - lastClickAt) < CFG.fireWindow
end

local function preSnap()
    if not CFG.enabled then return end
    if not snapWanted() then
        frameSnap.seriesStart = false
        return
    end

    local cam = getCam(); if not cam then return end
    local t = getClosestTarget(); if not t then return end

    if not frameSnap.seriesStart or not frameSnap.active then
        frameSnap.savedCF     = cam.CFrame
        frameSnap.active      = true
        frameSnap.seriesStart = true
    end

    local pos = cam.CFrame.Position
    cam.CFrame = CFrame.new(pos, t.aimPos)

    frameSnap.snappedTo = t.aimPos
    stats.snaps  = stats.snaps + 1
    stats.target = t.char.Name
end

local function postSnap()
    local cam = getCam()
    if not cam then
        frameSnap.active    = false
        frameSnap.savedCF   = nil
        frameSnap.snappedTo = nil
        return
    end

    -- Return always. Rotation from savedCF, position stays current.
    if frameSnap.active and frameSnap.savedCF then
        local cur = cam.CFrame
        local savedRot = frameSnap.savedCF - frameSnap.savedCF.Position
        cam.CFrame = CFrame.new(cur.Position) * savedRot
    end

    frameSnap.active    = false
    frameSnap.snappedTo = nil
end

RunSrv:BindToRenderStep("SA_V36_PRE1",  Enum.RenderPriority.Camera.Value - 1,  preSnap)
RunSrv:BindToRenderStep("SA_V36_PRE2",  Enum.RenderPriority.Camera.Value + 0.5, preSnap)
RunSrv:BindToRenderStep("SA_V36_POST1", Enum.RenderPriority.Last.Value - 2,     postSnap)
RunSrv:BindToRenderStep("SA_V36_POST2", Enum.RenderPriority.Last.Value - 1,     postSnap)

-- Anchor runs after postSnap, so the final rendered rotation is the
-- no-recoil view and the snap never shows on screen.
track(RunSrv:BindToRenderStep("AR_CameraAnchor", Enum.RenderPriority.Last.Value, function()
    if not gui then
        pcall(function() RunSrv:UnbindFromRenderStep("AR_CameraAnchor") end)
        return
    end
    if not CFG.enabled then prevAng.yaw = nil; return end
    local cam = getCam(); if not cam then return end

    -- Mouse delta this frame (fallback to InputChanged accumulator).
    local gd = UIS:GetMouseDelta()
    local delta = (gd.X ~= 0 or gd.Y ~= 0) and gd or mouseAcc
    mouseAcc = Vector2.zero

    local yaw, pitch = anglesOf(cam.CFrame)
    local firing = fire.held or UIS:IsMouseButtonPressed(CFG.fireButton)

    if not firing then
        -- Self-calibration: how many radians the game camera turns per mouse pixel.
        if prevAng.yaw then
            local dYaw = wrapPi(yaw - prevAng.yaw)
            local dPitch = pitch - prevAng.pitch
            if math.abs(delta.X) >= 1 then
                local k = dYaw / delta.X
                if math.abs(k) > 0.0005 and math.abs(k) < 0.03 then
                    cal.yaw += (k - cal.yaw) * 0.15
                    cal.n = cal.n + 1
                end
            end
            if math.abs(delta.Y) >= 1 then
                local k = dPitch / delta.Y
                if math.abs(k) > 0.0005 and math.abs(k) < 0.03 then
                    cal.pitch += (k - cal.pitch) * 0.15
                end
            end
        end
        -- Drop the anchor as soon as the trigger is released.
        fire.anchor = nil
    else
        setAnchor()
        if fire.anchor then
            -- Own aim movement while firing.
            if delta.X ~= 0 or delta.Y ~= 0 then
                fire.yaw = fire.yaw + delta.X * cal.yaw
                local lo = -1.35 - fire.basePitch
                local hi = 1.35 - fire.basePitch
                fire.pitch = math.clamp(fire.pitch + delta.Y * cal.pitch, lo, hi)
            end
            local rot = fire.anchor * CFrame.fromEulerAnglesYXZ(fire.pitch, fire.yaw, 0)
            -- Keep the real camera position (zoom), replace only the rotation.
            cam.CFrame = CFrame.new(cam.CFrame.Position) * rot
            stats.cam = stats.cam + 1
        end
    end
    prevAng.yaw = yaw
    prevAng.pitch = pitch
end))

setAimHold(CFG.enabled)

-- ============================================================
-- INPUT
-- ============================================================
track(UIS.InputBegan:Connect(function(input)
    if input.UserInputType == CFG.fireButton
       or input.UserInputType == Enum.UserInputType.Touch then
        lmbHeld = true
        lastClickAt = os.clock()
        fire.held = true
        setAnchor()
    end
end))

track(UIS.InputEnded:Connect(function(input)
    if input.UserInputType == CFG.fireButton
       or input.UserInputType == Enum.UserInputType.Touch then
        lmbHeld = false
        frameSnap.seriesStart = false
        frameSnap.savedCF     = nil
        fire.held = false
        fire.anchor = nil
    end
end))

track(UIS.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement then
        mouseAcc += Vector2.new(input.Delta.X, input.Delta.Y)
    end
end))

-- ============================================================
-- CAS (instant snap on Begin)
-- ============================================================
local okCAS = pcall(function()
    CAS:BindActionAtPriority("SA_V36_SNAP", function(_, inputState)
        if inputState ~= Enum.UserInputState.Begin then
            return Enum.ContextActionResult.Pass
        end
        if not CFG.enabled then return Enum.ContextActionResult.Pass end

        -- Take the anchor BEFORE the snap, so the screen stays on the
        -- player's real view while firing.
        setAnchor()

        local cam = getCam()
        local t = getClosestTarget()
        if cam and t then
            if not frameSnap.seriesStart then
                frameSnap.savedCF     = cam.CFrame
                frameSnap.seriesStart = true
            end
            frameSnap.active = true
            cam.CFrame = CFrame.new(cam.CFrame.Position, t.aimPos)
            frameSnap.snappedTo = t.aimPos
            stats.cas = stats.cas + 1
        end
        return Enum.ContextActionResult.Pass
    end, false, 3000, Enum.UserInputType.MouseButton1, Enum.UserInputType.Touch)
end)
print("[ZEN-v" .. CURRENT_VERSION .. "] CAS:", okCAS)

-- ============================================================
-- BUTTONS
-- ============================================================
local function refreshToggle()
    toggleBtn.Text = CFG.enabled and "ON" or "OFF"
    toggleBtn.BackgroundColor3 = CFG.enabled
        and Color3.fromRGB(28, 60, 30) or Color3.fromRGB(60, 28, 28)
    toggleBtn.TextColor3 = CFG.enabled
        and Color3.fromRGB(160, 255, 160) or Color3.fromRGB(255, 160, 160)
end

local function setEnabled(on)
    CFG.enabled = on
    setAimHold(on)
    refreshToggle()
end

toggleBtn.MouseButton1Click:Connect(function()
    setEnabled(not CFG.enabled)
end)

local function shutdown()
    if not gui then return end
    CFG.enabled = false
    pcall(setAimHold, false)
    pcall(function() CAS:UnbindAction("SA_V36_SNAP") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_PRE1") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_PRE2") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_POST1") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_POST2") end)
    pcall(function() RunSrv:UnbindFromRenderStep("AR_CameraAnchor") end)
    frameSnap.active      = false
    frameSnap.savedCF     = nil
    frameSnap.snappedTo   = nil
    frameSnap.seriesStart = false
    fire.held   = false
    fire.anchor = nil
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    conns = {}
    local g = gui
    gui = nil
    pcall(function() g:Destroy() end)
    if prevEnv and prevEnv.__zenMainClose == shutdown then
        prevEnv.__zenMainClose = nil
    end
    print("[ZEN-v" .. CURRENT_VERSION .. "] closed")
end
closeBtn.MouseButton1Click:Connect(shutdown)
if prevEnv then prevEnv.__zenMainClose = shutdown end
track(UIS.InputBegan:Connect(function(input, gp)
    if gp or input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    if input.KeyCode == Enum.KeyCode.J then
        shutdown()
    elseif input.KeyCode == Enum.KeyCode.F then
        setEnabled(not CFG.enabled)
    end
end))

-- ============================================================
-- MAIN LOOP (panel + console)
-- ============================================================
local lastT, lastPrint = 0, 0
track(RunSrv.RenderStepped:Connect(function()
    if not gui or not gui.Parent then return end
    local now = os.clock()
    if now - lastT > 0.15 then
        lastT = now
        local line = string.format(
            "v%s | snaps:%d cas:%d | hits:%d head:%d kill:%d (%s) | cam:%d cal:%d | LMB:%s | Target:%s | %s",
            CURRENT_VERSION,
            stats.snaps, stats.cas,
            stats.hits, stats.heads, stats.kills, stats.lastHit,
            stats.cam, cal.n,
            tostring(lmbHeld), stats.target,
            CFG.enabled and "ON" or "OFF"
        )
        toastText.Text = line
        if now - lastPrint > 0.5 then
            lastPrint = now
            print("[ZEN-v" .. CURRENT_VERSION .. "] " .. line)
        end
    end
end))

print("[ZEN-v" .. CURRENT_VERSION .. "] READY. Silent aim + no screen jerk on shot. F = ON/OFF, J or X = full close.")
