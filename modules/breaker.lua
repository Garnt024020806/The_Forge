-- เบรกเกอร์ตัดพักฟีเจอร์ชั่วคราวเมื่อเกิด error ถี่เกินงบ (closed / open / half)
local Breaker = {}
Breaker.__index = Breaker

function Breaker.new(opts)
    opts = opts or {}
    return setmetatable({
        window = opts.window or 60,
        maxErrors = opts.maxErrors or 5,
        openFor = opts.openFor or 30,
        attempts = opts.attempts or 1,
        dedupeSec = opts.dedupeSec or 1.5,
        onTrip = opts.onTrip,
        onReset = opts.onReset,
        state = "closed",
        errors = {},
        calls = 0,
        halfLeft = 0,
        openedAt = 0,
        lastErrKey = nil,
        lastErrAt = 0,
    }, Breaker)
end

function Breaker:prune(now)
    local keep = {}
    for i = 1, #self.errors do
        local t = self.errors[i]
        if now - t <= self.window then
            keep[#keep + 1] = t
        end
    end
    self.errors = keep
end

function Breaker:canRun()
    local now = os.clock()
    if self.state == "open" then
        if now - self.openedAt >= self.openFor then
            self.state = "half"
            self.halfLeft = self.attempts
            return true
        end
        return false
    end
    if self.state == "half" then
        if self.halfLeft <= 0 then return false end
        self.halfLeft = self.halfLeft - 1
        return true
    end
    return true
end

function Breaker:trip(now)
    self.state = "open"
    self.openedAt = now
    self.calls = 0
    if self.onTrip then pcall(self.onTrip, #self.errors) end
end

-- expected = true สำหรับสภาวะถดถอยปกติ (ไม่นับเป็น defect)
function Breaker:record(ok, errKey, expected)
    local now = os.clock()
    self.calls = self.calls + 1

    if not ok then
        if expected then return end
        local key = tostring(errKey or "err")
        if key == self.lastErrKey and (now - self.lastErrAt) < self.dedupeSec then
            return
        end
        self.lastErrKey = key
        self.lastErrAt = now
        self.errors[#self.errors + 1] = now
    end

    self:prune(now)

    if self.state == "half" then
        if ok then
            self.state = "closed"
            self.errors = {}
            if self.onReset then pcall(self.onReset) end
        else
            self:trip(now)
        end
        return
    end

    if #self.errors >= self.maxErrors then
        self:trip(now)
    end
end

function Breaker:reset()
    self.state = "closed"
    self.errors = {}
    self.calls = 0
    self.halfLeft = 0
    self.openedAt = 0
end

function Breaker:status()
    return self.state, #self.errors
end

return Breaker
