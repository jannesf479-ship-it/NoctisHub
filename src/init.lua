--[[
    NoctisHub :: init.lua
    Loader, shared state and the unload routine.

    loadstring(game:HttpGet("https://raw.githubusercontent.com/jannesf479-ship-it/NoctisHub/main/src/init.lua"))()

    Design notes
      * everything lives under getgenv().NoctisHub so re-executing the script
        tears the old session down instead of stacking a second gui
      * every connection, thread and global we create is registered, which is
        what makes the unload button actually remove the script
      * unloading removes everything it created and nothing else: no flag files,
        no per-place ban, no locked globals - running the loader again just works
]]

local VERSION = "1.5.11"
local NAME = "NoctisHub"
local SRC = "https://raw.githubusercontent.com/jannesf479-ship-it/NoctisHub/main/src/"
local CONFIG_PATH = "NoctisHub/Config.json"
local LEGACY_BLOCK = "NoctisHub/blocked_" .. tostring(game.PlaceId) .. ".flag"

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local env = getgenv()

-- every parent a hub gui could live in (gethui, CoreGui, PlayerGui)
local function guiParents()
    local out, seen = {}, {}
    local function add(parent)
        if parent and not seen[parent] then
            seen[parent] = true
            out[#out + 1] = parent
        end
    end
    if type(gethui) == "function" then
        local ok, hui = pcall(gethui)
        if ok then add(hui) end
    end
    pcall(function() add(game:GetService("CoreGui")) end)
    pcall(function()
        local player = game:GetService("Players").LocalPlayer
        add(player and player:FindFirstChild("PlayerGui"))
    end)
    return out
end

-- destroy every ScreenGui with this exact name. Returns how many were removed.
local function purgeScreen(name)
    local removed = 0
    for _, parent in ipairs(guiParents()) do
        local ok, children = pcall(function() return parent:GetChildren() end)
        if ok and children then
            for _, child in ipairs(children) do
                if child.Name == name and child:IsA("ScreenGui") then
                    pcall(function() child:Destroy() end)
                    removed = removed + 1
                end
            end
        end
    end
    return removed
end

local NOTICE_NAME = NAME .. "Notice"

-- every ScreenGui the ui library created, across runs. A hidden folder from
-- gethui can change between executes, so the name lookup alone is not enough.
local function destroyTrackedGuis(keepName)
    local list = env.NoctisHubGuis
    if type(list) ~= "table" then return 0 end
    local removed = 0
    for i = #list, 1, -1 do
        local gui = list[i]
        local keep = keepName ~= nil and gui ~= nil and gui.Name == keepName
        if not keep then
            if gui then
                pcall(function() gui:Destroy() end)
                removed = removed + 1
            end
            list[i] = nil
        end
    end
    return removed
end

-- last writer wins: two executes that overlap must not both leave a window up
local bootToken = (tonumber(env.NoctisHubBoot) or 0) + 1
env.NoctisHubBoot = bootToken

local function superseded()
    return tonumber(env.NoctisHubBoot) ~= bootToken
end

local function hubIsUp()
    return type(env.NoctisHub) == "table" and env.NoctisHub.win ~= nil
end

-- only ever one boot notice on screen
local function closeNotices()
    return purgeScreen(NOTICE_NAME)
end

-- tear down a previous session (re-execute without rejoining), then remove any
-- gui a half-finished boot may have left behind, so there is never a second one
if type(env.NoctisHub) == "table" and type(env.NoctisHub.unload) == "function" then
    pcall(env.NoctisHub.unload, { quiet = true, block = false })
end
destroyTrackedGuis()
purgeScreen(NAME)

if type(isfolder) == "function" and not isfolder(NAME) then
    pcall(makefolder, NAME)
end

----------------------------------------------------------------
-- boot notices: a failed start must never be silent
----------------------------------------------------------------

local function noticeParent()
    local screen = Instance.new("ScreenGui")
    screen.Name = NOTICE_NAME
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
    -- one notice at a time: a second failure replaces the first instead of
    -- stacking another screen on top of it
    closeNotices()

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
        -- Activated covers touch, mouse and gamepad; MouseButton1Click is the
        -- fallback, and the debounce stops one press from counting twice
        local busy = false
        local function run()
            if busy then return end
            busy = true
            task.delay(0.25, function() busy = false end)
            local ok, err = pcall(cb)
            if not ok then warn("[" .. NAME .. "] " .. tostring(err)) end
        end
        if b.Activated then
            local connected = pcall(function() b.Activated:Connect(run) end)
            if not connected then b.MouseButton1Click:Connect(run) end
        else
            b.MouseButton1Click:Connect(run)
        end
        return b
    end

    for _, action in ipairs(actions or {}) do
        addButton(action[1], action[2], action[3])
    end
    addButton("Close", false, function() screen:Destroy() end)

    return screen
end

-- forward declaration: the retry path reports its own failures
local bootFail

-- fetch init.lua again and run it (used by "Retry")
local retrying = false

local function executeAgain(tag, silent)
    if retrying then return end
    retrying = true

    -- the notice has done its job: close it before anything else happens, so a
    -- retry never leaves its own panel behind and a double click cannot stack
    closeNotices()

    task.spawn(function()
        local ok, body = pcall(function()
            return game:HttpGet(SRC .. "init.lua?nh=" .. tag .. tostring(math.floor(tick() * 1000)))
        end)
        if not ok or type(body) ~= "string" or body == "" then
            retrying = false
            warn("[" .. NAME .. "] could not re-fetch init.lua: " .. tostring(body))
            if not silent then bootFail("re-downloading init.lua", body) end
            return
        end
        local fn, err = loadstring(body)
        if not fn then
            retrying = false
            warn("[" .. NAME .. "] could not compile init.lua: " .. tostring(err))
            bootFail("compiling init.lua", err)
            return
        end
        local ran, result = pcall(fn)
        retrying = false
        if not ran then
            -- the re-run has its own handler; this is only a last resort
            warn("[" .. NAME .. "] re-run failed: " .. tostring(result))
        end
    end)
end

-- last resort: print, write a log file, and - only after 15 s of still being
-- down - put the message on the screen. A slow executor used to get the
-- failure panel while the hub was one second away from working.
local FAIL_NOTICE_DELAY = 15
local failArmed = false
local failStage, failDetail = "starting", ""

-- how many boots have failed in a row, shared across retries: otherwise every
-- retried chunk scheduled its own auto-retry and the hub retried forever
local MAX_AUTO_TRIES = 3
local function failsSoFar() return tonumber(env.NoctisHubFails) or 0 end

local showFailNotice
showFailNotice = function()
    if hubIsUp() then
        failArmed = false
        return
    end
    if retrying then
        -- a retry is still running: check again shortly instead of lying
        task.delay(5, showFailNotice)
        return
    end

    failArmed = false
    env.NoctisHubFails = 99          -- the panel is up: stop retrying by itself
    pcall(destroyTrackedGuis)
    pcall(purgeScreen, NAME)

    noticePanel("NoctisHub could not start", failStage .. " failed:\n\n" .. failDetail
        .. "\n\nDetails are in " .. NAME .. "/last_error.txt", {
        { "Retry", true, function()
            env.NoctisHubFails = 0
            executeAgain("retry_")
        end },
    })
end

bootFail = function(stage, err)
    local detail = tostring(err)
    failStage, failDetail = stage, detail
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

    -- a boot can die after the window was already half built: drop it at once,
    -- but say nothing on screen yet and keep a notice that is already up
    pcall(destroyTrackedGuis, NOTICE_NAME)
    pcall(purgeScreen, NAME)

    if hubIsUp() then return end

    local fails = failsSoFar() + 1
    env.NoctisHubFails = fails

    -- a couple of quiet attempts first: most "failures" are just slow http
    if fails <= MAX_AUTO_TRIES then
        task.delay(2 * fails, function()
            if hubIsUp() or retrying or superseded() then return end
            executeAgain("auto" .. tostring(fails), true)
        end)
    end

    -- one panel per failure episode, 15 s after the first failure
    if failArmed then return end
    failArmed = true
    task.delay(FAIL_NOTICE_DELAY, showFailNotice)
end

-- older builds wrote a per-place block file after unload; that behaviour is
-- gone, so remove any leftover so this place loads normally again
if type(isfile) == "function" and isfile(LEGACY_BLOCK) and type(delfile) == "function" then
    pcall(delfile, LEGACY_BLOCK)
    print("[" .. NAME .. "] removed old block file " .. LEGACY_BLOCK)
end

----------------------------------------------------------------
-- config
----------------------------------------------------------------

local HttpService = game:GetService("HttpService")

local DEFAULTS = {
    persist = false,
    menu_key = "RightShift",
    ui_theme = "Azure",
    dump_mode = "Standard",
    hide_3d = false,
    rejoin_on_kick = false,
    -- Player tab features are stored too, including their "off" state
    flight = false,
    noclip = false,
    infinite_jump = false,
    anti_afk = false,
    fullbright = false,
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

local saveWarned = false

local function saveConfig()
    local ok, err = pcall(function()
        writefile(CONFIG_PATH, HttpService:JSONEncode(config))
    end)

    if not ok and not saveWarned then
        saveWarned = true
        warn("[" .. NAME .. "] could not write " .. CONFIG_PATH .. " (" .. tostring(err)
            .. ") - settings will not survive a rejoin")
    end

    return ok
end

-- anything that wants to be sure its settings are on disk can ask for it
Noctis.save = saveConfig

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
    -- 5 tries with a growing pause: a slow executor needs a moment, and a
    -- 0.25 s retry turned a hiccup into a "failed to load" panel
    for attempt = 1, 5 do
        local ok, body = pcall(function() return game:HttpGet(full) end)
        if ok and type(body) == "string" and body ~= "" then
            return body
        end
        lastErr = ok and "empty response" or body
        if attempt < 5 then task.wait(0.4 * attempt) end
    end
    error("fetch failed after 5 tries: " .. tostring(lastErr), 0)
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

    -- last write: whatever changed since the last toggle is on disk too
    saveConfig()

    -- 1. stop every tracked thread (farm loops, feature loops) - except the one
    -- we are running in right now, which is usually the click that asked for it.
    -- cancelling ourselves used to abort the unload half way through.
    local here = coroutine.running()
    for _, thread in ipairs(Noctis.threads) do
        if thread ~= here then
            pcall(task.cancel, thread)
            pcall(coroutine.close, thread)
        end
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

    -- no block file: unloading is complete, and the next execution works again
    pcall(function()
        if type(delfile) == "function" and type(isfile) == "function" and isfile(LEGACY_BLOCK) then
            delfile(LEGACY_BLOCK)
        end
    end)

    -- 7. forget the session (but never wipe a newer session that replaced us)
    if env.NoctisHub == Noctis then
        env.NoctisHub = nil
        env.elements = nil
    end

    if not opts.quiet then
        print("[" .. NAME .. "] unloaded. nothing is blocked, just run the loader again when you want it back")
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

if superseded() then
    -- another execute started while we were downloading: it owns the screen now.
    -- Only tear down if we are still the registered session, otherwise we would
    -- delete the newer run's globals.
    if env.NoctisHub == Noctis then pcall(Noctis.unload, { quiet = true }) end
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
env.NoctisHubFails = 0            -- this episode is over, it worked

if superseded() then
    -- a newer boot finished after us: leave exactly one window standing
    if env.NoctisHub == Noctis then pcall(Noctis.unload, { quiet = true }) end
    return
end

-- housekeeping that only makes sense once the gui exists
pcall(function()
    game:GetService("GuiService"):SetGameplayPausedNotificationEnabled(false)
end)

print("[" .. NAME .. "] v" .. VERSION .. " ready (" .. tostring(#Noctis.manifest) .. " game modules)")
