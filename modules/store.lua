-- ตารางกลางเก็บค่าตั้งทั้งหมดเป็นแหล่งความจริงเดียว (Store)
local Store = {}
Store.__index = Store

local function clamp(v, def)
    if def.min ~= nil and v < def.min then return def.min end
    if def.max ~= nil and v > def.max then return def.max end
    return v
end

local function copyValue(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, item in pairs(v) do
        out[k] = copyValue(item)
    end
    return out
end

local function sameValue(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for k, v in pairs(a) do
        if b[k] ~= v then return false end
    end
    for k, v in pairs(b) do
        if a[k] ~= v then return false end
    end
    return true
end

function Store.new(schema, initial)
    local defaults = {}
    for flag, def in pairs(schema.fields) do
        defaults[flag] = copyValue(def.default)
    end

    local self = setmetatable({
        schema = schema,
        values = defaults,
        listeners = {},
        anyListeners = {},
        notifying = false,
        pending = {},
    }, Store)

    if type(initial) == "table" then
        for flag, value in pairs(initial) do
            self:set(flag, value, true)
        end
    end

    return self
end

function Store:get(flag)
    return self.values[flag]
end

function Store:getDefault(flag)
    local def = self.schema.fields[flag]
    return def and copyValue(def.default) or nil
end

function Store:set(flag, value, silent)
    local def = self.schema.fields[flag]
    if not def then
        return false, "unknown flag: " .. tostring(flag)
    end

    if def.type and type(value) ~= def.type then
        return false, "wrong type for " .. tostring(flag)
    end

    if def.enum and not table.find(def.enum, value) then
        return false, "out of enum for " .. tostring(flag)
    end

    if def.type == "number" then
        if value ~= value or value == math.huge or value == -math.huge then
            return false, "invalid number for " .. tostring(flag)
        end
        value = clamp(value, def)
    elseif def.type == "table" then
        value = copyValue(value)
    end

    local old = self.values[flag]
    if sameValue(old, value) then
        return true
    end

    self.values[flag] = value
    if not silent then
        if self.notifying then
            local item = self.pending[flag]
            if item then
                item.value = value
            else
                self.pending[flag] = { value = value, old = old }
            end
        else
            self:publish(flag, value, old)
        end
    end
    return true
end

function Store:publish(flag, value, old)
    local list = self.listeners[flag]
    if list then
        for i = 1, #list do
            local fn = list[i]
            if fn then
                local ok, err = pcall(fn, value, old)
                if not ok then warn("[Store]", flag, err) end
            end
        end
    end
    for i = 1, #self.anyListeners do
        local fn = self.anyListeners[i]
        if fn then
            local ok, err = pcall(fn, flag, value, old)
            if not ok then warn("[Store] any", flag, err) end
        end
    end
end

function Store:subscribe(flag, fn)
    local list = self.listeners[flag]
    if not list then
        list = {}
        self.listeners[flag] = list
    end
    table.insert(list, fn)
    return function()
        local idx = table.find(list, fn)
        if idx then table.remove(list, idx) end
    end
end

function Store:subscribeAll(fn)
    table.insert(self.anyListeners, fn)
    return function()
        local idx = table.find(self.anyListeners, fn)
        if idx then table.remove(self.anyListeners, idx) end
    end
end

-- เปลี่ยนหลายค่าพร้อมกัน แล้วแจ้งผู้ฟังครั้งเดียวต่อ flag
function Store:batch(fn)
    self.notifying = true
    local ok, err = pcall(fn, self)
    self.notifying = false
    if not ok then warn("[Store] batch error", err) end
    for flag, item in pairs(self.pending) do
        self:publish(flag, item.value, item.old)
    end
    table.clear(self.pending)
end

function Store:snapshot()
    return copyValue(self.values)
end

function Store:clearListeners()
    table.clear(self.listeners)
    table.clear(self.anyListeners)
end

return Store
