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
        ["Cookie Crafter"] = true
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
    local lastSpawnerCall = 0

    while State.Katakuri do
        local now = os.clock()
        if now - lastSpawnerCall >= 1 then
            lastSpawnerCall = now
            local remote = FindCommF()
            if remote then
                pcall(function()
                    remote:InvokeServer("CakePrinceSpawner")
                end)
            end
        end

        local boss = FindKatakuri()
        if boss then
            Attack(boss)
        else
            local minion = FindCakeMinion()
            if minion then
                Attack(minion)
            else
                MoveTo(Vector3.new(-2103, 70, -12165))
            end
        end

        task.wait(0.2)
    end
end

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
Settings:AddButton("StopAll", {
    Title = "Stop All Automation",
    Description = "Stops Katakuri, fruit collection and raid combat.",
    ButtonTitle = "Stop",
    Callback = function()
        State.Katakuri = false
        State.Fruits = false
        State.Raid = false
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
        SnowLib:Unload()
    end
})

print("[Desgraca Hub] Loaded with SnowLib " .. tostring(SnowLib.Version))
