-- ระบบภาษา TH / EN (เริ่มครั้งแรกใช้ EN เสมอ แล้วจำค่าใน Store)
local Lang = {}

function Lang.new(packs, store)
    local listeners = {}
    local current = (store and store:get("lang")) or "EN"

    local function T(key, ...)
        local pack = packs[current] or packs.EN or {}
        local text = pack[key]
        if text == nil and packs.EN then
            text = packs.EN[key]
        end
        if text == nil then
            return tostring(key)
        end
        if select("#", ...) > 0 then
            local ok, formatted = pcall(string.format, text, ...)
            if ok then return formatted end
        end
        return text
    end

    local function notify()
        for i = 1, #listeners do
            pcall(listeners[i], current)
        end
    end

    local unsub = nil
    if store then
        unsub = store:subscribe("lang", function(val)
            if packs[val] then
                current = val
                notify()
            end
        end)
    end

    return {
        T = T,
        get = function() return current end,
        set = function(code)
            if not packs[code] then return end
            if store then
                store:set("lang", code)
            else
                current = code
                notify()
            end
        end,
        onChange = function(fn)
            listeners[#listeners + 1] = fn
            return function()
                local idx = table.find(listeners, fn)
                if idx then table.remove(listeners, idx) end
            end
        end,
        destroy = function()
            if unsub then unsub(); unsub = nil end
            table.clear(listeners)
        end,
    }
end

return Lang
