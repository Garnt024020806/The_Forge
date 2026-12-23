-- ถ่ายค่าจริงในเกมก่อน/หลังทำงาน เพื่อยืนยันผลจริงแทนการเดา
local Players = game:GetService("Players")

local Probe = {}

function Probe.snapshot(extraFn)
    local lp = Players.LocalPlayer
    local out = {
        at = os.clock(),
        stats = {},
        extra = nil,
    }
    local leaderstats = lp and lp:FindFirstChild("leaderstats")
    if leaderstats then
        for _, child in ipairs(leaderstats:GetChildren()) do
            if child:IsA("ValueBase") then
                out.stats[child.Name] = child.Value
            end
        end
    end
    if type(extraFn) == "function" then
        local ok, val = pcall(extraFn)
        if ok then out.extra = val end
    end
    return out
end

function Probe.diffNumber(beforeVal, afterVal)
    if type(beforeVal) ~= "number" or type(afterVal) ~= "number" then
        return nil
    end
    return afterVal - beforeVal
end

return Probe
