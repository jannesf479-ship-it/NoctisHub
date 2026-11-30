--[[
    NoctisHub :: init.lua
    Loader, shared state and the unload routine.

    loadstring(game:HttpGet("https://raw.githubusercontent.com/jannesf479-ship-it/NoctisHub/main/src/init.lua"))()

    Design notes
      * everything lives under getgenv().NoctisHub so re-executing the script
        tears the old session down instead of stacking a second gui
      * every connection, thread and global we create is registered, which is
        what makes the unload button actually remove the script
      * unloading also blocks the auto-execute copy for this place, so a
        per-place flag file keeps it from coming back on rejoin
]]

local VERSION = "1.1.1"
local NAME = "NoctisHub"
local SRC = "https://raw.githubusercontent.com/jannesf479-ship-it/NoctisHub/main/src/"
local CONFIG_PATH = "NoctisHub/Config.json"
local BLOCK_PATH = "NoctisHub/blocked_" .. tostring(game.PlaceId) .. ".flag"

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local env = getgenv()

-- tear down a previous session (re-execute without rejoining)
if type(env.NoctisHub) == "table" and type(env.NoctisHub.unload) == "function" then
    pcall(env.NoctisHub.unload, { quiet = true, block = false })
end

if type(isfolder) == "function" and not isfolder(NAME) then
    pcall(makefolder, NAME)
end

----------------------------------------------------------------
-- boot notices: a failed or blocked start must never be silent
----------------------------------------------------------------

local function noticeParent()
    local screen = Instance.new("ScreenGui")
    screen.Name = NAME .. "Notice"
    screen.ResetOnSpawn = false
    screen.IgnoreGuiInset = true
    screen.DisplayOrder = 2000000000

    local attached = pcall(function() screen.Parent = game:GetService("CoreGui") end)
    if not attached then
        attached = pcall(function()
            screen.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
        end)
    end
    if not attached then
        pcall(function() screen:Destroy() end)
        return nil, nil
    end
    return screen, screen
end

local function noticePanel(title, body, actions)
    local screen = noticeParent()
    if not screen then return nil end

    local frame = Instance.new("Frame")
    frame.Size = UDim2.fromOffset(450, 236)
    frame.Position = UDim2.new(0.5, -225, 0.5, -118)
    frame.BackgroundColor3 = Color3.fromRGB(24, 34, 50)
    frame.BorderSizePixel = 0
    frame.ZIndex = 5
    frame.Parent = screen

    local round = Instance.new("UICorner")
    round.CornerRadius = UDim.new(0, 12)
    round.Parent = frame

    local edge = Instance.new("UIStroke")
    edge.Color = Color3.fromRGB(96, 190, 255)
    edge.Transparency = 0.3
    edge.Thickness = 1
    edge.Parent = frame

    local head = Instance.new("TextLabel")
    head.Size = UDim2.new(1, -32, 0, 30)
    head.Position = UDim2.fromOffset(16, 14)
    head.BackgroundTransparency = 1
    head.Font = Enum.Font.GothamBold
    head.TextSize = 17
    head.TextColor3 = Color3.fromRGB(240, 248, 255)
    head.TextXAlignment = Enum.TextXAlignment.Left
    head.Text = title
    head.ZIndex = 6
    head.Parent = frame

    local text = Instance.new("TextLabel")
    text.Size = UDim2.new(1, -32, 1, -110)
    text.Position = UDim2.fromOffset(16, 48)
    text.BackgroundTransparency = 1
    text.Font = Enum.Font.Gotham
    text.TextSize = 13
    text.TextWrapped = true
    text.TextYAlignment = Enum.TextYAlignment.Top
    text.TextXAlignment = Enum.TextXAlignment.Left
    text.TextColor3 = Color3.fromRGB(190, 208, 228)
    text.Text = body
    text.ZIndex = 6
    text.Parent = frame

    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -32, 0, 34)
    row.Position = UDim2.new(0, 16, 1, -50)
    row.BackgroundTransparency = 1
    row.ZIndex = 6
    row.Parent = frame

    local layout = Instance.new("UIListLayout")
    layout.FillDirection = Enum.FillDirection.Horizontal
    layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
    layout.VerticalAlignment = Enum.VerticalAlignment.Center
    layout.Padding = UDim.new(0, 8)
    layout.Parent = row

    local function addButton(label, accent, cb)
        local b = Instance.new("TextButton")
        b.Size = UDim2.fromOffset(132, 32)
        b.BackgroundColor3 = accent and Color3.fromRGB(28, 116, 200) or Color3.fromRGB(52, 70, 92)
        b.BorderSizePixel = 0
        b.Font = Enum.Font.GothamBold
        b.TextSize = 13
        b.TextColor3 = Color3.fromRGB(255, 255, 255)
        b.Text = label
        b.ZIndex = 7
        b.Parent = row
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, 8)
        c.Parent = b
        b.MouseButton1Click:Connect(function()
            local ok, err = pcall(cb)
            if not ok then warn("[" .. NAME .. "] " .. tostring(err)) end
        end)
        return b
    end

    for _, action in ipairs(actions or {}) do
        addButton(action[1], action[2], action[3])
    end
    addButton("Close", false, function() screen:Destroy() end)

    return screen
end

-- fetch init.lua again and run it (used by "Retry" and "Load anyway")
local function executeAgain(tag)
    task.spawn(function()
        local ok, body = pcall(function()
            return game:HttpGet(SRC .. "init.lua?nh=" .. tag .. tostring(math.floor(tick() * 1000)))
        end)
        if not ok or type(body) ~= "string" or body == "" then
            warn("[" .. NAME .. "] could not re-fetch init.lua: " .. tostring(body))
            return
        end
        local fn, err = loadstring(body)
        if not fn then
            warn("[" .. NAME .. "] could not compile init.lua: " .. tostring(err))
            return
        end
        local ran, result = pcall(fn)
        if not ran then
            warn("[" .. NAME .. "] re-run failed: " .. tostring(result))
        end
    end)
end

-- last resort: print, write a log file, and put the message on the screen
local function bootFail(stage, err)
    local detail = tostring(err)
    warn("[" .. NAME .. "] " .. stage .. " failed: " .. detail)

    local execName = "?"
    if type(identifyexecutor) == "function" then
        local okExec, name = pcall(identifyexecutor)
        if okExec and name then execName = tostring(name) end
    end

    pcall(function()
        if type(writefile) ~= "function" then return end
        if type(isfolder) == "function" and not isfolder(NAME) then makefolder(NAME) end
        writefile(NAME .. "/last_error.txt", table.concat({
            NAME .. " v" .. VERSION,
            os.date("%Y-%m-%d %H:%M:%S"),
            "place " .. tostring(game.PlaceId) .. "  " .. tostring(game.Name),
            "executor " .. execName,
            "stage " .. stage,
            detail,
        }, "\n"))
    end)

    noticePanel("NoctisHub could not start", stage .. " failed:\n\n" .. detail
        .. "\n\nDetails are in " .. NAME .. "/last_error.txt", {
        { "Retry", true, function() executeAgain("retry_") end },
    })
end

-- unloaded on purpose last time: say so on screen instead of staying quiet
if type(isfile) == "function" and isfile(BLOCK_PATH) and env.NoctisHubForce ~= true then
    print("[" .. NAME .. "] unloaded for this place, delete " .. BLOCK_PATH .. " to load again")
    noticePanel("NoctisHub is blocked here",
        "You unloaded NoctisHub in this place, so it stays quiet until the block is removed.\n\n"
        .. "place " .. tostring(game.PlaceId)
        .. "\nblock " .. BLOCK_PATH
        .. "\n\nLoad anyway deletes that file and starts the hub.", {
        { "Load anyway", true, function()
            pcall(function() delfile(BLOCK_PATH) end)
            executeAgain("force_")
        end },
    })
    return
end

----------------------------------------------------------------
-- config
----------------------------------------------------------------

local HttpService = game:GetService("HttpService")

local DEFAULTS = {
    persist = false,
    block_autoexec = true,
    menu_key = "RightShift",
    ui_theme = "Frost",
    dump_mode = "Standard",
    hide_3d = false,
    rejoin_on_kick = false,
}

local function copyDefaults()
    local settings = {}
    for k, v in pairs(DEFAULTS) do settings[k] = v end
    return { settings = settings }
end

local function loadConfig()
    if type(isfile) ~= "function" or not isfile(CONFIG_PATH) then
        return copyDefaults()
    end

    local ok, decoded = pcall(function()
        return HttpService:JSONDecode(readfile(CONFIG_PATH))
    end)

    if not ok or type(decoded) ~= "table" then
        return copyDefaults()
    end

    decoded.settings = decoded.settings or {}
    for k, v in pairs(DEFAULTS) do
        if decoded.settings[k] == nil then decoded.settings[k] = v end
    end

    return decoded
end

local config = loadConfig()

----------------------------------------------------------------
-- shared state
----------------------------------------------------------------

local Noctis = {
    name = NAME,
    version = VERSION,
    config = config,
    connections = {},
    threads = {},
    globalNames = {},
    src = SRC,
    executor = "unknown",
}

env.NoctisHub = Noctis

if type(identifyexecutor) == "function" then
    local ok, name = pcall(identifyexecutor)
    if ok and name then Noctis.executor = tostring(name) end
end

-- a fork or a different branch only has to change this one value
if type(env.NoctisHubSource) == "string" then
    Noctis.src = env.NoctisHubSource
    if Noctis.src:sub(-1) ~= "/" then Noctis.src = Noctis.src .. "/" end
end

Noctis.defaults = {
    gravity = workspace.Gravity,
    brightness = game:GetService("Lighting").Brightness,
    clockTime = game:GetService("Lighting").ClockTime,
    ambient = game:GetService("Lighting").Ambient,
    outdoorAmbient = game:GetService("Lighting").OutdoorAmbient,
    fogEnd = game:GetService("Lighting").FogEnd,
}

----------------------------------------------------------------
-- registry: connections, threads, globals
----------------------------------------------------------------

function Noctis.track(conn)
    if conn then
        table.insert(Noctis.connections, conn)
    end
    return conn
end

function Noctis.spawn(fn, ...)
    local args = table.pack(...)
    local thread = task.spawn(function()
        local ok, err = pcall(fn, table.unpack(args, 1, args.n))
        if not ok then
            warn("[" .. NAME .. "] " .. tostring(err))
        end
    end)
    table.insert(Noctis.threads, thread)
    return thread
end

function Noctis.global(name)
    table.insert(Noctis.globalNames, name)
    return name
end

----------------------------------------------------------------
-- config api
----------------------------------------------------------------

local function saveConfig()
    pcall(function()
        writefile(CONFIG_PATH, HttpService:JSONEncode(config))
    end)
end

function Noctis.getconfig(key)
    return config.settings[key]
end

function Noctis.setconfig(key, value)
    config.settings[key] = value
    saveConfig()
end

-- games keep using the plain global, scoped to the current place
function env.setconfig(key, value)
    local place = tostring(game.PlaceId)
    config[place] = config[place] or {}
    config[place][key] = value
    saveConfig()
end

function Noctis.resetConfig()
    config = copyDefaults()
    Noctis.config = config
    pcall(function() delfile(CONFIG_PATH) end)
end

-- unload + boot again from the same source, so a theme or scale change shows
-- up without the user pasting the loader a second time
function Noctis.reload()
    local src = (type(getgenv) == "function" and getgenv().NoctisHubSource) or Noctis.src
    pcall(Noctis.unload, { quiet = true, block = false })
    task.spawn(function()
        task.wait(0.15)
        local ok, body = pcall(function()
            return game:HttpGet(src .. "init.lua?nh=" .. tostring(math.floor(tick() * 100)))
        end)
        if not ok or type(body) ~= "string" or body == "" then
            warn("[NoctisHub] reload failed: " .. tostring(body))
            return
        end
        local fn, err = loadstring(body)
        if not fn then
            warn("[NoctisHub] reload failed: " .. tostring(err))
            return
        end
        local ran, result = pcall(fn)
        if not ran then
            warn("[NoctisHub] reload failed: " .. tostring(result))
        end
    end)
end

----------------------------------------------------------------
-- remote loading
----------------------------------------------------------------

-- raw.githubusercontent caches for minutes, and a stale ui.lua after a push is
-- confusing, so every fetch carries a unique query string
function env.gitfetch(url)
    local sep = string.find(url, "?", 1, true) and "&" or "?"
    local full = url .. sep .. "nh=" .. tostring(math.floor(tick() * 100)) .. "_" .. tostring(math.random(1, 100000))

    local lastErr
    for attempt = 1, 3 do
        local ok, body = pcall(function() return game:HttpGet(full) end)
        if ok and type(body) == "string" and body ~= "" then
            return body
        end
        lastErr = ok and "empty response" or body
        if attempt < 3 then task.wait(0.25) end
    end
    error("fetch failed after 3 tries: " .. tostring(lastErr), 0)
end

function env.getgitpath(where)
    if where == "src" then return Noctis.src end
    if where == "games" then return Noctis.src .. "games/" end
    return Noctis.src
end

local function compile(path)
    local url = Noctis.src .. path
    local ok, source = pcall(env.gitfetch, url)
    if not ok or type(source) ~= "string" or source == "" then
        return nil, "fetch failed: " .. tostring(source)
    end

    local fn, err = loadstring(source)
    if not fn then
        return nil, "compile failed: " .. tostring(err)
    end

    local ran, result = pcall(fn)
    if not ran then
        return nil, "run failed: " .. tostring(result)
    end

    return result
end

Noctis.compile = compile

function Noctis.loadModule(path)
    return compile(path)
end

----------------------------------------------------------------
-- manifest (closed list: only the developer adds games)
----------------------------------------------------------------

local function loadManifest()
    local ok, raw = pcall(env.gitfetch, Noctis.src .. "games.json")
    if not ok or type(raw) ~= "string" then
        return {}, {}
    end

    local decoded
    local decodedOk = pcall(function() decoded = HttpService:JSONDecode(raw) end)
    if not decodedOk or type(decoded) ~= "table" then
        return {}, {}
    end

    local list, byId = {}, {}
    for _, entry in ipairs(decoded) do
        if type(entry) == "table" and entry.id then
            local item = {
                id = tostring(entry.id),
                name = tostring(entry.name or "unnamed"),
                tags = entry.tags or "",
            }
            table.insert(list, item)
            byId[item.id] = item
        end
    end

    table.sort(list, function(a, b) return a.name < b.name end)
    return list, byId
end

Noctis.manifest, Noctis.gamesById = loadManifest()
Noctis.gameCount = #Noctis.manifest

----------------------------------------------------------------
-- game modules
----------------------------------------------------------------

function Noctis.loadGameModule(section, place)
    local url = Noctis.src .. "games/" .. tostring(place) .. ".lua"
    local ok, source = pcall(env.gitfetch, url)
    if not ok or type(source) ~= "string" or source == "" then
        return false, "could not fetch the module"
    end

    local fn, err = loadstring(source)
    if not fn then
        return false, "compile error: " .. tostring(err)
    end

    local built, module = pcall(fn)
    if not built then
        return false, "module error: " .. tostring(module)
    end

    if type(module) ~= "function" then
        return false, "module did not return a function"
    end

    local ran, runErr = pcall(module, section, config)
    if not ran then
        return false, "runtime error: " .. tostring(runErr)
    end

    return true
end

function Noctis.loadDumper()
    if Noctis.dumper then return Noctis.dumper end
    local ok, mod = pcall(compile, "dumper.lua")
    if ok and type(mod) == "table" and mod.run then
        Noctis.dumper = mod
        return mod
    end
    return nil
end

----------------------------------------------------------------
-- persistence across teleports
----------------------------------------------------------------

local function loaderSnippet()
    return 'loadstring(game:HttpGet("' .. Noctis.src .. 'init.lua"))()'
end

function Noctis.setPersist(on)
    if type(queue_on_teleport) ~= "function" then return end
    pcall(queue_on_teleport, on and loaderSnippet() or "")
end

if config.settings.persist then
    Noctis.setPersist(true)
end

----------------------------------------------------------------
-- unload
----------------------------------------------------------------

function Noctis.unload(opts)
    opts = opts or {}
    if Noctis.unloaded then return end
    Noctis.unloaded = true

    -- 1. stop every tracked thread (farm loops, feature loops)
    for _, thread in ipairs(Noctis.threads) do
        pcall(task.cancel, thread)
        pcall(coroutine.close, thread)
    end
    Noctis.threads = {}

    -- 2. drop every signal
    for _, conn in ipairs(Noctis.connections) do
        pcall(function() conn:Disconnect() end)
    end
    Noctis.connections = {}

    -- 3. clear the globals modules rely on, so even a stray loop stops
    for _, key in ipairs(Noctis.globalNames) do
        pcall(function() env[key] = nil end)
    end
    env.noctisFly = nil
    env.noctisNoclip = nil
    env.noctisJump = nil
    env.noctisAfk = nil
    env.noctisWalk = nil
    env.noctisRejoin = nil

    -- 4. remove the gui (Destroy lives on the window, not on the library)
    if Noctis.win and type(Noctis.win.Destroy) == "function" then
        pcall(Noctis.win.Destroy, Noctis.win)
    elseif Noctis.ui and type(Noctis.ui.Destroy) == "function" then
        pcall(Noctis.ui.Destroy, Noctis.ui)
    end
    Noctis.win = nil

    -- 5. undo everything we changed on the game itself
    local d = Noctis.defaults or {}
    if d.gravity then pcall(function() workspace.Gravity = d.gravity end) end
    pcall(function() game:GetService("RunService"):Set3dRenderingEnabled(true) end)
    pcall(function() game:GetService("GuiService"):SetGameplayPausedNotificationEnabled(true) end)

    local lighting = game:GetService("Lighting")
    if d.brightness then lighting.Brightness = d.brightness end
    if d.clockTime then lighting.ClockTime = d.clockTime end
    if d.ambient then lighting.Ambient = d.ambient end
    if d.outdoorAmbient then lighting.OutdoorAmbient = d.outdoorAmbient end
    if d.fogEnd then lighting.FogEnd = d.fogEnd end

    local character = game:GetService("Players").LocalPlayer.Character
    local rootPart = character and character:FindFirstChild("HumanoidRootPart")
    if rootPart then
        for _, name in ipairs({ "NoctisFlyPos", "NoctisFlyGyro" }) do
            local mover = rootPart:FindFirstChild(name)
            if mover then pcall(function() mover:Destroy() end) end
        end
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if humanoid then pcall(function() humanoid.PlatformStand = false end) end
    end

    -- 6. auto-execute: do not come back after a teleport or a rejoin
    if type(queue_on_teleport) == "function" then
        pcall(queue_on_teleport, "")
    end

    if opts.block ~= false and config.settings.block_autoexec ~= false then
        pcall(function()
            if type(isfolder) == "function" and not isfolder(NAME) then makefolder(NAME) end
            writefile(BLOCK_PATH, "unloaded " .. os.date("%Y-%m-%d %H:%M:%S"))
        end)
    end

    -- 7. forget the session
    env.NoctisHub = nil
    env.elements = nil

    if not opts.quiet then
        print("[" .. NAME .. "] unloaded. run delfile(\"" .. BLOCK_PATH .. "\") to allow loading here again")
    end
end

----------------------------------------------------------------
-- boot
----------------------------------------------------------------

local UI, uiErr = compile("ui.lua")
if not UI then
    bootFail("loading ui.lua", uiErr)
    return
end
Noctis.ui = UI

local elements, elErr = compile("elements.lua")
if not elements then
    bootFail("loading elements.lua", elErr)
    return
end
Noctis.elements = elements
env.elements = elements

local appBuilder, appErr = compile("app.lua")
if not appBuilder then
    bootFail("loading app.lua", appErr)
    return
end

local ok, appOrErr = xpcall(appBuilder, function(err)
    return debug.traceback(tostring(err), 2)
end, Noctis)
if not ok then
    bootFail("building the window", appOrErr)
    return
end
Noctis.app = appOrErr

-- housekeeping that only makes sense once the gui exists
pcall(function()
    game:GetService("GuiService"):SetGameplayPausedNotificationEnabled(false)
end)

print("[" .. NAME .. "] v" .. VERSION .. " ready (" .. tostring(#Noctis.manifest) .. " game modules)")
