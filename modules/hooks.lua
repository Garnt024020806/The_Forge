-- ทะเบียนกลางสำหรับ hook (การแทรกฟังก์ชันเกม) เพื่อถอดคืนได้ครบแบบย้อนลำดับ
local Hooks = {}
Hooks.__index = Hooks
Hooks.PASS = setmetatable({}, { __tostring = function() return "PASS" end })

function Hooks.new(compat, log)
    return setmetatable({
        compat = compat,
        log = log,
        entries = {},
        nextId = 0,
    }, Hooks)
end

function Hooks:add(kind, target, name, handler)
    local api = self.compat and self.compat.api or {}
    local entry = {
        id = self.nextId + 1,
        kind = kind,
        target = target,
        name = name,
        active = false,
        original = nil,
        wrapper = nil,
    }
    self.nextId = entry.id

    -- กันเรียกซ้อนและกัน error ใน handler ทำเกมพัง
    local inside = false
    local function wrapper(...)
        if inside or not entry.active then
            return entry.original(...)
        end
        inside = true
        local ok, a, b, c = pcall(handler, ...)
        inside = false
        if not ok then
            if self.log then self.log:warn("hooks", "handler_error", { name = tostring(name), err = tostring(a) }) end
            return entry.original(...)
        end
        if a == Hooks.PASS then
            return entry.original(...)
        end
        return a, b, c
    end
    entry.wrapper = wrapper

    local ok, original = pcall(function()
        if kind == "function" then
            assert(api.hookfunction, "missing hookfunction")
            return api.hookfunction(target, wrapper)
        elseif kind == "metamethod" then
            assert(api.hookmetamethod, "missing hookmetamethod")
            return api.hookmetamethod(target, name, wrapper)
        end
        error("invalid hook kind: " .. tostring(kind))
    end)

    if not ok then
        return nil, tostring(original)
    end

    entry.original = original
    entry.active = true
    self.entries[#self.entries + 1] = entry
    return entry.id
end

function Hooks:remove(id)
    local api = self.compat and self.compat.api or {}
    for i = #self.entries, 1, -1 do
        local e = self.entries[i]
        if e.id == id then
            table.remove(self.entries, i)
            if not e.active then return true end
            e.active = false

            local ok, err = pcall(function()
                if e.kind == "function" then
                    if api.restorefunction then
                        api.restorefunction(e.wrapper)
                    elseif api.hookfunction then
                        api.hookfunction(e.wrapper, e.original)
                    end
                elseif e.kind == "metamethod" and api.hookmetamethod then
                    api.hookmetamethod(e.target, e.name, e.original)
                end
            end)

            e.original = nil
            e.wrapper = nil
            e.target = nil
            if not ok then
                return false, tostring(err)
            end
            return true
        end
    end
    return false, "hook id not found"
end

function Hooks:restoreAll()
    local failed = 0
    for i = #self.entries, 1, -1 do
        local ok = self:remove(self.entries[i].id)
        if not ok then failed = failed + 1 end
    end
    return failed == 0, failed
end

return Hooks
