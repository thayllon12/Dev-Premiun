local URL = "https://raw.githubusercontent.com/thayllon12/Dev-Premiun/main/SnowLib"
local Source = game:HttpGet(URL)
local SnowLib = loadstring(Source)()

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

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
    Busy = false,
    BringNPC = false,
    FastAttack = false,
    AutoPirateRaid = false,
    BringTargetName = nil,
    BringTarget = nil,
    BringPosition = nil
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

local FlightSpeed = 300
local FlightArrivalDistance = 5
local ActiveFlightTween
local ActiveFlightNoclipConnection
local FlightCollisionState = {}

local function SetFlightNoclip(enabled)
    local character = Character()
    if enabled and character then
        for _, part in ipairs(character:GetDescendants()) do
            if part:IsA("BasePart") then
                if FlightCollisionState[part] == nil then FlightCollisionState[part] = part.CanCollide end
                part.CanCollide = false
            end
        end
    else
        for part, original in pairs(FlightCollisionState) do
            if part and part.Parent then part.CanCollide = original end
            FlightCollisionState[part] = nil
        end
    end
end

local function StopFlight()
    if ActiveFlightTween then pcall(function() ActiveFlightTween:Cancel() end); ActiveFlightTween = nil end
    if ActiveFlightNoclipConnection then ActiveFlightNoclipConnection:Disconnect(); ActiveFlightNoclipConnection = nil end
    SetFlightNoclip(false)
end

local function MoveTo(position)
    local root = Root()
    local character = Character()
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not root or not humanoid or typeof(position) ~= "Vector3" then return false end
    StopFlight()
    local distance = (position - root.Position).Magnitude
    if distance <= FlightArrivalDistance then return true end

    SetFlightNoclip(true)
    ActiveFlightNoclipConnection = RunService.Heartbeat:Connect(function()
        if root.Parent and humanoid.Health > 0 then
            SetFlightNoclip(true)
            root.AssemblyLinearVelocity = Vector3.zero
        end
    end)
    local duration = math.clamp(distance / math.max(FlightSpeed, 1), 0.05, 90)
    local tween = TweenService:Create(root, TweenInfo.new(duration, Enum.EasingStyle.Linear, Enum.EasingDirection.Out), {
        CFrame = CFrame.new(position)
    })
    ActiveFlightTween = tween
    tween:Play()
    local playbackState = tween.Completed:Wait()
    if ActiveFlightTween == tween then
        ActiveFlightTween = nil
        if ActiveFlightNoclipConnection then ActiveFlightNoclipConnection:Disconnect(); ActiveFlightNoclipConnection = nil end
        SetFlightNoclip(false)
    end
    return playbackState == Enum.PlaybackState.Completed
end

local function EquipWeapon()
    local character = Character()
    local backpack = Player:FindFirstChildOfClass("Backpack")
    if not character or not backpack then return nil end

    local function IsUsableWeapon(item)
        if not item or not item:IsA("Tool") then return false end
        local name = string.lower(item.Name)
        local tip = string.lower(tostring(item.ToolTip or ""))
        if name:find("microchip") or name:find("rod") or tip:find("fishing") or tip:find("rod") then
            return false
        end
        return true
    end

    local tool = character:FindFirstChildOfClass("Tool")
    if IsUsableWeapon(tool) then return tool end

    local hum = character:FindFirstChildOfClass("Humanoid")
    if not hum then return nil end
    if tool then pcall(function() hum:UnequipTools() end) end

    for _, item in ipairs(backpack:GetChildren()) do
        if IsUsableWeapon(item) then
            hum:EquipTool(item)
            return item
        end
    end
    return nil
end

Player.CharacterAdded:Connect(function()
    StopFlight()
end)

local FastAttackHitId
local FastAttackLastTarget
local FastAttackCombo = 0
local FastAttackHooked = false
local FastAttackRemotes

local function GetFastAttackRemotes()
    if FastAttackRemotes then return FastAttackRemotes[1], FastAttackRemotes[2] end
    local replicated = game:GetService("ReplicatedStorage")
    local modules = replicated:FindFirstChild("Modules")
    local net = modules and modules:FindFirstChild("Net")
    local registerAttack = net and net:FindFirstChild("RE/RegisterAttack")
    local registerHit = net and net:FindFirstChild("RE/RegisterHit")
    if registerAttack and registerHit then FastAttackRemotes = {registerAttack, registerHit} end
    return registerAttack, registerHit
end

local function InstallFastAttackCapture()
    if FastAttackHooked then return end
    if type(hookmetamethod) ~= "function" or type(getnamecallmethod) ~= "function"
        or type(checkcaller) ~= "function" or type(newcclosure) ~= "function" then return end
    local _, registerHit = GetFastAttackRemotes()
    if not registerHit then return end
    local old
    old = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
        if self == registerHit and getnamecallmethod() == "FireServer" and not checkcaller() then
            local args = table.pack(...)
            if args[4] ~= nil then FastAttackHitId = args[4]
            elseif args.n == 1 and type(args[1]) == "string" then FastAttackHitId = args[1] end
        end
        return old(self, ...)
    end))
    FastAttackHooked = true
end

local function FastAttackTarget(model, tool)
    local targetRoot = model and (model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso") or model.PrimaryPart)
    if not targetRoot then return false end
    local registerAttack, registerHit = GetFastAttackRemotes()
    if not (registerAttack and registerHit and FastAttackHitId) then return false end
    FastAttackCombo = (FastAttackCombo % 4) + 1
    local ok = pcall(function()
        registerAttack:FireServer(0.4, FastAttackCombo)
        registerHit:FireServer(targetRoot, {}, nil, FastAttackHitId)
    end)
    return ok
end

local function Attack(model)
    if not Alive(model) then return false end
    local targetRoot = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso") or model.PrimaryPart
    local playerRoot = Root()
    if not targetRoot or not playerRoot then return false end

    State.CurrentTarget = model.Name
    State.BringTargetName = model.Name
    State.BringTarget = model

    local trackedHumanoid = Humanoid(model)
    if trackedHumanoid and not State.TrackedEnemies[trackedHumanoid] then
        State.TrackedEnemies[trackedHumanoid] = true
        trackedHumanoid.Died:Connect(function()
            State.NPCKillCount += 1
            if State.BringTarget == model then
                State.BringTarget = nil
                State.BringPosition = nil
            end
        end)
    end

    local attackHeight = math.max(5, tonumber(State.AttackDistance) or 12)
    local attackPosition = targetRoot.Position + Vector3.new(0, attackHeight, 0)
    State.BringPosition = targetRoot.Position

    if (playerRoot.Position - attackPosition).Magnitude > 4 then
        MoveTo(attackPosition)
    end

    playerRoot = Root()
    if playerRoot and targetRoot.Parent and Alive(model) then
        playerRoot.CFrame = CFrame.lookAt(
            attackPosition,
            targetRoot.Position
        )
        playerRoot.AssemblyLinearVelocity = Vector3.zero
        State.BringPosition = playerRoot.Position - Vector3.new(0, attackHeight, 0)
    end

    local tool = EquipWeapon()
    if tool and Alive(model) then
        if State.FastAttack then
            InstallFastAttackCapture()
            if FastAttackLastTarget ~= model then
                FastAttackLastTarget = model
                FastAttackHitId = nil
                pcall(function() tool:Activate() end)
                task.wait(0.18)
            elseif not FastAttackHitId then
                pcall(function() tool:Activate() end)
                task.wait(0.12)
            end
            for _ = 1, 3 do
                if not State.FastAttack or not Alive(model) then break end
                local currentRoot = Root()
                local currentTargetRoot = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso") or model.PrimaryPart
                if not currentRoot or not currentTargetRoot then break end
                if (currentRoot.Position - currentTargetRoot.Position).Magnitude > attackHeight + 12 then
                    break
                end
                if not FastAttackTarget(model, tool) then
                    pcall(function() tool:Activate() end)
                end
                task.wait(0.1)
            end
        else
            pcall(function() tool:Activate() end)
        end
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
    local root = Root()
    local best, bestPart, bestDistance
    for _, obj in ipairs(Workspace:GetChildren()) do
        if obj:IsA("Tool") then
            local originalName = tostring(obj:GetAttribute("OriginalName") or "")
            local validName = IsFruitName(obj.Name) or originalName:find("%-") ~= nil or obj.Name:find("%-") ~= nil
            local part = obj:FindFirstChild("Handle") or obj:FindFirstChildWhichIsA("BasePart")
            if validName and part then
                local distance = root and (part.Position - root.Position).Magnitude or 0
                if not bestDistance or distance < bestDistance then
                    best, bestPart, bestDistance = obj, part, distance
                end
            end
        end
    end
    return best, bestPart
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
State.RandomFruitCooldown = 90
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
    local data = Player:FindFirstChild("Data")
    local levelValue = data and data:FindFirstChild("Level")
    local level = levelValue and tonumber(levelValue.Value) or 2200
    local questName, questLevel, targetName

    if level >= 2375 then
        questName, questLevel, targetName = "ChocQuest2", 2, "Candy Rebel"
    elseif level >= 2350 then
        questName, questLevel, targetName = "ChocQuest2", 1, "Sweet Thief"
    elseif level >= 2325 then
        questName, questLevel, targetName = "ChocQuest1", 2, "Chocolate Bar Battler"
    elseif level >= 2300 then
        questName, questLevel, targetName = "ChocQuest1", 1, "Cocoa Warrior"
    elseif level >= 2275 then
        questName, questLevel, targetName = "CakeQuest2", 2, "Head Baker"
    elseif level >= 2250 then
        questName, questLevel, targetName = "CakeQuest2", 1, "Baking Staff"
    elseif level >= 2225 then
        questName, questLevel, targetName = "CakeQuest1", 2, "Cake Guard"
    else
        questName, questLevel, targetName = "CakeQuest1", 1, "Cookie Crafter"
    end

    local playerGui = Player:FindFirstChild("PlayerGui")
    local main = playerGui and playerGui:FindFirstChild("Main")
    local quest = main and main:FindFirstChild("Quest")
    local title = quest and quest:FindFirstChild("Container")
        and quest.Container:FindFirstChild("QuestTitle")
        and quest.Container.QuestTitle:FindFirstChild("Title")
    local hasCorrectQuest = quest and quest.Visible and title
        and string.find(title.Text, targetName, 1, true)

    if quest and quest.Visible and title and not hasCorrectQuest then
        Invoke("AbandonQuest")
    end
    if not hasCorrectQuest then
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
    "Spirit Fruit","Leopard Fruit","Yeti Fruit","Kitsune Fruit","Dragon Fruit","Tiger Fruit","Creation Fruit",
    "Chop Fruit","Door Fruit","Falcon Fruit","Lightning Fruit","Paw Fruit","Revive Fruit","String Fruit"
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
    local originalName = tool:GetAttribute("OriginalName")
    local storageKey = type(originalName) == "string" and originalName ~= "" and originalName or (base .. "-" .. base)
    local ok, result = Invoke("StoreFruit", storageKey, tool)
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

local function GetRaidSummonDetector()
    local map = Workspace:FindFirstChild("Map")
    if not map then return nil end
    local circle = map:FindFirstChild("CircleIsland")
    local boat = map:FindFirstChild("Boat Castle")
    local summon = (circle and circle:FindFirstChild("RaidSummon2"))
        or (boat and boat:FindFirstChild("RaidSummon2"))
    local button = summon and summon:FindFirstChild("Button")
    local main = button and button:FindFirstChild("Main")
    return main and main:FindFirstChildOfClass("ClickDetector")
end

local function RaidCombat()
    local island, index = ActiveRaidIsland()
    if not island then return end
    local root = Root()
    local enemies = Workspace:FindFirstChild("Enemies")
    if not root or not enemies then return end
    local center = island:GetPivot().Position
    if index == 4 or index == 5 or not State.RaidAura then
        local nearest, nearestDistance
        for _, enemy in ipairs(enemies:GetChildren()) do
            local part = enemy:IsA("Model") and (enemy:FindFirstChild("HumanoidRootPart") or enemy.PrimaryPart)
            if part and Alive(enemy) then
                local distance = (part.Position - center).Magnitude
                if distance <= 700 and (not nearestDistance or distance < nearestDistance) then
                    nearest, nearestDistance = enemy, distance
                end
            end
        end
        if nearest then Attack(nearest) end
    end
    if State.AutoRaidFull or State.AutoPirateRaid then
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

local Katakuri = Window:AddTab({Title = "Katakuri", Icon = "swords"})
Katakuri:AddSection("Movement & Combat")
Katakuri:AddSlider("FlightSpeed", {
    Title = "Flight Speed",
    Min = 50, Max = 300, Default = 300, Rounding = 0,
    Callback = function(v) FlightSpeed = v end
})
Katakuri:AddToggle("BringNPC", {
    Title = "Bring NPC",
    Description = "Pulls nearby enemies toward your character (client-side).",
    Default = false,
    Callback = function(v) State.BringNPC = v end
})
Katakuri:AddToggle("FastAttack", {
    Title = "Fast Attack",
    Description = "Repeats the equipped weapon activation while attacking.",
    Default = false,
    Callback = function(v) State.FastAttack = v end
})
Katakuri:AddSection("Katakuri / Dough King")
Katakuri:AddToggle("AutoKatakuri", {
    Title = "Auto Farm Katakuri",
    Description = "Farms Cake Island NPCs and attacks the boss when available.",
    Default = false,
    Callback = function(value)
        State.Katakuri = value
        if value then task.spawn(AutoFarmKatakuri) end
    end
})
Katakuri:AddToggle("AutoQuestCake", {
    Title = "Auto Quest",
    Default = false,
    Callback = function(v) State.AutoQuest = v end
})
Katakuri:AddToggle("AutoSpawnCakePrince", {
    Title = "Auto Open Katakuri",
    Default = false,
    Callback = function(v) State.AutoSpawnCake = v end
})
Katakuri:AddToggle("AutoKillCakePrince", {
    Title = "Auto Kill Katakuri",
    Default = false,
    Callback = function(v) State.AutoKillCake = v end
})
Katakuri:AddToggle("AutoDoughKingFarm", {
    Title = "Auto Dough King",
    Default = false,
    Callback = function(v) State.DoughFarm = v end
})
Katakuri:AddToggle("AutoKillDoughKing", {
    Title = "Auto Kill Dough King",
    Default = false,
    Callback = function(v) State.AutoKillDough = v end
})
Katakuri:AddToggle("AutoWeapon", {
    Title = "Auto Weapon",
    Description = "Sword is preferred when its mastery is within 250 points of Melee.",
    Default = false,
    Callback = function(v) State.AutoWeapon = v end
})
local weaponOptions = GetTools()
if #weaponOptions == 0 then weaponOptions = {"No tools found"} end
Katakuri:AddDropdown("SelectWeapon", {
    Title = "Select Weapon",
    Description = "Manual selection works only while Auto Weapon is disabled.",
    Values = weaponOptions,
    Default = weaponOptions[1],
    Callback = function(v)
        if not State.AutoWeapon then State.ManualWeapon = v end
    end
})

local Fruits = Window:AddTab({Title = "Fruits", Icon = "cherry"})
Fruits:AddSection("Fruit Automation")
Fruits:AddToggle("AutoRandomFruits", {
    Title = "Auto Random Fruits",
    Default = false,
    Callback = function(v) State.AutoRandomFruit = v end
})
Fruits:AddToggle("AutoStorageFruits", {
    Title = "Auto Storage Fruits",
    Description = "Checks FruitCap before storing.",
    Default = false,
    Callback = function(v) State.AutoStore = v end
})
Fruits:AddToggle("AutoBringFruits", {
    Title = "Auto Bring Fruits",
    Default = false,
    Callback = function(v) State.BringFruit = v; State.Fruits = v end
})
Fruits:AddToggle("AutoPirateRaid", {
    Title = "Auto Pirate Raid",
    Default = false,
    Callback = function(v) State.AutoPirateRaid = v; State.Raid = v or State.AutoRaidFull end
})
Fruits:AddToggle("FruitsESP", {
    Title = "Fruits ESP",
    Default = false,
    Callback = function(v) State.FruitESP = v end
})

Fruits:AddDivider()
Fruits:AddSection("Raids")
Fruits:AddDropdown("SelectChip", {
    Title = "Select Chip",
    Values = {"Flame","Ice","Quake","Light","Dark","Spider","Magma","Buddha","Sand","Phoenix","Dough"},
    Default = "Flame",
    Callback = function(v) State.SelectedChip = v end
})
Fruits:AddButton("BuySelectedChip", {
    Title = "Buy Selected Chip",
    ButtonTitle = "Buy",
    Callback = function() BuyRaidChip() end
})
Fruits:AddToggle("AutoBuySelectedChip", {
    Title = "Auto Buy Selected Chip",
    Default = false,
    Callback = function(v) State.AutoBuyChip = v end
})
Fruits:AddToggle("AutoRaidFull", {
    Title = "Auto Raid",
    Default = false,
    Callback = function(v) State.AutoRaidFull = v; State.Raid = v or State.AutoPirateRaid end
})
Fruits:AddToggle("RaidAura45", {
    Title = "Kill Aura 4-5 Island",
    Default = false,
    Callback = function(v) State.RaidAura = v end
})
Fruits:AddToggle("AutoUnstorageFruits", {
    Title = "Auto Unstorage Fruits",
    Description = "Only known fruits worth 1M or less; excludes fruit skins.",
    Default = false,
    Callback = function(v) State.AutoUnstore = v end
})
Fruits:AddToggle("AutoUseLeftoverFruits", {
    Title = "Auto Use Leftover Fruits",
    Description = "Attempts to use fruits that cannot be stored to start raids.",
    Default = false,
    Callback = function(v) State.AutoLeftover = v end
})

local Configs = Window:AddTab({Title = "Configs", Icon = "settings"})
Configs:AddSection("Farm Settings")
Configs:AddSlider("FarmAttackHeight", {
    Title = "Farm Height",
    Min = 5, Max = 40, Default = 12, Rounding = 0,
    Callback = function(v) State.AttackDistance = v end
})
Configs:AddSlider("ActionDelay", {
    Title = "Action Delay",
    Min = 0.1, Max = 2, Default = 0.35, Rounding = 2,
    Callback = function(v) State.ActionDelay = v end
})
Configs:AddDivider()
Configs:AddSection("Configuration")
Configs:AddButton("SaveHubConfig", {
    Title = "Save Settings",
    Description = "Saves sliders and selections on this executor.",
    ButtonTitle = "Save",
    Callback = function()
        local ok, err = SnowLib:SaveConfig("DesgracaHub_Config.json")
        if ok then
            SnowLib:NotifySuccess("Desgraca Hub", "Settings saved.")
        else
            SnowLib:NotifyError("Desgraca Hub", tostring(err))
        end
    end
})
Configs:AddButton("LoadHubConfig", {
    Title = "Load Settings",
    Description = "Restores saved sliders and selections.",
    ButtonTitle = "Load",
    Callback = function()
        local ok, err = SnowLib:LoadConfig("DesgracaHub_Config.json")
        if ok then
            local function optionValue(name, fallback)
                local option = SnowLib:GetOption(name)
                return option and option.Value or fallback
            end
            FlightSpeed = optionValue("FlightSpeed", 300)
            State.AttackDistance = optionValue("FarmAttackHeight", 12)
            State.ActionDelay = optionValue("ActionDelay", 0.35)
            State.ManualWeapon = optionValue("SelectWeapon", nil)
            State.SelectedChip = optionValue("SelectChip", "Flame")
            SnowLib:NotifySuccess("Desgraca Hub", "Settings loaded. Automations remain off for safety.")
        else
            SnowLib:NotifyError("Desgraca Hub", tostring(err))
        end
    end
})
Configs:AddSection("Hub Controls")
Configs:AddButton("StopAll", {
    Title = "Stop All Automation",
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
        State.FruitESP = false
        State.AutoBuyChip = false
        State.AutoRaidFull = false
        State.AutoPirateRaid = false
        State.RaidAura = false
        State.AutoUnstore = false
        State.AutoLeftover = false
        State.BringNPC = false
        State.FastAttack = false
        State.BringTargetName = nil
        State.BringTarget = nil
        State.BringPosition = nil
        FastAttackLastTarget = nil
        FastAttackHitId = nil
        StopFlight()
        SnowLib:NotifySuccess("Desgraca Hub", "All automations stopped.")
    end
})
Configs:AddButton("UnloadHub", {
    Title = "Unload Hub",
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
        State.FruitESP = false
        State.AutoBuyChip = false
        State.AutoRaidFull = false
        State.AutoPirateRaid = false
        State.RaidAura = false
        State.AutoUnstore = false
        State.AutoLeftover = false
        State.BringNPC = false
        State.FastAttack = false
        State.BringTargetName = nil
        State.BringTarget = nil
        State.BringPosition = nil
        StopFlight()
        SnowLib:Unload()
    end
})


local CONFIG_FILE = "DesgracaHub_Config.json"
local AUTOMATION_OPTIONS = {
    "BringNPC", "FastAttack", "AutoKatakuri", "AutoQuestCake",
    "AutoSpawnCakePrince", "AutoKillCakePrince", "AutoDoughKingFarm",
    "AutoKillDoughKing", "AutoWeapon", "AutoRandomFruits",
    "AutoStorageFruits", "AutoBringFruits", "AutoPirateRaid", "FruitsESP",
    "AutoBuySelectedChip", "AutoRaidFull", "RaidAura45",
    "AutoUnstorageFruits", "AutoUseLeftoverFruits"
}

local loadedConfig, loadError = SnowLib:LoadConfig(CONFIG_FILE)
if loadedConfig then
    for _, optionName in ipairs(AUTOMATION_OPTIONS) do
        SnowLib:SetOption(optionName, false)
    end
    local function loadedValue(name, fallback)
        local option = SnowLib:GetOption(name)
        return option and option.Value or fallback
    end
    FlightSpeed = loadedValue("FlightSpeed", 300)
    State.AttackDistance = loadedValue("FarmAttackHeight", 12)
    State.ActionDelay = loadedValue("ActionDelay", 0.35)
    State.ManualWeapon = loadedValue("SelectWeapon", nil)
    State.SelectedChip = loadedValue("SelectChip", "Flame")
end

for optionName, option in pairs(SnowLib.Options) do
    option:OnChanged(function()
        task.defer(function()
            pcall(function() SnowLib:SaveConfig(CONFIG_FILE) end)
        end)
    end)
end


local BringNPCOriginals = {}
local function RestoreBroughtNPCs()
    for npc, saved in pairs(BringNPCOriginals) do
        if npc and npc.Parent then
            local hum = npc:FindFirstChildOfClass("Humanoid")
            local root = npc:FindFirstChild("HumanoidRootPart") or npc:FindFirstChild("Torso")
            if hum and saved.WalkSpeed then hum.WalkSpeed = saved.WalkSpeed end
            if hum and saved.JumpPower then hum.JumpPower = saved.JumpPower end
            if root and saved.RootCanCollide ~= nil then root.CanCollide = saved.RootCanCollide end
            if root and saved.RootSize then root.Size = saved.RootSize end
            if root and saved.RootTransparency ~= nil then root.Transparency = saved.RootTransparency end
            local head = npc:FindFirstChild("Head")
            if head and saved.HeadCanCollide ~= nil then head.CanCollide = saved.HeadCanCollide end
        end
        BringNPCOriginals[npc] = nil
    end
end

task.spawn(function()
    while task.wait(0.05) do
        if not State.BringNPC then
            if next(BringNPCOriginals) then RestoreBroughtNPCs() end
        else
            pcall(function()
                local playerRoot = Root()
                local enemies = Workspace:FindFirstChild("Enemies")
                local targetModel = State.BringTarget
                local targetName = State.BringTargetName
                if not playerRoot or not enemies or not targetName then return end
                if not targetModel or not targetModel.Parent or not Alive(targetModel) then
                    targetModel = nil
                    local nearest, nearestDistance = nil, math.huge
                    for _, npc in ipairs(enemies:GetChildren()) do
                        local hum = npc:IsA("Model") and npc:FindFirstChildOfClass("Humanoid")
                        local npcRoot = npc:IsA("Model") and (npc:FindFirstChild("HumanoidRootPart") or npc:FindFirstChild("Torso"))
                        if hum and npcRoot and hum.Health > 0 and npc.Name == targetName then
                            local distance = (npcRoot.Position - playerRoot.Position).Magnitude
                            if distance < nearestDistance then
                                nearest, nearestDistance = npc, distance
                            end
                        end
                    end
                    targetModel = nearest
                    State.BringTarget = nearest
                end
                if not targetModel then return end

                local targetRoot = targetModel:FindFirstChild("HumanoidRootPart") or targetModel:FindFirstChild("Torso")
                if not targetRoot then return end

                local attackHeight = math.max(5, tonumber(State.AttackDistance) or 12)
                local bringPosition = playerRoot.Position - Vector3.new(0, attackHeight, 0)
                State.BringPosition = bringPosition

                if type(sethiddenproperty) == "function" then
                    pcall(function() sethiddenproperty(Player, "SimulationRadius", math.huge) end)
                end

                for _, npc in ipairs(enemies:GetChildren()) do
                    if npc:IsA("Model") and npc.Name == targetName and npc ~= targetModel then
                        local hum = npc:FindFirstChildOfClass("Humanoid")
                        local npcRoot = npc:FindFirstChild("HumanoidRootPart") or npc:FindFirstChild("Torso")
                        if hum and npcRoot and hum.Health > 0
                            and (npcRoot.Position - playerRoot.Position).Magnitude <= 500 then
                            if not BringNPCOriginals[npc] then
                                local head = npc:FindFirstChild("Head")
                                BringNPCOriginals[npc] = {
                                    WalkSpeed = hum.WalkSpeed,
                                    JumpPower = hum.JumpPower,
                                    RootCanCollide = npcRoot.CanCollide,
                                    RootSize = npcRoot.Size,
                                    RootTransparency = npcRoot.Transparency,
                                    HeadCanCollide = head and head.CanCollide
                                }
                            end
                            hum.WalkSpeed = 0
                            hum.JumpPower = 0
                            npcRoot.CanCollide = false
                            npcRoot.CFrame = CFrame.new(bringPosition)
                            local head = npc:FindFirstChild("Head")
                            if head then head.CanCollide = false end
                        end
                    end
                end
            end)
        end
    end
end)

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
            if State.AutoRandomFruit and os.clock() - State.LastRandom >= State.RandomFruitCooldown then
                State.LastRandom = os.clock()
                local modules = ReplicatedStorage:FindFirstChild("Modules")
                local net = modules and modules:FindFirstChild("Net")
                local gacha = net and net:FindFirstChild("RF/GachaNetworkRF")
                if gacha then
                    local result = table.pack(pcall(function()
                        return gacha:InvokeServer({Context = "Purchase", BoxName = "ZiolesGacha"})
                    end))
                    if result[1] then
                        for i = 2, result.n do
                            if type(result[i]) == "number" and result[i] > 3 then
                                State.RandomFruitCooldown = math.clamp(math.floor(result[i]), 30, 300)
                                break
                            end
                        end
                        table.insert(State.FruitLog, 1, "Random fruit roll requested")
                    else
                        State.LastRandom = os.clock() - State.RandomFruitCooldown + 10
                        State.CurrentTask = "Gacha request failed"
                    end
                else
                    State.CurrentTask = "Gacha remote unavailable"
                end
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
                        local detector = GetRaidSummonDetector()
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
                        local detector = GetRaidSummonDetector()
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
            if State.AutoRaidFull or State.AutoPirateRaid then State.CurrentTask = "Running raid" end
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
