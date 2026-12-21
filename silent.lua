-- ============================================================
-- ZENITH SILENT AIM - standalone test for Rob Rush
-- Keys:  F = Silent ON/OFF   G = cycle method   H = auto-shoot
--        J = panic (all off)  [ = FOV smaller    ] = FOV bigger
-- ============================================================
local Players = game:GetService("Players")
local RunSrv = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("ReplicatedStorage")
local VIM = game:GetService("VirtualInputManager")
local plr = Players.LocalPlayer

local CFG = {
    enabled = true,
    autoShoot = false,
    method = "All", -- All / Hook / Camera / Remote / Raycast
    fov = 300,
    distance = 1000,
    hitPart = "Head", -- Head / Body
    ignoreKnocked = true,
    wallCheck = false,
}
local METHODS = { "All", "Hook", "Camera", "Remote", "Raycast" }
local stats = {
    calls = 0, hook = 0, snaps = 0, remote = 0, ray = 0,
    target = "-", nc = "off", err = "-", lastRem = "-", lastRay = "-",
}

local unloaded = false
local conns = {}
local function track(c)
    table.insert(conns, c)
    return c
end

local function methodOn(name)
    return CFG.method == "All" or CFG.method == name
end

local HEAD_PARTS = { "RRHitHead", "Head", "HumanoidRootPart", "RootPart" }
local BODY_PARTS = { "Hitbox_Chest", "UpperTorso", "Torso", "Hitbox_Belly", "LowerTorso", "HumanoidRootPart", "Head" }
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local function isKnocked(char)
    local st = char:GetAttribute("RRState")
    if st == "Knocked" or st == "KO" or st == "Arrested" then return true end
    local layout = char:GetAttribute("RRLayout")
    if layout and tostring(layout):lower() == "crawl" then return true end
    local k1 = char:GetAttribute("KnockedBy")
    if k1 and tostring(k1) ~= "" then return true end
    local k2 = char:GetAttribute("KnockDir")
    return k2 ~= nil and tostring(k2) ~= ""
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

-- Closest player to the crosshair inside the FOV.
local function findTarget(origin, maxDist)
    local camera = Workspace.CurrentCamera
    if not camera or not origin then return nil end
    local vp = camera.ViewportSize
    local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    local wantHead = (CFG.hitPart ~= "Body")
    local best, bestScore = nil, math.huge
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= plr then
            local char = p.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            if char and hum and hum.Health > 0 and not hum.SeatPart then
                if not (CFG.ignoreKnocked and isKnocked(char)) then
                    local part = pickPart(char, wantHead)
                    if part and part.Parent then
                        local pos = part.Position
                        local dist = (pos - origin).Magnitude
                        if dist > 0.1 and dist <= maxDist then
                            local sp, on = camera:WorldToViewportPoint(pos)
                            if on and sp.Z > 0 then
                                local sd = (Vector2.new(sp.X, sp.Y) - center).Magnitude
                                if sd <= CFG.fov and sd < bestScore then
                                    if not CFG.wallCheck or hasLineOfSight(camera.CFrame.Position, part, char) then
                                        bestScore = sd
                                        best = { part = part, pos = pos, char = char, dist = dist }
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

-- Target cache: one player scan per 50 ms for all callers.
local targetCache, targetCacheAt = nil, 0
local function cachedTarget(origin, maxDist)
    local now = os.clock()
    if (now - targetCacheAt) < 0.05 then
        if not targetCache then return nil end
        local part = targetCache.part
        if part and part.Parent then
            local pos = part.Position
            local dist = (pos - origin).Magnitude
            if dist > 0.1 and dist <= maxDist then
                return { part = part, pos = pos, char = targetCache.char, dist = dist }
            end
        end
        return nil
    end
    local t = findTarget(origin, maxDist)
    targetCacheAt = now
    targetCache = t and { part = t.part, char = t.char } or nil
    return t
end

local function aimAt(origin, maxDist)
    local target = cachedTarget(origin, maxDist)
    if not target then return nil, nil end
    local delta = target.pos - origin
    if delta.Magnitude < 0.05 then return nil, nil end
    return delta.Unit, target
end

-- ===== Firing state =====
local lmbHeld = false
local lastFireInput = 0
local lastClick = 0
local function isFiring()
    if lmbHeld or CFG.autoShoot then return true end
    return (os.clock() - lastFireInput) < 0.2
end

-- ===== Method: Hook (GunFeel.computeShot) =====
local ORIG_TOKEN = {}
local hooked = false
local function tryHookGunFeel()
    if hooked or type(hookfunction) ~= "function" then return end
    local folder = RS:FindFirstChild("RobRushWeapons")
    local module = folder and folder:FindFirstChild("GunFeel")
    if not module then return end
    local ok, gf = pcall(require, module)
    if not ok or type(gf) ~= "table" then return end
    local name = type(gf.computeShot) == "function" and "computeShot"
        or (type(gf.castPellet) == "function" and "castPellet" or nil)
    if not name then return end
    local reg = (getgenv and getgenv().__zenSilentHook) or nil
    if type(reg) == "table" and reg.gf == gf and reg.owner ~= ORIG_TOKEN and type(reg.restore) == "function" then
        pcall(reg.restore)
    end
    local orig = gf[name]
    local wrapped = function(...)
        local res = orig(...)
        if CFG.enabled and methodOn("Hook") and type(res) == "table" then
            local okS, errS = pcall(function()
                stats.calls = stats.calls + 1
                local origin = res.origin
                if typeof(origin) ~= "Vector3" then
                    local cam = Workspace.CurrentCamera
                    origin = cam and cam.CFrame.Position
                end
                if not origin then return end
                local range = tonumber(res.range) or 1000
                local maxDist = math.min(CFG.distance, range)
                local aimDir, target = aimAt(origin, maxDist)
                if not aimDir then return end
                res.dir = aimDir
                res.spreadX = 0
                res.spreadY = 0
                if type(res.pellets) == "table" then
                    for i = 1, #res.pellets do res.pellets[i] = aimDir end
                end
                if type(res.start) == "number" and (target.pos - origin).Magnitude <= res.start + 0.5 then
                    res.start = 0
                end
                stats.hook = stats.hook + 1
                stats.target = target.char.Name
            end)
            if not okS then stats.err = "hook: " .. tostring(errS) end
        end
        return res
    end
    local toHook = wrapped
    if type(newcclosure) == "function" then
        local okC, c = pcall(newcclosure, wrapped)
        if okC then toHook = c end
    end
    local okH, saved = pcall(hookfunction, orig, toHook)
    if okH then
        hooked = true
        local regTbl = getgenv and getgenv() or nil
        if regTbl then
            regTbl.__zenSilentHook = {
                gf = gf, owner = ORIG_TOKEN,
                restore = function()
                    if gf[name] then pcall(hookfunction, gf[name], saved) end
                end,
            }
        end
    end
end

-- ===== Method: Camera snap =====
local snapRealCF, snapPending = nil, false
local function restoreCamera()
    local cam = Workspace.CurrentCamera
    if snapPending and cam and snapRealCF then cam.CFrame = snapRealCF end
    snapPending = false
end
local function snapFrame()
    local cam = Workspace.CurrentCamera
    if not cam then return end
    snapRealCF = cam.CFrame
    snapPending = false
    if not CFG.enabled or not methodOn("Camera") or not isFiring() then return end
    local target = cachedTarget(snapRealCF.Position, math.min(CFG.distance, 1000))
    if not target then return end
    cam.CFrame = CFrame.new(snapRealCF.Position, target.pos)
    snapPending = true
    stats.snaps = stats.snaps + 1
    stats.target = target.char.Name
end

-- ===== Methods: Remote / Raycast (namecall hook) =====
local GUN_WORDS = {
    "shoot", "fire", "shot", "bullet", "gun", "blast", "pellet", "combat",
    "hit", "weapon", "damage", "attack", "ray", "trigger", "muzzle", "reload",
}
local function isGunRemote(name)
    local n = tostring(name):lower()
    for _, w in ipairs(GUN_WORDS) do
        if n:find(w, 1, true) then return true end
    end
    return false
end
local namecallActive = false
local oldNamecall, myNamecall, hookMt = nil, nil, nil
local MT_KEY = "__zenSilentMT"

local function restoreOldMT()
    local env = getgenv and getgenv() or nil
    local e = env and env[MT_KEY]
    if type(e) == "table" and type(e.restore) == "function" then pcall(e.restore) end
    if env then env[MT_KEY] = nil end
end

local function installNamecall()
    if type(getrawmetatable) ~= "function" or type(setreadonly) ~= "function"
        or type(getnamecallmethod) ~= "function" then
        stats.nc = "off"
        return false
    end
    restoreOldMT()
    hookMt = getrawmetatable(game)
    oldNamecall = hookMt.__namecall
    if type(oldNamecall) ~= "function" then
        stats.nc = "off"
        return false
    end
    myNamecall = function(self, ...)
        local method = getnamecallmethod()
        if method == "FireServer" or method == "InvokeServer" then
            local okN, nm = pcall(function() return self.Name end)
            if okN then stats.lastRem = tostring(nm) end
            if CFG.enabled and methodOn("Remote") and isFiring() and okN and isGunRemote(nm) then
                local okR, isRem = pcall(function()
                    return typeof(self) == "Instance" and (self:IsA("RemoteEvent") or self:IsA("RemoteFunction"))
                end)
                if okR and isRem then
                    local n = select("#", ...)
                    local args = { ... }
                    local origin = nil
                    for i = 1, n do
                        local v = args[i]
                        if typeof(v) == "Vector3" and v.Magnitude > 5 then origin = v break end
                    end
                    origin = origin or (Workspace.CurrentCamera and Workspace.CurrentCamera.CFrame.Position)
                    local aimDir, tgt = nil, nil
                    if origin then aimDir, tgt = aimAt(origin, CFG.distance) end
                    if aimDir then
                        local changed = false
                        for i = 1, n do
                            local v = args[i]
                            if typeof(v) == "Vector3" then
                                local m = v.Magnitude
                                if m > 0.9 and m < 1.1 then
                                    args[i] = aimDir
                                    changed = true
                                elseif origin and (v - origin).Magnitude < 0.01 and i < n and typeof(args[i + 1]) == "Vector3" then
                                    local dm = args[i + 1].Magnitude
                                    if dm > 5 and dm < 5000 then
                                        args[i + 1] = aimDir * dm
                                        changed = true
                                    end
                                end
                            end
                        end
                        if changed then
                            stats.remote = stats.remote + 1
                            stats.target = tgt and tgt.char.Name or "-"
                            return oldNamecall(self, table.unpack(args, 1, n))
                        end
                    end
                end
            end
        elseif method == "Raycast" then
            if CFG.enabled and methodOn("Raycast") and isFiring() and self == Workspace then
                local origin, direction, params = ...
                if typeof(origin) == "Vector3" and typeof(direction) == "Vector3" then
                    local m = direction.Magnitude
                    if stats.lastRay == "-" and m >= 20 and m <= 5000 then stats.lastRay = tostring(math.floor(m)) end
                    if m >= 20 and m <= 5000 then
                        local aimDir, target = aimAt(origin, math.min(m, CFG.distance))
                        if aimDir then
                            stats.ray = stats.ray + 1
                            stats.target = target.char.Name
                            return oldNamecall(self, origin, aimDir * m, params, select(4, ...))
                        end
                    end
                end
            end
        end
        return oldNamecall(self, ...)
    end
    local toHook = myNamecall
    if type(newcclosure) == "function" then
        local okC, c = pcall(newcclosure, myNamecall)
        if okC then toHook = c end
    end
    setreadonly(hookMt, false)
    hookMt.__namecall = toHook
    setreadonly(hookMt, true)
    namecallActive = true
    stats.nc = "on"
    local env = getgenv and getgenv() or nil
    if env then
        local mt, mine = hookMt, toHook
        env[MT_KEY] = {
            restore = function()
                pcall(function()
                    setreadonly(mt, false)
                    if mt.__namecall == mine then mt.__namecall = oldNamecall end
                    setreadonly(mt, true)
                end)
            end,
        }
    end
    return true
end

local function removeNamecall()
    if namecallActive then
        restoreOldMT()
        namecallActive = false
    end
    stats.nc = "off"
end

local function restoreGunFeelHook()
    local env = getgenv and getgenv() or nil
    local reg = env and env.__zenSilentHook
    if type(reg) == "table" and type(reg.restore) == "function" then pcall(reg.restore) end
    if env then env.__zenSilentHook = nil end
    hooked = false
end

-- The namecall hook slows every method call in the game, so keep it only
-- for the short window while firing.
local function syncNamecall()
    local firingNow = lmbHeld or CFG.autoShoot or (os.clock() - lastFireInput) < 0.5
    local want = CFG.enabled and firingNow and (methodOn("Remote") or methodOn("Raycast"))
    if want and not namecallActive then
        local okI, errI = pcall(installNamecall)
        if not okI then stats.nc = "off" stats.err = "nc: " .. tostring(errI) end
    elseif not want and namecallActive then
        removeNamecall()
    end
end
pcall(restoreOldMT)

local function snapTick()
    snapFrame()
    syncNamecall()
end
RunSrv:BindToRenderStep("ZenSilentSnap", Enum.RenderPriority.Camera.Value + 0.99, snapTick)
RunSrv:BindToRenderStep("ZenSilentSnapBack", Enum.RenderPriority.Camera.Value + 1.05, restoreCamera)

-- ===== Full unload: removes hooks, GUI, render steps and all connections =====
local gui, lbl, loopThread
local function unloadAll()
    if unloaded then return end
    unloaded = true
    CFG.enabled = false
    CFG.autoShoot = false
    lmbHeld = false
    pcall(removeNamecall)
    pcall(restoreGunFeelHook)
    pcall(restoreCamera)
    pcall(function() RunSrv:UnbindFromRenderStep("ZenSilentSnap") end)
    pcall(function() RunSrv:UnbindFromRenderStep("ZenSilentSnapBack") end)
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

-- ===== Auto-shoot =====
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
        if plr:GetAttribute("RREq_weapon_0") == w then slot = 0
        elseif plr:GetAttribute("RREq_weapon_1") == w then slot = 1 end
    end
    local mag = 0
    if slot ~= nil then mag = tonumber(plr:GetAttribute("RRMag_" .. tostring(slot))) or 0 end
    return mag > 0
end
local function fireClick()
    lastFireInput = os.clock()
    if type(mouse1click) == "function" then
        if pcall(mouse1click) then return true end
    end
    local cam = Workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(768, 432)
    local ok = pcall(function()
        VIM:SendMouseButtonEvent(vp.X * 0.5, vp.Y * 0.5, 0, true, game, 0)
    end)
    task.delay(0.02, function()
        pcall(function() VIM:SendMouseButtonEvent(vp.X * 0.5, vp.Y * 0.5, 0, false, game, 0) end)
    end)
    return ok
end
track(RunSrv.RenderStepped:Connect(function()
    if unloaded or not CFG.enabled or not CFG.autoShoot then return end
    local now = os.clock()
    if now - lastClick < 0.12 then return end
    if not canLocalFire() then return end
    local cam = Workspace.CurrentCamera
    if not cam then return end
    if not findTarget(cam.CFrame.Position, CFG.distance) then return end
    lastClick = now
    pcall(fireClick)
end))

-- ===== Input =====
track(UIS.InputBegan:Connect(function(input, gp)
    if unloaded then return end
    local t = input.UserInputType
    if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
        lmbHeld = true
        lastFireInput = os.clock()
        syncNamecall()
        return
    end
    if gp or t ~= Enum.UserInputType.Keyboard then return end
    local k = input.KeyCode
    if k == Enum.KeyCode.F then
        CFG.enabled = not CFG.enabled
        print("[ZenSilent] enabled =", CFG.enabled)
    elseif k == Enum.KeyCode.G then
        local idx = 1
        for i, m in ipairs(METHODS) do if m == CFG.method then idx = i break end end
        CFG.method = METHODS[(idx % #METHODS) + 1]
        print("[ZenSilent] method =", CFG.method)
    elseif k == Enum.KeyCode.H then
        CFG.autoShoot = not CFG.autoShoot
        print("[ZenSilent] autoShoot =", CFG.autoShoot)
    elseif k == Enum.KeyCode.J then
        unloadAll()
        print("[ZenSilent] unloaded")
        return
    elseif k == Enum.KeyCode.LeftBracket then
        CFG.fov = math.max(40, CFG.fov - 50)
    elseif k == Enum.KeyCode.RightBracket then
        CFG.fov = math.min(1000, CFG.fov + 50)
    end
end))
track(UIS.InputEnded:Connect(function(input)
    if unloaded then return end
    local t = input.UserInputType
    if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
        lmbHeld = false
        lastFireInput = os.clock()
        pcall(restoreCamera)
    end
end))

-- ===== Status panel + periodic console log =====
gui = Instance.new("ScreenGui")
gui.Name = "ZenithSilentTestGui"
gui.IgnoreGuiInset = true
gui.ResetOnSpawn = false
gui.Parent = plr:WaitForChild("PlayerGui")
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

loopThread = task.spawn(function()
    while not unloaded do
        task.wait(0.25)
        if unloaded then break end
        pcall(tryHookGunFeel)
        local txt = "Silent: " .. (CFG.enabled and "ON" or "OFF")
            .. " [" .. CFG.method .. "] fov " .. CFG.fov
            .. " | hook " .. (hooked and "on" or "off") .. " nc " .. stats.nc
            .. "\nh" .. stats.hook .. " c" .. stats.snaps .. " r" .. stats.remote .. " y" .. stats.ray
            .. " | target " .. tostring(stats.target)
            .. "\nlastRemote " .. tostring(stats.lastRem) .. " | rayLen " .. tostring(stats.lastRay)
            .. (stats.err ~= "-" and (" | ERR " .. stats.err) or "")
        lbl.Text = txt
        if CFG.enabled then print("[ZenSilent] " .. txt:gsub("\n", " | ")) end
        stats.lastRay = "-"
    end
end)
print("[ZenSilent] loaded. F = ON/OFF, G = method, H = auto-shoot, J = full close, [ ] = FOV")
