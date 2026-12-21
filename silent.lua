-- ============================================================
-- Silent Aim v36.6.0 — hit-accurate, no camera drift, no screen jerk
-- Base: v36.5.2 (all headshots, camera stayed put)
-- + anti-recoil screen lock (only the screen part): while firing, the
--   camera rotation and FOV are held at the values from the trigger press,
--   so recoil roll and the FOV kick can not jerk the screen.
-- ============================================================
local CURRENT_VERSION = "36.6.0"
print("[SA-v" .. CURRENT_VERSION .. "] ==== LOAD ====")

local Players = game:GetService("Players")
local UIS     = game:GetService("UserInputService")
local CAS     = game:GetService("ContextActionService")
local RunSrv  = game:GetService("RunService")
local VIM     = game:GetService("VirtualInputManager")
local WS      = workspace
local plr     = Players.LocalPlayer
local pg      = plr:WaitForChild("PlayerGui")

-- Close the previous copy.
local prevEnv = getgenv and getgenv() or nil
if prevEnv and type(prevEnv.__zenSilentV36Close) == "function" then
    pcall(prevEnv.__zenSilentV36Close)
end
for _, old in ipairs(pg:GetChildren()) do
    if old.Name == "SA_V36" then pcall(function() old:Destroy() end) end
end

local CFG = {
    enabled    = true,
    fov        = 300,
    distance   = 1000,
    part       = "Head",
    holdAim    = true,
    fireWindow = 0.08,  -- window after a click (sec)
    lockScreen = true,  -- anti-recoil: hold camera rotation + FOV while firing
}

-- ============================================================
-- AIM HOLD (RMB reduces the game's spread)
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
toast.Size = UDim2.fromOffset(840, 76); toast.Position = UDim2.new(0.5, -420, 0, 20)
toast.BackgroundColor3 = Color3.fromRGB(15, 18, 30); toast.BackgroundTransparency = 0.06
toast.BorderSizePixel = 0; toast.Parent = gui
Instance.new("UICorner", toast).CornerRadius = UDim.new(0, 8)

local toastText = Instance.new("TextLabel")
toastText.Size = UDim2.new(1, -170, 1, 0); toastText.Position = UDim2.fromOffset(10, 0)
toastText.BackgroundTransparency = 1
toastText.Text = "SA-v" .. CURRENT_VERSION .. " init..."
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
-- STATE
-- ============================================================
local lmbHeld     = false
local lastClickAt = 0

local stats = {
    snaps = 0, cas = 0, target = "-", air = false,
    hits = 0, heads = 0, kills = 0, lastHit = "-", lock = 0,
}

-- ============================================================
-- HELPERS
-- ============================================================
local function isInAir()
    local char = plr.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    return hum ~= nil and hum.FloorMaterial == Enum.Material.Air
end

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
-- PER-FRAME SILENT SNAP + ANTI-RECOIL SCREEN LOCK
-- ============================================================
local frameSnap = {
    savedCF     = nil,
    savedFov    = nil,
    active      = false,
    snappedTo   = nil,
    seriesStart = false,
}

local function snapWanted()
    return lmbHeld or (os.clock() - lastClickAt) < CFG.fireWindow
end

local function beginSeries(cam)
    if not frameSnap.seriesStart then
        frameSnap.savedCF     = cam.CFrame
        frameSnap.savedFov    = cam.FieldOfView
        frameSnap.seriesStart = true
    end
end

local function preSnap()
    if not CFG.enabled then return end
    if not snapWanted() then
        frameSnap.seriesStart = false
        return
    end

    local cam = getCam(); if not cam then return end
    local t = getClosestTarget(); if not t then return end

    beginSeries(cam)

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
        frameSnap.savedFov  = nil
        frameSnap.snappedTo = nil
        return
    end

    if frameSnap.active and frameSnap.savedCF then
        if CFG.lockScreen then
            -- Anti-recoil (screen only): the game turned the camera by recoil
            -- and changed FOV at Camera+1. Put back the pre-fire rotation and
            -- FOV, keep the real camera position so walking stays smooth.
            local cur = cam.CFrame
            local savedRot = frameSnap.savedCF - frameSnap.savedCF.Position
            cam.CFrame = CFrame.new(cur.Position) * savedRot
            if frameSnap.savedFov then
                cam.FieldOfView = frameSnap.savedFov
            end
            stats.lock = stats.lock + 1
        else
            local cur = cam.CFrame
            local savedRot = frameSnap.savedCF - frameSnap.savedCF.Position
            cam.CFrame = CFrame.new(cur.Position) * savedRot
        end
    end

    frameSnap.active    = false
    frameSnap.snappedTo = nil
end

RunSrv:BindToRenderStep("SA_V36_PRE1",  Enum.RenderPriority.Camera.Value - 1,  preSnap)
RunSrv:BindToRenderStep("SA_V36_PRE2",  Enum.RenderPriority.Camera.Value + 0.5, preSnap)
RunSrv:BindToRenderStep("SA_V36_POST1", Enum.RenderPriority.Last.Value - 2,     postSnap)
RunSrv:BindToRenderStep("SA_V36_POST2", Enum.RenderPriority.Last.Value - 1,     postSnap)

setAimHold(CFG.enabled)

-- ============================================================
-- INPUT
-- ============================================================
track(UIS.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
       or input.UserInputType == Enum.UserInputType.Touch then
        lmbHeld = true
        lastClickAt = os.clock()
        local cam = getCam()
        if cam then beginSeries(cam) end
    end
end))

track(UIS.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
       or input.UserInputType == Enum.UserInputType.Touch then
        lmbHeld = false
        frameSnap.seriesStart = false
        frameSnap.savedCF     = nil
        frameSnap.savedFov    = nil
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

        local cam = getCam()
        local t = getClosestTarget()
        if cam and t then
            beginSeries(cam)
            frameSnap.active = true
            cam.CFrame = CFrame.new(cam.CFrame.Position, t.aimPos)
            frameSnap.snappedTo = t.aimPos
            stats.cas = stats.cas + 1
        end
        return Enum.ContextActionResult.Pass
    end, false, 3000, Enum.UserInputType.MouseButton1, Enum.UserInputType.Touch)
end)
print("[SA-v" .. CURRENT_VERSION .. "] CAS:", okCAS)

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

local function shutdown()
    if not gui then return end
    CFG.enabled = false
    pcall(setAimHold, false)
    pcall(function() CAS:UnbindAction("SA_V36_SNAP") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_PRE1") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_PRE2") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_POST1") end)
    pcall(function() RunSrv:UnbindFromRenderStep("SA_V36_POST2") end)
    frameSnap.active      = false
    frameSnap.savedCF     = nil
    frameSnap.savedFov    = nil
    frameSnap.snappedTo   = nil
    frameSnap.seriesStart = false
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    conns = {}
    local g = gui
    gui = nil
    pcall(function() g:Destroy() end)
    if prevEnv and prevEnv.__zenSilentV36Close == shutdown then
        prevEnv.__zenSilentV36Close = nil
    end
    print("[SA-v" .. CURRENT_VERSION .. "] closed")
end
closeBtn.MouseButton1Click:Connect(shutdown)
if prevEnv then prevEnv.__zenSilentV36Close = shutdown end
track(UIS.InputBegan:Connect(function(input, gp)
    if gp or input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    if input.KeyCode == Enum.KeyCode.J then shutdown() end
end))

-- ============================================================
-- MAIN LOOP (UI + line)
-- ============================================================
local lastT = 0
track(RunSrv.RenderStepped:Connect(function()
    if not gui or not gui.Parent then return end
    local cam = getCam(); if not cam then return end
    local vp = cam.ViewportSize
    local center = Vector2.new(vp.X / 2, vp.Y / 2)

    stats.air = isInAir()

    fovCircle.Size = UDim2.fromOffset(CFG.fov * 2, CFG.fov * 2)
    fovCircle.Position = UDim2.fromOffset(center.X, center.Y)

    local t = getClosestTarget()
    if t then
        local lineColor = stats.air
            and Color3.fromRGB(255, 140, 60)
            or  Color3.fromRGB(255, 80, 80)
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
            "v%s | snaps:%d cas:%d lock:%d | hits:%d head:%d kill:%d (%s) | LMB:%s | Target:%s | %s",
            CURRENT_VERSION,
            stats.snaps, stats.cas, stats.lock,
            stats.hits, stats.heads, stats.kills, stats.lastHit,
            tostring(lmbHeld), stats.target,
            CFG.enabled and "ON" or "OFF"
        )
    end
end))

print("[SA-v" .. CURRENT_VERSION .. "] READY. Hit-accurate, no camera drift, no screen jerk on shot. X or J = full close.")
