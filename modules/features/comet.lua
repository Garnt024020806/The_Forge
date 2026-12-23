-- เก็บดาวหาง (CometRock) อัตโนมัติตอนเปิดฟาร์มโหมดขุดหิน
local Comet = {}

local function isCometName(name)
    return name == "CometRock" or name:match("^CometRock%d+$") ~= nil
end

function Comet.create()
    local activeCtx = nil
    local busy = false
    local statusFn = nil

    local function setStatus(ctx, key)
        local txt = ctx.lang.T(key)
        if statusFn then pcall(statusFn, txt) end
        ctx.setStatus(txt)
    end

    local function cometGone(part)
        if not part or not part.Parent then return true end
        local okT, tr = pcall(function() return part.Transparency end)
        if okT and type(tr) == "number" and tr >= 0.9 then return true end
        for _, attr in ipairs({ "Health", "HP" }) do
            local okA, v = pcall(function() return part:GetAttribute(attr) end)
            if okA and type(v) == "number" and v <= 0 then return true end
        end
        local hum = part:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health <= 0 then return true end
        for _, d in ipairs(part:GetDescendants()) do
            if d:IsA("BoolValue") and (d.Name == "Broken" or d.Name == "Dead") and d.Value then return true end
            if (d:IsA("NumberValue") or d:IsA("IntValue")) and (d.Name == "Health" or d.Name == "HP") and d.Value <= 0 then return true end
        end
        return false
    end

    local function partOf(model)
        if model:IsA("BasePart") then return model end
        local p = model.PrimaryPart
        if p then return p end
        for _, d in ipairs(model:GetChildren()) do
            if d:IsA("BasePart") then return d end
        end
        return nil
    end

    local function findComets()
        local list = {}
        local root = workspace:FindFirstChild("CometRocks")
        if not root then return list end
        local seen = {}
        local candidates = {}
        for _, d in ipairs(root:GetChildren()) do
            if isCometName(d.Name) then candidates[#candidates + 1] = d end
        end
        for _, d in ipairs(root:GetDescendants()) do
            if isCometName(d.Name) then candidates[#candidates + 1] = d end
        end
        for i = 1, #candidates do
            local c = candidates[i]
            local anc = c
            local dup = false
            while anc and anc ~= root do
                if seen[anc] then dup = true; break end
                anc = anc.Parent
            end
            if not dup and not seen[c] then
                seen[c] = true
                local part = partOf(c)
                if part and not cometGone(part) then
                    list[#list + 1] = { obj = c, part = part }
                end
            end
        end
        return list
    end

    local enable
    local disable

    function enable(ctx)
        activeCtx = ctx
        busy = false
        local function notifyStatus(key) setStatus(ctx, key) end

        local function activeNow()
            return activeCtx ~= nil and ctx.store:get("mining") == true
                and ctx.store:get("mode") == "mine" and ctx.isAlive()
        end

        ctx.Spawn(function(gen)
            local ignored = {}
            while ctx.isCurrent(gen) do
                ctx.RunStep(function()
                    if not activeNow() then
                        busy = false
                        task.wait(0.25)
                        return true
                    end
                    local root = ctx.movement.hrp()
                    if not root then task.wait(0.2); return true end
                    if busy then
                        task.wait(0.1)
                        return true
                    end
                    if ctx.movement.isExternalBusy() then
                        task.wait(0.2)
                        return true
                    end

                    local list = findComets()
                    local now = os.clock()
                    local best, bestDist
                    for i = 1, #list do
                        local item = list[i]
                        if not ignored[item.obj] or now >= ignored[item.obj] then
                            local d = (item.part.Position - root.Position).Magnitude
                            if not bestDist or d < bestDist then
                                best, bestDist = item, d
                            end
                        end
                    end
                    if not best then
                        busy = false
                        notifyStatus("cometWait")
                        task.wait(0.5)
                        return true
                    end
                    if ctx.store:get("dryRun") then
                        ctx.log:logDecision("comet", "hunt", "dryRun", "พบดาวหาง จะบินไปเก็บ")
                        notifyStatus("cometFound")
                        task.wait(1)
                        return true
                    end

                    busy = true
                    notifyStatus("cometFound")
                    local timeout = ctx.store:get("cometTimeout") or 25
                    local standoff = ctx.store:get("cometStandoff") or 5
                    local t0 = os.clock()
                    -- หยุดบินที่ระยะห่างจากดาวหางตามที่ตั้งไว้ ไม่บินทับตัวดาว
                    local goal = best.part.Position
                    local away = goal - root.Position
                    away = Vector3.new(away.X, 0, away.Z)
                    if away.Magnitude > standoff and away.Magnitude > 0.1 then
                        goal = goal - away.Unit * standoff
                    end
                    local ok = ctx.movement.moveTo(goal, function()
                        if not activeNow() then return false end
                        if cometGone(best.part) then return false end
                        if ctx.movement.isExternalBusy() then
                            t0 = os.clock()
                        end
                        return (os.clock() - t0) < timeout
                    end, true)
                    if not ok or cometGone(best.part) then
                        if cometGone(best.part) then
                            busy = false
                            notifyStatus("cometDone")
                        else
                            ignored[best.obj] = os.clock() + 15
                            ctx.log:warn("comet", "timeout", { name = best.obj.Name })
                            busy = false
                        end
                        task.wait(0.2)
                        return true
                    end

                    local tool = ctx.movement.ensureModeTool("mine")
                    if not tool then
                        notifyStatus("cometNoPickaxe")
                        busy = false
                        task.wait(1)
                        return true
                    end
                    local rTool = ctx.gameDef.remotes.toolActivated
                    local rf = ctx.gameDef.findRemote(rTool.service, rTool.name, 0)
                    if rf then
                        ctx.gameDef.invokeWithTimeout(rf, 5, activeNow, ctx.gameDef.config.target.mineArg)
                    end
                    pcall(function() tool:Activate() end)
                    task.wait((ctx.store:get("cometHitDelay") or 250) / 1000)
                    busy = false
                    return true
                end)
                task.wait(0.15)
            end
        end)

        ctx.log:info("comet", "enabled", {})
    end

    function disable()
        busy = false
        activeCtx = nil
    end

    return {
        id = "comet",
        flag = "autoComet",
        enable = enable,
        disable = disable,
        setStatusCallback = function(fn) statusFn = fn end,
        busyCheck = function() return busy end,
    }
end

return Comet
