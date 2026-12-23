-- เก็บรางวัลอัตโนมัติจากทุกระบบ (รหัส, จดหมาย, เลเวล, เหรียญ, บอร์ดภารกิจ, ล็อกอินรายวัน, แท่นบูชา, กลุ่ม, ฮาร์ธ, กิจกรรมกลับมาเล่น)
local Claims = {}

function Claims.create()
    local statusFn = nil

    local function setStatus(ctx, key)
        local txt = ctx.lang.T(key)
        if statusFn then pcall(statusFn, txt) end
        ctx.setStatus(txt)
    end

    local function parseReply(res)
        local okN, failN, lastMsg = 0, 0, nil
        local function add(t)
            if type(t) ~= "table" then return false end
            if t.Ok == true then okN = okN + 1 end
            if t.Ok == false then failN = failN + 1 end
            if type(t.Message) == "string" and t.Message ~= "" then lastMsg = t.Message end
            return t.Ok ~= nil or type(t.Message) == "string"
        end
        if type(res) ~= "table" then return nil end
        if add(res) then return okN, failN, lastMsg end
        if type(res[1]) == "table" then
            for i = 1, #res do
                if add(res[i]) then return okN, failN, lastMsg end
            end
        end
        return nil
    end

    local function enable(ctx)
        local gr = ctx.gameDef.claimRemotes

        local function invoke(def, ...)
            local rf = ctx.gameDef.findRemote(def.service, def.name, 0.5)
            if not rf then return false, nil, "missing" end
            local ok, res = ctx.gameDef.invokeWithTimeout(rf, 8, function() return ctx.isAlive() end, ...)
            return ok, res, (not ok) and "failed" or nil
        end

        local function callClaim(def, ...)
            if ctx.store:get("dryRun") then
                ctx.log:logDecision("claims", def.service .. "." .. def.name, "dryRun", "จะเก็บรางวัล")
                return true, nil, 0, 0
            end
            local ok, res, err = invoke(def, ...)
            if not ok then return false, err or "failed", 0, 0 end
            local okN, failN, msg = parseReply(res)
            if okN then return okN > 0 or failN == 0, msg, okN, failN end
            return true, nil, 0, 0
        end

        local function waitIfActive(sec)
            task.wait(sec)
            return ctx.isAlive()
        end

        local tasks = {
            { name = "codex", run = function()
                local ok, msg = callClaim(gr.codex)
                return ok, msg
            end },
            { name = "mail", run = function()
                if ctx.store:get("dryRun") then
                    ctx.log:logDecision("claims", "mail", "dryRun", "จะเปิดกล่องจดหมาย")
                    return true, nil
                end
                local ok, res = invoke(gr.mailList)
                if not ok then return false, "mail_list_failed" end
                local mailbox = type(res) == "table" and (res.Mails or res[1] or res) or nil
                if type(mailbox) ~= "table" then return true, nil end
                local attempted, claimed = 0, 0
                for _, mail in ipairs(mailbox) do
                    if type(mail) == "table" and type(mail.Id) == "string" and mail.Id ~= ""
                        and mail.Claimable == true and mail.Claimed ~= true and mail.Expired ~= true then
                        attempted = attempted + 1
                        local okC, resC = invoke(gr.mailClaim, mail.Id)
                        local okN = okC and select(1, parseReply(resC))
                        if okN and okN > 0 then claimed = claimed + 1 end
                        if not waitIfActive(0.2) then return false, "stopped" end
                    end
                end
                return attempted == 0 or claimed > 0, nil
            end },
            { name = "level", run = function()
                local ok, msg = callClaim(gr.level)
                return ok, msg
            end },
            { name = "medal", run = function()
                if ctx.store:get("dryRun") then
                    ctx.log:logDecision("claims", "medal", "dryRun", "จะเช็คเหรียญ")
                    return true, nil
                end
                local ok, res = invoke(gr.medalCheck)
                if not ok then return false, "medal_check_failed" end
                local entries = {}
                if type(res) == "table" then
                    for k, v in pairs(res) do
                        if type(k) == "number" then
                            entries[#entries + 1] = v
                        elseif type(k) == "string" then
                            if v == true then
                                entries[#entries + 1] = k
                            elseif type(v) == "table" then
                                entries[#entries + 1] = v
                            end
                        end
                    end
                end
                if #entries == 0 then
                    local okC, msg = callClaim(gr.medalClaim)
                    return okC, msg
                end
                local any = false
                for i = 1, #entries do
                    local entry = entries[i]
                    local id = type(entry) == "table" and (entry.id or entry.medalId or entry.Id or entry.MedalId or entry.name or entry.Name) or entry
                    local okC = callClaim(gr.medalClaim, id)
                    if okC then any = true end
                    if not waitIfActive(0.2) then return false, "stopped" end
                end
                return any, nil
            end },
            { name = "questBoard", run = function()
                local okQ, msgQ = callClaim(gr.questClaim)
                if okQ then return true, msgQ end
                local okC, msgC = callClaim(gr.chestClaim)
                return okC, msgC or msgQ
            end },
            { name = "daily", run = function()
                local ok, msg = callClaim(gr.daily)
                return ok, msg
            end },
            { name = "altar", run = function()
                local ok, msg = callClaim(gr.altarOffer)
                if ok then return true, msg end
                local ok2, msg2 = callClaim(gr.altarClaim)
                return ok2, msg2 or msg
            end },
            { name = "group", run = function()
                local ok, msg = callClaim(gr.groupCheck)
                if ok then return true, msg end
                local ok2, msg2 = callClaim(gr.groupClaim)
                return ok2, msg2 or msg
            end },
            { name = "returning", run = function()
                local ok, msg = callClaim(gr.returningQuest)
                if ok then return true, msg end
                local ok2, msg2 = callClaim(gr.returningTier)
                return ok2, msg2 or msg
            end },
            { name = "hearth", run = function()
                local pg = game:GetService("Players").LocalPlayer:FindFirstChildOfClass("PlayerGui")
                local ep = pg and pg:FindFirstChild("EventPageV2")
                local win = ep and ep:FindFirstChild("Window")
                local frame = win and win:FindFirstChild("Frame")
                local content = frame and frame:FindFirstChild("Content")
                local frost = content and content:FindFirstChild("Frostforge")
                local pages = frost and frost:FindFirstChild("Pages")
                local hearth = pages and pages:FindFirstChild("Hearth")
                if not hearth then return false, "hearth_not_open" end
                local ready = 0
                for i = 1, 3 do
                    local btn = hearth:FindFirstChild("Open" .. i)
                    if btn and btn:IsA("GuiButton") and btn.Visible and btn.Active and btn.Interactable then
                        if ctx.store:get("dryRun") then
                            ctx.log:logDecision("claims", "hearth", "dryRun", "จะกดรับรางวัล Hearth")
                        else
                            ctx.gameUi.guiSignalClick(btn)
                            ready = ready + 1
                            if not waitIfActive(0.25) then return false, "stopped" end
                        end
                    end
                end
                if ctx.store:get("dryRun") then return true, nil end
                return ready > 0, nil
            end },
        }

        ctx.Spawn(function(gen)
            local first = true
            while ctx.isCurrent(gen) do
                if not ctx.isAlive() then break end
                local waitSec = ctx.store:get("claimInterval") or 30
                if first or waitSec > 0 then
                    first = false
                    setStatus(ctx, "claimBusy")
                    local done = 0
                    for i = 1, #tasks do
                        if not ctx.isCurrent(gen) then return end
                        local t = tasks[i]
                        local ok = ctx.RunStep(function()
                            return t.run()
                        end)
                        if ok then done = done + 1 end
                        if not ctx.isCurrent(gen) then return end
                        task.wait(0.15)
                    end
                    ctx.log:info("claims", "done", { tasks = done })
                    setStatus(ctx, "claimDone")
                end
                local waited = 0
                while ctx.isCurrent(gen) and waited < (ctx.store:get("claimInterval") or 30) do
                    task.wait(0.5)
                    waited = waited + 0.5
                end
            end
        end)

        ctx.log:info("claims", "enabled", {})
    end

    local function disable()
    end

    return {
        id = "claims",
        flag = "autoClaim",
        enable = enable,
        disable = disable,
        setStatusCallback = function(fn) statusFn = fn end,
    }
end

return Claims
