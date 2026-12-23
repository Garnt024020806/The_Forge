-- ยังไม่เทสต์ในเกม
-- สคริปต์ช่วยหา cooldown ตีบอสเกาะ 2, 3, 4 และบอสกิลด์
-- วิธีใช้: รันสคริปต์นี้ใน executor แล้วไปกดสร้างห้องหรือซัมมอนบอสระหว่างที่มันเฝ้าอยู่
-- สคริปต์จะพิมพ์ผลใน console และคัดลอกข้อความให้เองเมื่อหมดเวลา
-- อยากเฝ้านานขึ้นแก้เลข WATCH_SECONDS ด้านล่างได้เลย

local WATCH_SECONDS = 180
local POLL_ATTR_SECONDS = 1
local MAX_SNAPSHOT_LINES = 400
local MAX_EVENT_LINES = 500
local MAX_TRACKED = 500
local GLOBAL_KEY = "_forge_boss_cooldown_dump"

-- ชื่อ service ที่มี remote เกี่ยวกับบอส/ปาร์ตี้/กิลด์ (มาจาก games/the_forge.lua)
local WATCH_SERVICES = {
    "PartyService",
    "BossSpawnService",
    "GuildService",
    "ProximityService",
    "WaypointService",
}

local KEYWORDS = {
    "cooldown", "cool", "wait", "timer", "time", "remain", "next", "ready", "again", "soon",
    "lock", "party", "boss", "guild", "summon", "create", "spawn", "arena", "gate", "portal",
    "รอ", "อีก", "วิ", "นาที", "ชั่วโมง", "คูลดาวน์",
}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local lp = Players.LocalPlayer

local env0 = (type(getfenv) == "function" and getfenv(0)) or nil
local genv = (type(getgenv) == "function" and getgenv()) or _G

local function pickFn(...)
    for i = 1, select("#", ...) do
        local fn = select(i, ...)
        if type(fn) == "function" then return fn end
    end
    return nil
end

local function getApi(name)
    local direct = nil
    if name == "hookmetamethod" then direct = hookmetamethod
    elseif name == "getnamecallmethod" then direct = getnamecallmethod
    elseif name == "gethui" then direct = gethui
    elseif name == "identifyexecutor" then direct = identifyexecutor
    elseif name == "getexecutorname" then direct = getexecutorname
    elseif name == "setclipboard" then direct = setclipboard
    elseif name == "toclipboard" then direct = toclipboard
    elseif name == "restorefunction" then direct = restorefunction
    end
    return pickFn(
        direct,
        type(env0) == "table" and env0[name] or nil,
        type(genv) == "table" and genv[name] or nil,
        type(_G) == "table" and _G[name] or nil
    )
end

local function safeToString(v)
    local ok, s = pcall(tostring, v)
    if ok and type(s) == "string" then return s end
    return "<" .. typeof(v) .. ">"
end

local function fmtValue(v, depth)
    depth = depth or 0
    local t = typeof(v)
    if t == "nil" then return "nil" end
    if t == "boolean" or t == "number" then return tostring(v) end
    if t == "string" then
        if #v > 120 then
            return string.format("%q...(len %d)", v:sub(1, 120), #v)
        end
        return string.format("%q", v)
    end
    if t == "Instance" then
        local ok, p = pcall(function() return v:GetFullName() end)
        return "Instance(" .. (ok and p or "<gone>") .. ")"
    end
    if t == "table" then
        if depth >= 2 then return "{...}" end
        local parts = {}
        local count = 0
        for k, val in pairs(v) do
            count = count + 1
            if count > 10 then
                parts[#parts + 1] = "..."
                break
            end
            parts[#parts + 1] = safeToString(k) .. "=" .. fmtValue(val, depth + 1)
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    return t .. "(" .. safeToString(v) .. ")"
end

local function pack(...)
    return { n = select("#", ...), ... }
end

local function fmtArgs(packed)
    local parts = {}
    local limit = math.min(packed.n, 8)
    for i = 1, limit do
        parts[#parts + 1] = fmtValue(packed[i])
    end
    if packed.n > limit then
        parts[#parts + 1] = "+" .. (packed.n - limit)
    end
    if #parts == 0 then return "nil" end
    return table.concat(parts, ", ")
end

local function fullPath(inst)
    if not inst then return "<nil>" end
    local ok, p = pcall(function() return inst:GetFullName() end)
    if ok and type(p) == "string" then return p end
    return "<" .. safeToString(inst) .. ">"
end

local function hasKeyword(text)
    local s = safeToString(text):lower()
    if s == "" then return false end
    for i = 1, #KEYWORDS do
        if s:find(KEYWORDS[i], 1, true) then return true end
    end
    return false
end

local function attrKeyCandidate(name)
    local s = safeToString(name):lower()
    if s == "" then return false end
    if s == "cd" or s == "end" or s == "until" then return true end
    return hasKeyword(s)
end

local function looksLikeCountdown(text)
    local s = safeToString(text):lower()
    if #s == 0 or #s > 300 then return false end
    if s:find("%d+%s*:%s*%d+") then return true end
    if s:find("%d+%.?%d*%s*s") or s:find("%d+%s*sec") or s:find("%d+%s*second") then return true end
    if s:find("%d+%s*min") or s:find("%d+%s*hour") or s:find("%d+%s*h") then return true end
    if s:find("%d+%s*วิ") or s:find("%d+%s*นาที") or s:find("%d+%s*ชั่วโมง") then return true end
    return false
end

local function labelCandidate(inst, path)
    if hasKeyword(path) or hasKeyword(inst.Name) then return true end
    local ok, txt = pcall(function() return inst.Text end)
    if ok and (hasKeyword(txt) or looksLikeCountdown(txt)) then return true end
    return false
end

local snapshotLines = {}
local eventLines = {}
local snapshotDropped = 0
local eventDropped = 0
local headerLines = {}
local reportBuilt = nil
local consolePrint = true
local finished = false

local function addSnapshot(line)
    if #snapshotLines >= MAX_SNAPSHOT_LINES then
        snapshotDropped = snapshotDropped + 1
        return
    end
    snapshotLines[#snapshotLines + 1] = line
    reportBuilt = nil
end

local function addEvent(line)
    if #eventLines >= MAX_EVENT_LINES then
        table.remove(eventLines, 1)
        eventDropped = eventDropped + 1
    end
    eventLines[#eventLines + 1] = line
    reportBuilt = nil
    if consolePrint then
        print("[CD] " .. line)
    end
end

local function buildReport()
    if reportBuilt then return reportBuilt end
    local lines = {}
    for i = 1, #headerLines do lines[#lines + 1] = headerLines[i] end
    lines[#lines + 1] = string.format("== SNAPSHOT (%d lines, dropped %d) ==", #snapshotLines, snapshotDropped)
    for i = 1, #snapshotLines do lines[#lines + 1] = snapshotLines[i] end
    lines[#lines + 1] = string.format("== EVENTS (%d lines, dropped %d) ==", #eventLines, eventDropped)
    for i = 1, #eventLines do lines[#lines + 1] = eventLines[i] end
    lines[#lines + 1] = "== END =="
    reportBuilt = table.concat(lines, "\n")
    return reportBuilt
end

local function copyText(text)
    local fn = pickFn(
        getApi("setclipboard"),
        getApi("toclipboard")
    )
    if not fn then return false end
    local ok = pcall(fn, text)
    return ok
end

-- เก็บ handle กันรันซ้อน
local aborted = false
local cleanup
local myHandle = nil
if type(genv[GLOBAL_KEY]) == "table" and type(genv[GLOBAL_KEY].stop) == "function" then
    pcall(genv[GLOBAL_KEY].stop)
end
myHandle = {
    stop = function()
        if cleanup then cleanup() end
    end,
}
genv[GLOBAL_KEY] = myHandle

local connections = {}
local uiConnections = {}
local tracked = {}
local trackedCount = 0
local trackedSkipped = 0

local function addConn(conn)
    if conn then connections[#connections + 1] = conn end
end

local function addUiConn(conn)
    if conn then uiConnections[#uiConnections + 1] = conn end
end

local startClock = os.clock()
local monitorActive = false
local watchEnd = 0
local hookActive = false
local hookError = nil
local oldNamecall = nil
local hookWrapper = nil
local watchedRemotes = {}
local collectRemotesCache = {}
local screenGui = nil

local function elapsed()
    return math.max(os.clock() - startClock, 0)
end

local function trackAttr(inst, state, name)
    local key = "attr:" .. name
    if state.signals[key] then return end
    local ok = pcall(function()
        local conn = inst:GetAttributeChangedSignal(name):Connect(function()
            if state.stopped then return end
            local new = inst:GetAttribute(name)
            local old = state.attrs[name]
            if new == old then return end
            state.attrs[name] = new
            if state.attrFilterAll or attrKeyCandidate(name) then
                addEvent(string.format("[%6.2fs] [CHANGE] %s | attr %s: %s -> %s",
                    elapsed(), state.path, name, fmtValue(old), fmtValue(new)))
            end
        end)
        state.signals[key] = true
        addConn(conn)
    end)
    if not ok then state.signals[key] = nil end
end

local function trackInstance(inst, region, attrFilterAll, textFilterAll, path)
    if not inst then return end
    local existing = tracked[inst]
    if existing then return existing end
    if trackedCount >= MAX_TRACKED then
        trackedSkipped = trackedSkipped + 1
        return nil
    end
    path = path or fullPath(inst)
    local state = {
        inst = inst,
        region = region,
        path = path,
        attrFilterAll = attrFilterAll or false,
        textFilterAll = textFilterAll or false,
        attrs = {},
        signals = {},
        stopped = false,
    }
    tracked[inst] = state
    trackedCount = trackedCount + 1

    local okAttrs, attrs = pcall(function() return inst:GetAttributes() end)
    if okAttrs and type(attrs) == "table" then
        for name, val in pairs(attrs) do
            if state.attrFilterAll or attrKeyCandidate(name) then
                state.attrs[name] = val
                trackAttr(inst, state, name)
            end
        end
    end

    if inst:IsA("ValueBase") then
        state.value = inst.Value
        pcall(function()
            addConn(inst:GetPropertyChangedSignal("Value"):Connect(function()
                if state.stopped then return end
                local new = inst.Value
                local old = state.value
                if new == old then return end
                state.value = new
                addEvent(string.format("[%6.2fs] [CHANGE] %s | Value: %s -> %s",
                    elapsed(), state.path, fmtValue(old), fmtValue(new)))
            end))
        end)
    elseif inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
        state.text = inst.Text
        state.visible = inst.Visible
        pcall(function()
            addConn(inst:GetPropertyChangedSignal("Text"):Connect(function()
                if state.stopped then return end
                local new = inst.Text
                local old = state.text
                if new == old then return end
                state.text = new
                if state.textFilterAll or hasKeyword(new) or looksLikeCountdown(new) or hasKeyword(state.path) then
                    addEvent(string.format("[%6.2fs] [CHANGE] %s | Text: %s -> %s",
                        elapsed(), state.path, fmtValue(old), fmtValue(new)))
                end
            end))
            addConn(inst:GetPropertyChangedSignal("Visible"):Connect(function()
                if state.stopped then return end
                local new = inst.Visible
                local old = state.visible
                if new == old then return end
                state.visible = new
                if state.textFilterAll or labelCandidate(inst, state.path) then
                    addEvent(string.format("[%6.2fs] [CHANGE] %s | Visible: %s -> %s (text=%s)",
                        elapsed(), state.path, tostring(old), tostring(new), fmtValue(state.text)))
                end
            end))
        end)
    elseif inst:IsA("ProximityPrompt") then
        state.enabled = inst.Enabled
        pcall(function()
            addConn(inst:GetPropertyChangedSignal("Enabled"):Connect(function()
                if state.stopped then return end
                local new = inst.Enabled
                local old = state.enabled
                if new == old then return end
                state.enabled = new
                addEvent(string.format("[%6.2fs] [CHANGE] %s | Enabled: %s -> %s",
                    elapsed(), state.path, tostring(old), tostring(new)))
            end))
        end)
    end
    return state
end

local function inspectInstance(inst, region, opts)
    opts = opts or {}
    if not inst then return end
    local path = fullPath(inst)
    local pathHasKw = hasKeyword(path)
    local includeAllAttrs = region == "gate" or region == "arena" or pathHasKw

    local shouldTrack = false
    local trackTextAll = region == "gate" or region == "arena"

    local okAttrs, attrs = pcall(function() return inst:GetAttributes() end)
    if okAttrs and type(attrs) == "table" then
        local names = {}
        for name in pairs(attrs) do
            if includeAllAttrs or attrKeyCandidate(name) then
                names[#names + 1] = name
            end
        end
        if #names > 0 then
            table.sort(names)
            local parts = {}
            for i = 1, #names do
                local n = names[i]
                parts[#parts + 1] = n .. "=" .. fmtValue(attrs[n])
            end
            addSnapshot(string.format("[ATTR] %s | %s", path, table.concat(parts, ", ")))
            shouldTrack = true
        end
    end

    if inst:IsA("ValueBase") and (region == "gate" or region == "arena" or hasKeyword(inst.Name) or pathHasKw) then
        local okV, val = pcall(function() return inst.Value end)
        if okV then
            addSnapshot(string.format("[VALUE] %s (%s) = %s", path, inst.ClassName, fmtValue(val)))
            shouldTrack = true
        end
    end

    if inst:IsA("ProximityPrompt") and (region == "gate" or region == "arena" or pathHasKw or hasKeyword(inst.Name)) then
        local okP, enabled = pcall(function() return inst.Enabled end)
        local okH, hold = pcall(function() return inst.HoldDuration end)
        local okA, action = pcall(function() return inst.ActionText end)
        local okO, obj = pcall(function() return inst.ObjectText end)
        addSnapshot(string.format("[PROMPT] %s | Enabled=%s HoldDuration=%s Action=%s Object=%s",
            path, safeToString(okP and enabled or "?"), safeToString(okH and hold or "?"),
            fmtValue(okA and action or ""), fmtValue(okO and obj or "")))
        shouldTrack = true
    end

    if inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
        local okT, text = pcall(function() return inst.Text end)
        local okV, vis = pcall(function() return inst.Visible end)
        text = okT and text or ""
        local isCandidate = labelCandidate(inst, path)
        local includeText = false
        if region == "gate" then
            includeText = true
        elseif region == "arena" then
            includeText = isCandidate or text ~= ""
        elseif region == "ui" then
            includeText = isCandidate
        else
            includeText = isCandidate
        end
        if opts.forceText and opts.forceText == inst then includeText = true end
        if includeText then
            addSnapshot(string.format("[TEXT] %s | visible=%s | text=%s",
                path, safeToString(okV and vis or "?"), fmtValue(text)))
            shouldTrack = true
        end
    end

    if region == "ui" then
        -- ป้าย UI ที่มี attribute สำคัญให้เก็บด้วย
        if okAttrs and type(attrs) == "table" and next(attrs) ~= nil then
            shouldTrack = true
        end
    end

    if shouldTrack then
        trackInstance(inst, region, includeAllAttrs, trackTextAll, path)
    end
end

local function scanProximity()
    local prox = workspace:FindFirstChild("Proximity")
    if not prox then
        addSnapshot("[WARN] ไม่เจอ Workspace.Proximity")
        return nil
    end
    inspectInstance(prox, "gate")
    local children = prox:GetChildren()
    for i = 1, #children do
        if aborted then return prox end
        local child = children[i]
        local candidate = hasKeyword(child.Name)
        if not candidate then
            local okA, attrs = pcall(function() return child:GetAttributes() end)
            if okA and type(attrs) == "table" then
                for k in pairs(attrs) do
                    if k == "PartyType" or attrKeyCandidate(k) then
                        candidate = true
                        break
                    end
                end
            end
        end
        if candidate then
            inspectInstance(child, "gate")
            local okD, desc = pcall(function() return child:GetDescendants() end)
            if okD then
                for j = 1, #desc do
                    if aborted then return prox end
                    inspectInstance(desc[j], "gate")
                end
            end
        end
        if i % 25 == 0 then task.wait() end
    end
    return prox
end

local function scanArenas()
    local assets = workspace:FindFirstChild("Assets")
    local arenas = assets and assets:FindFirstChild("BossArenas")
    if not arenas then
        addSnapshot("[WARN] ไม่เจอ Workspace.Assets.BossArenas")
        return nil
    end
    inspectInstance(arenas, "arena")
    local okD, desc = pcall(function() return arenas:GetDescendants() end)
    if okD then
        for i = 1, #desc do
            if aborted then return arenas end
            inspectInstance(desc[i], "arena")
            if i % 300 == 0 then task.wait() end
        end
    end
    return arenas
end

local function scanPlayer()
    if not lp then return end
    inspectInstance(lp, "player")
    local names = { "leaderstats", "stats", "Values" }
    for i = 1, #names do
        local folder = lp:FindFirstChild(names[i])
        if folder then
            inspectInstance(folder, "player")
            local okC, kids = pcall(function() return folder:GetChildren() end)
            if okC then
                for j = 1, #kids do inspectInstance(kids[j], "player") end
            end
        end
    end
    local okC, kids = pcall(function() return lp:GetChildren() end)
    if okC then
        for i = 1, #kids do
            local c = kids[i]
            if c:IsA("ValueBase") then inspectInstance(c, "player") end
        end
    end
end

local function scanPlayerGui()
    if not lp then return nil end
    local pg = lp:FindFirstChildOfClass("PlayerGui")
    if not pg then return nil end
    inspectInstance(pg, "ui")
    local okD, desc = pcall(function() return pg:GetDescendants() end)
    if okD then
        for i = 1, #desc do
            if aborted then return pg end
            local d = desc[i]
            -- ข้ามหน้าจอของสคริปต์ dump เอง ไม่ให้ข้อความสถานะปนเข้ารายงาน
            if not (screenGui and d:IsDescendantOf(screenGui)) then
                if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox")
                    or d:IsA("ValueBase") or d:IsA("ProximityPrompt") then
                    inspectInstance(d, "ui")
                end
            end
            if i % 400 == 0 then task.wait() end
        end
    end
    return pg
end

local function scanReplicatedStorage()
    local okD, desc = pcall(function() return ReplicatedStorage:GetDescendants() end)
    if not okD then
        addSnapshot("[WARN] อ่าน ReplicatedStorage ไม่ได้")
        return
    end
    for i = 1, #desc do
        if aborted then return end
        local d = desc[i]
        local path = fullPath(d)
        local pathHasKw = hasKeyword(path)
        if d:IsA("ValueBase") and (pathHasKw or hasKeyword(d.Name)) then
            inspectInstance(d, "replicated")
        elseif pathHasKw then
            inspectInstance(d, "replicated")
        else
            local okA, attrs = pcall(function() return d:GetAttributes() end)
            if okA and type(attrs) == "table" then
                for k in pairs(attrs) do
                    if attrKeyCandidate(k) then
                        inspectInstance(d, "replicated")
                        break
                    end
                end
            end
        end
        if i % 500 == 0 then task.wait() end
    end
end

local function addRemote(inst, list, seen)
    if seen[inst] then return end
    if inst:IsA("RemoteFunction") or inst:IsA("RemoteEvent") or inst:IsA("UnreliableRemoteEvent") then
        seen[inst] = true
        list[#list + 1] = inst
    end
end

local function collectRemotes()
    local list, seen = {}, {}
    local servicesFolder = nil
    local shared = ReplicatedStorage:FindFirstChild("Shared")
    if shared then
        local packages = shared:FindFirstChild("Packages")
        local knit = packages and packages:FindFirstChild("Knit")
        if knit then servicesFolder = knit:FindFirstChild("Services") end
    end
    if servicesFolder then
        for i = 1, #WATCH_SERVICES do
            local name = WATCH_SERVICES[i]
            local svc = servicesFolder:FindFirstChild(name)
            if svc then
                local okD, desc = pcall(function() return svc:GetDescendants() end)
                if okD then
                    for j = 1, #desc do addRemote(desc[j], list, seen) end
                end
            else
                addSnapshot("[WARN] ไม่เจอ service: " .. name)
            end
        end
    else
        local okD, desc = pcall(function() return ReplicatedStorage:GetDescendants() end)
        if okD then
            for i = 1, #desc do
                local d = desc[i]
                if d:IsA("RemoteFunction") or d:IsA("RemoteEvent") or d:IsA("UnreliableRemoteEvent") then
                    local p = fullPath(d)
                    for j = 1, #WATCH_SERVICES do
                        if p:find("." .. WATCH_SERVICES[j] .. ".", 1, true) then
                            addRemote(d, list, seen)
                            break
                        end
                    end
                end
            end
        end
    end
    for i = 1, #list do
        local r = list[i]
        watchedRemotes[r] = {
            path = fullPath(r),
            className = r.ClassName,
        }
    end
    return list
end

local function recordRemoteCall(remote, method, args, results)
    local info = watchedRemotes[remote]
    if not info then return end
    local line = string.format("[%6.2fs] [REMOTE] %s:%s(%s)", elapsed(), info.path, method, fmtArgs(args))
    if method == "InvokeServer" then
        line = line .. " -> " .. fmtArgs(results)
    else
        line = line .. " -> (event)"
    end
    addEvent(line)
end

local function installHook()
    local hookmetamethodFn = getApi("hookmetamethod")
    local getNamecall = getApi("getnamecallmethod")
    if not hookmetamethodFn or not getNamecall then
        hookError = "executor ไม่มี hookmetamethod/getnamecallmethod"
        return false
    end
    local function wrapper(self, ...)
        local method = getNamecall()
        if (method == "InvokeServer" or method == "FireServer") and watchedRemotes[self] then
            local args = pack(...)
            local results = pack(oldNamecall(self, ...))
            pcall(recordRemoteCall, self, method, args, results)
            return table.unpack(results, 1, results.n)
        end
        return oldNamecall(self, ...)
    end
    local ok, ret = pcall(hookmetamethodFn, game, "__namecall", wrapper)
    if not ok then
        hookError = "ติดตั้ง hook ไม่สำเร็จ: " .. tostring(ret)
        return false
    end
    oldNamecall = ret
    hookWrapper = wrapper
    hookActive = true
    return true
end

local function removeHook()
    if not hookActive then return end
    local restoreFn = getApi("restorefunction")
    if restoreFn and hookWrapper then
        local ok, res = pcall(restoreFn, hookWrapper)
        if ok and res ~= false then
            hookActive = false
            oldNamecall = nil
            hookWrapper = nil
            return
        end
    end
    local hookmetamethodFn = getApi("hookmetamethod")
    if hookmetamethodFn and oldNamecall then
        pcall(hookmetamethodFn, game, "__namecall", oldNamecall)
    end
    hookActive = false
    oldNamecall = nil
    hookWrapper = nil
end

local function disconnectAll()
    for i = 1, #connections do
        pcall(function() connections[i]:Disconnect() end)
    end
    connections = {}
end

local function disconnectUi()
    for i = 1, #uiConnections do
        pcall(function() uiConnections[i]:Disconnect() end)
    end
    uiConnections = {}
end

local function rescanAttrs()
    for inst, state in pairs(tracked) do
        if state.stopped then
            tracked[inst] = nil
        elseif inst.Parent ~= nil or inst == workspace then
            local okA, attrs = pcall(function() return inst:GetAttributes() end)
            if okA and type(attrs) == "table" then
                for name, val in pairs(attrs) do
                    if state.attrs[name] == nil then
                        local allowed = state.attrFilterAll or attrKeyCandidate(name)
                        if allowed then
                            state.attrs[name] = val
                            addEvent(string.format("[%6.2fs] [CHANGE] %s | attr %s added: %s",
                                elapsed(), state.path, name, fmtValue(val)))
                            trackAttr(inst, state, name)
                        end
                    end
                end
            end
        end
    end
end

-- ---------- GUI ----------
local statusLabel = nil
local stopBtn = nil
local copyBtn = nil
local dragging = false
local dragStart = nil
local dragStartPos = nil

local function getUiParent()
    local gethuiFn = getApi("gethui")
    if gethuiFn then
        local ok, p = pcall(gethuiFn)
        if ok and p then return p end
    end
    local okC, core = pcall(function() return game:GetService("CoreGui") end)
    if okC and core then return core end
    local pg = lp and lp:FindFirstChildOfClass("PlayerGui")
    return pg
end

local function setStatus(text)
    if statusLabel then
        pcall(function() statusLabel.Text = text end)
    end
end

local function buildUi()
    local parent = getUiParent()
    if not parent then return end
    local okGui, gui = pcall(function()
        local g = Instance.new("ScreenGui")
        g.Name = "ForgeCooldownDump"
        g.ResetOnSpawn = false
        g.IgnoreGuiInset = true
        g.DisplayOrder = 100000
        g.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        return g
    end)
    if not okGui or not gui then return end
    local okParent = pcall(function() gui.Parent = parent end)
    if not okParent then
        local pg = lp and lp:FindFirstChildOfClass("PlayerGui")
        if pg then pcall(function() gui.Parent = pg end) end
    end
    screenGui = gui

    local frame = Instance.new("Frame")
    frame.Name = "Panel"
    frame.Size = UDim2.fromOffset(320, 150)
    frame.Position = UDim2.new(1, -10, 0, 10)
    frame.AnchorPoint = Vector2.new(1, 0)
    frame.BackgroundColor3 = Color3.fromRGB(28, 12, 12)
    frame.BackgroundTransparency = 0.05
    frame.BorderSizePixel = 0
    frame.Active = true
    frame.Parent = gui
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 8)
    corner.Parent = frame
    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(140, 35, 35)
    stroke.Thickness = 1
    stroke.Parent = frame

    local title = Instance.new("TextLabel")
    title.Name = "Title"
    title.Size = UDim2.new(1, -16, 0, 26)
    title.Position = UDim2.fromOffset(8, 4)
    title.BackgroundTransparency = 1
    title.Font = Enum.Font.GothamBold
    title.TextSize = 14
    title.TextColor3 = Color3.fromRGB(255, 220, 220)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Text = "Boss Cooldown Dump (ลากได้)"
    title.Active = true
    title.Parent = frame

    statusLabel = Instance.new("TextLabel")
    statusLabel.Name = "Status"
    statusLabel.Size = UDim2.new(1, -16, 0, 72)
    statusLabel.Position = UDim2.fromOffset(8, 32)
    statusLabel.BackgroundTransparency = 1
    statusLabel.Font = Enum.Font.Gotham
    statusLabel.TextSize = 12
    statusLabel.TextColor3 = Color3.fromRGB(235, 235, 235)
    statusLabel.TextWrapped = true
    statusLabel.TextXAlignment = Enum.TextXAlignment.Left
    statusLabel.TextYAlignment = Enum.TextYAlignment.Top
    statusLabel.Text = "กำลังเตรียมสคริปต์..."
    statusLabel.Parent = frame

    local btnRow = Instance.new("Frame")
    btnRow.Name = "Buttons"
    btnRow.Size = UDim2.new(1, -16, 0, 34)
    btnRow.Position = UDim2.new(0, 8, 1, -42)
    btnRow.BackgroundTransparency = 1
    btnRow.Parent = frame
    local layout = Instance.new("UIListLayout")
    layout.FillDirection = Enum.FillDirection.Horizontal
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    layout.Padding = UDim.new(0, 6)
    layout.Parent = btnRow

    copyBtn = Instance.new("TextButton")
    copyBtn.Name = "Copy"
    copyBtn.Size = UDim2.new(0.5, -3, 1, 0)
    copyBtn.BackgroundColor3 = Color3.fromRGB(110, 25, 25)
    copyBtn.BorderSizePixel = 0
    copyBtn.Font = Enum.Font.GothamBold
    copyBtn.TextSize = 13
    copyBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    copyBtn.Text = "คัดลอกผล"
    copyBtn.Parent = btnRow

    stopBtn = Instance.new("TextButton")
    stopBtn.Name = "Stop"
    stopBtn.Size = UDim2.new(0.5, -3, 1, 0)
    stopBtn.BackgroundColor3 = Color3.fromRGB(80, 20, 20)
    stopBtn.BorderSizePixel = 0
    stopBtn.Font = Enum.Font.GothamBold
    stopBtn.TextSize = 13
    stopBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    stopBtn.Text = "หยุด"
    stopBtn.Parent = btnRow

    -- ลากจากแถบชื่อ
    addUiConn(title.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            dragStartPos = frame.Position
        end
    end))
    addUiConn(UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            local delta = input.Position - dragStart
            frame.Position = UDim2.new(
                dragStartPos.X.Scale, dragStartPos.X.Offset + delta.X,
                dragStartPos.Y.Scale, dragStartPos.Y.Offset + delta.Y
            )
        end
    end))
    addUiConn(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))
end

-- ---------- lifecycle ----------

local function updateHeader()
    local okName, execName = pcall(function()
        local fn = getApi("identifyexecutor") or getApi("getexecutorname")
        if not fn then return "Unknown" end
        local n, v = fn()
        if v then return tostring(n) .. " " .. tostring(v) end
        return tostring(n or "Unknown")
    end)
    if not okName or type(execName) ~= "string" then execName = "Unknown" end
    local okDate, dateStr = pcall(function() return os.date("%Y-%m-%d %H:%M:%S") end)
    if not okDate or type(dateStr) ~= "string" then dateStr = tostring(os.time()) end
    local jobId = "?"
    pcall(function() jobId = tostring(game.JobId) end)
    headerLines = {
        "== Forge Boss Cooldown Dump ==",
        "time: " .. dateStr,
        "placeId: " .. tostring(game.PlaceId),
        "jobId: " .. jobId,
        "executor: " .. execName,
        "watchSeconds: " .. tostring(WATCH_SECONDS),
        "remotesWatched: " .. tostring(#collectRemotesCache),
        "hook: " .. (hookActive and "active" or ("not active (" .. tostring(hookError or "unknown") .. ")")),
        "howTo: กดสร้างห้อง/ซัมมอนบอสระหว่างที่สคริปต์เฝ้าอยู่",
    }
end

cleanup = function()
    aborted = true
    monitorActive = false
    removeHook()
    for _, state in pairs(tracked) do
        state.stopped = true
    end
    disconnectAll()
    disconnectUi()
    tracked = {}
    trackedCount = 0
    if screenGui then
        pcall(function() screenGui:Destroy() end)
        screenGui = nil
    end
    if genv[GLOBAL_KEY] == myHandle then
        genv[GLOBAL_KEY] = nil
    end
end

local function finish(reason)
    if finished then return end
    finished = true
    aborted = true
    monitorActive = false
    removeHook()
    for _, state in pairs(tracked) do
        state.stopped = true
    end
    disconnectAll()
    local report = buildReport()
    local copied = copyText(report)
    print("===== BOSS COOLDOWN DUMP START =====")
    print(report)
    print("===== BOSS COOLDOWN DUMP END =====")
    if copied then
        setStatus("เสร็จแล้ว (" .. tostring(reason) .. ") คัดลอกผลลงคลิปบอร์ดแล้ว\nกด 'คัดลอกผล' ซ้ำได้ หรือกด 'ปิด' เพื่อออก")
    else
        setStatus("เสร็จแล้ว (" .. tostring(reason) .. ") คัดลอกอัตโนมัติไม่ได้\nให้คัดลอกจาก console หรือถ่ายหน้าจอ แล้วกด 'ปิด'")
    end
    if stopBtn then
        pcall(function() stopBtn.Text = "ปิด" end)
    end
    print("[CD] monitor finished:", tostring(reason), "report lines:", select(2, report:gsub("\n", "\n")) + 1)
end

local function onGuiDescendantAdded(d)
    if not monitorActive or aborted then return end
    if screenGui and (d == screenGui or d:IsDescendantOf(screenGui)) then return end
    if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then
        local path = fullPath(d)
        pcall(function()
            if labelCandidate(d, path) or d.Text ~= "" then
                -- ป้ายใหม่ที่อาจเป็นข้อความคูลดาวน์ ให้เก็บข้อความตอนเกิดก่อน
                local text = d.Text
                if hasKeyword(path) or hasKeyword(text) or looksLikeCountdown(text) then
                    addEvent(string.format("[%6.2fs] [UI+] %s | visible=%s | text=%s",
                        elapsed(), path, tostring(d.Visible), fmtValue(text)))
                end
            end
        end)
        trackInstance(d, "ui", hasKeyword(path), false, path)
    elseif d:IsA("ValueBase") or d:IsA("ProximityPrompt") then
        inspectInstance(d, "ui")
    end
end

local function onWorldDescendantAdded(d, region)
    if not monitorActive or aborted then return end
    if d:IsA("ValueBase") or d:IsA("ProximityPrompt") or d:IsA("TextLabel")
        or d:IsA("TextButton") or d:IsA("TextBox") then
        inspectInstance(d, region)
    else
        local okA, attrs = pcall(function() return d:GetAttributes() end)
        if okA and type(attrs) == "table" and next(attrs) ~= nil then
            inspectInstance(d, region)
        end
    end
end

buildUi()

if copyBtn then
    addUiConn(copyBtn.MouseButton1Click:Connect(function()
        local rep = buildReport()
        local ok = copyText(rep)
        if ok then
            setStatus("คัดลอกผลลงคลิปบอร์ดแล้ว")
        else
            setStatus("คัดลอกไม่ได้ ให้คัดลอกจาก console หรือถ่ายหน้าจอ")
        end
    end))
end
if stopBtn then
    addUiConn(stopBtn.MouseButton1Click:Connect(function()
        if not finished then
            finish("กดหยุด")
        else
            cleanup()
        end
    end))
end

task.spawn(function()
    if aborted or finished then return end
    setStatus("กำลังสแกนค่าที่อาจเป็นคูลดาวน์...\nยังไม่ต้องกดอะไร")
    local remotes = collectRemotes()
    collectRemotesCache = remotes
    for i = 1, #remotes do
        local info = watchedRemotes[remotes[i]]
        addSnapshot(string.format("[REMOTE] %s (%s)", info.path, info.className))
    end
    if #remotes == 0 then
        addSnapshot("[WARN] ไม่เจอ remote ใน service ที่เฝ้าดู")
    end

    if aborted or finished then return end
    installHook()
    updateHeader()
    local prox = scanProximity()
    if aborted then return end
    local arenas = scanArenas()
    if aborted then return end
    scanPlayer()
    if aborted then return end
    local pg = scanPlayerGui()
    if aborted then return end
    scanReplicatedStorage()
    if aborted then return end
    addSnapshot(string.format("[INFO] tracked instances: %d (skipped %d)", trackedCount, trackedSkipped))

    if pg then
        pcall(function()
            addConn(pg.DescendantAdded:Connect(onGuiDescendantAdded))
        end)
    end
    if prox then
        pcall(function()
            addConn(prox.DescendantAdded:Connect(function(d) onWorldDescendantAdded(d, "gate") end))
        end)
    end
    if arenas then
        pcall(function()
            addConn(arenas.DescendantAdded:Connect(function(d) onWorldDescendantAdded(d, "arena") end))
        end)
    end

    monitorActive = true
    watchEnd = os.clock() + WATCH_SECONDS
    local nextPoll = os.clock() + POLL_ATTR_SECONDS
    local nextUi = 0
    while monitorActive and not aborted do
        local now = os.clock()
        if now >= watchEnd then
            finish("หมดเวลา")
            break
        end
        if now >= nextPoll then
            nextPoll = now + POLL_ATTR_SECONDS
            pcall(rescanAttrs)
        end
        if now >= nextUi then
            nextUi = now + 0.5
            local remain = math.max(0, math.ceil(watchEnd - now))
            local hookText = hookActive and "ดัก remote ได้" or "ดัก remote ไม่ได้ (ดูค่าบนจอเท่านั้น)"
            setStatus(string.format("กำลังเฝ้า... เหลือ %d วิ\n%s\nกดสร้างห้อง/ซัมมอนบอสได้เลย", remain, hookText))
        end
        task.wait(0.2)
    end
end)
