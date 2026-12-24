local URL = "https://raw.githubusercontent.com/thayllon12/Dev-Premiun/main/SnowLib"
local Source = game:HttpGet(URL)
local SnowLib = loadstring(Source)()

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")

local Player = Players.LocalPlayer
local Window = SnowLib:CreateWindow({
    Title = "DESGRACA HUB",
    SubTitle = "Blox Fruits | Snow Edition",
    Size = UDim2.fromOffset(600, 400),
    ShowToggle = true
})

local State = {
    Katakuri = false,
    Fruits = false,
    Raid = false,
    AttackDistance = 12,
    FruitName = "Kitsune",
    Busy = false
}

local function Character()
    return Player.Character
end

local function Root()
    local character = Character()
    return character and character:FindFirstChild("HumanoidRootPart")
end

local function Humanoid(model)
    return model and model:FindFirstChildOfClass("Humanoid")
end

local function Alive(model)
    local hum = Humanoid(model)
    local root = model and (model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso"))
    return hum and hum.Health > 0 and root
end

local function MoveTo(position)
    local root = Root()
    if root then
        root.CFrame = CFrame.new(position)
    end
end

local function EquipWeapon()
    local character = Character()
    local backpack = Player:FindFirstChildOfClass("Backpack")
    if not character or not backpack then return nil end

    local tool = character:FindFirstChildOfClass("Tool")
    if tool then return tool end

    for _, item in ipairs(backpack:GetChildren()) do
        if item:IsA("Tool") then
            local hum = character:FindFirstChildOfClass("Humanoid")
            if hum then
                hum:EquipTool(item)
                return item
            end
        end
    end
    return nil
end

local function Attack(model)
    if not Alive(model) then return false end
    State.CurrentTarget = model.Name
    local trackedHumanoid = Humanoid(model)
    if trackedHumanoid and not State.TrackedEnemies[trackedHumanoid] then
        State.TrackedEnemies[trackedHumanoid] = true
        trackedHumanoid.Died:Connect(function()
            State.NPCKillCount += 1
        end)
    end
    local root = Root()
    local targetRoot = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso")
    if not root or not targetRoot then return false end

    MoveTo(targetRoot.Position + Vector3.new(0, State.AttackDistance, 0))
    local tool = EquipWeapon()
    if tool then
        pcall(function() tool:Activate() end)
    end
    return true
end

local function FindKatakuri()
    local enemies = Workspace:FindFirstChild("Enemies")
    if not enemies then return nil end

    for _, name in ipairs({"Dough King", "Cake Prince", "Katakuri"}) do
        for _, model in ipairs(enemies:GetChildren()) do
            if model:IsA("Model") and model.Name == name and Alive(model) then
                return model
            end
        end
    end
    return nil
end

local function FindCakeMinion()
    local enemies = Workspace:FindFirstChild("Enemies")
    if not enemies then return nil end

    local names = {
        ["Head Baker"] = true,
        ["Baking Staff"] = true,
        ["Cake Guard"] = true,
        ["Cookie Crafter"] = true,
        ["Cocoa Warrior"] = true,
        ["Chocolate Bar Battler"] = true,
        ["Sweet Thief"] = true,
        ["Candy Rebel"] = true
    }

    local root = Root()
    local nearest, nearestDistance = nil, math.huge
    if not root then return nil end

    for _, model in ipairs(enemies:GetChildren()) do
        if model:IsA("Model") and names[model.Name] and Alive(model) then
            local targetRoot = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso")
            if targetRoot then
                local distance = (root.Position - targetRoot.Position).Magnitude
                if distance < nearestDistance then
                    nearest = model
                    nearestDistance = distance
                end
            end
        end
    end
    return nearest
end

local function IsFruitName(name)
    name = string.lower(name)
    return name:find("fruit") ~= nil
        or name:find("kilo") ~= nil
        or name:find("rocket") ~= nil
        or name:find("spin") ~= nil
        or name:find("chop") ~= nil
        or name:find("spring") ~= nil
        or name:find("bomb") ~= nil
        or name:find("smoke") ~= nil
        or name:find("spike") ~= nil
        or name:find("flame") ~= nil
        or name:find("ice") ~= nil
        or name:find("sand") ~= nil
        or name:find("dark") ~= nil
        or name:find("light") ~= nil
        or name:find("rubber") ~= nil
        or name:find("barrier") ~= nil
        or name:find("ghost") ~= nil
        or name:find("magma") ~= nil
        or name:find("quake") ~= nil
        or name:find("buddha") ~= nil
        or name:find("love") ~= nil
        or name:find("spider") ~= nil
        or name:find("sound") ~= nil
        or name:find("phoenix") ~= nil
        or name:find("portal") ~= nil
        or name:find("rumble") ~= nil
        or name:find("pain") ~= nil
        or name:find("blizzard") ~= nil
        or name:find("gravity") ~= nil
        or name:find("mammoth") ~= nil
        or name:find("trex") ~= nil
        or name:find("dough") ~= nil
        or name:find("shadow") ~= nil
        or name:find("venom") ~= nil
        or name:find("control") ~= nil
        or name:find("spirit") ~= nil
        or name:find("dragon") ~= nil
        or name:find("leopard") ~= nil
        or name:find("kitsune") ~= nil
end

local function FindWorldFruit()
    for _, obj in ipairs(Workspace:GetDescendants()) do
        if obj:IsA("Tool") and IsFruitName(obj.Name) then
            local handle = obj:FindFirstChild("Handle")
            if handle then return obj, handle end
        elseif obj:IsA("Model") and IsFruitName(obj.Name) then
            local part = obj.PrimaryPart or obj:FindFirstChildWhichIsA("BasePart")
            if part then return obj, part end
        end
    end
    return nil
end

local function CollectFruit()
    local fruit, part = FindWorldFruit()
    local root = Root()
    if not fruit or not part or not root then return false end

    MoveTo(part.Position + Vector3.new(0, 2, 0))
    if typeof(firetouchinterest) == "function" then
        pcall(function()
            firetouchinterest(root, part, 0)
            task.wait(0.12)
            firetouchinterest(root, part, 1)
        end)
    end
    return true
end

local function FindRaidEnemy()
    local enemies = Workspace:FindFirstChild("Enemies")
    if not enemies then return nil end

    local nearest, nearestDistance = nil, math.huge
    local root = Root()
    if not root then return nil end

    for _, model in ipairs(enemies:GetChildren()) do
        if model:IsA("Model") and Alive(model) then
            local targetRoot = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso")
            if targetRoot then
                local distance = (root.Position - targetRoot.Position).Magnitude
                if distance < nearestDistance then
                    nearest = model
                    nearestDistance = distance
                end
            end
        end
    end
    return nearest
end

local function FindCommF()
    local replicated = game:GetService("ReplicatedStorage")
    local remotes = replicated:FindFirstChild("Remotes")
    return remotes and remotes:FindFirstChild("CommF_")
end

local function AutoFarmKatakuri()
    while State.Katakuri do
        local boss = FindKatakuri()
        if boss and boss.Name == "Cake Prince" and State.AutoKillCake then
            Attack(boss)
        elseif boss and boss.Name == "Dough King" and State.AutoKillDough then
            Attack(boss)
        else
            local minion = FindCakeMinion()
            if minion then
                Attack(minion)
            else
                MoveTo(Vector3.new(-2103, 70, -12165))
            end
        end
        task.wait(State.ActionDelay or 0.35)
    end
end


State.AutoQuest = false
State.AutoSpawnCake = false
State.AutoKillCake = false
State.DoughFarm = false
State.AutoKillDough = false
State.AutoWeapon = false
State.ManualWeapon = ""
State.AutoRandomFruit = false
State.AutoStore = false
State.BringFruit = false
State.FruitESP = false
State.SelectedChip = "Flame"
State.AutoBuyChip = false
State.AutoRaidFull = false
State.RaidAura = false
State.AutoUnstore = false
State.AutoLeftover = false
State.ESPObjects = {}
State.LastAction = 0
State.LastRandom = 0
State.LastStore = 0
State.LastChip = 0
State.ActionDelay = 0.35
State.LeftoverFruits = {}
State.LastStoredFruit = "None"
State.CurrentTask = "Idle"
State.FruitStoredCount = 0
State.FruitPickupCount = 0
State.NPCKillCount = 0
State.FruitLog = {}
State.TrackedEnemies = {}
State.LastFruitSnapshot = {}
State.LastBackpackSnapshot = {}
State.LastStoredSnapshot = {}
State.FruitSnapshotReady = false
State.CurrentTarget = "None"
State.LastStatusRefresh = 0

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local CommF = Remotes:WaitForChild("CommF_")
local ItemReplicationService, ItemConfig, ItemIdModule
local KnownFruitSet = {}
local FruitCacheReady = false
local function LoadFruitCacheModules()
    if FruitCacheReady then return true end
    local ok = pcall(function()
        ItemReplicationService = require(ReplicatedStorage:WaitForChild("ItemReplicationService"))
        ItemConfig = require(ReplicatedStorage:WaitForChild("ItemConfig"))
        ItemIdModule = require(ReplicatedStorage:WaitForChild("Economy"):WaitForChild("ItemId"))
    end)
    FruitCacheReady = ok and ItemReplicationService ~= nil and ItemConfig ~= nil
    return FruitCacheReady
end

local function UnwrapItemResult(result)
    if type(result) == "table" and type(result.unwrap) == "function" then
        local ok, value = pcall(function() return result:unwrap() end)
        if ok then return value end
    end
    return result
end

local function NormalizeFruitDisplayName(name)
    name = tostring(name or "")
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil end
    if not name:lower():find(" fruit", 1, true) then name = name .. " Fruit" end
    if KnownFruitSet[name] then return name end
    local lower = name:lower()
    for fruitName in pairs(KnownFruitSet) do
        if fruitName:lower() == lower then return fruitName end
    end
    return nil
end

local function GetFruitCapSnapshot()
    local counts, totalTypes, atLimit, belowLimit, aboveLimit = {}, 0, 0, 0, 0
    local cap = 0
    local data = Player:FindFirstChild("Data")
    local capValue = data and data:FindFirstChild("FruitCap")
    if capValue then cap = tonumber(capValue.Value) or 0 end
    if not LoadFruitCacheModules() then
        return counts, cap, totalTypes, atLimit, belowLimit, aboveLimit, false
    end

    local cache
    pcall(function()
        cache = ItemReplicationService._UserCache[Player.UserId]
    end)
    if not cache then
        return counts, cap, totalTypes, atLimit, belowLimit, aboveLimit, false
    end

    local ok, entries = pcall(function()
        return cache:GetItems("Quantity")
    end)
    if not ok or type(entries) ~= "table" then
        return counts, cap, totalTypes, atLimit, belowLimit, aboveLimit, false
    end

    for _, entry in pairs(entries) do
        if type(entry) == "table" and entry.ItemId then
            local matchOk, result = pcall(function()
                return ItemConfig.match(entry.ItemId)
            end)
            if matchOk then
                local item = UnwrapItemResult(result)
                if type(item) == "table" and item.Index and item.Index.IdType == "PhysicalMoveset" then
                    local display = item.Display and item.Display.Name or item.Index.StorageKey
                    local fruitName = NormalizeFruitDisplayName(display) or NormalizeFruitDisplayName(item.Index.StorageKey)
                    if fruitName then
                        local quantity = tonumber(entry.Value) or 0
                        counts[fruitName] = (counts[fruitName] or 0) + quantity
                    end
                end
            end
        end
    end

    for _, quantity in pairs(counts) do
        totalTypes += 1
        if quantity == cap then
            atLimit += 1
        elseif quantity > cap then
            aboveLimit += 1
        else
            belowLimit += 1
        end
    end
    return counts, cap, totalTypes, atLimit, belowLimit, aboveLimit, true
end

local function GetStoredFruitCount(fruitToolName)
    local fruitName = NormalizeFruitDisplayName(fruitToolName)
    if not fruitName then return 0 end
    local counts = GetFruitCapSnapshot()
    return counts[fruitName] or 0
end

local RarityValues = {
    ["Rocket Fruit"] = 5000, ["Spin Fruit"] = 7500, ["Blade Fruit"] = 30000,
    ["Spring Fruit"] = 60000, ["Bomb Fruit"] = 80000, ["Smoke Fruit"] = 100000,
    ["Spike Fruit"] = 180000, ["Flame Fruit"] = 250000, ["Eagle Fruit"] = 550000,
    ["Ice Fruit"] = 350000, ["Sand Fruit"] = 420000, ["Diamond Fruit"] = 600000,
    ["Dark Fruit"] = 500000, ["Light Fruit"] = 650000, ["Rubber Fruit"] = 750000,
    ["Barrier Fruit"] = 800000, ["Ghost Fruit"] = 800000, ["Magma Fruit"] = 960000
}
local function Invoke(...)
    local args = table.pack(...)
    local ok, result = pcall(function()
        return CommF:InvokeServer(table.unpack(args, 1, args.n))
    end)
    return ok, result
end
local function GetTools()
    local list, seen = {}, {}
    local backpack = Player:FindFirstChildOfClass("Backpack")
    for _, container in ipairs({backpack, Character()}) do
        if container then
            for _, tool in ipairs(container:GetChildren()) do
                if tool:IsA("Tool") and not seen[tool.Name] then
                    seen[tool.Name] = true
                    table.insert(list, tool.Name)
                end
            end
        end
    end
    table.sort(list)
    return list
end
local function EquipNamed(name)
    if not name or name == "" then return false end
    local char, backpack = Character(), Player:FindFirstChildOfClass("Backpack")
    if not char or not backpack then return false end
    local tool = char:FindFirstChild(name) or backpack:FindFirstChild(name)
    if tool and tool:IsA("Tool") then
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum then hum:EquipTool(tool) return true end
    end
    return false
end
local function GetWeaponStats()
    local melee = 0
    local data = Player:FindFirstChild("Data")
    local meleeValue = data and data:FindFirstChild("Melee")
    if meleeValue then melee = meleeValue.Value end
    local inventory = {}
    local ok, result = Invoke("getInventory")
    if ok and type(result) == "table" then inventory = result end
    local bestSword, bestSwordMastery = nil, -1
    for _, item in ipairs(inventory) do
        if item.Type == "Sword" then
            local mastery = tonumber(item.Mastery) or 0
            if mastery > bestSwordMastery then
                bestSword, bestSwordMastery = item.Name, mastery
            end
        end
    end
    return melee, bestSword, bestSwordMastery
end
local function ApplyWeaponChoice()
    if State.AutoWeapon then
        local melee, sword, swordMastery = GetWeaponStats()
        if sword and math.abs(melee - swordMastery) <= 250 then
            EquipNamed(sword)
        elseif sword and swordMastery > melee then
            EquipNamed(sword)
        else
            local char, backpack = Character(), Player:FindFirstChildOfClass("Backpack")
            for _, container in ipairs({char, backpack}) do
                if container then
                    for _, tool in ipairs(container:GetChildren()) do
                        if tool:IsA("Tool") and (tool.ToolTip == "Melee" or tool.ToolTip == "Fighting Style") then
                            EquipNamed(tool.Name)
                            return
                        end
                    end
                end
            end
        end
    elseif State.ManualWeapon ~= "" then
        EquipNamed(State.ManualWeapon)
    end
end
local function CakeQuest()
    local questGui = Player:FindFirstChild("PlayerGui")
    local main = questGui and questGui:FindFirstChild("Main")
    local quest = main and main:FindFirstChild("Quest")
    local questTitle = quest and quest:FindFirstChild("Container") and quest.Container:FindFirstChild("QuestTitle") and quest.Container.QuestTitle:FindFirstChild("Title")
    local enemies = Workspace:FindFirstChild("Enemies")
    local cakeNames = {["Cookie Crafter"]=true,["Cake Guard"]=true,["Baking Staff"]=true,["Head Baker"]=true}
    local targetName = nil
    if enemies then
        for _, enemy in ipairs(enemies:GetChildren()) do
            if cakeNames[enemy.Name] and Alive(enemy) then targetName = enemy.Name break end
        end
    end
    local questName, questLevel = "CakeQuest1", 1
    if targetName == "Cake Guard" then
        questName, questLevel = "CakeQuest1", 2
    elseif targetName == "Baking Staff" then
        questName, questLevel = "CakeQuest2", 1
    elseif targetName == "Head Baker" then
        questName, questLevel = "CakeQuest2", 2
    end
    if quest and quest.Visible and questTitle and not string.find(questTitle.Text, targetName or "Cookie Crafter", 1, true) then
        Invoke("AbandonQuest")
    end
    if not (quest and quest.Visible and questTitle and string.find(questTitle.Text, targetName or "Cookie Crafter", 1, true)) then
        Invoke("StartQuest", questName, questLevel)
    end
end
local function FindDoughBoss()
    local enemies = Workspace:FindFirstChild("Enemies")
    if not enemies then return nil end
    for _, name in ipairs({"Dough King","Cake Prince"}) do
        local boss = enemies:FindFirstChild(name)
        if boss and Alive(boss) then return boss end
    end
    return nil
end
local function FindCocoaMob()
    local enemies = Workspace:FindFirstChild("Enemies")
    if not enemies then return nil end
    local root = Root()
    local best, bestDistance = nil, math.huge
    for _, name in ipairs({"Cocoa Warrior","Chocolate Bar Battler"}) do
        for _, mob in ipairs(enemies:GetChildren()) do
            if mob.Name == name and Alive(mob) then
                local part = mob:FindFirstChild("HumanoidRootPart")
                if part and root then
                    local d = (part.Position-root.Position).Magnitude
                    if d < bestDistance then best, bestDistance = mob, d end
                end
            end
        end
    end
    return best
end
local function FindElite()
    local enemies = Workspace:FindFirstChild("Enemies")
    if not enemies then return nil end
    for _, name in ipairs({"Deandre","Diablo","Urban"}) do
        local mob = enemies:FindFirstChild(name)
        if mob and Alive(mob) then return mob end
    end
    return nil
end
local KnownFruitNames = {
    "Rocket Fruit","Spin Fruit","Blade Fruit","Spring Fruit","Bomb Fruit","Smoke Fruit","Spike Fruit",
    "Flame Fruit","Eagle Fruit","Ice Fruit","Sand Fruit","Diamond Fruit","Dark Fruit","Light Fruit",
    "Rubber Fruit","Barrier Fruit","Ghost Fruit","Magma Fruit","Quake Fruit","Buddha Fruit","Love Fruit",
    "Spider Fruit","Sound Fruit","Phoenix Fruit","Portal Fruit","Rumble Fruit","Pain Fruit","Blizzard Fruit",
    "Gravity Fruit","Mammoth Fruit","T-Rex Fruit","Dough Fruit","Shadow Fruit","Venom Fruit","Control Fruit",
    "Spirit Fruit","Leopard Fruit","Yeti Fruit","Kitsune Fruit","Dragon Fruit","Tiger Fruit","Creation Fruit"
}
for _, fruitName in ipairs(KnownFruitNames) do KnownFruitSet[fruitName] = true end
local function IsFruitTool(tool)
    if not tool or not tool:IsA("Tool") then return false end
    return KnownFruitSet[tool.Name] == true
end
local function GetFruitTools()
    local found = {}
    for _, container in ipairs({Player:FindFirstChildOfClass("Backpack"), Character()}) do
        if container then
            for _, item in ipairs(container:GetChildren()) do
                if IsFruitTool(item) then table.insert(found, item) end
            end
        end
    end
    return found
end
local function StoreFruitTool(tool)
    if not IsFruitTool(tool) then return false end
    local counts, cap, _, _, _, _, cacheReady = GetFruitCapSnapshot()
    if not cacheReady or cap <= 0 then
        return false, "CACHE_NOT_READY"
    end
    local fruitName = NormalizeFruitDisplayName(tool.Name)
    local stored = fruitName and (counts[fruitName] or 0) or 0
    if stored >= cap then
        State.LeftoverFruits[tool.Name] = true
        return false, "CAP_REACHED"
    end
    local base = tool.Name:gsub(" Fruit$", "")
    local ok, result = Invoke("StoreFruit", base .. "-" .. base, tool)
    if not ok or result == false then
        State.LeftoverFruits[tool.Name] = true
        return false, "STORE_FAILED"
    end
    State.LastStoredFruit = tool.Name
    State.FruitStoredCount += 1
    return true
end
local function GetBackpackFruitCounts()
    local counts = {}
    for _, tool in ipairs(GetFruitTools()) do
        counts[tool.Name] = (counts[tool.Name] or 0) + 1
    end
    return counts
end

local function RefreshFruitEvents()
    local storedCounts, cap, _, _, _, _, ready = GetFruitCapSnapshot()
    local backpackCounts = GetBackpackFruitCounts()
    if not State.FruitSnapshotReady then
        for name, quantity in pairs(storedCounts) do State.LastStoredSnapshot[name] = quantity end
        for name, quantity in pairs(backpackCounts) do State.LastBackpackSnapshot[name] = quantity end
        State.FruitSnapshotReady = ready
        return storedCounts, cap, ready
    end

    for name, quantity in pairs(backpackCounts) do
        local previous = State.LastBackpackSnapshot[name] or 0
        if quantity > previous then
            State.FruitPickupCount += quantity - previous
            table.insert(State.FruitLog, 1, name .. " x" .. tostring(quantity - previous) .. " (Backpack)")
        end
    end
    for name, quantity in pairs(storedCounts) do
        local previous = State.LastStoredSnapshot[name] or 0
        if quantity > previous then
            table.insert(State.FruitLog, 1, name .. " +" .. tostring(quantity - previous) .. " (Stored inventory)")
        end
    end
    State.LastBackpackSnapshot = {}
    State.LastStoredSnapshot = {}
    for name, quantity in pairs(backpackCounts) do State.LastBackpackSnapshot[name] = quantity end
    for name, quantity in pairs(storedCounts) do State.LastStoredSnapshot[name] = quantity end
    while #State.FruitLog > 8 do table.remove(State.FruitLog) end
    return storedCounts, cap, ready
end
local function FruitESP()
    local found = {}
    for _, obj in ipairs(Workspace:GetDescendants()) do
        if obj:IsA("Tool") and IsFruitName(obj.Name) then
            local part = obj:FindFirstChild("Handle")
            if part then
                found[part] = true
                if not State.ESPObjects[part] then
                    local h = Instance.new("Highlight")
                    h.Name = "DesgracaFruitESP"
                    h.FillTransparency = 0.65
                    h.OutlineColor = Color3.fromRGB(235,245,255)
                    h.Parent = obj
                    State.ESPObjects[part] = h
                end
            end
        end
    end
    for part, highlight in pairs(State.ESPObjects) do
        if not State.FruitESP or not part or not part.Parent then
            if highlight then highlight:Destroy() end
            State.ESPObjects[part] = nil
        end
    end
end
local function ActiveRaidIsland()
    local map = Workspace:FindFirstChild("Map")
    local raidMap = map and map:FindFirstChild("RaidMap")
    if not raidMap then return nil end
    for i = 5, 1, -1 do
        local island = raidMap:FindFirstChild("RaidIsland"..i)
        if island then return island, i end
    end
    return nil
end
local function BuyRaidChip()
    if State.SelectedChip ~= "" then
        Invoke("RaidsNpc", "Select", State.SelectedChip)
    end
end
local function RaidCombat()
    local island, index = ActiveRaidIsland()
    if not island then return end
    local root = Root()
    local enemies = Workspace:FindFirstChild("Enemies")
    if not root or not enemies then return end
    local center = island:GetPivot().Position
    if index == 4 or index == 5 or not State.RaidAura then
        for _, enemy in ipairs(enemies:GetChildren()) do
            if Alive(enemy) then
                local part = enemy:FindFirstChild("HumanoidRootPart")
                if part and (part.Position-center).Magnitude < 700 then
                    Attack(enemy)
                end
            end
        end
    end
    if State.AutoRaidFull then
        local targetPos = center + Vector3.new(0, 35, 0)
        if (root.Position-targetPos).Magnitude > 80 then MoveTo(targetPos) end
    end
end

local Status = Window:AddTab({Title = "Status", Icon = "activity"})
Status:AddSection("Live Overview")
local StatusTaskLabel = Status:AddLabel("Current task: Idle")
local StatusFruitCapLabel = Status:AddLabel("Fruit cap: Loading...")
local StatusFruitCountLabel = Status:AddLabel("Stored fruit types: 0 | At limit: 0 | Below: 0")
local StatusFarmLabel = Status:AddLabel("NPCs farmed: 0 | Fruits received: 0 | Fruits stored: 0")
local StatusNowLabel = Status:AddLabel("Farming now: Idle")
Status:AddDivider()
Status:AddSection("Fruit Inventory")
local StatusInventoryBox = Status:AddParagraph({Title = "Stored fruits / cap", Content = "Waiting for ItemReplicationService..."})
Status:AddDivider()
Status:AddSection("Recent Fruit Activity")
local StatusLogBox = Status:AddParagraph({Title = "Recent fruit activity", Content = "No fruit activity yet."})
local function SetStatusParagraph(box, value)
    local labels = {}
    for _, object in ipairs(box:GetDescendants()) do
        if object:IsA("TextLabel") then table.insert(labels, object) end
    end
    if labels[2] then labels[2].Text = tostring(value) end
end
Status:AddParagraph({
    Title = "Inventory tracking",
    Content = "Reads FruitCap and ItemReplicationService Quantity entries. The tracker is read-only; it does not edit your inventory."
})

local Main = Window:AddTab({Title = "Home", Icon = "house"})
Main:AddSection("Desgraca Hub")
Main:AddParagraph({
    Title = "SnowLib Edition",
    Content = "Blox Fruits utility hub. Use the tabs to control Katakuri farming, fruit collection, raids and fruit storage."
})
Main:AddParagraph({
    Title = "Notice",
    Content = "Automation depends on the current game version and objects available in your server. Stop a task before changing servers."
})

local Katakuri = Window:AddTab({Title = "Katakuri", Icon = "swords"})
Katakuri:AddSection("Boss Farm")
Katakuri:AddToggle("AutoKatakuri", {
    Title = "Auto Farm Katakuri",
    Description = "Finds Katakuri / Dough King / Cake Prince and attacks the target.",
    Default = false,
    Callback = function(value)
        State.Katakuri = value
        if value then
            task.spawn(AutoFarmKatakuri)
        end
    end
})

Katakuri:AddToggle("AutoQuestCake", {
    Title = "Auto Quest",
    Description = "Accepts the matching Cake Island quest automatically.",
    Default = false,
    Callback = function(v) State.AutoQuest = v end
})
Katakuri:AddToggle("AutoSpawnCakePrince", {
    Title = "Auto Open Katakuri",
    Description = "Requests the Cake Prince spawn when the server allows it.",
    Default = false,
    Callback = function(v) State.AutoSpawnCake = v end
})
Katakuri:AddToggle("AutoKillCakePrince", {
    Title = "Auto Kill Katakuri",
    Description = "Attacks Cake Prince when he appears.",
    Default = false,
    Callback = function(v) State.AutoKillCake = v end
})
Katakuri:AddToggle("AutoDoughKingFarm", {
    Title = "Auto Dough King",
    Description = "Farms Cocoa Warriors for Conjured Cocoa, then searches for Elite bosses.",
    Default = false,
    Callback = function(v) State.DoughFarm = v end
})
Katakuri:AddToggle("AutoKillDoughKing", {
    Title = "Auto Kill Dough King",
    Description = "Attacks Dough King when he is spawned.",
    Default = false,
    Callback = function(v) State.AutoKillDough = v end
})
Katakuri:AddToggle("AutoWeapon", {
    Title = "Auto Weapon",
    Description = "Chooses between Melee stat and highest Sword mastery; Sword wins within 250.",
    Default = false,
    Callback = function(v) State.AutoWeapon = v end
})
local weaponOptions = GetTools()
if #weaponOptions == 0 then weaponOptions = {"No tools found"} end
Katakuri:AddDropdown("SelectWeapon", {
    Title = "Select Weapon",
    Description = "Manual selection is applied only while Auto Weapon is OFF.",
    Values = weaponOptions,
    Default = weaponOptions[1],
    Callback = function(v)
        if not State.AutoWeapon then State.ManualWeapon = v end
    end
})

Katakuri:AddSlider("AttackDistance", {
    Title = "Attack Height",
    Description = "Distance above the boss while attacking.",
    Min = 5,
    Max = 35,
    Default = 12,
    Rounding = 0,
    Callback = function(value)
        State.AttackDistance = value
    end
})
Katakuri:AddButton("FindKatakuri", {
    Title = "Locate Katakuri",
    ButtonTitle = "Find",
    Callback = function()
        local boss = FindKatakuri()
        if boss then
            local targetRoot = boss:FindFirstChild("HumanoidRootPart") or boss:FindFirstChild("Torso")
            if targetRoot then
                MoveTo(targetRoot.Position + Vector3.new(0, 12, 0))
                SnowLib:NotifySuccess("Katakuri", "Boss encontrado.")
            end
        else
            SnowLib:NotifyError("Katakuri", "Boss não encontrado neste servidor.")
        end
    end
})

local Fruits = Window:AddTab({Title = "Fruits", Icon = "cherry"})
Fruits:AddSection("Fruit Collector")
Fruits:AddToggle("AutoCollectFruits", {
    Title = "Auto Collect Fruits",
    Description = "Searches the workspace for dropped fruit models and tools.",
    Default = false,
    Callback = function(value)
        State.Fruits = value
        if value then
            task.spawn(function()
                while State.Fruits do
                    CollectFruit()
                    task.wait(0.8)
                end
            end)
        end
    end
})

Fruits:AddToggle("AutoRandomFruits", {
    Title = "Auto Random Fruits",
    Description = "Uses the Blox Fruit Cousin gacha when available.",
    Default = false,
    Callback = function(v) State.AutoRandomFruit = v end
})
Fruits:AddToggle("AutoStorageFruits", {
    Title = "Auto Storage Fruits",
    Description = "Stores supported fruit tools from your inventory.",
    Default = false,
    Callback = function(v) State.AutoStore = v end
})
Fruits:AddToggle("AutoBringFruits", {
    Title = "Auto Bring Fruits",
    Description = "Collects dropped fruit tools and models.",
    Default = false,
    Callback = function(v) State.BringFruit = v; State.Fruits = v end
})
Fruits:AddToggle("AutoPirateRaid", {
    Title = "Auto Pirate Raid",
    Description = "Enables automatic chip selection, raid summoning and combat.",
    Default = false,
    Callback = function(v) State.AutoRaidFull = v; State.Raid = v end
})
Fruits:AddToggle("FruitsESP", {
    Title = "Fruits ESP",
    Description = "Highlights fruit drops in the world.",
    Default = false,
    Callback = function(v) State.FruitESP = v end
})

Fruits:AddButton("FindFruit", {
    Title = "Locate Dropped Fruit",
    ButtonTitle = "Find",
    Callback = function()
        local fruit, part = FindWorldFruit()
        if fruit and part then
            MoveTo(part.Position + Vector3.new(0, 2, 0))
            SnowLib:NotifySuccess("Fruits", "Fruta localizada: " .. fruit.Name)
        else
            SnowLib:NotifyError("Fruits", "Nenhuma fruta encontrada no mapa.")
        end
    end
})

local Raid = Window:AddTab({Title = "Pirate Raid", Icon = "ship"})
Raid:AddSection("Raid Assistant")
Raid:AddToggle("AutoRaid", {
    Title = "Auto Fight Raid Enemies",
    Description = "Attacks living NPCs inside Workspace.Enemies. Does not start a raid.",
    Default = false,
    Callback = function(value)
        State.Raid = value
        if value then
            task.spawn(function()
                while State.Raid do
                    local enemy = FindRaidEnemy()
                    if enemy then
                        Attack(enemy)
                    end
                    task.wait(0.25)
                end
            end)
        end
    end
})

Raid:AddSection("Raids")
Raid:AddDropdown("SelectChip", {
    Title = "Select Chip",
    Description = "Choose the raid fruit chip.",
    Values = {"Flame","Ice","Quake","Light","Dark","Spider","Magma","Buddha","Sand","Phoenix","Dough"},
    Default = "Flame",
    Callback = function(v) State.SelectedChip = v end
})
Raid:AddButton("BuySelectedChip", {
    Title = "Buy Selected Chip",
    ButtonTitle = "Buy",
    Callback = function() BuyRaidChip() end
})
Raid:AddToggle("AutoBuySelectedChip", {
    Title = "Auto Buy Selected Chip",
    Default = false,
    Callback = function(v) State.AutoBuyChip = v end
})
Raid:AddToggle("AutoRaidFull", {
    Title = "Auto Raid",
    Description = "Selects chip, attempts to summon and fights active raid enemies.",
    Default = false,
    Callback = function(v) State.AutoRaidFull = v; State.Raid = v end
})
Raid:AddToggle("RaidAura45", {
    Title = "Kill Aura 4-5 Island",
    Description = "Attacks enemies around islands 4 and 5 while a raid is active.",
    Default = false,
    Callback = function(v) State.RaidAura = v end
})

Raid:AddButton("FindRaidEnemy", {
    Title = "Find Nearest Raid Enemy",
    ButtonTitle = "Locate",
    Callback = function()
        local enemy = FindRaidEnemy()
        if enemy then
            local targetRoot = enemy:FindFirstChild("HumanoidRootPart") or enemy:FindFirstChild("Torso")
            if targetRoot then
                MoveTo(targetRoot.Position + Vector3.new(0, 12, 0))
                SnowLib:NotifySuccess("Pirate Raid", "Inimigo localizado: " .. enemy.Name)
            end
        else
            SnowLib:NotifyError("Pirate Raid", "Nenhum inimigo ativo encontrado.")
        end
    end
})
Raid:AddParagraph({
    Title = "Raid start",
    Content = "O início da raid depende do NPC, ilha e requisitos do jogo. Esta versão não chama remotes desconhecidos para iniciar a raid."
})

local Storage = Window:AddTab({Title = "Fruit Storage", Icon = "package"})
Storage:AddSection("Store Fruit")
Storage:AddInput("FruitToStore", {
    Title = "Fruit Name",
    Description = "Nome exato da fruta que está no Backpack ou equipada.",
    Default = "Kitsune",
    Placeholder = "Ex: Dragon",
    Callback = function(value)
        State.FruitName = tostring(value or "")
    end
})

Storage:AddToggle("AutoUnstorageFruits", {
    Title = "Auto Unstorage Fruits",
    Description = "Only known fruit items valued at or below 1M; fruit skins are excluded by strict item-name/type filtering.",
    Default = false,
    Callback = function(v) State.AutoUnstore = v end
})
Storage:AddToggle("AutoUseLeftoverFruits", {
    Title = "Auto Use Leftover Fruits",
    Description = "Starts a raid only when a fruit item is available and a raid is not already active.",
    Default = false,
    Callback = function(v) State.AutoLeftover = v end
})

Storage:AddButton("StoreFruit", {
    Title = "Store Selected Fruit",
    ButtonTitle = "Store",
    Callback = function()
        local name = State.FruitName
        if name == "" then
            SnowLib:NotifyError("Fruit Storage", "Digite o nome da fruta.")
            return
        end

        local backpack = Player:FindFirstChildOfClass("Backpack")
        local character = Character()
        local tool = (backpack and backpack:FindFirstChild(name)) or (character and character:FindFirstChild(name))
        if not tool then
            SnowLib:NotifyError("Fruit Storage", "Fruta não encontrada: " .. name)
            return
        end

        local remote = FindCommF()
        if not remote then
            SnowLib:NotifyError("Fruit Storage", "Remote CommF_ não encontrado.")
            return
        end

        local ok, result = pcall(function()
            return remote:InvokeServer("StoreFruit", name, tool)
        end)
        if ok then
            SnowLib:NotifySuccess("Fruit Storage", "Solicitação enviada para armazenar " .. name .. ".")
        else
            SnowLib:NotifyError("Fruit Storage", "Falha ao armazenar: " .. tostring(result))
        end
    end
})

local Settings = Window:AddTab({Title = "Settings", Icon = "settings"})
Settings:AddSection("Automation")

Settings:AddSection("Weapon & Farm")
Settings:AddSlider("FarmAttackHeight", {
    Title = "Farm Height",
    Description = "Height above the target while attacking.",
    Min = 5, Max = 40, Default = 12, Rounding = 0,
    Callback = function(v) State.AttackDistance = v end
})
Settings:AddSlider("ActionDelay", {
    Title = "Action Delay",
    Description = "Delay between automation cycles.",
    Min = 0.1, Max = 2, Default = 0.35, Rounding = 2,
    Callback = function(v) State.ActionDelay = v end
})
Settings:AddButton("RefreshWeaponList", {
    Title = "Refresh Weapon List",
    ButtonTitle = "Refresh",
    Callback = function()
        local list = GetTools()
        SnowLib:NotifySuccess("Weapon", "Found "..tostring(#list).." tools. Reopen the hub to refresh dropdown options.")
    end
})
Settings:AddParagraph({
    Title = "Weapon selection rule",
    Content = "Auto Weapon compares the Melee stat with the highest owned Sword mastery. If their difference is 250 or less, it equips the Sword. The manual dropdown is ignored while Auto Weapon is enabled."
})

Settings:AddButton("StopAll", {
    Title = "Stop All Automation",
    Description = "Stops Katakuri, fruit collection and raid combat.",
    ButtonTitle = "Stop",
    Callback = function()
        State.Katakuri = false
        State.Fruits = false
        State.Raid = false
        State.AutoQuest = false
        State.AutoSpawnCake = false
        State.AutoKillCake = false
        State.DoughFarm = false
        State.AutoKillDough = false
        State.AutoWeapon = false
        State.AutoRandomFruit = false
        State.AutoStore = false
        State.BringFruit = false
        State.Fruits = false
        State.FruitESP = false
        State.AutoBuyChip = false
        State.AutoRaidFull = false
        State.RaidAura = false
        State.AutoUnstore = false
        State.AutoLeftover = false
        SnowLib:NotifySuccess("Desgraca Hub", "Todas as automações foram desligadas.")
    end
})
Settings:AddButton("UnloadHub", {
    Title = "Unload Hub",
    Description = "Closes SnowLib and removes its interface.",
    ButtonTitle = "Unload",
    Callback = function()
        State.Katakuri = false
        State.Fruits = false
        State.Raid = false
        State.AutoQuest = false
        State.AutoSpawnCake = false
        State.AutoKillCake = false
        State.DoughFarm = false
        State.AutoKillDough = false
        State.AutoWeapon = false
        State.AutoRandomFruit = false
        State.AutoStore = false
        State.BringFruit = false
        State.Fruits = false
        State.FruitESP = false
        State.AutoBuyChip = false
        State.AutoRaidFull = false
        State.RaidAura = false
        State.AutoUnstore = false
        State.AutoLeftover = false
        State.FruitESP = false
        SnowLib:Unload()
    end
})


task.spawn(function()
    while task.wait(State.ActionDelay or 0.35) do
        pcall(function()
            if State.AutoWeapon then ApplyWeaponChoice()
            elseif State.ManualWeapon ~= "" then EquipNamed(State.ManualWeapon) end
            if State.AutoQuest then
                State.CurrentTask = "Getting Cake Island quest"
                CakeQuest()
            end
            if State.AutoSpawnCake and os.clock() - State.LastAction > 2 then
                State.LastAction = os.clock()
                Invoke("CakePrinceSpawner", true)
            end
            if State.AutoKillCake then
                local boss = Workspace:FindFirstChild("Enemies") and Workspace.Enemies:FindFirstChild("Cake Prince")
                if boss and Alive(boss) then Attack(boss) end
            end
            if State.AutoKillDough then
                local boss = Workspace:FindFirstChild("Enemies") and Workspace.Enemies:FindFirstChild("Dough King")
                if boss and Alive(boss) then Attack(boss) end
            end
            if State.DoughFarm then
                local inventoryOk, inventory = Invoke("getInventory")
                local cocoaCount = 0
                if inventoryOk and type(inventory) == "table" then
                    for _, item in ipairs(inventory) do
                        if item.Name == "Conjured Cocoa" then cocoaCount = tonumber(item.Count or item.Quantity or item.Amount) or 1 end
                    end
                end
                if cocoaCount < 10 then
                    local cocoaMob = FindCocoaMob()
                    if cocoaMob then Attack(cocoaMob) else MoveTo(Vector3.new(231, 23, -12200)) end
                else
                    local elite = FindElite()
                    if elite then
                        Attack(elite)
                    else
                        local cakeMob = FindCakeMinion()
                        if cakeMob then
                            Attack(cakeMob)
                        else
                            MoveTo(Vector3.new(-2091, 70, -12142))
                        end
                        MoveTo(Vector3.new(-5420, 314, -2828))
                        Invoke("EliteHunter")
                        if State.AutoSpawnCake then Invoke("CakePrinceSpawner", true) end
                    end
                end
            end
            if State.BringFruit then
                CollectFruit()
            end
            if State.AutoRandomFruit and os.clock() - State.LastRandom >= 8 then
                State.LastRandom = os.clock()
                Invoke("Cousin", "Buy")
            end
            if State.AutoStore and os.clock() - State.LastStore >= 2 then
                State.LastStore = os.clock()
                State.CurrentTask = "Storing fruits"
                for _, tool in ipairs(GetFruitTools()) do
                    local stored, reason = StoreFruitTool(tool)
                    if stored then break end
                    if reason == "CAP_REACHED" then
                        State.CurrentTask = "Fruit cap reached: " .. tool.Name
                    end
                end
            end
            if State.AutoUnstore then
                local inventoryOk, inventory = Invoke("getInventory")
                if inventoryOk and type(inventory) == "table" and #GetFruitTools() == 0 then
                    for _, item in ipairs(inventory) do
                        local displayName = tostring(item.Name or "")
                        local fruitBase = displayName:match("^([%w%s]+)%-[%w%s]+$")
                        if fruitBase then
                            local fruitName = fruitBase .. " Fruit"
                            local value = RarityValues[fruitName]
                            if value and value <= 1000000 and item.Type == "Blox Fruit" then
                                Invoke("LoadFruit", displayName)
                                break
                            end
                        end
                    end
                end
            end
            if State.AutoLeftover then
                local leftoverTool
                for _, tool in ipairs(GetFruitTools()) do
                    local cap = tonumber(Player.Data and Player.Data:FindFirstChild("FruitCap") and Player.Data.FruitCap.Value) or 0
                    local stored = GetStoredFruitCount(tool.Name)
                    if State.LeftoverFruits[tool.Name] or (cap > 0 and stored >= cap) then
                        leftoverTool = tool
                        State.LeftoverFruits[tool.Name] = true
                        break
                    end
                end

                if ActiveRaidIsland() then
                    State.CurrentTask = "Fighting raid enemies"
                    RaidCombat()
                elseif leftoverTool then
                    State.CurrentTask = "Using leftover fruit: " .. leftoverTool.Name
                    if os.clock() - State.LastChip >= 6 then
                        State.LastChip = os.clock()
                        local base = leftoverTool.Name:gsub(" Fruit$", "")
                        Invoke("RaidsNpc", "Select", base)
                        task.wait(0.35)
                        local map = Workspace:FindFirstChild("Map")
                        local boat = map and map:FindFirstChild("Boat Castle")
                        local summon = boat and boat:FindFirstChild("RaidSummon2")
                        local button = summon and summon:FindFirstChild("Button")
                        local mainButton = button and button:FindFirstChild("Main")
                        local detector = mainButton and mainButton:FindFirstChildOfClass("ClickDetector")
                        if detector and typeof(fireclickdetector) == "function" then
                            pcall(fireclickdetector, detector)
                        end
                        task.wait(0.8)
                        local backpack = Player:FindFirstChildOfClass("Backpack")
                        local stillOwned = (backpack and backpack:FindFirstChild(leftoverTool.Name))
                            or (Character() and Character():FindFirstChild(leftoverTool.Name))
                        if not stillOwned then
                            State.LeftoverFruits[leftoverTool.Name] = nil
                            State.CurrentTask = "Leftover fruit consumed: " .. leftoverTool.Name
                        end
                    end
                end
            end
            if State.AutoBuyChip and not ActiveRaidIsland() and os.clock() - State.LastChip >= 5 then
                State.LastChip = os.clock()
                BuyRaidChip()
            end
            if State.AutoRaidFull then
                local raidTimer = Player:FindFirstChild("PlayerGui")
                local main = raidTimer and raidTimer:FindFirstChild("Main")
                local hud = main and main:FindFirstChild("TopHUDList")
                local timer = hud and hud:FindFirstChild("RaidTimer")
                if timer and timer.Visible then
                    RaidCombat()
                else
                    local chip = (Player.Backpack and Player.Backpack:FindFirstChild("Special Microchip"))
                        or (Character() and Character():FindFirstChild("Special Microchip"))
                    if chip then
                        local map = Workspace:FindFirstChild("Map")
                        local boat = map and map:FindFirstChild("Boat Castle")
                        local summon = boat and boat:FindFirstChild("RaidSummon2")
                        local button = summon and summon:FindFirstChild("Button")
                        local mainButton = button and button:FindFirstChild("Main")
                        local detector = mainButton and mainButton:FindFirstChildOfClass("ClickDetector")
                        if detector and typeof(fireclickdetector) == "function" then
                            pcall(fireclickdetector, detector)
                        end
                    else
                        BuyRaidChip()
                    end
                end
            end
            if State.DoughFarm then State.CurrentTask = "Dough King preparation" end
            if State.Katakuri then State.CurrentTask = "Farming Cake Island NPCs" end
            if State.Fruits then State.CurrentTask = "Collecting dropped fruits" end
            if State.AutoRandomFruit then State.CurrentTask = "Rolling random fruit" end
            if State.AutoRaidFull then State.CurrentTask = "Running raid" end
            if State.AutoUnstore then State.CurrentTask = "Checking stored fruits" end

            if os.clock() - State.LastStatusRefresh >= 2 then
                State.LastStatusRefresh = os.clock()
                local storedCounts, fruitCap, cacheReady = RefreshFruitEvents()
                local typeCount, atLimit, belowLimit, aboveLimit, totalQuantity = 0, 0, 0, 0, 0
                local inventoryLines = {}
                for fruitName, quantity in pairs(storedCounts) do
                    typeCount += 1
                    totalQuantity += quantity
                    local limitText = fruitCap > 0 and (tostring(quantity) .. "/" .. tostring(fruitCap)) or tostring(quantity)
                    table.insert(inventoryLines, fruitName .. ": " .. limitText)
                    if quantity == fruitCap then atLimit += 1 elseif quantity > fruitCap then aboveLimit += 1 else belowLimit += 1 end
                end
                table.sort(inventoryLines)
                local backpackCounts = GetBackpackFruitCounts()
                for fruitName, quantity in pairs(backpackCounts) do
                    table.insert(inventoryLines, fruitName .. " (Backpack): " .. tostring(quantity))
                end
                if #inventoryLines == 0 then table.insert(inventoryLines, cacheReady and "No physical fruits stored yet." or "Fruit cache is still loading or unavailable.") end
                StatusTaskLabel.Text = "Current task: " .. tostring(State.CurrentTask or "Idle")
                StatusFruitCapLabel.Text = "FruitCap per type: " .. tostring(fruitCap)
                StatusFruitCountLabel.Text = "Stored types: " .. tostring(typeCount) .. " | Total stored: " .. tostring(totalQuantity) .. " | At limit: " .. tostring(atLimit) .. " | Below: " .. tostring(belowLimit) .. " | Above: " .. tostring(aboveLimit)
                StatusFarmLabel.Text = "NPCs farmed: " .. tostring(State.NPCKillCount) .. " | Fruits received: " .. tostring(State.FruitPickupCount) .. " | Fruits stored by hub: " .. tostring(State.FruitStoredCount)
                StatusNowLabel.Text = "Farming now: " .. tostring(State.CurrentTask or "Idle") .. " | Target: " .. tostring(State.CurrentTarget or "None")
                SetStatusParagraph(StatusInventoryBox, #inventoryLines > 0 and table.concat(inventoryLines, "\n") or "No stored fruits.")
                SetStatusParagraph(StatusLogBox, #State.FruitLog > 0 and table.concat(State.FruitLog, "\n") or "No fruit activity yet.")
            end
            FruitESP()
        end)
    end
end)

print("[Desgraca Hub] Loaded with SnowLib " .. tostring(SnowLib.Version))
