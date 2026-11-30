-- Where Did I Park? (PlaceId 113591676283798, "Hard" sub place)
--
-- Real structure (Depth 4 dump):
--   workspace.LocalParkingVisuals.Cars          Model Car_<id>, no prompts at all
--   workspace.LocalParkingVisuals.Valuables     Part Valuable_*, ProximityPrompt + ClickDetector
--   workspace.LocalParkingVisuals.MapObjectives Part GemDrop_1..5, ProximityPrompt
--   workspace.LocalParkingVisuals.NearbyCarTag  BillboardGui + CarLabel
--   workspace.LocalParkingVisuals.CarCashEffects
--   workspace.LocalParkingVisuals.Drones
--   ReplicatedStorage.ParkingGame.State         (folder, check at runtime)
--   ReplicatedStorage.ParkingGame.Action / .Update / .CityTravel / ParkingGlobal
--
-- Cars carry no ProximityPrompt and no ClickDetector, so checking a car has to
-- go through ParkingGame.Action. The logger tells us the exact arguments, the
-- module inspector shows whether the unlocked car is flagged client side.

return function(section, data)
    local elements = getgenv().elements or error("[NoctisHub] run init.lua first", 0)
    local env = getgenv()
    local registry = env.NoctisHub

    local players = game:GetService("Players")
    local replicatedstorage = game:GetService("ReplicatedStorage")
    local plr = players.LocalPlayer

    env.WDPScan = false
    env.WDPCollect = false
    env.WDPHighlight = false
    env.WDPCars = false
    env.WDPTag = false
    env.WDPLog = false

    local setdata = data[tostring(game.PlaceId)] or {}
    setdata.scan = setdata.scan or false
    setdata.scanextra = tonumber(setdata.scanextra) or 0.15
    setdata.collect = setdata.collect or false
    setdata.delay = tonumber(setdata.delay) or 0.25
    setdata.highlight = setdata.highlight or false
    setdata.cars = setdata.cars or false
    setdata.tag = setdata.tag or false
    data[tostring(game.PlaceId)] = setdata
    writefile("NoctisHub/Config.json", game:GetService("HttpService"):JSONEncode(data))

    local collectDelay = math.clamp(tonumber(setdata.delay) or 0.25, 0.05, 5)

    local LOG_FILE = "NoctisHub/parking_traffic.txt"
    local SCAN_FILE = "NoctisHub/parking_scan.txt"

    ----------------------------------------------------------------
    -- helpers
    ----------------------------------------------------------------

    local function getRoot()
        local char = plr.Character
        return char and char:FindFirstChild("HumanoidRootPart")
    end

    local function lp()
        return workspace:FindFirstChild("LocalParkingVisuals")
    end

    local function carsFolder()
        local visuals = lp()
        return visuals and visuals:FindFirstChild("Cars")
    end

    local function posOf(inst)
        if not inst then return nil end
        if inst:IsA("BasePart") then return inst.Position end
        if inst:IsA("Model") then
            if inst.PrimaryPart then return inst.PrimaryPart.Position end
            local ok, cf = pcall(function() return inst:GetPivot() end)
            if ok and cf then return cf.Position end
        end
        local part = inst:FindFirstChildWhichIsA("BasePart", true)
        return part and part.Position or nil
    end

    local function fullName(inst)
        local ok, name = pcall(function() return inst:GetFullName() end)
        if not ok then return tostring(inst) end
        if #name > 200 then name = name:sub(1, 200) .. "..." end
        return name
    end

    local function attrsOf(inst)
        local ok, attrs = pcall(function() return inst:GetAttributes() end)
        if not ok or not attrs then return {} end
        return attrs
    end

    local function attrString(attrs)
        local keys = {}
        for k in pairs(attrs) do keys[#keys+1] = k end
        table.sort(keys)

        local out = {}
        for _, k in ipairs(keys) do
            out[#out+1] = k .. "=" .. tostring(attrs[k])
        end
        return table.concat(out, ", ")
    end

    local function publish(name, text, filename)
        if setclipboard then pcall(setclipboard, text) end
        if filename and writefile then pcall(writefile, filename, text) end

        local lines = 1
        for _ in string.gmatch(text, "\n") do lines = lines + 1 end
        print(string.format("[NoctisHub] %s: %d lines, copied%s", name, lines,
            filename and (", saved to " .. filename) or ""))

        -- keep the console readable, the full text is on the clipboard
        local shown = 0
        for line in string.gmatch(text .. "\n", "([^\n]*)\n") do
            shown = shown + 1
            if shown > 120 then
                print("[NoctisHub] ... output truncated, full report is already copied")
                break
            end
            print(line)
        end
    end

    local function tpTo(pos)
        local root = getRoot()
        if not root or not pos then return false end

        return pcall(function()
            root.CFrame = CFrame.new(pos + Vector3.new(0, 3, 0))
            root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
            root.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
        end)
    end

    ----------------------------------------------------------------
    -- cars
    ----------------------------------------------------------------

    local function carList()
        local folder = carsFolder()
        if not folder then return {} end

        local out = {}
        for _, c in ipairs(folder:GetChildren()) do
            if c:IsA("Model") then out[#out+1] = c end
        end
        return out
    end

    local function isMutated(car)
        for _, c in ipairs(car:GetChildren()) do
            if c.Name == "MutationScratch" then return true end
        end
        return false
    end

    local carHighlights = {}

    local function clearCarHighlights()
        for _, h in ipairs(carHighlights) do
            pcall(function() h:Destroy() end)
        end
        carHighlights = {}
    end

    local function markCar(car, color, transparency)
        local h = Instance.new("Highlight")
        h.Name = "BPDropCar"
        h.Adornee = car
        h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        h.FillColor = color
        h.OutlineColor = color
        h.FillTransparency = transparency or 0.85
        h.OutlineTransparency = 0
        h.Parent = car
        carHighlights[#carHighlights+1] = h
    end

    local function nearbyCar()
        local root = getRoot()
        if not root then return nil end

        local best, bestDist = nil, math.huge
        local rootPos = root.Position

        for _, car in ipairs(carList()) do
            local pos = posOf(car)
            if pos then
                local d = (pos - rootPos).Magnitude
                if d < bestDist then best, bestDist = car, d end
            end
        end

        return best, bestDist
    end

    ----------------------------------------------------------------
    -- collectibles (valuables + gem drops)
    ----------------------------------------------------------------

    local function firstPromptOrClick(inst)
        local prompt = inst:FindFirstChildWhichIsA("ProximityPrompt", true)
        if prompt then return prompt, "prompt" end

        local click = inst:FindFirstChildWhichIsA("ClickDetector", true)
        if click then return click, "click" end

        return nil, nil
    end

    local function collectibles()
        local visuals = lp()
        if not visuals then return {} end

        local out = {}
        local seen = {}

        local function add(container, kind)
            if not container then return end

            for _, c in ipairs(container:GetChildren()) do
                local obj, otype = firstPromptOrClick(c)
                if obj and not seen[obj] then
                    seen[obj] = true

                    out[#out+1] = {
                        model = c,
                        obj = obj,
                        kind = otype,
                        label = kind .. ": " .. c.Name,
                        pos = posOf(c),
                    }
                end
            end
        end

        add(visuals:FindFirstChild("Valuables"), "valuable")
        add(visuals:FindFirstChild("MapObjectives"), "gem")

        return out
    end

    local function activate(obj, kind)
        if kind == "prompt" then
            pcall(function()
                if obj.HoldDuration > 0 then obj.HoldDuration = 0 end
                if obj.MaxActivationDistance < 150 then obj.MaxActivationDistance = 150 end
            end)

            if fireproximityprompt then pcall(fireproximityprompt, obj) end
        elseif kind == "click" then
            if fireclickdetector then pcall(fireclickdetector, obj, 100) end
        end
    end

    local collectCooldown = {}
    local COLLECT_RETRY = 20

    local function nearestCollectible()
        local root = getRoot()
        if not root then return nil end

        local now = os.clock()
        local rootPos = root.Position
        local best, bestDist = nil, math.huge

        for _, e in ipairs(collectibles()) do
            local last = collectCooldown[e.obj]
            if e.pos and e.obj.Parent and (not last or now - last > COLLECT_RETRY) then
                local d = (e.pos - rootPos).Magnitude
                if d < bestDist then best, bestDist = e, d end
            end
        end

        return best
    end

    task.spawn(function()
        while true do
            if env.NoctisHub ~= registry then break end

            if env.WDPCollect then
                local ok, target = pcall(nearestCollectible)

                if not ok then
                    print("[NoctisHub] collect error: " .. tostring(target))
                    task.wait(1)
                elseif target then
                    tpTo(target.pos)
                    task.wait(0.12)
                    activate(target.obj, target.kind)
                    collectCooldown[target.obj] = os.clock()
                    task.wait(collectDelay)
                else
                    task.wait(0.6)
                end
            else
                task.wait(0.2)
            end
        end
    end)

    local collectHighlights = {}

    local function clearCollectHighlights()
        for _, h in ipairs(collectHighlights) do
            pcall(function() h:Destroy() end)
        end
        collectHighlights = {}
    end

    local function refreshCollectHighlights()
        local root = getRoot()
        if not root then return end

        local rootPos = root.Position
        local keep = {}

        for _, e in ipairs(collectibles()) do
            if e.model.Parent and e.pos and (e.pos - rootPos).Magnitude <= 600 then
                keep[e.model] = true

                local h = e.model:FindFirstChild("BPDropLoot")
                if not h then
                    h = Instance.new("Highlight")
                    h.Name = "BPDropLoot"
                    h.Adornee = e.model
                    h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                    h.FillTransparency = 0.7
                    h.OutlineTransparency = 0
                    h.Parent = e.model
                    collectHighlights[#collectHighlights+1] = h
                end

                local c = e.label:find("gem") and Color3.fromRGB(80, 220, 255) or Color3.fromRGB(255, 200, 40)
                h.FillColor = c
                h.OutlineColor = c
            end
        end

        for _, h in ipairs(collectHighlights) do
            local m = h.Adornee or h.Parent
            if not m or not keep[m] then
                pcall(function() h:Destroy() end)
            end
        end
    end

    ----------------------------------------------------------------
    -- nearby car tag watcher
    ----------------------------------------------------------------

    local tagWatching = false
    local lastTagText = ""

    ----------------------------------------------------------------
    -- remote traffic logger
    ----------------------------------------------------------------

    local watched = {}

    local function refreshWatched()
        local pg = replicatedstorage:FindFirstChild("ParkingGame")
        if pg then
            for _, c in ipairs(pg:GetChildren()) do
                if c:IsA("RemoteEvent") or c:IsA("UnreliableRemoteEvent") or c:IsA("RemoteFunction") then
                    watched[c] = "ParkingGame." .. c.Name
                end
            end
        end

        for _, name in ipairs({ "ParkingGlobal" }) do
            local r = replicatedstorage:FindFirstChild(name)
            if r and (r:IsA("RemoteEvent") or r:IsA("UnreliableRemoteEvent")) then
                watched[r] = name
            end
        end

        local admin = replicatedstorage:FindFirstChild("ParkingAdmin")
        local req = admin and admin:FindFirstChild("Request")
        if req then watched[req] = "ParkingAdmin.Request" end
    end

    local function serialize(v, depth, seen)
        depth = depth or 0
        local t = typeof(v)

        if t == "string" then
            if #v > 180 then return string.format("%q..(%d)", string.sub(v, 1, 180), #v) end
            return string.format("%q", v)
        elseif t == "table" then
            if seen[v] then return "<cycle>" end
            if depth >= 3 then return "{...}" end

            seen[v] = true
            local parts = {}
            local n = 0

            for k, val in pairs(v) do
                n = n + 1
                if n > 30 then
                    parts[#parts+1] = "..."
                    break
                end
                parts[#parts+1] = tostring(k) .. "=" .. serialize(val, depth + 1, seen)
            end

            seen[v] = nil
            return "{" .. table.concat(parts, ", ") .. "}"
        elseif t == "Instance" then
            return "<" .. v.ClassName .. " " .. tostring(v.Name) .. ">"
        end

        return tostring(v)
    end

    local LOG_MAX = 2000
    local logBuf = {}
    local logDirty = false

    local function flushLog()
        if writefile and #logBuf > 0 then
            pcall(writefile, LOG_FILE, table.concat(logBuf, "\n"))
        end
        logDirty = false
    end

    local secStart, secCount, dropped = 0, 0, 0

    local function canLog()
        local now = os.clock()
        if now - secStart >= 1 then
            secStart = now
            secCount = 0
        end

        secCount = secCount + 1
        if secCount > 25 then
            dropped = dropped + 1
            return false
        end

        return true
    end

    local function pushLog(tag, ...)
        if not canLog() then return end

        local args = table.pack(...)
        local parts = {}

        for i = 1, math.min(args.n, 12) do
            local ok, s = pcall(serialize, args[i], 0, {})
            parts[#parts+1] = ok and s or "<serialize error>"
        end

        local line = string.format("%s %s %s", os.date("%H:%M:%S"), tag, table.concat(parts, " | "))
        if #line > 1500 then line = string.sub(line, 1, 1500) .. "..." end

        print("[NoctisHub] " .. line)

        logBuf[#logBuf+1] = line
        if #logBuf > LOG_MAX then table.remove(logBuf, 1) end
        logDirty = true
    end

    local hookInstalled = false

    ----------------------------------------------------------------
    -- live server state
    --
    -- ParkingGame.Update carries (channel, payload):
    --   Profile       Cash, Gems, Stats{Radius, Cooldown, ...}, Levels, Scanner
    --   SearchResult  CashEarned, Radius, Count, LockedCount, Won, Cooldown
    --   Delta         Valuables, Epoch, Count, Ids
    --   CarCashDrops  Ids, Epoch
    --   Drones        player + drone positions (fires ~10x/s, ignored here)
    ----------------------------------------------------------------

    local srv = {
        profile = nil,
        search = nil,
        delta = nil,
        drops = nil,
        wins = 0,
        lastResultAt = 0,
    }

    local function fireAction(name, ...)
        local pg = replicatedstorage:FindFirstChild("ParkingGame")
        local remote = pg and pg:FindFirstChild("Action")
        if not remote or not remote:IsA("RemoteEvent") then return false end

        local args = table.pack(...)
        local ok = pcall(function()
            remote:FireServer(name, table.unpack(args, 1, args.n))
        end)

        return ok
    end

    local lastUpdates = {}

    local function connectIncoming()
        refreshWatched()

        for remote, label in pairs(watched) do
            if remote:IsA("RemoteEvent") or remote:IsA("UnreliableRemoteEvent") then
                local ok, conn = pcall(function()
                    return remote.OnClientEvent:Connect(function(...)
                        local channel, payload = ...

                        if label:find("Update") then
                            if type(payload) == "table" then
                                if channel == "Profile" then
                                    srv.profile = payload
                                elseif channel == "SearchResult" then
                                    local before = srv.search
                                    srv.search = payload
                                    srv.lastResultAt = os.clock()

                                    if payload.Won and not (before and before.Won) then
                                        srv.wins = srv.wins + 1
                                        print(string.format("[NoctisHub] WON! win #%d | cash %s | radius %.1f",
                                            srv.wins, tostring(payload.CashEarned), tonumber(payload.Radius) or 0))
                                    end
                                elseif channel == "Delta" then
                                    srv.delta = payload
                                elseif channel == "CarCashDrops" then
                                    srv.drops = payload
                                end
                            end

                            -- Drones updates 10 times a second and is useless after
                            -- the first look, keep the buffer for the other channels
                            if channel ~= "Drones" then
                                lastUpdates[#lastUpdates+1] = serialize(table.pack(...), 0, {})
                                if #lastUpdates > 30 then table.remove(lastUpdates, 1) end
                            end
                        end

                        if not env.WDPLog then return end
                        pcall(pushLog, "IN " .. label, ...)
                    end)
                end)

                if ok and conn and registry and registry.track then
                    pcall(registry.track, conn)
                end
            end
        end
    end

    ----------------------------------------------------------------
    -- auto search
    --
    -- Action "Search" checks every car within Radius around the player and
    -- answers with SearchResult (Count, LockedCount, Won). So the scan simply
    -- teleports around the lot and fires it, respecting the server cooldown.
    ----------------------------------------------------------------

    local scanExtra = math.clamp(tonumber(setdata.scanextra) or 0.15, 0, 5)
    local plan = {}
    local planIndex = 0
    local planRadius = 0
    local lastFireAt = 0
    local lastSeenWins = 0

    local function radiusNow()
        if srv.search and tonumber(srv.search.Radius) then return tonumber(srv.search.Radius) end
        if srv.profile and srv.profile.Stats and tonumber(srv.profile.Stats.Radius) then
            return tonumber(srv.profile.Stats.Radius)
        end
        return 45
    end

    local function cooldownNow()
        if srv.search and tonumber(srv.search.Cooldown) then return tonumber(srv.search.Cooldown) end
        if srv.profile and srv.profile.Stats and tonumber(srv.profile.Stats.Cooldown) then
            return tonumber(srv.profile.Stats.Cooldown)
        end
        return 0.6
    end

    -- greedy route: from the current spot always take the nearest car that is
    -- not covered yet, then drop everything inside the search radius
    local function buildPlan(radius)
        local root = getRoot()
        local remaining = {}

        for _, car in ipairs(carList()) do
            local p = posOf(car)
            if p then remaining[#remaining+1] = { car = car, pos = p } end
        end

        local spots = {}
        local lastPos = root and root.Position or (remaining[1] and remaining[1].pos) or nil

        while #remaining > 0 and #spots < 500 do
            local pick, pickIndex = nil, nil
            local bestDist = math.huge

            for i, p in ipairs(remaining) do
                local d = lastPos and (p.pos - lastPos).Magnitude or 0
                if d < bestDist then bestDist, pick, pickIndex = d, p, i end
            end

            if not pick then break end

            spots[#spots+1] = pick.pos
            lastPos = pick.pos

            local kept = {}
            for i, p in ipairs(remaining) do
                if i ~= pickIndex and (p.pos - pick.pos).Magnitude > radius then
                    kept[#kept+1] = p
                end
            end
            remaining = kept
        end

        return spots
    end

    local function sortPlanFromPlayer()
        local root = getRoot()
        if not root or #plan == 0 then return end

        local copy = {}
        for i = 1, #plan do copy[i] = plan[i] end

        -- keep a nearest neighbour order so the first search happens close by
        local pos = root.Position
        local out = {}

        while #copy > 0 do
            local best, bestIndex, bestDist = nil, nil, math.huge
            for i, p in ipairs(copy) do
                local d = (p - pos).Magnitude
                if d < bestDist then bestDist, best, bestIndex = d, p, i end
            end

            out[#out+1] = best
            pos = best
            table.remove(copy, bestIndex)
        end

        plan = out
    end

    local function statusText()
        local profile = srv.profile
        local search = srv.search

        local parts = {}
        parts[#parts+1] = "wins " .. srv.wins
        parts[#parts+1] = string.format("radius %.1f", radiusNow())
        parts[#parts+1] = string.format("cooldown %.2fs", cooldownNow())
        parts[#parts+1] = string.format("plan %d/%d", planIndex, #plan)

        if profile then
            parts[#parts+1] = "cash " .. tostring(profile.Cash)
            parts[#parts+1] = "gems " .. tostring(profile.Gems)
            if profile.Stats then
                parts[#parts+1] = "walk " .. tostring(profile.Stats.WalkSpeed)
                parts[#parts+1] = "drones " .. tostring(profile.Stats.Drones)
            end
        end

        if search then
            parts[#parts+1] = string.format("last: count %s locked %s cash %s won %s",
                tostring(search.Count), tostring(search.LockedCount),
                tostring(search.CashEarned), tostring(search.Won))
        end

        return table.concat(parts, " | ")
    end

    local function searchNow()
        local wait = math.max(0, (cooldownNow() + scanExtra) - (os.clock() - lastFireAt))
        if wait > 0 then task.wait(wait) end

        fireAction("Search")
        lastFireAt = os.clock()
    end

    task.spawn(function()
        while env.NoctisHub == registry do
            if env.WDPScan then
                if srv.wins ~= lastSeenWins then
                    lastSeenWins = srv.wins
                    print("[NoctisHub] win seen, pausing 5s before the next sweep")
                    plan = {}
                    planIndex = 0
                    task.wait(5)
                end

                local radius = radiusNow()

                if #plan == 0 or math.abs(planRadius - radius) > 0.5 then
                    plan = buildPlan(radius)
                    sortPlanFromPlayer()
                    planIndex = 0
                    planRadius = radius
                    print(string.format("[NoctisHub] scan plan: %d spots, radius %.1f", #plan, radius))
                end

                if planIndex >= #plan then
                    print("[NoctisHub] sweep done, rebuilding in 2s")
                    task.wait(2)
                    plan = {}
                else
                    planIndex = planIndex + 1
                    local spot = plan[planIndex]

                    tpTo(spot)
                    task.wait(0.12)

                    local before = srv.lastResultAt
                    searchNow()

                    local deadline = os.clock() + 2.5
                    while srv.lastResultAt == before and os.clock() < deadline do
                        task.wait(0.05)
                    end

                    -- Count 0 means the server still had the old position,
                    -- repeat that spot once instead of losing the coverage
                    if srv.search and tonumber(srv.search.Count) == 0 then
                        task.wait(0.15)
                        tpTo(spot)
                        task.wait(0.15)
                        searchNow()
                    end

                    task.wait(0.05)
                end
            else
                task.wait(0.2)
            end
        end
    end)

    task.spawn(function()
        while true do
            if env.NoctisHub ~= registry then
                flushLog()
                break
            end

            task.wait(5)
            if env.WDPLog and logDirty then flushLog() end
        end
    end)

    ----------------------------------------------------------------
    -- state + module inspection
    ----------------------------------------------------------------

    -- only modules that look like plain data / config, requiring a UI module
    -- could build gui or start effects as a side effect
    local MODULE_NAMES = {
        "Config", "CarCatalog", "CarModels", "MutationIndex", "CarMutations",
        "CarEscapeConfig", "MainShopCatalog", "PermanentUpgrades",
        "GlobalEventCatalog", "CityLayout"
    }

    local function shallow(v, depth, seen)
        depth = depth or 0
        local t = typeof(v)

        if t == "table" then
            if seen[v] then return "<cycle>" end
            if depth >= 2 then return "{...}" end

            seen[v] = true
            local parts = {}
            local n = 0

            for k, val in pairs(v) do
                n = n + 1
                if n > 12 then
                    parts[#parts+1] = "..."
                    break
                end
                parts[#parts+1] = tostring(k) .. "=" .. shallow(val, depth + 1, seen)
            end

            seen[v] = nil
            return "{" .. table.concat(parts, ", ") .. "}"
        end

        if t == "Instance" then return "<" .. v.ClassName .. " " .. v.Name .. ">" end
        if t == "string" then
            if #v > 120 then return string.format("%q..", string.sub(v, 1, 120)) end
            return string.format("%q", v)
        end

        return tostring(v)
    end

    local function readModules()
        local pg = replicatedstorage:FindFirstChild("ParkingGame")
        if not pg then
            print("[NoctisHub] ParkingGame folder missing")
            return
        end

        local L = {}
        local function add(s) L[#L+1] = tostring(s) end
        add("=== ParkingGame modules ===")

        for _, name in ipairs(MODULE_NAMES) do
            local mod = pg:FindFirstChild(name)
            if mod and mod:IsA("ModuleScript") then
                local ok, result = pcall(require, mod)

                if not ok then
                    add(name .. ": require failed -> " .. tostring(result))
                else
                    add(name .. " (" .. typeof(result) .. "): " .. shallow(result, 0, {}))
                end
            else
                add(name .. ": missing")
            end
        end

        publish("module dump", table.concat(L, "\n"))
    end

    ----------------------------------------------------------------
    -- scans
    ----------------------------------------------------------------

    local lastReport = ""

    ----------------------------------------------------------------
    -- ui
    ----------------------------------------------------------------

    elements:Label("Where Did I Park?", section)

    elements:Button("Read Game Modules (Config, CarCatalog, ...)", section, function()
        task.spawn(function()
            local ok, err = pcall(readModules)
            if not ok then print("[NoctisHub] module dump failed: " .. tostring(err)) end
        end)
    end)

    ----------------------------------------------------------------
    elements:Label("Cars", section)

    elements:Toggle("Highlight All Cars", section, setdata.cars, function(v)
        env.WDPCars = v
        setdata.cars = v
        env.setconfig("cars", v)
    end)

    task.spawn(function()
        local wasOn = false

        while env.NoctisHub == registry do
            if env.WDPCars then
                local root = getRoot()
                if root then
                    local rootPos = root.Position
                    local marked = {}

                    for _, car in ipairs(carList()) do
                        local pos = posOf(car)
                        if pos then
                            local d = (pos - rootPos).Magnitude
                            if d <= 250 then
                                marked[car] = true

                                local existing = car:FindFirstChild("BPDropCar")
                                if not existing then
                                    markCar(car, isMutated(car) and Color3.fromRGB(200, 80, 255) or Color3.fromRGB(90, 160, 255))
                                else
                                    local c = isMutated(car) and Color3.fromRGB(200, 80, 255) or Color3.fromRGB(90, 160, 255)
                                    existing.FillColor = c
                                    existing.OutlineColor = c
                                end
                            end
                        end
                    end

                    for _, h in ipairs(carHighlights) do
                        local car = h.Adornee or h.Parent
                        if not car or not marked[car] then
                            pcall(function() h:Destroy() end)
                        end
                    end

                    -- rebuild the list without the destroyed handles
                    local alive = {}
                    for _, h in ipairs(carHighlights) do
                        if h.Parent then alive[#alive+1] = h end
                    end
                    carHighlights = alive
                end

                wasOn = true
                task.wait(1.5)
            else
                if wasOn then
                    clearCarHighlights()
                    wasOn = false
                end
                task.wait(0.5)
            end
        end

        clearCarHighlights()
    end)

    elements:Button("Highlight Mutated Cars", section, function()
        clearCarHighlights()

        local n = 0
        for _, car in ipairs(carList()) do
            if isMutated(car) then
                markCar(car, Color3.fromRGB(200, 80, 255), 0.35)
                print("[NoctisHub] mutated: " .. car.Name .. " @ " .. tostring(posOf(car)))
                n = n + 1
            end
        end

        print("[NoctisHub] " .. n .. " mutated cars highlighted")
    end)

    elements:Button("Clear Car Highlights", section, function()
        clearCarHighlights()
        print("[NoctisHub] car highlights cleared")
    end)

    elements:Button("Show Nearby Car", section, function()
        local car, dist = nearbyCar()
        if not car then
            print("[NoctisHub] no cars found")
            return
        end

        print(string.format("[NoctisHub] nearest: %s | %.0f studs | mutated=%s | attrs: %s",
            car.Name, dist, tostring(isMutated(car)), attrString(attrsOf(car))))
        print("[NoctisHub] path: " .. fullName(car))
    end)

    ----------------------------------------------------------------
    elements:Label("Auto Scan (Action: Search)", section)

    elements:Toggle("Auto Scan", section, setdata.scan, function(v)
        env.WDPScan = v
        setdata.scan = v
        env.setconfig("scan", v)

        if v then
            print("[NoctisHub] auto scan on | " .. statusText())
        else
            print("[NoctisHub] auto scan off")
        end
    end)

    elements:Textbox("Extra delay after cooldown (s)", section, tostring(scanExtra), function(v)
        local n = tonumber(v)
        if not n then return end

        scanExtra = math.clamp(n, 0, 5)
        setdata.scanextra = scanExtra
        env.setconfig("scanextra", scanExtra)
    end)

    elements:Button("Scan Once Now", section, function()
        local before = srv.lastResultAt
        searchNow()

        local deadline = os.clock() + 3
        while srv.lastResultAt == before and os.clock() < deadline do
            task.wait(0.05)
        end

        print("[NoctisHub] scan: " .. statusText())
    end)

    ----------------------------------------------------------------
    elements:Label("Collect (Valuables + Gem Drops)", section)

    elements:Toggle("Auto Collect", section, setdata.collect, function(v)
        env.WDPCollect = v
        setdata.collect = v
        env.setconfig("collect", v)
    end)

    elements:Textbox("Collect Delay (seconds)", section, tostring(collectDelay), function(v)
        local n = tonumber(v)
        if not n then return end

        collectDelay = math.clamp(n, 0.05, 5)
        setdata.delay = collectDelay
        env.setconfig("delay", collectDelay)
    end)

    elements:Button("Collect Nearest Now", section, function()
        local target = nearestCollectible()
        if not target then
            print("[NoctisHub] no valuables or gem drops found")
            return
        end

        tpTo(target.pos)
        task.wait(0.12)
        activate(target.obj, target.kind)
        collectCooldown[target.obj] = os.clock()
        print("[NoctisHub] collected: " .. target.label)
    end)

    elements:Toggle("Highlight Collectibles", section, setdata.highlight, function(v)
        env.WDPHighlight = v
        setdata.highlight = v
        env.setconfig("highlight", v)

        if not v then clearCollectHighlights() end
    end)

    task.spawn(function()
        while env.NoctisHub == registry do
            if env.WDPHighlight then
                local ok, err = pcall(refreshCollectHighlights)
                if not ok then print("[NoctisHub] highlight error: " .. tostring(err)) end
                task.wait(2)
            else
                task.wait(0.5)
            end
        end

        clearCollectHighlights()
    end)

    ----------------------------------------------------------------
    elements:Label("Learn the Action arguments", section)

    local logWasOn = false

    connectIncoming()
    refreshWatched()
end
