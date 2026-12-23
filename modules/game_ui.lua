-- ตัวช่วยตรวจและกดปุ่มในหน้าต่างของเกม รองรับทั้ง signal ของ executor และ VirtualInputManager
local GameUi = {}

function GameUi.new(compat)
    local okVim, VIM = pcall(function() return game:GetService("VirtualInputManager") end)
    if not okVim then VIM = nil end
    local api = compat and compat.api or {}

    local function guiShown(obj)
        if not obj or not obj.Parent then return false end
        local cur = obj
        while cur do
            if cur:IsA("LayerCollector") then
                if cur.Enabled == false then return false end
                break
            end
            if cur:IsA("GuiObject") then
                if cur.Visible == false then return false end
                if cur.AbsoluteSize.X <= 0 or cur.AbsoluteSize.Y <= 0 then return false end
            end
            cur = cur.Parent
        end
        return obj:IsDescendantOf(game)
    end

    local function findClickableButton(obj)
        if not obj then return nil end
        if obj:IsA("GuiButton") then return obj end
        local up = obj.Parent
        for _ = 1, 4 do
            if not up then break end
            if up:IsA("GuiButton") then return up end
            up = up.Parent
        end
        for _, child in ipairs(obj:GetDescendants()) do
            if child:IsA("GuiButton") then return child end
        end
        return nil
    end

    -- ยิง signal เฉพาะเมื่อตรวจพบ listener จริง เพื่อไม่หลงเชื่อว่ากดติดทั้งที่ไม่มีใครรอฟัง
    local function guiSignalClick(obj)
        local btn = findClickableButton(obj)
        if not btn or not btn.Parent then return false end
        local inspected = false
        if type(api.getconnections) == "function" then
            local signals = { btn.MouseButton1Click, btn.Activated }
            for i = 1, #signals do
                local sig = signals[i]
                local ok, conns = pcall(api.getconnections, sig)
                if ok and type(conns) == "table" then
                    inspected = true
                    if #conns > 0 then
                        if type(api.firesignal) == "function" and pcall(api.firesignal, sig) then
                            return true
                        end
                        local fired = false
                        for j = 1, #conns do
                            local c = conns[j]
                            local okF, sent = pcall(function()
                                if type(c.Fire) ~= "function" then return false end
                                c:Fire()
                                return true
                            end)
                            if okF and sent then fired = true end
                        end
                        if fired then return true end
                    end
                end
            end
            if inspected then return false end
        end
        if type(api.firesignal) == "function" then
            local a = pcall(api.firesignal, btn.MouseButton1Click)
            local b = pcall(api.firesignal, btn.Activated)
            return a or b
        end
        return false
    end

    local function guiClick(obj, signalOnly)
        local btn = findClickableButton(obj)
        if not btn or not btn.Parent then return false end
        if not signalOnly and VIM and guiShown(btn) then
            local pos, size = btn.AbsolutePosition, btn.AbsoluteSize
            if size.X > 0 and size.Y > 0 then
                local x = math.floor(pos.X + size.X * 0.5)
                local y = math.floor(pos.Y + size.Y * 0.5)
                local okDown = pcall(function()
                    VIM:SendMouseButtonEvent(x, y, 0, true, game, 0)
                end)
                if okDown then
                    task.wait(0.05)
                    local okUp = pcall(function()
                        VIM:SendMouseButtonEvent(x, y, 0, false, game, 0)
                    end)
                    return okUp
                end
            end
        end
        return guiSignalClick(btn)
    end

    local function sendKey(keyName)
        local keyCode = Enum.KeyCode[keyName]
        if not keyCode then return false end
        if VIM then
            local ok = pcall(function() VIM:SendKeyEvent(true, keyCode, false, game) end)
            if ok then
                task.delay(0.08, function()
                    pcall(function() VIM:SendKeyEvent(false, keyCode, false, game) end)
                end)
                return true
            end
        end
        if type(api.keypress) == "function" then
            local ok = pcall(api.keypress, keyCode.Value)
            if ok then
                if type(api.keyrelease) == "function" then
                    task.delay(0.08, function() pcall(api.keyrelease, keyCode.Value) end)
                end
                return true
            end
        end
        return false
    end

    return {
        guiShown = guiShown,
        findClickableButton = findClickableButton,
        guiSignalClick = guiSignalClick,
        guiClick = guiClick,
        sendKey = sendKey,
    }
end

return GameUi
