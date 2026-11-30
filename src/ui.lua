--[[
    NoctisHub :: ui.lua  (v5 — responsive build)

    Rebuilt around how Roblox ui actually scales, instead of one hard-coded
    design resolution:

      * everything is authored in "design units" inside a root frame that has a
        single UIScale, so one scale number drives the whole window
      * that scale comes from the viewport: desktop keeps a 1280x720 canvas,
        touch devices get a fullscreen window and a larger type scale, so the ui
        is never shrunk to unreadable 10px text on a phone
      * sizes are scale-based wherever a share of the parent is meant (cards are
        width 1,0), offset only for borders, radii and hit areas
      * cards and text grow with AutomaticSize + UIListLayout, so nothing is cut
        off when the font renders wider on a different device
      * scroll pages use AutomaticCanvasSize = Y with CanvasSize 0,0,0,0 (the
        combination that actually works) instead of manual canvas heights
      * buttons listen to Activated (touch + mouse + gamepad) with a
        MouseButton1Click fallback, and every tappable row is at least 44 units
      * the ScreenGui asks for device safe insets, so notches and rounded screen
        corners cannot eat the close button
      * layout switches with the device: sidebar + floating window on desktop,
        fullscreen window with a horizontal tab strip and a bottom action bar
        on touch
      * popovers (dropdown, colour picker) clamp themselves inside the screen on
        every edge and flip above the row when they would run off the bottom

    API is unchanged from v3, so app.lua and elements.lua keep working.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")
local CoreGui = game:GetService("CoreGui")
local Lighting = game:GetService("Lighting")

local LP = Players.LocalPlayer

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

----------------------------------------------------------------
-- palette: one hue, no white/grey/black
----------------------------------------------------------------

local function luminance(c)
    local function f(x)
        return x <= 0.03928 and x / 12.92 or ((x + 0.055) / 1.055) ^ 2.4
    end
    return 0.2126 * f(c.R) + 0.7152 * f(c.G) + 0.0722 * f(c.B)
end

-- a text colour the user picked is never allowed to become unreadable
local function readableText(c, surface)
    local a, b = luminance(c), luminance(surface)
    local ratio = (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05)
    if ratio >= 4.5 then return c end
    local h, s = c:ToHSV()
    return Color3.fromHSV(h, math.min(s, 0.30), 0.97)
end

local PRESETS = {
    Azure = Color3.fromRGB(64, 158, 255),
    Ocean = Color3.fromRGB(40, 196, 232),
    Indigo = Color3.fromRGB(126, 142, 255),
    Ice = Color3.fromRGB(104, 204, 255),
}

local PRESET_ORDER = { "Azure", "Ocean", "Indigo", "Ice" }

local function tone(h, s, v)
    return Color3.fromHSV(h % 1, clamp(s, 0.16, 1), clamp(v, 0.10, 1))
end

local function buildPalette(accent, textOverride)
    local h, s = accent:ToHSV()
    if s < 0.25 then s = 0.72 end
    h = h % 1

    local function shade(v, sat, dh)
        return tone(h + (dh or 0), s * (sat or 1), v)
    end

    local card = shade(0.51, 0.88)

    return {
        base = shade(0.34, 1.00),
        panel = shade(0.40, 0.98),
        panel2 = shade(0.45, 0.94),
        card = card,
        cardHi = shade(0.58, 0.84),
        track = shade(0.65, 0.78),
        line = shade(0.71, 0.70),
        hairline = shade(0.80, 0.58),

        accent = shade(0.98, 0.55),
        accent2 = shade(0.92, 0.62, 0.05),
        accentDeep = shade(0.55, 0.95),

        text = textOverride and readableText(textOverride, card) or shade(0.99, 0.16),
        dim = shade(0.92, 0.22),
        mute = shade(0.84, 0.28),

        ok = Color3.fromRGB(126, 238, 214),
        bad = Color3.fromRGB(255, 134, 152),
        warn = Color3.fromRGB(255, 214, 138),

        winGradMid = shade(0.43, 0.96),
        topGradA = shade(0.55, 0.90),
        topGradB = shade(0.45, 0.94),
        titleGradB = shade(0.95, 0.45, 0.05),
        headlineA = shade(0.99, 0.35),
        innerHighlight = shade(0.90, 0.25),
        sheenA = shade(0.62, 0.45),
        sheenB = shade(0.92, 0.25),
        pillGradA = shade(0.58, 0.95),
        knob = shade(0.82, 0.40),
        knobOn = shade(0.99, 0.22),
        dangerBg = tone(h + 0.92, 0.55, 0.42),
        onAccent = shade(0.99, 0.15),
    }
end

-- P is a stable table on purpose: app.lua reads UI.palette, so we mutate in place
local P = {}

local function applyTheme(name, accent, textColor)
    local key = PRESETS[name] and name or "Azure"
    local source = accent or PRESETS[key]

    for k in pairs(P) do P[k] = nil end
    for k, v in pairs(buildPalette(source, textColor)) do P[k] = v end

    P.name = key
    P.accentBase = source
    P.textOverride = textColor
    return P.name
end

applyTheme("Azure")

----------------------------------------------------------------
-- responsive layout
----------------------------------------------------------------

local FONT = Enum.Font.GothamMedium
local FONT_B = Enum.Font.GothamBold
local MONO = Enum.Font.Code

-- design canvas for desktop; touch gets a fullscreen window instead
local DESIGN_W, DESIGN_H = 1280, 720
local MIN_SCALE, MAX_SCALE = 0.55, 1.6

local RADIUS_CARD, RADIUS_ROW = 12, 10
local RADIUS_PANEL, RADIUS_WIN = 14, 18
local PANEL_GAP = 8           -- gap between the window edge and its panels
local WIN_MAX_W, WIN_MAX_H = 1000, 660
local WIN_MARGIN_W = 28       -- free space around the floating window
local WIN_MARGIN_TOUCH = 5    -- phones get the whole screen

local UI = {}
UI.palette = P
UI.version = "5"
UI.themeOrder = PRESET_ORDER

function UI.setTheme(name, accent, textColor)
    return applyTheme(name, accent, textColor)
end

function UI.themeNames()
    return PRESET_ORDER
end

function UI.presets()
    return PRESETS
end

function UI.readableText(c, surface)
    if not c then return nil end
    return readableText(c, surface or P.card)
end

function UI.preview(accent, textColor)
    return buildPalette(accent or PRESETS.Azure, textColor)
end

local function viewport()
    local cam = workspace.CurrentCamera
    local size = cam and cam.ViewportSize
    if not size or size.Y <= 0 then
        return Vector2.new(1280, 720)
    end
    return size
end

local function isTouchDevice()
    if type(getgenv) == "function" and getgenv().NoctisHubForceMobile == true then
        return true
    end
    local touch = UserInputService.TouchEnabled
    local keyboard = UserInputService.KeyboardEnabled
    return touch == true and keyboard == false
end

-- desktop: keep a 1280x720 design canvas, so type stays the same physical size
-- phone: shrink far less, otherwise a 360px tall screen would render 7px text
local function computeScale(vp, touch)
    if touch then
        return clamp(vp.Y / 380, 0.85, 1.20)
    end
    return clamp(math.min(vp.X / DESIGN_W, vp.Y / DESIGN_H), 0.75, 1.35)
end

----------------------------------------------------------------
-- builders
----------------------------------------------------------------

local function corner(obj, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 8)
    c.Parent = obj
    return c
end

local function stroke(obj, color, transparency, thickness)
    local s = Instance.new("UIStroke")
    s.Color = color or P.line
    s.Transparency = transparency or 0.45
    s.Thickness = thickness or 1
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = obj
    return s
end

local function frame(parent, size, pos, color, transparency)
    local f = Instance.new("Frame")
    f.Size = size or UDim2.new(1, 0, 0, 40)
    f.Position = pos or UDim2.new(0, 0, 0, 0)
    f.BackgroundColor3 = color or P.card
    f.BackgroundTransparency = transparency or 0
    f.BorderSizePixel = 0
    f.Parent = parent
    return f
end

local function label(parent, text, size, color, font, xAlign)
    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, 0, 1, 0)
    l.BackgroundTransparency = 1
    l.BorderSizePixel = 0
    l.Text = text or ""
    l.TextSize = size or 14
    l.TextColor3 = color or P.text
    l.Font = font or FONT
    l.TextXAlignment = xAlign or Enum.TextXAlignment.Left
    l.TextYAlignment = Enum.TextYAlignment.Center
    l.RichText = false
    l.TextTruncate = Enum.TextTruncate.AtEnd
    l.Parent = parent
    return l
end

local function padding(obj, x, y)
    local p = Instance.new("UIPadding")
    local v = UDim.new(0, x or 0)
    local h = UDim.new(0, y or x or 0)
    p.PaddingLeft = v
    p.PaddingRight = v
    p.PaddingTop = h
    p.PaddingBottom = h
    p.Parent = obj
    return p
end

local function listLayout(obj, gap, align)
    local l = Instance.new("UIListLayout")
    l.Padding = UDim.new(0, gap or 6)
    l.SortOrder = Enum.SortOrder.LayoutOrder
    l.HorizontalAlignment = align or Enum.HorizontalAlignment.Center
    l.Parent = obj
    return l
end

local function gradient(obj, colors, rotation, transparencySeq)
    local g = Instance.new("UIGradient")
    g.Color = colors or ColorSequence.new(P.accent, P.accent2)
    g.Rotation = rotation or 0
    if transparencySeq then
        g.Transparency = transparencySeq
    end
    g.Parent = obj
    return g
end

local function tween(obj, seconds, props, style, dir)
    local info = TweenInfo.new(
        seconds or 0.18,
        style or Enum.EasingStyle.Quad,
        dir or Enum.EasingDirection.Out
    )
    local t = TweenService:Create(obj, info, props)
    t:Play()
    return t
end

local function tweenColor(obj, seconds, prop, color)
    return tween(obj, seconds, { [prop] = color })
end

-- Activated covers touch, mouse and gamepad; MouseButton1Click is the fallback
-- for clients (and the test harness) that do not expose it
local function onClick(button, fn)
    local connected = false
    if button.Activated then
        local ok, conn = pcall(function()
            return button.Activated:Connect(function() fn() end)
        end)
        connected = ok and conn ~= nil
    end
    if not connected then
        button.MouseButton1Click:Connect(function() fn() end)
    end
end

local function fadeIn(root, delay)
    local targets = {}
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then
            if d.TextTransparency < 1 then
                targets[#targets + 1] = { obj = d, prop = "TextTransparency", value = d.TextTransparency }
            end
        elseif d:IsA("GuiObject") and d.BackgroundTransparency < 1 then
            targets[#targets + 1] = { obj = d, prop = "BackgroundTransparency", value = d.BackgroundTransparency }
        end
    end

    for _, t in ipairs(targets) do
        t.obj[t.prop] = 1
    end

    local perThread = 8
    for start = 1, #targets, perThread do
        task.spawn(function()
            task.wait((delay or 0) + math.min(start * 0.003, 0.24))
            local last = math.min(start + perThread - 1, #targets)
            for i = start, last do
                local t = targets[i]
                if t.obj and t.obj.Parent then
                    tween(t.obj, 0.22, { [t.prop] = t.value })
                end
            end
        end)
    end
end

----------------------------------------------------------------
-- window
----------------------------------------------------------------

function UI.new(opts)
    opts = opts or {}

    local self = setmetatable({}, { __index = UI })

    self.theme = applyTheme(opts.theme, opts.accent, opts.text)
    self.title = opts.title or "NoctisHub"
    self.version = opts.version or ""
    self.tabs = {}
    self.conns = {}
    self.notifies = {}
    self.unloaded = false

    self.touch = isTouchDevice()
    self.mode = self.touch and "mobile" or "desktop"
    self.viewport = viewport()
    self.scale = clamp(tonumber(opts.scale) or computeScale(self.viewport, self.touch), MIN_SCALE, MAX_SCALE)

    -- design units -> on-screen pixels happens once, through the root UIScale
    function self:px(n)
        return math.max(1, math.floor(n * self.scale + 0.5))
    end

    function self:IsTouch()
        return self.touch
    end

    self:_build()
    return self
end

function UI:_track(conn)
    if conn then
        table.insert(self.conns, conn)
    end
    return conn
end

function UI:_cb(fn, ...)
    if not fn then return end
    local args = table.pack(...)
    if type(self.run) == "function" then
        return self:run(function() fn(table.unpack(args, 1, args.n)) end)
    end
    local ok, err = pcall(fn, table.unpack(args, 1, args.n))
    if not ok then warn("[NoctisHub] widget error: " .. tostring(err)) end
end

-- every callback the ui triggers runs in a tracked thread, so unload can stop it
function UI:run(fn)
    if self.unloaded then return end
    local thread = task.spawn(function()
        local ok, err = pcall(fn)
        if not ok then warn("[NoctisHub] ui callback error: " .. tostring(err)) end
    end)
    if type(getgenv) == "function" then
        local hub = getgenv().NoctisHub
        if type(hub) == "table" and type(hub.threads) == "table" then
            table.insert(hub.threads, thread)
        end
    end
    return thread
end

function UI:_parentScreen(screen)
    local parent
    if type(gethui) == "function" then
        local ok, h = pcall(gethui)
        if ok then parent = h end
    end
    if not parent then
        local ok = pcall(function() screen.Parent = CoreGui end)
        parent = ok and CoreGui or nil
    end
    if not parent then parent = LP:WaitForChild("PlayerGui") end

    -- never two hubs: a previous boot (or a manual re-run) may have left its
    -- ScreenGui behind, so clear the way before we add ours
    local okKids, kids = pcall(function() return parent:GetChildren() end)
    if okKids and kids then
        for _, child in ipairs(kids) do
            if child ~= screen and child.Name == screen.Name and child:IsA("ScreenGui") then
                pcall(function() child:Destroy() end)
            end
        end
    end

    screen.Parent = parent

    local okEnv, env = pcall(getgenv)
    if okEnv and type(env) == "table" then
        local list = env.NoctisHubGuis
        if type(list) ~= "table" then
            list = {}
            env.NoctisHubGuis = list
        end
        list[#list + 1] = screen
    end
end

local ROW_H = 42          -- desktop row height in design units
local ROW_H_TOUCH = 46    -- touch: bigger hit targets
local SIDEBAR_W = 176
local TOPBAR_H = 52

function UI:_rowHeight()
    return self.touch and ROW_H_TOUCH or ROW_H
end

function UI:_build()
    local vp = self.viewport
    local touch = self.touch

    local screen = Instance.new("ScreenGui")
    screen.Name = "NoctisHub"
    screen.ResetOnSpawn = false
    screen.IgnoreGuiInset = true
    screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    screen.DisplayOrder = 9999

    -- keep the ui out of notches / rounded corners where the client supports it
    pcall(function() screen.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end)
    pcall(function() screen.SafeAreaCompatibility = Enum.SafeAreaCompatibility.FullscreenExtension end)
    pcall(function() screen.ClipToDeviceSafeArea = true end)

    self:_parentScreen(screen)
    self.gui = screen

    local root = frame(screen, UDim2.fromOffset(vp.X / self.scale, vp.Y / self.scale),
        UDim2.new(0, 0, 0, 0), P.base, 1)
    root.ZIndex = 1
    self.root = root

    local uiScale = Instance.new("UIScale")
    uiScale.Scale = self.scale
    uiScale.Parent = root
    self.uiScale = uiScale

    local px = function(n) return self:px(n) end

    -- window ------------------------------------------------------
    -- design units, not px(): the window is the reference its children inset from
    local winW, winH
    if touch then
        winW = root.Size.X.Offset - WIN_MARGIN_TOUCH * 2
        winH = root.Size.Y.Offset - WIN_MARGIN_TOUCH * 2
    else
        winW = math.min(WIN_MAX_W, root.Size.X.Offset - WIN_MARGIN_W * 2)
        winH = math.min(WIN_MAX_H, root.Size.Y.Offset - WIN_MARGIN_W * 2)
    end

    -- anchored top-left: the drag code maps AbsolutePosition straight onto
    -- Position, which only lines up when the anchor is 0,0
    local win = frame(root, UDim2.fromOffset(winW, winH),
        UDim2.new(0.5, -winW / 2, 0.5, -winH / 2), P.panel, 0.02)
    win.AnchorPoint = Vector2.new(0, 0)
    win.ClipsDescendants = true
    win.ZIndex = 3
    corner(win, px(RADIUS_WIN))
    local winStroke = stroke(win, P.hairline, 0.8, 1)
    self.frame = win
    self.winStroke = winStroke
    self.windowSize = UDim2.fromOffset(winW, winH)

    self.bgGrad = gradient(win, ColorSequence.new({
        ColorSequenceKeypoint.new(0, P.topGradA),
        ColorSequenceKeypoint.new(0.55, P.panel2),
        ColorSequenceKeypoint.new(1, P.panel),
    }), 90)

    -- top bar -----------------------------------------------------
    local topH = touch and px(TOPBAR_H + 4) or px(TOPBAR_H)
    -- header sits straight on the window gradient: the panels below carry the
    -- structure now, so a full-width band would only add another rectangle
    local top = frame(win, UDim2.new(1, 0, 0, topH), UDim2.new(0, 0, 0, 0), P.panel2, 1)
    top.ZIndex = 4
    self.top = top

    local buttonSize = touch and px(44) or px(30)
    local ctrlInset = px(12)
    local ctrlGap = px(8)
    local controlsW = ctrlInset + buttonSize * 2 + ctrlGap

    -- the header itself is the grab area, but only left of the window controls
    local dragHandle = frame(top, UDim2.new(1, -(controlsW + px(8)), 1, 0), nil, P.base, 1)
    dragHandle.ZIndex = 8
    self.dragHandle = dragHandle

    local dot = frame(top, UDim2.new(0, px(8), 0, px(8)), UDim2.new(0, px(18), 0.5, -px(4)), P.accent, 0)
    dot.ZIndex = 6
    corner(dot, px(4))
    self.dot = dot

    local title = label(top, self.title, px(touch and 17 or 18), P.text, FONT_B)
    title.Position = UDim2.new(0, px(34), 0, 0)
    title.Size = UDim2.new(0.5, 0, 1, 0)
    title.ZIndex = 6

    if not touch then
        local subtitle = label(top, "desktop layout", px(11), P.mute, FONT)
        subtitle.Position = UDim2.new(0, px(34 + 96), 0, 0)
        subtitle.Size = UDim2.new(0, px(120), 1, 0)
        subtitle.ZIndex = 6
    end

    if self.version ~= "" then
        local chipW = px(58)
        local chip = frame(top, UDim2.new(0, chipW, 0, px(20)),
            UDim2.new(1, -(controlsW + px(10) + chipW), 0.5, -px(10)), P.accent, 0.82)
        chip.ZIndex = 6
        corner(chip, px(6))
        local cl = label(chip, "v" .. self.version, px(11), P.accent, FONT_B, Enum.TextXAlignment.Center)
        cl.ZIndex = 7
    end

    -- the right inset is measured from the window edge and includes the button,
    -- so the control can never end up half outside the clipped window
    local function windowButton(glyph, rightInset, color, cb)
        local b = Instance.new("TextButton")
        b.Size = UDim2.fromOffset(buttonSize, buttonSize)
        b.AnchorPoint = Vector2.new(0, 0)
        b.Position = UDim2.new(1, -(rightInset + buttonSize), 0.5, -buttonSize / 2)
        b.BackgroundColor3 = P.base
        b.BackgroundTransparency = 0.18
        b.BorderSizePixel = 0
        b.Text = glyph
        b.Font = FONT_B
        b.TextSize = px(touch and 20 or 17)
        b.TextColor3 = color
        b.AutoButtonColor = false
        b.ZIndex = 9
        b.Parent = top
        corner(b, px(10))
        local bs = stroke(b, color, 0.5, 1)

        if not touch then
            b.MouseEnter:Connect(function()
                tween(b, 0.14, { BackgroundTransparency = 0.05 })
                tween(bs, 0.14, { Transparency = 0.2 })
                tweenColor(b, 0.14, "TextColor3", P.text)
            end)
            b.MouseLeave:Connect(function()
                tween(b, 0.14, { BackgroundTransparency = 0.18 })
                tween(bs, 0.14, { Transparency = 0.5 })
                tweenColor(b, 0.14, "TextColor3", color)
            end)
        end
        onClick(b, function()
            tween(b, 0.08, { BackgroundTransparency = 0.45 })
            task.delay(0.14, function()
                tween(b, 0.18, { BackgroundTransparency = 0.18 })
            end)
            cb()
        end)
        return b
    end

    self.minBtn = windowButton("-", ctrlInset + buttonSize + ctrlGap, P.dim, function()
        self:Minimize()
    end)
    self.closeBtn = windowButton("X", ctrlInset, P.bad, function()
        if self.onClose then self.onClose() else self:Destroy() end
    end)

    -- body: sidebar + content on desktop, tabs on top + content on touch
    local bodyY = topH

    local content
    if touch then
        local gap = px(PANEL_GAP)
        local stripH = px(56)
        local strip = frame(win, UDim2.new(1, -gap * 2, 0, stripH), UDim2.new(0, gap, 0, bodyY + px(4)),
            P.panel2, 0.55)
        corner(strip, px(RADIUS_PANEL))
        strip.ZIndex = 4
        strip.ClipsDescendants = true
        self.strip = strip
        self.stripH = stripH

        local scroller = Instance.new("ScrollingFrame")
        scroller.Size = UDim2.new(1, -px(16), 1, 0)
        scroller.Position = UDim2.new(0, px(8), 0, 0)
        scroller.BackgroundTransparency = 1
        scroller.BorderSizePixel = 0
        scroller.ScrollBarThickness = px(2)
        scroller.ScrollBarImageColor3 = P.accent
        scroller.ScrollingDirection = Enum.ScrollingDirection.X
        scroller.CanvasSize = UDim2.new(0, 0, 0, 0)
        scroller.AutomaticCanvasSize = Enum.AutomaticSize.X
        scroller.ElasticBehavior = Enum.ElasticBehavior.WhenScrollable
        scroller.ZIndex = 5
        scroller.Parent = strip
        self.navScroller = scroller
        self.nav = scroller

        local navLayout = Instance.new("UIListLayout")
        navLayout.FillDirection = Enum.FillDirection.Horizontal
        navLayout.Padding = UDim.new(0, px(6))
        navLayout.VerticalAlignment = Enum.VerticalAlignment.Center
        navLayout.SortOrder = Enum.SortOrder.LayoutOrder
        navLayout.Parent = scroller

        local contentPad = px(6)
        -- no action bar unless something asks for a footer button: a phone
        -- should not give up 60 units of height for an empty panel
        self.contentGap = gap
        self.touchBarH = px(60)
        self.contentTop = bodyY + px(4) + stripH + gap
        content = frame(win, UDim2.new(1, -gap * 2, 1, -(self.contentTop + gap)),
            UDim2.new(0, gap, 0, self.contentTop), P.panel, 0.15)
        content.ZIndex = 4
        corner(content, px(RADIUS_PANEL))
        stroke(content, P.hairline, 0.88, 1)
        self.content = content
        self.contentPad = contentPad
    else
        local gap = px(PANEL_GAP)
        local sideW = px(SIDEBAR_W)
        local side = frame(win, UDim2.new(0, sideW, 1, -bodyY - gap * 2),
            UDim2.new(0, gap, 0, bodyY + gap), P.base, 0.28)
        side.ZIndex = 4
        corner(side, px(RADIUS_PANEL))
        stroke(side, P.hairline, 0.88, 1)
        self.side = side

        local nav = frame(side, UDim2.new(1, -px(16), 0, 0), UDim2.new(0, px(8), 0, px(10)), P.base, 1)
        nav.BackgroundTransparency = 1
        nav.AutomaticSize = Enum.AutomaticSize.Y
        nav.ZIndex = 5
        listLayout(nav, px(4))
        self.nav = nav

        local footer = frame(side, UDim2.new(1, -px(16), 0, px(66)), UDim2.new(0, px(8), 1, -px(76)), P.base, 1)
        footer.BackgroundTransparency = 1
        footer.ZIndex = 5
        self.footer = footer
        self.footerHorizontal = false
        self.footerButtons = {}

        content = frame(win, UDim2.new(1, -sideW - gap * 2, 1, -bodyY - gap * 2),
            UDim2.new(0, sideW + gap, 0, bodyY + gap), P.panel2, 0.28)
        content.ZIndex = 4
        corner(content, px(RADIUS_PANEL))
        stroke(content, P.hairline, 0.88, 1)
        self.content = content
        self.contentPad = gap
    end

    -- overlay for dropdowns / popups
    local overlay = frame(root, UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), P.base, 1)
    overlay.BackgroundTransparency = 1
    overlay.ZIndex = 40
    self.overlay = overlay

    -- minimised pill: text only, big enough to tap
    local pillW = touch and px(150) or px(160)
    local pillH = touch and px(46) or px(38)
    local pill = frame(root, UDim2.fromOffset(pillW, pillH), UDim2.new(0.5, -pillW / 2, 0, px(18)), P.panel2, 0.05)
    pill.Visible = false
    pill.ZIndex = 30
    corner(pill, px(pillH / 2))
    stroke(pill, P.hairline, 0.75, 1)
    self.pill = pill

    local pillDot = frame(pill, UDim2.new(0, px(8), 0, px(8)), UDim2.new(0, px(14), 0.5, -px(4)), P.accent, 0)
    pillDot.ZIndex = 31
    corner(pillDot, px(4))
    self.pillDot = pillDot

    local pillText = Instance.new("TextButton")
    pillText.BackgroundTransparency = 1
    pillText.Position = UDim2.new(0, px(28), 0, 0)
    pillText.Size = UDim2.new(1, -px(34), 1, 0)
    pillText.Font = FONT_B
    pillText.Text = self.title
    pillText.TextSize = px(touch and 15 or 14)
    pillText.TextXAlignment = Enum.TextXAlignment.Left
    pillText.TextColor3 = P.text
    pillText.TextTruncate = Enum.TextTruncate.AtEnd
    pillText.ZIndex = 31
    pillText.Parent = pill


    -- notifications -----------------------------------------------
    local notesW = touch and math.min(px(320), root.Size.X.Offset - px(24)) or px(320)
    local notesH = touch and px(220) or px(300)
    local notesBottom = touch and (px(220) + px(66)) or px(320)
    local notes = frame(root, UDim2.fromOffset(notesW, notesH),
        UDim2.new(1, -notesW - px(touch and 12 or 16), 1, -notesBottom), P.base, 1)
    notes.BackgroundTransparency = 1
    notes.ZIndex = 60
    local notesLayout = Instance.new("UIListLayout")
    notesLayout.Padding = UDim.new(0, px(8))
    notesLayout.SortOrder = Enum.SortOrder.LayoutOrder
    notesLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
    notesLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
    notesLayout.Parent = notes
    self.notes = notes
    self.notesW = notesW

    -- behaviours ---------------------------------------------------
    if not touch then
        self:_makeDraggable(win, dragHandle, {
            onDrop = function(position)
                if type(self.onDrop) == "function" then pcall(self.onDrop, "win", position) end
            end,
        })
        -- the minimised pill can be moved too; a tap without movement restores
        self:_makeDraggable(pill, pill, {
            onClick = function() self:Restore() end,
            alsoGrab = { pillText },
            onDrop = function(position)
                if type(self.onDrop) == "function" then pcall(self.onDrop, "pill", position) end
            end,
        })
    end

    win.Size = UDim2.fromOffset(winW * 0.96, winH * 0.96)
    win.BackgroundTransparency = 0.3
    tween(win, 0.3, { Size = UDim2.fromOffset(winW, winH), BackgroundTransparency = 0.02 },
        Enum.EasingStyle.Quint)

    self:_animate()

    self.toggleKey = Enum.KeyCode.RightShift
    self:_bindToggle()

    local function bindCamera()
        if self.unloaded then return end
        local cam = workspace.CurrentCamera
        if not cam or cam == self._boundCam then return end
        self._boundCam = cam
        local ok, conn = pcall(function()
            return cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
                self:RefreshScale()
            end)
        end)
        if ok and conn then self:_track(conn) end
        self:RefreshScale()
    end

    bindCamera()
    local okCam, camConn = pcall(function()
        return workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
            task.defer(bindCamera)
        end)
    end)
    if okCam and camConn then self:_track(camConn) end
end

-- scale helpers ---------------------------------------------------

function UI:RefreshScale()
    if self.unloaded or not self.root then return end
    local vp = viewport()
    self.viewport = vp

    if self.autoScale ~= false then
        self.scale = clamp(computeScale(vp, self.touch), MIN_SCALE, MAX_SCALE)
        if self.uiScale then self.uiScale.Scale = self.scale end
    end

    self.root.Size = UDim2.fromOffset(vp.X / self.scale, vp.Y / self.scale)

    local winW, winH
    if self.touch then
        winW = self.root.Size.X.Offset - WIN_MARGIN_TOUCH * 2
        winH = self.root.Size.Y.Offset - WIN_MARGIN_TOUCH * 2
    else
        winW = math.min(WIN_MAX_W, self.root.Size.X.Offset - WIN_MARGIN_W * 2)
        winH = math.min(WIN_MAX_H, self.root.Size.Y.Offset - WIN_MARGIN_W * 2)
    end

    if self.frame and not self.minimized then
        self.frame.Size = UDim2.fromOffset(winW, winH)
    end
    self.windowSize = UDim2.fromOffset(winW, winH)
end

function UI:SetScale(k)
    k = clamp(tonumber(k) or self.scale, MIN_SCALE, MAX_SCALE)
    self.autoScale = false
    self.scale = k
    if self.uiScale then self.uiScale.Scale = k end
    self:RefreshScale()
    return k
end

function UI:GetScale()
    return self.scale
end

function UI:TouchLayout()
    return self.touch
end

-- screen point -> root local design units
function UI:_toLocal(p)
    local origin = self.root and self.root.AbsolutePosition or Vector2.new(0, 0)
    return (p - origin) / self.scale
end

function UI:_animate()
    local t = 0
    local conn = RunService.RenderStepped:Connect(function(dt)
        if self.unloaded then return end
        if self.dragging then return end
        t = t + dt
        local pulse = 0.5 + 0.5 * math.sin(t * 1.4)
        if self.dot then self.dot.BackgroundTransparency = 0.12 + pulse * 0.22 end
        if self.pillDot and self.pill.Visible then
            self.pillDot.BackgroundTransparency = 0.12 + pulse * 0.25
        end
    end)
    self:_track(conn)
end

function UI:_bindToggle()
    local conn = UserInputService.InputBegan:Connect(function(input, typing)
        if typing then return end
        if self.toggleKey and input.KeyCode == self.toggleKey then
            self:Toggle()
        end
    end)
    self:_track(conn)
end

function UI:SetToggleKey(keyCode)
    self.toggleKey = keyCode
end

----------------------------------------------------------------
-- dragging (desktop only, touch uses the fullscreen layout)
----------------------------------------------------------------

-- Dragging: the press only records the anchor, the move only stores a target,
-- and the position is written once per frame. Writing Position for every mouse
-- sample (up to 1000 Hz on some mice) is what made the window trail the cursor.
function UI:_makeDraggable(target, handle, opts)
    opts = opts or {}
    local dragging, moved = false, false
    local startMouse, startX, startY
    local wantX, wantY

    local function pressBegin(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then return end
        dragging = true
        moved = false
        self.dragging = true
        startMouse = input.Position
        local p = self:_toLocal(target.AbsolutePosition)
        startX, startY = p.X, p.Y
        wantX, wantY = nil, nil
    end

    handle.InputBegan:Connect(pressBegin)
    if opts.alsoGrab then
        for _, extra in ipairs(opts.alsoGrab) do
            if extra then extra.InputBegan:Connect(pressBegin) end
        end
    end

    self:_track(RunService.RenderStepped:Connect(function()
        if not dragging or not wantX then return end
        -- integer pixels: no sub-pixel re-rasterising of the whole window
        target.Position = UDim2.new(0, math.floor(wantX + 0.5), 0, math.floor(wantY + 0.5))
        wantX, wantY = nil, nil
    end))

    self:_track(UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
            and input.UserInputType ~= Enum.UserInputType.Touch then return end

        local delta = (input.Position - startMouse) / self.scale
        if not moved then
            if math.abs(delta.X) < 2 and math.abs(delta.Y) < 2 then return end
            moved = true
        end

        local w, h = target.AbsoluteSize.X / self.scale, target.AbsoluteSize.Y / self.scale
        local rootW, rootH = self.root.Size.X.Offset, self.root.Size.Y.Offset
        local keepX = math.min(self:px(120), w)
        local keepY = math.min(self:px(44), h)

        wantX = clamp(startX + delta.X, -w + keepX, rootW - keepX)
        wantY = clamp(startY + delta.Y, 0, rootH - keepY)
    end))

    self:_track(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then return end
        if not dragging then return end
        local wasTap = not moved
        dragging = false
        self.dragging = false
        wantX, wantY = nil, nil
        if wasTap and opts.onClick then opts.onClick() end
        -- remember where it was dropped (app.lua stores it in the config)
        if not wasTap and opts.onDrop then
            pcall(opts.onDrop, target.Position)
        end
    end))
end

----------------------------------------------------------------
-- visibility
----------------------------------------------------------------

function UI:SetVisible(on)
    self.frame.Visible = on
end

function UI:Toggle()
    if self.pill.Visible then
        self:Restore()
    else
        self:Minimize()
    end
end

function UI:Minimize()
    if self.unloaded then return end
    local px = function(n) return self:px(n) end

    local from = self.frame.Size
    tween(self.frame, 0.16, {
        Size = UDim2.fromOffset(from.X.Offset * 0.92, from.Y.Offset * 0.92),
        BackgroundTransparency = 0.5,
    }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

    task.delay(0.16, function()
        if self.unloaded then return end
        self.frame.Visible = false
        self.frame.Size = self.windowSize
        self.pill.Visible = true
        local target = self.pill.Size
        self.pill.Size = UDim2.fromOffset(px(40), target.Y.Offset)
        tween(self.pill, 0.24, { Size = target }, Enum.EasingStyle.Back)
    end)

    self.minimized = true
end

function UI:Restore()
    if self.unloaded then return end
    self.pill.Visible = false
    self.frame.Visible = true
    self.frame.Size = UDim2.fromOffset(self.windowSize.X.Offset * 0.97, self.windowSize.Y.Offset * 0.97)
    self.frame.BackgroundTransparency = 0.18
    tween(self.frame, 0.22, { Size = self.windowSize, BackgroundTransparency = 0.02 },
        Enum.EasingStyle.Quint)
    self.minimized = false
end

----------------------------------------------------------------
-- notifications
----------------------------------------------------------------

function UI:Notify(title, text, kind)
    if self.unloaded then return end
    local px = function(n) return self:px(n) end

    kind = kind or "info"
    local color = kind == "error" and P.bad
        or (kind == "success" and P.ok
        or (kind == "warn" and P.warn or P.accent))

    local card = frame(self.notes, UDim2.new(1, 0, 0, px(58)), nil, P.card, 0.04)
    card.ZIndex = 61
    corner(card, px(RADIUS_CARD))
    stroke(card, color, 0.6, 1)

    local bar = frame(card, UDim2.new(0, px(2), 1, -px(14)), UDim2.new(0, 0, 0, px(7)), color, 0)
    bar.ZIndex = 62
    corner(bar, px(2))

    local t = label(card, tostring(title), px(13), P.text, FONT_B)
    t.Position = UDim2.new(0, px(14), 0, px(9))
    t.Size = UDim2.new(1, -px(28), 0, px(18))
    t.ZIndex = 62

    local b = label(card, tostring(text), px(12), P.dim)
    b.Position = UDim2.new(0, px(14), 0, px(27))
    b.Size = UDim2.new(1, -px(28), 0, px(20))
    b.TextTruncate = Enum.TextTruncate.AtEnd
    b.ZIndex = 62

    local timer = frame(card, UDim2.new(1, 0, 0, px(2)), UDim2.new(0, 0, 1, -px(2)), color, 0.3)
    timer.ZIndex = 62

    table.insert(self.notifies, card)
    while #self.notifies > 4 do
        local old = table.remove(self.notifies, 1)
        if old then old:Destroy() end
    end

    tween(timer, 4.4, { Size = UDim2.new(0, 0, 0, px(2)) })

    task.delay(4.6, function()
        if card and card.Parent then
            tween(card, 0.2, { BackgroundTransparency = 1 })
            task.delay(0.2, function()
                if card then card:Destroy() end
            end)
        end
    end)
end

----------------------------------------------------------------
-- tabs
----------------------------------------------------------------

local Tab = {}

function UI:Tab(name)
    local px = function(n) return self:px(n) end

    local btn = Instance.new("TextButton")
    btn.BackgroundColor3 = P.card
    btn.BackgroundTransparency = 1
    btn.BorderSizePixel = 0
    btn.Text = ""
    btn.AutoButtonColor = false
    btn.ZIndex = 6
    btn.Parent = self.nav
    corner(btn, px(RADIUS_ROW))

    local bar = frame(btn, UDim2.new(0, px(2), 0, 0), UDim2.new(0, 0, 0.5, 0), P.accent, 0)
    bar.AnchorPoint = Vector2.new(0, 0.5)
    bar.ZIndex = 8
    corner(bar, px(1))

    local t
    if self.touch then
        btn.Size = UDim2.new(0, 0, 0, px(44))
        btn.AutomaticSize = Enum.AutomaticSize.X
        padding(btn, px(14), 0)
        t = label(btn, name, px(13), P.dim, FONT, Enum.TextXAlignment.Center)
        t.Size = UDim2.new(0, 0, 1, 0)
        t.AutomaticSize = Enum.AutomaticSize.X
        t.TextTruncate = Enum.TextTruncate.None
    else
        btn.Size = UDim2.new(1, 0, 0, px(34))
        t = label(btn, name, px(14), P.dim, FONT)
        t.Position = UDim2.new(0, px(14), 0, 0)
        t.Size = UDim2.new(1, -px(22), 1, 0)
    end
    t.ZIndex = 7

    -- page: a scrolling frame that sizes its own canvas
    local page = frame(self.content, UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), P.panel, 1)
    page.BackgroundTransparency = 1
    page.Visible = false
    page.ZIndex = 4

    local scroll = Instance.new("ScrollingFrame")
    local pad = self.contentPad or 0
    scroll.Size = UDim2.new(1, -pad * 2, 1, -pad * 2)
    scroll.Position = UDim2.new(0, pad, 0, pad)
    scroll.BackgroundTransparency = 1
    scroll.BorderSizePixel = 0
    scroll.ScrollBarThickness = px(4)
    scroll.ScrollBarImageColor3 = P.accent
    scroll.ScrollBarImageTransparency = 0.35
    scroll.ScrollingDirection = Enum.ScrollingDirection.Y
    scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
    scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    scroll.ElasticBehavior = Enum.ElasticBehavior.WhenScrollable
    scroll.ZIndex = 5
    scroll.Parent = page

    local inner = frame(scroll, UDim2.new(1, 0, 0, 0), nil, P.panel, 1)
    inner.BackgroundTransparency = 1
    inner.AutomaticSize = Enum.AutomaticSize.Y
    inner.ZIndex = 5
    padding(inner, px(self.touch and 8 or 12), px(self.touch and 8 or 12))
    listLayout(inner, px(10), Enum.HorizontalAlignment.Center)

    local tab = {
        win = self,
        name = name,
        button = btn,
        bar = bar,
        label = t,
        page = page,
        scroll = scroll,
        inner = inner,
        sections = {},
        order = #self.tabs + 1,
    }
    setmetatable(tab, { __index = Tab })

    btn.LayoutOrder = tab.order

    if not self.touch then
        btn.MouseEnter:Connect(function()
            if self.activeTab ~= tab then
                tween(btn, 0.14, { BackgroundTransparency = 0.8 })
                tweenColor(t, 0.14, "TextColor3", P.text)
            end
        end)
        btn.MouseLeave:Connect(function()
            if self.activeTab ~= tab then
                tween(btn, 0.14, { BackgroundTransparency = 1 })
                tweenColor(t, 0.14, "TextColor3", P.dim)
            end
        end)
    end
    onClick(btn, function()
        tween(btn, 0.08, { BackgroundTransparency = 0.6 })
        task.delay(0.12, function()
            if self.activeTab ~= tab then
                tween(btn, 0.16, { BackgroundTransparency = 1 })
            end
        end)
        self:Select(tab)
    end)

    table.insert(self.tabs, tab)
    if #self.tabs == 1 then self:Select(tab) end
    return tab
end

function UI:Select(tab)
    if not tab or self.unloaded then return end
    local px = function(n) return self:px(n) end
    self.activeTab = tab

    for _, other in ipairs(self.tabs) do
        local on = other == tab
        other.page.Visible = on
        tween(other.button, 0.16, { BackgroundTransparency = on and 0.76 or 1 })
        tweenColor(other.label, 0.16, "TextColor3", on and P.text or P.dim)
        tween(other.bar, 0.18, { Size = UDim2.new(0, px(2), 0, on and px(18) or 0) }, Enum.EasingStyle.Back)
        if self.touch then
            -- keep the active chip visible in the horizontal strip
            local ok = pcall(function()
                local scroller = self.navScroller
                if scroller then
                    local x = other.button.AbsolutePosition.X - scroller.AbsolutePosition.X
                    local w = scroller.AbsoluteSize.X
                    local bw = other.button.AbsoluteSize.X
                    if x < 0 then
                        scroller.CanvasPosition = Vector2.new(math.max(0, scroller.CanvasPosition.X + x - px(4)), 0)
                    elseif x + bw > w then
                        scroller.CanvasPosition = Vector2.new(scroller.CanvasPosition.X + (x + bw - w) + px(4), 0)
                    end
                end
            end)
        end
    end

    tab.scroll.CanvasPosition = Vector2.new(0, 0)

    for i, sec in ipairs(tab.sections) do
        if not sec.animated then
            sec.animated = true
            fadeIn(sec.card, 0.02 + i * 0.03)
        end
    end
end

function Tab:Section(title)
    return UI.Section(self, title)
end

----------------------------------------------------------------
-- sections
----------------------------------------------------------------

local Section = {}
Section.__index = Section

function UI.MountSection(parent)
    return setmetatable({ body = parent, widgets = {}, tab = nil }, Section)
end

function Section:_add(row)
    row.LayoutOrder = #self.widgets + 1
    table.insert(self.widgets, row)
    return row
end

function Section:_px(n)
    local win = self.tab and self.tab.win
    return win and win:px(n) or n
end

-- touch screens need one extra design unit of type to stay readable
function Section:_type(n)
    if n == nil then return nil end
    local win = self.tab and self.tab.win
    if win and win.touch then return n + 1 end
    return n
end

function Section:_cb(fn, ...)
    if not fn then return end
    local args = table.pack(...)
    local win = self.tab and self.tab.win
    if win and type(win.run) == "function" then
        return win:run(function() fn(table.unpack(args, 1, args.n)) end)
    end
    local ok, err = pcall(fn, table.unpack(args, 1, args.n))
    if not ok then warn("[NoctisHub] widget error: " .. tostring(err)) end
end

-- cards size themselves: AutomaticSize on the card, the body and the rows means
-- no manual height maths and nothing clips when a font renders wider
function UI.Section(tab, title)
    local win = tab.win
    local px = function(n) return win:px(n) end
    local sec = setmetatable({ tab = tab, widgets = {}, order = #tab.sections + 1 }, Section)
    table.insert(tab.sections, sec)

    local card = frame(tab.inner, UDim2.new(1, 0, 0, 0), nil, P.card, 0.55)
    card.ZIndex = 5
    card.AutomaticSize = Enum.AutomaticSize.Y
    corner(card, px(RADIUS_CARD))
    stroke(card, P.hairline, 0.86, 1)
    card.LayoutOrder = sec.order
    padding(card, 0, px(12))

    local head = frame(card, UDim2.new(1, -px(28), 0, px(20)), UDim2.new(0, px(14), 0, px(8)), P.card, 1)
    head.BackgroundTransparency = 1
    head.ZIndex = 6

    local titleLabel = label(head, string.upper(tostring(title or "Section")), px(12), P.accent, FONT_B)
    titleLabel.ZIndex = 7

    local rule = frame(card, UDim2.new(1, -px(28), 0, 1), UDim2.new(0, px(14), 0, px(30)), P.hairline, 0.72)
    rule.ZIndex = 6

    local body = frame(card, UDim2.new(1, -px(28), 0, 0), UDim2.new(0, px(14), 0, px(38)), P.card, 1)
    body.BackgroundTransparency = 1
    body.AutomaticSize = Enum.AutomaticSize.Y
    body.ZIndex = 6
    listLayout(body, px(8), Enum.HorizontalAlignment.Center)

    sec.card = card
    sec.body = body
    sec.head = head
    return sec
end

----------------------------------------------------------------
-- widgets
----------------------------------------------------------------

local function wrappedRow(section, text, size, color, font)
    local px = function(n) return section:_px(n) end
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, 0, 0, 0)
    row.BackgroundTransparency = 1
    row.BorderSizePixel = 0
    row.AutomaticSize = Enum.AutomaticSize.Y
    row.ZIndex = 6
    row.Parent = section.body
    section:_add(row)

    local l = label(row, tostring(text), px(size), color, font)
    l.Size = UDim2.new(1, 0, 0, 0)
    l.AutomaticSize = Enum.AutomaticSize.Y
    l.TextWrapped = true
    l.TextTruncate = Enum.TextTruncate.None
    l.TextYAlignment = Enum.TextYAlignment.Top
    l.ZIndex = 7
    return row, l
end

function Section:Label(text, opts)
    opts = opts or {}
    local px = function(n) return self:_px(n) end
    local size = self:_type(opts.size or 13)
    local color = opts.color or P.dim

    if opts.wrap == true then
        local row = wrappedRow(self, text, size, color, opts.font or FONT)
        return row
    end

    local row = frame(self.body, UDim2.new(1, 0, 0, px(size + 8)), nil, P.card, 1)
    row.BackgroundTransparency = 1
    self:_add(row)
    local l = label(row, tostring(text), px(size), color, opts.font or FONT)
    l.ZIndex = 7
    return row
end

function Section:Paragraph(text, opts)
    opts = opts or {}
    opts.wrap = true
    return self:Label(text, { size = opts.size or 12, color = opts.color or P.mute, wrap = true })
end

function Section:Note(text, opts)
    opts = opts or {}
    local px = function(n) return self:_px(n) end
    local size = self:_type(opts.size or 11)

    local row = frame(self.body, UDim2.new(1, 0, 0, px(size + 7)), nil, P.card, 1)
    row.BackgroundTransparency = 1
    self:_add(row)
    local l = label(row, tostring(text), px(size), opts.color or P.mute, opts.font or FONT)
    l.ZIndex = 7
    return l
end

function Section:Headline(text, sub)
    local px = function(n) return self:_px(n) end
    local row = frame(self.body, UDim2.new(1, 0, 0, px(sub and 58 or 34)), nil, P.card, 1)
    row.BackgroundTransparency = 1
    self:_add(row)

    local t = label(row, tostring(text), px(self:_type(23)), P.text, FONT_B)
    t.Size = UDim2.new(1, 0, 0, px(sub and 32 or 34))
    t.ZIndex = 7

    if sub then
        local s = label(row, tostring(sub), px(12), P.dim)
        s.Position = UDim2.new(0, 0, 0, px(32))
        s.Size = UDim2.new(1, 0, 0, px(18))
        s.ZIndex = 7
    end
    return row
end

function Section:Divider()
    local row = frame(self.body, UDim2.new(1, 0, 0, 1), nil, P.line, 0.6)
    self:_add(row)
    return row
end

function Section:Button(text, cb, opts)
    opts = opts or {}
    local px = function(n) return self:_px(n) end
    local touch = self.tab and self.tab.win and self.tab.win.touch
    local height = px(touch and 46 or 40)

    local row = Instance.new("TextButton")
    row.Size = UDim2.new(1, 0, 0, height)
    row.BackgroundColor3 = opts.danger and P.dangerBg or P.cardHi
    row.BackgroundTransparency = 0.55
    row.BorderSizePixel = 0
    row.Text = ""
    row.AutoButtonColor = false
    row.ZIndex = 6
    row.Parent = self.body
    corner(row, px(RADIUS_ROW))
    local s = stroke(row, P.line, 0.86, 1)
    self:_add(row)

    local t = label(row, tostring(text), px(self:_type(14)), opts.color or P.text, FONT)
    t.Position = UDim2.new(0, px(14), 0, 0)
    t.Size = UDim2.new(1, -px(40), 1, 0)
    t.ZIndex = 7

    local chevron = label(row, ">", px(14), P.mute, FONT_B, Enum.TextXAlignment.Right)
    chevron.Size = UDim2.new(1, -px(14), 1, 0)
    chevron.ZIndex = 7

    -- hover is a pointer thing: on touch it would stick after a tap
    if not touch then
        row.MouseEnter:Connect(function()
            tween(row, 0.14, { BackgroundTransparency = 0.3 })
            tween(s, 0.14, { Transparency = 0.5, Color = opts.danger and P.bad or P.accent })
            tween(chevron, 0.14, { Position = UDim2.new(0, px(5), 0, 0) })
        end)
        row.MouseLeave:Connect(function()
            tween(row, 0.14, { BackgroundTransparency = 0.55 })
            tween(s, 0.14, { Transparency = 0.86, Color = P.line })
            tween(chevron, 0.14, { Position = UDim2.new(0, 0, 0, 0) })
        end)
    end

    -- press feedback: the row dips slightly and flashes its own colour, and both
    -- stay inside the row instead of a blob growing over the neighbouring cards
    row.ClipsDescendants = true
    local press = Instance.new("UIScale")
    press.Scale = 1
    press.Parent = row

    local function flash()
        local hit = frame(row, UDim2.new(1, 0, 1, 0), nil,
            opts.danger and P.bad or P.accent, 0.68)
        hit.ZIndex = 6
        corner(hit, px(RADIUS_ROW))
        tween(hit, 0.34, { BackgroundTransparency = 1 })
        task.delay(0.4, function()
            if hit then hit:Destroy() end
        end)
        press.Scale = 0.985
        tween(press, 0.28, { Scale = 1 }, Enum.EasingStyle.Back)
    end

    onClick(row, function()
        flash()
        self:_cb(cb)
    end)

    return row
end

function Section:Toggle(text, default, cb)
    local px = function(n) return self:_px(n) end
    local touch = self.tab and self.tab.win and self.tab.win.touch
    local row = frame(self.body, UDim2.new(1, 0, 0, px(touch and 48 or 42)), nil, P.cardHi, 0.55)
    row.ZIndex = 6
    corner(row, px(RADIUS_ROW))
    stroke(row, P.line, 0.86, 1)
    self:_add(row)

    local click = Instance.new("TextButton")
    click.Size = UDim2.new(1, 0, 1, 0)
    click.BackgroundTransparency = 1
    click.Text = ""
    click.ZIndex = 9
    click.Parent = row

    local t = label(row, tostring(text), px(self:_type(14)), P.text, FONT)
    t.Position = UDim2.new(0, px(14), 0, 0)
    t.Size = UDim2.new(1, -px(70), 1, 0)
    t.ZIndex = 7

    local toggleH = px(touch and 26 or 22)
    local toggleW = px(touch and 48 or 42)
    local trackFrame = frame(row, UDim2.fromOffset(toggleW, toggleH),
        UDim2.new(1, -toggleW - px(14), 0.5, -toggleH / 2), P.track, 0.1)
    trackFrame.ZIndex = 7
    corner(trackFrame, toggleH / 2)
    local trackStroke = stroke(trackFrame, P.line, 0.86, 1)

    local knobSize = px(touch and 20 or 16)
    local knob = frame(trackFrame, UDim2.fromOffset(knobSize, knobSize),
        UDim2.new(0, px(3), 0.5, -knobSize / 2), P.knob, 0)
    knob.ZIndex = 8
    corner(knob, knobSize / 2)

    local state = default and true or false

    local function paint(animate)
        local secs = animate and 0.2 or 0
        if state then
            tweenColor(trackFrame, secs, "BackgroundColor3", P.accent)
            tween(trackFrame, secs, { BackgroundTransparency = 0 })
            tween(trackStroke, secs, { Transparency = 0.4, Color = P.accent })
            tween(knob, secs, {
                Position = UDim2.new(1, -knobSize - px(3), 0.5, -knobSize / 2),
                BackgroundColor3 = P.knobOn,
            }, Enum.EasingStyle.Back)
            tweenColor(t, secs, "TextColor3", P.accent)
        else
            tweenColor(trackFrame, secs, "BackgroundColor3", P.track)
            tween(trackFrame, secs, { BackgroundTransparency = 0.1 })
            tween(trackStroke, secs, { Transparency = 0.86, Color = P.line })
            tween(knob, secs, {
                Position = UDim2.new(0, px(3), 0.5, -knobSize / 2),
                BackgroundColor3 = P.knob,
            }, Enum.EasingStyle.Back)
            tweenColor(t, secs, "TextColor3", P.text)
        end
    end

    paint(false)

    local self_ = self
    local handle = { Text = t, Row = row }

    function handle:Get() return state end
    function handle:Set(v, silent)
        state = v and true or false
        paint(true)
        if not silent then self_:_cb(cb, state) end
    end

    onClick(click, function() handle:Set(not state) end)

    task.defer(function()
        self:_cb(cb, state)
    end)

    return handle
end

function Section:Slider(text, min, max, default, cb)
    local px = function(n) return self:_px(n) end
    min = tonumber(min) or 0
    max = tonumber(max) or 100
    if max <= min then max = min + 1 end
    local value = clamp(tonumber(default) or min, min, max)
    local step = (max - min) / 100

    local row = frame(self.body, UDim2.new(1, 0, 0, px(58)), nil, P.cardHi, 0.55)
    row.ZIndex = 6
    corner(row, px(RADIUS_ROW))
    stroke(row, P.line, 0.86, 1)
    self:_add(row)

    local head = frame(row, UDim2.new(1, -px(28), 0, px(22)), UDim2.new(0, px(14), 0, px(7)), P.card, 1)
    head.BackgroundTransparency = 1
    head.ZIndex = 7

    local t = label(head, tostring(text), px(self:_type(14)), P.text, FONT)
    t.Size = UDim2.new(1, -px(70), 1, 0)
    t.ZIndex = 8

    local val = label(head, "", px(13), P.accent, FONT_B, Enum.TextXAlignment.Right)
    val.ZIndex = 8

    local trackH = px(8)
    local trackFrame = frame(row, UDim2.new(1, -px(28), 0, trackH),
        UDim2.new(0, px(14), 1, -px(20)), P.track, 0.1)
    trackFrame.ZIndex = 7
    corner(trackFrame, trackH / 2)

    local fill = frame(trackFrame, UDim2.new(0, 0, 1, 0), nil, P.accent, 0)
    fill.ZIndex = 8
    corner(fill, trackH / 2)

    local touch = self.tab and self.tab.win and self.tab.win.touch
    local knobSize = px(touch and 20 or 16)
    local knob = frame(trackFrame, UDim2.fromOffset(knobSize, knobSize), UDim2.new(0, 0, 0.5, -knobSize / 2),
        P.knobOn, 0)
    knob.ZIndex = 9
    corner(knob, knobSize / 2)
    stroke(knob, P.accent, 0.35, 1)

    local hit = Instance.new("TextButton")
    hit.Size = UDim2.new(1, 0, 0, px(touch and 46 or 30))
    hit.Position = UDim2.new(0, 0, 1, -px(touch and 47 or 34))
    hit.BackgroundTransparency = 1
    hit.Text = ""
    hit.ZIndex = 10
    hit.Parent = row

    local decimals = (max - min) <= 10 and 2 or 0
    local function fmt(v)
        if decimals == 0 then return tostring(math.floor(v + 0.5)) end
        return string.format("%." .. decimals .. "f", v)
    end

    local function paint()
        local alpha = (value - min) / (max - min)
        fill.Size = UDim2.new(alpha, 0, 1, 0)
        knob.Position = UDim2.new(alpha, -knobSize / 2, 0.5, -knobSize / 2)
        val.Text = fmt(value)
    end
    paint()

    local dragging = false
    local function fromX(x)
        local abs = trackFrame.AbsolutePosition.X
        local width = math.max(trackFrame.AbsoluteSize.X, 1)
        local alpha = clamp((x - abs) / width, 0, 1)
        local raw = min + alpha * (max - min)
        value = clamp(math.floor(raw / step + 0.5) * step, min, max)
        paint()
    end

    hit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            fromX(input.Position.X)
        end
    end)

    local win = self.tab and self.tab.win
    if win then
        win:_track(UserInputService.InputChanged:Connect(function(input)
            if not dragging then return end
            if input.UserInputType == Enum.UserInputType.MouseMovement
                or input.UserInputType == Enum.UserInputType.Touch then
                fromX(input.Position.X)
            end
        end))

        win:_track(UserInputService.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                if dragging then
                    dragging = false
                    self:_cb(cb, value)
                end
            end
        end))
    end

    local self_ = self
    local handle = { Row = row }
    function handle:Get() return value end
    function handle:Set(v)
        value = clamp(tonumber(v) or value, min, max)
        paint()
        self_:_cb(cb, value)
    end
    return handle
end

function Section:Textbox(text, default, placeholder, cb)
    local px = function(n) return self:_px(n) end
    local touch = self.tab and self.tab.win and self.tab.win.touch

    local row = frame(self.body, UDim2.new(1, 0, 0, px(touch and 50 or 44)), nil, P.cardHi, 0.55)
    row.ZIndex = 6
    corner(row, px(RADIUS_ROW))
    local rs = stroke(row, P.line, 0.86, 1)
    self:_add(row)

    local t = label(row, tostring(text), px(self:_type(13)), P.dim)
    t.Position = UDim2.new(0, px(14), 0, 0)
    t.Size = UDim2.new(0.42, 0, 1, 0)
    t.ZIndex = 7

    local field = Instance.new("TextBox")
    field.Size = UDim2.new(0.55, -px(14), 1, -px(12))
    field.Position = UDim2.new(0.45, 0, 0, px(6))
    field.BackgroundTransparency = 1
    field.BorderSizePixel = 0
    field.Font = FONT
    field.TextSize = px(14)
    field.Text = tostring(default or "")
    field.PlaceholderText = tostring(placeholder or "")
    field.PlaceholderColor3 = P.mute
    field.TextColor3 = P.text
    field.TextXAlignment = Enum.TextXAlignment.Left
    field.ClearTextOnFocus = false
    field.ZIndex = 7
    field.Parent = row

    field.Focused:Connect(function()
        tween(rs, 0.14, { Transparency = 0.45, Color = P.accent })
    end)
    field.FocusLost:Connect(function()
        tween(rs, 0.14, { Transparency = 0.86, Color = P.line })
        self:_cb(cb, field.Text)
    end)

    return field
end

function Section:Dropdown(text, options, default, cb, multi)
    local px = function(n) return self:_px(n) end
    local touch = self.tab and self.tab.win and self.tab.win.touch
    options = options or {}

    local selected = {}
    if multi then
        for _, v in ipairs(type(default) == "table" and default or {}) do
            selected[tostring(v)] = true
        end
    elseif default ~= nil then
        selected[tostring(default)] = true
    end

    local row = frame(self.body, UDim2.new(1, 0, 0, px(touch and 48 or 42)), nil, P.cardHi, 0.55)
    row.ZIndex = 6
    corner(row, px(RADIUS_ROW))
    local rs = stroke(row, P.line, 0.86, 1)
    self:_add(row)

    local t = label(row, tostring(text), px(self:_type(14)), P.text, FONT)
    t.Position = UDim2.new(0, px(14), 0, 0)
    t.Size = UDim2.new(1, -px(80), 1, 0)
    t.ZIndex = 8

    local valueLabel = label(row, "", px(13), P.accent, FONT_B, Enum.TextXAlignment.Right)
    valueLabel.Size = UDim2.new(1, -px(30), 1, 0)
    valueLabel.ZIndex = 8

    local chevron = label(row, "v", px(12), P.mute, FONT_B, Enum.TextXAlignment.Right)
    chevron.Size = UDim2.new(1, -px(12), 1, 0)
    chevron.ZIndex = 8

    local function chosen()
        local out = {}
        for _, opt in ipairs(options) do
            if selected[tostring(opt)] then out[#out + 1] = opt end
        end
        return out
    end

    local popup

    local function refreshLabel()
        local picked = chosen()
        if multi then
            if #picked == 0 then valueLabel.Text = "none"
            elseif #picked == #options then valueLabel.Text = "all"
            else valueLabel.Text = #picked .. " selected" end
        else
            valueLabel.Text = tostring(picked[1] or "none")
        end
    end
    refreshLabel()

    local function close()
        if not popup then return end
        local p = popup
        popup = nil
        tween(p, 0.12, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
        task.delay(0.12, function()
            if p then p:Destroy() end
        end)
    end

    local function open()
        if popup then close() return end

        local win = self.tab and self.tab.win
        local overlay = win and win.overlay or row:FindFirstAncestorWhichIsA("ScreenGui")
        local origin = (win and win.root and win.root.AbsolutePosition) or Vector2.new(0, 0)
        local scale = (win and win.scale) or 1

        local abs = row.AbsolutePosition
        local size = row.AbsoluteSize
        local itemH = px(touch and 48 or 30)
        local height = math.min(#options * itemH + px(10), px(touch and 300 or 240))

        -- flip above the row when the list would run off the bottom of the screen
        local rootH = (win and win.root and win.root.AbsoluteSize.Y) or 720
        local rootW = (win and win.root and win.root.AbsoluteSize.X) or 1280
        local pw = math.max(size.X / scale, px(190))
        local rowY = (abs.Y - origin.Y) / scale
        local px0 = (abs.X - origin.X) / scale
        local py = rowY + size.Y / scale + px(4)
        if py + height > rootH / scale - px(8) then
            py = math.max(px(8), rowY - height - px(4))
        end
        if px0 + pw > rootW / scale - px(8) then
            px0 = math.max(px(8), rootW / scale - pw - px(8))
        end

        popup = frame(overlay, UDim2.new(0, pw, 0, height),
            UDim2.new(0, px0, 0, py), P.panel2, 0.02)
        popup.Name = "NoctisPopup"
        popup.ZIndex = 45
        corner(popup, px(RADIUS_CARD))
        stroke(popup, P.hairline, 0.8, 1)

        local list = Instance.new("ScrollingFrame")
        list.Size = UDim2.new(1, -px(8), 1, -px(8))
        list.Position = UDim2.new(0, px(4), 0, px(4))
        list.BackgroundTransparency = 1
        list.BorderSizePixel = 0
        list.ScrollBarThickness = px(3)
        list.ScrollBarImageColor3 = P.accent
        list.CanvasSize = UDim2.new(0, 0, 0, 0)
        list.AutomaticCanvasSize = Enum.AutomaticSize.Y
        list.ZIndex = 46
        list.Parent = popup
        listLayout(list, px(2), Enum.HorizontalAlignment.Left)

        for i, opt in ipairs(options) do
            local name = tostring(opt)
            local item = Instance.new("TextButton")
            item.Size = UDim2.new(1, 0, 0, itemH - px(2))
            item.BackgroundColor3 = P.card
            item.BackgroundTransparency = selected[name] and 0.15 or 0.65
            item.BorderSizePixel = 0
            item.Text = (multi and (selected[name] and "  [x] " or "  [ ] ") or "   ") .. name
            item.Font = FONT
            item.TextSize = px(touch and 14 or 13)
            item.TextXAlignment = Enum.TextXAlignment.Left
            item.TextColor3 = selected[name] and P.accent or P.text
            item.AutoButtonColor = false
            item.ZIndex = 47
            item.LayoutOrder = i
            item.Parent = list
            corner(item, px(7))

            if not touch then
                item.MouseEnter:Connect(function()
                    tween(item, 0.12, { BackgroundTransparency = 0.35 })
                end)
                item.MouseLeave:Connect(function()
                    tween(item, 0.12, { BackgroundTransparency = selected[name] and 0.15 or 0.65 })
                end)
            end

            onClick(item, function()
                if multi then
                    selected[name] = (not selected[name]) or nil
                    item.BackgroundTransparency = selected[name] and 0.15 or 0.65
                    item.TextColor3 = selected[name] and P.accent or P.text
                    item.Text = (selected[name] and "  [x] " or "  [ ] ") .. name
                else
                    selected = { [name] = true }
                    close()
                end
                refreshLabel()
                self:_cb(cb, multi and chosen() or name)
            end)
        end
    end

    local click = Instance.new("TextButton")
    click.Size = UDim2.new(1, 0, 1, 0)
    click.BackgroundTransparency = 1
    click.Text = ""
    click.ZIndex = 10
    click.Parent = row

    if not touch then
        click.MouseEnter:Connect(function()
            tween(rs, 0.14, { Transparency = 0.55, Color = P.accent })
            tween(row, 0.14, { BackgroundTransparency = 0.3 })
        end)
        click.MouseLeave:Connect(function()
            tween(rs, 0.14, { Transparency = 0.86, Color = P.line })
            tween(row, 0.14, { BackgroundTransparency = 0.55 })
        end)
    end
    onClick(click, open)

    if self.tab and self.tab.win then
        self.tab.win:_track(row:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
            if popup then close() end
        end))
    end

    local handle = { Row = row }
    function handle:Get() return multi and chosen() or chosen()[1] end
    function handle:Close() close() end
    function handle:Set(value)
        if multi and type(value) == "table" then
            selected = {}
            for _, v in ipairs(value) do selected[tostring(v)] = true end
        else
            selected = { [tostring(value)] = true }
        end
        refreshLabel()
    end
    return handle
end

function Section:ColorPicker(text, default, cb)
    local px = function(n) return self:_px(n) end
    local touch = self.tab and self.tab.win and self.tab.win.touch
    local self_ = self
    local color = default or P.accent

    local row = frame(self.body, UDim2.new(1, 0, 0, px(touch and 48 or 42)), nil, P.cardHi, 0.55)
    row.ZIndex = 6
    corner(row, px(RADIUS_ROW))
    local rs = stroke(row, P.line, 0.86, 1)
    self:_add(row)

    local t = label(row, tostring(text), px(self:_type(14)), P.text, FONT)
    t.Position = UDim2.new(0, px(14), 0, 0)
    t.Size = UDim2.new(1, -px(132), 1, 0)
    t.ZIndex = 8

    local hexLabel = label(row, "", px(12), P.dim, MONO, Enum.TextXAlignment.Right)
    hexLabel.Size = UDim2.new(1, -px(90), 1, 0)
    hexLabel.ZIndex = 8

    local swatchSize = px(touch and 30 or 26)
    local swatch = frame(row, UDim2.fromOffset(swatchSize, swatchSize),
        UDim2.new(1, -swatchSize - px(12), 0.5, -swatchSize / 2), color, 0)
    swatch.ZIndex = 9
    corner(swatch, px(8))
    stroke(swatch, P.hairline, 0.75, 1)

    local function hexOf(c)
        return string.format("#%02X%02X%02X",
            math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
    end

    local function paintRow()
        swatch.BackgroundColor3 = color
        hexLabel.Text = hexOf(color)
    end
    paintRow()

    local popup
    local paintPopup

    local function close()
        if not popup then return end
        local p = popup
        popup = nil
        tween(p, 0.12, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
        task.delay(0.12, function()
            if p then p:Destroy() end
        end)
    end

    local function commit(c, silent)
        color = c
        paintRow()
        if popup and paintPopup then paintPopup() end
        if not silent then self_:_cb(cb, color) end
    end

    local function open()
        if popup then close() return end

        local win = self.tab and self.tab.win
        local overlay = win and win.overlay or row:FindFirstAncestorWhichIsA("ScreenGui")
        local origin = (win and win.root and win.root.AbsolutePosition) or Vector2.new(0, 0)
        local scale = (win and win.scale) or 1

        local abs, size = row.AbsolutePosition, row.AbsoluteSize
        local w, h = px(250), px(248)
        local x = (abs.X - origin.X) / scale
        local y = (abs.Y - origin.Y) / scale + size.Y / scale + px(4)

        local rootW = (win and win.root and win.root.AbsoluteSize.X) or 1280
        local rootH = (win and win.root and win.root.AbsoluteSize.Y) or 720
        if y + h > rootH / scale - px(10) then
            y = math.max(px(10), (abs.Y - origin.Y) / scale - h - px(4))
        end
        if x + w > rootW / scale - px(10) then
            x = math.max(px(8), rootW / scale - w - px(10))
        end
        if x < px(8) then x = px(8) end

        popup = frame(overlay, UDim2.new(0, w, 0, h), UDim2.new(0, x, 0, y), P.panel2, 0.02)
        popup.Name = "NoctisPopup"
        popup.ZIndex = 45
        corner(popup, px(RADIUS_CARD))
        stroke(popup, P.hairline, 0.8, 1)

        local sq = frame(popup, UDim2.new(1, -px(28), 0, px(116)), UDim2.new(0, px(14), 0, px(14)),
            Color3.fromHSV(select(1, color:ToHSV()), 1, 1), 0)
        sq.ZIndex = 46
        sq.ClipsDescendants = true
        corner(sq, px(9))

        local white = frame(sq, UDim2.new(1, 0, 1, 0), nil, Color3.new(1, 1, 1), 0)
        white.ZIndex = 47
        gradient(white, ColorSequence.new(Color3.new(1, 1, 1), Color3.new(1, 1, 1)), 0,
            NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }))

        local black = frame(sq, UDim2.new(1, 0, 1, 0), nil, Color3.new(0, 0, 0), 0)
        black.ZIndex = 48
        gradient(black, ColorSequence.new(Color3.new(0, 0, 0), Color3.new(0, 0, 0)), 90,
            NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }))

        local markerSize = px(14)
        local marker = Instance.new("Frame")
        marker.Size = UDim2.fromOffset(markerSize, markerSize)
        marker.BackgroundTransparency = 1
        marker.ZIndex = 50
        marker.Parent = sq
        local ring = Instance.new("UIStroke")
        ring.Color = Color3.new(1, 1, 1)
        ring.Thickness = px(2)
        ring.Transparency = 0.05
        ring.Parent = marker
        corner(marker, markerSize / 2)

        local stripH = px(touch and 18 or 14)
        local strip = frame(popup, UDim2.new(1, -px(28), 0, stripH),
            UDim2.new(0, px(14), 0, px(14 + 116 + 10)), Color3.new(1, 1, 1), 0)
        strip.ZIndex = 46
        strip.ClipsDescendants = true
        corner(strip, stripH / 2)
        gradient(strip, ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromHSV(0, 1, 1)),
            ColorSequenceKeypoint.new(1 / 6, Color3.fromHSV(1 / 6, 1, 1)),
            ColorSequenceKeypoint.new(2 / 6, Color3.fromHSV(2 / 6, 1, 1)),
            ColorSequenceKeypoint.new(3 / 6, Color3.fromHSV(3 / 6, 1, 1)),
            ColorSequenceKeypoint.new(4 / 6, Color3.fromHSV(4 / 6, 1, 1)),
            ColorSequenceKeypoint.new(5 / 6, Color3.fromHSV(5 / 6, 1, 1)),
            ColorSequenceKeypoint.new(1, Color3.fromHSV(1, 1, 1)),
        }), 0)

        local stripMarker = frame(strip, UDim2.new(0, px(4), 1, px(4)), nil, Color3.new(1, 1, 1), 0)
        stripMarker.ZIndex = 47
        corner(stripMarker, px(2))

        local sqHit = Instance.new("TextButton")
        sqHit.Size = UDim2.new(1, 0, 1, 0)
        sqHit.BackgroundTransparency = 1
        sqHit.Text = ""
        sqHit.ZIndex = 51
        sqHit.Parent = sq

        local stripHit = Instance.new("TextButton")
        stripHit.Size = UDim2.new(1, 0, 1, 0)
        stripHit.BackgroundTransparency = 1
        stripHit.Text = ""
        stripHit.ZIndex = 47
        stripHit.Parent = strip

        local boxY = px(14 + 116 + 10 + (touch and 18 or 14) + 12)
        local box = Instance.new("TextBox")
        box.Size = UDim2.new(0, px(96), 0, px(28))
        box.Position = UDim2.new(0, px(14), 0, boxY)
        box.BackgroundColor3 = P.card
        box.BackgroundTransparency = 0.2
        box.BorderSizePixel = 0
        box.Font = MONO
        box.TextSize = px(12)
        box.TextColor3 = P.text
        box.PlaceholderText = "#40A0FF"
        box.PlaceholderColor3 = P.mute
        box.Text = hexOf(color)
        box.ClearTextOnFocus = false
        box.ZIndex = 47
        box.Parent = popup
        corner(box, px(8))
        stroke(box, P.line, 0.86, 1)

        local previewSize = px(28)
        local preview = frame(popup, UDim2.fromOffset(previewSize, previewSize),
            UDim2.new(0, px(120), 0, boxY), color, 0)
        preview.ZIndex = 47
        corner(preview, px(8))
        stroke(preview, P.hairline, 0.75, 1)

        local hint = label(popup, "drag or type hex", px(11), P.mute, FONT, Enum.TextXAlignment.Right)
        hint.Size = UDim2.new(0, px(90), 0, px(28))
        hint.Position = UDim2.new(1, -px(104), 0, boxY)
        hint.ZIndex = 47

        paintPopup = function()
            local hh, ss, vv = color:ToHSV()
            sq.BackgroundColor3 = Color3.fromHSV(hh, 1, 1)
            marker.Position = UDim2.new(ss, -markerSize / 2, 1 - vv, -markerSize / 2)
            stripMarker.Position = UDim2.new(hh, -px(2), 0, 0)
            box.Text = hexOf(color)
            preview.BackgroundColor3 = color
        end
        paintPopup()

        local function fromSquare(mx, my)
            local absSq = sq.AbsolutePosition
            local wpx = math.max(sq.AbsoluteSize.X, 1)
            local hpx = math.max(sq.AbsoluteSize.Y, 1)
            local ns = clamp((mx - absSq.X) / wpx, 0, 1)
            local nv = 1 - clamp((my - absSq.Y) / hpx, 0, 1)
            local hh = select(1, color:ToHSV())
            commit(Color3.fromHSV(hh, ns, nv))
        end

        local function fromStrip(mx)
            local absStrip = strip.AbsolutePosition
            local wpx = math.max(strip.AbsoluteSize.X, 1)
            local hh = clamp((mx - absStrip.X) / wpx, 0, 1)
            local _, ss, vv = color:ToHSV()
            commit(Color3.fromHSV(hh, ss, vv))
        end

        local dragging
        local win_ = win

        sqHit.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                dragging = "sv"
                fromSquare(input.Position.X, input.Position.Y)
            end
        end)

        stripHit.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                dragging = "hue"
                fromStrip(input.Position.X)
            end
        end)

        local function track(conn)
            if win_ and type(win_._track) == "function" then
                win_:_track(conn)
            end
        end

        track(UserInputService.InputChanged:Connect(function(input)
            if not dragging or not popup then return end
            if input.UserInputType == Enum.UserInputType.MouseMovement
                or input.UserInputType == Enum.UserInputType.Touch then
                if dragging == "sv" then
                    fromSquare(input.Position.X, input.Position.Y)
                else
                    fromStrip(input.Position.X)
                end
            end
        end))

        track(UserInputService.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                dragging = nil
            end
        end))

        box.FocusLost:Connect(function()
            local value = tostring(box.Text or "")
            local r, g, b = value:match("^#?(%x%x)(%x%x)(%x%x)$")
            if r then
                commit(Color3.fromRGB(tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)))
            else
                box.Text = hexOf(color)
            end
        end)
    end

    local click = Instance.new("TextButton")
    click.Size = UDim2.new(1, 0, 1, 0)
    click.BackgroundTransparency = 1
    click.Text = ""
    click.ZIndex = 10
    click.Parent = row

    if not touch then
        click.MouseEnter:Connect(function()
            tween(rs, 0.14, { Transparency = 0.55, Color = P.accent })
            tween(row, 0.14, { BackgroundTransparency = 0.3 })
        end)
        click.MouseLeave:Connect(function()
            tween(rs, 0.14, { Transparency = 0.86, Color = P.line })
            tween(row, 0.14, { BackgroundTransparency = 0.55 })
        end)
    end
    onClick(click, open)

    if self.tab and self.tab.win then
        self.tab.win:_track(row:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
            if popup then close() end
        end))
    end

    local handle = { Row = row, Swatch = swatch }
    function handle:Get() return color end
    function handle:Set(c, silent) commit(c, silent) end
    function handle:Close() close() end
    function handle:Hex() return hexOf(color) end
    return handle
end

function Section:Keybind(text, default, cb)
    local px = function(n) return self:_px(n) end
    local touch = self.tab and self.tab.win and self.tab.win.touch
    local current = default

    local row = frame(self.body, UDim2.new(1, 0, 0, px(touch and 48 or 42)), nil, P.cardHi, 0.55)
    row.ZIndex = 6
    corner(row, px(RADIUS_ROW))
    stroke(row, P.line, 0.86, 1)
    self:_add(row)

    local t = label(row, tostring(text), px(self:_type(14)), P.text, FONT)
    t.Position = UDim2.new(0, px(14), 0, 0)
    t.Size = UDim2.new(1, -px(120), 1, 0)
    t.ZIndex = 7

    local pillW = px(96)
    local pill = frame(row, UDim2.fromOffset(pillW, px(26)),
        UDim2.new(1, -pillW - px(14), 0.5, -px(13)), P.card, 0.3)
    pill.ZIndex = 8
    corner(pill, px(8))
    stroke(pill, P.line, 0.86, 1)

    local pillLabel = label(pill, current and current.Name or "none", px(12), P.accent, MONO,
        Enum.TextXAlignment.Center)
    pillLabel.ZIndex = 9

    local listening = false
    local click = Instance.new("TextButton")
    click.Size = UDim2.new(1, 0, 1, 0)
    click.BackgroundTransparency = 1
    click.Text = ""
    click.ZIndex = 10
    click.Parent = row

    onClick(click, function()
        if touch then return end
        listening = true
        pillLabel.Text = "press a key"
    end)

    if self.tab and self.tab.win then
        self.tab.win:_track(UserInputService.InputBegan:Connect(function(input, typing)
            if not listening or typing then return end
            if input.UserInputType == Enum.UserInputType.Keyboard then
                listening = false
                current = input.KeyCode
                pillLabel.Text = current.Name
                self:_cb(cb, current)
            end
        end))
    end

    return { Row = row, Get = function() return current end }
end

----------------------------------------------------------------
-- chrome helpers used by app.lua
----------------------------------------------------------------

-- built on demand so the touch layout stays full height until it is needed
function UI:_ensureTouchBar()
    if self.footer then return self.footer end
    if not self.touch or not self.frame then return nil end
    local px = function(n) return self:px(n) end
    local gap = self.contentGap or px(PANEL_GAP)
    local barH = self.touchBarH or px(60)

    local bar = frame(self.frame, UDim2.new(1, -gap * 2, 0, barH),
        UDim2.new(0, gap, 1, -barH - gap), P.panel2, 0.55)
    bar.ZIndex = 4
    corner(bar, px(RADIUS_PANEL))
    stroke(bar, P.hairline, 0.88, 1)

    local barPad = padding(bar, px(8), px(7))
    barPad.Parent = bar
    local barLayout = Instance.new("UIListLayout")
    barLayout.FillDirection = Enum.FillDirection.Horizontal
    barLayout.Padding = UDim.new(0, px(8))
    barLayout.SortOrder = Enum.SortOrder.LayoutOrder
    barLayout.VerticalAlignment = Enum.VerticalAlignment.Center
    barLayout.Parent = bar

    self.footer = bar
    self.footerHorizontal = true
    self.footerButtons = {}

    if self.content and self.contentTop then
        self.content.Size = UDim2.new(1, -gap * 2, 1, -(self.contentTop + barH + gap * 2))
    end
    return bar
end

function UI:FooterButton(text, cb, danger)
    local px = function(n) return self:px(n) end

    -- desktop: a vertical stack in the sidebar footer
    -- touch: a horizontal action bar across the bottom of the window
    local parent = self.footer
    if not parent and self.touch then parent = self:_ensureTouchBar() end
    parent = parent or self.side or self.frame
    local horizontal = self.footerHorizontal == true

    local b = Instance.new("TextButton")
    b.BackgroundColor3 = danger and P.dangerBg or P.cardHi
    b.BackgroundTransparency = 0.55
    b.BorderSizePixel = 0
    b.Text = tostring(text)
    b.Font = FONT_B
    b.TextSize = px(12)
    b.TextColor3 = danger and P.bad or P.text
    b.TextTruncate = Enum.TextTruncate.AtEnd
    b.AutoButtonColor = false
    b.ZIndex = 6
    b.Parent = parent
    corner(b, px(RADIUS_ROW))
    stroke(b, danger and P.bad or P.line, 0.86, 1)

    if not self.touch then
        b.MouseEnter:Connect(function()
            tween(b, 0.14, { BackgroundTransparency = 0.3 })
        end)
        b.MouseLeave:Connect(function()
            tween(b, 0.14, { BackgroundTransparency = 0.55 })
        end)
    end
    onClick(b, function() self:_cb(cb) end)

    if horizontal then
        self.footerButtons = self.footerButtons or {}
        table.insert(self.footerButtons, b)
        local gap = px(8)
        local n = #self.footerButtons
        for i, btn in ipairs(self.footerButtons) do
            btn.LayoutOrder = i
            btn.AnchorPoint = Vector2.new(0, 0)
            btn.Position = UDim2.new(0, 0, 0, 0)
            btn.Size = UDim2.new(1 / n, -(gap * (n - 1)) / n, 1, 0)
        end
    else
        -- bottom of the sidebar footer, so the version stamp above it stays clear
        b.AnchorPoint = Vector2.new(0, 1)
        b.Position = UDim2.new(0, 0, 1, 0)
        b.Size = UDim2.new(1, 0, 0, px(38))
    end

    return b
end

function UI:Destroy()
    if self.unloaded then return end
    self.unloaded = true

    for _, conn in ipairs(self.conns) do
        pcall(function() conn:Disconnect() end)
    end
    self.conns = {}

    if self.gui then
        pcall(function() self.gui:Destroy() end)
    end
    self.gui = nil
end

return UI
