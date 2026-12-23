-- ตรวจความสามารถของ executor ครั้งเดียวตอนเปิด และกำหนดทางถอยเมื่อคำสั่งขาด
local Compat = {}

local function pick(...)
    for i = 1, select("#", ...) do
        local fn = select(i, ...)
        if type(fn) == "function" then
            return fn
        end
    end
    return nil
end

local function probeFileApi(api)
    if not (api.writefile and api.readfile and api.isfile) then
        return false, "file API missing"
    end
    local testPath = "Garnt/_probe.json"
    local okDir = true
    if api.isfolder and api.makefolder then
        local okCheck, exists = pcall(api.isfolder, "Garnt")
        if okCheck and not exists then
            okDir = pcall(api.makefolder, "Garnt")
        end
    end
    if not okDir then
        return false, "makefolder failed"
    end
    local token = '{"probe":true}'
    local okW = pcall(api.writefile, testPath, token)
    if not okW then
        return false, "writefile failed"
    end
    local okR, content = pcall(api.readfile, testPath)
    if type(api.delfile) == "function" then
        pcall(api.delfile, testPath)
    end
    if not okR or content ~= token then
        return false, "readfile mismatch"
    end
    return true, nil
end

function Compat.detect(env)
    env = env or getfenv(0)
    local raw = function(name)
        return env[name] or _G[name]
    end

    local httpTbl = raw("http")
    local api = {
        getgenv = pick(raw("getgenv")),
        gethui = pick(raw("gethui")),
        loadstring = pick(raw("loadstring")),
        request = pick(raw("request"), raw("http_request"), type(httpTbl) == "table" and httpTbl.request or nil),
        identifyexecutor = pick(raw("identifyexecutor"), raw("getexecutorname")),
        setclipboard = pick(raw("setclipboard"), raw("toclipboard")),
        queueTeleport = pick(raw("queue_on_teleport"), raw("queueonteleport")),
        writefile = pick(raw("writefile")),
        readfile = pick(raw("readfile")),
        isfile = pick(raw("isfile")),
        isfolder = pick(raw("isfolder")),
        makefolder = pick(raw("makefolder")),
        delfile = pick(raw("delfile")),
        firesignal = pick(raw("firesignal")),
        getconnections = pick(raw("getconnections")),
        fireclickdetector = pick(raw("fireclickdetector")),
        fireproximityprompt = pick(raw("fireproximityprompt")),
        hookfunction = pick(raw("hookfunction")),
        hookmetamethod = pick(raw("hookmetamethod")),
        restorefunction = pick(raw("restorefunction")),
        keypress = pick(raw("keypress")),
        keyrelease = pick(raw("keyrelease")),
    }

    local canSave, fileErr = probeFileApi(api)

    local executorName = "Unknown"
    if api.identifyexecutor then
        local okName, name, ver = pcall(api.identifyexecutor)
        if okName and type(name) == "string" and name ~= "" then
            executorName = ver and (name .. " " .. tostring(ver)) or name
        end
    end

    local capabilities = {
        storage = canSave and "file" or "memory",
        uiSignal = (api.getconnections and api.firesignal) and "full"
            or (api.firesignal and "firesignal-only" or "fallback-vim"),
        clipboard = api.setclipboard and "clipboard" or "manual-screenshot",
        teleportResume = api.queueTeleport and "auto-resume" or "manual-rerun",
        hooks = (api.hookfunction or api.hookmetamethod) and "available" or "unavailable",
    }

    local missing = {}
    if not canSave then missing[#missing + 1] = "file(" .. tostring(fileErr) .. ")" end
    if not api.setclipboard then missing[#missing + 1] = "setclipboard" end
    if not api.queueTeleport then missing[#missing + 1] = "queue_on_teleport" end
    if not api.gethui then missing[#missing + 1] = "gethui" end

    local instance = {
        api = api,
        canSave = canSave,
        executorName = executorName,
        capabilities = capabilities,
        missing = missing,
    }

    function instance.getGlobalEnv()
        if api.getgenv then
            local ok, g = pcall(api.getgenv)
            if ok and type(g) == "table" then return g end
        end
        return _G
    end

    function instance.getUiParent()
        if api.gethui then
            local ok, parent = pcall(api.gethui)
            if ok and parent then return parent, "gethui" end
        end
        local okCore, core = pcall(game.GetService, game, "CoreGui")
        if okCore and core then return core, "CoreGui" end
        local lp = game:GetService("Players").LocalPlayer
        local pg = lp and lp:FindFirstChildOfClass("PlayerGui")
        return pg, "PlayerGui"
    end

    function instance.copyText(text)
        if not api.setclipboard then
            return false, "no_clipboard"
        end
        local ok = pcall(api.setclipboard, tostring(text or ""))
        return ok, ok and nil or "clipboard_failed"
    end

    function instance.queueOnTeleport(code)
        if not api.queueTeleport then
            return false, "no_queue_api"
        end
        local ok = pcall(api.queueTeleport, tostring(code or ""))
        return ok, ok and nil or "queue_failed"
    end

    -- สร้างโค้ดสำหรับ queue_on_teleport: ตอนย้ายเกาะต้องดึงข้อความเองจาก URL
    -- รองรับทั้ง game:HttpGet ที่คืนเป็นข้อความ และที่คืนเป็น Instance (เช่น Aether)
    function instance.buildLoaderCode(url)
        local safe = tostring(url or ""):gsub("\\", "\\\\"):gsub('"', '\\"')
        return string.format([[
local u = "%s"
local function pick(...)
    local n = select("#", ...)
    for i = 1, n do
        local v = select(i, ...)
        if type(v) == "function" then return v end
    end
end
local s = nil
if type(game.HttpGet) == "function" then
    local ok, r = pcall(function() return game.HttpGet(game, u) end)
    if ok then
        if type(r) == "string" then
            s = r
        elseif type(typeof) == "function" and typeof(r) == "Instance" then
            local okV, v = pcall(function() return r.Value end)
            if okV and type(v) == "string" then s = v end
        end
    end
end
if type(s) ~= "string" or s == "" then
    local h = (type(getgenv) == "function" and getgenv()) or _G
    local ht = h.http or http
    local f = pick(h.request, h.http_request, type(ht) == "table" and ht.request or nil, request, http_request)
    if f then
        local ok, r = pcall(f, { Url = u, Method = "GET" })
        if ok then
            if type(r) == "string" then
                s = r
            elseif type(r) == "table" then
                local b = r.Body or r.body
                if type(b) == "string" then s = b end
            end
        end
    end
end
if type(s) == "string" and s ~= "" then
    local chunk = loadstring(s)
    if chunk then chunk() end
end
]], safe)
    end

    function instance.hasRequired(reqList)
        if type(reqList) ~= "table" then return true, nil end
        local lacked = {}
        for _, name in ipairs(reqList) do
            if type(api[name]) ~= "function" then
                lacked[#lacked + 1] = name
            end
        end
        if #lacked > 0 then
            return false, table.concat(lacked, ", ")
        end
        return true, nil
    end

    function instance.modeSummary()
        return string.format(
            "storage=%s, uiSignal=%s, clipboard=%s, teleport=%s",
            capabilities.storage,
            capabilities.uiSignal,
            capabilities.clipboard,
            capabilities.teleportResume
        )
    end

    return instance
end

return Compat
