--[[
    NoctisHub :: dumper.lua  (v2 — full game scan)

    What it produces, depending on the mode:

        summary      service, instance, part, model, script, remote, prompt,
                     click-detector and player counts
        workspace    the actual instance tree with class names, values,
                     attributes, prompt actions and part sizes
        replicated   the ReplicatedStorage tree (where the remotes live)
        remotes      every RemoteEvent / RemoteFunction / UnreliableRemoteEvent
                     grouped by parent folder, with BindableEvents alongside
        prompts      proximity prompts: text, hold time, enabled
        clicks       click detectors and touch transmitters
        scripts      every Script / LocalScript / ModuleScript path
        gui          PlayerGui tree and CoreGui top level
        services     every service that has children, with counts
        players      name, display name, user id, team, distance, ping
        you          character stats, leaderstats, attributes, tools
        lighting     brightness, clock time, ambient, fog, atmosphere

    Modes are the same scan with different depth/budget caps and different
    section defaults, so "Quick" stays instant and "Everything" is the whole
    game. Any section can be forced on or off per dump.

        local text, info = dumper.run({ mode = "Full", sections = { gui = true } })
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Lighting = game:GetService("Lighting")

local LP = Players.LocalPlayer

local dumper = {}

----------------------------------------------------------------
-- modes
----------------------------------------------------------------

-- ordered, so the ui can build its dropdown straight from this
dumper.modes = {
    { name = "Quick", desc = "counts, remotes and prompts only - for writing a module fast" },
    { name = "Standard", desc = "adds the workspace tree, tools, players and your values" },
    { name = "Full", desc = "adds ReplicatedStorage, scripts, guis, click detectors, services" },
    { name = "Everything", desc = "no depth limit, attributes on every instance, lighting" },
}

local BASE_SECTIONS = {
    remotes = true,
    prompts = true,
    clicks = false,
    workspace = false,
    replicated = false,
    scripts = false,
    gui = false,
    services = false,
    players = false,
    values = false,
    tools = false,
    lighting = false,
    attributes = false,
}

local MODES = {
    Quick = {
        depth = 2,
        budget = 8000,
        caps = { remotes = 60, prompts = 40, clicks = 20, scripts = 20, groups = 40 },
        sections = { remotes = true, prompts = true },
    },
    Standard = {
        depth = 5,
        budget = 30000,
        caps = { remotes = 140, prompts = 90, clicks = 60, scripts = 60, groups = 90 },
        sections = { remotes = true, prompts = true, workspace = true, players = true, values = true, tools = true },
    },
    Full = {
        depth = 9,
        budget = 80000,
        caps = { remotes = 300, prompts = 200, clicks = 150, scripts = 200, groups = 200 },
        sections = {
            remotes = true, prompts = true, workspace = true, replicated = true,
            players = true, values = true, tools = true, scripts = true, gui = true,
            services = true, clicks = true,
        },
    },
    Everything = {
        depth = 64,
        budget = 250000,
        caps = { remotes = 1000, prompts = 1000, clicks = 1000, scripts = 1000, groups = 500 },
        attributes = true,
        sizes = true,
        sections = {
            remotes = true, prompts = true, workspace = true, replicated = true,
            players = true, values = true, tools = true, scripts = true, gui = true,
            services = true, clicks = true, lighting = true, attributes = true,
        },
    },
}

dumper.MODES = MODES

local NOISE_CLASSES = {
    UIListLayout = true, UIGridLayout = true, UIPadding = true, UICorner = true,
    UIStroke = true, UIGradient = true, UIAspectRatioConstraint = true,
    UISizeConstraint = true, UITextSizeConstraint = true, UIScale = true,
    UIFlexItem = true,
}

local REMOTE_CLASSES = {
    RemoteEvent = true,
    RemoteFunction = true,
    UnreliableRemoteEvent = true,
    BindableEvent = true,
    BindableFunction = true,
}

local SCRIPT_CLASSES = {
    Script = true,
    LocalScript = true,
    ModuleScript = true,
}

----------------------------------------------------------------
-- small helpers
----------------------------------------------------------------

local function push(out, text)
    out[#out + 1] = text
end

local function num(n)
    -- 12345 -> 12,345
    local s = tostring(math.floor(tonumber(n) or 0))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

local function shortPath(inst, stopAt)
    local ok, full = pcall(function() return inst:GetFullName() end)
    if not ok or not full then return tostring(inst.Name) end
    if stopAt then
        local trimmed = full:gsub("^" .. stopAt .. "%.", "")
        return trimmed
    end
    return full
end

local function attributesOf(inst, limit)
    if not inst.GetAttributes then return nil end
    local ok, attrs = pcall(function() return inst:GetAttributes() end)
    if not ok or type(attrs) ~= "table" then return nil end

    local names = {}
    for name in pairs(attrs) do names[#names + 1] = name end
    if #names == 0 then return nil end
    table.sort(names)

    local parts = {}
    for i = 1, math.min(#names, limit or 4) do
        local name = names[i]
        parts[#parts + 1] = name .. "=" .. tostring(attrs[name])
    end
    if #names > #parts then parts[#parts + 1] = "+" .. (#names - #parts) end
    return " {" .. table.concat(parts, ", ") .. "}"
end

local function detailOf(inst, wantSizes)
    local bits = {}

    if inst:IsA("ValueBase") then
        bits[#bits + 1] = "= " .. tostring(inst.Value)
    end

    if inst.ClassName == "ProximityPrompt" then
        local hold = tonumber(inst.HoldDuration) or 0
        bits[#bits + 1] = "[" .. tostring(inst.ActionText or "") .. " hold " .. string.format("%.1f", hold) .. "s"
            .. (inst.Enabled == false and " disabled" or "") .. "]"
    end

    if inst.ClassName == "ClickDetector" and inst.MaxActivationDistance then
        bits[#bits + 1] = "[reach " .. tostring(math.floor(inst.MaxActivationDistance)) .. "]"
    end

    if wantSizes and inst:IsA("BasePart") then
        local s = inst.Size
        bits[#bits + 1] = string.format("[%.0fx%.0fx%.0f%s]", s.X, s.Y, s.Z, inst.Anchored and " anchored" or "")
    end

    return #bits > 0 and (" " .. table.concat(bits, " ")) or ""
end

----------------------------------------------------------------
-- one traversal, everything collected
----------------------------------------------------------------

local function newScan(opts)
    return {
        opts = opts,
        out = {},
        counts = {
            instances = 0, parts = 0, models = 0, scripts = 0,
            remotes = 0, prompts = 0, clicks = 0, values = 0,
        },
        remotes = {},
        remoteGroups = {},
        prompts = {},
        clicks = {},
        scripts = {},
        attributes = {},
        truncated = false,
        budgetLeft = opts.budget,
        startedAt = os.clock(),
    }
end

local function noteRemote(scan, inst, rootName)
    scan.counts.remotes = scan.counts.remotes + 1
    local parentPath = inst.Parent and shortPath(inst.Parent, rootName) or rootName
    local parent = parentPath == rootName and rootName or (rootName .. "." .. parentPath)
    local group = scan.remoteGroups[parent]
    if not group then
        group = {}
        scan.remoteGroups[parent] = group
    end
    local suffix = ""
    if inst.ClassName == "RemoteFunction" then suffix = "  (fn)"
    elseif inst.ClassName == "UnreliableRemoteEvent" then suffix = "  (unreliable)"
    elseif inst.ClassName:sub(1, 8) == "Bindable" then suffix = "  (bindable)" end
    if #group < 40 then
        group[#group + 1] = inst.Name .. suffix
    end
end

-- depth limited, budget limited, noise filtered
local function walk(scan, root, label, depthLeft, prefix)
    if scan.truncated then return end

    local ok, children = pcall(function() return root:GetChildren() end)
    if not ok or not children then return end

    -- class then name keeps sibling groups readable
    table.sort(children, function(a, b)
        if a.ClassName == b.ClassName then return a.Name < b.Name end
        return a.ClassName < b.ClassName
    end)

    local shown = {}
    for _, child in ipairs(children) do
        if not NOISE_CLASSES[child.ClassName] then
            if not (scan.opts.skipPlayers and child.ClassName == "Player") then
                shown[#shown + 1] = child
            end
        end
    end

    for i, child in ipairs(shown) do
        if scan.budgetLeft <= 0 then
            scan.truncated = true
            push(scan.out, prefix .. "... budget reached, raise the mode to go deeper")
            return
        end
        scan.budgetLeft = scan.budgetLeft - 1
        scan.counts.instances = scan.counts.instances + 1

        local class = child.ClassName
        if child:IsA("BasePart") then
            scan.counts.parts = scan.counts.parts + 1
        elseif class == "Model" then
            scan.counts.models = scan.counts.models + 1
        elseif SCRIPT_CLASSES[class] then
            scan.counts.scripts = scan.counts.scripts + 1
            if #scan.scripts < scan.opts.caps.scripts then
                scan.scripts[#scan.scripts + 1] = shortPath(child, label)
            end
        elseif class == "ProximityPrompt" then
            scan.counts.prompts = scan.counts.prompts + 1
            if #scan.prompts < scan.opts.caps.prompts then
                scan.prompts[#scan.prompts + 1] = {
                    path = shortPath(child.Parent or child, label),
                    text = tostring(child.ActionText or ""),
                    object = tostring(child.ObjectText or ""),
                    hold = tonumber(child.HoldDuration) or 0,
                    enabled = child.Enabled ~= false,
                }
            end
        elseif class == "ClickDetector" then
            scan.counts.clicks = scan.counts.clicks + 1
            if #scan.clicks < scan.opts.caps.clicks then
                scan.clicks[#scan.clicks + 1] = shortPath(child.Parent or child, label) .. " (reach "
                    .. tostring(math.floor(child.MaxActivationDistance or 0)) .. ")"
            end
        elseif REMOTE_CLASSES[class] then
            noteRemote(scan, child, label)
        elseif child:IsA("ValueBase") then
            scan.counts.values = scan.counts.values + 1
        end

        if scan.opts.attributes then
            local attrs = attributesOf(child, 3)
            if attrs and #scan.attributes < 120 then
                scan.attributes[#scan.attributes + 1] = shortPath(child, label) .. attrs
            end
        end

        local last = i == #shown
        push(scan.out, prefix .. (last and "`- " or "+- ") .. child.Name
            .. " (" .. class .. ")" .. detailOf(child, scan.opts.sizes))

        if depthLeft > 1 then
            walk(scan, child, label, depthLeft - 1, prefix .. (last and "   " or "|  "))
        end
    end
end

-- a cheap pass that only counts, so Quick still reports real numbers without
-- paying for the formatted tree
local function countOnly(scan, root, depthLeft, budget)
    if not root or depthLeft < 1 then return 0 end
    local used = 0
    local ok, children = pcall(function() return root:GetChildren() end)
    if not ok or not children then return 0 end

    for _, child in ipairs(children) do
        if used >= budget then
            scan.truncated = true
            return used
        end
        used = used + 1
        scan.counts.instances = scan.counts.instances + 1

        local class = child.ClassName
        if child:IsA("BasePart") then
            scan.counts.parts = scan.counts.parts + 1
        elseif class == "Model" then
            scan.counts.models = scan.counts.models + 1
        elseif SCRIPT_CLASSES[class] then
            scan.counts.scripts = scan.counts.scripts + 1
        elseif class == "ProximityPrompt" then
            scan.counts.prompts = scan.counts.prompts + 1
        elseif class == "ClickDetector" then
            scan.counts.clicks = scan.counts.clicks + 1
        elseif child:IsA("ValueBase") then
            scan.counts.values = scan.counts.values + 1
        end

        if depthLeft > 1 then
            used = used + countOnly(scan, child, depthLeft - 1, budget - used)
        end
    end
    return used
end

----------------------------------------------------------------
-- sections
----------------------------------------------------------------

local function sectionRemotes(out, scan, caps)
    push(out, "REMOTES  (" .. num(scan.counts.remotes) .. " found)")
    if scan.counts.remotes == 0 then
        push(out, "  (none)")
        push(out, "")
        return
    end

    local groups = {}
    for name in pairs(scan.remoteGroups) do groups[#groups + 1] = name end
    table.sort(groups)

    local listed = 0
    local counted = 0
    for _, name in ipairs(groups) do
        if counted >= caps.groups then
            push(out, "  ... " .. (#groups - counted) .. " more folders")
            break
        end
        counted = counted + 1
        push(out, "  " .. name)
        for _, entry in ipairs(scan.remoteGroups[name]) do
            if listed >= caps.remotes then
                push(out, "    ... cut off at " .. caps.remotes .. ", raise the mode")
                break
            end
            push(out, "    - " .. entry)
            listed = listed + 1
        end
    end
    push(out, "")
end

local function sectionPrompts(out, scan, caps)
    push(out, "PROXIMITY PROMPTS  (" .. num(scan.counts.prompts) .. " found)")
    if #scan.prompts == 0 then
        push(out, "  (none)")
        push(out, "")
        return
    end

    table.sort(scan.prompts, function(a, b) return a.path < b.path end)
    for i = 1, math.min(#scan.prompts, caps.prompts) do
        local p = scan.prompts[i]
        local text = p.object ~= "" and (p.object .. " / " .. p.text) or p.text
        push(out, string.format("  - %-28s  %s  hold %.2fs%s",
            text, p.path, p.hold, p.enabled and "" or "  (disabled)"))
    end
    if #scan.prompts >= caps.prompts then
        push(out, "  ... cut off at " .. caps.prompts)
    end
    push(out, "")
end

local function sectionClicks(out, scan, caps)
    push(out, "CLICK DETECTORS  (" .. num(scan.counts.clicks) .. " found)")
    if #scan.clicks == 0 then
        push(out, "  (none)")
    else
        for i = 1, math.min(#scan.clicks, caps.clicks) do
            push(out, "  - " .. scan.clicks[i])
        end
    end
    push(out, "")
end

local function sectionScripts(out, scan, caps)
    push(out, "SCRIPTS  (" .. num(scan.counts.scripts) .. " found)")
    if #scan.scripts == 0 then
        push(out, "  (none)")
    else
        local shown = math.min(#scan.scripts, caps.scripts)
        for i = 1, shown do
            push(out, "  - " .. scan.scripts[i])
        end
        if scan.counts.scripts > shown then
            push(out, "  ... " .. num(scan.counts.scripts - shown) .. " more")
        end
    end
    push(out, "")
end

local function sectionTree(out, title, lines)
    push(out, title)
    if #lines == 0 then
        push(out, "  (empty)")
    else
        for _, line in ipairs(lines) do push(out, line) end
    end
    push(out, "")
end

local function sectionServices(out)
    local ok, services = pcall(function()
        local list = {}
        for _, inst in ipairs(game:GetChildren()) do
            local counted, count = pcall(function() return #inst:GetChildren() end)
            if counted and count > 0 then
                list[#list + 1] = { name = inst.Name, count = count, class = inst.ClassName }
            end
        end
        return list
    end)

    push(out, "SERVICES")
    if not ok then
        push(out, "  (unavailable)")
        push(out, "")
        return 0
    end

    table.sort(services, function(a, b) return a.count > b.count end)
    for _, s in ipairs(services) do
        push(out, string.format("  %-26s %6d children", s.name, s.count))
    end
    push(out, "")
    return #services
end

local function sectionGui(out, depthCap)
    push(out, "PLAYER GUI")

    local ok, playerGui = pcall(function() return LP:FindFirstChildOfClass("PlayerGui") end)
    if ok and playerGui then
        local lines = {}
        local children = playerGui:GetChildren()
        table.sort(children, function(a, b) return a.Name < b.Name end)

        for _, child in ipairs(children) do
            if not NOISE_CLASSES[child.ClassName] then
                lines[#lines + 1] = "  +- " .. child.Name .. " (" .. child.ClassName .. ")"
                if depthCap > 1 and #lines < 80 then
                    local subs = child:GetChildren()
                    table.sort(subs, function(a, b) return a.Name < b.Name end)
                    for _, sub in ipairs(subs) do
                        if not NOISE_CLASSES[sub.ClassName] and #lines < 80 then
                            lines[#lines + 1] = "  |  +- " .. sub.Name .. " (" .. sub.ClassName .. ")"
                        end
                    end
                end
            end
        end

        if #lines == 0 then
            push(out, "  (empty)")
        else
            for _, line in ipairs(lines) do push(out, line) end
        end
    else
        push(out, "  (no PlayerGui)")
    end

    local okCore, coreGui = pcall(function() return game:GetService("CoreGui") end)
    if okCore and coreGui then
        local names = {}
        for _, child in ipairs(coreGui:GetChildren()) do
            if child.Name ~= "NoctisHub" then names[#names + 1] = child.Name end
        end
        table.sort(names)
        push(out, "  CoreGui: " .. (#names > 0 and table.concat(names, ", ") or "(empty)"))
    end
    push(out, "")
end

local function sectionPlayers(out, maxPlayers)
    push(out, "PLAYERS  (" .. num(#Players:GetPlayers()) .. "/" .. tostring(Players.MaxPlayers or "?") .. ")")

    local myRoot = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
    local list = Players:GetPlayers()
    table.sort(list, function(a, b) return a.Name < b.Name end)

    for i = 1, math.min(#list, maxPlayers or 60) do
        local plr = list[i]
        local bits = { plr.Name }
        if plr.DisplayName and plr.DisplayName ~= plr.Name then
            bits[#bits + 1] = "(" .. plr.DisplayName .. ")"
        end
        bits[#bits + 1] = "uid=" .. tostring(plr.UserId)
        if plr.Team then bits[#bits + 1] = "team=" .. plr.Team.Name end

        local root = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
        if root and myRoot then
            bits[#bits + 1] = string.format("dist=%.0fm", (root.Position - myRoot.Position).Magnitude)
        end

        local okPing, ping = pcall(function() return plr:GetNetworkPing() end)
        if okPing and ping then bits[#bits + 1] = string.format("ping=%.0fms", ping * 1000) end

        push(out, "  " .. table.concat(bits, "  "))
    end
    push(out, "")
end

local function sectionValues(out)
    push(out, "YOU")

    local character = LP.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if humanoid then
        push(out, string.format("  health    %.0f / %.0f   walk %.0f   jump %.0f",
            humanoid.Health, humanoid.MaxHealth, humanoid.WalkSpeed, humanoid.JumpPower))
    end

    local leaderstats = LP:FindFirstChild("leaderstats")
    if leaderstats then
        local stats = {}
        for _, stat in ipairs(leaderstats:GetChildren()) do
            stats[#stats + 1] = stat.Name .. " = " .. tostring(stat.Value)
        end
        push(out, "  stats     " .. (#stats > 0 and table.concat(stats, "   ") or "(empty)"))
    end

    local attrs = attributesOf(LP, 10)
    if attrs then push(out, "  attrs    " .. attrs) end

    local currency = {}
    for _, inst in ipairs(LP:GetChildren()) do
        if inst:IsA("ValueBase") and inst.Name ~= "leaderstats" then
            currency[#currency + 1] = inst.Name .. " = " .. tostring(inst.Value)
        end
    end
    if #currency > 0 then
        push(out, "  values    " .. table.concat(currency, "   "))
    end

    local t = 0
    if not humanoid then t = t + 1 end
    if not leaderstats then t = t + 1 end
    if not attrs then t = t + 1 end
    if #currency == 0 then t = t + 1 end
    if t >= 4 then push(out, "  (no character data yet - wait for the game to load)") end
    push(out, "")
end

local function sectionTools(out, caps)
    push(out, "TOOLS")
    local found = 0
    local lines = {}

    local function collect(container, where)
        if not container then return end
        for _, tool in ipairs(container:GetChildren()) do
            if tool:IsA("Tool") then
                found = found + 1
                if #lines < (caps.tools or 40) then
                    lines[#lines + 1] = "  - " .. where .. ": " .. tool.Name
                        .. (tool.ToolTip ~= "" and ("  - " .. tool.ToolTip) or "")
                end
            end
        end
    end

    collect(LP:FindFirstChildOfClass("Backpack"), "backpack")
    collect(LP.Character, "equipped")

    if found == 0 then
        push(out, "  (none)")
    else
        for _, line in ipairs(lines) do push(out, line) end
        if found > #lines then push(out, "  ... " .. (found - #lines) .. " more") end
    end
    push(out, "")
end

local function sectionLighting(out)
    push(out, "LIGHTING")
    local ok, light = pcall(function()
        return {
            brightness = Lighting.Brightness,
            clock = Lighting.ClockTime,
            ambient = Lighting.Ambient,
            outdoor = Lighting.OutdoorAmbient,
            fogEnd = Lighting.FogEnd,
            atmosphere = Lighting:FindFirstChildOfClass("Atmosphere") ~= nil,
        }
    end)
    if not ok then
        push(out, "  (unavailable)")
        push(out, "")
        return
    end
    push(out, string.format("  brightness %.1f   clock %.1f   fogEnd %.0f   atmosphere %s",
        tonumber(light.brightness) or 0, tonumber(light.clock) or 0,
        tonumber(light.fogEnd) or 0, tostring(light.atmosphere)))
    push(out, "")
end

----------------------------------------------------------------
-- run
----------------------------------------------------------------

function dumper.modeList()
    local names = {}
    for _, m in ipairs(dumper.modes) do names[#names + 1] = m.name end
    return names
end

function dumper.describe(mode)
    for _, m in ipairs(dumper.modes) do
        if m.name == mode then return m.desc end
    end
    return ""
end

function dumper.defaults(mode)
    local preset = MODES[mode] or MODES.Standard
    local sections = {}
    for key in pairs(BASE_SECTIONS) do sections[key] = false end
    for key, value in pairs(preset.sections or {}) do sections[key] = value end
    return sections, preset
end

function dumper.run(opts)
    opts = opts or {}

    local modeName = opts.mode or "Standard"
    local preset = MODES[modeName] or MODES.Standard
    local defaultSections = dumper.defaults(modeName)

    local sections = {}
    for key in pairs(BASE_SECTIONS) do
        if opts.sections and opts.sections[key] ~= nil then
            sections[key] = opts.sections[key]
        else
            sections[key] = defaultSections[key]
        end
    end

    local caps = {}
    for k, v in pairs(preset.caps) do caps[k] = v end
    caps.tools = 40

    local scanOpts = {
        depth = math.min(tonumber(opts.depth) or preset.depth, preset.depth),
        budget = tonumber(opts.budget) or preset.budget,
        caps = caps,
        skipPlayers = not opts.includePlayers,
        attributes = preset.attributes or opts.attributes == true,
        sizes = preset.sizes or opts.sizes == true,
    }

    local out = {}
    local info = {
        mode = modeName, lines = 0, instances = 0, parts = 0, models = 0,
        scripts = 0, remotes = 0, prompts = 0, clicks = 0, services = 0,
        truncated = false, ms = 0,
    }

    local executor = "unknown"
    if type(identifyexecutor) == "function" then
        local ok, name = pcall(identifyexecutor)
        if ok and name then executor = tostring(name) end
    end

    local scan = newScan(scanOpts)

    -- workspace / replicated trees
    local workspaceLines
    if sections.workspace then
        local sub = newScan(scanOpts)
        walk(sub, workspace, "Workspace", scanOpts.depth, "")
        workspaceLines = sub.out
        for k, v in pairs(sub.counts) do
            scan.counts[k] = (scan.counts[k] or 0) + v
        end
        scan.truncated = sub.truncated
        for parent, group in pairs(sub.remoteGroups) do
            scan.remoteGroups[parent] = scan.remoteGroups[parent] or {}
            for _, entry in ipairs(group) do
                table.insert(scan.remoteGroups[parent], entry)
            end
        end
        for _, p in ipairs(sub.prompts) do scan.prompts[#scan.prompts + 1] = p end
        for _, c in ipairs(sub.clicks) do scan.clicks[#scan.clicks + 1] = c end
        for _, s in ipairs(sub.scripts) do scan.scripts[#scan.scripts + 1] = s end
        for _, a in ipairs(sub.attributes) do scan.attributes[#scan.attributes + 1] = a end
    end

    local replicatedLines
    if sections.replicated then
        local sub = newScan(scanOpts)
        walk(sub, ReplicatedStorage, "ReplicatedStorage", scanOpts.depth, "")
        replicatedLines = sub.out
        scan.counts.remotes = scan.counts.remotes + sub.counts.remotes
        scan.counts.instances = scan.counts.instances + sub.counts.instances
        for parent, group in pairs(sub.remoteGroups) do
            scan.remoteGroups[parent] = scan.remoteGroups[parent] or {}
            for _, entry in ipairs(group) do
                table.insert(scan.remoteGroups[parent], entry)
            end
        end
        for _, p in ipairs(sub.prompts) do scan.prompts[#scan.prompts + 1] = p end
        for _, c in ipairs(sub.clicks) do scan.clicks[#scan.clicks + 1] = c end
        for _, s in ipairs(sub.scripts) do scan.scripts[#scan.scripts + 1] = s end
        for _, a in ipairs(sub.attributes) do scan.attributes[#scan.attributes + 1] = a end
    end

    -- no tree wanted: still count the workspace so the summary is honest
    if not sections.workspace then
        countOnly(scan, workspace, 12, 60000)
    end

    -- remotes always need at least a ReplicatedStorage sweep
    if not sections.replicated then
        local sub = newScan(scanOpts)
        sub.opts.depth = 6
        walk(sub, ReplicatedStorage, "ReplicatedStorage", 6, "")
        scan.counts.remotes = scan.counts.remotes + sub.counts.remotes
        for parent, group in pairs(sub.remoteGroups) do
            scan.remoteGroups[parent] = scan.remoteGroups[parent] or {}
            for _, entry in ipairs(group) do
                table.insert(scan.remoteGroups[parent], entry)
            end
        end
        if not sections.scripts then
            scan.counts.scripts = scan.counts.scripts + sub.counts.scripts
        end
        for _, s in ipairs(sub.scripts) do
            if #scan.scripts < caps.scripts then scan.scripts[#scan.scripts + 1] = s end
        end
    end

    -- header ------------------------------------------------------
    local stamp = "?"
    pcall(function() stamp = os.date("%Y-%m-%d %H:%M:%S") end)

    push(out, "NoctisHub " .. tostring(opts.version or "") .. "  ::  game dump")
    push(out, string.format("%s  |  place %s  |  job %s",
        tostring(game.Name or "?"), tostring(game.PlaceId), tostring(game.JobId):sub(1, 8)))
    push(out, string.format("mode %s  |  executor %s  |  %s", modeName, executor, stamp))
    push(out, string.rep("=", 64))

    -- summary -----------------------------------------------------
    local playerCount = #Players:GetPlayers()
    push(out, "SUMMARY")
    push(out, string.format("  instances %-9s parts %-9s models %s",
        num(scan.counts.instances), num(scan.counts.parts), num(scan.counts.models)))
    push(out, string.format("  remotes   %-9s prompts %-8s scripts %s",
        num(scan.counts.remotes), num(scan.counts.prompts), num(scan.counts.scripts)))
    push(out, string.format("  players   %-9s values %-9s clickers %s",
        tostring(playerCount), num(scan.counts.values), num(scan.counts.clicks)))
    push(out, "")

    -- sections ----------------------------------------------------
    if sections.remotes then sectionRemotes(out, scan, caps) end
    if sections.prompts then sectionPrompts(out, scan, caps) end
    if sections.clicks then sectionClicks(out, scan, caps) end
    if sections.workspace and workspaceLines then
        sectionTree(out, "WORKSPACE", workspaceLines)
    end
    if sections.replicated and replicatedLines then
        sectionTree(out, "REPLICATEDSTORAGE", replicatedLines)
    end
    if sections.attributes and #scan.attributes > 0 then
        push(out, "ATTRIBUTES")
        for i = 1, math.min(#scan.attributes, 120) do
            push(out, "  " .. scan.attributes[i])
        end
        if #scan.attributes > 120 then push(out, "  ... more") end
        push(out, "")
    end
    if sections.scripts then sectionScripts(out, scan, caps) end
    if sections.gui then sectionGui(out, 2) end
    if sections.services then
        info.services = sectionServices(out)
    end
    if sections.players then sectionPlayers(out, 60) end
    if sections.values then sectionValues(out) end
    if sections.tools then sectionTools(out, caps) end
    if sections.lighting then sectionLighting(out) end

    push(out, string.rep("=", 64))
    push(out, "paths are relative to their section root; remotes are grouped by parent folder")

    local text = table.concat(out, "\n")
    local _, lines = string.gsub(text, "\n", "\n")

    info.lines = lines + 1
    info.instances = scan.counts.instances
    info.parts = scan.counts.parts
    info.models = scan.counts.models
    info.scripts = scan.counts.scripts
    info.remotes = scan.counts.remotes
    info.prompts = scan.counts.prompts
    info.clicks = scan.counts.clicks
    info.truncated = scan.truncated
    info.ms = math.floor((os.clock() - scan.startedAt) * 1000)

    return text, info
end

return dumper
