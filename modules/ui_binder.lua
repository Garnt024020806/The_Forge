-- ตัวเชื่อม widget ใน UI กับ Store แบบสองทาง พร้อม flag กันวนซ้ำ (UI -> Store -> UI)
local UIBinder = {}

local function bindGeneric(store, adapter, flag)
    local applied = false

    local function pushToUi(value)
        if adapter.get() == value then return end
        applied = true
        adapter.set(value)
        applied = false
    end

    -- ค่าจริงใน Store ชนะค่าเริ่มต้นของ widget เสมอ
    pushToUi(store:get(flag))

    local unsubUi = adapter.onChange(function(value)
        if applied then return end
        store:set(flag, value)
    end)

    local unsubStore = store:subscribe(flag, function(value)
        pushToUi(value)
    end)

    return function()
        if type(unsubUi) == "function" then
            unsubUi()
        elseif unsubUi and unsubUi.Disconnect then
            unsubUi:Disconnect()
        end
        unsubStore()
    end
end

UIBinder.toggle = bindGeneric
UIBinder.slider = bindGeneric
UIBinder.choice = bindGeneric
UIBinder.text = bindGeneric

function UIBinder.multiSelect(store, adapter, flag)
    local applied = false

    local function pushToUi(list)
        applied = true
        adapter.set(list or {})
        applied = false
    end

    pushToUi(store:get(flag))

    local unsubUi = adapter.onChange(function(list)
        if applied then return end
        store:set(flag, list)
    end)

    local unsubStore = store:subscribe(flag, function(list)
        pushToUi(list)
    end)

    return function()
        if type(unsubUi) == "function" then unsubUi() end
        unsubStore()
    end
end

return UIBinder
