-- DIAG11: does VirtualInputManager right-mouse-down engage aim?
local VIM = game:GetService("VirtualInputManager")
local plr = game:GetService("Players").LocalPlayer
local cam = workspace.CurrentCamera
local vp = cam.ViewportSize
local x, y = vp.X / 2, vp.Y / 2

local function state(tag)
    local ch = plr.Character
    print(string.format("[DIAG11] %s aiming=%s fov=%.1f", tag, tostring(ch and ch:GetAttribute("RRAiming")), cam.FieldOfView))
end

state("before")
local ok1, err1 = pcall(function()
    VIM:SendMouseButtonEvent(x, y, Enum.UserInputType.MouseButton2, true, game, 0)
end)
print("[DIAG11] down(Enum) ok=", ok1, tostring(err1))
task.wait(0.8)
state("after Enum down")

if not ok1 then
    local ok2, err2 = pcall(function()
        VIM:SendMouseButtonEvent(x, y, 1, true, game, 0)
    end)
    print("[DIAG11] down(1) ok=", ok2, tostring(err2))
    task.wait(0.8)
    state("after 1 down")
end

task.delay(3, function()
    pcall(function()
        VIM:SendMouseButtonEvent(x, y, Enum.UserInputType.MouseButton2, false, game, 0)
    end)
end)
