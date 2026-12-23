-- UI เขียนเองสไตล์ minimal ขอบมน ธีม Dark Red รองรับเมาส์+ทัช จอเล็ก 640x360 และสลับภาษา TH/EN ทันที
local UserInputService = game:GetService("UserInputService")

local UI = {}

local function make(className, props, parent)
    local obj = Instance.new(className)
    for k, v in pairs(props) do
        obj[k] = v
    end
    if parent then obj.Parent = parent end
    return obj
end

local function addCorner(parent, radius)
    return make("UICorner", { CornerRadius = UDim.new(0, radius or 10) }, parent)
end

local function addStroke(parent, color, thickness)
    return make("UIStroke", { Color = color, Thickness = thickness or 1 }, parent)
end

local function makeDraggable(handle, target, conns)
    local dragging = false
    local dragInput = nil
    local startPos = nil
    local startOffset = nil

    conns[#conns + 1] = handle.InputBegan:Connect(function(input)
        local t = input.UserInputType
        if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
            dragging = true
            startPos = input.Position
            startOffset = target.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)

    conns[#conns + 1] = handle.InputChanged:Connect(function(input)
        local t = input.UserInputType
        if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)

    conns[#conns + 1] = UserInputService.InputChanged:Connect(function(input)
        if dragging and input == dragInput and startPos and startOffset then
            local delta = input.Position - startPos
            target.Position = UDim2.new(
                startOffset.X.Scale, startOffset.X.Offset + delta.X,
                startOffset.Y.Scale, startOffset.Y.Offset + delta.Y
            )
        end
    end)
end

function UI.new(opts)
    local store = opts.store
    local lang = opts.lang
    local binder = opts.binder
    local compat = opts.compat
    local data = opts.data
    local onClose = opts.onClose

    local conns = {}
    local unsubs = {}
    local locEntries = {}
    local themeTargets = {}

    local themes = (data and data.THEMES) or {}
    local function getPalette()
        local name = store:get("uiTheme") or "Dark Red"
        return themes[name] or themes["Dark Red"] or {
            bg = Color3.fromRGB(16, 8, 10),
            sidebar = Color3.fromRGB(22, 11, 14),
            card = Color3.fromRGB(28, 14, 17),
            input = Color3.fromRGB(38, 19, 23),
            stroke = Color3.fromRGB(68, 28, 34),
            accent = Color3.fromRGB(214, 48, 64),
            accentSoft = Color3.fromRGB(120, 26, 36),
            text = Color3.fromRGB(246, 236, 238),
            muted = Color3.fromRGB(178, 152, 156),
            ok = Color3.fromRGB(72, 196, 128),
            warn = Color3.fromRGB(238, 178, 64),
        }
    end

    local pal = getPalette()

    local function trackTheme(obj, prop, key)
        themeTargets[#themeTargets + 1] = { obj = obj, prop = prop, key = key }
        obj[prop] = pal[key]
    end

    local themeHooks = {}
    local function applyTheme()
        pal = getPalette()
        for i = 1, #themeTargets do
            local item = themeTargets[i]
            if item.obj and item.obj.Parent then
                item.obj[item.prop] = pal[item.key]
            end
        end
        for i = 1, #themeHooks do
            pcall(themeHooks[i])
        end
    end

    local function bindText(obj, key)
        locEntries[#locEntries + 1] = { obj = obj, key = key }
        obj.Text = lang.T(key)
    end

    local function refreshLang()
        for i = 1, #locEntries do
            local item = locEntries[i]
            if item.obj and item.obj.Parent then
                if type(item.fn) == "function" then
                    pcall(item.fn)
                else
                    item.obj.Text = lang.T(item.key)
                end
            end
        end
    end

    unsubs[#unsubs + 1] = lang.onChange(refreshLang)
    unsubs[#unsubs + 1] = store:subscribe("uiTheme", applyTheme)

    local parentUi = compat.getUiParent()
    local gui = make("ScreenGui", {
        Name = "GarntForgeHub",
        ResetOnSpawn = false,
        DisplayOrder = 500,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    }, parentUi)

    -- คำนวณขนาดให้พอดีทั้งจอเล็ก (640x360) และจอใหญ่
    local cam = workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
    local isCompact = vp.X <= 760 or vp.Y <= 440

    local main = make("Frame", {
        Name = "Main",
        Size = isCompact and UDim2.new(0.92, 0, 0.86, 0) or UDim2.new(0.56, 0, 0.68, 0),
        Position = UDim2.fromScale(0.5, 0.5),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BorderSizePixel = 0,
        ClipsDescendants = true,
    }, gui)
    trackTheme(main, "BackgroundColor3", "bg")
    addCorner(main, 14)
    local mainStroke = addStroke(main, pal.stroke, 1)
    trackTheme(mainStroke, "Color", "stroke")
    make("UISizeConstraint", {
        MinSize = Vector2.new(320, 260),
        MaxSize = Vector2.new(760, 540),
    }, main)

    -- ปุ่มลอยสำหรับมือถือเปิด/ซ่อนหน้าต่าง
    local floatBtn = make("TextButton", {
        Name = "FloatToggle",
        Size = UDim2.fromOffset(46, 46),
        Position = UDim2.new(0, 14, 0.5, -23),
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        Text = "G",
        TextSize = 22,
        AutoButtonColor = false,
    }, gui)
    trackTheme(floatBtn, "BackgroundColor3", "sidebar")
    trackTheme(floatBtn, "TextColor3", "accent")
    addCorner(floatBtn, 23)
    local floatStroke = addStroke(floatBtn, pal.accent, 1.5)
    trackTheme(floatStroke, "Color", "accent")
    makeDraggable(floatBtn, floatBtn, conns)

    conns[#conns + 1] = floatBtn.MouseButton1Click:Connect(function()
        main.Visible = not main.Visible
    end)

    -- ส่วนหัว (ลากหน้าต่างได้ทั้งเมาส์และทัช)
    local header = make("Frame", {
        Name = "Header",
        Size = UDim2.new(1, 0, 0, 44),
        BorderSizePixel = 0,
    }, main)
    trackTheme(header, "BackgroundColor3", "sidebar")
    makeDraggable(header, main, conns)

    local logo = make("TextLabel", {
        Size = UDim2.fromOffset(30, 30),
        Position = UDim2.fromOffset(10, 7),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = "G",
        TextSize = 22,
    }, header)
    trackTheme(logo, "TextColor3", "accent")

    local titleLabel = make("TextLabel", {
        Size = UDim2.new(1, -180, 1, 0),
        Position = UDim2.fromOffset(44, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextSize = isCompact and 14 or 16,
    }, header)
    trackTheme(titleLabel, "TextColor3", "text")
    bindText(titleLabel, "appTitle")

    local hideBtn = make("TextButton", {
        Size = UDim2.fromOffset(58, 30),
        Position = UDim2.new(1, -126, 0.5, -15),
        BorderSizePixel = 0,
        Font = Enum.Font.GothamMedium,
        TextSize = 13,
    }, header)
    trackTheme(hideBtn, "BackgroundColor3", "input")
    trackTheme(hideBtn, "TextColor3", "text")
    addCorner(hideBtn, 8)
    bindText(hideBtn, "btnHide")
    conns[#conns + 1] = hideBtn.MouseButton1Click:Connect(function()
        main.Visible = false
    end)

    local closeBtn = make("TextButton", {
        Size = UDim2.fromOffset(58, 30),
        Position = UDim2.new(1, -62, 0.5, -15),
        BorderSizePixel = 0,
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        Text = "X",
    }, header)
    trackTheme(closeBtn, "BackgroundColor3", "accent")
    trackTheme(closeBtn, "TextColor3", "text")
    addCorner(closeBtn, 8)
    conns[#conns + 1] = closeBtn.MouseButton1Click:Connect(function()
        if type(onClose) == "function" then onClose() end
    end)

    -- Sidebar ซ้าย + พื้นที่เนื้อหาขวา
    local sidebarWidth = isCompact and 106 or 146
    local sidebar = make("ScrollingFrame", {
        Name = "Sidebar",
        Size = UDim2.new(0, sidebarWidth, 1, -44),
        Position = UDim2.fromOffset(0, 44),
        BorderSizePixel = 0,
        ScrollBarThickness = 2,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
    }, main)
    trackTheme(sidebar, "BackgroundColor3", "sidebar")
    make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, sidebar)
    make("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, sidebar)

    local body = make("Frame", {
        Name = "Body",
        Size = UDim2.new(1, -sidebarWidth, 1, -44),
        Position = UDim2.fromOffset(sidebarWidth, 44),
        BackgroundTransparency = 1,
    }, main)

    local tabs = {}
    local activeTabKey = nil

    local function selectTab(key)
        activeTabKey = key
        for k, tab in pairs(tabs) do
            local isSel = (k == key)
            tab.page.Visible = isSel
            tab.btn.BackgroundColor3 = isSel and pal.accent or pal.card
        end
    end
    themeHooks[#themeHooks + 1] = function()
        if activeTabKey then selectTab(activeTabKey) end
    end

    -- สร้าง widget ภายในแท็บ
    local function createTab(key, titleKey)
        local btn = make("TextButton", {
            Size = UDim2.new(1, 0, 0, 38),
            BorderSizePixel = 0,
            Font = Enum.Font.GothamMedium,
            TextSize = isCompact and 12 or 14,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, sidebar)
        trackTheme(btn, "TextColor3", "text")
        addCorner(btn, 8)
        bindText(btn, titleKey)

        local page = make("ScrollingFrame", {
            Name = "Page_" .. key,
            Size = UDim2.fromScale(1, 1),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ScrollBarThickness = 4,
            CanvasSize = UDim2.new(0, 0, 0, 0),
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
            Visible = false,
        }, body)
        make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, page)
        make("UIPadding", {
            PaddingTop = UDim.new(0, 10),
            PaddingBottom = UDim.new(0, 14),
            PaddingLeft = UDim.new(0, 10),
            PaddingRight = UDim.new(0, 12),
        }, page)

        local tabObj = { btn = btn, page = page }
        tabs[key] = tabObj

        conns[#conns + 1] = btn.MouseButton1Click:Connect(function()
            selectTab(key)
        end)

        if not activeTabKey then
            selectTab(key)
        end

        local api = {}

        local function makeCard(height)
            local card = make("Frame", {
                Size = UDim2.new(1, 0, 0, height or 44),
                BorderSizePixel = 0,
            }, page)
            trackTheme(card, "BackgroundColor3", "card")
            addCorner(card, 10)
            local st = addStroke(card, pal.stroke, 1)
            trackTheme(st, "Color", "stroke")
            return card
        end

        function api.label(textOrKey, isStaticText)
            local lbl = make("TextLabel", {
                Size = UDim2.new(1, 0, 0, 0),
                AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                Font = Enum.Font.Gotham,
                TextSize = isCompact and 13 or 14,
                TextWrapped = true,
                TextXAlignment = Enum.TextXAlignment.Left,
                Text = isStaticText and tostring(textOrKey) or lang.T(textOrKey),
            }, page)
            trackTheme(lbl, "TextColor3", "muted")
            if not isStaticText then
                bindText(lbl, textOrKey)
            end
            return lbl
        end

        function api.infoBox(initialText)
            local card = make("Frame", {
                Size = UDim2.new(1, 0, 0, 0),
                AutomaticSize = Enum.AutomaticSize.Y,
                BorderSizePixel = 0,
            }, page)
            trackTheme(card, "BackgroundColor3", "card")
            addCorner(card, 10)
            make("UIPadding", {
                PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8),
                PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10),
            }, card)
            local lbl = make("TextLabel", {
                Size = UDim2.new(1, 0, 0, 0),
                AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                Font = Enum.Font.Code,
                TextSize = isCompact and 12 or 13,
                TextWrapped = true,
                TextXAlignment = Enum.TextXAlignment.Left,
                Text = tostring(initialText or ""),
            }, card)
            trackTheme(lbl, "TextColor3", "text")
            return {
                setText = function(t) lbl.Text = tostring(t or "") end,
            }
        end

        function api.button(labelKey, callback, primary)
            local b = make("TextButton", {
                Size = UDim2.new(1, 0, 0, 42),
                BorderSizePixel = 0,
                Font = Enum.Font.GothamBold,
                TextSize = isCompact and 13 or 14,
            }, page)
            trackTheme(b, "BackgroundColor3", primary and "accent" or "input")
            trackTheme(b, "TextColor3", "text")
            addCorner(b, 10)
            bindText(b, labelKey)
            conns[#conns + 1] = b.MouseButton1Click:Connect(function()
                if type(callback) == "function" then
                    task.spawn(callback)
                end
            end)
            return b
        end

        function api.toggle(labelKey, flag)
            local card = makeCard(44)
            local lbl = make("TextLabel", {
                Size = UDim2.new(1, -76, 1, 0),
                Position = UDim2.fromOffset(12, 0),
                BackgroundTransparency = 1,
                Font = Enum.Font.GothamMedium,
                TextSize = isCompact and 13 or 14,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
            }, card)
            trackTheme(lbl, "TextColor3", "text")
            bindText(lbl, labelKey)

            local sw = make("TextButton", {
                Size = UDim2.fromOffset(52, 28),
                Position = UDim2.new(1, -62, 0.5, -14),
                BorderSizePixel = 0,
                Font = Enum.Font.GothamBold,
                TextSize = 12,
                Text = "OFF",
            }, card)
            trackTheme(sw, "TextColor3", "text")
            addCorner(sw, 14)

            local current = false
            local changeCb = nil
            local function render(v)
                current = v == true
                sw.Text = current and "ON" or "OFF"
                sw.BackgroundColor3 = current and pal.accent or pal.input
            end
            themeHooks[#themeHooks + 1] = function()
                sw.BackgroundColor3 = current and pal.accent or pal.input
            end

            conns[#conns + 1] = sw.MouseButton1Click:Connect(function()
                render(not current)
                if changeCb then changeCb(current) end
            end)

            unsubs[#unsubs + 1] = binder.toggle(store, {
                get = function() return current end,
                set = render,
                onChange = function(fn)
                    changeCb = fn
                    return function() changeCb = nil end
                end,
            }, flag)
        end

        function api.numberInput(labelKey, flag, minVal, maxVal)
            local card = makeCard(44)
            local lbl = make("TextLabel", {
                Size = UDim2.new(1, -110, 1, 0),
                Position = UDim2.fromOffset(12, 0),
                BackgroundTransparency = 1,
                Font = Enum.Font.GothamMedium,
                TextSize = isCompact and 13 or 14,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
            }, card)
            trackTheme(lbl, "TextColor3", "text")
            bindText(lbl, labelKey)

            local box = make("TextBox", {
                Size = UDim2.fromOffset(88, 30),
                Position = UDim2.new(1, -98, 0.5, -15),
                BorderSizePixel = 0,
                Font = Enum.Font.GothamMedium,
                TextSize = 13,
                ClearTextOnFocus = false,
            }, card)
            trackTheme(box, "BackgroundColor3", "input")
            trackTheme(box, "TextColor3", "text")
            addCorner(box, 8)

            local current = tonumber(store:get(flag)) or 0
            local changeCb = nil
            local function render(v)
                current = tonumber(v) or 0
                box.Text = tostring(current)
            end

            conns[#conns + 1] = box.FocusLost:Connect(function()
                local num = tonumber(box.Text)
                if num then
                    if minVal ~= nil and num < minVal then num = minVal end
                    if maxVal ~= nil and num > maxVal then num = maxVal end
                    render(num)
                    if changeCb then changeCb(num) end
                else
                    render(current)
                end
            end)

            unsubs[#unsubs + 1] = binder.slider(store, {
                get = function() return current end,
                set = render,
                onChange = function(fn)
                    changeCb = fn
                    return function() changeCb = nil end
                end,
            }, flag)
        end

        function api.textInput(labelKey, flag)
            local card = makeCard(68)
            local lbl = make("TextLabel", {
                Size = UDim2.new(1, -24, 0, 22),
                Position = UDim2.fromOffset(12, 6),
                BackgroundTransparency = 1,
                Font = Enum.Font.GothamMedium,
                TextSize = isCompact and 12 or 13,
                TextXAlignment = Enum.TextXAlignment.Left,
            }, card)
            trackTheme(lbl, "TextColor3", "muted")
            bindText(lbl, labelKey)

            local box = make("TextBox", {
                Size = UDim2.new(1, -24, 0, 30),
                Position = UDim2.fromOffset(12, 30),
                BorderSizePixel = 0,
                Font = Enum.Font.Gotham,
                TextSize = 13,
                TextXAlignment = Enum.TextXAlignment.Left,
                ClearTextOnFocus = false,
            }, card)
            trackTheme(box, "BackgroundColor3", "input")
            trackTheme(box, "TextColor3", "text")
            addCorner(box, 8)

            local current = tostring(store:get(flag) or "")
            local changeCb = nil
            local function render(v)
                current = tostring(v or "")
                box.Text = current
            end

            conns[#conns + 1] = box.FocusLost:Connect(function()
                render(box.Text)
                if changeCb then changeCb(current) end
            end)

            unsubs[#unsubs + 1] = binder.text(store, {
                get = function() return current end,
                set = render,
                onChange = function(fn)
                    changeCb = fn
                    return function() changeCb = nil end
                end,
            }, flag)
        end

        -- ตัวเลือกแบบหมุนค่า (เช่น โหมด, ภาษา, ธีม, ด้านที่ยืน)
        function api.choice(labelKey, flag, choices)
            local card = makeCard(44)
            local lbl = make("TextLabel", {
                Size = UDim2.new(1, -138, 1, 0),
                Position = UDim2.fromOffset(12, 0),
                BackgroundTransparency = 1,
                Font = Enum.Font.GothamMedium,
                TextSize = isCompact and 13 or 14,
                TextXAlignment = Enum.TextXAlignment.Left,
            }, card)
            trackTheme(lbl, "TextColor3", "text")
            bindText(lbl, labelKey)

            local btnChoice = make("TextButton", {
                Size = UDim2.fromOffset(118, 30),
                Position = UDim2.new(1, -128, 0.5, -15),
                BorderSizePixel = 0,
                Font = Enum.Font.GothamBold,
                TextSize = 13,
            }, card)
            trackTheme(btnChoice, "BackgroundColor3", "input")
            trackTheme(btnChoice, "TextColor3", "text")
            addCorner(btnChoice, 8)

            local current = store:get(flag)
            local changeCb = nil

            local function labelFor(val)
                for i = 1, #choices do
                    local c = choices[i]
                    if c.value == val then
                        return c.labelKey and lang.T(c.labelKey) or tostring(c.label or c.value)
                    end
                end
                return tostring(val)
            end

            local function render(val)
                current = val
                btnChoice.Text = labelFor(val)
            end

            locEntries[#locEntries + 1] = {
                obj = btnChoice,
                fn = function() btnChoice.Text = labelFor(current) end,
            }

            conns[#conns + 1] = btnChoice.MouseButton1Click:Connect(function()
                local idx = 1
                for i = 1, #choices do
                    if choices[i].value == current then idx = i; break end
                end
                local nextItem = choices[(idx % #choices) + 1]
                render(nextItem.value)
                if changeCb then changeCb(nextItem.value) end
            end)

            unsubs[#unsubs + 1] = binder.choice(store, {
                get = function() return current end,
                set = render,
                onChange = function(fn)
                    changeCb = fn
                    return function() changeCb = nil end
                end,
            }, flag)
        end

        -- รายการเลือกหลายข้อ พร้อมช่องค้นหาแบบหน่วงเวลา (debounce) และใช้แถวซ้ำ
        function api.multiSelect(labelKey, flag, getOptionsFn)
            local holder = make("Frame", {
                Size = UDim2.new(1, 0, 0, 44),
                AutomaticSize = Enum.AutomaticSize.Y,
                BorderSizePixel = 0,
                ClipsDescendants = true,
            }, page)
            trackTheme(holder, "BackgroundColor3", "card")
            addCorner(holder, 10)
            local st = addStroke(holder, pal.stroke, 1)
            trackTheme(st, "Color", "stroke")

            local topBtn = make("TextButton", {
                Size = UDim2.new(1, 0, 0, 44),
                BackgroundTransparency = 1,
                Text = "",
            }, holder)

            local titleLbl = make("TextLabel", {
                Size = UDim2.new(0.55, -12, 1, 0),
                Position = UDim2.fromOffset(12, 0),
                BackgroundTransparency = 1,
                Font = Enum.Font.GothamMedium,
                TextSize = isCompact and 13 or 14,
                TextXAlignment = Enum.TextXAlignment.Left,
            }, topBtn)
            trackTheme(titleLbl, "TextColor3", "text")
            bindText(titleLbl, labelKey)

            local summaryLbl = make("TextLabel", {
                Size = UDim2.new(0.45, -16, 1, 0),
                Position = UDim2.new(0.55, 0, 0, 0),
                BackgroundTransparency = 1,
                Font = Enum.Font.Gotham,
                TextSize = 13,
                TextXAlignment = Enum.TextXAlignment.Right,
            }, topBtn)
            trackTheme(summaryLbl, "TextColor3", "muted")

            local drawer = make("Frame", {
                Size = UDim2.new(1, -16, 0, 176),
                Position = UDim2.fromOffset(8, 44),
                BackgroundTransparency = 1,
                Visible = false,
            }, holder)

            local searchBox = make("TextBox", {
                Size = UDim2.new(1, 0, 0, 30),
                BorderSizePixel = 0,
                Font = Enum.Font.Gotham,
                TextSize = 13,
                Text = "",
                PlaceholderText = lang.T("searchHint"),
                ClearTextOnFocus = false,
            }, drawer)
            trackTheme(searchBox, "BackgroundColor3", "input")
            trackTheme(searchBox, "TextColor3", "text")
            addCorner(searchBox, 8)
            locEntries[#locEntries + 1] = {
                obj = searchBox,
                fn = function() searchBox.PlaceholderText = lang.T("searchHint") end,
            }

            local listScroll = make("ScrollingFrame", {
                Size = UDim2.new(1, 0, 1, -38),
                Position = UDim2.fromOffset(0, 34),
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                ScrollBarThickness = 3,
                CanvasSize = UDim2.new(0, 0, 0, 0),
                AutomaticCanvasSize = Enum.AutomaticSize.Y,
            }, drawer)
            make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, listScroll)

            local selectedMap = {}
            local rowPool = {}
            local changeCb = nil
            local debounceThread = nil

            local function updateSummary()
                local count, single = 0, nil
                for k, v in pairs(selectedMap) do
                    if v then count = count + 1; single = k end
                end
                if count == 0 then
                    summaryLbl.Text = lang.T("pickAll")
                elseif count == 1 then
                    summaryLbl.Text = tostring(single)
                else
                    summaryLbl.Text = lang.T("pickCount", count)
                end
            end

            locEntries[#locEntries + 1] = { obj = summaryLbl, fn = updateSummary }

            local function emitList()
                local out = {}
                for k, v in pairs(selectedMap) do
                    if v then out[#out + 1] = k end
                end
                table.sort(out)
                updateSummary()
                if changeCb then changeCb(out) end
            end

            local function renderRows()
                local options = (type(getOptionsFn) == "function" and getOptionsFn()) or {}
                local q = tostring(searchBox.Text or ""):lower()
                local shown = 0
                for i = 1, #options do
                    local opt = tostring(options[i])
                    if q == "" or opt:lower():find(q, 1, true) then
                        shown = shown + 1
                        local row = rowPool[shown]
                        if not row then
                            row = make("TextButton", {
                                Size = UDim2.new(1, -6, 0, 30),
                                BorderSizePixel = 0,
                                Font = Enum.Font.Gotham,
                                TextSize = 13,
                                TextXAlignment = Enum.TextXAlignment.Left,
                            }, listScroll)
                            addCorner(row, 6)
                            make("UIPadding", { PaddingLeft = UDim.new(0, 8) }, row)
                            rowPool[shown] = row
                            conns[#conns + 1] = row.MouseButton1Click:Connect(function()
                                local item = row:GetAttribute("OptValue")
                                if not item then return end
                                selectedMap[item] = not selectedMap[item]
                                row.BackgroundColor3 = selectedMap[item] and pal.accentSoft or pal.input
                                emitList()
                            end)
                        end
                        row:SetAttribute("OptValue", opt)
                        row.Text = opt
                        row.TextColor3 = pal.text
                        row.BackgroundColor3 = selectedMap[opt] and pal.accentSoft or pal.input
                        row.Visible = true
                    end
                end
                for j = shown + 1, #rowPool do
                    rowPool[j].Visible = false
                end
            end

            conns[#conns + 1] = topBtn.MouseButton1Click:Connect(function()
                drawer.Visible = not drawer.Visible
                if drawer.Visible then renderRows() end
            end)

            -- หน่วงการกรอง 0.2 วิหลังหยุดพิมพ์
            conns[#conns + 1] = searchBox:GetPropertyChangedSignal("Text"):Connect(function()
                if not drawer.Visible then return end
                if debounceThread then pcall(task.cancel, debounceThread) end
                debounceThread = task.delay(0.2, function()
                    debounceThread = nil
                    if drawer.Visible then renderRows() end
                end)
            end)

            unsubs[#unsubs + 1] = binder.multiSelect(store, {
                set = function(list)
                    table.clear(selectedMap)
                    if type(list) == "table" then
                        for i = 1, #list do selectedMap[list[i]] = true end
                    end
                    updateSummary()
                    if drawer.Visible then renderRows() end
                end,
                onChange = function(fn)
                    changeCb = fn
                    return function() changeCb = nil end
                end,
            }, flag)

            return { refresh = renderRows }
        end

        return api
    end

    local function destroy()
        for i = 1, #unsubs do pcall(unsubs[i]) end
        table.clear(unsubs)
        for i = 1, #conns do pcall(function() conns[i]:Disconnect() end) end
        table.clear(conns)
        if gui and gui.Parent then gui:Destroy() end
    end

    return {
        createTab = createTab,
        selectTab = selectTab,
        destroy = destroy,
        setVisible = function(v) main.Visible = v == true end,
    }
end

return UI
