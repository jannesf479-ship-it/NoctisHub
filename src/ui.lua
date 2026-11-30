--[[
    NoctisHub :: ui.lua
    A liquid-blue UI library built entirely from Roblox Instances.

    No asset ids, no imported models, no external UI libraries. Everything you
    see here is created at runtime, which is also why the theme can be animated
    (the background gradient slowly drifts, accents breathe).

    Usage (from app.lua):
        local UI = loadstring(fetch("ui.lua"))()
        local win = UI.new({ title = "NoctisHub", version = "1.0.0" })
        local tab = win:Tab("Home")
        local sec = tab:Section("Overview")
        sec:Label("hello")
        sec:Button("click", function() end)
        sec:Toggle("flag", false, function(v) end)
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local CoreGui = game:GetService("CoreGui")

local LP = Players.LocalPlayer

----------------------------------------------------------------
-- palette
----------------------------------------------------------------

local P = {
    base = Color3.fromRGB(6, 12, 22),
    panel = Color3.fromRGB(11, 21, 36),
    panel2 = Color3.fromRGB(14, 27, 45),
    card = Color3.fromRGB(18, 33, 54),
    cardHi = Color3.fromRGB(25, 45, 71),
    track = Color3.fromRGB(28, 48, 74),
    line = Color3.fromRGB(44, 74, 108),
    accent = Color3.fromRGB(72, 199, 255),
    accent2 = Color3.fromRGB(104, 145, 255),
    accentDeep = Color3.fromRGB(21, 68, 150),
    text = Color3.fromRGB(233, 244, 255),
    dim = Color3.fromRGB(139, 167, 199),
    mute = Color3.fromRGB(92, 118, 148),
    ok = Color3.fromRGB(74, 226, 178),
    bad = Color3.fromRGB(255, 106, 118),
    warn = Color3.fromRGB(255, 198, 100),
}

local FONT = Enum.Font.Gotham
local FONT_M = Enum.Font.GothamMedium
local FONT_B = Enum.Font.GothamBold
local MONO = Enum.Font.Code

local UI = {}
UI.palette = P

----------------------------------------------------------------
-- small builders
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
    s.Transparency = transparency or 0.4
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

local function label(parent, text, size, color, font, xAlign, yAlign)
    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, 0, 1, 0)
    l.BackgroundTransparency = 1
    l.BorderSizePixel = 0
    l.Text = text or ""
    l.TextSize = size or 13
    l.TextColor3 = color or P.text
    l.Font = font or FONT
    l.TextXAlignment = xAlign or Enum.TextXAlignment.Left
    l.TextYAlignment = yAlign or Enum.TextYAlignment.Center
    l.TextTruncate = Enum.TextTruncate.AtEnd
    l.Parent = parent
    return l
end

local function tween(obj, seconds, props, style, dir)
    local info = TweenInfo.new(
        seconds or 0.15,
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

----------------------------------------------------------------
-- module
----------------------------------------------------------------

-- every signal we hook goes through here so Destroy() can leave no trace
local live = {}

local function track(conn)
    if conn then
        table.insert(live, conn)
    end
    return conn
end

function UI.new(opts)
    opts = opts or {}

    local self = setmetatable({}, { __index = UI })

    self.title = opts.title or "NoctisHub"
    self.version = opts.version or ""
    self.tabs = {}
    self.conns = {}
    self.live = live
    self.unloaded = false
    self.notifies = {}
    self.size = opts.size or UDim2.new(0, 660, 0, 452)
    self.accent = opts.accent or P.accent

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
    local gui =
        (type(gethui) == "function" and (function()
            local ok, h = pcall(gethui)
            return ok and h or nil
        end)()) or nil

    local screen = Instance.new("ScreenGui")
    screen.Name = "NoctisHub"
    screen.ResetOnSpawn = false
    screen.IgnoreGuiInset = true
    screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    screen.DisplayOrder = 9999

    do
        local parent = gui
        if not parent then
            local ok = pcall(function()
                screen.Parent = CoreGui
            end)
            parent = ok and CoreGui or nil
        end
        if not parent then
            parent = LP:WaitForChild("PlayerGui")
        end
        screen.Parent = parent
    end

    self.gui = screen

    -- soft outer glow, gives the window a "floating glass" edge
    local glow = frame(screen, UDim2.new(0, 0, 0, 0), UDim2.new(0.5, 0, 0.5, 0), P.accentDeep, 0.55)
    glow.Size = UDim2.new(0, self.size.X.Offset + 28, 0, self.size.Y.Offset + 28)
    glow.AnchorPoint = Vector2.new(0, 0)
    glow.Position = UDim2.new(0.5, -(self.size.X.Offset / 2 + 14), 0.5, -(self.size.Y.Offset / 2 + 14))
    glow.ZIndex = 1
    corner(glow, 26)
    gradient(glow, ColorSequence.new({
        ColorSequenceKeypoint.new(0, P.accent),
        ColorSequenceKeypoint.new(0.5, P.accentDeep),
        ColorSequenceKeypoint.new(1, P.accent2),
    }), 45)
    self.glow = glow

    local win = frame(screen, self.size, UDim2.new(0.5, 0, 0.5, 0), P.panel, 0.02)
    win.AnchorPoint = Vector2.new(0.5, 0.5)
    win.ClipsDescendants = true
    win.ZIndex = 2
    corner(win, 16)
    local winStroke = stroke(win, P.accent, 0.62, 1)
    self.frame = win
    self.winStroke = winStroke

    local bgGrad = gradient(win, ColorSequence.new({
        ColorSequenceKeypoint.new(0, P.panel),
        ColorSequenceKeypoint.new(0.45, Color3.fromRGB(13, 28, 48)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(10, 22, 38)),
    }), 115)
    self.bgGrad = bgGrad

    -- top bar ----------------------------------------------------
    local top = frame(win, UDim2.new(1, 0, 0, 46), UDim2.new(0, 0, 0, 0), P.panel2, 0.25)
    top.ZIndex = 3
    self.top = top

    local topGrad = gradient(top, ColorSequence.new({
        ColorSequenceKeypoint.new(0, P.accentDeep),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(16, 32, 54)),
    }), 0, NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.72),
        NumberSequenceKeypoint.new(1, 1),
    }))
    self.topGrad = topGrad

    -- thin accent line under the bar
    local accentLine = frame(win, UDim2.new(1, 0, 0, 1), UDim2.new(0, 0, 0, 46), P.accent, 0.35)
    accentLine.ZIndex = 4
    gradient(accentLine, ColorSequence.new({
        ColorSequenceKeypoint.new(0, P.accent),
        ColorSequenceKeypoint.new(0.6, P.accent2),
        ColorSequenceKeypoint.new(1, P.accent),
    }), 0)
    self.accentLine = accentLine

    local dot = frame(top, UDim2.new(0, 8, 0, 8), UDim2.new(0, 16, 0.5, -4), P.accent, 0)
    dot.ZIndex = 5
    corner(dot, 4)
    gradient(dot, ColorSequence.new(P.accent, P.accent2), 45)
    self.dot = dot

    local title = Instance.new("TextLabel")
    title.BackgroundTransparency = 1
    title.Position = UDim2.new(0, 32, 0, 0)
    title.Size = UDim2.new(0, 220, 1, 0)
    title.Font = FONT_B
    title.Text = self.title
    title.TextSize = 15
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.TextColor3 = P.text
    title.ZIndex = 5
    title.Parent = top
    gradient(title, ColorSequence.new(P.text, Color3.fromRGB(170, 226, 255)), 0)
    self.titleLabel = title

    if self.version ~= "" then
        local chip = frame(top, UDim2.new(0, 62, 0, 18), UDim2.new(0, 32 + 132, 0.5, -9), P.accent, 0.86)
        chip.ZIndex = 5
        corner(chip, 9)
        stroke(chip, P.accent, 0.7, 1)
        local cl = label(chip, "v" .. self.version, 10, P.accent, FONT_M, Enum.TextXAlignment.Center)
        cl.ZIndex = 6
        self.versionChip = chip
    end

    -- window controls
    local function ctrl(glyph, rightOffset, color, cb)
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(0, 26, 0, 26)
        b.Position = UDim2.new(1, -rightOffset, 0.5, -13)
        b.BackgroundColor3 = P.card
        b.BackgroundTransparency = 0.55
        b.BorderSizePixel = 0
        b.Text = glyph
        b.Font = FONT_B
        b.TextSize = 15
        b.TextColor3 = color
        b.AutoButtonColor = false
        b.ZIndex = 6
        b.Parent = top
        corner(b, 8)

        b.MouseEnter:Connect(function()
            tweenColor(b, 0.12, "BackgroundTransparency", 0.25)
            tweenColor(b, 0.12, "TextColor3", P.text)
        end)
        b.MouseLeave:Connect(function()
            tweenColor(b, 0.12, "BackgroundTransparency", 0.55)
            tweenColor(b, 0.12, "TextColor3", color)
        end)
        b.MouseButton1Click:Connect(function()
            if cb then cb() end
        end)
        return b
    end

    self.closeBtn = ctrl("x", 12, P.bad, function()
        if self.onClose then
            self.onClose()
        else
            self:Destroy()
        end
    end)
    self.minBtn = ctrl("_", 44, P.dim, function()
        self:Minimize()
    end)

    -- sidebar ----------------------------------------------------
    local side = frame(win, UDim2.new(0, 156, 1, -46), UDim2.new(0, 0, 0, 46), P.base, 0.35)
    side.ZIndex = 3
    self.side = side

    local sideLine = frame(win, UDim2.new(0, 1, 1, -46), UDim2.new(0, 156, 0, 46), P.line, 0.55)
    sideLine.ZIndex = 4

    local nav = frame(side, UDim2.new(1, -16, 1, -84), UDim2.new(0, 8, 0, 10), P.base, 1)
    nav.ZIndex = 4
    listLayout(nav, 4)
    self.nav = nav

    local footer = frame(side, UDim2.new(1, -16, 0, 62), UDim2.new(0, 8, 1, -72), P.base, 1)
    footer.ZIndex = 4
    self.footer = footer

    -- content ----------------------------------------------------
    local content = frame(win, UDim2.new(1, -157, 1, -47), UDim2.new(0, 157, 0, 47), P.panel, 1)
    content.ZIndex = 3
    self.content = content

    -- overlay for dropdowns / popups
    local overlay = frame(screen, UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), P.base, 1)
    overlay.BackgroundTransparency = 1
    overlay.ZIndex = 40
    overlay.Visible = true
    self.overlay = overlay

    -- minimized pill (no image icon: just a glass bar with the name)
    local pill = frame(screen, UDim2.new(0, 168, 0, 38), UDim2.new(0.5, -84, 0, 60), P.panel2, 0)
    pill.Visible = false
    pill.ZIndex = 30
    corner(pill, 19)
    stroke(pill, P.accent, 0.45, 1)
    gradient(pill, ColorSequence.new({
        ColorSequenceKeypoint.new(0, P.accentDeep),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(18, 36, 60)),
    }), 20, NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.35),
        NumberSequenceKeypoint.new(1, 0.85),
    }))
    self.pill = pill

    local pillDot = frame(pill, UDim2.new(0, 8, 0, 8), UDim2.new(0, 14, 0.5, -4), P.accent, 0)
    pillDot.ZIndex = 31
    corner(pillDot, 4)
    self.pillDot = pillDot

    local pillText = Instance.new("TextButton")
    pillText.BackgroundTransparency = 1
    pillText.Position = UDim2.new(0, 30, 0, 0)
    pillText.Size = UDim2.new(1, -36, 1, 0)
    pillText.Font = FONT_B
    pillText.Text = self.title
    pillText.TextSize = 13
    pillText.TextXAlignment = Enum.TextXAlignment.Left
    pillText.TextColor3 = P.text
    pillText.ZIndex = 31
    pillText.Parent = pill
    pillText.MouseButton1Click:Connect(function()
        self:Restore()
    end)

    -- notifications ----------------------------------------------
    local notes = frame(screen, UDim2.new(0, 300, 0, 420), UDim2.new(1, -316, 1, -440), P.base, 1)
    notes.BackgroundTransparency = 1
    notes.ZIndex = 60
    notes.Visible = true
    local notesLayout = Instance.new("UIListLayout")
    notesLayout.Padding = UDim.new(0, 6)
    notesLayout.SortOrder = Enum.SortOrder.LayoutOrder
    notesLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
    notesLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
    notesLayout.Parent = notes
    self.notes = notes

    -- dragging ---------------------------------------------------
    self:_makeDraggable(win, top)
    self:_makeDraggable(pill, pill)

    -- open animation ---------------------------------------------
    self.targetSize = self.size
    win.Size = UDim2.new(0, self.size.X.Offset - 26, 0, self.size.Y.Offset - 26)
    win.BackgroundTransparency = 0.6
    tween(win, 0.28, { Size = self.size, BackgroundTransparency = 0.02 }, Enum.EasingStyle.Quint)
    tween(glow, 0.28, { BackgroundTransparency = 0.55 }, Enum.EasingStyle.Quint)

    -- liquid drift ------------------------------------------------
    self:_animate()

    -- toggle keybind (RightShift by default, app can change it)
    self.toggleKey = Enum.KeyCode.RightShift
    self:_bindToggle()
end

-- slow gradient drift + breathing accent: the "liquid" in liquid blue
function UI:_animate()
    local t = 0
    local conn = RunService.RenderStepped:Connect(function(dt)
        if self.unloaded then return end
        t = t + dt

        local drift = (math.sin(t * 0.35) * 0.5 + 0.5)
        if self.bgGrad then self.bgGrad.Rotation = 100 + drift * 60 end
        if self.topGrad then self.topGrad.Rotation = -20 + drift * 40 end

        local pulse = 0.5 + 0.5 * math.sin(t * 1.6)
        if self.dot then self.dot.BackgroundTransparency = 0.15 + pulse * 0.35 end
        if self.glow then
            self.glow.BackgroundTransparency = 0.62 - pulse * 0.08
            -- the halo is a sibling of the window so it never gets clipped
            local parentAbs = self.glow.Parent and self.glow.Parent.AbsolutePosition or Vector2.new(0, 0)
            local abs = self.frame.AbsolutePosition
            self.glow.Position = UDim2.new(0, abs.X - parentAbs.X - 14, 0, abs.Y - parentAbs.Y - 14)
        end
        if self.pillDot and self.pill.Visible then
            self.pillDot.BackgroundTransparency = 0.15 + pulse * 0.3
        end
    end)
    self:_track(conn)
end

function UI:_makeDraggable(target, handle)
    local dragging = false
    local startMouse, startX, startY
    local viewport = function()
        local cam = workspace.CurrentCamera
        return cam and cam.ViewportSize or Vector2.new(1280, 720)
    end

    handle.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
            and input.UserInputType ~= Enum.UserInputType.Touch then return end

        local parentAbs = target.Parent and target.Parent.AbsolutePosition or Vector2.new(0, 0)
        local abs = target.AbsolutePosition

        -- switch to top-left anchoring once, so mouse deltas map 1:1
        target.AnchorPoint = Vector2.new(0, 0)
        target.Position = UDim2.new(0, abs.X - parentAbs.X, 0, abs.Y - parentAbs.Y)
        if target == self.frame then
            self.dragAnchor = true
        end

        dragging = true
        startMouse = input.Position
        startX = abs.X - parentAbs.X
        startY = abs.Y - parentAbs.Y
    end)

    local moved = UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
            and input.UserInputType ~= Enum.UserInputType.Touch then return end

        local vp = viewport()
        local delta = input.Position - startMouse
        local w, h = target.AbsoluteSize.X, target.AbsoluteSize.Y

        local x = math.clamp(startX + delta.X, -w + 80, vp.X - 80)
        local y = math.clamp(startY + delta.Y, -4, vp.Y - 44)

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

-- run a widget callback on a tracked thread, so unload can stop loops
function UI:run(fn, ...)
    local args = { ... }
    local noctis = type(getgenv) == "function" and getgenv().NoctisHub or nil

    local function call()
        local ok, err = pcall(fn, table.unpack(args))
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
    self.frame.Visible = false
    self.glow.Visible = false
    self.pill.Visible = true
    self.pill.Size = UDim2.new(0, 20, 0, 38)
    tween(self.pill, 0.22, { Size = UDim2.new(0, 168, 0, 38) }, Enum.EasingStyle.Back)
    self.minimized = true
end

function UI:Restore()
    if self.unloaded then return end
    self.pill.Visible = false
    self.frame.Visible = true
    self.glow.Visible = true
    self.minimized = false
end

----------------------------------------------------------------
-- notifications
----------------------------------------------------------------

function UI:Notify(title, text, kind)
    if self.unloaded then return end

    kind = kind or "info"
    local color = kind == "error" and P.bad or (kind == "success" and P.ok or (kind == "warn" and P.warn or P.accent))

    local card = frame(self.notes, UDim2.new(1, 0, 0, 58), UDim2.new(0, 0, 0, 0), P.card, 0.06)
    card.ZIndex = 61
    corner(card, 10)
    local cardStroke = stroke(card, color, 0.5, 1)

    local barLeft = frame(card, UDim2.new(0, 3, 1, -14), UDim2.new(0, 0, 0, 7), color, 0)
    barLeft.ZIndex = 62
    corner(barLeft, 2)

    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.Position = UDim2.new(0, 12, 0, 8)
    t.Size = UDim2.new(1, -24, 0, 16)
    t.Font = FONT_B
    t.TextSize = 12
    t.TextColor3 = color
    t.TextXAlignment = Enum.TextXAlignment.Left
    t.TextTruncate = Enum.TextTruncate.AtEnd
    t.Text = tostring(title or "Notice")
    t.ZIndex = 62
    t.Parent = card

    local d = Instance.new("TextLabel")
    d.BackgroundTransparency = 1
    d.Position = UDim2.new(0, 12, 0, 26)
    d.Size = UDim2.new(1, -24, 0, 26)
    d.Font = FONT
    d.TextSize = 11
    d.TextColor3 = P.dim
    d.TextWrapped = true
    d.TextYAlignment = Enum.TextYAlignment.Top
    d.TextXAlignment = Enum.TextXAlignment.Left
    d.Text = tostring(text or "")
    d.ZIndex = 62
    d.Parent = card

    card.LayoutOrder = #self.notifies + 1
    table.insert(self.notifies, card)

    card.BackgroundTransparency = 1
    tween(card, 0.22, { BackgroundTransparency = 0.06 })

    task.delay(4.5, function()
        if card and card.Parent then
            tween(card, 0.25, { BackgroundTransparency = 1 })
            tween(cardStroke, 0.25, { Transparency = 1 })
            tween(t, 0.2, { TextTransparency = 1 })
            tween(d, 0.2, { TextTransparency = 1 })
            task.delay(0.3, function()
                if card then card:Destroy() end
            end)
        end
    end)

    return card
end

----------------------------------------------------------------
-- tabs
----------------------------------------------------------------

local Tab = {}

function UI:Tab(name)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, 0, 0, 32)
    btn.BackgroundColor3 = P.card
    btn.BackgroundTransparency = 1
    btn.BorderSizePixel = 0
    btn.Text = ""
    btn.AutoButtonColor = false
    btn.ZIndex = 5
    btn.Parent = self.nav
    corner(btn, 8)

    local bar = frame(btn, UDim2.new(0, 3, 0, 0), UDim2.new(0, 0, 0.5, 0), P.accent, 0)
    bar.AnchorPoint = Vector2.new(0, 0.5)
    bar.ZIndex = 7
    corner(bar, 2)
    gradient(bar, ColorSequence.new(P.accent, P.accent2), 90)

    local t = label(btn, name, 13, P.dim, FONT_M, Enum.TextXAlignment.Left)
    t.Position = UDim2.new(0, 14, 0, 0)
    t.Size = UDim2.new(1, -22, 1, 0)
    t.ZIndex = 6

    local page = frame(self.content, UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), P.panel, 1)
    page.Visible = false
    page.ZIndex = 3

    local scroll = Instance.new("ScrollingFrame")
    scroll.Size = UDim2.new(1, 0, 1, 0)
    scroll.BackgroundTransparency = 1
    scroll.BorderSizePixel = 0
    scroll.ScrollBarThickness = 3
    scroll.ScrollBarImageColor3 = P.accent
    scroll.ScrollBarImageTransparency = 0.4
    scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
    scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    scroll.ScrollingDirection = Enum.ScrollingDirection.Y
    scroll.ZIndex = 3
    scroll.Parent = page
    padding(scroll, 12, 12)
    listLayout(scroll, 8, Enum.HorizontalAlignment.Left)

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

    btn.LayoutOrder = tab.order

    btn.MouseEnter:Connect(function()
        if self.activeTab ~= tab then
            tween(btn, 0.12, { BackgroundTransparency = 0.85 })
            tweenColor(t, 0.12, "TextColor3", P.text)
        end
    end)
    btn.MouseLeave:Connect(function()
        if self.activeTab ~= tab then
            tween(btn, 0.12, { BackgroundTransparency = 1 })
            tweenColor(t, 0.12, "TextColor3", P.dim)
        end
    end)
    btn.MouseButton1Click:Connect(function()
        self:Select(tab)
    end)

    table.insert(self.tabs, tab)

    setmetatable(tab, { __index = Tab })

    if #self.tabs == 1 then
        self:Select(tab)
    end

    return tab
end

function Tab:Section(title)
    return UI:Section(self, title)
end

function UI:Select(tab)
    if not tab or self.unloaded then return end
    self.activeTab = tab

    for _, other in ipairs(self.tabs) do
        local on = other == tab
        other.page.Visible = on
        tween(other.button, 0.15, { BackgroundTransparency = on and 0.78 or 1 })
        tweenColor(other.label, 0.15, "TextColor3", on and P.text or P.dim)
        tween(other.bar, 0.18, { Size = UDim2.new(0, 3, 0, on and 16 or 0) })
    end

    tab.scroll.CanvasPosition = Vector2.new(0, 0)
end

----------------------------------------------------------------
-- sections + widgets
----------------------------------------------------------------

local Section = {}
Section.__index = Section

function UI:Section(tab, title)
    local sec = setmetatable({ tab = tab, widgets = {}, order = #tab.sections + 1 }, Section)
    table.insert(tab.sections, sec)

    local card = frame(tab.scroll, UDim2.new(1, 0, 0, 0), UDim2.new(0, 0, 0, 0), P.card, 0.72)
    card.ZIndex = 4
    corner(card, 12)
    stroke(card, P.line, 0.6, 1)
    card.LayoutOrder = sec.order

    local head = frame(card, UDim2.new(1, -20, 0, 24), UDim2.new(0, 10, 0, 8), P.card, 1)
    head.ZIndex = 5
    local titleLabel = label(head, string.upper(tostring(title or "Section")), 11, P.accent, FONT_B)
    titleLabel.ZIndex = 6

    local rule = frame(head, UDim2.new(1, 0, 0, 1), UDim2.new(0, 0, 1, -1), P.line, 0.62)
    rule.ZIndex = 6

    local body = frame(card, UDim2.new(1, -20, 0, 0), UDim2.new(0, 10, 0, 34), P.card, 1)
    body.ZIndex = 5
    listLayout(body, 6, Enum.HorizontalAlignment.Left)
    body.AutomaticSize = Enum.AutomaticSize.Y
    self:_grow(card, body, 44)

    sec.card = card
    sec.body = body
    sec.titleLabel = titleLabel
    return sec
end

-- keep the section card exactly as tall as its rows
function UI:_grow(card, body, offsetY)
    task.defer(function()
        local function resize()
            local h = body.AbsoluteSize.Y
            if h > 0 then
                card.Size = UDim2.new(1, 0, 0, h + (offsetY or 44))
            end
        end
        resize()
        local conn = body:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
        table.insert(live, conn)
    end)
end

-- wrap a bare frame as a section, for modules that pass the old style parent
function UI.MountSection(parent)
    local sec = setmetatable({ body = parent, widgets = {}, tab = nil }, Section)
    return sec
end

-- route a widget callback through the window's tracked runner, so a loop a
-- module starts inside a toggle dies with the unload button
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

-- plain text ------------------------------------------------
function Section:Label(text, opts)
    opts = opts or {}
    local row = frame(self.body, UDim2.new(1, 0, 0, 20), UDim2.new(0, 0, 0, 0), P.card, 1)
    self:_add(row)

    local l = label(row, tostring(text), opts.size or 12, opts.color or P.dim, opts.font or FONT)
    l.TextWrapped = opts.wrap ~= false
    l.ZIndex = 6
    return row
end

-- big headline with gradient text
function Section:Headline(text, sub)
    local row = frame(self.body, UDim2.new(1, 0, 0, sub and 54 or 34), UDim2.new(0, 0, 0, 0), P.card, 1)
    self:_add(row)

    local t = label(row, tostring(text), 22, P.text, FONT_B)
    t.Size = UDim2.new(1, 0, 0, sub and 30 or 34)
    t.ZIndex = 6
    gradient(t, ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(196, 236, 255)),
        ColorSequenceKeypoint.new(0.5, P.accent),
        ColorSequenceKeypoint.new(1, P.accent2),
    }), 0)

    if sub then
        local s = label(row, tostring(sub), 11, P.dim, FONT)
        s.Position = UDim2.new(0, 0, 0, 30)
        s.Size = UDim2.new(1, 0, 0, 16)
        s.ZIndex = 6
    end
    return row
end

-- button ----------------------------------------------------
function Section:Button(text, cb, opts)
    opts = opts or {}
    local height = opts.small and 32 or 36

    local row = Instance.new("TextButton")
    row.Size = UDim2.new(1, 0, 0, height)
    row.BackgroundColor3 = P.cardHi
    row.BackgroundTransparency = 0.45
    row.BorderSizePixel = 0
    row.Text = ""
    row.AutoButtonColor = false
    row.ZIndex = 5
    row.Parent = self.body
    corner(row, 9)
    local s = stroke(row, P.line, 0.55, 1)
    self:_add(row)

    local accentBar = frame(row, UDim2.new(0, 2, 1, -16), UDim2.new(0, 0, 0, 8), P.accent, 0.15)
    accentBar.ZIndex = 6
    corner(accentBar, 1)
    gradient(accentBar, ColorSequence.new(P.accent, P.accent2), 90)

    local t = label(row, tostring(text), 12, P.text, FONT_M)
    t.Position = UDim2.new(0, 12, 0, 0)
    t.Size = UDim2.new(1, -40, 1, 0)
    t.ZIndex = 6

    local chevron = label(row, ">", 13, P.mute, FONT_B, Enum.TextXAlignment.Right)
    chevron.Position = UDim2.new(0, 0, 0, 0)
    chevron.Size = UDim2.new(1, -12, 1, 0)
    chevron.ZIndex = 6

    local function enter()
        tween(row, 0.12, { BackgroundTransparency = 0.2 })
        tween(s, 0.12, { Transparency = 0.25, Color = opts.danger and P.bad or P.accent })
        tweenColor(t, 0.12, "TextColor3", opts.danger and P.bad or (opts.color or P.text))
        tween(chevron, 0.12, { Position = UDim2.new(0, 4, 0, 0) })
    end

    local function leave()
        tween(row, 0.12, { BackgroundTransparency = 0.45 })
        tween(s, 0.12, { Transparency = 0.55, Color = P.line })
        tweenColor(t, 0.12, "TextColor3", opts.color or P.text)
        tween(chevron, 0.12, { Position = UDim2.new(0, 0, 0, 0) })
    end

    row.MouseEnter:Connect(enter)
    row.MouseLeave:Connect(leave)

    row.MouseButton1Click:Connect(function()
        -- ripple
        local ripple = frame(row, UDim2.new(0, 10, 0, 10), UDim2.new(0.5, -5, 0.5, -5), P.accent, 0.4)
        ripple.ZIndex = 7
        corner(ripple, 5)
        tween(ripple, 0.4, { Size = UDim2.new(1, 40, 1, 40), BackgroundTransparency = 1 })
        task.delay(0.42, function()
            if ripple then ripple:Destroy() end
        end)

        if cb then
            if self.tab and self.tab.win and self.tab.win.run then
                self.tab.win:run(cb)
            else
                local ok, err = pcall(cb)
                if not ok then warn("[NoctisHub] button error: " .. tostring(err)) end
            end
        end
    end)

    return row
end

-- toggle ----------------------------------------------------
function Section:Toggle(text, default, cb)
    local row = frame(self.body, UDim2.new(1, 0, 0, 38), UDim2.new(0, 0, 0, 0), P.card, 1)
    row.ZIndex = 5
    self:_add(row)

    local click = Instance.new("TextButton")
    click.Size = UDim2.new(1, 0, 1, 0)
    click.BackgroundTransparency = 1
    click.Text = ""
    click.ZIndex = 8
    click.Parent = row

    local t = label(row, tostring(text), 12, P.text, FONT)
    t.Position = UDim2.new(0, 2, 0, 0)
    t.Size = UDim2.new(1, -56, 1, 0)
    t.ZIndex = 6

    local trackFrame = frame(row, UDim2.new(0, 38, 0, 20), UDim2.new(1, -40, 0.5, -10), P.track, 0.15)
    trackFrame.ZIndex = 6
    corner(trackFrame, 10)
    stroke(trackFrame, P.line, 0.5, 1)

    local knob = frame(trackFrame, UDim2.new(0, 14, 0, 14), UDim2.new(0, 3, 0.5, -7), Color3.fromRGB(190, 205, 224), 0)
    knob.ZIndex = 7
    corner(knob, 7)

    local state = default and true or false

    local function paint(animate)
        local secs = animate and 0.16 or 0
        if state then
            tween(trackFrame, secs, { BackgroundTransparency = 0.05 })
            tweenColor(trackFrame, secs, "BackgroundColor3", P.accent)
            tween(knob, secs, { Position = UDim2.new(1, -17, 0.5, -7), BackgroundColor3 = Color3.fromRGB(255, 255, 255) })
            if t then tweenColor(t, secs, "TextColor3", Color3.fromRGB(214, 240, 255)) end
        else
            tween(trackFrame, secs, { BackgroundTransparency = 0.15 })
            tweenColor(trackFrame, secs, "BackgroundColor3", P.track)
            tween(knob, secs, { Position = UDim2.new(0, 3, 0.5, -7), BackgroundColor3 = Color3.fromRGB(190, 205, 224) })
            if t then tweenColor(t, secs, "TextColor3", P.text) end
        end
    end

    paint(false)

    local self_ = self
    local handle = { Text = t, Row = row }

    function handle:Get()
        return state
    end

    function handle:Set(v)
        state = v and true or false
        paint(true)
        self_:_cb(cb, state)
    end

    click.MouseButton1Click:Connect(function()
        handle:Set(not state)
    end)

    -- let modules start their loops the way the old api did
    task.defer(function()
        self:_cb(cb, state)
    end)

    return handle
end

-- slider ----------------------------------------------------
function Section:Slider(text, min, max, default, cb)
    min = tonumber(min) or 0
    max = tonumber(max) or 100
    if max <= min then max = min + 1 end
    local value = math.clamp(tonumber(default) or min, min, max)
    local step = (max - min) / 100

    local row = frame(self.body, UDim2.new(1, 0, 0, 50), UDim2.new(0, 0, 0, 0), P.card, 1)
    row.ZIndex = 5
    self:_add(row)

    local head = frame(row, UDim2.new(1, 0, 0, 22), UDim2.new(0, 0, 0, 0), P.card, 1)
    head.ZIndex = 6
    local t = label(head, tostring(text), 12, P.text, FONT)
    t.Size = UDim2.new(1, -60, 1, 0)
    t.ZIndex = 7
    local val = label(head, "", 12, P.accent, FONT_M, Enum.TextXAlignment.Right)
    val.ZIndex = 7

    local trackFrame = frame(row, UDim2.new(1, -4, 0, 6), UDim2.new(0, 2, 0, 34), P.track, 0.15)
    trackFrame.ZIndex = 6
    corner(trackFrame, 3)

    local fill = frame(trackFrame, UDim2.new(0, 0, 1, 0), UDim2.new(0, 0, 0, 0), P.accent, 0)
    fill.ZIndex = 7
    corner(fill, 3)
    gradient(fill, ColorSequence.new(P.accent, P.accent2), 0)

    local knob = frame(trackFrame, UDim2.new(0, 12, 0, 12), UDim2.new(0, 0, 0.5, -6), Color3.fromRGB(255, 255, 255), 0)
    knob.ZIndex = 8
    corner(knob, 6)
    local kstroke = stroke(knob, P.accent, 0.1, 2)

    local hit = Instance.new("TextButton")
    hit.Size = UDim2.new(1, 0, 1, 0)
    hit.BackgroundTransparency = 1
    hit.Text = ""
    hit.ZIndex = 9
    hit.Parent = row

    local decimals = (max - min) <= 10 and 2 or 0
    local function fmt(v)
        if decimals == 0 then
            return string.format("%d", math.floor(v + 0.5))
        end
        return string.format("%." .. decimals .. "f", v)
    end

    local function paint()
        local alpha = (value - min) / (max - min)
        fill.Size = UDim2.new(alpha, 0, 1, 0)
        knob.Position = UDim2.new(alpha, -6, 0.5, -6)
        val.Text = fmt(value)
    end

    paint()

    local dragging = false

    local function fromX(x)
        local abs = trackFrame.AbsolutePosition.X
        local width = math.max(trackFrame.AbsoluteSize.X, 1)
        local alpha = math.clamp((x - abs) / width, 0, 1)
        local raw = min + alpha * (max - min)
        value = math.clamp(math.floor(raw / step + 0.5) * step, min, max)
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

    table.insert(live, moved)
    table.insert(live, ended)

    local self_ = self
    local handle = { Row = row }
    function handle:Get() return value end
    function handle:Set(v)
        value = math.clamp(tonumber(v) or value, min, max)
        paint()
        self_:_cb(cb, value)
    end

    return handle
end

-- textbox ---------------------------------------------------
function Section:Textbox(text, default, placeholder, cb)
    -- old signature was (text, parent, default, cb); accept both shapes
    if type(default) == "function" and cb == nil then
        cb = default
        default = ""
    end
    if type(placeholder) == "function" then
        cb = placeholder
        placeholder = ""
    end

    local row = frame(self.body, UDim2.new(1, 0, 0, 52), UDim2.new(0, 0, 0, 0), P.card, 1)
    row.ZIndex = 5
    self:_add(row)

    local t = label(row, tostring(text), 11, P.dim, FONT)
    t.Size = UDim2.new(1, 0, 0, 16)
    t.Position = UDim2.new(0, 2, 0, 0)
    t.ZIndex = 7

    local field = frame(row, UDim2.new(1, 0, 0, 28), UDim2.new(0, 0, 0, 20), P.base, 0.35)
    field.ZIndex = 6
    corner(field, 8)
    local fs = stroke(field, P.line, 0.5, 1)

    local box = Instance.new("TextBox")
    box.BackgroundTransparency = 1
    box.BorderSizePixel = 0
    box.Position = UDim2.new(0, 8, 0, 0)
    box.Size = UDim2.new(1, -16, 1, 0)
    box.Font = FONT
    box.TextSize = 12
    box.TextColor3 = P.text
    box.PlaceholderText = placeholder ~= "" and placeholder or "..."
    box.PlaceholderColor3 = P.mute
    box.Text = default ~= nil and tostring(default) or ""
    box.ClearTextOnFocus = false
    box.TextXAlignment = Enum.TextXAlignment.Left
    box.ZIndex = 7
    box.Parent = field

    box.Focused:Connect(function()
        tween(fs, 0.12, { Transparency = 0.1, Color = P.accent })
        tween(field, 0.12, { BackgroundTransparency = 0.15 })
    end)

    box.FocusLost:Connect(function()
        tween(fs, 0.12, { Transparency = 0.5, Color = P.line })
        tween(field, 0.12, { BackgroundTransparency = 0.35 })
        self:_cb(cb, box.Text)
    end)

    return box
end

-- dropdown --------------------------------------------------
function Section:Dropdown(text, options, default, cb, multi)
    options = options or {}

    local selected = {}
    if multi then
        for _, v in ipairs(type(default) == "table" and default or {}) do
            selected[tostring(v)] = true
        end
    elseif default ~= nil then
        selected[tostring(default)] = true
    end

    local row = frame(self.body, UDim2.new(1, 0, 0, 34), UDim2.new(0, 0, 0, 0), P.cardHi, 0.5)
    row.ZIndex = 5
    self:_add(row)
    corner(row, 9)
    local rs = stroke(row, P.line, 0.55, 1)

    local t = label(row, tostring(text), 12, P.text, FONT)
    t.Position = UDim2.new(0, 12, 0, 0)
    t.Size = UDim2.new(1, -60, 1, 0)
    t.ZIndex = 7

    local valueLabel = label(row, "", 11, P.accent, FONT_M, Enum.TextXAlignment.Right)
    valueLabel.Position = UDim2.new(0, 0, 0, 0)
    valueLabel.Size = UDim2.new(1, -26, 1, 0)
    valueLabel.ZIndex = 7

    local chevron = label(row, "v", 11, P.mute, FONT_B, Enum.TextXAlignment.Right)
    chevron.Size = UDim2.new(1, -10, 1, 0)
    chevron.ZIndex = 7

    local function chosen()
        local out = {}
        for _, opt in ipairs(options) do
            if selected[tostring(opt)] then
                out[#out + 1] = opt
            end
        end
        return out
    end

    local popup, popupScroll

    local function refreshLabel()
        local picked = chosen()
        if multi then
            if #picked == 0 then
                valueLabel.Text = "none"
            elseif #picked == #options then
                valueLabel.Text = "all"
            else
                valueLabel.Text = #picked .. " selected"
            end
        else
            valueLabel.Text = tostring(picked[1] or "none")
        end
    end

    refreshLabel()

    local function close()
        if popup then
            popup:Destroy()
            popup = nil
        end
    end

    local function open()
        if popup then
            close()
            return
        end

        popup = frame(self.tab.win.overlay, UDim2.new(0, 200, 0, 0), UDim2.new(0, 0, 0, 0), P.panel2, 0.02)
        popup.ZIndex = 45
        corner(popup, 10)
        stroke(popup, P.accent, 0.5, 1)

        local abs = row.AbsolutePosition
        local size = row.AbsoluteSize
        local height = math.min(#options * 26 + 8, 200)

        popup.Position = UDim2.new(0, abs.X, 0, abs.Y + size.Y + 4)
        popup.Size = UDim2.new(0, math.max(size.X, 180), 0, height)

        popupScroll = Instance.new("ScrollingFrame")
        popupScroll.Size = UDim2.new(1, -8, 1, -8)
        popupScroll.Position = UDim2.new(0, 4, 0, 4)
        popupScroll.BackgroundTransparency = 1
        popupScroll.BorderSizePixel = 0
        popupScroll.ScrollBarThickness = 2
        popupScroll.ScrollBarImageColor3 = P.accent
        popupScroll.CanvasSize = UDim2.new(0, 0, 0, #options * 26)
        popupScroll.ZIndex = 46
        popupScroll.Parent = popup
        listLayout(popupScroll, 2, Enum.HorizontalAlignment.Left)

        for i, opt in ipairs(options) do
            local name = tostring(opt)
            local item = Instance.new("TextButton")
            item.Size = UDim2.new(1, 0, 0, 24)
            item.BackgroundColor3 = P.card
            item.BackgroundTransparency = selected[name] and 0.2 or 0.7
            item.BorderSizePixel = 0
            item.Text = (multi and (selected[name] and "  [x] " or "  [ ] ") or "   ") .. name
            item.Font = FONT
            item.TextSize = 11
            item.TextXAlignment = Enum.TextXAlignment.Left
            item.TextColor3 = selected[name] and P.accent or P.text
            item.AutoButtonColor = false
            item.ZIndex = 47
            item.LayoutOrder = i
            item.Parent = popupScroll
            corner(item, 6)

            item.MouseEnter:Connect(function()
                tween(item, 0.1, { BackgroundTransparency = 0.45 })
            end)
            item.MouseLeave:Connect(function()
                tween(item, 0.1, { BackgroundTransparency = selected[name] and 0.2 or 0.7 })
            end)

            item.MouseButton1Click:Connect(function()
                if multi then
                    selected[name] = (not selected[name]) or nil
                    item.BackgroundTransparency = selected[name] and 0.2 or 0.7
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
    click.ZIndex = 9
    click.Parent = row

    click.MouseEnter:Connect(function()
        tween(rs, 0.12, { Transparency = 0.2, Color = P.accent })
        tween(row, 0.12, { BackgroundTransparency = 0.25 })
    end)
    click.MouseLeave:Connect(function()
        tween(rs, 0.12, { Transparency = 0.55, Color = P.line })
        tween(row, 0.12, { BackgroundTransparency = 0.5 })
    end)
    click.MouseButton1Click:Connect(open)

    local handle = { Row = row }
    function handle:Get() return multi and chosen() or chosen()[1] end
    function handle:Close() close() end
    table.insert(live, (function()
        -- close the popup when its row scrolls away
        return row:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
            if popup then
                local abs = row.AbsolutePosition
                popup.Position = UDim2.new(0, abs.X, 0, abs.Y + row.AbsoluteSize.Y + 4)
            end
        end)
    end)())

    return handle
end

-- keybind ---------------------------------------------------
function Section:Keybind(text, default, cb)
    local row = frame(self.body, UDim2.new(1, 0, 0, 36), UDim2.new(0, 0, 0, 0), P.card, 1)
    row.ZIndex = 5
    self:_add(row)

    local t = label(row, tostring(text), 12, P.text, FONT)
    t.Position = UDim2.new(0, 2, 0, 0)
    t.Size = UDim2.new(1, -110, 1, 0)
    t.ZIndex = 7

    local pill = Instance.new("TextButton")
    pill.Size = UDim2.new(0, 92, 0, 24)
    pill.Position = UDim2.new(1, -92, 0.5, -12)
    pill.BackgroundColor3 = P.base
    pill.BackgroundTransparency = 0.3
    pill.BorderSizePixel = 0
    pill.Font = FONT_M
    pill.TextSize = 11
    pill.TextColor3 = P.accent
    pill.Text = tostring(default or "None")
    pill.AutoButtonColor = false
    pill.ZIndex = 7
    pill.Parent = row
    corner(pill, 7)
    stroke(pill, P.line, 0.5, 1)

    local listening = false

    pill.MouseButton1Click:Connect(function()
        listening = true
        pill.Text = "press key"
        pill.TextColor3 = P.warn
    end)

    local conn = UserInputService.InputBegan:Connect(function(input, typing)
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
    end)
    table.insert(live, conn)

    return pill
end

function Section:Divider()
    local row = frame(self.body, UDim2.new(1, 0, 0, 1), UDim2.new(0, 0, 0, 0), P.line, 0.65)
    self:_add(row)
    return row
end

----------------------------------------------------------------
-- sidebar footer button (used for the unload entry)
----------------------------------------------------------------

function UI:FooterButton(text, cb, danger)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, 0, 0, 28)
    b.Position = UDim2.new(0, 0, 1, -28)
    b.BackgroundColor3 = P.card
    b.BackgroundTransparency = 0.55
    b.BorderSizePixel = 0
    b.Text = tostring(text)
    b.Font = FONT_M
    b.TextSize = 11
    b.TextColor3 = danger and P.bad or P.dim
    b.AutoButtonColor = false
    b.ZIndex = 6
    b.Parent = self.footer
    corner(b, 8)
    stroke(b, danger and P.bad or P.line, 0.6, 1)

    b.MouseEnter:Connect(function()
        tween(b, 0.12, { BackgroundTransparency = 0.35 })
        tweenColor(b, 0.12, "TextColor3", danger and P.bad or P.text)
    end)
    b.MouseLeave:Connect(function()
        tween(b, 0.12, { BackgroundTransparency = 0.55 })
        tweenColor(b, 0.12, "TextColor3", danger and P.bad or P.dim)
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
end

return UI
