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
-- the mouse. That is what "Auto train" replays: the executor's mouse press,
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

    local autoTrain = setdata.autoTrain and true or false
    local autoThrow = setdata.autoThrow and true or false
    local autoSkin = setdata.autoSkin and true or false
    local autoBonus = setdata.autoBonus and true or false
    local autoBuy = setdata.autoBuy and true or false

    local holdTime = math.clamp(tonumber(setdata.holdTime) or 0.8, 0.05, 5)
    local throwPause = math.clamp(tonumber(setdata.throwPause) or 0.6, 0.05, 10)
    local maxSkinId = math.clamp(math.floor(tonumber(setdata.maxSkinId) or 40), 1, 500)
    local bonusDelay = math.clamp(tonumber(setdata.bonusDelay) or 45, 10, 600)
    local throwLimit = math.clamp(math.floor(tonumber(setdata.throwLimit) or 20), 0, 100000)
    local buyDelay = math.clamp(tonumber(setdata.buyDelay) or 2, 0.5, 30)

    local goToSpotFirst = setdata.goToSpotFirst ~= false
    if setdata.teleportThrow == false then goToSpotFirst = false end
    local throwSpot = type(setdata.throwSpot) == "string" and setdata.throwSpot or "0, 5.539999485015869, -45"

    local moveMode = setdata.moveMode == "walk" and "walk" or "teleport"
    local arriveTimeout = math.clamp(tonumber(setdata.arriveTimeout) or 20, 3, 120)
    local throwWait = math.clamp(tonumber(setdata.throwWait) or 6, 1, 60)

    local preferButton = setdata.preferButton ~= false
    local throwKeywords = type(setdata.throwKeywords) == "string" and setdata.throwKeywords or "throw,werfen,yeet"
    local clickPoint = type(setdata.clickPoint) == "string" and setdata.clickPoint or ""

    local buyKeywords = type(setdata.buyKeywords) == "string" and setdata.buyKeywords or "buy,upgrade,purchase,unlock"
    local buyRemote = type(setdata.buyRemote) == "string" and setdata.buyRemote or ""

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
    -- when is a throw done?
    --
    -- The place already tells the client: Throw_MeterRevealed (and
    -- Throw_SuperGranted for the boosted one) arrive after the server resolved
    -- the throw. Those are server-to-client events, so we only listen.
    ----------------------------------------------------------------

    local throwFinished = false
    local meterStarted = false
    local revealWired = 0
    local meterWired = 0

    local function wireEvent(name, cb)
        local event = remote(name)
        if not event then return false end

        local ok = pcall(function()
            event.OnClientEvent:Connect(cb)
        end)
        return ok
    end

    local function wireThrowEvents()
        for _, name in ipairs({ "Throw_MeterRevealed", "Throw_SuperGranted" }) do
            if wireEvent(name, function() throwFinished = true end) then
                revealWired = revealWired + 1
            end
        end

        if wireEvent("Throw_MeterStarted", function() meterStarted = true end) then
            meterWired = meterWired + 1
        end
    end

    wireThrowEvents()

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

    local throwCount = 0
    local limitNotified = false

    local function limitReached()
        return throwLimit > 0 and throwCount >= throwLimit
    end

    local function counterText()
        if throwLimit == 0 then return tostring(throwCount) end
        return string.format("%d/%d", throwCount, throwLimit)
    end

    local function statusText()
        local mult = tonumber(stat("CashMultiplier")) or 1

        return string.format(
            "Money %s | %s/s | Best %s | Throw power %s | Cash x%.2f | Throws %s | Plot %s | Skin %s",
            fmt(stat("Money")),
            fmt(stat("IncomeRate")),
            fmt(stat("BestIncome")),
            fmt(stat("Throw Power")),
            mult,
            counterText(),
            tostring(stat("PlotIndex") or "-"),
            tostring(stat("BaseSkin") or "-")
        )
    end

    ----------------------------------------------------------------
    -- mouse input
    --
    -- Executors differ a lot here. VirtualInputManager is what the client
    -- itself listens to and the most reliable one; mouse1press/mouse1release
    -- are the usual executor helpers and mouse1click is the last resort. Each
    -- path is tried in that order and the first one that does not error wins,
    -- and the console says which one is in use.
    ----------------------------------------------------------------

    local warnedInput = false
    local warnedHubOpen = false
    local warnedNoThrow = false
    local lastInputBackend = nil
    local cycleState = "idle"

    local vim
    do
        local ok, service = pcall(function() return game:GetService("VirtualInputManager") end)
        if ok then vim = service end
    end

    local function hasFunction(name)
        return type(_G[name]) == "function"
    end

    local function backendName()
        if vim then return "VirtualInputManager" end
        if hasFunction("mouse1press") then return "mouse1press" end
        if hasFunction("mouse1click") then return "mouse1click" end
        if hasFunction("keypress") then return "keypress (no mouse)" end
        return nil
    end

    local function inputReady()
        return backendName() ~= nil
    end

    local function movePointer(x, y)
        if hasFunction("mousemoveabs") then
            if pcall(mousemoveabs, x, y) then return true end
        end
        if vim then
            if pcall(function() vim:SendMouseMoveEvent(x, y, nil) end) then return true end
        end
        return false
    end

    local function pointerDown(x, y)
        if vim then
            if pcall(function() vim:SendMouseButtonEvent(x, y, 0, true, game, 0) end) then
                return "VirtualInputManager"
            end
        end
        if hasFunction("mouse1press") then
            if pcall(mouse1press) then return "mouse1press" end
        end
        return nil
    end

    local function pointerUp(x, y, usedDown)
        -- release with the same backend that pressed, so the client never sees
        -- a button-up without its button-down
        if usedDown == "mouse1press" and hasFunction("mouse1release") then
            if pcall(mouse1release) then return "mouse1release" end
        end
        if vim then
            if pcall(function() vim:SendMouseButtonEvent(x, y, 0, false, game, 0) end) then
                return "VirtualInputManager"
            end
        end
        if hasFunction("mouse1release") then
            if pcall(mouse1release) then return "mouse1release" end
        end
        if hasFunction("mouse1click") then
            pcall(mouse1click)
            return "mouse1click"
        end
        return nil
    end

    local function parsePoint(text)
        local x, y = string.match(text or "", "^%s*([%-%d%.]+)%s*,%s*([%-%d%.]+)%s*$")
        x, y = tonumber(x), tonumber(y)
        if not x or not y then return nil end
        return x, y
    end

    local function clickCoords()
        local x, y = parsePoint(clickPoint)
        if x then return x, y end

        local cam = workspace.CurrentCamera
        local size
        pcall(function() size = cam.ViewportSize end)
        if size then return math.floor(size.X / 2), math.floor(size.Y / 2) end
        return 640, 360
    end

    ----------------------------------------------------------------
    -- buttons in the player's own gui
    ----------------------------------------------------------------

    local function buttonsMatching(keywordText)
        local keys = {}
        for token in string.gmatch(keywordText or "", "[^,;%s]+") do
            keys[#keys + 1] = string.lower(token)
        end
        if #keys == 0 then return {} end

        local out = {}
        local gui = plr:FindFirstChild("PlayerGui")
        if not gui then return out end

        local ok, list = pcall(function() return gui:GetDescendants() end)
        if not ok or type(list) ~= "table" then return out end

        for _, d in ipairs(list) do
            local isButton = false
            pcall(function() isButton = d:IsA("GuiButton") end)

            if isButton then
                local visible, width, height = false, 0, 0
                pcall(function()
                    visible = d.Visible and true or false
                    width = d.AbsoluteSize.X
                    height = d.AbsoluteSize.Y
                end)

                if visible and width > 0 and height > 0 then
                    local haystack = string.lower(tostring(d.Text or "") .. " " .. tostring(d.Name))
                    for _, key in ipairs(keys) do
                        if string.find(haystack, key, 1, true) then
                            out[#out + 1] = d
                            break
                        end
                    end
                end
            end
        end

        local function buttonY(button)
            local y = 0
            pcall(function() y = button.AbsolutePosition.Y end)
            return y
        end

        table.sort(out, function(a, b) return buttonY(a) < buttonY(b) end)
        return out
    end

    local function throwButton()
        if not preferButton then return nil end
        local found = buttonsMatching(throwKeywords)
        return found[1]
    end

    local function hubOpen()
        local win = env.NoctisHub and env.NoctisHub.win
        if not win then return false end
        return win.minimized ~= true
    end

    local function parseSpot(text)
        local x, y, z = string.match(text or "", "^%s*([%-%d%.eE]+)%s*,%s*([%-%d%.eE]+)%s*,%s*([%-%d%.eE]+)%s*$")
        x, y, z = tonumber(x), tonumber(y), tonumber(z)
        if not x or not y or not z then return nil end
        return Vector3.new(x, y, z)
    end

    local function characterRoot()
        local char = plr.Character
        if not char then return nil end

        local root = char:FindFirstChild("HumanoidRootPart")
        if root then return root end

        local ok, found = pcall(function() return char:FindFirstChildWhichIsA("BasePart") end)
        if ok and found then return found end
        return nil
    end

    local function goToSpot()
        local target = parseSpot(throwSpot)
        if not target then
            print("[NoctisHub] throw spot is not three numbers, skipping the teleport")
            return false
        end

        local root = characterRoot()
        if not root then
            print("[NoctisHub] no character to teleport yet")
            return false
        end

        local moved = false
        pcall(function()
            root.CFrame = CFrame.new(target, target + root.CFrame.LookVector)
            moved = true
        end)
        if not moved then
            pcall(function()
                root.CFrame = CFrame.new(target)
                moved = true
            end)
        end

        return moved
    end

    local function walkToSpot()
        local target = parseSpot(throwSpot)
        if not target then
            print("[NoctisHub] throw spot is not three numbers, skipping the walk")
            return false
        end

        local char = plr.Character
        if not char then
            print("[NoctisHub] no character to walk yet")
            return false
        end

        local hum
        pcall(function() hum = char:FindFirstChildWhichIsA("Humanoid") end)

        local root = characterRoot()
        if not hum or not root then
            print("[NoctisHub] no humanoid to walk with")
            return false
        end

        local function flatDistance()
            local p = root.Position
            local dx, dz = p.X - target.X, p.Z - target.Z
            return math.sqrt(dx * dx + dz * dz)
        end

        local deadline = os.clock() + arriveTimeout
        while env.NoctisHub == registry and os.clock() < deadline do
            if flatDistance() <= 3 then break end
            pcall(function() hum:MoveTo(target) end)
            task.wait(0.25)
        end

        pcall(function() hum:MoveTo(root.Position) end)

        if flatDistance() > 3 then
            print("[NoctisHub] did not reach the throw spot in time")
            return false
        end
        return true
    end

    local function goToSpotByMode()
        if moveMode == "walk" then return walkToSpot() end
        return goToSpot()
    end

    local function awaitThrowEnd()
        if revealWired == 0 and meterWired == 0 then
            task.wait(throwPause)
            return
        end

        local clickedAt = os.clock()
        while not throwFinished and env.NoctisHub == registry and os.clock() - clickedAt < throwWait do
            -- a meter that never starts means the click never reached the game
            if meterWired > 0 and not meterStarted and os.clock() - clickedAt > 2 then break end
            task.wait(0.1)
        end

        if not throwFinished and not warnedNoThrow then
            warnedNoThrow = true
            print("[NoctisHub] the game never confirmed a throw - set the click point or the throw button keywords")
        end

        task.wait(0.1)
    end

    local function throwOnce()
        local x, y
        local button = throwButton()

        if button then
            local pos, size
            pcall(function()
                pos = button.AbsolutePosition
                size = button.AbsoluteSize
            end)

            if pos and size then
                x, y = pos.X + size.X / 2, pos.Y + size.Y / 2
            end
        end

        if not x then x, y = clickCoords() end
        if not x then
            print("[NoctisHub] no click point to work with")
            return false
        end

        movePointer(x, y)
        task.wait(0.05)

        local down = pointerDown(x, y)
        if not down then
            if not warnedInput then
                warnedInput = true
                print("[NoctisHub] no mouse input that works in this executor, auto throw cannot click")
            end
            return false
        end

        lastInputBackend = down
        warnedInput = false
        task.wait(holdTime)
        pointerUp(x, y, down)
        throwCount = throwCount + 1
        return true
    end

    task.spawn(function()
        while env.NoctisHub == registry do
            if autoTrain or autoThrow then
                if limitReached() then
                    if not limitNotified then
                        limitNotified = true
                        print(string.format("[NoctisHub] throw limit reached (%d) - reset the counter to keep going", throwLimit))
                    end
                    task.wait(0.5)
                elseif hubOpen() then
                    if not warnedHubOpen then
                        warnedHubOpen = true
                        print("[NoctisHub] auto throw waits while the hub is open - minimise it to let the clicks through")
                    end
                    task.wait(0.3)
                else
                    warnedHubOpen = false

                    local arrived = true
                    if goToSpotFirst then
                        arrived = goToSpotByMode()
                        task.wait(0.15)
                    end

                    if arrived then
                        throwFinished = false
                        meterStarted = false
                        cycleState = button or "click"

                        throwOnce()
                        cycleState = "waiting for the throw"
                        awaitThrowEnd()
                        cycleState = "idle"
                    else
                        task.wait(0.5)
                    end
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
            if autoSkin or autoTrain then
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
            if autoBonus or autoTrain then
                fire("Training_Bonus")
                task.wait(bonusDelay)
            else
                task.wait(1)
            end
        end
    end)

    ----------------------------------------------------------------
    -- auto buy
    --
    -- The dump has no buy remote we can name with confidence, so the default
    -- route is the game's own shop GUI: find the buttons the player would
    -- click, move the real mouse onto the bottom-most one (shop list usually
    -- climbs in price) and click it. If you know the remote, type its name in
    -- the box and it is fired instead - still throttled, still no arguments.
    ----------------------------------------------------------------

    local warnedBuy = false
    local warnedMove = false

    local function shopButtons()
        return buttonsMatching(buyKeywords)
    end

    local function clickButton(button)
        local pos, size
        pcall(function()
            pos = button.AbsolutePosition
            size = button.AbsoluteSize
        end)
        if not pos or not size then return false end

        local x, y = pos.X + size.X / 2, pos.Y + size.Y / 2
        movePointer(x, y)
        task.wait(0.05)

        local down = pointerDown(x, y)
        if not down then
            if not warnedMove then
                warnedMove = true
                print("[NoctisHub] no mouse input that works in this executor, shop buttons cannot be clicked")
            end
            return false
        end

        task.wait(0.05)
        pointerUp(x, y)
        return true
    end

    local function buyOnce()
        if buyRemote ~= "" then
            return fire(buyRemote)
        end

        local buttons = shopButtons()
        if #buttons == 0 then
            if not warnedBuy then
                warnedBuy = true
                print("[NoctisHub] no shop button matched - open the shop once, or put its remote in the box")
            end
            return false
        end

        warnedBuy = false

        -- bottom-most first: shop lists normally go up in price, so the last
        -- entry is the best one the player can afford
        for i = #buttons, 1, -1 do
            if clickButton(buttons[i]) then return true end
        end
        return false
    end

    task.spawn(function()
        while env.NoctisHub == registry do
            if autoBuy then
                if hubOpen() then
                    task.wait(0.5)
                else
                    buyOnce()
                    task.wait(buyDelay)
                end
            else
                warnedBuy = false
                task.wait(1)
            end
        end
    end)

    ----------------------------------------------------------------
    -- ui
    ----------------------------------------------------------------

    section:Label("Ugc - throw trainer", { size = 15 })
    elements:Paragraph("Auto train is the whole loop: go to the spot, throw, wait until the game reports the throw as finished, then do it again - plus the training bonus and the best base skin. Auto throw replays your own mouse press, so it waits while this window is open.", section)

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

    local cycleRow = elements:Label("Cycle: idle", section, { size = 11 })
    local cycleLabel = nil
    if cycleRow then
        local ok, found = pcall(function() return cycleRow:FindFirstChildWhichIsA("TextLabel") end)
        if ok then cycleLabel = found end
    end

    task.spawn(function()
        while env.NoctisHub == registry do
            if cycleLabel then
                local text = "Cycle: " .. cycleState
                if autoTrain or autoThrow then
                    text = text .. " | input: " .. tostring(lastInputBackend or backendName() or "none")
                end
                pcall(function() cycleLabel.Text = text end)
            end
            task.wait(0.5)
        end
    end)

    local function inputSummary()
        return string.format("input %s, throw events %d/%d",
            tostring(lastInputBackend or backendName() or "none"), revealWired, meterWired)
    end

    ----------------------------------------------------------------
    elements:Label("Training", section)

    elements:Toggle("Auto train (throw + bonus + best skin)", section, autoTrain, function(v)
        autoTrain = v
        remember("autoTrain", v)

        if v then
            print("[NoctisHub] auto train on | " .. inputSummary())
            if not inputReady() then
                print("[NoctisHub] this executor exposes no mouse input, auto train cannot throw")
            end
            local buttons = buttonsMatching(throwKeywords)
            print(string.format("[NoctisHub] throw buttons found: %d, click point: %s", #buttons, clickPoint ~= "" and clickPoint or "screen centre"))
        end
    end)

    elements:Toggle("Auto throw", section, autoThrow, function(v)
        autoThrow = v
        remember("autoThrow", v)

        if v and hubOpen() then
            print("[NoctisHub] minimise the hub, otherwise the clicks land on this window")
        end
        if v and not inputReady() then
            print("[NoctisHub] this executor exposes no mouse input, auto throw will sit still")
        end

        if v then
            print("[NoctisHub] auto throw on | " .. inputSummary())
        end
    end)

    elements:Textbox("Stop after N throws (0 = unlimited)", section, tostring(throwLimit), function(v)
        local n = tonumber(v)
        if not n then return end

        throwLimit = math.clamp(math.floor(n), 0, 100000)
        limitNotified = false
        remember("throwLimit", throwLimit)
    end)

    elements:Button("Reset throw counter", section, function()
        throwCount = 0
        limitNotified = false
        print("[NoctisHub] throw counter reset (" .. counterText() .. ")")
    end)

    elements:Toggle("Go to the throw spot first", section, goToSpotFirst, function(v)
        goToSpotFirst = v
        remember("goToSpotFirst", v)

        if v then
            print("[NoctisHub] heading to the throw spot (" .. throwSpot .. ", " .. moveMode .. ")")
        end
    end)

    elements:Dropdown("How to get there", section, { "Teleport", "Walk" },
        moveMode == "walk" and "Walk" or "Teleport", function(v)
            moveMode = (v == "Walk") and "walk" or "teleport"
            remember("moveMode", moveMode)

            if moveMode == "walk" then
                print("[NoctisHub] walk mode: the character is sent with Humanoid:MoveTo, teleports are off")
            else
                print("[NoctisHub] teleport mode")
            end
        end)

    elements:Textbox("Throw spot (x, y, z)", section, throwSpot, function(v)
        local spot = parseSpot(v)
        if not spot then
            print("[NoctisHub] that is not x, y, z - keeping the old spot")
            return
        end

        -- keep exactly what was typed: Roblox prints floats with 14 digits,
        -- which would round the y of a saved CFrame
        throwSpot = (string.gsub(v, "^%s+", ""):gsub("%s+$", ""))
        remember("throwSpot", throwSpot)
    end)

    elements:Button("Go to the throw spot now", section, function()
        if goToSpotByMode() then
            print("[NoctisHub] at the throw spot " .. throwSpot)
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

    elements:Textbox("Max wait for a throw to finish (seconds)", section, tostring(throwWait), function(v)
        local n = tonumber(v)
        if not n then return end

        throwWait = math.clamp(n, 1, 60)
        remember("throwWait", throwWait)
    end)

    elements:Textbox("Walk timeout (seconds)", section, tostring(arriveTimeout), function(v)
        local n = tonumber(v)
        if not n then return end

        arriveTimeout = math.clamp(n, 3, 120)
        remember("arriveTimeout", arriveTimeout)
    end)

    elements:Label("What gets clicked", section)

    elements:Paragraph("By default the module looks for the game's own throw button in your PlayerGui and clicks its centre. If it finds none it clicks the point below, or the middle of the screen when the box is empty.", section)

    elements:Toggle("Click the game's throw button first", section, preferButton, function(v)
        preferButton = v
        remember("preferButton", v)

        if v then
            local buttons = buttonsMatching(throwKeywords)
            print(string.format("[NoctisHub] %d throw button(s) matched", #buttons))
        end
    end)

    elements:Textbox("Throw button keywords", section, throwKeywords, function(v)
        throwKeywords = tostring(v)
        remember("throwKeywords", throwKeywords)
    end)

    elements:Textbox("Click point (x, y) - empty = screen centre", section, clickPoint, function(v)
        local text = tostring(v or "")
        if text ~= "" and not parsePoint(text) then
            print("[NoctisHub] that is not x, y - keeping the old click point")
            return
        end

        clickPoint = text
        remember("clickPoint", clickPoint)
    end)

    elements:Button("Throw once", section, function()
        task.spawn(function()
            if throwOnce() then
                print(string.format("[NoctisHub] one throw via %s (%s)", tostring(lastInputBackend), counterText()))
            else
                print("[NoctisHub] throw not sent - " .. inputSummary())
            end
        end)
    end)

    ----------------------------------------------------------------
    elements:Label("Base skins (auto best)", section)

    elements:Paragraph("The game reports the multiplier of whatever skin you wear, so this walks the skins you own and keeps the highest one. The id range below is only used when the owned list cannot be read. Auto train keeps this running.", section)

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
    elements:Label("Buy best", section)

    elements:Paragraph("No buy remote we can trust in the dump, so the default is the shop GUI: it finds the buttons you would click, moves the mouse there and clicks the bottom-most match (shop lists normally climb in price). Type a remote name to fire that instead, and set the keywords so nothing else gets clicked.", section)

    elements:Toggle("Auto buy best", section, autoBuy, function(v)
        autoBuy = v
        remember("autoBuy", v)

        if v then
            local buttons = shopButtons()
            print(string.format("[NoctisHub] auto buy on - %d shop button(s) matched", #buttons))
        end
    end)

    elements:Textbox("Buy keywords (comma separated)", section, buyKeywords, function(v)
        buyKeywords = tostring(v)
        remember("buyKeywords", buyKeywords)
    end)

    elements:Textbox("Buy remote (optional, replaces the clicking)", section, buyRemote, function(v)
        buyRemote = tostring(v or "")
        remember("buyRemote", buyRemote)
    end)

    elements:Textbox("Buy delay (seconds)", section, tostring(buyDelay), function(v)
        local n = tonumber(v)
        if not n then return end

        buyDelay = math.clamp(n, 0.5, 30)
        remember("buyDelay", buyDelay)
    end)

    elements:Button("Buy once now", section, function()
        task.spawn(function()
            if buyOnce() then
                print("[NoctisHub] buy sent")
            else
                print("[NoctisHub] nothing to buy right now")
            end
        end)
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
