-- ระบบเดินทะลุกำแพง (Noclip) แบบแยกเจ้าของ คืนค่า CanCollide เมื่อเจ้าของคนสุดท้ายปิด
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Collision = {}

function Collision.new()
    local lp = Players.LocalPlayer
    local owners = {}
    local saved = setmetatable({}, { __mode = "k" })
    local parts = {}
    local stepConn, descConn, charConn

    local function restore()
        for part, oldVal in pairs(saved) do
            if part.Parent then
                pcall(function() part.CanCollide = oldVal end)
            end
            saved[part] = nil
        end
    end

    local function apply()
        for i = #parts, 1, -1 do
            local part = parts[i]
            if not part.Parent then
                table.remove(parts, i)
            else
                if saved[part] == nil then
                    saved[part] = part.CanCollide
                end
                part.CanCollide = false
            end
        end
    end

    local function track(char)
        if descConn then descConn:Disconnect(); descConn = nil end
        restore()
        table.clear(parts)
        if not char then return end
        for _, d in ipairs(char:GetDescendants()) do
            if d:IsA("BasePart") then
                parts[#parts + 1] = d
            end
        end
        descConn = char.DescendantAdded:Connect(function(d)
            if d:IsA("BasePart") then
                parts[#parts + 1] = d
                apply()
            end
        end)
        apply()
    end

    local function stopLoop()
        if stepConn then stepConn:Disconnect(); stepConn = nil end
        if descConn then descConn:Disconnect(); descConn = nil end
        if charConn then charConn:Disconnect(); charConn = nil end
        restore()
        table.clear(parts)
    end

    local function setEnabled(owner, enabled)
        owners[owner] = enabled and true or nil
        if next(owners) == nil then
            stopLoop()
        elseif not stepConn then
            track(lp.Character)
            charConn = lp.CharacterAdded:Connect(track)
            stepConn = RunService.Stepped:Connect(apply)
        else
            apply()
        end
    end

    local function stopAll()
        table.clear(owners)
        stopLoop()
    end

    return {
        setEnabled = setEnabled,
        isEnabled = function(owner) return owners[owner] == true end,
        stop = stopAll,
    }
end

return Collision
