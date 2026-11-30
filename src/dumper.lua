--[[
    NoctisHub :: dumper.lua
    A deliberately small dumper. The old one printed the whole instance tree,
    an attribute histogram and module data, which buried the two things that
    actually matter when you write a module:

        which remotes exist, and which prompts can be fired.

    So this one reports exactly that, plus your own player state. Everything is
    grouped by parent path and de-duplicated, which keeps a 4000 instance game
    down to a readable page.

    dumper.run({ detail = "Compact" | "Standard" | "Full", services = false })
        -> text, info
]]

local dumper = {}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer

local REMOTE_CLASSES = {
    RemoteEvent = true,
    RemoteFunction = true,
    UnreliableRemoteEvent = true,
}

local PRESETS = {
    Compact = { visits = 12000, remotes = 60, prompts = 40, tools = 12, values = 12 },
    Standard = { visits = 25000, remotes = 150, prompts = 90, tools = 30, values = 30 },
    Full = { visits = 80000, remotes = 400, prompts = 250, tools = 90, values = 90 },
}

dumper.presets = PRESETS

----------------------------------------------------------------
-- helpers
----------------------------------------------------------------

local function line(out, text)
    out[#out + 1] = text
end

local function shortPath(inst)
    local ok, full = pcall(function() return inst:GetFullName() end)
    if not ok or not full then
        return tostring(inst)
    end
    -- drop the service prefix, it is implied by the group header
    return (string.gsub(full, "^[%w%s]-%.[%w%s]-%.", ""))
end

local function scanRemotes(out, cap)
    local found = {}
    local total = 0

    local ok, descendants = pcall(function() return ReplicatedStorage:GetDescendants() end)
    if ok then
        for _, inst in ipairs(descendants) do
            if REMOTE_CLASSES[inst.ClassName] then
                total = total + 1
                local parent = inst.Parent and shortPath(inst.Parent) or "ReplicatedStorage"
                local group = found[parent]
                if not group then
                    group = {}
                    found[parent] = group
                end
                if #group < 24 then
                    group[#group + 1] = inst.Name .. (inst.ClassName == "RemoteFunction" and " (fn)" or "")
                end
            end
        end
    end

    local groups = {}
    for parent in pairs(found) do
        groups[#groups + 1] = parent
    end
    table.sort(groups)

    local shown = 0
    for _, parent in ipairs(groups) do
        line(out, "  " .. parent)
        for _, name in ipairs(found[parent]) do
            if shown >= cap then
                line(out, "  ... more remotes cut off, raise Detail")
                return total, shown
            end
            line(out, "    - " .. name)
            shown = shown + 1
        end
    end

    if shown == 0 then
        line(out, "  (none)")
    end
    return total, shown
end

local function scanPrompts(out, preset, cap)
    local found = {}
    local visited = 0
    local shown = 0

    local ok, descendants = pcall(function() return workspace:GetDescendants() end)
    if not ok then
        line(out, "  (workspace unavailable)")
        return 0, 0
    end

    for _, inst in ipairs(descendants) do
        visited = visited + 1
        if visited > preset.visits then
            break
        end

        if inst.ClassName == "ProximityPrompt" then
            local parent = inst.Parent and shortPath(inst.Parent) or "?"
            local label = tostring(inst.ActionText or "?")
            if inst.ObjectText and inst.ObjectText ~= "" then
                label = inst.ObjectText .. " / " .. label
            end
            found[#found + 1] = {
                parent = parent,
                text = label,
                hold = inst.HoldDuration or 0,
                enabled = inst.Enabled ~= false,
            }
        end
    end

    table.sort(found, function(a, b) return a.parent < b.parent end)

    for _, p in ipairs(found) do
        if shown >= cap then
            line(out, "  ... more prompts cut off, raise Detail")
            break
        end
        line(out, string.format("  - %s  [%s]  hold %.1fs%s",
            p.text, p.parent, p.hold, p.enabled and "" or "  disabled"))
        shown = shown + 1
    end

    if shown == 0 then
        line(out, "  (none)")
    end

    return #found, shown
end

local function scanTools(out, preset)
    local count = 0
    local containers = {}

    local backpack = LP:FindFirstChildOfClass("Backpack")
    if backpack then containers[#containers + 1] = { "Backpack", backpack } end
    local character = LP.Character
    if character then containers[#containers + 1] = { "Equipped", character } end

    local listed = 0
    for _, pair in ipairs(containers) do
        local where, container = pair[1], pair[2]
        for _, tool in ipairs(container:GetChildren()) do
            if tool:IsA("Tool") then
                count = count + 1
                if listed < preset.tools then
                    local tip = tool.ToolTip ~= "" and ("  - " .. tool.ToolTip) or ""
                    line(out, "  - " .. where .. ": " .. tool.Name .. tip)
                    listed = listed + 1
                end
            end
        end
    end

    if listed == 0 then
        line(out, "  (none)")
    elseif count > listed then
        line(out, "  ... " .. (count - listed) .. " more")
    end

    return count, listed
end

local function scanValues(out, preset)
    local listed = 0

    local leaderstats = LP:FindFirstChild("leaderstats")
    if leaderstats then
        line(out, "  leaderstats")
        for _, stat in ipairs(leaderstats:GetChildren()) do
            if listed < preset.values then
                line(out, "    " .. stat.Name .. ": " .. tostring(stat.Value))
                listed = listed + 1
            end
        end
    end

    local attributes = LP:GetAttributes()
    local names = {}
    for name in pairs(attributes or {}) do
        names[#names + 1] = name
    end
    table.sort(names)

    if #names > 0 then
        line(out, "  attributes")
        for i = 1, math.min(#names, preset.values) do
            local name = names[i]
            line(out, "    " .. name .. ": " .. tostring(attributes[name]))
        end
    end

    if listed == 0 and #names == 0 then
        line(out, "  (none)")
    end

    return listed + math.min(#names, preset.values)
end

local function scanServices(out)
    local ok, services = pcall(function()
        local list = {}
        for _, inst in ipairs(game:GetChildren()) do
            if inst.ClassName ~= "Player" and #inst:GetChildren() > 0 then
                list[#list + 1] = inst
            end
        end
        return list
    end)

    if not ok then
        line(out, "  (unavailable)")
        return 0
    end

    table.sort(services, function(a, b) return a.Name < b.Name end)
    for _, service in ipairs(services) do
        line(out, string.format("  %-24s %d children", service.Name, #service:GetChildren()))
    end
    return #services
end

----------------------------------------------------------------
-- run
----------------------------------------------------------------

function dumper.run(opts)
    opts = opts or {}
    local preset = PRESETS[opts.detail or "Standard"] or PRESETS.Standard
    local out = {}
    local info = { lines = 0, remotes = 0, prompts = 0, tools = 0, values = 0, services = 0 }

    local executor = "unknown"
    if type(identifyexecutor) == "function" then
        local ok, name = pcall(identifyexecutor)
        if ok and name then executor = tostring(name) end
    end

    line(out, "NoctisHub " .. tostring(opts.version or "") .. "  ::  game dump")
    line(out, string.format("place %s  |  job %s", tostring(game.PlaceId), tostring(game.JobId):sub(1, 8)))
    line(out, "executor " .. executor .. "  |  detail " .. tostring(opts.detail or "Standard"))
    line(out, string.rep("-", 52))

    -- player
    line(out, "PLAYER")
    line(out, "  name      " .. tostring(LP.Name) .. " (" .. tostring(LP.DisplayName) .. ")")
    line(out, "  user id   " .. tostring(LP.UserId))
    local age = "?"
    pcall(function() age = tostring(math.floor(LP.AccountAge)) .. " days" end)
    line(out, "  account   " .. age)
    if LP.Team then
        line(out, "  team      " .. tostring(LP.Team.Name))
    end

    -- character
    local character = LP.Character
    if character then
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        line(out, "  character " .. tostring(character.Name))
        if humanoid then
            line(out, string.format("  humanoid  %.0f/%.0f hp  walk %.0f  jump %.0f",
                humanoid.Health, humanoid.MaxHealth, humanoid.WalkSpeed, humanoid.JumpPower))
        end
    end
    line(out, "")

    -- remotes
    line(out, "REMOTES")
    local totalRemotes, shownRemotes = scanRemotes(out, preset.remotes)
    info.remotes = totalRemotes
    line(out, string.format("  (%d found, %d listed)", totalRemotes, shownRemotes))
    line(out, "")

    -- prompts
    if (opts.detail or "Standard") ~= "Compact" then
        line(out, "PROXIMITY PROMPTS")
        local totalPrompts, shownPrompts = scanPrompts(out, preset, preset.prompts)
        info.prompts = totalPrompts
        line(out, string.format("  (%d found, %d listed)", totalPrompts, shownPrompts))
        line(out, "")
    end

    -- tools
    if (opts.detail or "Standard") ~= "Compact" then
        line(out, "TOOLS")
        local totalTools, shownTools = scanTools(out, preset)
        info.tools = totalTools
        line(out, string.format("  (%d found, %d listed)", totalTools, shownTools))
        line(out, "")
    end

    -- values
    if (opts.detail or "Standard") == "Full" then
        line(out, "YOUR VALUES")
        info.values = scanValues(out, preset)
        line(out, "")
    end

    -- services
    if opts.services then
        line(out, "SERVICES")
        info.services = scanServices(out)
        line(out, "")
    end

    line(out, string.rep("-", 52))
    line(out, "remotes are grouped by parent folder; paths are relative to ReplicatedStorage")
    line(out, "prompt paths are relative to Workspace")

    local text = table.concat(out, "\n")
    local _, count = string.gsub(text, "\n", "\n")
    info.lines = count + 1

    return text, info
end

return dumper
