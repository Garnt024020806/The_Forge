-- โครงกลางคุมเปิด/ปิดฟีเจอร์: generation counter, breaker, compat check, วัดเวลา, และเก็บกวาดครบ
local FeatureManager = {}

function FeatureManager.new(ctx)
    local records = {}

    local function createSubCtx(rec)
        local sub = {
            store = ctx.store,
            lang = ctx.lang,
            log = ctx.log,
            compat = ctx.compat,
            config = ctx.config,
            gameDef = ctx.gameDef,
            data = ctx.data,
            defaultLoaderUrl = ctx.defaultLoaderUrl,
            hooks = ctx.hooks,
            collision = ctx.collision,
            gameUi = ctx.gameUi,
            movement = ctx.movement,
            probe = ctx.probe,
            hookPass = ctx.hookPass,
            setStatus = ctx.setStatus,
            isAlive = function()
                return ctx.isAlive() and rec.running
            end,
            getGeneration = function()
                return rec.gen
            end,
            isCurrent = function(g)
                return ctx.isAlive() and rec.running and rec.gen == g
            end,
            isDryRun = function()
                return ctx.store:get("dryRun") == true
            end,
        }

        function sub.Connect(signal, fn)
            local conn = signal:Connect(fn)
            rec.conns[#rec.conns + 1] = conn
            return conn
        end

        function sub.Spawn(fn)
            local myGen = rec.gen
            local th = task.spawn(function()
                local ok, err = pcall(fn, myGen)
                if not ok and rec.running and rec.gen == myGen then
                    ctx.log:error(rec.id, "thread_error", { err = tostring(err) })
                    rec.breaker:record(false, err, false)
                end
            end)
            rec.threads[#rec.threads + 1] = th
            return th
        end

        function sub.RunStep(fn)
            if not rec.breaker:canRun() then
                return false, "breaker_open"
            end
            local t0 = os.clock()
            local ok, res, expected = pcall(fn)
            local ms = (os.clock() - t0) * 1000
            ctx.log:observe("feature." .. rec.id, ms)
            if not ok then
                ctx.log:error(rec.id, "step_error", { err = tostring(res) })
                rec.breaker:record(false, res, false)
                return false, res
            end
            if res == false and expected then
                rec.breaker:record(false, "expected", true)
            else
                rec.breaker:record(true)
            end
            return true, res
        end

        return sub
    end

    local function cleanupRecord(rec)
        rec.running = false
        rec.gen = rec.gen + 1
        for i = #rec.threads, 1, -1 do
            pcall(task.cancel, rec.threads[i])
        end
        table.clear(rec.threads)
        for i = #rec.conns, 1, -1 do
            pcall(function() rec.conns[i]:Disconnect() end)
        end
        table.clear(rec.conns)
        if type(rec.mod.disable) == "function" then
            local ok, err = pcall(rec.mod.disable)
            if not ok then
                ctx.log:warn(rec.id, "disable_error", { err = tostring(err) })
            end
        end
    end

    local function register(def)
        local id = def.id
        local tuning = ctx.gameDef and ctx.gameDef.config.tuning or {}
        local rec = {
            id = id,
            flag = def.flag,
            requires = def.requires or {},
            mod = def,
            running = false,
            disabledByHealth = false,
            gen = 0,
            threads = {},
            conns = {},
            unsub = nil,
            breaker = ctx.Breaker.new({
                window = tuning.breakerWindowSec or 60,
                maxErrors = tuning.breakerMaxErrors or 5,
                openFor = tuning.breakerOpenSec or 30,
                onTrip = function(n)
                    ctx.log:warn(id, "breaker_open", { errors = n })
                    ctx.setStatus(ctx.lang.T("healthFeaturePaused"))
                end,
                onReset = function()
                    ctx.log:info(id, "breaker_closed")
                    ctx.setStatus(ctx.lang.T("healthFeatureRecovered"))
                end,
            }),
        }

        local function startFeature()
            if rec.running then return true end
            if rec.disabledByHealth then
                ctx.log:warn(id, "blocked_health")
                return false, "disabled_by_health"
            end
            local okApi, missing = ctx.compat.hasRequired(rec.requires)
            if not okApi then
                ctx.log:warn(id, "missing_api", { missing = missing })
                return false, "missing_api: " .. tostring(missing)
            end
            rec.running = true
            rec.gen = rec.gen + 1
            rec.breaker:reset()
            local subCtx = createSubCtx(rec)
            local ok, err = pcall(rec.mod.enable, subCtx)
            if not ok then
                ctx.log:error(id, "enable_error", { err = tostring(err) })
                cleanupRecord(rec)
                return false, tostring(err)
            end
            ctx.log:info(id, "enabled")
            return true
        end

        local function stopFeature()
            if not rec.running then return end
            cleanupRecord(rec)
            ctx.log:info(id, "disabled")
        end

        if rec.flag then
            rec.unsub = ctx.store:subscribe(rec.flag, function(val)
                if val then
                    local ok = startFeature()
                    if not ok then
                        ctx.store:set(rec.flag, false, true)
                    end
                else
                    stopFeature()
                end
            end)
        end

        rec.start = startFeature
        rec.stop = stopFeature
        records[id] = rec
        return rec
    end

    local function disableByHealth(id)
        local rec = records[id]
        if not rec then return end
        rec.disabledByHealth = true
        rec.stop()
        if rec.flag then
            ctx.store:set(rec.flag, false)
        end
    end

    local function getActiveNames()
        local out = {}
        for id, rec in pairs(records) do
            if rec.running then out[#out + 1] = id end
        end
        table.sort(out)
        return out
    end

    local function getPausedNames()
        local out = {}
        for id, rec in pairs(records) do
            local st = rec.breaker:status()
            if st == "open" then out[#out + 1] = id end
        end
        table.sort(out)
        return out
    end

    local function stopAll()
        for _, rec in pairs(records) do
            if rec.unsub then
                rec.unsub()
                rec.unsub = nil
            end
            rec.stop()
        end
    end

    return {
        register = register,
        get = function(id) return records[id] end,
        disableByHealth = disableByHealth,
        getActiveNames = getActiveNames,
        getPausedNames = getPausedNames,
        stopAll = stopAll,
    }
end

return FeatureManager
