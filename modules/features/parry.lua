-- กันการโจมตีอัตโนมัติ (parry) เมื่อมอนเริ่มตี ทำงานตอนเปิดฟาร์ม
local Parry = {}

local HOLD_MS = 55
local ANIM_IGNORE = { "idle", "walk", "run", "death", "die", "stun", "hurt", "react", "spawn", "equip", "block", "parry", "dodge", "jump", "fall" }
local ANIM_ATTACK = { "attack", "slash", "swing", "punch", "kick", "smash", "stab", "bite", "cast", "shoot", "heavy", "combo", "strike", "cleave", "slam" }

local function containsAny(text, list)
    for i = 1, #list do
        if text:find(list[i], 1, true) then return true end
    end
    return false
end

function Parry.create()
    local activeCtx = nil
    local state = {}

    local function isDummyName(name)
        local n = name:lower():gsub("%s+", "")
        return n == "dps_dummy" or n == "dummy"
    end

    local function monsterAlive(model)
        if not model or not model.Parent then return false end
        local dead = model:FindFirstChild("Status") and model.Status:FindFirstChild("Dead")
        if dead and dead:IsA("BoolValue") and dead.Value then return false end
        local hum = model:FindFirstChildOfClass("Humanoid")
        return hum ~= nil and hum.Health > 0
    end

    local function partOf(model)
        local p = model:FindFirstChild("HumanoidRootPart")
        if p and p:IsA("BasePart") then return p end
        for _, d in ipairs(model:GetChildren()) do
            if d:IsA("BasePart") then return d end
        end
        return nil
    end

    local function isAttacking(model)
        local st = model:FindFirstChild("Status")
        local flag = st and st:FindFirstChild("Attacking")
        if not flag then
            local hum = model:FindFirstChildOfClass("Humanoid")
            local hst = hum and hum:FindFirstChild("Status")
            flag = hst and hst:FindFirstChild("Attacking")
        end
        return flag and flag:IsA("BoolValue") and flag.Value == true
    end

    local function isAttackAnim(animName, animId)
        local text = ((animName or "") .. " " .. (animId or "")):lower()
        if text == " " then return false end
        if containsAny(text, ANIM_IGNORE) then return false end
        return containsAny(text, ANIM_ATTACK)
    end

    local function ctxAlive()
        return activeCtx ~= nil
    end

    local function activeNow()
        local c = activeCtx
        return c ~= nil and c.store:get("mining") == true and c.isAlive()
    end

    local enable
    local disable

    function enable(ctx)
        activeCtx = ctx
        state = {
            blockRemotes = nil,
            blockRemotesAt = 0,
            blockHeld = false,
            lastTapAt = 0,
            cooldown = {},
            watched = {},
            noRemoteLogged = false,
        }

        local function getBlockRemotes()
            local now = os.clock()
            if state.blockRemotes and (now - state.blockRemotesAt) < 5 then return state.blockRemotes end
            local rem = ctx.gameDef.remotes
            local startRF = ctx.gameDef.findRemote(rem.toolStartBlock.service, rem.toolStartBlock.name, 0)
            local stopRF = ctx.gameDef.findRemote(rem.toolStopBlock.service, rem.toolStopBlock.name, 0)
            state.blockRemotes = (startRF and stopRF) and { start = startRF, stop = stopRF } or false
            state.blockRemotesAt = now
            return state.blockRemotes
        end

        local function stopBlockSoon(delaySec)
            ctx.Spawn(function(gen)
                task.wait(delaySec or (HOLD_MS / 1000))
                if not ctx.isCurrent(gen) or not state.blockHeld then return end
                state.blockHeld = false
                local r = state.blockRemotes
                if r and r.stop then
                    ctx.gameDef.invokeWithTimeout(r.stop, 3, function() return activeNow() end)
                end
            end)
        end

        local uis = game:GetService("UserInputService")
        local function tapParry()
            if not activeNow() then return end
            local now = os.clock()
            if (now - state.lastTapAt) < 0.06 then return end
            state.lastTapAt = now
            if uis:GetFocusedTextBox() then return end
            if ctx.store:get("dryRun") then
                ctx.log:logDecision("parry", "tap", "dryRun", "จะกดกันการโจมตี")
                return
            end
            local r = getBlockRemotes()
            if r then
                if not state.blockHeld then
                    local ok = ctx.gameDef.invokeWithTimeout(r.start, 3, function() return activeNow() end)
                    if ok then
                        state.blockHeld = true
                        stopBlockSoon(HOLD_MS / 1000)
                    end
                end
                return
            end
            if not state.noRemoteLogged then
                state.noRemoteLogged = true
                ctx.log:warn("parry", "no_block_remote", {})
            end
            -- ไม่มี remote ให้กดปุ่ม F แทน
            ctx.gameUi.sendKey("F")
        end

        local function onAttack(model)
            if not activeNow() or not monsterAlive(model) then return end
            local now = os.clock()
            if state.cooldown[model] and (now - state.cooldown[model]) < 0.35 then return end
            local part = partOf(model)
            local root = ctx.movement.hrp()
            if not part or not root then return end
            local dist = (part.Position - root.Position).Magnitude
            local pRange = ctx.store:get("parryRange") or 16
            if dist > pRange then return end
            if ctx.store:get("parryFacingOnly") then
                local d = part.Position - root.Position
                d = Vector3.new(d.X, 0, d.Z)
                local look = root.CFrame.LookVector
                look = Vector3.new(look.X, 0, look.Z)
                if d.Magnitude > 0.1 and look.Magnitude > 0.1 and d.Unit:Dot(look.Unit) < 0.1 then return end
            end
            state.cooldown[model] = now

            local delayMs = ctx.store:get("parryDelayMs") or 120
            local windowMs = ctx.store:get("parryWindowMs") or 900
            local waitMs = math.min(delayMs, windowMs)

            local hadPickaxe = ctx.movement.heldToolMatches(true)
            if hadPickaxe and ctx.store:get("parryEquipWeapon") then
                ctx.movement.equipWeapon()
            end
            ctx.movement.faceTo(part.Position, 0.4)
            if waitMs > 0 then
                ctx.Spawn(function(gen)
                    task.wait(waitMs / 1000)
                    if ctx.isCurrent(gen) then tapParry() end
                end)
            else
                tapParry()
            end

            if hadPickaxe and ctx.store:get("parryEquipWeapon") then
                ctx.Spawn(function(gen)
                    task.wait((windowMs + 350) / 1000)
                    if ctx.isCurrent(gen) and activeNow() then
                        ctx.movement.equipPickaxe()
                    end
                end)
            end
        end

        local function watch(model)
            local w = state.watched[model]
            if w then return end
            w = { conns = {} }
            local hum = model:FindFirstChildOfClass("Humanoid")
            local animator = hum and hum:FindFirstChildOfClass("Animator")
            if animator then
                w.conns[#w.conns + 1] = ctx.Connect(animator.AnimationPlayed, function(track)
                    if not ctxAlive() then return end
                    local ok, anim = pcall(function() return track.Animation end)
                    local id = ok and anim and anim.AnimationId or ""
                    local name = ""
                    pcall(function() name = track.Name or "" end)
                    if isAttackAnim(name, id) then onAttack(model) end
                end)
            end
            local st = model:FindFirstChild("Status")
            local flag = st and st:FindFirstChild("Attacking")
            if flag and flag:IsA("BoolValue") then
                w.conns[#w.conns + 1] = ctx.Connect(flag:GetPropertyChangedSignal("Value"), function()
                    if not ctxAlive() then return end
                    if flag.Value then onAttack(model) end
                end)
            end
            state.watched[model] = w
        end

        local function unwatch(model)
            local w = state.watched[model]
            if not w then return end
            for i = 1, #w.conns do
                pcall(function() w.conns[i]:Disconnect() end)
            end
            state.watched[model] = nil
        end

        ctx.Spawn(function(gen)
            while ctx.isCurrent(gen) do
                ctx.RunStep(function()
                    if not activeNow() then
                        task.wait(0.25)
                        return true
                    end
                    local livingNow = workspace:FindFirstChild("Living")
                    if livingNow then
                        for _, m in ipairs(livingNow:GetChildren()) do
                            if m:IsA("Model") and not isDummyName(m.Name) and monsterAlive(m) then
                                watch(m)
                            end
                        end
                    end
                    for m in pairs(state.watched) do
                        if not m.Parent or not livingNow or m.Parent ~= livingNow then
                            unwatch(m)
                        elseif monsterAlive(m) and isAttacking(m) then
                            onAttack(m)
                        end
                    end
                    return true
                end)
                task.wait(0.1)
            end
        end)

        ctx.Connect(workspace.DescendantAdded, function(d)
            if d.Name == "ParryWindow" and activeNow() then
                ctx.Spawn(function(gen)
                    task.wait(0.02)
                    if ctx.isCurrent(gen) and activeNow() then tapParry() end
                end)
            end
        end)

        ctx.log:info("parry", "enabled", {})
    end

    function disable()
        if activeCtx and state.watched then
            for m in pairs(state.watched) do
                local w = state.watched[m]
                for i = 1, #(w.conns or {}) do
                    pcall(function() w.conns[i]:Disconnect() end)
                end
            end
        end
        if activeCtx and state.blockHeld and state.blockRemotes and state.blockRemotes.stop then
            pcall(activeCtx.gameDef.invokeWithTimeout, state.blockRemotes.stop, 2, function() return true end)
        end
        state = {}
        activeCtx = nil
    end

    return {
        id = "parry",
        flag = "autoParry",
        enable = enable,
        disable = disable,
    }
end

return Parry
