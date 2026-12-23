-- อ่านและบันทึกค่าตั้งเป็นไฟล์ JSON แบบมีเลขเวอร์ชันและหน่วงเวลาเขียน (debounce)
local HttpService = game:GetService("HttpService")

local Config = {}
Config.VERSION = 1
Config.DIR = "Garnt"

-- แปลงโครงสร้างข้อมูลเมื่อมีการเปลี่ยนเวอร์ชันในอนาคต
local function migrate(data)
    if type(data) ~= "table" then
        return { version = Config.VERSION, values = {} }
    end
    data.version = Config.VERSION
    if type(data.values) ~= "table" then
        data.values = {}
    end
    return data
end

function Config.new(opts)
    local store = opts.store
    local compat = opts.compat
    local log = opts.log
    local gameKey = opts.gameKey or "Default"
    local debounceSec = opts.debounceSec or 0.8
    local filePath = Config.DIR .. "/Hub_" .. gameKey .. ".json"

    local pendingThread = nil
    local unsub = nil
    local loadedFromFile = false

    local function ensureDir()
        local api = compat.api
        if api.isfolder and api.makefolder then
            local ok, exists = pcall(api.isfolder, Config.DIR)
            if ok and not exists then
                pcall(api.makefolder, Config.DIR)
            end
        end
    end

    local function saveNow()
        if not compat.canSave then
            return false, "memory_only"
        end
        ensureDir()
        local payload = {
            version = Config.VERSION,
            values = store:snapshot(),
        }
        -- ไม่บันทึกสถานะกำลังรันฟาร์มลงไฟล์ เพื่อไม่ให้เปิดมาแล้วบินเองโดยไม่ตั้งใจ
        payload.values.mining = false

        local okEnc, encoded = pcall(HttpService.JSONEncode, HttpService, payload)
        if not okEnc then
            if log then log:warn("config", "encode_failed", { err = tostring(encoded) }) end
            return false, "encode_failed"
        end
        local okW, errW = pcall(compat.api.writefile, filePath, encoded)
        if not okW then
            if log then log:warn("config", "write_failed", { err = tostring(errW) }) end
            return false, "write_failed"
        end
        return true, nil
    end

    local function scheduleSave()
        if not compat.canSave then return end
        if pendingThread then
            pcall(task.cancel, pendingThread)
            pendingThread = nil
        end
        pendingThread = task.delay(debounceSec, function()
            pendingThread = nil
            saveNow()
        end)
    end

    -- โหลดให้เสร็จก่อนผูก UI และฟีเจอร์ (silent = true)
    local function load()
        if not compat.canSave then
            if log then log:info("config", "memory_mode", { reason = "no_file_api" }) end
            return false, "memory_only"
        end
        local okExists, exists = pcall(compat.api.isfile, filePath)
        if not okExists or not exists then
            return false, "first_run"
        end
        local okRead, raw = pcall(compat.api.readfile, filePath)
        if not okRead or type(raw) ~= "string" or raw == "" then
            return false, "read_failed"
        end
        local okDec, data = pcall(HttpService.JSONDecode, HttpService, raw)
        if not okDec or type(data) ~= "table" then
            if log then log:warn("config", "decode_failed", { path = filePath }) end
            return false, "decode_failed"
        end
        if data.version ~= Config.VERSION then
            data = migrate(data)
        end

        store:batch(function(s)
            for flag, val in pairs(data.values or {}) do
                if flag ~= "mining" then
                    s:set(flag, val, true)
                end
            end
        end)

        loadedFromFile = true
        if log then log:info("config", "loaded", { path = filePath, version = data.version }) end
        return true, nil
    end

    local function startAutoSave()
        if unsub then return end
        unsub = store:subscribeAll(function(flag)
            if flag ~= "mining" then
                scheduleSave()
            end
        end)
    end

    local function stop()
        if unsub then
            unsub()
            unsub = nil
        end
        if pendingThread then
            pcall(task.cancel, pendingThread)
            pendingThread = nil
            saveNow()
        end
    end

    return {
        filePath = filePath,
        load = load,
        saveNow = saveNow,
        startAutoSave = startAutoSave,
        stop = stop,
        isFirstRun = function() return not loadedFromFile end,
    }
end

return Config
