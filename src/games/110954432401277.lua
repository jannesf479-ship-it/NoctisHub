-- Needle In A Haystack (PlaceId 110954432401277) -- lobby
--
-- The haystack itself runs in a match place, ActiveRun is empty while sitting
-- in the lobby. This module covers everything the lobby exposes:
--
--   ReplicatedStorage.Lobby.Remotes
--     RemoteFunction ClassAction        class select / class info
--     RemoteEvent    SettingsUpdate    SfxVolume / MusicVolume
--     RemoteFunction EventRsvpCheck     read the current event RSVP state
--     RemoteEvent    EventRsvpDone      RSVP for the event
--     RemoteFunction GemDailyClaim      daily gem chest
--     RemoteEvent    OpenMenu/CloseMenu UI
--     RemoteEvent    CreateGame         start a run
--     RemoteEvent    CancelHold
--     RemoteEvent    LeaveSquad
--     RemoteEvent    Membership
--     RemoteEvent    Rejoin
--
-- Player attributes: Gems, DailyStreak, DailyNextAt, DailyClaimable, DailyDay,
-- DailyAmounts, ClassKey, ClassSlots, GroupRewardState, PB_* and Rank_*,
-- SfxVolume, MusicVolume, ActiveRun.

return function(section, data)
    local elements = getgenv().elements or error("[NoctisHub] run init.lua first", 0)
    local env = getgenv()
    local registry = env.NoctisHub

    local players = game:GetService("Players")
    local replicatedstorage = game:GetService("ReplicatedStorage")
    local httpservice = game:GetService("HttpService")
    local plr = players.LocalPlayer

    env.NIHDaily = false
    env.NIHGroup = false

    local setdata = data[tostring(game.PlaceId)] or {}
    setdata.daily = setdata.daily or false
    setdata.group = setdata.group or false
    setdata.args = setdata.args or ""
    setdata.class = setdata.class or ""
    data[tostring(game.PlaceId)] = setdata
    writefile("NoctisHub/Config.json", httpservice:JSONEncode(data))

    ----------------------------------------------------------------
    -- helpers
    ----------------------------------------------------------------

    local function getRoot()
        local char = plr.Character
        return char and char:FindFirstChild("HumanoidRootPart")
    end

    local function lobby()
        return replicatedstorage:FindFirstChild("Lobby")
    end

    local function remotesFolder()
        local l = lobby()
        return l and l:FindFirstChild("Remotes")
    end

    local function remote(name)
        local f = remotesFolder()
        return f and f:FindFirstChild(name)
    end

    local function attr(name)
        local ok, v = pcall(function() return plr:GetAttribute(name) end)
        if ok then return v end
        return nil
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

    local function tpTo(pos)
        local root = getRoot()
        if not root or not pos then return false end

        return pcall(function()
            root.CFrame = CFrame.new(pos + Vector3.new(0, 3, 0))
            root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
            root.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
        end)
    end

    local lastReport = ""

    ----------------------------------------------------------------
    -- remote helpers
    ----------------------------------------------------------------

    -- parses "1, hello, true, {\"a\":1}" into real arguments
    local function parseArgs(text)
        text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if text == "" then return {} end

        local out = {}

        for piece in string.gmatch(text .. ",", "([^,]*),") do
            local v = piece:gsub("^%s+", ""):gsub("%s+$", "")

            if v == "true" then
                out[#out+1] = true
            elseif v == "false" then
                out[#out+1] = false
            elseif v == "nil" then
                out[#out+1] = nil
            elseif tonumber(v) then
                out[#out+1] = tonumber(v)
            elseif (v:sub(1, 1) == "{" and v:sub(-1) == "}") or (v:sub(1, 1) == "[" and v:sub(-1) == "]") then
                local ok, decoded = pcall(function() return httpservice:JSONDecode(v) end)
                if ok then out[#out+1] = decoded else out[#out+1] = v end
            elseif (v:sub(1, 1) == "\"" and v:sub(-1) == "\"") then
                out[#out+1] = v:sub(2, -2)
            else
                out[#out+1] = v
            end
        end

        return out
    end

    local function callRemote(name, method, argsText)
        local r = remote(name)
        if not r then
            print("[NoctisHub] remote not found: " .. tostring(name))
            return nil
        end

        local args = parseArgs(argsText)

        if method == "InvokeServer" then
            if not r:IsA("RemoteFunction") then
                print("[NoctisHub] " .. name .. " is a " .. r.ClassName .. ", use FireServer")
                return nil
            end

            local ok, result = pcall(function()
                return r:InvokeServer(table.unpack(args, 1, #args))
            end)

            if not ok then
                print("[NoctisHub] " .. name .. " invoke failed: " .. tostring(result))
                return nil
            end

            print("[NoctisHub] " .. name .. " returned: " .. tostring(result))
            return result
        end

        if not r:IsA("RemoteEvent") and not r:IsA("UnreliableRemoteEvent") then
            print("[NoctisHub] " .. name .. " is a " .. r.ClassName .. ", use InvokeServer")
            return nil
        end

        local ok, err = pcall(function()
            r:FireServer(table.unpack(args, 1, #args))
        end)

        print("[NoctisHub] " .. name .. (ok and " fired" or (" failed: " .. tostring(err))))
        return ok
    end

    ----------------------------------------------------------------
    -- daily gems
    ----------------------------------------------------------------

    local function dailyAmounts()
        local raw = attr("DailyAmounts")
        if type(raw) == "table" then return raw end
        if type(raw) == "string" then
            local ok, decoded = pcall(function() return httpservice:JSONDecode(raw) end)
            if ok and type(decoded) == "table" then return decoded end
        end
        return {}
    end

    local function daysLeft()
        local nextAt = tonumber(attr("DailyNextAt"))
        if not nextAt then return nil end
        return math.max(0, nextAt - os.time())
    end

    local function dailyStatus()
        local left = daysLeft()
        local amounts = dailyAmounts()
        local day = tonumber(attr("DailyDay")) or 1

        return string.format("day %d | claimable %s | next in %s | rewards %s",
            day,
            tostring(attr("DailyClaimable")),
            left and (math.floor(left / 60) .. "m " .. (left % 60) .. "s") or "?",
            #amounts > 0 and table.concat(amounts, "/") or "?")
    end

    local function claimDaily(silent)
        local r = remote("GemDailyClaim")
        if not r then
            print("[NoctisHub] GemDailyClaim remote missing")
            return nil
        end

        local g0 = tonumber(attr("Gems")) or 0
        local ok, result = pcall(function() return r:InvokeServer() end)

        if not ok then
            print("[NoctisHub] daily claim failed: " .. tostring(result))
            return nil
        end

        task.wait(0.6)
        local g1 = tonumber(attr("Gems")) or 0

        if not silent then
            print(string.format("[NoctisHub] daily claim -> %s | gems %d -> %d (%+d) | %s",
                tostring(result), g0, g1, g1 - g0, dailyStatus()))
        end

        return result
    end

    task.spawn(function()
        while env.NoctisHub == registry do
            if env.NIHDaily then
                local claimable = attr("DailyClaimable") == true
                local left = daysLeft()

                if claimable or (left and left <= 0) then
                    claimDaily(false)
                    task.wait(3)
                end

                task.wait(5)
            else
                task.wait(0.5)
            end
        end
    end)

    ----------------------------------------------------------------
    -- group reward
    ----------------------------------------------------------------

    local function groupPrompt()
        local groupReward = workspace:FindFirstChild("GroupReward")
        if not groupReward then return nil end

        local hay = groupReward:FindFirstChild("HayPlinth")
        if not hay then return nil end

        return hay:FindFirstChild("GroupRewardPrompt", true)
    end

    local function claimGroupReward()
        local prompt = groupPrompt()
        if not prompt then
            print("[NoctisHub] GroupRewardPrompt not found")
            return false
        end

        local pos = posOf(prompt.Parent)
        if pos then
            tpTo(pos)
            task.wait(0.15)
        end

        pcall(function()
            if prompt.HoldDuration > 0 then prompt.HoldDuration = 0 end
            if prompt.MaxActivationDistance < 100 then prompt.MaxActivationDistance = 100 end
        end)

        if fireproximityprompt then pcall(fireproximityprompt, prompt) end
        print("[NoctisHub] fired GroupRewardPrompt | state " .. tostring(attr("GroupRewardState")))
        return true
    end

    task.spawn(function()
        while env.NoctisHub == registry do
            if env.NIHGroup then
                local state = tostring(attr("GroupRewardState"))
                if state == "claimable" or state == "ready" or state == "unclaimed" then
                    claimGroupReward()
                    task.wait(5)
                end

                task.wait(4)
            else
                task.wait(0.5)
            end
        end
    end)

    ----------------------------------------------------------------
    -- classes
    ----------------------------------------------------------------

    local classChoices = {}

    local function classesModule()
        return replicatedstorage:FindFirstChild("Classes")
    end

    local function collectClassNames()
        local out = {}
        local mod = classesModule()

        if mod then
            local ok, result = pcall(require, mod)
            if ok and type(result) == "table" then
                for k, v in pairs(result) do
                    if type(k) == "string" then
                        out[#out+1] = k
                    elseif type(v) == "table" and type(v.Name) == "string" then
                        out[#out+1] = v.Name
                    end
                end
            end
        end

        if #out == 0 then
            local slots = attr("ClassSlots")
            if type(slots) == "table" and type(slots.slots) == "table" then
                for _, n in ipairs(slots.slots) do out[#out+1] = tostring(n) end
            elseif type(slots) == "string" then
                local ok, decoded = pcall(function() return httpservice:JSONDecode(slots) end)
                if ok and type(decoded) == "table" and type(decoded.slots) == "table" then
                    for _, n in ipairs(decoded.slots) do out[#out+1] = tostring(n) end
                end
            end
        end

        if #out == 0 then out = { "drifter" } end

        table.sort(out)
        return out
    end

    local function tryClassAction(className)
        local r = remote("ClassAction")
        if not r then
            print("[NoctisHub] ClassAction remote missing")
            return false
        end

        local attempts = {
            { "Select", className },
            { "select", className },
            { "SetClass", className },
            { "Equip", className },
            { className },
        }

        for _, args in ipairs(attempts) do
            local label = {}
            for i = 1, #args do label[i] = tostring(args[i]) end

            local ok, result = pcall(function()
                return r:InvokeServer(table.unpack(args))
            end)

            print(string.format("[NoctisHub] ClassAction(%s) -> %s",
                table.concat(label, ", "),
                ok and tostring(result) or ("error " .. tostring(result))))

            if ok and result ~= nil and result ~= false then
                if className and type(result) == "table" and result.Success == false then
                    -- keep trying, the server rejected that shape
                else
                    return true
                end
            end

            task.wait(0.2)
        end

        return false
    end

    ----------------------------------------------------------------
    -- reports
    ----------------------------------------------------------------

    ----------------------------------------------------------------
    -- ui
    ----------------------------------------------------------------

    elements:Label("Needle In A Haystack (Lobby)", section)
    elements:Label("The haystack runs in the match place, this tab handles the lobby.", section)

    elements:Label("Daily", section)

    elements:Button("Claim Daily Gems", section, function()
        claimDaily(false)
    end)

    elements:Toggle("Auto Claim Daily", section, setdata.daily, function(v)
        env.NIHDaily = v
        setdata.daily = v
        env.setconfig("daily", v)

        print("[NoctisHub] auto daily " .. (v and "on" or "off") .. " | " .. dailyStatus())
    end)

    elements:Label("Group reward", section)

    elements:Button("Claim Group Reward", section, function()
        claimGroupReward()
    end)

    elements:Toggle("Auto Claim Group Reward", section, setdata.group, function(v)
        env.NIHGroup = v
        setdata.group = v
        env.setconfig("group", v)

        print("[NoctisHub] auto group reward " .. (v and "on (state " .. tostring(attr("GroupRewardState")) .. ")" or "off"))
    end)

    elements:Label("Class", section)

    elements:Button("Show Class Info", section, function()
        print("[NoctisHub] ClassKey: " .. tostring(attr("ClassKey")))
        print("[NoctisHub] ClassSlots: " .. tostring(attr("ClassSlots")))
        print("[NoctisHub] classes found: " .. table.concat(collectClassNames(), ", "))

        local r = remote("ClassAction")
        if r then
            local ok, result = pcall(function() return r:InvokeServer() end)
            print("[NoctisHub] ClassAction() -> " .. (ok and tostring(result) or ("error " .. tostring(result))))
        end
    end)

    classChoices = collectClassNames()

    if #classChoices > 0 then
        elements:Dropdown("Class", section, classChoices, attr("ClassKey") or classChoices[1], function(v)
            setdata.class = v
            env.setconfig("class", v)
            print("[NoctisHub] class selected in the menu: " .. tostring(v))
        end)
    end

    elements:Button("Apply Selected Class", section, function()
        local name = setdata.class or attr("ClassKey") or (classChoices[1] or "drifter")
        print("[NoctisHub] trying to switch class to " .. tostring(name))
        local ok = tryClassAction(name)
        task.wait(0.5)
        print("[NoctisHub] ClassKey now: " .. tostring(attr("ClassKey")) .. (ok and "" or " (all shapes rejected)"))
    end)

    elements:Label("Events and settings", section)

    elements:Button("Check Event RSVP", section, function()
        local r = remote("EventRsvpCheck")
        if not r then
            print("[NoctisHub] EventRsvpCheck missing")
            return
        end

        local ok, result = pcall(function() return r:InvokeServer() end)
        print("[NoctisHub] EventRsvpCheck -> " .. (ok and tostring(result) or ("error " .. tostring(result))))
    end)

    elements:Button("RSVP To Event", section, function()
        local r = remote("EventRsvpDone")
        if not r then
            print("[NoctisHub] EventRsvpDone missing")
            return
        end

        pcall(function() r:FireServer() end)
        print("[NoctisHub] RSVP fired")
    end)

    elements:Button("Show Audio Settings", section, function()
        print(string.format("[NoctisHub] SfxVolume %s | MusicVolume %s",
            tostring(attr("SfxVolume")), tostring(attr("MusicVolume"))))
    end)

    elements:Label("Lobby actions", section)

    elements:Button("Create Game", section, function()
        callRemote("CreateGame", "FireServer", "")
    end)

    elements:Button("Cancel Hold", section, function()
        callRemote("CancelHold", "FireServer", "")
    end)

    elements:Button("Leave Squad", section, function()
        callRemote("LeaveSquad", "FireServer", "")
    end)

    elements:Button("Membership", section, function()
        callRemote("Membership", "FireServer", "")
    end)

    elements:Button("Rejoin", section, function()
        callRemote("Rejoin", "FireServer", "")
    end)

end
