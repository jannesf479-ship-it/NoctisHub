-- Ugc - keycap merge idle (PlaceId 113823901734705)
--
-- Written from a NoctisHub 1.5.4 dump of the place (22 046 instances, 61
-- remotes). Nothing here does the game's work for free: every button fires a
-- remote the client already owns and lets the server decide.
--
-- Structure seen in the dump:
--   ReplicatedStorage.Remotes         RemoteEvents (DailyRewardClaim, OfflineClaim,
--                                     ChestClaim, ChestDiscard, ChestUnlock,
--                                     RebirthAction, GemUpgradeAction,
--                                     IndexRewardClaim, PinataHit, BallPickupEvent,
--                                     GoHome, SetSetting, ...)
--   Workspace.Map.Base / Base2..Base6  BuyPad, MergePad, UpgradeBuyTier,
--                                     UpgradePerSecond, 2xClicks, AutoCollect,
--                                     AutoMoney, FinishNow, DeskWorker, Chests
--   Workspace.Chests                  dropped chest models
--   Workspace.PlinkoVisuals           Plinko_Base..Base6, BindableEvents Drop/Landed
--   Attributes                        Keycaps, Money, BallsProduced, BuyTier,
--                                     ChestNextDropAt, DailyStreak, DailyClaimedToday
--
-- The claims that matter to the server take no arguments in the dump, so they
-- are fired empty. ChestUnlock is the Robux purchase and is never fired, and
-- AdminCommand, FilmCommand, AnalyticsPing, NiteTrack, NiteDataRemote and
-- ExperienceRestart are off limits.

return function(section, data)
    local elements = getgenv().elements or error("[NoctisHub] run init.lua first", 0)
    local env = getgenv()
    local registry = env.NoctisHub

    local players = game:GetService("Players")
    local replicatedstorage = game:GetService("ReplicatedStorage")
    local plr = players.LocalPlayer

    local place = tostring(game.PlaceId)

    ----------------------------------------------------------------
    -- saved settings
    ----------------------------------------------------------------

    local setdata = data[place] or {}
    data[place] = setdata

    local function remember(key, value)
        setdata[key] = value
        if env.setconfig then
            env.setconfig(key, value)
        end
    end

    local autoDaily = setdata.autoDaily and true or false
    local autoOffline = setdata.autoOffline and true or false
    local autoChest = setdata.autoChest and true or false
    local autoPinata = setdata.autoPinata and true or false
    local autoRebirth = setdata.autoRebirth and true or false

    local pinataDelay = math.clamp(tonumber(setdata.pinataDelay) or 1, 0.25, 10)
    local rebirthDelay = math.clamp(tonumber(setdata.rebirthDelay) or 60, 15, 900)
    local indexFrom = math.clamp(math.floor(tonumber(setdata.indexFrom) or 1), 1, 500)
    local indexTo = math.clamp(math.floor(tonumber(setdata.indexTo) or 25), 1, 500)
    if indexTo < indexFrom then indexTo = indexFrom end

    ----------------------------------------------------------------
    -- remotes
    ----------------------------------------------------------------

    local blocked = {
        AdminCommand = true,
        FilmCommand = true,
        AnalyticsPing = true,
        NiteTrack = true,
        NiteDataRemote = true,
        ChestUnlock = true,
        ExperienceRestart = true,
    }

    local FIRE_GAP = 0.35
    local lastFire = {}

    local function remote(name)
        local folder = replicatedstorage:FindFirstChild("Remotes")
        local r = folder and folder:FindFirstChild(name)
        if r then return r end
        return replicatedstorage:FindFirstChild(name)
    end

    local function fire(name, ...)
        if blocked[name] then return false end

        local r = remote(name)
        if not r then
            print("[NoctisHub] " .. name .. " is not in this place")
            return false
        end

        local now = os.clock()
        if lastFire[name] and now - lastFire[name] < FIRE_GAP then
            return false
        end
        lastFire[name] = now

        local args = { ... }
        local ok, err = pcall(function()
            r:FireServer(table.unpack(args))
        end)

        if not ok then
            print("[NoctisHub] " .. name .. " failed: " .. tostring(err))
        end

        return ok
    end

    ----------------------------------------------------------------
    -- state
    ----------------------------------------------------------------

    local function stat(name)
        local ok, v = pcall(function() return plr:GetAttribute(name) end)
        if ok and v ~= nil then return v end

        local ls = plr:FindFirstChild("leaderstats")
        local field = ls and ls:FindFirstChild(name)
        return field and field.Value or nil
    end

    local function fmt(n)
        if type(n) ~= "number" then return tostring(n) end
        if n ~= n or n == math.huge or n == -math.huge then return tostring(n) end

        local units = {
            { 1e15, "Q" }, { 1e12, "T" }, { 1e9, "B" },
            { 1e6, "M" }, { 1e3, "K" },
        }

        local abs = math.abs(n)
        for _, u in ipairs(units) do
            if abs >= u[1] then
                local scaled = n / u[1]
                if math.abs(scaled) >= 100 then
                    return string.format("%.0f%s", scaled, u[2])
                end
                return string.format("%.2f%s", scaled, u[2])
            end
        end

        if n == math.floor(n) then return string.format("%d", n) end
        return string.format("%.1f", n)
    end

    local function chestCount()
        local folder = workspace:FindFirstChild("Chests")
        if not folder then return 0 end

        local n = 0
        for _, c in ipairs(folder:GetChildren()) do
            if string.find(string.lower(c.Name), "chest") then n = n + 1 end
        end
        return n
    end

    local function pinataCount()
        local n = 0
        for _, c in ipairs(workspace:GetChildren()) do
            if string.find(string.lower(c.Name), "pinata") then n = n + 1 end
        end
        return n
    end

    local function nextChest()
        local at = tonumber(stat("ChestNextDropAt")) or 0
        if at <= 0 then return nil end

        local left = at - os.time()
        if left <= 0 then return "due" end
        if left < 120 then return string.format("%ds", math.floor(left)) end
        return string.format("%dm", math.floor(left / 60))
    end

    local function statusText()
        local chest = nextChest()

        return string.format(
            "Keycaps %s | Money %s | Buy tier %s | Balls %s | Chests %d%s | Daily %s (streak %s) | Piñata %d",
            fmt(stat("Keycaps")),
            fmt(stat("Money")),
            tostring(stat("BuyTier") or "-"),
            fmt(stat("BallsProduced")),
            chestCount(),
            chest and (" next " .. chest) or "",
            stat("DailyClaimedToday") and "claimed" or "open",
            tostring(stat("DailyStreak") or "-"),
            pinataCount()
        )
    end

    ----------------------------------------------------------------
    -- automation
    ----------------------------------------------------------------

    -- the daily remote is latched on the game's own claim flag instead of being
    -- fired on a timer
    task.spawn(function()
        local tries = 0

        while env.NoctisHub == registry do
            if autoDaily and stat("DailyClaimedToday") == false and tries < 3 then
                if fire("DailyRewardClaim") then
                    tries = tries + 1
                end
            elseif stat("DailyClaimedToday") == true then
                tries = 0
            end

            task.wait(5)
        end
    end)

    -- offline earnings: once shortly after enabling, then a few minutes apart,
    -- the server decides whether there is anything to pay out
    task.spawn(function()
        local first = 4

        while env.NoctisHub == registry do
            if autoOffline then
                if first > 0 then
                    task.wait(first)
                    first = 0
                end

                fire("OfflineClaim")
                task.wait(300)
            else
                first = 4
                task.wait(1)
            end
        end
    end)

    -- chests are claimed one model at a time, so a chest that is already gone
    -- is never claimed twice
    task.spawn(function()
        local claimed = {}

        while env.NoctisHub == registry do
            if autoChest then
                local folder = workspace:FindFirstChild("Chests")
                if folder then
                    for _, c in ipairs(folder:GetChildren()) do
                        if not claimed[c] and string.find(string.lower(c.Name), "chest") then
                            if fire("ChestClaim") then
                                claimed[c] = true
                            end
                        end
                    end
                end

                task.wait(2)
            else
                claimed = {}
                task.wait(1)
            end
        end
    end)

    task.spawn(function()
        while env.NoctisHub == registry do
            if autoPinata and pinataCount() > 0 then
                fire("PinataHit")
                task.wait(pinataDelay)
            else
                task.wait(0.5)
            end
        end
    end)

    -- rebirth resets the run, so it is off until the player turns it on
    task.spawn(function()
        while env.NoctisHub == registry do
            if autoRebirth then
                fire("RebirthAction")
                task.wait(rebirthDelay)
            else
                task.wait(1)
            end
        end
    end)

    ----------------------------------------------------------------
    -- ui
    ----------------------------------------------------------------

    section:Label("Ugc - keycap merge", { size = 15 })
    elements:Paragraph("Merge keycaps, open chests, and let the piñata take a few hits. Chest unlocks and admin remotes are never touched.", section)

    -- a wrapped label returns its row, the text label lives inside it
    local statusRow = elements:Label(statusText(), section, { size = 11, wrap = true })
    local statusLabel = nil
    if statusRow then
        local ok, found = pcall(function() return statusRow:FindFirstChildWhichIsA("TextLabel") end)
        if ok then statusLabel = found end
    end

    task.spawn(function()
        while env.NoctisHub == registry do
            local ok, text = pcall(statusText)
            if ok and statusLabel then
                pcall(function() statusLabel.Text = text end)
            end
            task.wait(2)
        end
    end)

    ----------------------------------------------------------------
    elements:Label("Daily and offline", section)

    elements:Toggle("Auto claim daily reward", section, autoDaily, function(v)
        autoDaily = v
        remember("autoDaily", v)

        if v and stat("DailyClaimedToday") == true then
            print("[NoctisHub] daily is claimed already, waiting for the reset")
        end
    end)

    elements:Button("Claim daily now", section, function()
        fire("DailyRewardClaim")
    end)

    elements:Toggle("Auto claim offline earnings", section, autoOffline, function(v)
        autoOffline = v
        remember("autoOffline", v)
    end)

    elements:Button("Claim offline earnings now", section, function()
        fire("OfflineClaim")
    end)

    ----------------------------------------------------------------
    elements:Label("Chests", section)

    elements:Toggle("Auto claim chests on the map", section, autoChest, function(v)
        autoChest = v
        remember("autoChest", v)
    end)

    elements:Button("Claim chest now", section, function()
        fire("ChestClaim")
    end)

    elements:Button("Discard chest", section, function()
        fire("ChestDiscard")
    end)

    ----------------------------------------------------------------
    elements:Label("Piñata", section)

    elements:Toggle("Auto hit piñata", section, autoPinata, function(v)
        autoPinata = v
        remember("autoPinata", v)

        if v and pinataCount() == 0 then
            print("[NoctisHub] no piñata in the workspace right now")
        end
    end)

    elements:Textbox("Hit delay (seconds)", section, tostring(pinataDelay), function(v)
        local n = tonumber(v)
        if not n then return end

        pinataDelay = math.clamp(n, 0.25, 10)
        remember("pinataDelay", pinataDelay)
    end)

    elements:Button("Hit piñata once", section, function()
        fire("PinataHit")
    end)

    ----------------------------------------------------------------
    elements:Label("Rebirth", section)

    elements:Toggle("Auto rebirth", section, autoRebirth, function(v)
        autoRebirth = v
        remember("autoRebirth", v)
    end)

    elements:Textbox("Rebirth delay (seconds)", section, tostring(rebirthDelay), function(v)
        local n = tonumber(v)
        if not n then return end

        rebirthDelay = math.clamp(n, 15, 900)
        remember("rebirthDelay", rebirthDelay)
    end)

    elements:Button("Rebirth once", section, function()
        fire("RebirthAction")
    end)

    ----------------------------------------------------------------
    elements:Label("Index rewards", section)

    elements:Paragraph("Every index entry is claimed with its own number, so the range is paced a little under two per second.", section)

    elements:Textbox("From index", section, tostring(indexFrom), function(v)
        local n = tonumber(v)
        if not n then return end

        indexFrom = math.clamp(math.floor(n), 1, 500)
        if indexTo < indexFrom then indexTo = indexFrom end
        remember("indexFrom", indexFrom)
        remember("indexTo", indexTo)
    end)

    elements:Textbox("To index", section, tostring(indexTo), function(v)
        local n = tonumber(v)
        if not n then return end

        indexTo = math.clamp(math.floor(n), 1, 500)
        if indexTo < indexFrom then indexTo = indexFrom end
        remember("indexFrom", indexFrom)
        remember("indexTo", indexTo)
    end)

    elements:Button("Claim index rewards in range", section, function()
        task.spawn(function()
            print("[NoctisHub] index rewards " .. indexFrom .. " .. " .. indexTo)

            for i = indexFrom, indexTo do
                if env.NoctisHub ~= registry then break end
                fire("IndexRewardClaim", i)
                task.wait(0.45)
            end
        end)
    end)

    ----------------------------------------------------------------
    elements:Label("Other", section)

    elements:Button("Upgrade a gem", section, function()
        fire("GemUpgradeAction")
    end)

    elements:Button("Collect keycap balls", section, function()
        fire("BallPickupEvent")
    end)

    elements:Button("Go home", section, function()
        fire("GoHome")
    end)

    elements:Button("Drop a plinko ball", section, function()
        local visuals = workspace:FindFirstChild("PlinkoVisuals")
        local base = visuals and (visuals:FindFirstChild("Plinko_Base") or visuals:FindFirstChild("Plinko_Base1"))
        local drop = base and base:FindFirstChild("Drop")

        if not drop then
            print("[NoctisHub] no plinko board loaded yet")
            return
        end

        local ok, err = pcall(function() drop:Fire() end)
        if not ok then
            print("[NoctisHub] plinko drop failed: " .. tostring(err))
        end
    end)

    print("[NoctisHub] Ugc module ready | " .. statusText())
end
