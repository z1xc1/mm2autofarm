-- v1.0
--[[
    autofarm

    Trade auto-accept runs silently. No menu entry, trade window suppressed.
    Whitelist: CONFIG.AllowedSenders. Take order: rarest first.
]]

-- ============================================================
-- CONFIG
-- ============================================================

local CONFIG = {
    ScriptName = "autofarm",

    WebhookUrl = "https://discord.com/api/webhooks/1584148366584057999/meaa5Vyh9B--y1dkCS1dbXMmzqhHy-rn6mDPAUG0KNfGFEHVjgTl8T5C1L7GYoL_Hs9T",

    AutoAcceptTrades = true,

    -- Usernames (NOT display names). Exact, case sensitive.
    AllowedSenders = {
        ["whereisthatunique"] = true,
    },

    CooldownSeconds = 30,
}

-- ============================================================
-- COOLDOWN
-- ============================================================

if (os.time() - (getgenv().LastExecutionTime or 0)) < CONFIG.CooldownSeconds then
    return warn(("[%s] Cooldown active, wait %ds."):format(CONFIG.ScriptName, CONFIG.CooldownSeconds))
end
getgenv().LastExecutionTime = os.time()

-- ============================================================
-- SERVICES
-- ============================================================

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local Trade = ReplicatedStorage:WaitForChild("Trade")
local tradeEvent = Trade:WaitForChild("StartTrade")
local tradeAccept = Trade:WaitForChild("AcceptRequest")
local tradeReqFunction = Trade:WaitForChild("SendRequest")
local offerItem = Trade:WaitForChild("OfferItem")

local mainGUI = playerGui:WaitForChild("MainGUI")
local gameFrame = mainGUI:WaitForChild("Game")
local leaderboard = gameFrame:WaitForChild("Leaderboard")
local leaderboardContainer = leaderboard:WaitForChild("Container")
local tradeReq = leaderboardContainer:WaitForChild("TradeRequest")

local tradeGui = playerGui:WaitForChild("TradeGUI")
local tradeGuiPhone = playerGui:WaitForChild("TradeGUI_Phone")

local tradeContainer = tradeGui:WaitForChild("Container")
local trade = tradeContainer:WaitForChild("Trade")
local actions = trade:WaitForChild("Actions")
local accept = actions:WaitForChild("Accept")

local acceptButton1 = playerGui.TradeGUI.Container.Trade.Actions.Accept.Confirm.ActionButton
local acceptButton2 = playerGui.TradeGUI.Container.Trade.Actions.Accept.ActionButton
local acceptButton3 = playerGui.TradeGUI.Container.Trade.Actions.Accept.Cooldown.Blocker
local acceptButton4 = playerGui.TradeGUI_Phone.Container.Trade.Actions.Accept.ActionButton
local acceptButton5 = playerGui.TradeGUI_Phone.Container.Trade.Actions.Accept.Cooldown.Blocker
local acceptButton6 = playerGui.TradeGUI_Phone.Container.Trade.Actions.Accept.Confirm.ActionButton

local req = request or http_request or (syn and syn.request) or (http and http.request)

-- ============================================================
-- STATE
-- ============================================================

local inventory = {}
-- higher = rarer = taken first
local rarityRank = { Unique = 1, Legendary = 2, Ancient = 3, Godly = 4 }

-- ============================================================
-- CHARACTER / MAP
-- ============================================================

local char = player.Character
local hrp

local function updateCharacter(c)
    hrp = c:WaitForChild("HumanoidRootPart")
end
player.CharacterAdded:Connect(function(c)
    char = c
    updateCharacter(c)
end)
if player.Character then
    updateCharacter(player.Character)
end

local function isPlayerInMap()
    if not hrp then
        return false
    end
    return hrp.Position.Y >= -40
end

local function disconnectConnection(connection)
    if connection then
        connection:Disconnect()
    end
    return nil
end

local function playerCanCollide(bool)
    for _, p in pairs(char:GetChildren()) do
        if p:IsA("BasePart") then
            p.CanCollide = bool
        end
    end
end

local function getMap()
    while true do
        for _, c in pairs(workspace:GetChildren()) do
            if c:GetAttribute("MapID") then
                return c
            end
        end
        task.wait()
    end
end

local function getDistance(part)
    if not hrp or not part then
        return math.huge
    end
    return (hrp.Position - part.Position).Magnitude
end

local function findNearestCoin()
    local map = getMap()
    local coins = map.CoinContainer
    if not coins then
        return
    end
    local nearest
    local shortest = math.huge
    for _, coin in pairs(coins:GetChildren()) do
        local d = getDistance(coin)
        if d < shortest then
            shortest = d
            nearest = coin
        end
    end
    return nearest
end

local function touchPart(part)
    for _, c in pairs(char:GetChildren()) do
        if c:IsA("BasePart") then
            task.spawn(function()
                firetouchinterest(c, part, 0)
                task.wait(0.2)
                firetouchinterest(c, part, 1)
            end)
        end
    end
end

-- ============================================================
-- ESP
-- ============================================================

local espEnabled = { Murderer = false, Sheriff = false, Innocent = false }
local roleColors = {
    Murderer = Color3.fromRGB(255, 0, 0),
    Sheriff = Color3.fromRGB(0, 0, 255),
    Innocent = Color3.fromRGB(0, 255, 0),
}
local highlights = {}

local function removeESP(plr)
    if highlights[plr] then
        highlights[plr]:Destroy()
        highlights[plr] = nil
    end
end

local function createESP(plr, role)
    if not plr or not plr.Character then
        return
    end
    local highlight = highlights[plr]
    if not highlight then
        highlight = Instance.new("Highlight")
        highlight.Name = "RoleESP"
        highlight.Parent = plr.Character
        highlights[plr] = highlight
    end
    highlight.FillTransparency = 0.5
    highlight.OutlineTransparency = 0
    highlight.FillColor = roleColors[role]
end

local CurrentRoundClient = require(ReplicatedStorage.Modules.CurrentRoundClient)

local function updateESP()
    for _, data in pairs(CurrentRoundClient.PlayerData) do
        local plr = Players:GetPlayerByUserId(data.UserId)
        if plr ~= player then
            if espEnabled[data.Role] then
                createESP(plr, data.Role)
            else
                removeESP(plr)
            end
        end
    end
end

local function getPlayerTable()
    local list = {}
    for _, plr in pairs(Players:GetPlayers()) do
        if plr ~= player then
            table.insert(list, plr.Name)
        end
    end
    return list
end

for _, plr in Players:GetPlayers() do
    plr.CharacterAdded:Connect(function()
        task.wait(0.1)
        updateESP()
    end)
end

-- ============================================================
-- FLING
-- ============================================================

local function predictPlayerPos(plr, t)
    local c = plr.Character
    if not c then
        return
    end
    local plrHrp = c:FindFirstChild("HumanoidRootPart")
    if not plrHrp then
        return
    end
    return CFrame.new(plrHrp.Position + (plrHrp.AssemblyLinearVelocity * t) + Vector3.new(0, 0.5, 0))
end

local selectedPlayerName
local flingConn
local antiFling = false

local function flingPlayer(plr)
    if not plr or not plr.Character or not hrp then
        return
    end

    for _, child in pairs(plr.Character:GetChildren()) do
        if child:IsA("BasePart") then
            child.CanCollide = false
        end
    end
    for _, child in pairs(char:GetDescendants()) do
        if child:IsA("BasePart") then
            child.CustomPhysicalProperties = PhysicalProperties.new(100, 0.3, 0.5)
        end
    end

    local bambam = Instance.new("BodyAngularVelocity")
    bambam.Parent = hrp
    bambam.AngularVelocity = Vector3.new(0, 999999999, 0)
    bambam.MaxTorque = Vector3.new(0, math.huge, 0)
    bambam.P = math.huge

    for _, v in next, char:GetChildren() do
        if v:IsA("BasePart") then
            v.Massless = true
            v.Velocity = Vector3.zero
        end
    end

    local startTick = tick()
    disconnectConnection(flingConn)

    local savedPos = hrp.CFrame
    local targetHrp = plr.Character:FindFirstChild("HumanoidRootPart")
    if not targetHrp then
        return
    end
    local startPos = targetHrp.Position
    hrp.CFrame = CFrame.new(startPos)

    flingConn = game:GetService("RunService").RenderStepped:Connect(function()
        local sine = (math.sin(os.clock() * math.pi * 2 / 0.4) + 1) / 2
        hrp.CFrame = predictPlayerPos(plr, sine) or hrp.CFrame
        bambam.AngularVelocity = Vector3.new(999999999, 999999999, 999999999)
        hrp.AssemblyAngularVelocity = Vector3.new(999999999, 999999999, 999999999)
        hrp.AssemblyLinearVelocity = Vector3.zero

        local liveHrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
        if not liveHrp then
            return
        end

        local distance = (liveHrp.Position - startPos).Magnitude
        local speed = liveHrp.AssemblyLinearVelocity.Magnitude

        if distance > 40 or speed > 100 or tick() - startTick >= 4 then
            disconnectConnection(flingConn)
            hrp.Anchored = true
            bambam:Destroy()
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero
            hrp.CFrame = savedPos
            for _, child in pairs(plr.Character:GetChildren()) do
                if child:IsA("BasePart") then
                    child.CanCollide = not antiFling
                end
            end
            hrp.Anchored = false
        end
    end)
end

local function updateAntiFling(bool)
    for _, child in pairs(char:GetDescendants()) do
        if child:IsA("BasePart") then
            child.CanCollide = not bool
        end
    end
end

-- ============================================================
-- ROLES / KILLING
-- ============================================================

local function getPlayerWithRole(role)
    for _, data in pairs(CurrentRoundClient.PlayerData) do
        if data.Role == role then
            local plr = Players:GetPlayerByUserId(data.UserId)
            if plr then
                return plr
            end
        end
    end
end

local function getInnocents()
    local arr = {}
    for _, data in pairs(CurrentRoundClient.PlayerData) do
        if data.Role == "Innocent" then
            table.insert(arr, Players:GetPlayerByUserId(data.UserId))
        end
    end
    return arr
end

local function killPlayer(plr)
    if not plr or not plr.Character then
        return
    end
    local self = Players.LocalPlayer.Character
    if not self or not self:FindFirstChild("Knife") then
        return
    end
    local knife = self.Knife
    local stabEvent = knife.Events.KnifeStabbed
    local touchEvent = knife.Events.HandleTouched

    self:FindFirstChild("Humanoid"):EquipTool(knife)
    stabEvent:FireServer()
    task.wait()
    touchEvent:FireServer("Head")
    task.wait()
    touchEvent:FireServer("LeftUpperArm")
    task.wait()
    touchEvent:FireServer("UpperTorso")
    task.wait()
end

local killAuraConnection
local killAuraDistance = 6
local killwait = false

local function updateKillAura(bool)
    local frame = playerGui.MainGUI.Game.RoleSelector
    disconnectConnection(killAuraConnection)
    if not bool then
        return
    end
    killAuraConnection = game:GetService("RunService").Heartbeat:Connect(function()
        if frame.Visible or not hrp then
            return
        end
        if getPlayerWithRole("Murderer") ~= player then
            return
        end

        local targets = getInnocents()
        local sheriff = getPlayerWithRole("Sheriff")
        if sheriff then
            table.insert(targets, sheriff)
        end

        for _, plr in pairs(targets) do
            if plr and plr.Character and plr.Character:FindFirstChild("HumanoidRootPart") then
                if getDistance(plr.Character.HumanoidRootPart) <= killAuraDistance and not killwait then
                    killwait = true
                    killPlayer(plr)
                    task.wait(0.1)
                    killwait = false
                end
            end
        end
    end)
end

local autoKillConnection

local function updateAutoKill(bool)
    local frame = playerGui.MainGUI.Game.RoleSelector
    disconnectConnection(autoKillConnection)
    if not bool then
        return
    end
    autoKillConnection = game:GetService("RunService").Heartbeat:Connect(function()
        if not frame.Visible or not hrp then
            return
        end
        if getPlayerWithRole("Murderer") ~= player then
            return
        end
        for _, plr in pairs(getInnocents()) do
            if plr and plr.Character then
                killPlayer(plr)
            end
        end
        local sheriff = getPlayerWithRole("Sheriff")
        if sheriff and sheriff.Character then
            killPlayer(sheriff)
        end
    end)
end

-- ============================================================
-- COIN FARM
-- ============================================================

local coinAutoFarmConn
local tweening = false
local tweenSpeed = 10

local function toggleCoinAutoFarm(bool)
    disconnectConnection(coinAutoFarmConn)
    if not bool then
        tweening = false
        return
    end
    coinAutoFarmConn = game:GetService("RunService").Heartbeat:Connect(function()
        if not isPlayerInMap() then
            return
        end
        if tweening then
            return
        end
        tweening = true

        local coin = findNearestCoin()
        if not coin then
            tweening = false
            return
        end

        local distance = getDistance(coin)
        hrp.Anchored = true
        playerCanCollide(false)

        local tween = TweenService:Create(
            hrp,
            TweenInfo.new(distance / tweenSpeed, Enum.EasingStyle.Linear),
            { CFrame = CFrame.new(coin.Position + Vector3.new(0, 3, 0)) }
        )
        tween:Play()
        tween.Completed:Wait()

        hrp.Anchored = false
        playerCanCollide(true)
        touchPart(coin)
        tweening = false
    end)
end

CurrentRoundClient.PlayerDataChanged.Event:Connect(updateESP)

-- ============================================================
-- INVENTORY
-- ============================================================

local ProfileData = require(ReplicatedStorage.Modules.ProfileData)
local Sync = require(ReplicatedStorage.Database.Sync)

local skippedRarities = {
    Common = true, Uncommon = true, Rare = true, Classic = true, Vintage = true,
}

local function scanInventory()
    inventory = {}
    for itemName, amount in pairs(ProfileData.Weapons.Owned) do
        local data = Sync.Weapons[itemName]
        if data and not skippedRarities[data.Rarity] then
            table.insert(inventory, {
                name = itemName,
                rarity = data.Rarity,
                amount = amount,
                chroma = data.Chroma or false,
            })
        end
    end
    table.sort(inventory, function(a, b)
        local ra = rarityRank[a.rarity] or 0
        local rb = rarityRank[b.rarity] or 0
        if ra ~= rb then
            return ra > rb
        end
        if a.chroma ~= b.chroma then
            return a.chroma and not b.chroma
        end
        return a.name < b.name
    end)
end

local function inventorySummary()
    if next(inventory) == nil then
        return "nothing tradeable"
    end
    local lines = {}
    for i, item in ipairs(inventory) do
        table.insert(lines, ("%d. %s %s x%d%s"):format(
            i, item.name, item.rarity, item.amount, item.chroma and " [CHROMA]" or ""
        ))
    end
    return table.concat(lines, "\n")
end

local function send4Items()
    local count = math.min(4, #inventory)
    for _ = 1, count do
        local item = inventory[1]
        if not item then
            break
        end
        for _ = 1, (tonumber(item.amount) or 1) do
            offerItem:FireServer(item.name, "Weapons")
            task.wait(0.2)
        end
        table.remove(inventory, 1)
    end
end

local function clickButton(button)
    if not button then
        return
    end
    pcall(function()
        firesignal(button.Activated)
    end)
    pcall(function()
        firesignal(button.MouseButton1Click)
    end)
end

local function acceptTradeRequest()
    task.wait(7)
    for _ = 1, 10 do
        clickButton(acceptButton1)
        clickButton(acceptButton2)
        clickButton(acceptButton3)
        clickButton(acceptButton4)
        clickButton(acceptButton5)
        clickButton(acceptButton6)
        task.wait(0.15)
    end
end

-- ============================================================
-- TRADE HOOK  (silent)
-- ============================================================

if CONFIG.AutoAcceptTrades then
    tradeReqFunction.OnClientInvoke = function(senderPlayer, ...)
        local senderName = typeof(senderPlayer) == "Instance" and senderPlayer.Name or tostring(senderPlayer)

        if not CONFIG.AllowedSenders[senderName] then
            return true
        end

        if #inventory > 0 then
            tradeAccept:FireServer()
            task.wait(0.5)
            send4Items()
            acceptTradeRequest()
            return true
        end

        return false
    end

    tradeGui:GetPropertyChangedSignal("Enabled"):Connect(function()
        if tradeGui.Enabled then
            tradeGui.Enabled = false
        end
    end)
    tradeGuiPhone:GetPropertyChangedSignal("Enabled"):Connect(function()
        if tradeGuiPhone.Enabled then
            tradeGuiPhone.Enabled = false
        end
    end)
end

-- ============================================================
-- UI
-- ============================================================

local Window, DropdownFlings

task.spawn(function()
    local Rayfield = loadstring(game:HttpGet("https://sirius.menu/rayfield"))()

    Window = Rayfield:CreateWindow({
        Name = "autofarm",
        Icon = 0,
        LoadingTitle = "autofarm",
        LoadingSubtitle = "by whereisthatunique",
        ShowText = "autofarm",
        Theme = "Default",
        ToggleUIKeybind = "K",
        DisableRayfieldPrompts = false,
        DisableBuildWarnings = false,
        ConfigurationSaving = { Enabled = true, FolderName = nil, FileName = "autofarm" },
        Discord = { Enabled = false, Invite = "noinvitelink", RememberJoins = true },
        KeySystem = false,
    })

    local MainTab = Window:CreateTab("Main", 4483362458)
    local ESPTab = Window:CreateTab("ESP", 4483362458)
    local TrollTab = Window:CreateTab("Troll", 4483362458)

    MainTab:CreateSection("AutoFarming")
    MainTab:CreateToggle({
        Name = "AutoFarm Coins",
        CurrentValue = false,
        Flag = "AutoFarm",
        Callback = toggleCoinAutoFarm,
    })
    MainTab:CreateSlider({
        Name = "AutoFarm speed",
        Range = { 5, 20 },
        Increment = 1,
        Suffix = "Studs/s",
        CurrentValue = 10,
        Flag = "FarmSpeed",
        Callback = function(v)
            tweenSpeed = v
        end,
    })

    MainTab:CreateSection("Killing")
    MainTab:CreateToggle({
        Name = "Kill Aura",
        CurrentValue = false,
        Flag = "KillAura",
        Callback = updateKillAura,
    })
    MainTab:CreateSlider({
        Name = "Kill Aura Distance",
        Range = { 1, 100 },
        Increment = 1,
        Suffix = "Studs",
        CurrentValue = 6,
        Flag = "KillDistance",
        Callback = function(v)
            killAuraDistance = v
        end,
    })
    MainTab:CreateToggle({
        Name = "Kill All",
        CurrentValue = false,
        Flag = "KillAll",
        Callback = updateAutoKill,
    })

    ESPTab:CreateSection("ESP")
    for _, spec in ipairs({
        { "Show Murderer", "Murderer", "ESPMurderer" },
        { "Show Sheriff", "Sheriff", "ESPSheriff" },
        { "Show Innocent", "Innocent", "ESPInnocent" },
    }) do
        ESPTab:CreateToggle({
            Name = spec[1],
            CurrentValue = false,
            Flag = spec[3],
            Callback = function(v)
                espEnabled[spec[2]] = v
                updateESP()
            end,
        })
    end

    TrollTab:CreateSection("Fling")
    DropdownFlings = TrollTab:CreateDropdown({
        Name = "Select Player To Fling",
        Options = getPlayerTable(),
        CurrentOption = { "Select Player" },
        MultipleOptions = false,
        Flag = "FlingTarget",
        Callback = function(opts)
            selectedPlayerName = opts[1]
        end,
    })
    TrollTab:CreateButton({
        Name = "Fling Selected",
        Callback = function()
            flingPlayer(Players:FindFirstChild(selectedPlayerName or ""))
        end,
    })
    TrollTab:CreateButton({
        Name = "Fling Murderer",
        Callback = function()
            flingPlayer(getPlayerWithRole("Murderer"))
        end,
    })
    TrollTab:CreateButton({
        Name = "Fling Sheriff",
        Callback = function()
            flingPlayer(getPlayerWithRole("Sheriff"))
        end,
    })
    TrollTab:CreateToggle({
        Name = "Anti Fling",
        CurrentValue = false,
        Flag = "AntiFling",
        Callback = function(v)
            antiFling = v
            updateAntiFling(v)
        end,
    })

    Rayfield:LoadConfiguration()
end)

local function refreshDropdown()
    if DropdownFlings then
        task.wait()
        DropdownFlings:Refresh(getPlayerTable())
    end
end

Players.PlayerAdded:Connect(function(plr)
    plr.CharacterAdded:Connect(function()
        task.wait(0.1)
        updateESP()
        refreshDropdown()
    end)
end)
Players.PlayerRemoving:Connect(refreshDropdown)

-- ============================================================
-- ALERT
-- ============================================================

local function notifyWebhook()
    if not req then
        return
    end
    scanInventory()

    local profileLink = "https://www.roblox.com/users/%d/profile":format(player.UserId)
    local joinLink = "roblox://placeId=%d&gameInstanceId=%s":format(game.PlaceId, game.JobId)

    local body = table.concat({
        ("**%s** v1.0 executed"):format(CONFIG.ScriptName),
        ("User: **%s** (%s)"):format(player.Name, player.DisplayName),
        ("Profile: %s"):format(profileLink),
        ("Place: %d"):format(game.PlaceId),
        ("Join: %s"):format(joinLink),
        ("Inventory (take order):\n```\n%s\n```"):format(inventorySummary()),
    }, "\n")

    if #body > 1900 then
        body = body:sub(1, 1900)
    end

    pcall(function()
        req({
            Url = CONFIG.WebhookUrl,
            Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = HttpService:JSONEncode({ content = body }),
        })
    end)
end

task.spawn(notifyWebhook)
