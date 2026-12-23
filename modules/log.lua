-- ระบบเก็บ log แบบวนทับจำกัดขนาด วัดเวลาทำงาน รายงานสุขภาพ และสร้างข้อความแจ้งบั๊ก
local Log = {}
Log.__index = Log

local LEVELS = { debug = 10, info = 20, warn = 30, error = 40 }

local function formatFields(fields)
    if type(fields) ~= "table" then return "" end
    local keys = {}
    for k in pairs(fields) do
        keys[#keys + 1] = k
    end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for i = 1, #keys do
        local k = keys[i]
        parts[#parts + 1] = tostring(k) .. "=" .. tostring(fields[k])
    end
    return table.concat(parts, " ")
end

function Log.new(opts)
    opts = opts or {}
    return setmetatable({
        minLevel = opts.minLevel or "info",
        cap = opts.cap or 120,
        buffer = {},
        head = 0,
        total = 0,
        evicted = 0,
        counters = {},
        timings = {},
        scopes = {},
        sampling = opts.sampling or {},
        sampledSeen = {},
        lastDecision = {},
        startedAt = os.clock(),
    }, Log)
end

function Log:setDebug(enabled)
    self.minLevel = enabled and "debug" or "info"
end

function Log:log(level, scope, event, fields)
    if (LEVELS[level] or 99) < (LEVELS[self.minLevel] or 20) then return end

    local n = self.sampling[event]
    if n and n > 1 then
        local seen = (self.sampledSeen[event] or 0) + 1
        self.sampledSeen[event] = seen
        if seen % n ~= 0 then return end
    end

    if level == "error" or level == "warn" then
        self:inc("log." .. level)
        local s = self.scopes[scope]
        if not s then
            s = { errors = 0, warns = 0 }
            self.scopes[scope] = s
        end
        if level == "error" then s.errors = s.errors + 1 else s.warns = s.warns + 1 end
    end

    local rec = {
        t = os.clock() - self.startedAt,
        level = level,
        scope = scope,
        event = event,
        fields = fields,
    }

    self.head = (self.head % self.cap) + 1
    if self.buffer[self.head] ~= nil then
        self.evicted = self.evicted + 1
    end
    self.buffer[self.head] = rec
    self.total = self.total + 1
end

function Log:debug(scope, event, fields) self:log("debug", scope, event, fields) end
function Log:info(scope, event, fields)  self:log("info", scope, event, fields) end
function Log:warn(scope, event, fields)  self:log("warn", scope, event, fields) end
function Log:error(scope, event, fields) self:log("error", scope, event, fields) end

-- บันทึกเหตุผลการตัดสินใจเฉพาะตอนผลเปลี่ยน เพื่อไม่พิมพ์ซ้ำทุกรอบ
function Log:logDecision(scope, key, outcome, reason)
    local token = tostring(outcome) .. "|" .. tostring(reason)
    local slot = scope .. ":" .. tostring(key)
    if self.lastDecision[slot] == token then return end
    self.lastDecision[slot] = token
    self:info(scope, "decision", { key = key, outcome = outcome, reason = reason })
end

function Log:inc(key, n)
    self.counters[key] = (self.counters[key] or 0) + (n or 1)
end

function Log:observe(key, ms)
    local t = self.timings[key]
    if not t then
        t = { n = 0, total = 0, max = 0 }
        self.timings[key] = t
    end
    t.n = t.n + 1
    t.total = t.total + ms
    if ms > t.max then t.max = ms end
end

-- คืนรายการล่าสุด เรียงเก่าไปใหม่
function Log:tail(n)
    local out = {}
    local size = math.min(n or 40, self.cap)
    for i = size, 1, -1 do
        local idx = ((self.head - i) % self.cap) + 1
        local rec = self.buffer[idx]
        if rec then
            out[#out + 1] = rec
        end
    end
    return out
end

function Log:formatLine(rec)
    local extra = formatFields(rec.fields)
    if extra ~= "" then
        return string.format("[%.1fs][%s][%s] %s %s", rec.t, rec.level, rec.scope, rec.event, extra)
    end
    return string.format("[%.1fs][%s][%s] %s", rec.t, rec.level, rec.scope, rec.event)
end

function Log:summary()
    local timings = {}
    for key, t in pairs(self.timings) do
        timings[#timings + 1] = {
            key = key,
            n = t.n,
            avg = t.total / math.max(t.n, 1),
            max = t.max,
        }
    end
    table.sort(timings, function(a, b) return a.max > b.max end)
    return {
        uptime = math.max(os.clock() - self.startedAt, 0.001),
        logTotal = self.total,
        evicted = self.evicted,
        counters = self.counters,
        scopes = self.scopes,
        timings = timings,
    }
end

function Log:doctor(meta)
    meta = meta or {}
    local sum = self:summary()
    local lines = {
        "Version: " .. tostring(meta.version or "?"),
        "Executor: " .. tostring(meta.executor or "Unknown"),
        "Mode: " .. tostring(meta.mode or "?"),
        "Missing API: " .. ((meta.missingApi and #meta.missingApi > 0) and table.concat(meta.missingApi, ", ") or "none"),
        "Paused features: " .. ((meta.pausedFeatures and #meta.pausedFeatures > 0) and table.concat(meta.pausedFeatures, ", ") or "none"),
        "Errors: " .. tostring(sum.counters["log.error"] or 0) .. " | Warns: " .. tostring(sum.counters["log.warn"] or 0),
        "Log buffer: " .. tostring(sum.logTotal) .. " total, " .. tostring(sum.evicted) .. " overwritten",
    }
    if #sum.timings > 0 then
        lines[#lines + 1] = "Feature timings (budget ~8ms/frame):"
        for i = 1, math.min(#sum.timings, 6) do
            local item = sum.timings[i]
            lines[#lines + 1] = string.format("  - %s: avg=%.2fms max=%.2fms (n=%d)", item.key, item.avg, item.max, item.n)
        end
    end
    return table.concat(lines, "\n")
end

-- สร้างรายงานบั๊กสำหรับปุ่มคัดลอก (ไม่แนบ secret ใดๆ)
function Log:buildBugReport(meta)
    meta = meta or {}
    local cam = workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(0, 0)
    local header = {
        "=== Bug Report ===",
        "Version: " .. tostring(meta.version or "?"),
        "Executor: " .. tostring(meta.executor or "Unknown"),
        string.format("Screen: %dx%d", math.floor(vp.X), math.floor(vp.Y)),
        "PlaceId: " .. tostring(game.PlaceId),
        "Active features: " .. ((meta.activeFeatures and #meta.activeFeatures > 0) and table.concat(meta.activeFeatures, ", ") or "none"),
        "--- Health ---",
        self:doctor(meta),
        "--- Recent Logs ---",
    }
    local recent = self:tail(40)
    for i = 1, #recent do
        header[#header + 1] = self:formatLine(recent[i])
    end
    return table.concat(header, "\n")
end

return Log
