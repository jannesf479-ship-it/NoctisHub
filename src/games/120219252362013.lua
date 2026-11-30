-- Ugc - throw trainer (PlaceId 120219252362013)
--
-- Written from a NoctisHub 1.5.5 "Standard" dump of the place (30 000
-- instances, 121 remotes; the remote list was cut off after IceMonster_Join).
--
-- What the dump does tell us:
--   ReplicatedStorage.Remotes            Training_Bonus, RingRush_Reward,
--                                        Throw_MeterStarted, Throw_Revealed,
--                                        Throw_SuperGranted, Shop_*, Gift_*,
--                                        DeepFreeze_*, Dreamland_*, BensDream_*,
--                                        IceMonster_*, Advent_Action (fn),
--                                        BaseSkins_Equip (fn), ...
--   Player stats                         Money, Throw Power, Money/s
--   Player attributes                    BaseSkin, BaseSkinCashMultiplier,
--                                        BaseSkinsOwned, BestIncome,
--                                        CashMultiplier, IncomeRate, PlotIndex
--   Workspace.Biomes.*                   scenery only, no prompts, no tools
--
-- There is no training remote in the part of the list we have, and the game
-- hands the player no tool, so training is a click/hold the player makes with
-- the mouse. That is what "Auto throw" replays: the executor's mouse press,
-- a short hold, then release.
--
-- Server-to-client events (Throw_MeterStarted, Throw_Revealed,
-- Throw_SuperGranted, Notify, Shop_Announce, ...) are never fired from here.
-- Dev_Action and AdminAbuse_* stay untouched.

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

    local autoThrow = setdata.autoThrow and true or false
    local autoSkin = setdata.autoSkin and true or false
    local autoBonus = setdata.autoBonus and true or false

    local holdTime = math.clamp(tonumber(setdata.holdTime) or 0.8, 0.05, 5)
    local throwPause = math.clamp(tonumber(setdata.throwPause) or 0.6, 0.05, 10)
    local maxSkinId = math.clamp(math.floor(tonumber(setdata.maxSkinId) or 40), 1, 500)
    local bonusDelay = math.clamp(tonumber(setdata.bonusDelay) or 45, 10, 600)

    ----------------------------------------------------------------
    -- remotes
    ----------------------------------------------------------------

    local blocked = {
        Dev_Action = true,
        AdminAbuse_Gift = true,
        AdminAbuse_Vote = true,
        TopbarPlus = true,
    }

    local FIRE_GAP = 0.35
    local lastFire = {}

    local function remote(name)
        local folder = replicatedstorage:FindFirstChild("Remotes")
        local r = folder and folder:FindFirstChild(name)
        if r then return r end
        return replicatedstorage:FindFirstChild(name)
    end

    local function fire(name)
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

        local ok, err = pcall(function()
            r:FireServer()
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

    local function statusText()
        local mult = tonumber(stat("CashMultiplier")) or 1

        return string.format(
            "Money %s | %s/s | Best %s | Throw power %s | Cash x%.2f | Plot %s | Skin %s",
            fmt(stat("Money")),
            fmt(stat("IncomeRate")),
            fmt(stat("BestIncome")),
            fmt(stat("Throw Power")),
            mult,
            tostring(stat("PlotIndex") or "-"),
            tostring(stat("BaseSkin") or "-")
        )
    end

    ----------------------------------------------------------------
    -- auto throw (replays the player's own click)
    ----------------------------------------------------------------

    local warnedInput = false
    local warnedHubOpen = false

    local function inputReady()
        return type(mouse1press) == "function" and type(mouse1release) == "function"
    end

    local function hubOpen()
        local win = env.NoctisHub and env.NoctisHub.win
        if not win then return false end
        return win.minimized ~= true
    end

    local function throwOnce()
        if not inputReady() then
            if not warnedInput then
                warnedInput = true
                print("[NoctisHub] this executor has no mouse1press/mouse1release, auto throw needs them")
            end
            return false
        end

        pcall(mouse1press)
        task.wait(holdTime)
        pcall(mouse1release)
        return true
    end

    task.spawn(function()
        while env.NoctisHub == registry do
            if autoThrow then
                if hubOpen() then
                    if not warnedHubOpen then
                        warnedHubOpen = true
                        print("[NoctisHub] auto throw waits while the hub is open - minimise it to let the clicks through")
                    end
                    task.wait(0.3)
                else
                    warnedHubOpen = false
                    throwOnce()
                    task.wait(throwPause)
                end
            else
                warnedHubOpen = false
                task.wait(0.3)
            end
        end
    end)

    ----------------------------------------------------------------
    -- base skins: the game tells us the multiplier, so we try them and keep
    -- whatever scores highest
    ----------------------------------------------------------------

    local skinBusy = false

    local function skinCandidates()
        local raw = stat("BaseSkinsOwned")
        local out = {}

        if type(raw) == "string" and raw ~= "" then
            for token in string.gmatch(raw, "[^,;%s%[%]\"']+") do
                if token ~= "" and token ~= "nil" then out[#out + 1] = tonumber(token) or token end
            end
        elseif type(raw) == "table" then
            for k, v in pairs(raw) do
                out[#out + 1] = tonumber(v) or tonumber(k) or v
            end
        end

        if #out == 0 then
            for i = 1, maxSkinId do out[#out + 1] = i end
        end

        return out
    end

    local function equipSkin(id)
        local rf = remote("BaseSkins_Equip")
        if not rf then
            print("[NoctisHub] BaseSkins_Equip is not in this place")
            return false
        end

        local ok, err = pcall(function()
            rf:InvokeServer(id)
        end)

        if not ok then
            print("[NoctisHub] BaseSkins_Equip(" .. tostring(id) .. ") failed: " .. tostring(err))
            return false
        end
        return true
    end

    local function equipBestSkin()
        if skinBusy then return end
        skinBusy = true

        local before = tonumber(stat("BaseSkinCashMultiplier")) or 1
        local beforeId = stat("BaseSkin")
        local candidates = skinCandidates()

        local bestId, bestMult = nil, before

        for _, id in ipairs(candidates) do
            if env.NoctisHub ~= registry then break end

            equipSkin(id)
            task.wait(0.35)

            local mult = tonumber(stat("BaseSkinCashMultiplier")) or before
            if mult > bestMult then
                bestId = id
                bestMult = mult
            end
        end

        if bestId then
            equipSkin(bestId)
            print(string.format("[NoctisHub] best base skin %s (x%.2f, was x%.2f)", tostring(bestId), bestMult, before))
        else
            if beforeId ~= nil then equipSkin(beforeId) end
            print(string.format("[NoctisHub] no skin beat x%.2f - kept the current one", before))
        end

        skinBusy = false
    end

    task.spawn(function()
        local lastOwned = nil
        local waited = 0

        while env.NoctisHub == registry do
            if autoSkin then
                local owned = tostring(stat("BaseSkinsOwned") or "")
                waited = waited + 2

                if lastOwned == nil or owned ~= lastOwned or waited >= 120 then
                    lastOwned = owned
                    waited = 0
                    equipBestSkin()
                end

                task.wait(2)
            else
                lastOwned = nil
                waited = 0
                task.wait(1)
            end
        end
    end)

    ----------------------------------------------------------------
    -- training bonus
    ----------------------------------------------------------------

    task.spawn(function()
        while env.NoctisHub == registry do
            if autoBonus then
                fire("Training_Bonus")
                task.wait(bonusDelay)
            else
                task.wait(1)
            end
        end
    end)

    ----------------------------------------------------------------
    -- ui
    ----------------------------------------------------------------

    section:Label("Ugc - throw trainer", { size = 15 })
    elements:Paragraph("Throw power, cash and skins from the place's own stats. Auto throw replays your own mouse press, so it waits while this window is open.", section)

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
    elements:Label("Training", section)

    elements:Toggle("Auto throw", section, autoThrow, function(v)
        autoThrow = v
        remember("autoThrow", v)

        if v and hubOpen() then
            print("[NoctisHub] minimise the hub, otherwise the clicks land on this window")
        end
        if v and not inputReady() then
            print("[NoctisHub] this executor cannot press the mouse, auto throw will sit still")
        end
    end)

    elements:Textbox("Hold time (seconds)", section, tostring(holdTime), function(v)
        local n = tonumber(v)
        if not n then return end

        holdTime = math.clamp(n, 0.05, 5)
        remember("holdTime", holdTime)
    end)

    elements:Textbox("Pause between throws (seconds)", section, tostring(throwPause), function(v)
        local n = tonumber(v)
        if not n then return end

        throwPause = math.clamp(n, 0.05, 10)
        remember("throwPause", throwPause)
    end)

    elements:Button("Throw once", section, function()
        if throwOnce() then
            print("[NoctisHub] one throw sent")
        end
    end)

    ----------------------------------------------------------------
    elements:Label("Base skins (auto best)", section)

    elements:Paragraph("The game reports the multiplier of whatever skin you wear, so this walks the skins you own and keeps the highest one. The id range below is only used when the owned list cannot be read.", section)

    elements:Toggle("Auto equip best base skin", section, autoSkin, function(v)
        autoSkin = v
        remember("autoSkin", v)

        if v then
            print("[NoctisHub] checking base skins now | " .. statusText())
        end
    end)

    elements:Textbox("Highest skin id to try", section, tostring(maxSkinId), function(v)
        local n = tonumber(v)
        if not n then return end

        maxSkinId = math.clamp(math.floor(n), 1, 500)
        remember("maxSkinId", maxSkinId)
    end)

    elements:Button("Equip best base skin now", section, function()
        task.spawn(equipBestSkin)
    end)

    ----------------------------------------------------------------
    elements:Label("Training bonus", section)

    elements:Toggle("Auto claim training bonus", section, autoBonus, function(v)
        autoBonus = v
        remember("autoBonus", v)
    end)

    elements:Textbox("Bonus claim delay (seconds)", section, tostring(bonusDelay), function(v)
        local n = tonumber(v)
        if not n then return end

        bonusDelay = math.clamp(n, 10, 600)
        remember("bonusDelay", bonusDelay)
    end)

    elements:Button("Claim training bonus now", section, function()
        fire("Training_Bonus")
    end)

    elements:Button("Claim ring rush reward", section, function()
        fire("RingRush_Reward")
    end)

    print("[NoctisHub] Ugc throw module ready | " .. statusText())
end
