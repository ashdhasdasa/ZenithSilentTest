-- ============================================================
-- Silent Aim v36.3.0 — camera snap + anti-recoil + hold aim
-- ============================================================
print("[SA-v36.3.0] ==== LOAD ====")

local Players = game:GetService("Players")
local UIS     = game:GetService("UserInputService")
local CAS     = game:GetService("ContextActionService")
local RunSrv  = game:GetService("RunService")
local VIM     = game:GetService("VirtualInputManager")
local WS      = workspace
local plr     = Players.LocalPlayer
local pg      = plr:WaitForChild("PlayerGui")

-- Close a previous copy if it is still open.
local prevEnv = getgenv and getgenv() or nil
if prevEnv and type(prevEnv.__zenSilentV36Close) == "function" then
    pcall(prevEnv.__zenSilentV36Close)
end
for _, old in ipairs(pg:GetChildren()) do
    if old.Name == "SA_V36" then pcall(function() old:Destroy() end) end
end

local CFG = {
    enabled  = true,
    fov      = 300,
    distance = 1000,
    part     = "Head",
    -- Hold aim (RMB) while the silent runs: the game then uses its aim spread
    -- (about 0.003-0.007 rad) instead of the wide hip spread (0.02-0.05 rad).
    -- This is the anti-spread part: the random spread stays at the aimed minimum.
    holdAim  = true,
    -- Anti-recoil: pre-rotate the snap by the recoil the game will add after it.
    antiRecoil = true,
}

-- ============================================================
-- AIM HOLD (reduces the game's random bullet spread)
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
        -- Toggle-aim mode needs one more press to leave the aim state.
        task.delay(0.05, function()
            sendRmb(true)
            task.delay(0.05, function() sendRmb(false) end)
        end)
    end
end

-- ============================================================
-- UI
-- ============================================================
local gui = Instance.new("ScreenGui")
gui.Name = "SA_V36"; gui.ResetOnSpawn = false; gui.IgnoreGuiInset = true
gui.DisplayOrder = 9999; gui.Parent = pg

local fovCircle = Instance.new("Frame")
fovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
fovCircle.Position = UDim2.new(0.5, 0, 0.5, 0)
fovCircle.BackgroundTransparency = 1; fovCircle.Parent = gui
Instance.new("UICorner", fovCircle).CornerRadius = UDim.new(1, 0)
local fovStroke = Instance.new("UIStroke", fovCircle)
fovStroke.Color = Color3.fromRGB(223, 249, 107); fovStroke.Thickness = 2

local centerDot = Instance.new("Frame")
centerDot.Name = "CenterDot"
centerDot.AnchorPoint = Vector2.new(0.5, 0.5)
centerDot.Position = UDim2.fromScale(0.5, 0.5)
centerDot.Size = UDim2.fromOffset(6, 6)
centerDot.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
centerDot.BorderSizePixel = 0
centerDot.Parent = fovCircle
Instance.new("UICorner", centerDot).CornerRadius = UDim.new(1, 0)
local dotStroke = Instance.new("UIStroke", centerDot)
dotStroke.Color = Color3.fromRGB(0, 0, 0)
dotStroke.Thickness = 1

local targetLine = Instance.new("Frame")
targetLine.Name = "TargetLine"
targetLine.AnchorPoint = Vector2.new(0.5, 0.5)
targetLine.BackgroundColor3 = Color3.fromRGB(223, 249, 107)
targetLine.BorderSizePixel = 0
targetLine.Visible = false
targetLine.ZIndex = 2
targetLine.Parent = gui

local toast = Instance.new("Frame")
toast.Size = UDim2.fromOffset(800, 76); toast.Position = UDim2.new(0.5, -400, 0, 20)
toast.BackgroundColor3 = Color3.fromRGB(15, 18, 30); toast.BackgroundTransparency = 0.06
toast.BorderSizePixel = 0; toast.Parent = gui
Instance.new("UICorner", toast).CornerRadius = UDim.new(0, 8)

local toastText = Instance.new("TextLabel")
toastText.Size = UDim2.new(1, -170, 1, 0); toastText.Position = UDim2.fromOffset(10, 0)
toastText.BackgroundTransparency = 1; toastText.Text = "SA-v36.3.0 init..."
toastText.TextColor3 = Color3.fromRGB(223, 249, 107); toastText.Font = Enum.Font.GothamBold
toastText.TextSize = 11; toastText.TextWrapped = true
toastText.TextXAlignment = Enum.TextXAlignment.Left; toastText.Parent = toast

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(30, 30); closeBtn.Position = UDim2.new(1, -38, 0, 6)
closeBtn.BackgroundColor3 = Color3.fromRGB(40, 20, 26); closeBtn.BorderSizePixel = 0
closeBtn.Text = "X"; closeBtn.TextColor3 = Color3.fromRGB(255, 100, 100)
closeBtn.Font = Enum.Font.GothamBold; closeBtn.TextSize = 14
closeBtn.AutoButtonColor = false; closeBtn.Parent = toast
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 6)

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.fromOffset(64, 30); toggleBtn.Position = UDim2.new(1, -104, 0, 6)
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
-- INPUT
-- ============================================================
local lmbHeld = false
local lastClickAt = 0
track(UIS.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
       or input.UserInputType == Enum.UserInputType.Touch then
        lmbHeld = true
        lastClickAt = os.clock()
    end
end))
track(UIS.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
       or input.UserInputType == Enum.UserInputType.Touch then
        lmbHeld = false
    end
end))

-- ============================================================
-- Helpers
-- ============================================================
local function isInAir()
    local char = plr.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    return hum ~= nil and hum.FloorMaterial == Enum.Material.Air
end

local function getCam() return WS.CurrentCamera end

local function isVisible(fromPos, targetPart)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local filter = {}
    if plr.Character then filter[#filter + 1] = plr.Character end
    if targetPart.Parent then filter[#filter + 1] = targetPart.Parent end
    params.FilterDescendantsInstances = filter
    return WS:Raycast(fromPos, targetPart.Position - fromPos, params) == nil
end

local function getHitHead(char)
    -- RRHitHead is the real head hitbox part (0.7 x 0.8 x 0.7).
    local h = char:FindFirstChild("RRHitHead", true)
    if h and h:IsA("BasePart") then return h end
    return nil
end

local function getTargetPart(char)
    local hitHead = getHitHead(char)
    if hitHead then return hitHead end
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
    local hitHead = getHitHead(char)
    if hitHead then return hitHead.Position end
    return getHeadPosition(char) or part.Position
end

local function getClosestTarget()
    local cam = getCam(); if not cam then return nil end
    local vp = cam.ViewportSize; local center = Vector2.new(vp.X / 2, vp.Y / 2)
    local myPos = cam.CFrame.Position
    local best, bestDist = nil, CFG.fov

    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= plr then
            local char = p.Character
            if char then
                local hum = char:FindFirstChildOfClass("Humanoid")
                if hum and hum.Health > 0 and char:GetAttribute("RRState") ~= "Dead" then
                    local part = getTargetPart(char)
                    if part then
                        local aimPos = getAimPos(char, part)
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
-- UNIFIED SNAP STATE + ANTI-RECOIL
-- ============================================================
local snapState = { active = false, savedCF = nil, yawT = 0, pitchT = 0 }
local stats     = { snaps = 0, cas = 0, target = "-", air = false, hits = 0, heads = 0, kills = 0, lastHit = "-",
                    recY = 0, recP = 0, errY = 0, errP = 0, evt = "-" }

-- Hit feedback: listen to the same Combat remote the game uses (no hooks).
local RS = game:GetService("ReplicatedStorage")
local weapons = RS:FindFirstChild("RobRushWeapons")
local combatRemote = weapons and weapons:FindFirstChild("Combat")
if combatRemote and combatRemote:IsA("RemoteEvent") then
    track(combatRemote.OnClientEvent:Connect(function(action, victim, dmg, pos, part, shooter, a6, a7, a8)
        stats.evt = tostring(action)
        if action == "hit" and (shooter == plr or shooter == plr.Character) then
            stats.hits = stats.hits + 1
            stats.lastHit = tostring(part) .. ":" .. tostring(dmg)
            if part == "head" then stats.heads = stats.heads + 1 end
            if a8 == true then stats.kills = stats.kills + 1 end
        end
    end))
else
    stats.lastHit = "no remote"
end

local function yawPitchOf(look)
    return math.atan2(-look.X, -look.Z), math.asin(math.clamp(look.Y, -1, 1))
end

local function wrapAngle(a)
    return (a + math.pi) % (2 * math.pi) - math.pi
end

-- The game (RRCombat, Camera+1) turns the camera by the recoil delta R AFTER our
-- snap (Camera+0.5/+0.9), right before it fires. We measure R every frame from
-- the camera rotation between Camera+0.95 and Camera+1.5, then pre-rotate the
-- next snap by the predicted R, so "snap + game recoil" lands on the target.
local rec = {
    comp = Vector2.zero,   -- rotation added to the snap: (yaw, pitch) in rad
    lastR = Vector2.zero,  -- measured recoil delta of the last frame
    prevR = Vector2.zero,
    preYaw = 0, prePitch = 0, hasPre = false,
}

local function predictRecoil()
    if not CFG.antiRecoil then return Vector2.zero end
    local x = rec.lastR.X + (rec.lastR.X - rec.prevR.X)
    local y = rec.lastR.Y + (rec.lastR.Y - rec.prevR.Y)
    return Vector2.new(math.clamp(x, -0.25, 0.25), math.clamp(y, -0.25, 0.25))
end

local function snapToTarget(t)
    local cam = getCam(); if not cam then return end
    if not snapState.active then
        snapState.savedCF = cam.CFrame
        snapState.active  = true
        rec.comp = predictRecoil()
    end
    local pos = snapState.savedCF.Position
    local d = t.aimPos - pos
    if d.Magnitude < 1e-4 then return end
    local yawT   = math.atan2(-d.X, -d.Z)
    local pitchT = math.asin(math.clamp(d.Unit.Y, -1, 1))
    snapState.yawT, snapState.pitchT = yawT, pitchT
    local cy = yawT + rec.comp.X
    local cp = math.clamp(pitchT + rec.comp.Y, -1.39, 1.39)
    cam.CFrame = CFrame.new(pos) * CFrame.Angles(0, cy, 0) * CFrame.Angles(cp, 0, 0)
end

local function restoreCamera()
    local cam = getCam(); if not cam then return end
    if snapState.active and snapState.savedCF then
        cam.CFrame = snapState.savedCF
    end
    snapState.active  = false
    snapState.savedCF = nil
end

-- ============================================================
-- RENDER-STEP SNAP
-- ============================================================
-- Keep the snap alive for a short window after each click, so taps fired
-- on the next frame still read the aimed camera.
local function snapWanted()
    return lmbHeld or (os.clock() - lastClickAt) < 0.12
end

local function snapEarly()
    if not CFG.enabled or not snapWanted() then return end
    local t = getClosestTarget(); if not t then return end
    local cam = getCam(); if not cam then return end
    -- The default camera has already set cam.CFrame this frame (Camera priority):
    -- keep it as the snap base and as the camera to restore later.
    snapState.savedCF = cam.CFrame
    snapToTarget(t)
    stats.snaps  = stats.snaps + 1
    stats.target = t.char.Name
end

local function snapLate()
    if not CFG.enabled or not snapWanted() or not snapState.active then return end
    local t = getClosestTarget(); if not t then return end
    snapToTarget(t)
    stats.target = t.char.Name
end

local function preMeasure()
    local cam = getCam(); if not cam then rec.hasPre = false; return end
    rec.preYaw, rec.prePitch = yawPitchOf(cam.CFrame.LookVector)
    rec.hasPre = true
end

local function measureRecoil()
    local cam = getCam(); if not cam or not rec.hasPre then return end
    local y, p = yawPitchOf(cam.CFrame.LookVector)
    -- Game rotation between our snap and the shot: yaw -= R.x, pitch -= R.y.
    local R = Vector2.new(-wrapAngle(y - rec.preYaw), -(p - rec.prePitch))
    rec.prevR = rec.lastR
    rec.lastR = R
    if snapState.active then
        rec.comp = predictRecoil()
        stats.recY, stats.recP = rec.comp.X, rec.comp.Y
        stats.errY = wrapAngle(y - snapState.yawT)
        stats.errP = p - snapState.pitchT
    end
end

RunSrv:BindToRenderStep("SA_V36_PRE1", Enum.RenderPriority.Camera.Value + 0.5, snapEarly)
RunSrv:BindToRenderStep("SA_V36_PRE2", Enum.RenderPriority.Camera.Value + 0.9, snapLate)
RunSrv:BindToRenderStep("SA_V36_PRE3", Enum.RenderPriority.Camera.Value + 0.95, preMeasure)
RunSrv:BindToRenderStep("SA_V36_REC",  Enum.RenderPriority.Camera.Value + 1.5, measureRecoil)
RunSrv:BindToRenderStep("SA_V36_POST1", Enum.RenderPriority.Last.Value - 2, restoreCamera)
RunSrv:BindToRenderStep("SA_V36_POST2", Enum.RenderPriority.Last.Value - 1, restoreCamera)

setAimHold(CFG.enabled)

-- ============================================================
-- CAS (семи-авто)
-- ============================================================
local okCAS = pcall(function()
    CAS:BindActionAtPriority("SA_V36_SNAP", function(_, inputState)
        if inputState ~= Enum.UserInputState.Begin then
            return Enum.ContextActionResult.Pass
        end
        if not CFG.enabled then return Enum.ContextActionResult.Pass end
        local t = getClosestTarget(); if not t then return Enum.ContextActionResult.Pass end
        snapToTarget(t)
        stats.cas    = stats.cas + 1
        stats.target = t.char.Name
        return Enum.ContextActionResult.Pass
    end, false, 3000, Enum.UserInputType.MouseButton1, Enum.UserInputType.Touch)
end)
print("[SA-v36.3.0] CAS:", okCAS)

-- ============================================================
-- BUTTONS
-- ============================================================
toggleBtn.MouseButton1Click:Connect(function()
    CFG.enabled = not CFG.enabled
    setAimHold(CFG.enabled)
    toggleBtn.Text = CFG.enabled and "ON" or "OFF"
    toggleBtn.BackgroundColor3 = CFG.enabled
        and Color3.fromRGB(28, 60, 30) or Color3.fromRGB(60, 28, 28)
    toggleBtn.TextColor3 = CFG.enabled
        and Color3.fromRGB(160, 255, 160) or Color3.fromRGB(255, 160, 160)
end)

-- Full close: removes camera snap, CAS action, render steps, all events and the GUI.
local function shutdown()
    if not gui then return end
    CFG.enabled = false
    pcall(setAimHold, false)
    pcall(restoreCamera)
    pcall(function() CAS:UnbindAction("SA_V36_SNAP") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_PRE1") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_PRE2") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_PRE3") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_REC") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_POST1") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_POST2") end)
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    conns = {}
    local g = gui
    gui = nil
    pcall(function() g:Destroy() end)
    if prevEnv and prevEnv.__zenSilentV36Close == shutdown then prevEnv.__zenSilentV36Close = nil end
    print("[SA-v36.3.0] closed")
end
closeBtn.MouseButton1Click:Connect(shutdown)
if prevEnv then prevEnv.__zenSilentV36Close = shutdown end
track(UIS.InputBegan:Connect(function(input, gp)
    if gp or input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    if input.KeyCode == Enum.KeyCode.J then shutdown() end
end))

-- ============================================================
-- MAIN LOOP (UI + линия)
-- ============================================================
local lastT = 0
track(RunSrv.RenderStepped:Connect(function()
    if not gui or not gui.Parent then return end
    local cam = getCam(); if not cam then return end
    local vp = cam.ViewportSize
    local center = Vector2.new(vp.X / 2, vp.Y / 2)

    local air = isInAir()
    stats.air = air

    fovCircle.Size = UDim2.fromOffset(CFG.fov * 2, CFG.fov * 2)
    fovCircle.Position = UDim2.fromOffset(center.X, center.Y)

    local t = getClosestTarget()
    if t then
        local lineColor = air and Color3.fromRGB(255, 140, 60) or Color3.fromRGB(255, 80, 80)
        fovStroke.Color = lineColor
        dotStroke.Color = Color3.fromRGB(0, 0, 0)
        stats.target = t.char.Name

        if CFG.enabled then
            local sp, onScreen = cam:WorldToViewportPoint(t.aimPos)
            if onScreen and sp.Z > 0 then
                local dx = sp.X - center.X
                local dy = sp.Y - center.Y
                local length = math.sqrt(dx * dx + dy * dy)
                local midX = (center.X + sp.X) / 2
                local midY = (center.Y + sp.Y) / 2

                targetLine.Visible = true
                targetLine.BackgroundColor3 = lineColor
                targetLine.Position = UDim2.fromOffset(midX, midY)
                targetLine.Size = UDim2.fromOffset(math.max(length, 1), 2)
                targetLine.Rotation = math.deg(math.atan2(dy, dx))
            else
                targetLine.Visible = false
            end
        else
            targetLine.Visible = false
        end
    else
        fovStroke.Color = Color3.fromRGB(223, 249, 107)
        dotStroke.Color = Color3.fromRGB(0, 0, 0)
        targetLine.Visible = false
    end

    local now = os.clock()
    if now - lastT > 0.15 then
        lastT = now
        toastText.Text = string.format(
            "v36.3.0 | snap:%d cas:%d | hit:%d h:%d k:%d | rec:%.1f/%.1f mrad | LMB:%s | T:%s | %s",
            stats.snaps, stats.cas, stats.hits, stats.heads, stats.kills,
            stats.recY * 1000, stats.recP * 1000,
            lmbHeld and "1" or "0", stats.target,
            CFG.enabled and "ON" or "OFF"
        )
    end
end))

print("[SA-v36.3.0] READY. Camera snap + anti-recoil + hold aim. X or J = full close.")
