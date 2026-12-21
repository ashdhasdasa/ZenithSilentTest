-- ============================================================
-- Anti-Recoil v1.4.0 — Rob Rush
-- 1) Camera anchor: while LMB is held the camera rotation is taken from the
--    moment the trigger was pressed plus the mouse movement you make yourself.
--    Recoil can not move the view, and you can still aim while firing.
--    Mouse pixels -> radians factor is self-calibrated while you are not firing.
-- 2) GunFeel patches (if the module is reachable):
--    recoilStep -> 0, kickShot -> no-op, kickStep -> 0,0
--    computeShot -> spread 0, all pellets = camera LookVector (all bullets one point).
-- Keys: F = ON/OFF   J = full close
-- ============================================================
print("[AR-v1.4.0] ==== LOAD ====")

local Players = game:GetService("Players")
local UIS     = game:GetService("UserInputService")
local RunSrv  = game:GetService("RunService")
local plr     = Players.LocalPlayer
local pg      = plr:WaitForChild("PlayerGui")

-- Close a previous copy if it is still open.
local prevEnv = getgenv and getgenv() or nil
if prevEnv and type(prevEnv.__zenAntiRecoilClose) == "function" then
    pcall(prevEnv.__zenAntiRecoilClose)
end
for _, old in ipairs(pg:GetChildren()) do
    if old.Name == "AR_UI" then pcall(function() old:Destroy() end) end
end

local CFG = { enabled = true, fireButton = Enum.UserInputType.MouseButton1 }

-- ============================================================
-- UI
-- ============================================================
local gui = Instance.new("ScreenGui")
gui.Name = "AR_UI"; gui.ResetOnSpawn = false; gui.IgnoreGuiInset = true
gui.DisplayOrder = 9999; gui.Parent = pg

local toast = Instance.new("Frame")
toast.Size = UDim2.fromOffset(880, 40); toast.Position = UDim2.new(0.5, -440, 0, 20)
toast.BackgroundColor3 = Color3.fromRGB(15, 18, 30); toast.BackgroundTransparency = 0.06
toast.BorderSizePixel = 0; toast.Parent = gui
Instance.new("UICorner", toast).CornerRadius = UDim.new(0, 8)

local toastText = Instance.new("TextLabel")
toastText.Size = UDim2.new(1, -110, 1, 0); toastText.Position = UDim2.fromOffset(10, 0)
toastText.BackgroundTransparency = 1; toastText.Text = "AR-v1.4.0 init..."
toastText.TextColor3 = Color3.fromRGB(223, 249, 107); toastText.Font = Enum.Font.GothamBold
toastText.TextSize = 10; toastText.TextWrapped = true
toastText.TextXAlignment = Enum.TextXAlignment.Left; toastText.Parent = toast

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(30, 30); closeBtn.Position = UDim2.new(1, -38, 0, 5)
closeBtn.BackgroundColor3 = Color3.fromRGB(40, 20, 26); closeBtn.BorderSizePixel = 0
closeBtn.Text = "X"; closeBtn.TextColor3 = Color3.fromRGB(255, 100, 100)
closeBtn.Font = Enum.Font.GothamBold; closeBtn.TextSize = 14
closeBtn.AutoButtonColor = false; closeBtn.Parent = toast
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 6)

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.fromOffset(64, 30); toggleBtn.Position = UDim2.new(1, -104, 0, 5)
toggleBtn.BackgroundColor3 = Color3.fromRGB(28, 60, 30); toggleBtn.BorderSizePixel = 0
toggleBtn.Text = "ON"; toggleBtn.TextColor3 = Color3.fromRGB(160, 255, 160)
toggleBtn.Font = Enum.Font.GothamBold; toggleBtn.TextSize = 12
toggleBtn.AutoButtonColor = false; toggleBtn.Parent = toast
Instance.new("UICorner", toggleBtn).CornerRadius = UDim.new(0, 6)

local conns = {}
local function track(c) conns[#conns + 1] = c; return c end

-- ============================================================
-- CAMERA ANCHOR WITH FREE AIM (works without touching any game module)
-- ============================================================
-- While firing: camera rotation = anchor(at trigger press) + own mouse movement.
-- The game's recoil rotation is dropped. Factor pixels -> radians is measured
-- while not firing: game yaw/pitch change per mouse pixel.
local fire = { held = false, anchor = nil, yaw = 0, pitch = 0, basePitch = 0 }
local cal  = { yaw = 0.0045, pitch = 0.0045, n = 0 }
local prevAng = { yaw = nil, pitch = nil }
local mouseAcc = Vector2.zero
local stats = { cam = 0, rc = 0, ks = 0, step = 0, shots = 0, found = 0, scanned = 0, errs = 0 }

local function anglesOf(cf)
    local l = cf.LookVector
    return math.atan2(-l.X, -l.Z), math.asin(math.clamp(l.Y, -1, 1))
end

local function wrapPi(a)
    return (a + math.pi) % (2 * math.pi) - math.pi
end

local function setAnchor()
    local cam = workspace.CurrentCamera
    if cam and not fire.anchor then
        fire.anchor = cam.CFrame.Rotation
        fire.yaw = 0
        fire.pitch = 0
        local _, bp = anglesOf(cam.CFrame)
        fire.basePitch = bp
    end
end

track(UIS.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.UserInputType == CFG.fireButton then
        fire.held = true
        setAnchor()
    end
end))

track(UIS.InputEnded:Connect(function(input, gp)
    if input.UserInputType == CFG.fireButton then
        fire.held = false
        fire.anchor = nil
    end
end))

track(UIS.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement then
        mouseAcc += Vector2.new(input.Delta.X, input.Delta.Y)
    end
end))

track(RunSrv:BindToRenderStep("AR_CameraAnchor", Enum.RenderPriority.Last.Value, function()
    if not gui then
        pcall(function() RunSrv:UnbindFromRenderStep("AR_CameraAnchor") end)
        return
    end
    if not CFG.enabled then prevAng.yaw = nil; return end
    local cam = workspace.CurrentCamera
    if not cam then return end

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

-- ============================================================
-- PATCHES on the GunFeel module table (bonus: kills spread too)
-- ============================================================
local gun = { patches = {}, byTbl = {}, on = false, err = "wait" }

local function makeStubs(p)
    p.wrapper = {}
    if p.orig.recoilStep then
        p.wrapper.recoilStep = function(...)
            if gun.on and CFG.enabled then
                stats.rc = stats.rc + 1
                return Vector2.zero
            end
            return p.orig.recoilStep(...)
        end
    end
    if p.orig.kickShot then
        p.wrapper.kickShot = function(...)
            if gun.on and CFG.enabled then
                stats.ks = stats.ks + 1
                return
            end
            return p.orig.kickShot(...)
        end
    end
    if p.orig.kickStep then
        p.wrapper.kickStep = function(...)
            if gun.on and CFG.enabled then
                stats.step = stats.step + 1
                return 0, 0
            end
            return p.orig.kickStep(...)
        end
    end
    if p.orig.computeShot then
        p.wrapper.computeShot = function(wcfg, pos, crouch, camCF, aimed, filter)
            local res = p.orig.computeShot(wcfg, pos, crouch, camCF, aimed, filter)
            if gun.on and CFG.enabled and type(res) == "table" and camCF then
                stats.shots = stats.shots + 1
                local dir = camCF.LookVector
                if typeof(dir) == "Vector3" and dir.Magnitude > 0.001 then
                    res.dir = dir
                    res.spreadX = 0
                    res.spreadY = 0
                    if type(res.pellets) == "table" then
                        -- pairs(): shot patterns may have non-contiguous keys, #pellets misses them.
                        for k in pairs(res.pellets) do res.pellets[k] = dir end
                    end
                end
            end
            return res
        end
    end
end

local function wrapTable(tbl, label)
    if type(tbl) ~= "table" then return false end
    if gun.byTbl[tbl] then return true end
    local orig = {}
    local any = false
    for _, name in ipairs({ "recoilStep", "kickShot", "kickStep", "computeShot" }) do
        if type(tbl[name]) == "function" then orig[name] = tbl[name]; any = true end
    end
    if not any then return false end
    local p = { tbl = tbl, name = label, orig = orig }
    makeStubs(p)
    gun.byTbl[tbl] = p
    gun.patches[#gun.patches + 1] = p
    gun.on = true
    gun.err = "ok"
    print("[AR-v1.4.0] patched:", label)
    return true
end

local function applyPatches()
    for _, p in ipairs(gun.patches) do
        for name, w in pairs(p.wrapper) do
            if p.tbl[name] ~= w then p.tbl[name] = w end
        end
    end
end

local function restorePatches()
    gun.on = false
    for _, p in ipairs(gun.patches) do
        for name, orig in pairs(p.orig) do
            pcall(function() p.tbl[name] = orig end)
        end
    end
end

task.spawn(function()
    local RS = game:GetService("ReplicatedStorage")
    local ok, rw = pcall(function() return RS:WaitForChild("RobRushWeapons", 30) end)
    if not ok or not rw then
        gun.err = "no folder"
        print("[AR-v1.4.0] anti-recoil:", gun.err)
        return
    end
    local found, seen = {}, {}
    local function add(m)
        if m and not seen[m] then seen[m] = true; found[#found + 1] = m end
    end
    for _, d in ipairs(game:GetDescendants()) do
        if d:IsA("ModuleScript") and (d.Name == "GunFeel" or d.Name == "GunFeelClient") then add(d) end
    end
    for _, d in ipairs(rw:GetChildren()) do
        if d:IsA("ModuleScript") then add(d) end
    end
    stats.found = #found
    -- One thread per module: a module that yields on require can not block the rest.
    for _, m in ipairs(found) do
        task.spawn(function()
            local okR, res = pcall(require, m)
            if not okR then stats.errs = stats.errs + 1 end
            if okR then wrapTable(res, m:GetFullName()) end
            stats.scanned = stats.scanned + 1
            if stats.scanned >= stats.found and #gun.patches == 0 then
                gun.err = "no match"
                print("[AR-v1.4.0] anti-recoil:", gun.err, "modules:", stats.found, "errors:", stats.errs)
            end
        end)
    end
    if #found == 0 then
        gun.err = "no modules"
        print("[AR-v1.4.0] anti-recoil:", gun.err)
    end
end)

-- ============================================================
-- BUTTONS / KEYS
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
    if gun.on then
        if on then applyPatches() else restorePatches() end
    end
    refreshToggle()
end

toggleBtn.MouseButton1Click:Connect(function()
    setEnabled(not CFG.enabled)
end)

-- Full close: restores the original GunFeel functions, drops events and the GUI.
local function shutdown()
    if not gui then return end
    CFG.enabled = false
    restorePatches()
    pcall(function() RunSrv:UnbindFromRenderStep("AR_CameraAnchor") end)
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    conns = {}
    local g = gui
    gui = nil
    pcall(function() g:Destroy() end)
    if prevEnv and prevEnv.__zenAntiRecoilClose == shutdown then prevEnv.__zenAntiRecoilClose = nil end
    print("[AR-v1.4.0] closed")
end
closeBtn.MouseButton1Click:Connect(shutdown)
if prevEnv then prevEnv.__zenAntiRecoilClose = shutdown end

track(UIS.InputBegan:Connect(function(input, gp)
    if gp or input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    if input.KeyCode == Enum.KeyCode.J then
        shutdown()
    elseif input.KeyCode == Enum.KeyCode.F then
        setEnabled(not CFG.enabled)
    end
end))

-- ============================================================
-- MAIN LOOP (keep the override in place + panel + console)
-- ============================================================
local lastT = 0
track(RunSrv.RenderStepped:Connect(function()
    if not gui or not gui.Parent then return end
    if CFG.enabled then applyPatches() end
    local now = os.clock()
    if now - lastT > 0.5 then
        lastT = now
        toastText.Text = string.format(
            "v1.4.0 | anti-recoil:%s tbl:%d scan:%d/%d | cam:%d recoil:%d step:%d shot:%d kmul:%.4f cal:%d | %s",
            gun.err, #gun.patches, stats.scanned, stats.found,
            stats.cam, stats.rc, stats.step, stats.shots,
            cal.yaw, cal.n, CFG.enabled and "ON" or "OFF"
        )
        print("[AR-v1.4.0] " .. toastText.Text)
    end
end))

print("[AR-v1.4.0] READY. Camera anchor with free aim + no spread. F = ON/OFF, X or J = full close.")
