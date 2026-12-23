-- โหมดตีเหล็ก (Forge): ไปแท่นตีเหล็ก เลือกแร่ เริ่มหลอม และกดรับของเมื่อจบ
local Forge = {}

local function digits(text)
    local n = tonumber(tostring(text or ""):match("%d+")) or 0
    return n
end

local function textOf(obj)
    if not obj then return "" end
    local ok, t = pcall(function() return obj.Text end)
    if ok and type(t) == "string" then return t end
    local okV, v = pcall(function() return obj.Value end)
    if okV and type(v) == "string" then return v end
    return ""
end

local function findNamed(root, name, className, visibleOnly, gameUi)
    if not root then return nil end
    local stack = { root }
    local idx = 1
    while idx <= #stack do
        local cur = stack[idx]
        idx = idx + 1
        for _, ch in ipairs(cur:GetChildren()) do
            local okName, n = pcall(function() return ch.Name end)
            if okName and n == name then
                local okClass = not className or ch:IsA(className)
                if okClass and (not visibleOnly or (gameUi and gameUi.guiShown(ch))) then
                    return ch
                end
            end
            if #ch:GetChildren() > 0 then stack[#stack + 1] = ch end
        end
    end
    return nil
end

local function findContains(root, sub, className, visibleOnly, gameUi)
    if not root then return nil end
    sub = sub:lower()
    local stack = { root }
    local idx = 1
    while idx <= #stack do
        local cur = stack[idx]
        idx = idx + 1
        for _, ch in ipairs(cur:GetChildren()) do
            local n = tostring(ch.Name):lower()
            if n:find(sub, 1, true) and (not className or ch:IsA(className))
                and (not visibleOnly or (gameUi and gameUi.guiShown(ch))) then
                return ch
            end
            if #ch:GetChildren() > 0 then stack[#stack + 1] = ch end
        end
    end
    return nil
end

function Forge.create(data)
    local activeCtx = nil
    local busy = false
    local statusFn = nil
    local hookIds = {}
    local hookedModules = {}
    local clickedHammer = setmetatable({}, { __mode = "k" })
    local hammerLayout = nil
    local hammerLayoutAt = 0
    local knownOres = {}

    if data and data.WIKI_ORES then
        for i = 1, #data.WIKI_ORES do
            knownOres[data.WIKI_ORES[i]:lower()] = data.WIKI_ORES[i]
        end
    end

    local function cleanOreName(raw)
        local s = (tostring(raw or ""):gsub("^%s+", ""):gsub("%s+$", ""))
        s = (s:gsub("%s*[xX]%s*%d+$", ""))
        s = (s:gsub("%s*%(%d+%)$", ""))
        s = (s:gsub("%s+$", ""))
        return s
    end

    local function isKnownOre(name)
        return name ~= "" and name ~= "Empty" and knownOres[name:lower()] ~= nil
    end

    local function setStatus(ctx, key)
        local txt = ctx.lang.T(key)
        if statusFn then pcall(statusFn, txt) end
        ctx.setStatus(txt)
    end

    local function enable(ctx)
        activeCtx = ctx

        local function clickAny(btn)
            if not btn then return false end
            if ctx.gameUi.guiSignalClick(btn) then return true end
            return ctx.gameUi.guiClick(btn)
        end

        local function activeNow()
            return activeCtx ~= nil and ctx.isAlive() and ctx.store:get("mining") == true
                and ctx.store:get("mode") == "forge"
        end

        local function playerGui()
            return game:GetService("Players").LocalPlayer:FindFirstChildOfClass("PlayerGui")
        end

        local function forgeGui()
            local pg = playerGui()
            return pg and pg:FindFirstChild("Forge") or nil
        end

        local function forgeStation()
            local prox = workspace:FindFirstChild("Proximity")
            if not prox then return nil end
            local model, part, prompt
            for _, ch in ipairs(prox:GetChildren()) do
                local n = tostring(ch.Name):lower()
                if n:find("forge", 1, true) and not n:find("abyss", 1, true) and not n:find("frost", 1, true) then
                    model = ch
                    part = ch:FindFirstChildWhichIsA("BasePart") or ch.PrimaryPart
                    prompt = ch:FindFirstChildOfClass("ProximityPrompt")
                        or (part and part:FindFirstChildOfClass("ProximityPrompt")) or nil
                    if part or prompt then break end
                end
            end
            return model, part, prompt
        end

        local function minigameVisible(pg)
            pg = pg or playerGui()
            if not pg then return nil, nil end
            local melt = findNamed(pg, "MeltMinigame", "GuiObject", true, ctx.gameUi)
            if melt then return "melt", melt end
            local pour = findNamed(pg, "PourMinigame", "GuiObject", true, ctx.gameUi)
            if pour then return "pour", pour end
            local hammer = findNamed(pg, "HammerMinigame", "GuiObject", true, ctx.gameUi)
            if hammer then return "hammer", hammer end
            return nil, nil
        end

        local function endScreen(pg)
            pg = pg or playerGui()
            if not pg then return nil end
            local es = findNamed(pg, "EndScreen", "GuiObject", true, ctx.gameUi)
            return es
        end

        local function forgeMainButton(fg)
            if not fg then return nil end
            local firstEmpty, firstAny
            local stack = { fg }
            for i = 1, #stack do
                local cur = stack[i]
                for _, ch in ipairs(cur:GetChildren()) do
                    stack[#stack + 1] = ch
                    if ch:IsA("GuiButton") and ch.Name == "Forge" then
                        local title = findNamed(ch, "Title", nil, false, ctx.gameUi)
                        local txt = (textOf(title) .. " " .. textOf(ch)):upper()
                        if txt:find("FORGE", 1, true) or txt:gsub("%s", "") == "" then
                            if ctx.gameUi.guiShown(ch) then return ch end
                            firstEmpty = firstEmpty or ch
                        end
                        firstAny = firstAny or ch
                    end
                end
            end
            return firstEmpty or firstAny
        end

        local function isForgeUiOpen(fg)
            if not fg then return false end
            if fg:IsA("LayerCollector") and fg.Enabled == false then return false end
            if forgeMainButton(fg) and ctx.gameUi.guiShown(forgeMainButton(fg)) then return true end
            local ores = findNamed(fg, "Ores", "GuiObject", true, ctx.gameUi)
            local types = findNamed(fg, "ItemTypes", "GuiObject", true, ctx.gameUi)
            return ores ~= nil or types ~= nil
        end

        local function firePrompt(prompt)
            if not prompt then return false end
            local api = ctx.compat.api
            if api.fireproximityprompt then
                return pcall(api.fireproximityprompt, prompt)
            end
            local ok = pcall(function()
                prompt.HoldDuration = 0
                prompt:InputHoldBegin()
                task.wait(0.05)
                prompt:InputHoldEnd()
            end)
            return ok
        end

        local function waitForForgeStart(timeout)
            local t0 = os.clock()
            while (os.clock() - t0) < timeout do
                if not activeNow() then return false end
                local pg = playerGui()
                if minigameVisible(pg) or endScreen(pg) then return true end
                task.wait(0.06)
            end
            return false
        end

        local function openForge()
            local pg = playerGui()
            if endScreen(pg) or minigameVisible(pg) then return true, "in_progress" end
            local fg = forgeGui()
            if isForgeUiOpen(fg) then return true, "ui" end
            local model, part, prompt = forgeStation()
            if not (part or prompt) then return false, "no_station" end
            local root = ctx.movement.hrp()
            if part and root and (part.Position - root.Position).Magnitude > 10 then
                ctx.movement.moveTo(part.Position, activeNow, true)
            end
            local fired = false
            if prompt then fired = firePrompt(prompt) end
            if not fired or true then
                local t0 = os.clock()
                local invoked = false
                while (os.clock() - t0) < 4 do
                    if not activeNow() then return false, "stopped" end
                    local pg2 = playerGui()
                    if endScreen(pg2) or minigameVisible(pg2) or isForgeUiOpen(forgeGui()) then
                        return true, "open"
                    end
                    if not invoked and (os.clock() - t0) > 1.2 then
                        invoked = true
                        local r = ctx.gameDef.remotes.forgeProximity
                        local rf = ctx.gameDef.findRemote(r.service, r.name, 0)
                        if rf and model then
                            ctx.gameDef.invokeWithTimeout(rf, 5, activeNow, model)
                        end
                    end
                    task.wait(0.08)
                end
            end
            return false, "open_failed"
        end

        local function readOreCards(fg)
            local out = {}
            if not fg then return out end
            local ores = findNamed(fg, "Ores", "GuiObject", true, ctx.gameUi)
            if not ores then return out end
            local container = ores:FindFirstChild("TemplateParent") or ores
            local seen = {}
            for _, child in ipairs(container:GetChildren()) do
                local label = findNamed(child, "ItemName", nil, false, ctx.gameUi)
                if label then
                    local name = cleanOreName(textOf(label))
                    if isKnownOre(name) and not seen[child] then
                        seen[child] = true
                        local qtyLabel = findNamed(child, "Quantity", nil, false, ctx.gameUi)
                        local qty = qtyLabel and math.max(1, digits(textOf(qtyLabel))) or 1
                        local btn = ctx.gameUi.findClickableButton(child)
                        out[#out + 1] = { name = knownOres[name:lower()], count = qty, btn = btn }
                    end
                end
            end
            return out
        end

        local function readStash()
            local pool = {}
            local pg = playerGui()
            local menu = pg and pg:FindFirstChild("Menu")
            local frame = menu and menu:FindFirstChild("Frame")
            local inner = frame and frame:FindFirstChild("Frame")
            local menus = inner and inner:FindFirstChild("Menus")
            local stash = menus and menus:FindFirstChild("Stash")
            if not stash then return pool end
            local root = stash:FindFirstChild("Background") or stash:FindFirstChild("TabBar") or stash
            local seen = {}
            local stack = { root }
            for i = 1, #stack do
                local cur = stack[i]
                for _, ch in ipairs(cur:GetChildren()) do
                    stack[#stack + 1] = ch
                    if ch.Name == "ItemName" then
                        local holder = ch.Parent or ch
                        if not seen[holder] then
                            seen[holder] = true
                            local name = cleanOreName(textOf(ch))
                            if isKnownOre(name) then
                                local qtyLabel = findNamed(holder, "Quantity", nil, false, ctx.gameUi)
                                local qty = qtyLabel and math.max(1, digits(textOf(qtyLabel))) or 1
                                local key = knownOres[name:lower()]
                                pool[key] = math.max(pool[key] or 0, qty)
                            end
                        end
                    end
                end
            end
            return pool
        end

        local function readOrePool(fg)
            local pool = readStash()
            local cards = readOreCards(fg)
            for i = 1, #cards do
                local c = cards[i]
                pool[c.name] = math.max(pool[c.name] or 0, c.count)
            end
            return pool, cards
        end

        local function buildRecipe(pool)
            local rows = {}
            for name, count in pairs(pool) do
                if count > 0 then rows[#rows + 1] = { name = name, count = count } end
            end
            table.sort(rows, function(a, b)
                if a.count ~= b.count then return a.count > b.count end
                return a.name < b.name
            end)
            local isGolem = ctx.store:get("forgeItemType") == "Golem"
            local maxTypes = isGolem and 3 or 4
            local minWant = isGolem and 10 or 3
            local want = math.clamp(ctx.store:get("forgeOresPerForge") or 4, minWant, 10)
            local picked = {}
            for i = 1, math.min(#rows, maxTypes) do picked[#picked + 1] = rows[i] end
            local total = 0
            for i = 1, #picked do total = total + picked[i].count end
            if total < minWant then return nil end
            local recipe = {}
            local left = {}
            for i = 1, #picked do left[i] = picked[i].count end
            local idx = 1
            while #recipe < want do
                local placed = false
                for i = 1, #picked do
                    if left[i] > 0 and #recipe < want then
                        recipe[#recipe + 1] = picked[i].name
                        left[i] = left[i] - 1
                        placed = true
                    end
                end
                if not placed then break end
                idx = idx + 1
                if idx > 100 then break end
            end
            if #recipe < minWant then return nil end
            return recipe
        end

        local function selectItemType(kind)
            local pg = playerGui()
            local fg = forgeGui()
            if not fg then return false end
            local types = findNamed(fg, "ItemTypes", nil, false, ctx.gameUi) or findNamed(pg, kind, "GuiButton", false, ctx.gameUi)
            if not types then return false end
            local btn = types:IsA("GuiButton") and types or findNamed(types, kind, "GuiButton", false, ctx.gameUi)
            if not btn then return false end
            local locked = btn:FindFirstChild("Locked")
            if locked and ctx.gameUi.guiShown(locked) then return false end
            if clickAny(btn) then
                task.wait(0.12)
                return true
            end
            return false
        end

        local function tryRemoteStart(recipe)
            local rem = ctx.gameDef.remotes
            local startRF = ctx.gameDef.findRemote(rem.forgeStart.service, rem.forgeStart.name, 0)
            local seqRF = ctx.gameDef.findRemote(rem.forgeSequence.service, rem.forgeSequence.name, 0)
            if not (startRF or seqRF) then return false end
            local model = forgeStation()
            if startRF then ctx.gameDef.invokeWithTimeout(startRF, 8, activeNow, model) end
            if seqRF then
                ctx.gameDef.invokeWithTimeout(seqRF, 8, activeNow, "Melt", {
                    ItemType = ctx.store:get("forgeItemType"),
                    Ores = recipe,
                })
            end
            return waitForForgeStart(1.5)
        end

        local function clickForgeByUi(recipe)
            local pg = playerGui()
            local fg = forgeGui()
            if not fg then return false end
            local kind = ctx.store:get("forgeItemType") or "Weapon"
            if not selectItemType(kind) and kind == "Golem" then return false end
            local cards = readOreCards(fg)
            local byName = {}
            for i = 1, #cards do byName[cards[i].name] = cards[i] end
            local counts = {}
            for i = 1, #recipe do counts[recipe[i]] = (counts[recipe[i]] or 0) + 1 end
            for name, cnt in pairs(counts) do
                local card = byName[name]
                if card and card.btn then
                    for _ = 1, cnt do
                        clickAny(card.btn)
                        task.wait(0.05)
                        if not activeNow() then return false end
                    end
                end
            end
            task.wait(0.15)
            local mainBtn = forgeMainButton(fg)
            if mainBtn then clickAny(mainBtn) end
            return waitForForgeStart(2)
        end

        local function acceptEndScreen(es)
            local accept = findNamed(es, "AcceptButton", "GuiButton", true, ctx.gameUi)
            if not accept then
                local stack = { es }
                for i = 1, #stack do
                    local cur = stack[i]
                    for _, ch in ipairs(cur:GetChildren()) do
                        stack[#stack + 1] = ch
                        if ch:IsA("GuiButton") then
                            local title = findNamed(ch, "Title", nil, false, ctx.gameUi)
                            local txt = (textOf(title) .. " " .. textOf(ch)):lower()
                            if txt:find("accept", 1, true) then accept = ch; break end
                        end
                    end
                    if accept then break end
                end
            end
            if not accept then return false end
            clickAny(accept)
            return true
        end

        local function craftOnce()
            if ctx.store:get("dryRun") then
                ctx.log:logDecision("forge", "craft", "dryRun", "จะเปิดแท่นตีเหล็กและเริ่มหลอม")
                setStatus(ctx, "forgeDryRun")
                return true
            end
            local okOpen, why = openForge()
            if not okOpen then
                setStatus(ctx, why == "no_station" and "forgeNoStation" or "forgeFailed")
                ctx.log:warn("forge", "open_failed", { why = tostring(why) })
                return false
            end
            if not activeNow() then return false end
            local pg = playerGui()
            local es = endScreen(pg)
            if not es and why ~= "in_progress" then
                local pool, cards = readOrePool(forgeGui())
                local recipe = buildRecipe(pool)
                if not recipe then
                    setStatus(ctx, "forgeNeedOre")
                    ctx.log:info("forge", "need_ore", {})
                    return false
                end
                selectItemType(ctx.store:get("forgeItemType") or "Weapon")
                if not activeNow() then return false end
                setStatus(ctx, "forgeWorking")
                local started = tryRemoteStart(recipe)
                if not started then started = clickForgeByUi(recipe) end
                if not started then
                    setStatus(ctx, "forgeFailed")
                    ctx.log:warn("forge", "start_failed", {})
                    return false
                end
                setStatus(ctx, "forgeStarted")
            end
            local t0 = os.clock()
            while activeNow() and not endScreen(playerGui()) and (os.clock() - t0) < 45 do
                task.wait(0.12)
            end
            if not activeNow() then return false end
            es = endScreen(playerGui())
            if not es then
                setStatus(ctx, "forgeFailed")
                return false
            end
            local itemLabel = findNamed(es, "ItemName", nil, false, ctx.gameUi)
            local itemName = textOf(itemLabel)
            if not ctx.store:get("forgeDoAccept") then
                setStatus(ctx, "forgeEndScreenManual")
                local t1 = os.clock()
                while activeNow() and endScreen(playerGui()) and (os.clock() - t1) < 30 do
                    task.wait(0.2)
                end
                return endScreen(playerGui()) == nil
            end
            if not acceptEndScreen(es) then
                setStatus(ctx, "forgeEndScreenManual")
                return false
            end
            local t2 = os.clock()
            while activeNow() and endScreen(playerGui()) and (os.clock() - t2) < 3 do
                task.wait(0.1)
            end
            ctx.log:info("forge", "crafted", { item = itemName })
            setStatus(ctx, "forgeDone")
            return true
        end

        local function removeHooks()
            for i = #hookIds, 1, -1 do
                pcall(function() ctx.hooks:remove(hookIds[i]) end)
            end
            hookIds = {}
            hookedModules = {}
        end

        local function installHooks()
            if not ctx.store:get("forgePerfect") then return end
            local api = ctx.compat.api
            if type(api.hookfunction) ~= "function" then
                ctx.log:warn("forge", "no_hookfunction", {})
                return
            end
            local rs = game:GetService("ReplicatedStorage")
            for _, mod in ipairs(rs:GetDescendants()) do
                if mod:IsA("ModuleScript") then
                    local lname = mod.Name:lower()
                    local isMelt = lname:find("meltminigame", 1, true) ~= nil
                    local isPour = lname:find("pourminigame", 1, true) ~= nil
                    if (isMelt or isPour) and not hookedModules[mod] then
                        hookedModules[mod] = true
                        local okReq, tbl = pcall(require, mod)
                        if okReq and type(tbl) == "table" then
                            local target = rawget(tbl, "Start")
                            if type(target) == "function" then
                                local handler = function(a1, a2, a3)
                                    if not activeNow() or not ctx.store:get("forgePerfect") then
                                        return ctx.hookPass
                                    end
                                    if isMelt and not ctx.store:get("forgeDoMelt") then return ctx.hookPass end
                                    if isPour and not ctx.store:get("forgeDoPour") then return ctx.hookPass end
                                    local data = (type(a2) == "table" and tonumber(a2.RequiredTime) ~= nil) and a2
                                        or ((type(a1) == "table" and tonumber(a1.RequiredTime) ~= nil) and a1 or nil)
                                    if not data then return ctx.hookPass end
                                    local req = tonumber(data.RequiredTime) or 0
                                    if req <= 0 then return ctx.hookPass end
                                    local startTime = data.StartTime
                                    if type(startTime) ~= "number" then
                                        local okNow, nowV = pcall(function() return workspace:GetServerTimeNow() end)
                                        startTime = okNow and nowV or os.time()
                                    end
                                    task.wait(req)
                                    return startTime + req
                                end
                                local id = ctx.hooks:add("function", target, nil, handler)
                                if id then hookIds[#hookIds + 1] = id end
                            end
                        end
                    end
                end
            end
        end

        -- กดโน้ตเป๊ะจังหวะในมินิเกมตีเหล็ก และกดแม่พิมพ์/ของใน Debris
        local lastPulseAt = 0
        local lastHammerSearch = -1
        ctx.Connect(game:GetService("RunService").RenderStepped, function()
            if not activeNow() or ctx.store:get("dryRun") then return end
            local now = os.clock()
            if now - lastPulseAt < 0.035 then return end
            lastPulseAt = now
            local pg = playerGui()
            if not pg or endScreen(pg) then return end
            if ctx.store:get("forgeDoHammer") then
                local hammer = hammerLayout
                if not (hammer and hammer.Parent and ctx.gameUi.guiShown(hammer)) then
                    hammer = nil
                    if (now - lastHammerSearch) >= 0.25 then
                        lastHammerSearch = now
                        hammer = findNamed(pg, "HammerMinigame", "GuiObject", true, ctx.gameUi)
                        hammerLayout = hammer
                        hammerLayoutAt = 0
                    end
                end
                if hammer then
                    if (now - hammerLayoutAt) > 0.5 then
                        hammerLayoutAt = now
                        for k in pairs(clickedHammer) do
                            if k.Parent == nil then clickedHammer[k] = nil end
                        end
                        for _, d in ipairs(hammer:GetDescendants()) do
                            if d:IsA("GuiButton") and not clickedHammer[d] and ctx.gameUi.guiShown(d) then
                                local frame = d:FindFirstChildWhichIsA("GuiObject") or d
                                local circle = frame:FindFirstChild("Circle")
                                local cs, fs = frame.Size, circle and circle.Size
                                if fs and cs and cs.X.Scale > 0 and cs.Y.Scale > 0 and fs.X.Scale > 0 and fs.Y.Scale > 0
                                    and cs.X.Scale <= fs.X.Scale and cs.Y.Scale <= fs.Y.Scale
                                    and cs.X.Scale / fs.X.Scale >= 0.95 and cs.Y.Scale / fs.Y.Scale >= 0.95 then
                                    clickedHammer[d] = true
                                    clickAny(d)
                                end
                            end
                        end
                    end
                end
            end
        end)

        -- กด Mold และชิ้นงานใน Debris
        ctx.Spawn(function(gen)
            local mold, moldStarted, moldClicks, lastMoldClick = nil, 0, 0, 0
            local glowClicks = {}
            while ctx.isCurrent(gen) do
                local okStep = ctx.RunStep(function()
                    if not activeNow() or ctx.store:get("dryRun") then
                        task.wait(0.2)
                        return true
                    end
                    local debris = workspace:FindFirstChild("Debris")
                    if not debris then task.wait(0.2); return true end
                    if ctx.store:get("forgeDoMold") then
                        local m = debris:FindFirstChild("Mold")
                        if not m then
                            for _, ch in ipairs(debris:GetChildren()) do
                                if ch:IsA("BasePart") and tostring(ch.Name):lower():find("mold", 1, true) then
                                    m = ch; break
                                end
                            end
                        end
                        local now = os.clock()
                        if m ~= mold then mold = m; moldStarted = now; moldClicks = 0 end
                        if m and moldClicks < 20 and (now - lastMoldClick) >= 0.4 then
                            lastMoldClick = now
                            moldClicks = moldClicks + 1
                            local cd = m:FindFirstChildOfClass("ClickDetector")
                            if cd and ctx.compat.api.fireclickdetector then
                                pcall(ctx.compat.api.fireclickdetector, cd)
                            else
                                local prompt = m:FindFirstChildOfClass("ProximityPrompt")
                                if prompt then firePrompt(prompt) end
                            end
                        end
                    end
                    if ctx.store:get("forgeDoHammer") then
                        for _, ch in ipairs(debris:GetChildren()) do
                            if ch:IsA("BasePart") and ch.Name ~= "Mold" then
                                local glow = ch:FindFirstChild("SwordGlow")
                                local n = glowClicks[ch] or 0
                                if glow and n < 3 then
                                    glowClicks[ch] = n + 1
                                    local cd = ch:FindFirstChildOfClass("ClickDetector") or glow:FindFirstChildOfClass("ClickDetector")
                                    if cd and ctx.compat.api.fireclickdetector then
                                        pcall(ctx.compat.api.fireclickdetector, cd)
                                    else
                                        local prompt = ch:FindFirstChildOfClass("ProximityPrompt")
                                        if prompt then firePrompt(prompt) end
                                    end
                                end
                            end
                        end
                    end
                    return true
                end)
                task.wait(okStep and 0.15 or 0.5)
            end
        end)

        ctx.Spawn(function(gen)
            local nextTry = 0
            local lastHookScan = 0
            local shownDry = false
            while ctx.isCurrent(gen) do
                ctx.RunStep(function()
                    if not activeNow() then
                        removeHooks()
                        busy = false
                        shownDry = false
                        task.wait(0.25)
                        return true
                    end
                    local nowScan = os.clock()
                    if (nowScan - lastHookScan) >= 2 then
                        lastHookScan = nowScan
                        installHooks()
                    end
                    if busy then task.wait(0.1); return true end
                    if ctx.movement.isExternalBusy() then task.wait(0.2); return true end
                    local now = os.clock()
                    if now < nextTry then return true end
                    if ctx.store:get("dryRun") then
                        if not shownDry then
                            shownDry = true
                            ctx.log:logDecision("forge", "cycle", "dryRun", "โหมดตีเหล็กพร้อมทำงาน (โหมดทดลอง)")
                            setStatus(ctx, "forgeDryRun")
                        end
                        return true
                    end
                    busy = true
                    local okCraft = craftOnce()
                    busy = false
                    nextTry = os.clock() + (okCraft and 0.4 or 12)
                    return true
                end)
                task.wait(0.2)
            end
        end)

        ctx.log:info("forge", "enabled", {})
    end

    local function disable()
        if activeCtx then
            for i = #hookIds, 1, -1 do
                pcall(function() activeCtx.hooks:remove(hookIds[i]) end)
            end
        end
        hookIds = {}
        hookedModules = {}
        clickedHammer = setmetatable({}, { __mode = "k" })
        hammerLayout = nil
        busy = false
        activeCtx = nil
    end

    return {
        id = "forge",
        enable = enable,
        disable = disable,
        setStatusCallback = function(fn) statusFn = fn end,
        busyCheck = function() return busy end,
    }
end

return Forge
