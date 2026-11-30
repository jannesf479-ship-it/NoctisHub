--[[
    NoctisHub :: elements.lua
    The widget API every game module talks to.

    It is a thin adapter over the NoctisHub ui library, kept signature
    compatible with the old BrainrotPolice elements so existing game files keep
    working without a rewrite:

        elements:Toggle(name, section, default, callback)
        elements:Button(name, section, callback)
        elements:Label(text, section)
        elements:Textbox(name, section, default, callback)
        elements:Dropdown(name, section, options, default, callback, multi)

    New modules may use the richer calls too: Slider, Keybind, Headline,
    Divider, Paragraph.
]]

local env = getgenv()
local noctis = env.NoctisHub

if type(noctis) ~= "table" then
    error("[NoctisHub] elements.lua loaded before init.lua", 0)
end

-- one instance for the whole session, games used to re-fetch this file for
-- every module which cost one http request per game
if noctis.elements then
    return noctis.elements
end

local UI = noctis.ui or error("[NoctisHub] ui library missing", 0)

local elements = {}

----------------------------------------------------------------
-- parent handling
----------------------------------------------------------------

-- A section is what app.lua hands to game modules. Anything else (a bare
-- frame) gets wrapped so a module can never crash the whole ui.
local function asSection(parent)
    if type(parent) == "table" and type(parent.body) == "userdata" then
        return parent
    end
    if type(parent) == "table" and parent.body ~= nil then
        return parent
    end
    if typeof and typeof(parent) == "Instance" then
        return UI.MountSection(parent)
    end

    return nil
end

----------------------------------------------------------------
-- core widgets
----------------------------------------------------------------

function elements:Label(text, parent, opts)
    local sec = asSection(parent)
    if not sec then return end
    return sec:Label(text, opts)
end

function elements:Paragraph(text, parent)
    local sec = asSection(parent)
    if not sec then return end
    return sec:Label(text, { wrap = true, size = 11 })
end

function elements:Headline(text, parent, sub)
    local sec = asSection(parent)
    if not sec then return end
    return sec:Headline(text, sub)
end

function elements:Divider(parent)
    local sec = asSection(parent)
    if not sec then return end
    return sec:Divider()
end

function elements:Button(text, parent, cb, opts)
    local sec = asSection(parent)
    if not sec then return end
    return sec:Button(text, cb, opts)
end

function elements:Toggle(text, parent, default, cb)
    local sec = asSection(parent)
    if not sec then return end
    return sec:Toggle(text, default and true or false, cb)
end

function elements:Textbox(text, parent, default, cb)
    local sec = asSection(parent)
    if not sec then return end
    return sec:Textbox(text, default, nil, cb)
end

function elements:Dropdown(text, parent, options, default, cb, multi)
    local sec = asSection(parent)
    if not sec then return end
    return sec:Dropdown(text, options, default, cb, multi)
end

function elements:Slider(text, parent, min, max, default, cb)
    local sec = asSection(parent)
    if not sec then return end
    return sec:Slider(text, min, max, default, cb)
end

function elements:ColorPicker(text, parent, default, cb)
    local sec = asSection(parent)
    if not sec then return end
    return sec:ColorPicker(text, default, cb)
end

function elements:Keybind(text, parent, default, cb)
    local sec = asSection(parent)
    if not sec then return end
    return sec:Keybind(text, default, cb)
end

----------------------------------------------------------------
-- hub chrome
----------------------------------------------------------------

-- shown on the Game tab when the place has no module yet
function elements:Unsupported(parent, opts)
    local sec = asSection(parent)
    if not sec then return end
    opts = opts or {}

    sec:Label(opts.text or "No script for this place yet.", { size = 12 })
    sec:Label("Everything under Player, Tools and Settings still works.", { size = 11 })

    sec:Button(opts.gamesText or "Open the supported game list", function()
        if noctis.app and noctis.app.openGames then
            noctis.app.openGames()
        end
    end)

    sec:Button("Copy place id", function()
        pcall(setclipboard, tostring(game.PlaceId))
        pcall(function() noctis.app.notify("Copied", "Place id " .. tostring(game.PlaceId), "success") end)
    end)

    if opts.cb then
        task.defer(function() pcall(opts.cb) end)
    end
end

function elements:addGame(parent, name, state, cb)
    if noctis.app and noctis.app.addGame then
        return noctis.app.addGame(parent, name, state, cb)
    end
end

function elements:Searchbar(parent, onChange)
    if noctis.app and noctis.app.searchbar then
        return noctis.app.searchbar(parent, onChange)
    end
end

noctis.elements = elements
return elements
