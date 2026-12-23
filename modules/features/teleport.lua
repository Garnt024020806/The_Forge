-- ฟีเจอร์วาร์ปเกาะ 1-4, วาร์ป Waypoint และตัวสแกนรายชื่อ remote แบบอ่านอย่างเดียว
local Teleport = {}

function Teleport.create(ctx, data)
    local busy = false
    local statusFn = nil

    local function setTpStatus(key)
        local txt = ctx.lang.T(key)
        if statusFn then pcall(statusFn, txt) end
        ctx.setStatus(txt)
    end

    local function travelIsland(num)
        if busy or not ctx.isAlive() then return end
        local island = data and data.ISLANDS and data.ISLANDS[num]
        if not island then
            setTpStatus("tpFailed")
            return
        end

        local rTool = ctx.gameDef.remotes.toolActivated
        local rTp = ctx.gameDef.remotes.teleportIsland
        local rSrv = ctx.gameDef.remotes.getServers

        local toolRF = ctx.gameDef.findRemote(rTool.service, rTool.name)
        if not toolRF then
            setTpStatus("tpPortalMissing")
            return
        end
        local tpRF = ctx.gameDef.findRemote(rTp.service, rTp.name)
        if not tpRF then
            setTpStatus("tpMissing")
            return
        end

        busy = true
        ctx.store:set("mining", false)
        ctx.movement.releaseHover()
        setTpStatus("tpWorking")

        -- ถ้าผู้ใช้ใส่ลิงก์สคริปต์และ executor รองรับ queue_on_teleport จะต่อคิวเปิดอัตโนมัติหลังย้ายเกาะ
        local queued = false
        local url = tostring(ctx.store:get("loaderUrl") or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if url ~= "" then
            local safe = url:gsub("\\", "\\\\"):gsub('"', '\\"')
            queued = ctx.compat.queueOnTeleport(string.format('loadstring(game:HttpGet("%s"))()', safe))
        end

        local timeout = ctx.store:get("waypointTimeout") or 8
        local aliveFn = function() return ctx.isAlive() end

        -- ขั้น 1: วางประตูวาร์ปก่อน
        local okPortal = ctx.gameDef.invokeWithTimeout(
            toolRF, timeout, aliveFn, ctx.gameDef.config.target.portalArg
        )
        if not okPortal then
            busy = false
            setTpStatus("tpFailed")
            return
        end
        task.wait(0.4)

        -- ขั้น 2: ขอรายชื่อเซิร์ฟเวอร์ของเกาะปลายทาง (ถ้ามี)
        local srvRF = ctx.gameDef.findRemote(rSrv.service, rSrv.name)
        if srvRF then
            ctx.gameDef.invokeWithTimeout(srvRF, 5, aliveFn, island.name)
        end

        -- ขั้น 3: สั่งย้ายเกาะ
        local okTp, res = ctx.gameDef.invokeWithTimeout(tpRF, timeout, aliveFn, island.name)
        busy = false
        local accepted = okTp and (res == true or (type(res) == "table" and res[1] == true))
        if accepted then
            ctx.log:info("teleport", "island_accepted", { island = island.name, queued = queued })
            setTpStatus(queued and "tpOk" or "tpOkNoResume")
        else
            ctx.log:warn("teleport", "island_failed", { island = island.name, res = tostring(res) })
            setTpStatus("tpFailed")
        end
    end

    local function teleportWaypoint(dest)
        if busy or not ctx.isAlive() then return end
        local rWp = ctx.gameDef.remotes.waypointTeleport
        local wpRF = ctx.gameDef.findRemote(rWp.service, rWp.name)
        if not wpRF then
            setTpStatus("tpMissing")
            return
        end

        busy = true
        ctx.store:set("mining", false)
        ctx.movement.releaseHover()
        setTpStatus("tpWorking")

        local timeout = ctx.store:get("waypointTimeout") or 8
        local ok, res = ctx.gameDef.invokeWithTimeout(
            wpRF, timeout, function() return ctx.isAlive() end, dest
        )
        busy = false
        local accepted = ok and (res == true or (type(res) == "table" and res[1] == true))
        if accepted then
            ctx.log:info("teleport", "waypoint_ok", { dest = dest })
            setTpStatus("tpOk")
        else
            ctx.log:warn("teleport", "waypoint_failed", { dest = dest, res = tostring(res) })
            setTpStatus("tpFailed")
        end
    end

    return {
        travelIsland = travelIsland,
        teleportWaypoint = teleportWaypoint,
        setStatusCallback = function(fn) statusFn = fn end,
        scanRemotes = function()
            return ctx.gameDef.scanAllRemotes()
        end,
    }
end

return Teleport
