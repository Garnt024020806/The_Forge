-- ระบบเคลื่อนที่กลาง: ลอยค้าง, บินตรง, หันหน้า, หนีรีเลือด, ถือเครื่องมือ และตีมอน (combatAttack)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Movement = {}

local RENDER_STEP_NAME = "GarntForgeMoveStep"

local function wallNow()
    if type(tick) == "function" then
        local ok, t = pcall(tick)
        if ok and type(t) == "number" then return t end
    end
    return os.time()
end

function Movement.new(ctx)
    local lp = Players.LocalPlayer
    local store = ctx.store
    local collision = ctx.collision
    local gameUi = ctx.gameUi
    local gameDef = ctx.gameDef
    local compat = ctx.compat
    local tuning = gameDef.config.tuning
    local targetCfg = gameDef.config.target

    local alive = true
    local hoverCF = nil
    local hoverAppliedPos = nil
    local hoverDesyncAt = nil
    local critFn = nil
    local tweenLock = 0
    local combatActive = false
    local activeHitThread = nil
    local regenActive = false
    local regenGoal = nil
    local regenLastPos = nil
    local lastProgress = os.clock()
    local lastHoverPos = Vector3.new(0, 0, 0)
    local nextNoclipAt = 0
    local abortFlag = false
    local skillNextAt = {}
    local busyChecks = {}

    local function hrp()
        local c = lp.Character
        return c and c:FindFirstChild("HumanoidRootPart")
    end

    local function getHumanoid()
        local c = lp.Character
        return c and c:FindFirstChildOfClass("Humanoid")
    end

    local function hpPercent()
        local h = getHumanoid()
        if not h or not h.MaxHealth or h.MaxHealth <= 0 then return 100 end
        return (h.Health / h.MaxHealth) * 100
    end

    local function isExternalBusy()
        if regenActive then return true end
        for i = 1, #busyChecks do
            local ok, v = pcall(busyChecks[i])
            if ok and v == true then return true end
        end
        return false
    end

    local function markProgress()
        lastProgress = os.clock()
    end

    -- ยกเลิกการตีที่ค้างอยู่ (ใช้ตอนปิดฟีเจอร์หรือเปลี่ยนขั้น) แล้วคืนค่าล็อกการบิน
    local function cancelCombat()
        local th = activeHitThread
        activeHitThread = nil
        if th and th ~= coroutine.running() then
            pcall(task.cancel, th)
        end
        combatActive = false
        critFn = nil
        tweenLock = 0
    end

    local function releaseHover()
        hoverCF = nil
        hoverAppliedPos = nil
        hoverDesyncAt = nil
        critFn = nil
        regenGoal = nil
        collision.setEnabled("movement", false)
        local h = getHumanoid()
        if h then h.PlatformStand = false end
    end

    local function startHover()
        local root = hrp()
        if not root then return false end
        if not hoverCF then
            hoverCF = root.CFrame
            hoverAppliedPos = root.Position
        end
        collision.setEnabled("movement", true)
        local h = getHumanoid()
        if h then h.PlatformStand = true end
        return true
    end

    local function stepToward(goal, dt)
        if not hoverCF then return false end
        dt = math.min(dt or 0.016, 0.1)
        local cur = hoverCF.Position
        local rot = hoverCF.Rotation
        local delta = goal - cur
        local dist = delta.Magnitude
        local step = (store:get("tweenSpeed") or 55) * dt
        if dist <= step then
            hoverCF = CFrame.new(goal) * rot
            return true
        end
        hoverCF = CFrame.new(cur + delta.Unit * step) * rot
        return false
    end

    local function attackPitchDeg()
        local side = store:get("attackSide")
        if side == "top" then return -90 end
        if side == "bottom" then return 90 end
        return 0
    end

    local function attackStandPoint(center, curPos)
        local x = store:get("attackOffsetX") or 0
        local y = store:get("attackOffsetY") or 5
        local z = store:get("attackOffsetZ") or 0
        local side = store:get("attackSide")
        if side == "top" then
            return center + Vector3.new(x, math.abs(y), z)
        elseif side == "bottom" then
            return center + Vector3.new(x, -math.abs(y), z)
        end
        local horiz = Vector3.new(x, 0, z)
        if horiz.Magnitude < 0.05 then
            local ref = (curPos or center) - center
            horiz = Vector3.new(ref.X, 0, ref.Z)
            if horiz.Magnitude < 0.05 then horiz = Vector3.new(1, 0, 0) end
            horiz = horiz.Unit * math.abs(y)
        end
        return center + horiz
    end

    local function tweenTimeout(cur, target, base)
        local need = (cur and target) and (target - cur).Magnitude or 0
        local speed = math.max(1, store:get("tweenSpeed") or 55)
        return math.max(base or 8, (need / speed) * 1.6 + 6)
    end

    local function newMoveTimer(stall)
        stall = stall or tuning.tweenStallSec or 5
        local r = hrp()
        local lastPos = r and r.Position or (hoverCF and hoverCF.Position)
        local lastAt = wallNow()
        return function()
            local cur = hrp()
            local pos = cur and cur.Position or (hoverCF and hoverCF.Position)
            if not pos then return true end
            if lastPos and (pos - lastPos).Magnitude > 0.25 then
                lastPos = pos
                lastAt = wallNow()
                return false
            end
            return (wallNow() - lastAt) > stall
        end
    end

    local function moveTo(goalPos, shouldContinue, ignoreBusy)
        if not goalPos then return false end
        if not startHover() or not hoverCF then return false end
        local stuck = newMoveTimer()
        tweenLock = tweenLock + 1
        local ok, res = pcall(function()
            while alive and hoverCF and not abortFlag and (ignoreBusy or not isExternalBusy()) do
                if shouldContinue and not shouldContinue() then return false end
                if stuck() then return false end
                local dt = RunService.Heartbeat:Wait()
                if not hoverCF then return false end
                if stepToward(goalPos, dt) then return true end
            end
            return false
        end)
        tweenLock = math.max(0, tweenLock - 1)
        return ok and res or false
    end

    -- ถือเครื่องมือ (ที่ขุด / อาวุธ)
    local function getHeldTool()
        local c = lp.Character
        return c and c:FindFirstChildOfClass("Tool")
    end

    local function allTools()
        local list = {}
        local c = lp.Character
        if c then
            for _, t in ipairs(c:GetChildren()) do
                if t:IsA("Tool") then list[#list + 1] = t end
            end
        end
        local bp = lp:FindFirstChildOfClass("Backpack")
        if bp then
            for _, t in ipairs(bp:GetChildren()) do
                if t:IsA("Tool") then list[#list + 1] = t end
            end
        end
        return list
    end

    local function isPickaxeTool(t)
        return t.Name == targetCfg.mineArg or t.Name:lower():find("pickaxe", 1, true) ~= nil
    end

    local function heldToolMatches(wantPickaxe)
        local t = getHeldTool()
        if not t then return false end
        if wantPickaxe then return isPickaxeTool(t) end
        return t.Name == targetCfg.weaponToolName
    end

    local function equipTool(t, delaySec)
        if not t then return false end
        local char = lp.Character
        if char and t.Parent == char then return true end
        local hum = getHumanoid()
        if not hum then return false end
        local ok = pcall(function() hum:EquipTool(t) end)
        if not ok then return false end
        if (delaySec or 0.12) > 0 then task.wait(delaySec or 0.12) end
        return char ~= nil and t.Parent == char and lp.Character == char
    end

    local function equipHotbar(slotNum, wantPickaxe)
        local pg = lp:FindFirstChildOfClass("PlayerGui")
        local slot = pg and pg:FindFirstChild("BackpackGui")
        slot = slot and slot:FindFirstChild("Backpack")
        slot = slot and slot:FindFirstChild("Hotbar")
        slot = slot and slot:FindFirstChild(tostring(slotNum))
        if not (slot and slot:IsA("GuiButton")) then return false end
        if type(compat.api.firesignal) ~= "function" then return false end
        if not pcall(compat.api.firesignal, slot.MouseButton1Click) then return false end
        task.wait(0.2)
        return heldToolMatches(wantPickaxe)
    end

    local function equipPickaxe()
        if equipHotbar(1, true) then return true end
        local tools = allTools()
        for i = 1, #tools do
            if isPickaxeTool(tools[i]) then return equipTool(tools[i], 0.15) end
        end
        return false
    end

    local function equipWeapon()
        if heldToolMatches(false) then return true end
        local tools = allTools()
        for i = 1, #tools do
            if tools[i].Name == targetCfg.weaponToolName and equipTool(tools[i], 0.15) then return true end
        end
        return false
    end

    local function ensureModeTool(mode)
        local wantPickaxe = (mode ~= "mob")
        if heldToolMatches(wantPickaxe) then return getHeldTool() end
        if wantPickaxe then equipPickaxe() else equipWeapon() end
        if heldToolMatches(wantPickaxe) then return getHeldTool() end
        return nil
    end

    -- กดสกิล Z / X ระหว่างตีมอน
    local function findSkillButton(skillName)
        local pg = lp:FindFirstChildOfClass("PlayerGui")
        if not pg then return nil end
        local mainGui = pg:FindFirstChild("Main")
        local screen = mainGui and mainGui:FindFirstChild("Screen")
        local kb = screen and screen:FindFirstChild("SkillKeybinds")
        local btn = kb and kb:FindFirstChild(skillName)
        if btn and btn:IsA("GuiButton") then return btn end
        local fallback = pg:FindFirstChild(skillName, true)
        return (fallback and fallback:IsA("GuiButton")) and fallback or nil
    end

    local function skillUse(key, skillName, cd)
        local now = os.clock()
        if now < (skillNextAt[key] or 0) then return false end
        skillNextAt[key] = now + (cd or 6)
        local btn = findSkillButton(skillName)
        local sent = btn and (gameUi.guiSignalClick(btn) or gameUi.guiClick(btn)) or false
        if not sent then sent = gameUi.sendKey(key) end
        if not sent then skillNextAt[key] = 0 end
        return sent
    end

    -- ยิงตีแบบมีหน่วงกันสแปมเมื่อ remote พัง
    local hitBackoffUntil = 0
    local function doToolHit(argName)
        if store:get("dryRun") then return true end
        if os.clock() < hitBackoffUntil then return false end
        local def = gameDef.remotes.toolActivated
        local remote = gameDef.findRemote(def.service, def.name)
        if not remote then return false end
        local ok = gameDef.invokeWithTimeout(
            remote,
            store:get("hitTimeout") or 3,
            function() return alive end,
            argName
        )
        if not ok then
            hitBackoffUntil = os.clock() + 1
        end
        return ok
    end

    local function combatAttack(partFn, opts)
        opts = opts or {}
        local isTargetAlive = opts.isAlive or function() return true end
        local shouldContinue = opts.shouldContinue or function() return store:get("mining") end
        local timeout = opts.timeout or store:get("monsterTimeout") or 30
        local toolArg = opts.toolArg or targetCfg.weaponArg
        local useSkills = opts.skills ~= false

        local p0 = partFn()
        if not p0 or not startHover() or not hoverCF then return false, false end

        combatActive = true
        local faceDir
        local x, z = store:get("attackOffsetX") or 0, store:get("attackOffsetZ") or 0
        if (x * x + z * z) >= 0.25 then
            faceDir = Vector3.new(-x, 0, -z).Unit
        else
            local d = p0.Position - hoverCF.Position
            d = Vector3.new(d.X, 0, d.Z)
            if d.Magnitude < 0.5 then
                local f = hoverCF.LookVector
                d = Vector3.new(f.X, 0, f.Z)
            end
            if d.Magnitude < 0.05 then d = Vector3.new(0, 0, -1) end
            faceDir = d.Unit
        end
        local faceFar = hoverCF.Position + faceDir * 10000

        critFn = function()
            if not hoverCF or not isTargetAlive() then return nil end
            local part = partFn()
            if not part then return nil end
            return attackStandPoint(part.Position, hoverCF.Position), faceFar, attackPitchDeg()
        end

        local hitting = true
        local hitThread
        hitThread = task.spawn(function()
            while hitting and alive and shouldContinue() do
                if isExternalBusy() then
                    RunService.Heartbeat:Wait()
                else
                    doToolHit(toolArg)
                    if useSkills and not store:get("dryRun") then
                        skillUse("Z", "SkillA")
                        skillUse("X", "SkillB")
                    end
                    task.wait(store:get("hitDelay") or 0.05)
                end
            end
            hitting = false
            if activeHitThread == hitThread then activeHitThread = nil end
        end)
        activeHitThread = hitThread

        local t0 = os.clock()
        while alive and shouldContinue() and hoverCF and isTargetAlive() and (os.clock() - t0) < timeout do
            if isExternalBusy() then t0 = os.clock() end
            markProgress()
            RunService.Heartbeat:Wait()
        end

        local timedOut = isTargetAlive() and (os.clock() - t0) >= (timeout - 0.5)
        hitting = false
        cancelCombat()
        if not opts.keepHover then releaseHover() end
        return not isTargetAlive(), timedOut
    end

    -- หันหน้าไปทางจุดที่กำหนดชั่วคราว (ใช้ตอน parry / ตีใน arena)
    local function faceTo(targetPos, durationSec)
        if not targetPos or not startHover() or not hoverCF then return false end
        if combatActive then return true end
        local look = targetPos
        local fn = function()
            if not hoverCF then return nil end
            local p = hoverCF.Position
            return p, Vector3.new(look.X, p.Y + (look.Y - p.Y), look.Z), "aim"
        end
        critFn = fn
        task.delay(durationSec or 0.4, function()
            if critFn == fn then critFn = nil end
        end)
        return true
    end

    -- ขยับตัวละครก่อนกล้องอัปเดต เพื่อไม่ให้ภาพสั่นหรือ desync
    RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Camera.Value - 1, function(dt)
        local root = hrp()
        if not (hoverCF and root) then
            hoverDesyncAt = nil
            return
        end

        if not store:get("mining") and not combatActive and not isExternalBusy() then
            releaseHover()
            return
        end

        local nowWall = wallNow()
        if nowWall >= nextNoclipAt then
            nextNoclipAt = nowWall + 0.15
            collision.setEnabled("movement", true)
            local h = getHumanoid()
            if h and not h.PlatformStand then h.PlatformStand = true end
        end

        local rp = root.Position
        local refPos = hoverAppliedPos or hoverCF.Position
        if (rp - refPos).Magnitude > 150 or rp.Y < -150 then
            releaseHover()
            return
        end
        if (rp - refPos).Magnitude > 6 then
            hoverDesyncAt = hoverDesyncAt or nowWall
            if (nowWall - hoverDesyncAt) > 0.5 then
                hoverCF = CFrame.new(rp) * hoverCF.Rotation
                hoverDesyncAt = nil
            end
        else
            hoverDesyncAt = nil
        end

        if regenActive and regenGoal then
            stepToward(regenGoal, dt)
        elseif critFn and tweenLock == 0 and (combatActive or not isExternalBusy()) then
            local ok, goal, look, pitchMode = pcall(critFn)
            if ok and goal and look then
                stepToward(goal, dt)
                local pos = hoverCF.Position
                if pitchMode == "aim" then
                    local dir = look - pos
                    if dir.Magnitude > 0.05 then
                        local u = dir.Unit
                        local upVec = Vector3.new(0, 1, 0)
                        if math.abs(u.Y) > 0.98 then
                            local f = hoverCF.LookVector
                            upVec = Vector3.new(f.X, 0, f.Z)
                            if upVec.Magnitude < 0.05 then upVec = Vector3.new(0, 0, -1) end
                            upVec = upVec.Unit
                        end
                        hoverCF = CFrame.lookAt(pos, pos + u, upVec)
                    end
                else
                    local flat = Vector3.new(look.X, pos.Y, look.Z)
                    if (flat - pos).Magnitude > 0.05 then
                        hoverCF = CFrame.lookAt(pos, flat)
                    end
                    if type(pitchMode) == "number" and pitchMode ~= 0 then
                        hoverCF = hoverCF * CFrame.Angles(math.rad(pitchMode), 0, 0)
                    end
                end
            end
        end

        root.CFrame = hoverCF
        hoverAppliedPos = hoverCF.Position
        if (hoverCF.Position - lastHoverPos).Magnitude > 0.2 then
            lastHoverPos = hoverCF.Position
            markProgress()
        end
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
    end)

    local charConn = lp.CharacterAdded:Connect(function()
        hoverCF = nil
        hoverAppliedPos = nil
        hoverDesyncAt = nil
        regenGoal = nil
        tweenLock = 0
        abortFlag = true
        lastHoverPos = Vector3.new(0, 0, 0)
        markProgress()
    end)

    -- หนีรีเลือดอัตโนมัติ (ยกเว้นตอนขุดหิน): เลือด <= 30% ลอยขึ้น Y=80 ถึง >= 90% ค่อยบินลงกลับระดับเดิม
    local regenThread = task.spawn(function()
        while alive do
            local pct = hpPercent()
            if regenActive then
                if pct >= tuning.regenTargetPct then
                    if hoverCF then
                        local p = hoverCF.Position
                        local goalY = (regenLastPos and regenLastPos.Y) or p.Y
                        regenGoal = Vector3.new(p.X, goalY, p.Z)
                        if math.abs(p.Y - goalY) <= 0.1 then
                            regenActive = false
                            regenGoal = nil
                            regenLastPos = nil
                        end
                    else
                        regenActive = false
                        regenGoal = nil
                        regenLastPos = nil
                    end
                else
                    if not hoverCF then startHover() end
                    if hoverCF then
                        local p = hoverCF.Position
                        regenGoal = Vector3.new(p.X, tuning.regenHeightY, p.Z)
                    end
                end
            else
                local rockMining = store:get("mining") and store:get("mode") == "mine"
                if store:get("mining") and not rockMining and pct <= tuning.regenTriggerPct then
                    regenActive = true
                    ctx.setStatus(ctx.lang.T("statusRegen"))
                    if not hoverCF then startHover() end
                    regenLastPos = hoverCF and hoverCF.Position or nil
                    regenGoal = regenLastPos and Vector3.new(regenLastPos.X, tuning.regenHeightY, regenLastPos.Z) or nil
                end
            end
            task.wait(0.1)
        end
    end)

    local function destroy()
        alive = false
        pcall(task.cancel, regenThread)
        pcall(function() RunService:UnbindFromRenderStep(RENDER_STEP_NAME) end)
        if charConn then charConn:Disconnect(); charConn = nil end
        cancelCombat()
        releaseHover()
    end

    return {
        wallNow = wallNow,
        hrp = hrp,
        getHumanoid = getHumanoid,
        hpPercent = hpPercent,
        getHoverPos = function() return hoverCF and hoverCF.Position or nil end,
        hasHover = function() return hoverCF ~= nil end,
        startHover = startHover,
        releaseHover = releaseHover,
        setCritFn = function(fn) critFn = fn end,
        faceTo = faceTo,
        skillUse = skillUse,
        moveTo = moveTo,
        attackStandPoint = attackStandPoint,
        attackPitchDeg = attackPitchDeg,
        tweenTimeout = tweenTimeout,
        equipPickaxe = equipPickaxe,
        equipWeapon = equipWeapon,
        ensureModeTool = ensureModeTool,
        heldToolMatches = heldToolMatches,
        doToolHit = doToolHit,
        combatAttack = combatAttack,
        cancelCombat = cancelCombat,
        isExternalBusy = isExternalBusy,
        registerBusyCheck = function(fn) busyChecks[#busyChecks + 1] = fn end,
        markProgress = markProgress,
        getIdleTime = function() return os.clock() - lastProgress end,
        setAbort = function(v) abortFlag = v == true end,
        isAborted = function() return abortFlag end,
        destroy = destroy,
    }
end

return Movement
