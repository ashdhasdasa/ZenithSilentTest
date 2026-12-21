-- ============================================================
-- ZENITH SILENT AIM - standalone test for Rob Rush
-- Based on the first version that hit bullets (GunFeel.computeShot hook).
-- Keys:  F = Silent ON/OFF   H = auto-shoot   J = full close
--        [ = FOV smaller     ] = FOV bigger
-- ============================================================
local Players = game:GetService("Players")
local RunSrv = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("ReplicatedStorage")
local VIM = game:GetService("VirtualInputManager")
local plr = Players.LocalPlayer

local SIL = {
    enabled = true,
    autoShoot = false,
    fov = 180,
    distance = 1000,
    hitChance = 100,
    ignoreKnocked = true,
    wallCheck = false,
    hitPart = "Head", -- Head / Body
}

local unloaded = false
local conns = {}
local function track(c)
    conns[#conns + 1] = c
    return c
end

local RUN_TOKEN = {}
local stats = { calls = 0, redirected = 0, target = "-", hook = "waiting", nc = "off", lastClick = 0 }
local statusAcc = 0

local HEAD_PARTS = { "RRHitHead", "Head", "HumanoidRootPart", "RootPart" }
local BODY_PARTS = { "Hitbox_Chest", "UpperTorso", "Torso", "Hitbox_Belly", "LowerTorso", "HumanoidRootPart", "Head" }
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local function isKnocked(char)
    if not char then return false end
    local st = char:GetAttribute("RRState")
    if st == "Knocked" or st == "KO" or st == "Arrested" then return true end
    local layout = char:GetAttribute("RRLayout")
    if layout and tostring(layout):lower() == "crawl" then return true end
    local k1 = char:GetAttribute("KnockedBy")
    if k1 and tostring(k1) ~= "" then return true end
    local k2 = char:GetAttribute("KnockDir")
    if k2 and tostring(k2) ~= "" then return true end
    return false
end

local function pickPart(char, wantHead)
    local list = wantHead and HEAD_PARTS or BODY_PARTS
    for _, name in ipairs(list) do
        local p = char:FindFirstChild(name)
        if p and p:IsA("BasePart") then return p end
    end
    return nil
end

local function hasLineOfSight(fromPos, part, char)
    local myChar = plr.Character
    rayParams.FilterDescendantsInstances = myChar and { myChar } or {}
    local res = Workspace:Raycast(fromPos, part.Position - fromPos, rayParams)
    if not res then return true end
    return res.Instance == part or res.Instance:IsDescendantOf(char)
end

-- Closest player to the crosshair inside the silent FOV.
local function findTarget(origin, maxDist)
    local camera = Workspace.CurrentCamera
    if not camera or not origin then return nil end
    local vp = camera.ViewportSize
    local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    local wantHead = (SIL.hitPart ~= "Body")
    local best, bestScore = nil, math.huge
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= plr then
            local char = p.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if char and hum and hum.Health > 0 and not hum.SeatPart then
                local skip = false
                if SIL.ignoreKnocked and isKnocked(char) then skip = true end
                if not skip then
                    local part = pickPart(char, wantHead)
                    if part and part.Parent then
                        local pos = part.Position
                        local dist = (pos - origin).Magnitude
                        if dist > 0.1 and dist <= maxDist then
                            local sp, on = camera:WorldToViewportPoint(pos)
                            if on and sp.Z > 0 then
                                local sd = (Vector2.new(sp.X, sp.Y) - center).Magnitude
                                if sd <= SIL.fov and sd < bestScore then
                                    if not SIL.wallCheck or hasLineOfSight(camera.CFrame.Position, part, char) then
                                        bestScore = sd
                                        best = { part = part, pos = pos, char = char, dist = dist, sd = sd }
                                    end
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

-- Called by the GunFeel.computeShot hook for every shot.
local function silentRedirect(res)
    if unloaded or not SIL.enabled then return end
    if type(res) ~= "table" then return end
    stats.calls = stats.calls + 1
    local origin = res.origin
    if typeof(origin) ~= "Vector3" then
        local camera = Workspace.CurrentCamera
        origin = camera and camera.CFrame.Position
    end
    if not origin then return end
    local range = tonumber(res.range) or 1000
    local maxDist = math.min(tonumber(SIL.distance) or 1000, range)
    local target = findTarget(origin, maxDist)
    if not target then return end
    if math.random(1, 100) > math.clamp(tonumber(SIL.hitChance) or 100, 0, 100) then return end
    local delta = target.pos - origin
    local dist = delta.Magnitude
    if dist < 0.05 then return end
    local aimDir = delta.Unit
    res.dir = aimDir
    res.spreadX = 0
    res.spreadY = 0
    if type(res.pellets) == "table" then
        for i = 1, #res.pellets do res.pellets[i] = aimDir end
    end
    if type(res.start) == "number" and dist <= res.start + 0.5 then res.start = 0 end
    stats.redirected = stats.redirected + 1
    stats.target = target.char.Name
end

-- ===== Hook: RobRushWeapons.GunFeel.computeShot =====
local hookedModule, hookedName = nil, nil
local restoreHook = nil
local nextTry = 0

local function getReg()
    local env = (getgenv and getgenv()) or nil
    if not env then return {} end
    local reg = env.__zenithSilent
    if type(reg) ~= "table" then
        reg = {}
        env.__zenithSilent = reg
    end
    return reg
end

local function installHook()
    local folder = RS:FindFirstChild("RobRushWeapons")
    local module = folder and folder:FindFirstChild("GunFeel")
    if not module then
        stats.hook = "GunFeel not found"
        return false
    end
    local ok, gunFeel = pcall(require, module)
    if not ok or type(gunFeel) ~= "table" then
        stats.hook = "GunFeel not loaded"
        return false
    end
    local name = nil
    if type(gunFeel.computeShot) == "function" then
        name = "computeShot"
    elseif type(gunFeel.castPellet) == "function" then
        name = "castPellet"
    end
    if not name then
        stats.hook = "computeShot not found"
        return false
    end

    local reg = getReg()
    local entry = reg[gunFeel]
    if entry and entry.owner == RUN_TOKEN and entry.fnName == name then
        hookedModule, hookedName = module, name
        stats.hook = "ready (hooked)"
        return true
    end
    if entry and entry.owner ~= RUN_TOKEN then
        if type(entry.restore) == "function" then pcall(entry.restore) end
        reg[gunFeel] = nil
        entry = nil
    end

    local orig = gunFeel[name]
    if type(orig) ~= "function" then
        stats.hook = "not a function"
        return false
    end

    local callOrig = orig
    local wrapped = function(...)
        local a, b, c = callOrig(...)
        if unloaded then return a, b, c end
        if type(a) == "table" then
            local okS, errS = pcall(silentRedirect, a)
            if not okS then stats.err = tostring(errS) end
        end
        return a, b, c
    end

    local mode = "table"
    if type(hookfunction) == "function" then
        local toHook = wrapped
        if type(newcclosure) == "function" then
            local okC, c = pcall(newcclosure, wrapped)
            if okC then toHook = c end
        end
        local okH, saved = pcall(hookfunction, orig, toHook)
        if okH and type(saved) == "function" then
            mode = "hookfunction"
            callOrig = saved
            restoreHook = function()
                if gunFeel[name] then pcall(hookfunction, gunFeel[name], saved) end
            end
        end
    end
    if mode == "table" then
        gunFeel[name] = wrapped
        restoreHook = function()
            if gunFeel[name] == wrapped then gunFeel[name] = orig end
        end
    end

    reg[gunFeel] = {
        old = orig, fn = wrapped, fnName = name, mode = mode,
        restore = restoreHook, owner = RUN_TOKEN,
    }
    hookedModule, hookedName = module, name
    stats.hook = "ready (hooked)"
    return true
end

local function stillHooked()
    if not hookedModule or not hookedName then return false end
    if not hookedModule.Parent then return false end
    local reg = getReg()
    for gf, entry in pairs(reg) do
        if entry.owner == RUN_TOKEN and entry.fnName == hookedName then
            return type(gf[hookedName]) == "function"
        end
    end
    return false
end

local function restoreGunFeelHook()
    if type(restoreHook) == "function" then pcall(restoreHook) end
    local env = getgenv and getgenv() or nil
    local reg = env and env.__zenithSilent
    if type(reg) == "table" then
        for gf, entry in pairs(reg) do
            if type(entry) == "table" and entry.owner == RUN_TOKEN then reg[gf] = nil end
        end
    end
    if env then env.__zenithSilent = nil end
    restoreHook, hookedModule, hookedName = nil, nil, nil
    stats.hook = "off"
end

track(RunSrv.Heartbeat:Connect(function()
    if unloaded or not SIL.enabled then return end
    local now = os.clock()
    if now < nextTry then return end
    nextTry = now + 1.5
    if not stillHooked() then pcall(installHook) end
end))

-- ===== Silent auto-shoot =====
local function canLocalFire()
    local char = plr.Character
    if not char or not char.Parent then return false end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 or hum.SeatPart then return false end
    if char:GetAttribute("RRState") or char:GetAttribute("RRCargo") or char:GetAttribute("RRReloading") then return false end
    if plr:GetAttribute("RRMenuOpen") or plr:GetAttribute("RRCityMapOpen") or plr:GetAttribute("RRGearBusy") then return false end
    if UIS:GetFocusedTextBox() then return false end
    local w = char:GetAttribute("Weapon") or "Fists"
    if w == "Fists" then return false end
    local slot = plr:GetAttribute("RRWeaponSlot")
    if slot == nil then
        if plr:GetAttribute("RREq_weapon_0") == w then
            slot = 0
        elseif plr:GetAttribute("RREq_weapon_1") == w then
            slot = 1
        end
    end
    local mag = 0
    if slot ~= nil then mag = tonumber(plr:GetAttribute("RRMag_" .. tostring(slot))) or 0 end
    return mag > 0
end

local function fireClick()
    if type(mouse1click) == "function" then
        if pcall(mouse1click) then return true end
    end
    local camera = Workspace.CurrentCamera
    local vp = camera and camera.ViewportSize or Vector2.new(768, 432)
    local x, y = vp.X * 0.5, vp.Y * 0.5
    local ok = pcall(function()
        VIM:SendMouseButtonEvent(x, y, 0, true, game, 0)
    end)
    task.delay(0.02, function()
        pcall(function()
            VIM:SendMouseButtonEvent(x, y, 0, false, game, 0)
        end)
    end)
    return ok
end

track(RunSrv.RenderStepped:Connect(function()
    if unloaded or not SIL.enabled or not SIL.autoShoot then return end
    local now = os.clock()
    if now - stats.lastClick < 0.12 then return end
    if not canLocalFire() then return end
    local camera = Workspace.CurrentCamera
    if not camera then return end
    local target = findTarget(camera.CFrame.Position, math.min(tonumber(SIL.distance) or 1000, 1000))
    if not target then return end
    stats.lastClick = now
    pcall(fireClick)
end))

-- ===== Full unload =====
local gui, lbl
local function unloadAll()
    if unloaded then return end
    unloaded = true
    SIL.enabled = false
    SIL.autoShoot = false
    pcall(restoreGunFeelHook)
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    conns = {}
    if gui then pcall(function() gui:Destroy() end) end
    gui, lbl = nil, nil
    local env = getgenv and getgenv() or nil
    if env and env.__zenSilentUnload == unloadAll then env.__zenSilentUnload = nil end
end
local env0 = getgenv and getgenv() or nil
if env0 then
    if type(env0.__zenSilentUnload) == "function" then pcall(env0.__zenSilentUnload) end
    env0.__zenSilentUnload = unloadAll
end

-- ===== Input =====
track(UIS.InputBegan:Connect(function(input, gp)
    if unloaded or gp then return end
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    local k = input.KeyCode
    if k == Enum.KeyCode.F then
        SIL.enabled = not SIL.enabled
        print("[ZenSilent] enabled =", SIL.enabled)

    elseif k == Enum.KeyCode.H then
        SIL.autoShoot = not SIL.autoShoot
        print("[ZenSilent] autoShoot =", SIL.autoShoot)
    elseif k == Enum.KeyCode.J then
        unloadAll()
        print("[ZenSilent] unloaded")
        return
    elseif k == Enum.KeyCode.LeftBracket then
        SIL.fov = math.max(40, SIL.fov - 20)
    elseif k == Enum.KeyCode.RightBracket then
        SIL.fov = math.min(800, SIL.fov + 20)
    end
end))

-- ===== FOV circle =====
local circle, dot
gui = Instance.new("ScreenGui")
gui.Name = "ZenithSilentTestGui"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.Parent = plr:WaitForChild("PlayerGui")

circle = Instance.new("Frame")
circle.AnchorPoint = Vector2.new(0.5, 0.5)
circle.Position = UDim2.new(0.5, 0, 0.5, 0)
circle.BackgroundTransparency = 1
circle.BorderSizePixel = 0
circle.Visible = false
circle.ZIndex = 9
circle.Parent = gui
local cc = Instance.new("UICorner")
cc.CornerRadius = UDim.new(1, 0)
cc.Parent = circle
local cs = Instance.new("UIStroke")
cs.Thickness = 2
cs.Color = Color3.fromRGB(255, 90, 200)
cs.Transparency = 0.25
cs.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
cs.Parent = circle

dot = Instance.new("Frame")
dot.AnchorPoint = Vector2.new(0.5, 0.5)
dot.Position = UDim2.new(0.5, 0, 0.5, 0)
dot.Size = UDim2.fromOffset(3, 3)
dot.BackgroundColor3 = Color3.fromRGB(255, 90, 200)
dot.BorderSizePixel = 0
dot.Visible = false
dot.ZIndex = 10
dot.Parent = gui
local dc = Instance.new("UICorner")
dc.CornerRadius = UDim.new(1, 0)
dc.Parent = dot

lbl = Instance.new("TextLabel")
lbl.Size = UDim2.fromOffset(560, 74)
lbl.Position = UDim2.fromOffset(10, 10)
lbl.BackgroundColor3 = Color3.fromRGB(10, 6, 20)
lbl.BackgroundTransparency = 0.25
lbl.BorderSizePixel = 0
lbl.TextColor3 = Color3.fromRGB(255, 120, 220)
lbl.Font = Enum.Font.Code
lbl.TextSize = 14
lbl.TextXAlignment = Enum.TextXAlignment.Left
lbl.TextYAlignment = Enum.TextYAlignment.Top
lbl.Text = "Silent test loading"
lbl.Parent = gui

task.spawn(function()
    while not unloaded do
        task.wait(0.25)
        if unloaded then break end
        local okFov, errFov = pcall(function()
            local show = SIL.enabled
            circle.Visible = show
            dot.Visible = show
            if show then
                local size = math.floor(math.clamp(SIL.fov, 40, 800) * 2)
                if circle.Size.X.Offset ~= size then
                    circle.Size = UDim2.fromOffset(size, size)
                end
            end
        end)
        local txt = "Silent: " .. (SIL.enabled and "ON" or "OFF") .. " fov " .. SIL.fov
            .. " | hook " .. tostring(stats.hook)
            .. "\nshots " .. stats.calls .. " redirected " .. stats.redirected
            .. " | target " .. tostring(stats.target)
            .. (stats.err and (" | ERR " .. stats.err) or "")
            .. (errFov and (" | fov " .. tostring(errFov)) or "")
        lbl.Text = txt
        if SIL.enabled then print("[ZenSilent] " .. txt:gsub("\n", " | ")) end
    end
end)
print("[ZenSilent] loaded. F = ON/OFF, H = auto-shoot, J = full close, [ ] = FOV")
