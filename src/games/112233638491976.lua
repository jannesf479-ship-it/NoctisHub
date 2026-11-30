-- Unbox ASMR!

return function(section, data)
    local elements = getgenv().elements or error("[NoctisHub] run init.lua first", 0)
    local env = getgenv()

    local players = game:GetService("Players")
    local replicatedstorage = game:GetService("ReplicatedStorage")
    local plr = players.LocalPlayer

    local setdata = data[tostring(game.PlaceId)] or {}
    data[tostring(game.PlaceId)] = setdata
    writefile("NoctisHub/Config.json", game:GetService("HttpService"):JSONEncode(data))

    elements:Label("No features yet, coming soon", section)

    -- features go here
end
