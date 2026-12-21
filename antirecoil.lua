-- ============================================================
-- Anti-Recoil v1.0.0 — Rob Rush (override on GunFeel module)
-- Keys: F = ON/OFF   J = full close
-- ============================================================
print("[AR-v1.0.0] ==== LOAD ====")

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

local CFG = { enabled = true }

-- ============================================================
-- UI
-- ============================================================
local gui = Instance.new("ScreenGui")
gui.Name = "AR_UI"; gui.ResetOnSpawn = false; gui.IgnoreGuiInset = true
gui.DisplayOrder = 9999; gui.Parent = pg

local toast = Instance.new("Frame")
toast.Size = UDim2.fromOffset(640, 38); toast.Position = UDim2.new(0.5, -320, 0, 20)
toast.BackgroundColor3 = Color3.fromRGB(15, 18, 30); toast.BackgroundTransparency = 0.06
toast.BorderSizePixel = 0; toast.Parent = gui
Instance.new("UICorner", toast).CornerRadius = UDim.new(0, 8)

local toastText = Instance.new("TextLabel")
toastText.Size = UDim2.new(1, -110, 1, 0); toastText.Position = UDim2.fromOffset(10, 0)
toastText.BackgroundTransparency = 1; toastText.Text = "AR-v1.0.0 init..."
toastText.TextColor3 = Color3.fromRGB(223, 249, 107); toastText.Font = Enum.Font.GothamBold
toastText.TextSize = 11; toastText.TextWrapped = true
toastText.TextXAlignment = Enum.TextXAlignment.Left; toastText.Parent = toast

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(30, 30); closeBtn.Position = UDim2.new(1, -38, 0, 4)
closeBtn.BackgroundColor3 = Color3.fromRGB(40, 20, 26); closeBtn.BorderSizePixel = 0
closeBtn.Text = "X"; closeBtn.TextColor3 = Color3.fromRGB(255, 100, 100)
closeBtn.Font = Enum.Font.GothamBold; closeBtn.TextSize = 14
closeBtn.AutoButtonColor = false; closeBtn.Parent = toast
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 6)

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.fromOffset(64, 30); toggleBtn.Position = UDim2.new(1, -104, 0, 4)
toggleBtn.BackgroundColor3 = Color3.fromRGB(28, 60, 30); toggleBtn.BorderSizePixel = 0
toggleBtn.Text = "ON"; toggleBtn.TextColor3 = Color3.fromRGB(160, 255, 160)
toggleBtn.Font = Enum.Font.GothamBold; toggleBtn.TextSize = 12
toggleBtn.AutoButtonColor = false; toggleBtn.Parent = toast
Instance.new("UICorner", toggleBtn).CornerRadius = UDim.new(0, 6)

local conns = {}
local function track(c) conns[#conns + 1] = c; return c end

-- ============================================================
-- ANTI-RECOIL (override on the GunFeel module table)
-- ============================================================
-- CombatClient calls these through the module table every frame (the table is
-- writable, hooks are not available):
--   GunFeel.recoilStep(rot, dt) -> Vector2  camera kick applied to the view
--   GunFeel.kickShot()                      starts the FOV / roll kick
--   GunFeel.kickStep(dt)        -> fov,roll FOV kick and camera roll per frame
-- While ON they are replaced with:
--   recoilStep -> Vector2.zero   the camera stays on the crosshair
--   kickShot   -> nothing        no kick starts
--   kickStep   -> 0, 0           no FOV kick, no roll
-- The spread is NOT touched.
local stats = { rc = 0, ks = 0, step = 0, err = "wait" }
local gun = { patches = {}, on = false }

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
end

local function wrapTable(tbl, label)
    if type(tbl) ~= "table" or type(tbl.recoilStep) ~= "function" then return false end
    for _, p in ipairs(gun.patches) do
        if p.tbl == tbl then return true end
    end
    local p = {
        tbl = tbl, name = label,
        orig = {
            recoilStep = tbl.recoilStep,
            kickShot = type(tbl.kickShot) == "function" and tbl.kickShot or nil,
            kickStep = type(tbl.kickStep) == "function" and tbl.kickStep or nil,
        },
    }
    makeStubs(p)
    gun.patches[#gun.patches + 1] = p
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
        stats.err = "no folder"
        print("[AR-v1.0.0] anti-recoil patch:", stats.err, gun.on)
        return
    end
    local found, seen = {}, {}
    local function add(m)
        if m and not seen[m] then seen[m] = true; found[#found + 1] = m end
    end
    for _, d in ipairs(game:GetDescendants()) do
        if d:IsA("ModuleScript") and d.Name == "GunFeel" then add(d) end
    end
    for _, d in ipairs(rw:GetDescendants()) do
        if d:IsA("ModuleScript") then add(d) end
    end
    local count = 0
    for _, m in ipairs(found) do
        local okR, res = pcall(require, m)
        if okR and wrapTable(res, m:GetFullName()) then count = count + 1 end
    end
    if count > 0 then
        stats.err = "ok"
        gun.on = true
        applyPatches()
    else
        stats.err = "no recoilStep"
    end
    print("[AR-v1.0.0] anti-recoil patch:", stats.err, gun.on, "tables:", count)
    for _, p in ipairs(gun.patches) do print("[AR-v1.0.0]   patched:", p.name) end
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
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    conns = {}
    local g = gui
    gui = nil
    pcall(function() g:Destroy() end)
    if prevEnv and prevEnv.__zenAntiRecoilClose == shutdown then prevEnv.__zenAntiRecoilClose = nil end
    print("[AR-v1.0.0] closed")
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
-- MAIN LOOP (keep the override in place + panel)
-- ============================================================
local lastT = 0
track(RunSrv.RenderStepped:Connect(function()
    if not gui or not gui.Parent then return end
    if gun.on and CFG.enabled then applyPatches() end
    local now = os.clock()
    if now - lastT > 0.15 then
        lastT = now
        toastText.Text = string.format(
            "v1.0.0 | anti-recoil:%s tbl:%d | recoil:%d kick:%d step:%d | %s",
            stats.err, #gun.patches, stats.rc, stats.ks, stats.step,
            CFG.enabled and "ON" or "OFF"
        )
    end
end))

print("[AR-v1.0.0] READY. Anti-recoil. F = ON/OFF, X or J = full close.")
