--[[
    NoctisHub :: ui.lua  (v2 — "daylight" build)

    A UI library written entirely in Lua. No asset ids, no imported models.

    What changed in v2
      * lighter palette: the panels are now a readable steel-blue instead of
        near-black, with a bigger type scale so text stays crisp at 1080p
      * one virtual screen: the gui lives inside a root frame with a UIScale, so
        every size is authored at a 900px design height and then scaled to the
        user's resolution (and to the ui-scale setting)
      * more motion: sections fade in, tabs slide, buttons press, toggles spring,
        toasts slide with a timer bar, a light sheen sweeps the window, the
        background gradient drifts

    API (unchanged from v1, so app.lua/elements.lua keep working):
        local UI  = loadstring(fetch("ui.lua"))()
        local win = UI.new({ title = "NoctisHub", version = "1.1.0" })
        local tab = win:Tab("Home")
        local sec = tab:Section("Overview")
        sec:Label("hi")
        local h = sec:Toggle("flag", false, function(v) end)   -- h:Set(v) / h:Get()
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local CoreGui = game:GetService("CoreGui")

local LP = Players.LocalPlayer

----------------------------------------------------------------
-- palette: steel blue, not navy black
----------------------------------------------------------------

-- Two themes. "Frost" is the light daylight build (default): near-white ice
-- panels, ink text, one strong blue for accents. "Steel" is the darker variant
-- for people who play at night. Every colour the widgets use lives here.
local THEMES = {
    Frost = {
        base = Color3.fromRGB(221, 232, 245),
        panel = Color3.fromRGB(240, 246, 253),
        panel2 = Color3.fromRGB(249, 252, 255),
        card = Color3.fromRGB(255, 255, 255),
        cardHi = Color3.fromRGB(229, 240, 252),
        track = Color3.fromRGB(202, 218, 237),
        line = Color3.fromRGB(196, 213, 234),
        hairline = Color3.fromRGB(163, 191, 222),
        accent = Color3.fromRGB(22, 106, 196),
        accent2 = Color3.fromRGB(66, 156, 238),
        accentDeep = Color3.fromRGB(180, 212, 243),
        text = Color3.fromRGB(22, 34, 52),
        dim = Color3.fromRGB(64, 86, 112),
        mute = Color3.fromRGB(112, 134, 160),
        ok = Color3.fromRGB(12, 138, 102),
        bad = Color3.fromRGB(204, 52, 70),
        warn = Color3.fromRGB(168, 114, 6),

        winGradMid = Color3.fromRGB(226, 238, 250),
        topGradA = Color3.fromRGB(243, 249, 255),
        topGradB = Color3.fromRGB(224, 237, 250),
        titleGradB = Color3.fromRGB(26, 98, 178),
        headlineA = Color3.fromRGB(8, 66, 140),
        innerHighlight = Color3.fromRGB(255, 255, 255),
        sheenA = Color3.fromRGB(184, 212, 243),
        sheenB = Color3.fromRGB(255, 255, 255),
        pillGradA = Color3.fromRGB(212, 231, 251),
        knob = Color3.fromRGB(122, 148, 178),
        knobOn = Color3.fromRGB(255, 255, 255),
        dangerBg = Color3.fromRGB(255, 235, 237),
        onAccent = Color3.fromRGB(255, 255, 255),
    },
    Steel = {
        base = Color3.fromRGB(24, 38, 58),
        panel = Color3.fromRGB(33, 51, 74),
        panel2 = Color3.fromRGB(40, 60, 86),
        card = Color3.fromRGB(46, 69, 99),
        cardHi = Color3.fromRGB(57, 84, 118),
        track = Color3.fromRGB(63, 91, 124),
        line = Color3.fromRGB(88, 122, 160),
        hairline = Color3.fromRGB(124, 164, 202),
        accent = Color3.fromRGB(104, 208, 255),
        accent2 = Color3.fromRGB(138, 176, 255),
        accentDeep = Color3.fromRGB(32, 96, 160),
        text = Color3.fromRGB(246, 250, 255),
        dim = Color3.fromRGB(194, 212, 232),
        mute = Color3.fromRGB(156, 180, 204),
        ok = Color3.fromRGB(96, 234, 188),
        bad = Color3.fromRGB(255, 132, 142),
        warn = Color3.fromRGB(255, 208, 122),

        winGradMid = Color3.fromRGB(36, 55, 80),
        topGradA = Color3.fromRGB(50, 92, 138),
        topGradB = Color3.fromRGB(42, 68, 100),
        titleGradB = Color3.fromRGB(178, 226, 255),
        headlineA = Color3.fromRGB(210, 240, 255),
        innerHighlight = Color3.fromRGB(255, 255, 255),
        sheenA = Color3.fromRGB(190, 230, 255),
        sheenB = Color3.fromRGB(255, 255, 255),
        pillGradA = Color3.fromRGB(52, 100, 150),
        knob = Color3.fromRGB(214, 226, 240),
        knobOn = Color3.fromRGB(255, 255, 255),
        dangerBg = Color3.fromRGB(70, 48, 60),
        onAccent = Color3.fromRGB(255, 255, 255),
    },
}

local THEME_ORDER = { "Frost", "Steel" }

-- P is a stable table on purpose: app.lua reads UI.palette, so we mutate in
-- place instead of rebinding when the theme changes.
local P = {}
local function setTheme(name)
    local source = THEMES[name] or THEMES.Frost
    for key in pairs(P) do P[key] = nil end
    for key, value in pairs(source) do P[key] = value end
    P.name = THEMES[name] and name or "Frost"
    return P.name
end
setTheme("Frost")

local FONT = Enum.Font.GothamMedium
local FONT_B = Enum.Font.GothamBold
local MONO = Enum.Font.Code

local UI = {}
UI.palette = P
UI.version = "2"
UI.themeOrder = THEME_ORDER

function UI.setTheme(name)
    return setTheme(name)
end

function UI.themeNames()
    return THEME_ORDER
end

----------------------------------------------------------------
-- tuning
----------------------------------------------------------------

local DESIGN_HEIGHT = 900        -- every size below is authored against this
local MIN_SCALE, MAX_SCALE = 0.8, 1.5
local READABLE_SCALE = 1.0       -- never scale type below its authored size
local WIN_W, WIN_H = 760, 540
local SIDEBAR = 172
local TOPBAR = 52

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function viewport()
    local cam = workspace.CurrentCamera
    local size = cam and cam.ViewportSize
    if not size or size.Y <= 0 then
        return Vector2.new(1280, 720)
    end
    return size
end

-- 1080p -> 1.2, 900p -> 1.0, 720p -> ~0.92 (the window still fits with room to
-- spare rather than shrinking the type to nothing)
local function autoScale()
    local h = viewport().Y
    local s = h / DESIGN_HEIGHT
    if s < READABLE_SCALE then
        s = math.max(0.8, h / 780)
    end
    return clamp(s, MIN_SCALE, MAX_SCALE)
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

local function padding(obj, px, py)
    local p = Instance.new("UIPadding")
    local v = UDim.new(0, px or 0)
    local y = UDim.new(0, py or px or 0)
    p.PaddingLeft = v
    p.PaddingRight = v
    p.PaddingTop = y
    p.PaddingBottom = y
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

-- fade a whole subtree in without disturbing layout
local function fadeIn(root, delay)
    local targets = {}
    for _, d in ipairs(root:GetDescendants()) do
        if d:IsA("TextLabel") or d:IsA("TextButton") or d:IsA("TextBox") then
            if d.TextTransparency < 1 then
                targets[#targets + 1] = { obj = d, prop = "TextTransparency", value = d.TextTransparency }
                d.TextTransparency = 1
            end
        elseif d:IsA("GuiObject") then
            if d.BackgroundTransparency < 1 then
                targets[#targets + 1] = { obj = d, prop = "BackgroundTransparency", value = d.BackgroundTransparency }
                d.BackgroundTransparency = 1
            end
        elseif d:IsA("UIStroke") then
            targets[#targets + 1] = { obj = d, prop = "Transparency", value = d.Transparency }
            d.Transparency = 1
        elseif d:IsA("UIGradient") then
            targets[#targets + 1] = { obj = d, prop = "Transparency", value = d.Transparency }
        end
    end

    if delay and delay > 0 then
        task.delay(delay, function()
            for _, t in ipairs(targets) do
                tween(t.obj, 0.3, { [t.prop] = t.value })
            end
        end)
    else
        for _, t in ipairs(targets) do
            tween(t.obj, 0.28, { [t.prop] = t.value })
        end
    end
end

----------------------------------------------------------------
-- module state
----------------------------------------------------------------

local live = {}

local function trackConn(conn)
    if conn then table.insert(live, conn) end
    return conn
end

function UI.new(opts)
    opts = opts or {}

    local self = setmetatable({}, { __index = UI })

    self.theme = setTheme(opts.theme)
    self.title = opts.title or "NoctisHub"
    self.version = opts.version or ""
    self.tabs = {}
    self.conns = {}
    self.notifies = {}
    self.unloaded = false
    self.scale = clamp(tonumber(opts.scale) or autoScale(), MIN_SCALE, MAX_SCALE)

    -- sizes are authored in design px, then multiplied by the scale
    function self:px(n)
        return math.max(1, math.floor(n * self.scale + 0.5))
    end

    self:_build()
    return self
end

function UI:_track(conn)
    if conn then
        table.insert(self.conns, conn)
        table.insert(live, conn)
    end
    return conn
end

----------------------------------------------------------------
-- window construction
----------------------------------------------------------------

function UI:_build()
    local vp = viewport()

    local screen = Instance.new("ScreenGui")
    screen.Name = "NoctisHub"
    screen.ResetOnSpawn = false
    screen.IgnoreGuiInset = true
    screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    screen.DisplayOrder = 9999

    do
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
        screen.Parent = parent
    end

    self.gui = screen

    -- root: a virtual screen. everything inside is authored at design px and
    -- the UIScale blows it up to the real resolution.
    local root = frame(screen, UDim2.fromOffset(vp.X / self.scale, vp.Y / self.scale), UDim2.new(0, 0, 0, 0), P.base, 1)
    root.ZIndex = 1
    self.root = root

    local uiScale = Instance.new("UIScale")
    uiScale.Scale = self.scale
    uiScale.Parent = root
    self.uiScale = uiScale

    local px = function(n) return self:px(n) end

    -- soft glow behind the window
    local glow = frame(root, UDim2.new(0, 0, 0, 0), UDim2.new(0.5, 0, 0.5, 0), P.accentDeep, 0.55)
    glow.Size = UDim2.new(0, px(WIN_W) + px(26), 0, px(WIN_H) + px(26))
    glow.AnchorPoint = Vector2.new(0, 0)
    glow.ZIndex = 2
    corner(glow, px(24))
    gradient(glow, ColorSequence.new({
        ColorSequenceKeypoint.new(0, P.accent),
        ColorSequenceKeypoint.new(0.5, P.accentDeep),
        ColorSequenceKeypoint.new(1, P.accent2),
    }), 45, NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.55),
        NumberSequenceKeypoint.new(1, 0.9),
    }))
    self.glow = glow

    -- window ------------------------------------------------------
    local win = frame(root, UDim2.new(0, px(WIN_W), 0, px(WIN_H)), UDim2.new(0.5, 0, 0.5, 0), P.panel, 0.02)
    win.AnchorPoint = Vector2.new(0.5, 0.5)
    win.ClipsDescendants = true
    win.ZIndex = 3
    corner(win, px(16))
    local winStroke = stroke(win, P.hairline, 0.72, 1)
    self.frame = win
    self.winStroke = winStroke

    self.bgGrad = gradient(win, ColorSequence.new({
        ColorSequenceKeypoint.new(0, P.panel2),
        ColorSequenceKeypoint.new(0.5, P.winGradMid),
        ColorSequenceKeypoint.new(1, P.panel),
    }), 118)

    -- inner top highlight, the "glass" edge
    local inner = frame(win, UDim2.new(1, -2, 0, px(1)), UDim2.new(0, 1, 0, 0), P.innerHighlight, 0.86)
    inner.ZIndex = 9

    -- slow sheen that sweeps the window
    local sheen = frame(win, UDim2.new(0, px(220), 1, 0), UDim2.new(0, -px(260), 0, 0), P.sheenB, 0.9)
    sheen.ZIndex = 8
    sheen.Rotation = 14
    local sheenGrad = gradient(sheen, ColorSequence.new({
        ColorSequenceKeypoint.new(0, P.sheenA),
        ColorSequenceKeypoint.new(0.5, P.sheenB),
        ColorSequenceKeypoint.new(1, P.sheenA),
    }), 0, NumberSequence.new({
        NumberSequenceKeypoint.new(0, 1),
        NumberSequenceKeypoint.new(0.45, 0.86),
        NumberSequenceKeypoint.new(0.55, 0.86),
        NumberSequenceKeypoint.new(1, 1),
    }))
    self.sheen = sheen

    -- top bar -----------------------------------------------------
    local top = frame(win, UDim2.new(1, 0, 0, px(TOPBAR)), UDim2.new(0, 0, 0, 0), P.panel2, 0.15)
    top.ZIndex = 4
    self.top = top

    self.topGrad = gradient(top, ColorSequence.new({
        ColorSequenceKeypoint.new(0, P.topGradA),
        ColorSequenceKeypoint.new(0.6, P.panel2),
        ColorSequenceKeypoint.new(1, P.topGradB),
    }), 0, NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.25),
        NumberSequenceKeypoint.new(1, 0.75),
    }))

    local accentLine = frame(win, UDim2.new(1, 0, 0, px(2)), UDim2.new(0, 0, 0, px(TOPBAR)), P.accent, 0.25)
    accentLine.ZIndex = 5
    self.accentGrad = gradient(accentLine, ColorSequence.new({
        ColorSequenceKeypoint.new(0, P.accent),
        ColorSequenceKeypoint.new(0.5, P.accent2),
        ColorSequenceKeypoint.new(1, P.accent),
    }), 0)
    self.accentLine = accentLine

    local dot = frame(top, UDim2.new(0, px(9), 0, px(9)), UDim2.new(0, px(18), 0.5, -px(4.5)), P.accent, 0)
    dot.ZIndex = 6
    corner(dot, px(4.5))
    gradient(dot, ColorSequence.new(P.accent, P.accent2), 45)
    self.dot = dot

    local title = Instance.new("TextLabel")
    title.BackgroundTransparency = 1
    title.Position = UDim2.new(0, px(36), 0, 0)
    title.Size = UDim2.new(0, px(240), 1, 0)
    title.Font = FONT_B
    title.Text = self.title
    title.TextSize = px(18)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.TextColor3 = P.text
    title.ZIndex = 6
    title.Parent = top
    gradient(title, ColorSequence.new(P.text, P.titleGradB), 0)
    self.titleLabel = title

    if self.version ~= "" then
        local chip = frame(top, UDim2.new(0, px(66), 0, px(22)), UDim2.new(0, px(36) + px(150), 0.5, -px(11)), P.accent, 0.82)
        chip.ZIndex = 6
        corner(chip, px(11))
        stroke(chip, P.accent, 0.55, 1)
        local cl = label(chip, "v" .. self.version, px(11), P.accent, FONT_B, Enum.TextXAlignment.Center)
        cl.ZIndex = 7
        self.versionChip = chip
    end

    local function ctrl(glyph, rightOffset, color, cb)
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(0, px(28), 0, px(28))
        b.Position = UDim2.new(1, -rightOffset, 0.5, -px(14))
        b.BackgroundColor3 = P.card
        b.BackgroundTransparency = 0.55
        b.BorderSizePixel = 0
        b.Text = glyph
        b.Font = FONT_B
        b.TextSize = px(15)
        b.TextColor3 = color
        b.AutoButtonColor = false
        b.ZIndex = 7
        b.Parent = top
        corner(b, px(9))

        b.MouseEnter:Connect(function()
            tweenColor(b, 0.14, "BackgroundTransparency", 0.2)
            tweenColor(b, 0.14, "TextColor3", P.text)
        end)
        b.MouseLeave:Connect(function()
            tweenColor(b, 0.14, "BackgroundTransparency", 0.55)
            tweenColor(b, 0.14, "TextColor3", color)
        end)
        b.MouseButton1Click:Connect(function()
            if cb then cb() end
        end)
        return b
    end

    self.closeBtn = ctrl("x", px(12), P.bad, function()
        if self.onClose then self.onClose() else self:Destroy() end
    end)
    self.minBtn = ctrl("-", px(46), P.dim, function()
        self:Minimize()
    end)

    -- sidebar -----------------------------------------------------
    local side = frame(win, UDim2.new(0, px(SIDEBAR), 1, -px(TOPBAR)), UDim2.new(0, 0, 0, px(TOPBAR)), P.base, 0.25)
    side.ZIndex = 4
    self.side = side

    local sideLine = frame(win, UDim2.new(0, px(1), 1, -px(TOPBAR) - px(1)), UDim2.new(0, px(SIDEBAR), 0, px(TOPBAR)), P.hairline, 0.72)
    sideLine.ZIndex = 5

    local nav = frame(side, UDim2.new(1, -px(16), 0, 0), UDim2.new(0, px(8), 0, px(10)), P.base, 1)
    nav.Size = UDim2.new(1, -px(16), 0, px(34) * 6 + px(4) * 5)
    nav.ZIndex = 5
    listLayout(nav, px(4))
    self.nav = nav

    local footer = frame(side, UDim2.new(1, -px(16), 0, px(74)), UDim2.new(0, px(8), 1, -px(84)), P.base, 1)
    footer.ZIndex = 5
    self.footer = footer

    -- content -----------------------------------------------------
    local content = frame(win, UDim2.new(1, -px(SIDEBAR) - px(1), 1, -px(TOPBAR) - px(2)), UDim2.new(0, px(SIDEBAR) + px(1), 0, px(TOPBAR) + px(2)), P.panel, 1)
    content.ZIndex = 4
    self.content = content

    -- overlay for dropdowns / popups
    local overlay = frame(root, UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), P.base, 1)
    overlay.BackgroundTransparency = 1
    overlay.ZIndex = 40
    self.overlay = overlay

    -- minimised pill: text only, no image
    local pill = frame(root, UDim2.new(0, px(182), 0, px(42)), UDim2.new(0.5, -px(91), px(72), 0), P.panel2, 0.05)
    pill.Visible = false
    pill.ZIndex = 30
    corner(pill, px(21))
    stroke(pill, P.accent, 0.4, 1)
    gradient(pill, ColorSequence.new({
        ColorSequenceKeypoint.new(0, P.pillGradA),
        ColorSequenceKeypoint.new(1, P.panel2),
    }), 20, NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.15),
        NumberSequenceKeypoint.new(1, 0.6),
    }))
    self.pill = pill

    local pillDot = frame(pill, UDim2.new(0, px(9), 0, px(9)), UDim2.new(0, px(15), 0.5, -px(4.5)), P.accent, 0)
    pillDot.ZIndex = 31
    corner(pillDot, px(4.5))
    self.pillDot = pillDot

    local pillText = Instance.new("TextButton")
    pillText.BackgroundTransparency = 1
    pillText.Position = UDim2.new(0, px(32), 0, 0)
    pillText.Size = UDim2.new(1, -px(38), 1, 0)
    pillText.Font = FONT_B
    pillText.Text = self.title
    pillText.TextSize = px(14)
    pillText.TextXAlignment = Enum.TextXAlignment.Left
    pillText.TextColor3 = P.text
    pillText.ZIndex = 31
    pillText.Parent = pill
    pillText.MouseButton1Click:Connect(function()
        self:Restore()
    end)

    -- notifications -----------------------------------------------
    local notes = frame(root, UDim2.new(0, px(320), 0, px(440)), UDim2.new(1, -px(336), 1, -px(456)), P.base, 1)
    notes.BackgroundTransparency = 1
    notes.ZIndex = 60
    local notesLayout = Instance.new("UIListLayout")
    notesLayout.Padding = UDim.new(0, px(8))
    notesLayout.SortOrder = Enum.SortOrder.LayoutOrder
    notesLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
    notesLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
    notesLayout.Parent = notes
    self.notes = notes

    -- behaviours ---------------------------------------------------
    self:_makeDraggable(win, top)
    self:_makeDraggable(pill, pill)

    self.targetSize = UDim2.new(0, px(WIN_W), 0, px(WIN_H))
    win.Size = UDim2.new(0, px(WIN_W) * 0.94, 0, px(WIN_H) * 0.94)
    win.BackgroundTransparency = 0.35
    tween(win, 0.34, { Size = self.targetSize, BackgroundTransparency = 0.02 }, Enum.EasingStyle.Quint)
    tween(glow, 0.34, { BackgroundTransparency = 0.55 }, Enum.EasingStyle.Quint)

    fadeIn(self.content)

    self:_animate()
    self:_sheenLoop()

    self.toggleKey = Enum.KeyCode.RightShift
    self:_bindToggle()
    -- the camera is nil for a frame or two on some games, and a nil camera must
    -- not take the whole window down with it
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
    self.root.Size = UDim2.fromOffset(vp.X / self.scale, vp.Y / self.scale)
end

function UI:SetScale(k)
    k = clamp(tonumber(k) or self.scale, MIN_SCALE, MAX_SCALE)
    self.scale = k
    if self.uiScale then self.uiScale.Scale = k end
    self:RefreshScale()
    return k
end

function UI:GetScale()
    return self.scale
end

-- screen point -> root local design px
function UI:_toLocal(p)
    local origin = self.root and self.root.AbsolutePosition or Vector2.new(0, 0)
    return (p - origin) / self.scale
end

function UI:_animate()
    local t = 0
    local conn = RunService.RenderStepped:Connect(function(dt)
        if self.unloaded then return end
        t = t + dt

        local drift = math.sin(t * 0.22) * 0.5 + 0.5
        if self.bgGrad then self.bgGrad.Rotation = 108 + drift * 46 end
        if self.topGrad then self.topGrad.Rotation = -14 + drift * 28 end
        if self.accentGrad then self.accentGrad.Offset = Vector2.new(math.sin(t * 0.5) * 0.35, 0) end

        local pulse = 0.5 + 0.5 * math.sin(t * 1.4)
        if self.dot then self.dot.BackgroundTransparency = 0.1 + pulse * 0.3 end
        if self.glow then
            self.glow.BackgroundTransparency = 0.6 - pulse * 0.1
            if self.frame.Visible and self.root then
                local origin = self.root.AbsolutePosition
                local abs = self.frame.AbsolutePosition
                local s = self.scale
                self.glow.Position = UDim2.new(
                    0, (abs.X - origin.X) / s - self:px(13),
                    0, (abs.Y - origin.Y) / s - self:px(13)
                )
            end
        end
        if self.pillDot and self.pill.Visible then
            self.pillDot.BackgroundTransparency = 0.1 + pulse * 0.28
        end
    end)
    self:_track(conn)
end

function UI:_sheenLoop()
    if not self.sheen then return end
    local function sweep()
        if self.unloaded or not self.sheen or not self.frame then return end
        if self.frame.Visible then
            local target = self.frame.AbsoluteSize.X * 2 / self.scale
            self.sheen.Position = UDim2.new(0, -self:px(260), 0, 0)
            tween(self.sheen, 2.6, { Position = UDim2.new(0, target, 0, 0) }, Enum.EasingStyle.Sine)
        end
        task.delay(7, sweep)
    end
    task.delay(3, sweep)
end

function UI:_makeDraggable(target, handle)
    local dragging = false
    local startMouse, startX, startY

    handle.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then return end

        local origin = self.root and self.root.AbsolutePosition or Vector2.new(0, 0)
        local abs = target.AbsolutePosition

        target.AnchorPoint = Vector2.new(0, 0)
        target.Position = UDim2.new(
            0, (abs.X - origin.X) / self.scale,
            0, (abs.Y - origin.Y) / self.scale
        )

        dragging = true
        startMouse = input.Position
        startX = (abs.X - origin.X) / self.scale
        startY = (abs.Y - origin.Y) / self.scale
    end)

    local moved = UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
            and input.UserInputType ~= Enum.UserInputType.Touch then return end

        local vp = viewport()
        local delta = (input.Position - startMouse) / self.scale
        local w, h = target.AbsoluteSize.X / self.scale, target.AbsoluteSize.Y / self.scale

        local x = clamp(startX + delta.X, -w + 90, vp.X / self.scale - 90)
        local y = clamp(startY + delta.Y, -6, vp.Y / self.scale - 48)

        target.Position = UDim2.new(0, x, 0, y)
    end)

    local ended = UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)

    self:_track(moved)
    self:_track(ended)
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
-- visibility
----------------------------------------------------------------

function UI:SetVisible(on)
    self.frame.Visible = on
    self.glow.Visible = on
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
    tween(self.frame, 0.18, {
        Size = UDim2.new(0, from.X.Offset * 0.9, 0, from.Y.Offset * 0.9),
        BackgroundTransparency = 0.5,
    }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

    task.delay(0.18, function()
        if self.unloaded then return end
        self.frame.Visible = false
        self.frame.Size = self.targetSize
        self.glow.Visible = false
        self.pill.Visible = true
        self.pill.Size = UDim2.new(0, px(26), 0, px(42))
        tween(self.pill, 0.26, { Size = UDim2.new(0, px(182), 0, px(42)) }, Enum.EasingStyle.Back)
    end)

    self.minimized = true
end

function UI:Restore()
    if self.unloaded then return end
    local px = function(n) return self:px(n) end
    self.pill.Visible = false
    self.frame.Visible = true
    self.glow.Visible = true
    self.frame.Size = UDim2.new(0, px(WIN_W) * 0.97, 0, px(WIN_H) * 0.97)
    self.frame.BackgroundTransparency = 0.18
    tween(self.frame, 0.24, { Size = self.targetSize, BackgroundTransparency = 0.02 }, Enum.EasingStyle.Quint)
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

    local card = frame(self.notes, UDim2.new(1, 0, 0, px(62)), UDim2.new(0, px(40), 0, 0), P.card, 0.04)
    card.ZIndex = 61
    corner(card, px(11))
    local cardStroke = stroke(card, color, 0.45, 1)

    local bar = frame(card, UDim2.new(0, px(3), 1, -px(18)), UDim2.new(0, 0, 0, px(9)), color, 0)
    bar.ZIndex = 62
    corner(bar, px(2))

    local icon = frame(card, UDim2.new(0, px(6), 0, px(6)), UDim2.new(0, px(13), 0, px(12)), color, 0)
    icon.ZIndex = 62
    corner(icon, px(3))

    local t = label(card, tostring(title or "Notice"), px(13), color, FONT_B)
    t.Position = UDim2.new(0, px(26), 0, px(9))
    t.Size = UDim2.new(1, -px(38), 0, px(18))
    t.ZIndex = 62
    t.TextTruncate = Enum.TextTruncate.AtEnd

    local d = label(card, tostring(text or ""), px(12), P.dim)
    d.Position = UDim2.new(0, px(26), 0, px(27))
    d.Size = UDim2.new(1, -px(38), 0, px(28))
    d.ZIndex = 62
    d.TextWrapped = true
    d.TextYAlignment = Enum.TextYAlignment.Top

    -- timer bar
    local timer = frame(card, UDim2.new(1, -px(2), 0, px(2)), UDim2.new(0, px(1), 1, -px(3)), color, 0.35)
    timer.ZIndex = 62
    corner(timer, px(1))

    card.LayoutOrder = #self.notifies + 1
    table.insert(self.notifies, card)

    card.Position = UDim2.new(0, px(44), 0, 0)
    card.BackgroundTransparency = 1
    tween(card, 0.24, { Position = UDim2.new(0, 0, 0, 0), BackgroundTransparency = 0.04 }, Enum.EasingStyle.Quint)
    tween(timer, 4.5, { Size = UDim2.new(0, 0, 0, px(2)) }, Enum.EasingStyle.Linear)

    task.delay(4.6, function()
        if not card or not card.Parent then return end
        tween(card, 0.24, { Position = UDim2.new(0, px(36), 0, 0), BackgroundTransparency = 1 })
        tween(cardStroke, 0.24, { Transparency = 1 })
        tween(t, 0.22, { TextTransparency = 1 })
        tween(d, 0.22, { TextTransparency = 1 })
        tween(timer, 0.22, { BackgroundTransparency = 1 })
        task.delay(0.3, function()
            if card then card:Destroy() end
        end)
    end)

    return card
end

-- run a widget callback on a tracked thread, so unload can stop loops
function UI:run(fn, ...)
    local args = table.pack(...)
    local noctis = type(getgenv) == "function" and getgenv().NoctisHub or nil

    local function call()
        local ok, err = pcall(fn, table.unpack(args, 1, args.n))
        if not ok then
            warn("[NoctisHub] " .. tostring(err))
            pcall(function() self:Notify("Error", tostring(err), "error") end)
        end
    end

    if noctis and type(noctis.spawn) == "function" then
        return noctis.spawn(call)
    end
    return task.spawn(call)
end

----------------------------------------------------------------
-- tabs
----------------------------------------------------------------

local Tab = {}

function UI:Tab(name)
    local px = function(n) return self:px(n) end

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, px(34))
    btn.BackgroundColor3 = P.card
    btn.BackgroundTransparency = 1
    btn.BorderSizePixel = 0
    btn.Text = ""
    btn.AutoButtonColor = false
    btn.ZIndex = 6
    btn.Parent = self.nav
    corner(btn, px(9))

    local bar = frame(btn, UDim2.new(0, px(3), 0, 0), UDim2.new(0, 0, 0.5, 0), P.accent, 0)
    bar.AnchorPoint = Vector2.new(0, 0.5)
    bar.ZIndex = 8
    corner(bar, px(2))
    gradient(bar, ColorSequence.new(P.accent, P.accent2), 90)

    local t = label(btn, name, px(14), P.dim, FONT)
    t.Position = UDim2.new(0, px(15), 0, 0)
    t.Size = UDim2.new(1, -px(22), 1, 0)
    t.ZIndex = 7

    local page = frame(self.content, UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), P.panel, 1)
    page.Visible = false
    page.ZIndex = 4

    local scroll = Instance.new("ScrollingFrame")
    scroll.Size = UDim2.new(1, 0, 1, 0)
    scroll.BackgroundTransparency = 1
    scroll.BorderSizePixel = 0
    scroll.ScrollBarThickness = px(4)
    scroll.ScrollBarImageColor3 = P.accent
    scroll.ScrollBarImageTransparency = 0.35
    scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
    scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    scroll.ScrollingDirection = Enum.ScrollingDirection.Y
    scroll.ElasticBehavior = Enum.ElasticBehavior.WhenScrollable
    scroll.ZIndex = 4
    scroll.Parent = page
    padding(scroll, px(14), px(14))
    listLayout(scroll, px(10), Enum.HorizontalAlignment.Left)

    local tab = {
        name = name,
        win = self,
        button = btn,
        bar = bar,
        label = t,
        page = page,
        scroll = scroll,
        sections = {},
        order = #self.tabs + 1,
    }
    setmetatable(tab, { __index = Tab })
    btn.LayoutOrder = tab.order

    btn.MouseEnter:Connect(function()
        if self.activeTab ~= tab then
            tween(btn, 0.14, { BackgroundTransparency = 0.82 })
            tweenColor(t, 0.14, "TextColor3", P.text)
        end
    end)
    btn.MouseLeave:Connect(function()
        if self.activeTab ~= tab then
            tween(btn, 0.14, { BackgroundTransparency = 1 })
            tweenColor(t, 0.14, "TextColor3", P.dim)
        end
    end)
    btn.MouseButton1Click:Connect(function()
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
        tween(other.button, 0.16, { BackgroundTransparency = on and 0.74 or 1 })
        tweenColor(other.label, 0.16, "TextColor3", on and P.text or P.dim)
        tween(other.bar, 0.2, { Size = UDim2.new(0, px(3), 0, on and px(18) or 0) }, Enum.EasingStyle.Back)
    end

    tab.scroll.CanvasPosition = Vector2.new(0, 0)
    tab.page.Position = UDim2.new(0, px(10), 0, 0)
    tween(tab.page, 0.22, { Position = UDim2.new(0, 0, 0, 0) }, Enum.EasingStyle.Quint)

    for i, sec in ipairs(tab.sections) do
        if not sec.animated then
            sec.animated = true
            fadeIn(sec.card, 0.02 + i * 0.035)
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

function Section:_add(row)
    row.LayoutOrder = #self.widgets + 1
    table.insert(self.widgets, row)
    return row
end

function Section:_px(n)
    local win = self.tab and self.tab.win
    return win and win:px(n) or n
end

function UI.Section(tab, title)
    local win = tab.win
    local px = function(n) return win:px(n) end
    local sec = setmetatable({ tab = tab, widgets = {}, order = #tab.sections + 1 }, Section)
    table.insert(tab.sections, sec)

    local card = frame(tab.scroll, UDim2.new(1, 0, 0, 0), UDim2.new(0, 0, 0, 0), P.card, 0.62)
    card.ZIndex = 5
    corner(card, px(13))
    stroke(card, P.hairline, 0.78, 1)
    card.LayoutOrder = sec.order

    local head = frame(card, UDim2.new(1, -px(24), 0, px(28)), UDim2.new(0, px(12), 0, px(10)), P.card, 1)
    head.ZIndex = 6

    local titleLabel = label(head, string.upper(tostring(title or "Section")), px(12), P.accent, FONT_B)
    titleLabel.ZIndex = 7

    local rule = frame(head, UDim2.new(1, 0, 0, px(1)), UDim2.new(0, 0, 1, -px(1)), P.line, 0.55)
    rule.ZIndex = 7

    local body = frame(card, UDim2.new(1, -px(24), 0, 0), UDim2.new(0, px(12), 0, px(44)), P.card, 1)
    body.ZIndex = 6
    body.AutomaticSize = Enum.AutomaticSize.Y
    listLayout(body, px(7), Enum.HorizontalAlignment.Left)

    sec.card = card
    sec.body = body
    sec.titleLabel = titleLabel
    win:_grow(card, body, px(54))
    return sec
end

function UI:_grow(card, body, offsetY)
    task.defer(function()
        local function resize()
            local h = body.AbsoluteSize.Y
            if h > 0 then
                card.Size = UDim2.new(1, 0, 0, h + offsetY)
            end
        end
        resize()
        trackConn(body:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize))
    end)
end

----------------------------------------------------------------
-- widgets
----------------------------------------------------------------

-- rough line count so wrapped text gets the height it needs instead of being cut
local function wrappedHeight(text, sizePx)
    local perLine = math.max(18, math.floor(300 / (sizePx * 0.52)))
    local lines = math.max(1, math.ceil(#text / perLine))
    return 4 + lines * (sizePx + 5)
end

function Section:Label(text, opts)
    opts = opts or {}
    local px = function(n) return self:_px(n) end
    local size = opts.size or 13
    text = tostring(text)

    local wrap = opts.wrap == true
    local height = wrap and px(wrappedHeight(text, size)) or px(21)

    local row = frame(self.body, UDim2.new(1, 0, 0, height), nil, P.card, 1)
    self:_add(row)
    local l = label(row, text, px(size), opts.color or P.dim, opts.font or FONT)
    l.TextWrapped = wrap
    if not wrap then l.TextTruncate = Enum.TextTruncate.AtEnd end
    l.ZIndex = 7
    return row
end

function Section:Note(text, opts)
    opts = opts or {}
    local px = function(n) return self:_px(n) end
    local size = opts.size or 11
    text = tostring(text)

    local height = opts.height and px(opts.height) or px(math.max(20, size + 8))
    local row = frame(self.body, UDim2.new(1, 0, 0, height), nil, P.card, 1)
    self:_add(row)
    local l = label(row, text, px(size), opts.color or P.mute, opts.font or FONT)
    l.TextWrapped = false
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.ZIndex = 7
    return l
end

function Section:Paragraph(text, opts)
    opts = opts or {}
    opts.wrap = true
    return self:Label(text, { size = 12, color = P.mute, wrap = true })
end

function Section:Headline(text, sub)
    local px = function(n) return self:_px(n) end
    local row = frame(self.body, UDim2.new(1, 0, 0, px(sub and 62 or 38)), nil, P.card, 1)
    self:_add(row)

    local t = label(row, tostring(text), px(24), P.text, FONT_B)
    t.Size = UDim2.new(1, 0, 0, px(sub and 34 or 38))
    t.ZIndex = 7
    gradient(t, ColorSequence.new({
        ColorSequenceKeypoint.new(0, P.headlineA),
        ColorSequenceKeypoint.new(0.45, P.accent),
        ColorSequenceKeypoint.new(1, P.accent2),
    }), 0)

    if sub then
        local s = label(row, tostring(sub), px(12), P.dim)
        s.Position = UDim2.new(0, 0, 0, px(34))
        s.Size = UDim2.new(1, 0, 0, px(18))
        s.ZIndex = 7
    end
    return row
end

function Section:Divider()
    local row = frame(self.body, UDim2.new(1, 0, 0, self:_px(1)), nil, P.line, 0.6)
    self:_add(row)
    return row
end

function Section:Button(text, cb, opts)
    opts = opts or {}
    local px = function(n) return self:_px(n) end
    local height = px(opts.small and 34 or 40)

    local row = Instance.new("TextButton")
    row.Size = UDim2.new(1, 0, 0, height)
    row.BackgroundColor3 = opts.danger and P.dangerBg or P.cardHi
    row.BackgroundTransparency = 0.42
    row.BorderSizePixel = 0
    row.Text = ""
    row.AutoButtonColor = false
    row.ZIndex = 6
    row.Parent = self.body
    corner(row, px(10))
    local s = stroke(row, P.line, 0.5, 1)
    self:_add(row)

    local bar = frame(row, UDim2.new(0, px(3), 1, -px(18)), UDim2.new(0, 0, 0, px(9)), P.accent, 0.1)
    bar.ZIndex = 7
    corner(bar, px(2))
    gradient(bar, ColorSequence.new(P.accent, P.accent2), 90)

    local t = label(row, tostring(text), px(14), P.text, FONT)
    t.Position = UDim2.new(0, px(14), 0, 0)
    t.Size = UDim2.new(1, -px(44), 1, 0)
    t.ZIndex = 7

    local chevron = label(row, ">", px(14), P.mute, FONT_B, Enum.TextXAlignment.Right)
    chevron.Size = UDim2.new(1, -px(14), 1, 0)
    chevron.ZIndex = 7

    local function enter()
        tween(row, 0.14, { BackgroundTransparency = 0.16 })
        tween(s, 0.14, { Transparency = 0.18, Color = opts.danger and P.bad or P.accent })
        tweenColor(t, 0.14, "TextColor3", opts.danger and P.bad or P.text)
        tween(chevron, 0.14, { Position = UDim2.new(0, px(5), 0, 0) })
    end

    local function leave()
        tween(row, 0.14, { BackgroundTransparency = 0.42 })
        tween(s, 0.14, { Transparency = 0.5, Color = P.line })
        tweenColor(t, 0.14, "TextColor3", opts.color or P.text)
        tween(chevron, 0.14, { Position = UDim2.new(0, 0, 0, 0) })
    end

    row.MouseEnter:Connect(enter)
    row.MouseLeave:Connect(leave)

    row.MouseButton1Click:Connect(function()
        local ripple = frame(row, UDim2.new(0, px(12), 0, px(12)), UDim2.new(0.5, -px(6), 0.5, -px(6)), P.accent, 0.35)
        ripple.ZIndex = 8
        corner(ripple, px(6))
        tween(ripple, 0.45, { Size = UDim2.new(1, px(60), 1, px(60)), BackgroundTransparency = 1 })
        task.delay(0.46, function()
            if ripple then ripple:Destroy() end
        end)

        if cb then self:_cb(cb) end
    end)

    return row
end

function Section:Toggle(text, default, cb)
    local px = function(n) return self:_px(n) end
    local row = frame(self.body, UDim2.new(1, 0, 0, px(42)), nil, P.card, 1)
    row.ZIndex = 6
    self:_add(row)

    local click = Instance.new("TextButton")
    click.Size = UDim2.new(1, 0, 1, 0)
    click.BackgroundTransparency = 1
    click.Text = ""
    click.ZIndex = 9
    click.Parent = row

    local t = label(row, tostring(text), px(14), P.text, FONT)
    t.Position = UDim2.new(0, px(2), 0, 0)
    t.Size = UDim2.new(1, -px(64), 1, 0)
    t.ZIndex = 7

    local trackFrame = frame(row, UDim2.new(0, px(42), 0, px(22)), UDim2.new(1, -px(44), 0.5, -px(11)), P.track, 0.1)
    trackFrame.ZIndex = 7
    corner(trackFrame, px(11))
    local trackStroke = stroke(trackFrame, P.line, 0.45, 1)

    local knob = frame(trackFrame, UDim2.new(0, px(16), 0, px(16)), UDim2.new(0, px(3), 0.5, -px(8)), P.knob, 0)
    knob.ZIndex = 8
    corner(knob, px(8))

    local state = default and true or false

    local function paint(animate)
        local secs = animate and 0.2 or 0
        if state then
            tweenColor(trackFrame, secs, "BackgroundColor3", P.accent)
            tween(trackFrame, secs, { BackgroundTransparency = 0 })
            tween(trackStroke, secs, { Transparency = 0.2, Color = P.accent })
            tween(knob, secs, {
                Position = UDim2.new(1, -px(19), 0.5, -px(8)),
                BackgroundColor3 = P.knobOn,
            }, Enum.EasingStyle.Back)
            tweenColor(t, secs, "TextColor3", P.accent)
        else
            tweenColor(trackFrame, secs, "BackgroundColor3", P.track)
            tween(trackFrame, secs, { BackgroundTransparency = 0.1 })
            tween(trackStroke, secs, { Transparency = 0.45, Color = P.line })
            tween(knob, secs, {
                Position = UDim2.new(0, px(3), 0.5, -px(8)),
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

    click.MouseButton1Click:Connect(function()
        handle:Set(not state)
    end)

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

    local row = frame(self.body, UDim2.new(1, 0, 0, px(56)), nil, P.card, 1)
    row.ZIndex = 6
    self:_add(row)

    local head = frame(row, UDim2.new(1, 0, 0, px(24)), UDim2.new(0, 0, 0, 0), P.card, 1)
    head.ZIndex = 7
    local t = label(head, tostring(text), px(14), P.text, FONT)
    t.Size = UDim2.new(1, -px(70), 1, 0)
    t.ZIndex = 8
    local val = label(head, "", px(13), P.accent, FONT_B, Enum.TextXAlignment.Right)
    val.ZIndex = 8

    local trackFrame = frame(row, UDim2.new(1, -px(6), 0, px(7)), UDim2.new(0, px(3), 0, px(36)), P.track, 0.1)
    trackFrame.ZIndex = 7
    corner(trackFrame, px(3))

    local fill = frame(trackFrame, UDim2.new(0, 0, 1, 0), nil, P.accent, 0)
    fill.ZIndex = 8
    corner(fill, px(3))
    gradient(fill, ColorSequence.new(P.accent, P.accent2), 0)

    local knob = frame(trackFrame, UDim2.new(0, px(14), 0, px(14)), UDim2.new(0, 0, 0.5, -px(7)), P.knobOn, 0)
    knob.ZIndex = 9
    corner(knob, px(7))
    stroke(knob, P.accent, 0.05, 2)

    local hit = Instance.new("TextButton")
    hit.Size = UDim2.new(1, 0, 1, 0)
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
        knob.Position = UDim2.new(alpha, -px(7), 0.5, -px(7))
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

    local moved = UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            fromX(input.Position.X)
        end
    end)

    local ended = UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            if dragging then
                dragging = false
                self:_cb(cb, value)
            end
        end
    end)

    trackConn(moved)
    trackConn(ended)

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

    if type(default) == "function" and cb == nil then
        cb = default
        default = ""
    end
    if type(placeholder) == "function" then
        cb = placeholder
        placeholder = ""
    end

    local row = frame(self.body, UDim2.new(1, 0, 0, px(58)), nil, P.card, 1)
    row.ZIndex = 6
    self:_add(row)

    local t = label(row, tostring(text), px(12), P.dim)
    t.Size = UDim2.new(1, 0, 0, px(18))
    t.ZIndex = 8

    local field = frame(row, UDim2.new(1, 0, 0, px(32)), UDim2.new(0, 0, 0, px(22)), P.base, 0.25)
    field.ZIndex = 7
    corner(field, px(9))
    local fs = stroke(field, P.line, 0.45, 1)

    local box = Instance.new("TextBox")
    box.BackgroundTransparency = 1
    box.BorderSizePixel = 0
    box.Position = UDim2.new(0, px(10), 0, 0)
    box.Size = UDim2.new(1, -px(20), 1, 0)
    box.Font = FONT
    box.TextSize = px(13)
    box.TextColor3 = P.text
    box.PlaceholderText = (placeholder ~= "" and placeholder) or "..."
    box.PlaceholderColor3 = P.mute
    box.Text = default ~= nil and tostring(default) or ""
    box.ClearTextOnFocus = false
    box.TextXAlignment = Enum.TextXAlignment.Left
    box.ZIndex = 8
    box.Parent = field

    box.Focused:Connect(function()
        tween(fs, 0.14, { Transparency = 0.05, Color = P.accent })
        tween(field, 0.14, { BackgroundTransparency = 0.1 })
    end)

    box.FocusLost:Connect(function()
        tween(fs, 0.14, { Transparency = 0.45, Color = P.line })
        tween(field, 0.14, { BackgroundTransparency = 0.25 })
        self:_cb(cb, box.Text)
    end)

    return box
end

function Section:Dropdown(text, options, default, cb, multi)
    local px = function(n) return self:_px(n) end
    options = options or {}

    local selected = {}
    if multi then
        for _, v in ipairs(type(default) == "table" and default or {}) do
            selected[tostring(v)] = true
        end
    elseif default ~= nil then
        selected[tostring(default)] = true
    end

    local row = frame(self.body, UDim2.new(1, 0, 0, px(40)), nil, P.cardHi, 0.44)
    row.ZIndex = 6
    self:_add(row)
    corner(row, px(10))
    local rs = stroke(row, P.line, 0.5, 1)

    local t = label(row, tostring(text), px(14), P.text, FONT)
    t.Position = UDim2.new(0, px(14), 0, 0)
    t.Size = UDim2.new(1, -px(70), 1, 0)
    t.ZIndex = 8

    local valueLabel = label(row, "", px(13), P.accent, FONT_B, Enum.TextXAlignment.Right)
    valueLabel.Size = UDim2.new(1, -px(28), 1, 0)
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
        if popup then
            local p = popup
            popup = nil
            tween(p, 0.12, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
            task.delay(0.12, function()
                if p then p:Destroy() end
            end)
        end
    end

    local function open()
        if popup then close() return end

        local win = self.tab and self.tab.win
        local overlay = win and win.overlay or row:FindFirstAncestorWhichIsA("ScreenGui")
        local origin = (win and win.root and win.root.AbsolutePosition) or Vector2.new(0, 0)
        local scale = (win and win.scale) or 1

        local abs = row.AbsolutePosition
        local size = row.AbsoluteSize
        local height = math.min(#options * px(28) + px(10), px(220))

        popup = frame(overlay, UDim2.new(0, math.max(size.X / scale, px(190)), 0, height),
            UDim2.new(0, (abs.X - origin.X) / scale, 0, (abs.Y - origin.Y) / scale + size.Y / scale + px(5)),
            P.panel2, 0.02)
        popup.ZIndex = 45
        corner(popup, px(11))
        stroke(popup, P.accent, 0.45, 1)

        local list = Instance.new("ScrollingFrame")
        list.Size = UDim2.new(1, -px(8), 1, -px(8))
        list.Position = UDim2.new(0, px(4), 0, px(4))
        list.BackgroundTransparency = 1
        list.BorderSizePixel = 0
        list.ScrollBarThickness = px(3)
        list.ScrollBarImageColor3 = P.accent
        list.CanvasSize = UDim2.new(0, 0, 0, #options * px(28))
        list.ZIndex = 46
        list.Parent = popup
        listLayout(list, px(2), Enum.HorizontalAlignment.Left)

        for i, opt in ipairs(options) do
            local name = tostring(opt)
            local item = Instance.new("TextButton")
            item.Size = UDim2.new(1, 0, 0, px(26))
            item.BackgroundColor3 = P.card
            item.BackgroundTransparency = selected[name] and 0.15 or 0.65
            item.BorderSizePixel = 0
            item.Text = (multi and (selected[name] and "  [x] " or "  [ ] ") or "   ") .. name
            item.Font = FONT
            item.TextSize = px(13)
            item.TextXAlignment = Enum.TextXAlignment.Left
            item.TextColor3 = selected[name] and P.accent or P.text
            item.AutoButtonColor = false
            item.ZIndex = 47
            item.LayoutOrder = i
            item.Parent = list
            corner(item, px(7))

            item.MouseEnter:Connect(function()
                tween(item, 0.12, { BackgroundTransparency = 0.35 })
            end)
            item.MouseLeave:Connect(function()
                tween(item, 0.12, { BackgroundTransparency = selected[name] and 0.15 or 0.65 })
            end)

            item.MouseButton1Click:Connect(function()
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

    click.MouseEnter:Connect(function()
        tween(rs, 0.14, { Transparency = 0.15, Color = P.accent })
        tween(row, 0.14, { BackgroundTransparency = 0.22 })
    end)
    click.MouseLeave:Connect(function()
        tween(rs, 0.14, { Transparency = 0.5, Color = P.line })
        tween(row, 0.14, { BackgroundTransparency = 0.44 })
    end)
    click.MouseButton1Click:Connect(function()
        -- the popup is positioned from live absolute coords, so drop it on scroll
        open()
    end)

    trackConn(row:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
        if popup then close() end
    end))

    local handle = { Row = row }
    function handle:Get() return multi and chosen() or chosen()[1] end
    function handle:Close() close() end
    return handle
end

function Section:Keybind(text, default, cb)
    local px = function(n) return self:_px(n) end
    local row = frame(self.body, UDim2.new(1, 0, 0, px(40)), nil, P.card, 1)
    row.ZIndex = 6
    self:_add(row)

    local t = label(row, tostring(text), px(14), P.text, FONT)
    t.Position = UDim2.new(0, px(2), 0, 0)
    t.Size = UDim2.new(1, -px(124), 1, 0)
    t.ZIndex = 8

    local pill = Instance.new("TextButton")
    pill.Size = UDim2.new(0, px(104), 0, px(26))
    pill.Position = UDim2.new(1, -px(104), 0.5, -px(13))
    pill.BackgroundColor3 = P.base
    pill.BackgroundTransparency = 0.2
    pill.BorderSizePixel = 0
    pill.Font = FONT_B
    pill.TextSize = px(12)
    pill.TextColor3 = P.accent
    pill.Text = tostring(default or "None")
    pill.AutoButtonColor = false
    pill.ZIndex = 8
    pill.Parent = row
    corner(pill, px(8))
    stroke(pill, P.line, 0.45, 1)

    local listening = false

    pill.MouseButton1Click:Connect(function()
        listening = true
        pill.Text = "press key"
        pill.TextColor3 = P.warn
    end)

    trackConn(UserInputService.InputBegan:Connect(function(input, typing)
        if not listening then return end
        if typing then return end
        listening = false
        pill.TextColor3 = P.accent

        if input.KeyCode == Enum.KeyCode.Escape then
            pill.Text = "None"
            self:_cb(cb, nil)
            return
        end

        pill.Text = input.KeyCode.Name
        self:_cb(cb, input.KeyCode)
    end))

    return pill
end

----------------------------------------------------------------
-- sidebar footer button (the unload entry)
----------------------------------------------------------------

function UI:FooterButton(text, cb, danger)
    local px = function(n) return self:px(n) end

    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, 0, 0, px(30))
    b.Position = UDim2.new(0, 0, 1, -px(30))
    b.BackgroundColor3 = danger and P.dangerBg or P.card
    b.BackgroundTransparency = 0.5
    b.BorderSizePixel = 0
    b.Text = tostring(text)
    b.Font = FONT_B
    b.TextSize = px(12)
    b.TextColor3 = danger and P.bad or P.dim
    b.AutoButtonColor = false
    b.ZIndex = 7
    b.Parent = self.footer
    corner(b, px(9))
    stroke(b, danger and P.bad or P.line, 0.55, 1)

    b.MouseEnter:Connect(function()
        tween(b, 0.14, { BackgroundTransparency = 0.25 })
        tweenColor(b, 0.14, "TextColor3", danger and P.bad or P.text)
    end)
    b.MouseLeave:Connect(function()
        tween(b, 0.14, { BackgroundTransparency = 0.5 })
        tweenColor(b, 0.14, "TextColor3", danger and P.bad or P.dim)
    end)
    b.MouseButton1Click:Connect(function()
        if cb then self:run(cb) end
    end)

    return b
end

----------------------------------------------------------------
-- teardown
----------------------------------------------------------------

function UI:Destroy()
    if self.unloaded then return end
    self.unloaded = true

    for _, conn in ipairs(live) do
        pcall(function() conn:Disconnect() end)
    end
    for _, conn in ipairs(self.conns) do
        pcall(function() conn:Disconnect() end)
    end
    live = {}
    self.conns = {}

    if self.gui then
        pcall(function() self.gui:Destroy() end)
        self.gui = nil
    end

    self.frame = nil
    self.pill = nil
    self.root = nil
end

return UI
