--[[
    NoctisHub :: app.lua
    Assembles the actual window: Home, Player, Game, Games, Tools, Settings.

    init.lua calls this with the shared Noctis table, so everything here can
    reach the loader, the config file and the unload routine.
]]

return function(Noctis)
    local env = getgenv()
    local UI = Noctis.ui

    local Players = game:GetService("Players")
    local RunService = game:GetService("RunService")
    local UserInputService = game:GetService("UserInputService")
    local Lighting = game:GetService("Lighting")
    local GuiService = game:GetService("GuiService")
    local TeleportService = game:GetService("TeleportService")

    local LP = Players.LocalPlayer

    local app = {}
    Noctis.app = app

    local function hexToColor(hex, fallback)
        if type(hex) ~= "string" then return fallback end
        local r, g, b = hex:match("^#?(%x%x)(%x%x)(%x%x)$")
        if not r then return fallback end
        return Color3.fromRGB(tonumber(r, 16), tonumber(g, 16), tonumber(b, 16))
    end

    local function colorToHex(c)
        if not c or c.R == nil then return nil end
        return string.format("#%02X%02X%02X",
            math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
    end

    local win = UI.new({
        title = "NoctisHub",
        version = Noctis.version,
        theme = Noctis.getconfig("ui_theme") or "Azure",
        accent = hexToColor(Noctis.getconfig("ui_accent")),
        text = hexToColor(Noctis.getconfig("ui_text")),
        scale = Noctis.getconfig("ui_scale"),
    })
    Noctis.win = win

    -- where the window was left survives a rejoin (the pill too)
    win.onDrop = function(which, position)
        if not position or not position.X then return end
        Noctis.setconfig(which == "pill" and "pill_pos" or "ui_pos", {
            x = math.floor(position.X.Offset),
            y = math.floor(position.Y.Offset),
        })
    end

    local savedPos = Noctis.getconfig("ui_pos")
    if type(savedPos) == "table" and tonumber(savedPos.x) and tonumber(savedPos.y) then
        pcall(function()
            win.frame.Position = UDim2.new(0, math.floor(savedPos.x), 0, math.floor(savedPos.y))
        end)
    end

    -- no unload button: the X in the header is the one way out and it unloads
    -- the whole hub. The sidebar footer is just the version stamp.
    local touchLayout = win.TouchLayout and win:TouchLayout() or false
    if win.footer and not touchLayout then
        local footerNote = Instance.new("TextLabel")
        footerNote.BackgroundTransparency = 1
        footerNote.AnchorPoint = Vector2.new(0, 1)
        footerNote.Size = UDim2.new(1, 0, 0, 14)
        footerNote.Position = UDim2.new(0, 0, 1, 0)
        footerNote.Font = Enum.Font.Gotham
        footerNote.TextSize = 10
        footerNote.TextColor3 = UI.palette.mute
        footerNote.TextXAlignment = Enum.TextXAlignment.Center
        footerNote.Text = "v" .. tostring(Noctis.version) .. "  /  " .. tostring(game.PlaceId)
        footerNote.ZIndex = 6
        footerNote.Parent = win.footer
    end

    win.onClose = function()
        Noctis.unload()
    end

    function app.notify(title, text, kind)
        win:Notify(title, text, kind)
    end

    ------------------------------------------------------------------
    -- character helpers
    ------------------------------------------------------------------

    local function char() return LP.Character end
    local function hum()
        local c = char()
        return c and c:FindFirstChildOfClass("Humanoid")
    end
    local function root()
        local c = char()
        return c and c:FindFirstChild("HumanoidRootPart")
    end

    ------------------------------------------------------------------
    -- home
    ------------------------------------------------------------------

    local home = win:Tab("Home")
    local hero = home:Section("Welcome")
    hero:Headline("NoctisHub", "blue build " .. tostring(Noctis.version))
    hero:Label("Executor: " .. tostring(Noctis.executor))
    hero:Label("Server place id: " .. tostring(game.PlaceId))
    hero:Label("Game modules: " .. tostring(Noctis.gameCount or 0) .. " supported")

    local actions = home:Section("Quick actions")
    actions:Button("Copy place id", function()
        pcall(setclipboard, tostring(game.PlaceId))
        app.notify("Copied", "Place id " .. tostring(game.PlaceId), "success")
    end)
    actions:Button("Rejoin this server", function()
        pcall(function()
            TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LP)
        end)
    end)
    actions:Button("Copy job id", function()
        pcall(setclipboard, tostring(game.JobId))
        app.notify("Copied", "Job id copied to clipboard", "success")
    end)
    actions:Button("Open the game list", function()
        app.openGames()
    end)

    local about = home:Section("About")
    about:Label("NoctisHub is a closed hub: only the developer adds game modules.", { size = 11 })
    about:Label("Every game module ships inside src/games and is listed in src/games.json.", { size = 11 })
    about:Label("GUI, dumper and utilities are written in-house, no borrowed ui assets.", { size = 11 })
    about:Label("Based on BrainrotPolice by esore/vaehz (Apache-2.0).", { size = 10, color = UI.palette.mute })

    ------------------------------------------------------------------
    -- player / universal features
    ------------------------------------------------------------------

    local player = win:Tab("Player")
    local move = player:Section("Movement")

    -- every setting on this tab is stored the moment it changes - including the
    -- "off" state - and the widget starts from the stored value, so a rejoin
    -- comes back exactly where the last session ended
    local function saved(key, fallback)
        local value = Noctis.getconfig(key)
        if value == nil then return fallback end
        return value
    end

    local flySpeed = saved("fly_speed", 90)
    local flyPos, flyGyro, flyConn

    local function stopFly()
        if flyConn then
            pcall(function() flyConn:Disconnect() end)
            flyConn = nil
        end
        for _, part in ipairs({ flyPos, flyGyro }) do
            if part then pcall(function() part:Destroy() end) end
        end
        flyPos, flyGyro = nil, nil
        local h = hum()
        if h then pcall(function() h.PlatformStand = false end) end
    end

    local function startFly()
        local r = root()
        if not r then return end
        stopFly()

        flyPos = Instance.new("BodyPosition")
        flyPos.Name = "NoctisFlyPos"
        flyPos.MaxForce = Vector3.new(9e9, 9e9, 9e9)
        flyPos.P = 9e4
        flyPos.D = 1000
        flyPos.Position = r.Position
        flyPos.Parent = r

        flyGyro = Instance.new("BodyGyro")
        flyGyro.Name = "NoctisFlyGyro"
        flyGyro.MaxTorque = Vector3.new(9e9, 9e9, 9e9)
        flyGyro.P = 9e4
        flyGyro.CFrame = r.CFrame
        flyGyro.Parent = r

        flyConn = RunService.RenderStepped:Connect(function(dt)
            if not env.noctisFly then return end
            local rr = root()
            local cam = workspace.CurrentCamera
            if not rr or not cam or not flyPos or not flyGyro then return end

            if flyPos.Parent ~= rr then
                startFly()
                return
            end

            local dir = Vector3.new(0, 0, 0)
            local look = cam.CFrame.LookVector
            local right = cam.CFrame.RightVector

            if UserInputService:IsKeyDown(Enum.KeyCode.W) then dir = dir + look end
            if UserInputService:IsKeyDown(Enum.KeyCode.S) then dir = dir - look end
            if UserInputService:IsKeyDown(Enum.KeyCode.D) then dir = dir + right end
            if UserInputService:IsKeyDown(Enum.KeyCode.A) then dir = dir - right end
            if UserInputService:IsKeyDown(Enum.KeyCode.Space) then dir = dir + Vector3.new(0, 1, 0) end
            if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) then dir = dir - Vector3.new(0, 1, 0) end

            if dir.Magnitude > 0 then
                flyPos.Position = rr.Position + dir.Unit * flySpeed * dt * 10
            else
                flyPos.Position = rr.Position
            end
            flyGyro.CFrame = cam.CFrame
        end)
        Noctis.track(flyConn)
    end

    move:Toggle("Flight (WASD + Space / LeftCtrl)", saved("flight", false), function(on)
        env.noctisFly = on
        Noctis.setconfig("flight", on)
        if on then
            startFly()
            Noctis.track(LP.CharacterAdded:Connect(function()
                task.wait(0.4)
                if env.noctisFly then startFly() end
            end))
        else
            stopFly()
        end
    end)

    move:Slider("Fly speed", 20, 300, flySpeed, function(v)
        flySpeed = v
        Noctis.setconfig("fly_speed", v)
    end)

    -- noclip
    local noclipConn
    move:Toggle("Noclip", saved("noclip", false), function(on)
        env.noctisNoclip = on
        Noctis.setconfig("noclip", on)
        if on and not noclipConn then
            noclipConn = RunService.Stepped:Connect(function()
                if not env.noctisNoclip then return end
                local c = char()
                if not c then return end
                for _, part in ipairs(c:GetDescendants()) do
                    if part:IsA("BasePart") and part.CanCollide then
                        part.CanCollide = false
                    end
                end
            end)
            Noctis.track(noclipConn)
        elseif not on and noclipConn then
            pcall(function() noclipConn:Disconnect() end)
            noclipConn = nil
        end
    end)

    -- infinite jump
    local jumpConn
    move:Toggle("Infinite jump", saved("infinite_jump", false), function(on)
        env.noctisJump = on
        Noctis.setconfig("infinite_jump", on)
        if on and not jumpConn then
            jumpConn = UserInputService.JumpRequest:Connect(function()
                local h = hum()
                if env.noctisJump and h then
                    h:ChangeState(Enum.HumanoidStateType.Jumping)
                end
            end)
            Noctis.track(jumpConn)
        elseif not on and jumpConn then
            pcall(function() jumpConn:Disconnect() end)
            jumpConn = nil
        end
    end)

    local function applyWalk(value)
        local h = hum()
        if h then h.WalkSpeed = value end
    end

    env.noctisWalk = saved("walk_speed", nil)

    move:Slider("Walk speed", 8, 200, saved("walk_speed", 16), function(v)
        env.noctisWalk = v
        applyWalk(v)
        Noctis.setconfig("walk_speed", v)
    end)

    move:Slider("Jump power", 50, 300, saved("jump_power", 50), function(v)
        local h = hum()
        if h then
            h.UseJumpPower = true
            h.JumpPower = v
        end
        Noctis.setconfig("jump_power", v)
    end)

    move:Slider("Gravity", 20, 300, saved("gravity", workspace.Gravity), function(v)
        workspace.Gravity = v
        Noctis.setconfig("gravity", v)
    end)

    Noctis.track(LP.CharacterAdded:Connect(function()
        task.wait(0.6)
        if env.noctisWalk then applyWalk(env.noctisWalk) end
    end))

    -- sliders do not fire their callback when they are created, so the stored
    -- movement values are applied once by hand
    task.defer(function()
        pcall(function()
            local h = hum()
            if h then
                if env.noctisWalk then h.WalkSpeed = env.noctisWalk end

                local jump = saved("jump_power", nil)
                if jump then
                    h.UseJumpPower = true
                    h.JumpPower = jump
                end
            end

            local gravity = saved("gravity", nil)
            if gravity then workspace.Gravity = gravity end
        end)
    end)

    -- utility
    local util = player:Section("Utility")

    util:Toggle("Anti AFK", saved("anti_afk", false), function(on)
        env.noctisAfk = on
        Noctis.setconfig("anti_afk", on)
        if on then
            local vuser = game:GetService("VirtualUser")
            local conn = LP.Idled:Connect(function()
                if not env.noctisAfk then return end
                pcall(function()
                    vuser:CaptureController()
                    vuser:ClickButton2(Vector2.new(0, 0))
                end)
            end)
            Noctis.track(conn)
        end
    end)

    local lightDefaults
    util:Toggle("Fullbright", saved("fullbright", false), function(on)
        Noctis.setconfig("fullbright", on)
        if on then
            lightDefaults = lightDefaults or {
                Brightness = Lighting.Brightness,
                ClockTime = Lighting.ClockTime,
                Ambient = Lighting.Ambient,
                OutdoorAmbient = Lighting.OutdoorAmbient,
                FogEnd = Lighting.FogEnd,
            }
            Lighting.Brightness = 3
            Lighting.ClockTime = 14
            Lighting.Ambient = Color3.fromRGB(150, 150, 150)
            Lighting.OutdoorAmbient = Color3.fromRGB(150, 150, 150)
            Lighting.FogEnd = 1e6
        elseif lightDefaults then
            Lighting.Brightness = lightDefaults.Brightness
            Lighting.ClockTime = lightDefaults.ClockTime
            Lighting.Ambient = lightDefaults.Ambient
            Lighting.OutdoorAmbient = lightDefaults.OutdoorAmbient
            Lighting.FogEnd = lightDefaults.FogEnd
        end
    end)

    util:Toggle("Hide 3D world (fps boost)", saved("hide_3d", false), function(on)
        pcall(function() RunService:Set3dRenderingEnabled(not on) end)
        Noctis.setconfig("hide_3d", on)
    end)

    util:Toggle("Rejoin when kicked", saved("rejoin_on_kick", false), function(on)
        env.noctisRejoin = on
        Noctis.setconfig("rejoin_on_kick", on)
        if on then
            Noctis.track(GuiService.ErrorMessageChanged:Connect(function()
                if env.noctisRejoin then
                    pcall(function() TeleportService:Teleport(game.PlaceId, LP) end)
                end
            end))
        end
    end)

    -- teleport
    local tp = player:Section("Teleport")
    tp:Button("Teleport to spawn", function()
        local r = root()
        local spawnLocation = workspace:FindFirstChildOfClass("SpawnLocation")
        if r and spawnLocation then
            r.CFrame = spawnLocation.CFrame + Vector3.new(0, 4, 0)
        else
            app.notify("No spawn", "Could not find a SpawnLocation", "error")
        end
    end)
    local targetName = ""
    tp:Textbox("Player name", "", "exact name", function(text)
        targetName = text
    end)
    tp:Button("Teleport to player", function()
        local wanted = string.lower(targetName or "")
        for _, other in ipairs(Players:GetPlayers()) do
            if other ~= LP and string.lower(other.Name) == wanted then
                local theirChar = other.Character
                local theirRoot = theirChar and theirChar:FindFirstChild("HumanoidRootPart")
                local myRoot = root()
                if theirRoot and myRoot then
                    myRoot.CFrame = theirRoot.CFrame + Vector3.new(0, 3, 0)
                    app.notify("Teleported", "Moved next to " .. other.Name, "success")
                else
                    app.notify("No character", other.Name .. " has no character loaded", "warn")
                end
                return
            end
        end
        app.notify("Not found", "No player named '" .. tostring(targetName) .. "'", "error")
    end)
    tp:Button("Copy my position", function()
        local r = root()
        if r then
            pcall(setclipboard, tostring(r.Position))
            app.notify("Copied", "Position copied to clipboard", "success")
        end
    end)

    ------------------------------------------------------------------
    -- game tab
    ------------------------------------------------------------------

    local gameTab = win:Tab("Game")
    app.gameTab = gameTab

    local place = tostring(game.PlaceId)
    local entry = Noctis.gamesById and Noctis.gamesById[place]
    local gameHeader = gameTab:Section(entry and entry.name or "This place")

    if entry then
        gameHeader:Label("Module loaded from src/games/" .. place .. ".lua", { size = 11 })
        task.defer(function()
            local ok, err = Noctis.loadGameModule(gameHeader, place)
            if not ok then
                gameHeader:Label("Module failed: " .. tostring(err), { size = 11, color = UI.palette.bad })
            end
        end)
    else
        gameHeader:Label("No module for this place yet.", { size = 12, color = UI.palette.dim })
        gameHeader:Label("Player, Tools and Settings work everywhere. Only game features are place specific.", { size = 11 })
        gameHeader:Button("See every supported game", function() app.openGames() end)
    end

    ------------------------------------------------------------------
    -- games list
    ------------------------------------------------------------------

    local gamesTab = win:Tab("Games")
    local searchSec = gamesTab:Section("Search")
    local listSec = gamesTab:Section("Supported games")
    local listBody = listSec

    local searchValue = ""

    local function renderGames()
        -- only the result rows are rebuilt, the search field lives in its own card
        for _, row in ipairs(listBody.widgets) do
            if row and row.Destroy then pcall(function() row:Destroy() end) end
        end
        listBody.widgets = {}

        local shown = 0
        for _, g in ipairs(Noctis.manifest or {}) do
            local okFilter = searchValue == ""
                or string.find(string.lower(tostring(g.name)), searchValue, 1, true)
                or string.find(tostring(g.id), searchValue, 1, true)
            if okFilter then
                shown = shown + 1
                local row = listBody:Button(tostring(g.name) .. "   [" .. tostring(g.id) .. "]", function()
                    if tostring(g.id) == place then
                        app.notify("Already here", "You are in this game", "info")
                        return
                    end
                    local launched = pcall(function()
                        game:GetService("ExperienceService"):LaunchExperience({ placeId = tonumber(g.id) })
                    end)
                    if not launched then
                        pcall(function() TeleportService:Teleport(tonumber(g.id), LP) end)
                    end
                end, { small = true })
                row.LayoutOrder = shown
            end
        end

        if shown == 0 then
            listBody:Label("Nothing matches that search.", { size = 11 })
        end
    end

    searchSec:Textbox("Search", "", "game name or place id", function(text)
        searchValue = string.lower(text or "")
        renderGames()
    end)

    function app.openGames()
        win:Select(gamesTab)
    end

    function app.addGame(parent, name, state, cb)
        if parent and parent.Button then
            return parent:Button(tostring(name), cb)
        end
    end

    function app.searchbar(parent, onChange)
        if parent and parent.Textbox then
            return parent:Textbox("Search", "", "filter", onChange)
        end
    end

    ------------------------------------------------------------------
    -- tools (dumper)
    ------------------------------------------------------------------

    local toolsTab = win:Tab("Tools")
    local dumpSec = toolsTab:Section("Dumper")

    dumpSec:Label("Scans the running game and writes the report to NoctisHub/dumps.", { size = 12 })
    dumpSec:Label("Quick gives you a fast overview, Everything gives you the full instance tree.", { size = 11 })

    local function contains(list, value)
        for _, entry in ipairs(list or {}) do
            if entry == value then return true end
        end
        return false
    end

    -- kept lazy on purpose: the dumper is only fetched when the Tools tab needs
    -- it, so one slow request cannot hold up the boot
    local modeNames = { "Quick", "Standard", "Full", "Everything" }
    local modeHints = {
        Quick = "counts, remotes and prompts - fast, for writing a module",
        Standard = "adds the workspace tree, tools, players and your values",
        Full = "adds ReplicatedStorage, scripts, guis, clicks and services",
        Everything = "unlimited depth, attributes everywhere, lighting",
    }
    do
        local cached = Noctis.dumper
        if cached and cached.modeList then
            modeNames = cached.modeList()
            modeHints = {}
            for _, entry in ipairs(cached.modes or {}) do
                modeHints[entry.name] = entry.desc
            end
        end
    end

    local mode = Noctis.getconfig("dump_mode") or "Standard"
    if not contains(modeNames, mode) then mode = "Standard" end

    local overrides = Noctis.getconfig("dump_overrides")
    if type(overrides) ~= "table" then overrides = {} end

    local SECTION_INFO = {
        { key = "workspace", label = "Workspace tree" },
        { key = "replicated", label = "ReplicatedStorage" },
        { key = "scripts", label = "Scripts" },
        { key = "gui", label = "PlayerGui" },
        { key = "services", label = "Service tree" },
        { key = "players", label = "Players" },
        { key = "values", label = "Your values" },
        { key = "tools", label = "Tools" },
        { key = "clicks", label = "Click detectors" },
        { key = "lighting", label = "Lighting" },
        { key = "attributes", label = "Attributes" },
    }

    local fallbackSections = {
        Quick = { remotes = true, prompts = true },
        Standard = { remotes = true, prompts = true, workspace = true, players = true, values = true, tools = true },
        Full = {
            remotes = true, prompts = true, workspace = true, replicated = true, players = true,
            values = true, tools = true, scripts = true, gui = true, services = true, clicks = true,
        },
        Everything = {
            remotes = true, prompts = true, workspace = true, replicated = true, players = true,
            values = true, tools = true, scripts = true, gui = true, services = true, clicks = true,
            lighting = true, attributes = true,
        },
    }

    local function baseSections(m)
        local mod = Noctis.dumper
        if mod and mod.defaults then
            local ok, sections = pcall(mod.defaults, m)
            if ok and type(sections) == "table" and sections.remotes ~= nil then
                return sections
            end
        end
        return fallbackSections[m] or fallbackSections.Standard
    end

    local modeNote = dumpSec:Note("mode: " .. (modeHints[mode] or mode), { size = 11 })

    local toggles = {}
    local function syncToggles()
        local base = baseSections(mode)
        for _, info in ipairs(SECTION_INFO) do
            local handle = toggles[info.key]
            if handle then
                local value = overrides[info.key]
                if value == nil then value = base[info.key] == true end
                handle:Set(value, true)
            end
        end
    end

    dumpSec:Dropdown("Mode", modeNames, mode, function(value)
        mode = value
        overrides = {}
        Noctis.setconfig("dump_mode", mode)
        Noctis.setconfig("dump_overrides", overrides)
        local mod = Noctis.dumper
        local hint = (mod and mod.describe and mod.describe(mode)) or modeHints[mode] or mode
        modeNote.Text = "mode: " .. hint
        syncToggles()
    end)

    local status = dumpSec:Note("no dump yet", { size = 11 })

    local toggleSec = toolsTab:Section("Dump sections")
    toggleSec:Label("These follow the mode. Flip one and it stays flipped for that mode.", { size = 11 })

    for _, info in ipairs(SECTION_INFO) do
        local key = info.key
        local base = baseSections(mode)
        local initial = overrides[key]
        if initial == nil then initial = base[key] == true end

        toggles[key] = toggleSec:Toggle(info.label, initial, function(value)
            if value == (baseSections(mode)[key] == true) then
                overrides[key] = nil
            else
                overrides[key] = value
            end
            Noctis.setconfig("dump_overrides", overrides)
        end)
    end

    local actionSec = toolsTab:Section("Run")

    actionSec:Button("Dump this game", function()
        local mod = Noctis.loadDumper()
        if not mod then
            app.notify("Dumper missing", "Could not load dumper.lua", "error")
            return
        end

        local sections = {}
        for _, info in ipairs(SECTION_INFO) do
            if overrides[info.key] ~= nil then
                sections[info.key] = overrides[info.key]
            end
        end

        status.Text = "scanning with " .. mode .. " ..."
        app.notify("Dump started", mode .. " scan running", "info")

        task.spawn(function()
            local ok, text, info = pcall(mod.run, {
                mode = mode,
                sections = sections,
                version = tostring(Noctis.version or ""),
            })

            if not ok then
                status.Text = "failed: " .. tostring(text)
                app.notify("Dump failed", tostring(text), "error")
                return
            end

            local path = "NoctisHub/dumps/" .. place .. ".txt"
            pcall(function()
                if not isfolder("NoctisHub/dumps") then makefolder("NoctisHub/dumps") end
                writefile(path, text)
            end)
            pcall(setclipboard, text)

            print(string.format(
                "[NoctisHub] dump (%s): %d lines | %d instances | %d remotes | %d prompts | %d ms",
                mode, info.lines, info.instances, info.remotes, info.prompts, info.ms
            ))
            print("[NoctisHub] saved to " .. path .. " and copied to clipboard")

            status.Text = string.format(
                "%s: %d lines, %d instances, %d remotes, %d prompts%s - saved and copied",
                mode, info.lines, info.instances, info.remotes, info.prompts,
                info.truncated and " (capped)" or ""
            )
            app.notify("Dump ready", string.format("%d lines, %d remotes", info.lines, info.remotes), "success")
        end)
    end)

    actionSec:Button("Copy path under mouse", function()
        local mouse = UserInputService:GetMouseLocation()
        local cam = workspace.CurrentCamera
        if not cam then
            app.notify("No camera", "workspace.CurrentCamera is nil", "warn")
            return
        end

        local ray = cam:ViewportPointToRay(mouse.X, mouse.Y)
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = { LP.Character }

        local result = workspace:Raycast(ray.Origin, ray.Direction * 500, params)
        if result and result.Instance then
            pcall(setclipboard, result.Instance:GetFullName())
            app.notify("Copied", result.Instance:GetFullName(), "success")
        else
            app.notify("Nothing there", "No part under the cursor", "warn")
        end
    end)

    ------------------------------------------------------------------
    -- settings
    ------------------------------------------------------------------

    local settings = win:Tab("Settings")

    ------------------------------------------------------------------
    -- appearance: one hue for everything, pickable
    ------------------------------------------------------------------

    local lookSec = settings:Section("Appearance")
    lookSec:Label("The window is built from a single hue - no white, no black - and you choose that hue below.", { size = 11, wrap = true })

    local themeNames = (UI.themeNames and UI.themeNames()) or { "Azure", "Ocean", "Indigo", "Ice" }
    local presets = (UI.presets and UI.presets()) or {}

    local themeName = Noctis.getconfig("ui_theme") or "Azure"
    if not presets[themeName] then themeName = "Azure" end

    local accentColor = hexToColor(Noctis.getconfig("ui_accent"), presets[themeName] or Color3.fromRGB(64, 158, 255))
    local textColor = hexToColor(Noctis.getconfig("ui_text"))
    if textColor and type(UI.readableText) == "function" then
        textColor = UI.readableText(textColor, UI.palette.card)
    end

    local themePicker, accentPicker, textPicker

    themePicker = lookSec:Dropdown("Preset", themeNames, themeName, function(value)
        themeName = value
        local preset = presets[value]
        if preset and accentPicker then
            accentColor = preset
            accentPicker:Set(preset, true)
        end
        Noctis.setconfig("ui_theme", value)
        Noctis.setconfig("ui_accent", "")
        app.notify("Preset selected", value .. " - Apply to reload", "info")
    end)

    -- the picker fires on every pixel of a drag, so writes are batched instead
    -- of hammering Config.json
    local pending, flushQueued = {}, false
    local function remember(key, value)
        pending[key] = value
        if flushQueued then return end
        flushQueued = true
        task.delay(0.4, function()
            flushQueued = false
            for k, v in pairs(pending) do
                pending[k] = nil
                Noctis.setconfig(k, v)
            end
        end)
    end

    accentPicker = lookSec:ColorPicker("GUI colour", accentColor, function(c)
        accentColor = c
        remember("ui_accent", colorToHex(c) or "")
    end)

    textPicker = lookSec:ColorPicker("Text colour", textColor or (UI.palette and UI.palette.text), function(c)
        -- never store a colour that would make the labels disappear
        if type(UI.readableText) == "function" then
            local fixed = UI.readableText(c, UI.palette.card)
            if fixed and fixed ~= c then
                c = fixed
                if textPicker then textPicker:Set(fixed, true) end
            end
        end
        textColor = c
        remember("ui_text", colorToHex(c) or "")
    end)

    lookSec:Note("Dark picks for the text are lifted until they stay readable on the cards.", { size = 11 })

    lookSec:Button("Apply colours and reload", function()
        Noctis.setconfig("ui_theme", themeName)
        if accentColor then Noctis.setconfig("ui_accent", colorToHex(accentColor)) end
        if textColor then Noctis.setconfig("ui_text", colorToHex(textColor)) end
        app.notify("Applying", "NoctisHub restarts with your colours", "success")
        if type(Noctis.reload) == "function" then
            task.delay(0.25, function() Noctis.reload() end)
        end
    end)

    lookSec:Button("Reset to the default blue", function()
        Noctis.setconfig("ui_theme", "Azure")
        Noctis.setconfig("ui_accent", "")
        Noctis.setconfig("ui_text", "")
        app.notify("Reset", "Default blue restored, reloading", "success")
        if type(Noctis.reload) == "function" then
            task.delay(0.25, function() Noctis.reload() end)
        end
    end)

    local uiSec = settings:Section("Interface")

    -- guard the v2-only window methods so an older cached ui.lua cannot kill
    -- the whole window (it would only lose the scale control)
    if type(win.GetScale) == "function" and type(win.SetScale) == "function" then
        uiSec:Slider("UI scale", 0.55, 1.6, win:GetScale(), function(value)
            local rounded = math.floor(value * 100 + 0.5) / 100
            win:SetScale(rounded)
            Noctis.setconfig("ui_scale", rounded)
        end)

        uiSec:Button("Auto-fit to this screen", function()
            Noctis.setconfig("ui_scale", nil)
            win.autoScale = true
            win:RefreshScale()
            app.notify("Auto-fit", "Scale follows this screen again (" ..
                string.format("%.2f", win:GetScale()) .. ")", "success")
        end)

        uiSec:Note((win.IsTouch and win:IsTouch())
            and "Touch layout: the window fills the screen and tabs scroll sideways."
            or "Desktop layout: the sidebar window scales with the viewport.",
            { size = 11 })
    end

    uiSec:Button("Reload UI", function()
        if type(Noctis.reload) ~= "function" then
            app.notify("No reload", "Re-run the loadstring instead", "warn")
            return
        end
        app.notify("Reloading", "NoctisHub restarts in a moment", "info")
        task.delay(0.2, function()
            Noctis.reload()
        end)
    end)

    uiSec:Keybind("Menu key", Enum.KeyCode.RightShift, function(key)
        if key then
            win:SetToggleKey(key)
            Noctis.setconfig("menu_key", key.Name)
            app.notify("Keybind set", "Press " .. key.Name .. " to hide/show NoctisHub", "info")
        end
    end)
    uiSec:Button("Minimize to the pill", function()
        win:Minimize()
    end)

    local sessionSec = settings:Section("Session")
    sessionSec:Toggle("Stay loaded after teleporting", Noctis.getconfig("persist") or false, function(on)
        Noctis.setPersist(on)
        Noctis.setconfig("persist", on)
        app.notify(on and "Persistent" or "Not persistent",
            on and "NoctisHub will re-run itself after a teleport" or "Teleport re-run disabled", "info")
    end)

    sessionSec:Label("Closing the window with the X removes every thread, every connection and the auto-execute entry. Nothing stays blocked - running the loader again brings it straight back.", { size = 11, wrap = true })

    sessionSec:Button("Reset saved settings", function()
        Noctis.resetConfig()
        app.notify("Reset", "Settings cleared, rejoin to start fresh", "success")
    end)

    local aboutSec = settings:Section("Build")
    aboutSec:Label("NoctisHub " .. tostring(Noctis.version), { size = 11 })
    aboutSec:Label("Loader: " .. tostring(Noctis.src), { size = 10, color = UI.palette.mute })
    aboutSec:Label("UI and dumper: in-house, no third party assets.", { size = 10, color = UI.palette.mute })

    ------------------------------------------------------------------
    -- first paint
    ------------------------------------------------------------------

    renderGames()

    if entry then
        app.notify("NoctisHub", "Loaded " .. tostring(entry.name), "success")
    else
        app.notify("NoctisHub", "No module for this place, tools still work", "warn")
        app.openGames()
    end

    return app
end
