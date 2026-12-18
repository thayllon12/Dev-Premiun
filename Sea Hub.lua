local GODLIB_URL = "https://raw.githubusercontent.com/thayllon12/Dev-Premiun/refs/heads/main/GodLib"
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local player = Players.LocalPlayer

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local Core = {
    Version = "0.2.0-part1",
    Cache = {},
    Tasks = {},
    Jobs = {},
    Queue = {},
    Connections = {},
    InventoryCache = {At = 0, Items = {}},
    Movement = {Tween = nil, Token = 0, Speed = 250},
    Combat = nil,
    Alive = true
}

local function traceback(err)
    return debug and debug.traceback and debug.traceback(tostring(err), 2) or tostring(err)
end

function Core:Log(message)
    warn("[SeaHub/Core] " .. tostring(message))
end

function Core:Notify(title, message)
    if type(self.NotifyCallback) == "function" then
        pcall(self.NotifyCallback, tostring(title), tostring(message))
    end
end

function Core:Cached(key, duration, callback)
    local entry = self.Cache[key]
    if entry and os.clock() - entry.At < duration then
        return entry.Value
    end
    local ok, value = pcall(callback)
    if not ok then
        self:Log("Cache " .. tostring(key) .. ": " .. tostring(value))
        return entry and entry.Value or nil
    end
    self.Cache[key] = {At = os.clock(), Value = value}
    return value
end

function Core:Every(interval, callback, condition)
    assert(type(interval) == "number" and interval > 0, "interval inválido")
    assert(type(callback) == "function", "callback inválido")
    local taskData = {Every = interval, Run = callback, When = condition, At = os.clock(), Busy = false, Enabled = true}
    table.insert(self.Tasks, taskData)
    return taskData
end

function Core:StopTask(taskData)
    if taskData then taskData.Enabled = false end
end

function Core:Defer(callback)
    if type(callback) == "function" then
        table.insert(self.Queue, callback)
    end
end

function Core:_heartbeat()
    local callback = table.remove(self.Queue, 1)
    if callback then
        local ok, err = xpcall(callback, traceback)
        if not ok then self:Log(err) end
    end
    local now = os.clock()
    for _, entry in ipairs(self.Tasks) do
        if entry.Enabled and not entry.Busy and now >= entry.At then
            local allowed = true
            if entry.When then
                local ok, result = pcall(entry.When)
                allowed = ok and result == true
            end
            if allowed then
                entry.At = now + entry.Every
                entry.Busy = true
                task.spawn(function()
                    local ok, err = xpcall(entry.Run, traceback)
                    if not ok then self:Log(err) end
                    entry.Busy = false
                end)
            end
        end
    end
end

function Core:GetCharacter()
    local character = player.Character
    if not character then return nil end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not humanoid or not root or humanoid.Health <= 0 then return nil end
    return character, humanoid, root
end

function Core:GetBody()
    return self:GetCharacter()
end

function Core:GetData(name)
    local data = player:FindFirstChild("Data")
    local value = data and data:FindFirstChild(name)
    return value and value.Value or nil
end

function Core:GetSea()
    return self:Cached("CurrentSea", 8, function()
        local util = ReplicatedStorage:FindFirstChild("Util")
        local realm = util and util:FindFirstChild("Realm")
        if not realm then return nil end
        local ok, module = pcall(require, realm)
        if not ok or type(module) ~= "table" or type(module.getCurrentSeaAsync) ~= "function" then return nil end
        local success, sea = pcall(module.getCurrentSeaAsync)
        return success and sea or nil
    end)
end

function Core:GetTool(name)
    local character = player.Character
    local backpack = player:FindFirstChildOfClass("Backpack")
    return (character and character:FindFirstChild(name)) or (backpack and backpack:FindFirstChild(name))
end

function Core:GetInventory()
    if os.clock() - self.InventoryCache.At < 5 then
        return self.InventoryCache.Items
    end
    local items = {}
    local backpack = player:FindFirstChildOfClass("Backpack")
    if backpack then
        for _, item in ipairs(backpack:GetChildren()) do
            if item:IsA("Tool") then items[item.Name] = {Name = item.Name, Tool = item} end
        end
    end
    if player.Character then
        for _, item in ipairs(player.Character:GetChildren()) do
            if item:IsA("Tool") then items[item.Name] = {Name = item.Name, Tool = item, Equipped = true} end
        end
    end
    self.InventoryCache = {At = os.clock(), Items = items}
    return items
end

function Core:HasItem(name)
    return self:GetTool(name) ~= nil or self:GetInventory()[name] ~= nil
end

function Core:FindRemote(name)
    local modules = ReplicatedStorage:FindFirstChild("Modules")
    local net = modules and modules:FindFirstChild("Net")
    return (net and net:FindFirstChild(name)) or nil
end

function Core:Net(name, ...)
    local remote = self:FindRemote(name)
    if not remote then
        self:Log("Remote não encontrado: " .. tostring(name))
        return false
    end
    local args = table.pack(...)
    local ok, result = pcall(function()
        if remote:IsA("RemoteEvent") then
            remote:FireServer(table.unpack(args, 1, args.n))
            return true
        elseif remote:IsA("RemoteFunction") then
            return remote:InvokeServer(table.unpack(args, 1, args.n))
        end
        error("Classe de Remote não suportada: " .. remote.ClassName)
    end)
    if not ok then self:Log("Net " .. tostring(name) .. ": " .. tostring(result)) end
    return ok, result
end

function Core:Invoke(...)
    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
    local commF = remotes and remotes:FindFirstChild("CommF_")
    if not commF or not commF:IsA("RemoteFunction") then
        self:Log("CommF_ indisponível")
        return nil
    end
    local args = table.pack(...)
    local finished, success, result = false, false, nil
    task.spawn(function()
        success, result = pcall(function()
            return commF:InvokeServer(table.unpack(args, 1, args.n))
        end)
        finished = true
    end)
    local started = os.clock()
    while not finished and os.clock() - started < 10 do task.wait(0.05) end
    if not finished then
        self:Log("Invoke timeout: " .. tostring(args[1]))
        return nil
    end
    if not success then
        self:Log("Invoke failed: " .. tostring(result))
        return nil
    end
    return result
end

function Core:StartJob(name, callback, onDone)
    self:StopJob(name)
    local job = {Name = name, Token = {}, Active = true, Step = "", Done = onDone}
    self.Jobs[name] = job
    task.spawn(function()
        local ok, err = xpcall(function() callback(job) end, traceback)
        job.Active = false
        if self.Jobs[name] == job then self.Jobs[name] = nil end
        if not ok then self:Log(name .. ": " .. tostring(err)) end
        if type(job.Done) == "function" then task.spawn(job.Done, ok, err) end
    end)
    return job
end

function Core:StopJob(name)
    local job = self.Jobs[name]
    if job then
        job.Active = false
        self.Jobs[name] = nil
    end
end

function Core:IsActive(job)
    return self.Alive and job ~= nil and job.Active == true and self.Jobs[job.Name] == job
end

function Core:Wait(job, duration)
    local finishAt = os.clock() + duration
    while os.clock() < finishAt do
        if not self:IsActive(job) then return false end
        task.wait(0.1)
    end
    return self:IsActive(job)
end

function Core:MoveTo(target, job, label, tolerance)
    local destination
    if typeof(target) == "Vector3" then
        destination = target
    elseif typeof(target) == "CFrame" then
        destination = target.Position
    elseif typeof(target) == "Instance" then
        local root = target:IsA("BasePart") and target or target:FindFirstChild("HumanoidRootPart")
        if not root then return false end
        destination = root.Position
    else
        return false
    end

    local _, humanoid, root = self:GetCharacter()
    if not root then return false end
    tolerance = tolerance or 8
    local started = os.clock()
    while (root.Position - destination).Magnitude > tolerance do
        if job and not self:IsActive(job) then return false end
        if os.clock() - started > 600 then
            self:StopMovement()
            return false
        end
        local distance = (root.Position - destination).Magnitude
        local speed = math.max(80, math.min(self.Movement.Speed, distance >= 200 and 250 or 320))
        local duration = math.max(0.08, distance / speed)
        self:StopMovement()
        local token = self.Movement.Token
        local goal = {CFrame = CFrame.new(destination)}
        local tween = TweenService:Create(root, TweenInfo.new(duration, Enum.EasingStyle.Linear), goal)
        self.Movement.Tween = tween
        tween:Play()
        local completed = false
        local connection
        connection = tween.Completed:Connect(function()
            completed = true
            if connection then connection:Disconnect() end
        end)
        while not completed and tween.PlaybackState == Enum.PlaybackState.Playing do
            if job and not self:IsActive(job) then
                tween:Cancel()
                if connection then connection:Disconnect() end
                return false
            end
            task.wait(0.05)
        end
        if token ~= self.Movement.Token then return false end
        if (root.Position - destination).Magnitude > tolerance then task.wait(0.1) end
    end
    self:StopMovement()
    return true
end

function Core:StopMovement()
    self.Movement.Token += 1
    local tween = self.Movement.Tween
    self.Movement.Tween = nil
    if tween then pcall(function() tween:Cancel() end) end
end

function Core:GetCombat()
    if self.Combat and self.Combat.CombatUtil and self.Combat.Global and self.Combat.RegisterAttack then
        return self.Combat
    end
    local modules = ReplicatedStorage:FindFirstChild("Modules")
    local combatModule = modules and modules:FindFirstChild("CombatUtil")
    local globalModule = ReplicatedStorage:FindFirstChild("Global")
    local net = modules and modules:FindFirstChild("Net")
    local register = net and net:FindFirstChild("RegisterAttack")
    if not combatModule or not globalModule or not register then
        self:Log("Dependências de combate indisponíveis (CombatUtil/Global/RegisterAttack)")
        return nil
    end
    local okCombat, combatUtil = pcall(require, combatModule)
    local okGlobal, globalModuleValue = pcall(require, globalModule)
    if not okCombat or not okGlobal then
        self:Log("Falha ao carregar módulos de combate")
        return nil
    end
    self.Combat = {
        CombatUtil = combatUtil,
        Global = globalModuleValue,
        RegisterAttack = register,
        ComboIndex = 0
    }
    return self.Combat
end

function Core:Equip(toolName)
    local tool = self:GetTool(toolName)
    if not tool then return false end
    local character, humanoid = self:GetCharacter()
    if not character or not humanoid then return false end
    if tool.Parent ~= character then
        pcall(function() humanoid:EquipTool(tool) end)
    end
    return tool.Parent == character
end

function Core:UseEquippedTool()
    local character = player.Character
    if not character then return false end
    local tool = character:FindFirstChildOfClass("Tool")
    if not tool then return false end
    local ok = pcall(function() tool:Activate() end)
    return ok
end

Core.Heartbeat = RunService.Heartbeat:Connect(function()
    if Core.Alive then Core:_heartbeat() end
end)
table.insert(Core.Connections, Core.Heartbeat)

local playerGui = player:WaitForChild("PlayerGui")
local env = (getgenv and getgenv()) or _G
if env.SeaHubLoaded then return end
env.SeaHubLoaded = true

local function loadGodLib()
    local ok, source = pcall(function() return game:HttpGet(GODLIB_URL) end)
    if not ok or type(source) ~= "string" then error("Falha ao baixar GodLib: " .. tostring(source)) end
    local chunk, compileError = loadstring(source)
    if not chunk then error("Falha ao compilar GodLib: " .. tostring(compileError)) end
    local success, library = pcall(chunk)
    if not success or type(library) ~= "table" then error("GodLib inválida: " .. tostring(library)) end
    return library
end

local GodLib = loadGodLib()
Core.NotifyCallback = function(title, message)
    if GodLib.NotifyInfo then GodLib:NotifyInfo(title, message) end
end
local Window = GodLib:CreateWindow({
    Title = "SEA",
    SubTitle = "HUB",
    Size = UDim2.fromOffset(540, 390),
    ShowToggle = true,
    AutoBackground = false
})

local SeaTab = Window:AddTab({Title = "Sea Events", Icon = "waves"})
local LeviathanTab = Window:AddTab({Title = "Leviathan", Icon = "fish"})
local KitsuneTab = Window:AddTab({Title = "Kitsune", Icon = "moon"})
local SettingsTab = Window:AddTab({Title = "Settings", Icon = "settings"})

local Config = {
    ESP = true,
    Health = true,
    AutoAttack = false,
    Weapon = "Melee",
    Range = 180,
    LeviathanAlert = true,
    KitsuneAlert = true,
    ScanRate = 0.6
}
local State = {
    Running = true,
    Targets = {},
    Target = nil,
    ESP = {},
    Connections = {},
    LastScan = 0,
    LastAttack = 0,
    Alerts = {}
}

local SeaNames = {
    ["Sea Beast"] = "Sea Beast",
    ["Terrorshark"] = "Terrorshark",
    ["Shark"] = "Shark",
    ["Fish Crew Member"] = "Shark",
    ["Piranha"] = "Piranha",
    ["Ship"] = "Ship",
    ["Ghost Ship"] = "Ghost Ship"
}

local function rootOf(model)
    if not model then return nil end
    return model:FindFirstChild("HumanoidRootPart")
        or model:FindFirstChild("Engine")
        or model.PrimaryPart
        or model:FindFirstChildWhichIsA("BasePart", true)
end

local function healthOf(model)
    local value = model and model:FindFirstChild("Health")
    if value and (value:IsA("NumberValue") or value:IsA("IntValue")) then
        return value.Value
    end
    local humanoid = model and model:FindFirstChildOfClass("Humanoid")
    if humanoid then return humanoid.Health end
    local board = model and model:FindFirstChild("HealthBBG")
    local label = board and board:FindFirstChildWhichIsA("TextLabel", true)
    if label then
        local hp = label.Text:match("^([%d,]+)/")
        if hp then return tonumber(hp:gsub(",", "")) end
    end
    return nil
end

local function kindOf(model)
    if not model or not model:IsA("Model") then return nil end
    if SeaNames[model.Name] then return SeaNames[model.Name] end
    if model.Name:find("Terrorshark") then return "Terrorshark" end
    if model.Name:find("Leviathan") then return "Leviathan" end
    if model.Name:find("Ghost Ship") then return "Ghost Ship" end
    return nil
end

local function scanTargets()
    local result, seen = {}, {}
    local characterRoot = rootOf(player.Character)
    local origin = characterRoot and characterRoot.Position
    for _, folderName in ipairs({"Enemies", "SeaBeasts"}) do
        local folder = Workspace:FindFirstChild(folderName)
        if folder then
            for _, model in ipairs(folder:GetChildren()) do
                local kind = kindOf(model)
                local root = rootOf(model)
                local hp = healthOf(model)
                if kind and root and not seen[model] and (hp == nil or hp > 0) then
                    seen[model] = true
                    table.insert(result, {
                        Model = model,
                        Root = root,
                        Kind = kind,
                        Health = hp,
                        Distance = origin and (root.Position - origin).Magnitude or 0
                    })
                end
            end
        end
    end
    table.sort(result, function(a, b) return a.Distance < b.Distance end)
    return result
end

local function removeESP(model)
    local gui = State.ESP[model]
    if gui then
        pcall(function() gui:Destroy() end)
        State.ESP[model] = nil
    end
end

local function drawESP(target)
    if not Config.ESP or not target.Model.Parent then
        removeESP(target.Model)
        return
    end
    local gui = State.ESP[target.Model]
    if not gui then
        gui = Instance.new("BillboardGui")
        gui.Name = "SeaHubESP"
        gui.AlwaysOnTop = true
        gui.Size = UDim2.fromOffset(190, 38)
        gui.StudsOffset = Vector3.new(0, 5, 0)
        local label = Instance.new("TextLabel")
        label.Name = "Info"
        label.Size = UDim2.fromScale(1, 1)
        label.BackgroundColor3 = Color3.fromRGB(8, 13, 20)
        label.BackgroundTransparency = 0.2
        label.BorderSizePixel = 0
        label.Font = Enum.Font.GothamBold
        label.TextSize = 12
        label.TextColor3 = Color3.fromRGB(105, 220, 255)
        label.TextStrokeTransparency = 0.65
        label.Parent = gui
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 6)
        corner.Parent = label
        gui.Parent = playerGui
        State.ESP[target.Model] = gui
    end
    gui.Adornee = target.Root
    local label = gui:FindFirstChild("Info")
    if label then
        local hp = Config.Health and target.Health and (" | " .. math.floor(target.Health) .. " HP") or ""
        label.Text = string.format("%s | %d studs%s", target.Kind, math.floor(target.Distance), hp)
    end
end

local function alertOnce(key, title, message)
    if State.Alerts[key] then return end
    State.Alerts[key] = true
    GodLib:NotifyInfo(title, message, 5)
end

local function scanWorld()
    State.Targets = scanTargets()
    State.Target = State.Targets[1]
    for _, target in ipairs(State.Targets) do drawESP(target) end
    for model in pairs(State.ESP) do
        local exists = false
        for _, target in ipairs(State.Targets) do
            if target.Model == model then exists = true break end
        end
        if not exists then removeESP(model) end
    end

    local map = Workspace:FindFirstChild("Map")
    local frozenHeart = map and map:FindFirstChild("FrozenHeart")
    if Config.LeviathanAlert and frozenHeart then
        alertOnce("FrozenHeart", "Leviathan", "FrozenHeart detectado no mapa.")
    elseif not frozenHeart then
        State.Alerts.FrozenHeart = nil
    end

    local kitsuneIsland = map and map:FindFirstChild("KitsuneIsland")
    if Config.KitsuneAlert and kitsuneIsland then
        alertOnce("KitsuneIsland", "Kitsune", "Kitsune Island detectada.")
    elseif not kitsuneIsland then
        State.Alerts.KitsuneIsland = nil
    end
end

local function findWeapon()
    local character = player.Character
    local backpack = player:FindFirstChildOfClass("Backpack")
    for _, container in ipairs({character, backpack}) do
        if container then
            for _, tool in ipairs(container:GetChildren()) do
                if tool:IsA("Tool") then
                    local weaponType = tool:GetAttribute("WeaponType")
                    if Config.Weapon == "Any"
                        or weaponType == Config.Weapon
                        or (Config.Weapon == "Melee" and not weaponType) then
                        return tool
                    end
                end
            end
        end
    end
    return nil
end

local function attackTarget()
    local target = State.Target
    if not Config.AutoAttack or not target or not target.Model.Parent then return end
    if target.Distance > Config.Range or os.clock() - State.LastAttack < 0.22 then return end
    State.LastAttack = os.clock()
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not humanoid then return end
    local tool = findWeapon()
    if not tool then return end
    if tool.Parent ~= character then
        pcall(function() humanoid:EquipTool(tool) end)
    else
        pcall(function() tool:Activate() end)
    end
end

SeaTab:AddSection("Sea Event Scanner")
local status = SeaTab:AddLabel("Scanner inicializando...")
SeaTab:AddToggle("Sea Event ESP", {
    Title = "Sea Event ESP",
    Description = "Nome, distância e vida dos eventos marítimos.",
    Icon = "scan-eye",
    Default = true,
    Callback = function(value) Config.ESP = value end
})
SeaTab:AddToggle("Sea Event Health", {
    Title = "Mostrar vida",
    Description = "Mostra HP quando o modelo disponibiliza essa informação.",
    Icon = "heart-pulse",
    Default = true,
    Callback = function(value) Config.Health = value end
})
SeaTab:AddToggle("Auto Sea Attack", {
    Title = "Auto Sea Attack",
    Description = "Equipa e ativa a ferramenta escolhida no alvo marítimo mais próximo.",
    Icon = "swords",
    Default = false,
    Callback = function(value) Config.AutoAttack = value end
})
SeaTab:AddDropdown("Sea Weapon", {
    Title = "Tipo de arma",
    Description = "Categoria da ferramenta usada no ataque.",
    Icon = "sword",
    Values = {"Melee", "Sword", "Gun", "Blox Fruit", "Any"},
    Default = "Melee",
    Callback = function(value) Config.Weapon = value end
})
SeaTab:AddSlider("Sea Attack Range", {
    Title = "Alcance do ataque",
    Description = "Distância máxima em studs.",
    Icon = "crosshair",
    Min = 25,
    Max = 500,
    Default = 180,
    Suffix = " studs",
    Callback = function(value) Config.Range = value end
})
SeaTab:AddButton("Refresh Sea Scan", {
    Title = "Atualizar scanner",
    Description = "Executa uma varredura imediata.",
    Icon = "refresh-cw",
    ButtonTitle = "Scan agora",
    Callback = scanWorld
})

LeviathanTab:AddSection("Leviathan Hunt")
LeviathanTab:AddParagraph({
    Title = "Leviathan",
    Content = "Esta versão detecta FrozenHeart e modelos Leviathan. A automação completa de Spy, busca da dimensão, barco e combate ainda precisa da migração dos módulos dependentes do script original."
})
LeviathanTab:AddToggle("Leviathan Alert", {
    Title = "Alerta FrozenHeart",
    Description = "Notifica quando FrozenHeart aparece no mapa.",
    Icon = "bell",
    Default = true,
    Callback = function(value) Config.LeviathanAlert = value end
})
LeviathanTab:AddButton("Find Leviathan", {
    Title = "Procurar Leviathan",
    Description = "Verifica FrozenHeart e alvos detectados.",
    Icon = "search",
    ButtonTitle = "Procurar",
    Callback = function()
        scanWorld()
        local map = Workspace:FindFirstChild("Map")
        GodLib:NotifyInfo("Leviathan", map and map:FindFirstChild("FrozenHeart") and "FrozenHeart encontrado." or "FrozenHeart não encontrado.", 5)
    end
})

KitsuneTab:AddSection("Kitsune Island")
KitsuneTab:AddParagraph({
    Title = "Kitsune",
    Content = "Esta versão detecta KitsuneIsland e Azure Ember no mapa. A coleta, ativação do altar e troca de Azure Ember ainda serão migradas dos módulos originais."
})
KitsuneTab:AddToggle("Kitsune Alert", {
    Title = "Alerta Kitsune Island",
    Description = "Notifica quando KitsuneIsland aparece.",
    Icon = "moon",
    Default = true,
    Callback = function(value) Config.KitsuneAlert = value end
})
KitsuneTab:AddButton("Find Kitsune", {
    Title = "Procurar Kitsune",
    Description = "Verifica ilha e Azure Ember.",
    Icon = "search",
    ButtonTitle = "Procurar",
    Callback = function()
        local map = Workspace:FindFirstChild("Map")
        local island = map and map:FindFirstChild("KitsuneIsland")
        local emberCount = 0
        for _, object in ipairs(Workspace:GetChildren()) do
            if object.Name == "EmberTemplate" and object:FindFirstChild("Part") then
                emberCount += 1
            end
        end
        GodLib:NotifyInfo("Kitsune", string.format("Ilha: %s | Azure Ember: %d", island and "Encontrada" or "Não encontrada", emberCount), 5)
    end
})

SettingsTab:AddSection("Sea Hub")
SettingsTab:AddParagraph({
    Title = "Sea Hub independente",
    Content = "Interface GodLib 2.2.0. Núcleos nesta versão: scanner de eventos marítimos, ESP, alertas e ataque local por ferramenta equipada."
})
SettingsTab:AddButton("Unload Sea Hub", {
    Title = "Descarregar Sea Hub",
    Description = "Desliga os loops, remove ESP e fecha a interface.",
    Icon = "power",
    ButtonTitle = "Descarregar",
    Callback = function()
        State.Running = false
        for _, connection in ipairs(State.Connections) do
            pcall(function() connection:Disconnect() end)
        end
        for model in pairs(State.ESP) do removeESP(model) end
        env.SeaHubLoaded = nil
        GodLib:Unload()
    end
})

table.insert(State.Connections, RunService.Heartbeat:Connect(function()
    if not State.Running then return end
    if os.clock() - State.LastScan >= Config.ScanRate then
        State.LastScan = os.clock()
        local ok, err = pcall(scanWorld)
        if not ok then warn("[Sea Hub] Scan: " .. tostring(err)) end
        if status then
            local target = State.Target
            status.Text = string.format("Eventos: %d | Alvo: %s", #State.Targets, target and (target.Kind .. " / " .. math.floor(target.Distance) .. " studs") or "Nenhum")
        end
    end
    local ok, err = pcall(attackTarget)
    if not ok then warn("[Sea Hub] Attack: " .. tostring(err)) end
end))

GodLib:NotifySuccess("Sea Hub", "Carregado com GodLib " .. tostring(GodLib:GetVersion()), 5)
