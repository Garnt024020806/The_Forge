-- ฟีเจอร์ขายแร่และไอเทม: อ่านกระเป๋า Stash กันขายของติดดาว กันขายเกิน keepOre และตรวจผลจริงก่อน/หลัง
local Players = game:GetService("Players")

local Sell = {}

function Sell.create(mineApi, data)
    local lp = Players.LocalPlayer
    local sellRarities = (data and data.SELL_RARITIES) or {}
    local sellBusy = false
    local sellUiRunning = false
    local lastSellAt = 0
    local activeCtx = nil
    local statusCallback = nil

    local function cleanName(n)
        return (tostring(n or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    end

    -- แปลงตัวเลขจำนวนเช่น "1.5k", "2m", "1,234" เป็นตัวเลขจริง; อ่านไม่ได้คืน nil
    local function parseCountText(text)
        if type(text) ~= "string" then return nil end
        local s = text:lower():gsub(",", ""):gsub("%s+", "")
        if s == "" then return nil end
        local plain = tonumber(s)
        if plain then return plain end
        local numPart, suffix = s:match("^(%d+%.?%d*)([kmb])$")
        if numPart then
            local mult = (suffix == "k") and 1000 or (suffix == "m") and 1000000 or 1000000000
            return tonumber(numPart) * mult
        end
        local d = s:match("(%d+%.?%d*)")
        return d and tonumber(d) or nil
    end

    local function stashFrame()
        local pg = lp:FindFirstChildOfClass("PlayerGui")
        if not pg then return nil end
        local node = pg:FindFirstChild("Menu")
        local path = { "Frame", "Frame", "Menus", "Stash" }
        for i = 1, #path do
            node = node and node:FindFirstChild(path[i])
        end
        if node and node:FindFirstChild("Background") then return node end
        for _, d in ipairs(pg:GetDescendants()) do
            if d.Name == "Stash" and d:FindFirstChild("Background") and d:FindFirstChild("TabBar") then
                return d
            end
        end
        return nil
    end

    local function readStashCounts(st)
        st = st or stashFrame()
        if not st then return nil end
        local bar = st:FindFirstChild("TabBar", true)
        local tabs = bar and bar:FindFirstChild("Tabs", true)
        if not tabs then return nil end
        local out = {}
        local names = { "All", "Ore", "Essence", "Quest", "Rune", "Consumables" }
        for i = 1, #names do
            local target = names[i]
            for _, c in ipairs(tabs:GetChildren()) do
                if c:IsA("GuiButton") and c.Name:lower() == target:lower() then
                    local cnt = c:FindFirstChild("Count", true)
                    if cnt and cnt:IsA("TextLabel") then
                        out[target] = parseCountText(cnt.Text)
                    end
                    break
                end
            end
        end
        return out
    end

    local function matchRarityText(txt)
        if type(txt) ~= "string" then return nil end
        local low = cleanName(txt):lower()
        for i = 1, #sellRarities do
            if sellRarities[i]:lower() == low then return sellRarities[i] end
        end
        return nil
    end

    local function isFavHolder(holder)
        for _, root in ipairs({ holder, holder.Parent }) do
            if root then
                for k, v in pairs(root:GetAttributes()) do
                    if tostring(k):lower():find("fav", 1, true) and v == true then return true end
                end
            end
        end
        for _, d in ipairs(holder:GetDescendants()) do
            if d.Name:lower():find("fav", 1, true) then
                if d:IsA("ValueBase") and d.Value == true then return true end
                if d:IsA("GuiObject") and d.Visible then
                    if d:IsA("ImageLabel") or d:IsA("ImageButton") then
                        if (d.ImageTransparency or 0) < 0.99 then return true end
                    else
                        return true
                    end
                end
            end
        end
        return false
    end

    local function readStashItems()
        local st = stashFrame()
        if not st then return {} end
        local oreRarity = mineApi and mineApi.getOreRarityMap() or {}
        local items, seenHolders = {}, {}

        for _, d in ipairs(st:GetDescendants()) do
            if d.Name == "ItemName" and (d:IsA("TextLabel") or d:IsA("TextButton")) then
                local name = cleanName(d.Text)
                local holder = d.Parent
                if name ~= "" and holder and not seenHolders[holder] then
                    seenHolders[holder] = true
                    local qObj = holder:FindFirstChild("Quantity", true)
                        or (holder.Parent and holder.Parent:FindFirstChild("Quantity", true))
                    local qty = qObj and tonumber((tostring(qObj.Text):match("(%d+)") or "")) or nil
                    local counted = qty ~= nil and qty >= 1
                    local rar = oreRarity[name]
                    if not rar then
                        for _, child in ipairs(holder:GetDescendants()) do
                            if child:IsA("TextLabel") or child:IsA("TextButton") then
                                rar = matchRarityText(child.Text)
                                if rar then break end
                            end
                        end
                    end
                    if rar then
                        items[#items + 1] = {
                            name = name,
                            rarity = rar,
                            fav = isFavHolder(holder),
                            count = counted and qty or 1,
                            counted = counted,
                        }
                    end
                end
            end
        end
        return items
    end

    local function setSellStatus(ctx, key, ...)
        local txt = ctx.lang.T(key, ...)
        if statusCallback then pcall(statusCallback, txt) end
        ctx.setStatus(txt)
    end

    local function resultFailed(okCall, res)
        if not okCall or res == false then return true end
        if type(res) == "table" then
            if res.success == false or res.ok == false or res.error ~= nil then return true end
        end
        return false
    end

    local function runSell(ctx, manual)
        if sellBusy then
            if manual then setSellStatus(ctx, "sellBusy") end
            return false, true
        end

        local store = ctx.store
        local selectedList = store:get("sellRarities") or {}
        local selectedMap = {}
        for i = 1, #selectedList do
            selectedMap[selectedList[i]] = true
        end

        local hasRarity = next(selectedMap) ~= nil
        if not hasRarity then
            if manual then setSellStatus(ctx, "sellNoRarity") end
            return false, true
        end

        if not manual then
            local interval = store:get("sellInterval") or 60
            if (ctx.movement.wallNow() - lastSellAt) < interval then
                return true
            end
        end

        if ctx.movement.isExternalBusy() then
            if manual then setSellStatus(ctx, "sellBusy") end
            return false, true
        end

        sellBusy = true
        lastSellAt = ctx.movement.wallNow()

        local okRun, errRun = pcall(function()
            local items = readStashItems()
            local keep = math.max(0, math.floor(tonumber(store:get("keepOre")) or 0))
            local perOre, order = {}, {}

            for i = 1, #items do
                local it = items[i]
                if selectedMap[it.rarity] and not it.fav then
                    local e = perOre[it.name]
                    if not e then
                        e = { name = it.name, count = 0, counted = true }
                        perOre[it.name] = e
                        order[#order + 1] = e
                    end
                    e.count = e.count + math.max(1, math.floor(it.count))
                    if not it.counted then e.counted = false end
                end
            end

            local sellMap, total = {}, 0
            for i = 1, #order do
                local e = order[i]
                local n = e.count
                if keep > 0 then
                    n = e.counted and (e.count - keep) or 0
                end
                if n > 0 then
                    sellMap[e.name] = n
                    total = total + n
                end
            end

            if total == 0 then
                ctx.log:logDecision("sell", "batch", "skip", "ไม่มีแร่ที่ตรงเงื่อนไขหลังหักจำนวนเก็บไว้")
                setSellStatus(ctx, "sellNothing")
                return
            end

            if store:get("dryRun") == true then
                ctx.log:logDecision("sell", "batch", "dry_run", "จะขาย " .. tostring(total) .. " ชิ้น")
                setSellStatus(ctx, "sellDryRun", total)
                return
            end

            setSellStatus(ctx, "sellRunning")

            -- Probe ก่อนขาย: เก็บจำนวนแร่ใน Stash ไว้เทียบหลังขาย
            local beforeProbe = ctx.probe.snapshot(function()
                local c = readStashCounts()
                return c and c.Ore or nil
            end)

            local remotes = ctx.gameDef.remotes
            local candidates = { remotes.sellAnywhere, remotes.sellFallback, remotes.sellMisc }
            local timeout = store:get("sellTimeout") or 3
            local sold = false

            for i = 1, #candidates do
                local def = candidates[i]
                local rf = ctx.gameDef.findRemote(def.service, def.name)
                if rf then
                    local okCall, res = ctx.gameDef.invokeWithTimeout(
                        rf, timeout, function() return ctx.isAlive() end, sellMap
                    )
                    local resolved = (type(res) == "table" and res._status == "Resolved")
                    if not resultFailed(okCall, res) then
                        local verified = true
                        if not resolved and beforeProbe.extra ~= nil then
                            task.wait(1.2)
                            local afterProbe = ctx.probe.snapshot(function()
                                local c = readStashCounts()
                                return c and c.Ore or nil
                            end)
                            local diff = ctx.probe.diffNumber(beforeProbe.extra, afterProbe.extra)
                            if diff ~= nil and diff >= 0 then
                                verified = false
                            end
                        end
                        if verified then
                            sold = true
                            ctx.log:info("sell", "sold_remote", { remote = def.name, items = total })
                            break
                        end
                    elseif res == "timeout" then
                        ctx.log:warn("sell", "remote_timeout", { remote = def.name })
                        break
                    end
                end
            end

            if sold then
                setSellStatus(ctx, "sellDone")
            else
                setSellStatus(ctx, "sellFailed")
            end
        end)

        sellUiRunning = false
        sellBusy = false

        if not okRun then
            ctx.log:error("sell", "run_error", { err = tostring(errRun) })
            setSellStatus(ctx, "sellFailed")
            return false, false
        end
        return true
    end

    local function enable(ctx)
        activeCtx = ctx
        ctx.Spawn(function(gen)
            while ctx.isCurrent(gen) do
                ctx.RunStep(function()
                    if ctx.store:get("autoSell") and ctx.store:get("mining") then
                        return runSell(ctx, false)
                    end
                    return true
                end)
                task.wait(1)
            end
        end)
    end

    local function disable()
        activeCtx = nil
    end

    return {
        id = "sell",
        flag = "autoSell",
        requires = {},
        enable = enable,
        disable = disable,
        isBusy = function() return sellUiRunning end,
        setStatusCallback = function(fn) statusCallback = fn end,
        sellNow = function(ctx)
            task.spawn(function()
                runSell(ctx or activeCtx, true)
            end)
        end,
    }
end

return Sell
