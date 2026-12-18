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

local SEA_HUB_DEBUG_STAGE = "Inicialização"
local SEA_HUB_DEBUG_CONNECTIONS = {}

local function seaHubDebug(message)
    print("[SeaHub DEBUG][" .. tostring(SEA_HUB_DEBUG_STAGE) .. "] " .. tostring(message))
end

local function seaHubTraceback(err)
    local trace = traceback(err)
    warn("[SeaHub ERROR][" .. tostring(SEA_HUB_DEBUG_STAGE) .. "] " .. tostring(trace))
    return trace
end

do
    local ok, scriptContext = pcall(function()
        return game:GetService("ScriptContext")
    end)
    if ok and scriptContext then
        local connected, connection = pcall(function()
            return scriptContext.Error:Connect(function(message, stackTrace, scriptObject)
                warn("[SeaHub SCRIPT ERROR][" .. tostring(SEA_HUB_DEBUG_STAGE) .. "] " .. tostring(message))
                if stackTrace and stackTrace ~= "" then
                    warn("[SeaHub SCRIPT TRACE]\n" .. tostring(stackTrace))
                end
                if scriptObject then
                    warn("[SeaHub SCRIPT OBJECT] " .. tostring(scriptObject:GetFullName()))
                end
            end)
        end)
        if connected and connection then
            table.insert(SEA_HUB_DEBUG_CONNECTIONS, connection)
        else
            warn("[SeaHub DEBUG] Não foi possível conectar ScriptContext.Error: " .. tostring(connection))
        end
    else
        warn("[SeaHub DEBUG] ScriptContext indisponível neste executor.")
    end

    local logOk, logService = pcall(function()
        return game:GetService("LogService")
    end)
    if logOk and logService then
        local connected, connection = pcall(function()
            return logService.MessageOut:Connect(function(message, messageType)
                if messageType == Enum.MessageType.MessageError then
                    warn("[SeaHub OUTPUT ERROR][" .. tostring(SEA_HUB_DEBUG_STAGE) .. "] " .. tostring(message))
                end
            end)
        end)
        if connected and connection then
            table.insert(SEA_HUB_DEBUG_CONNECTIONS, connection)
        else
            warn("[SeaHub DEBUG] Não foi possível conectar LogService.MessageOut: " .. tostring(connection))
        end
    end
end

seaHubDebug("Diagnóstico de erros ativado.")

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
    local finished, packed = false, nil
    task.spawn(function()
        packed = table.pack(pcall(function()
            return commF:InvokeServer(table.unpack(args, 1, args.n))
        end))
        finished = true
    end)
    local started = os.clock()
    while not finished and os.clock() - started < 10 do task.wait(0.05) end
    if not finished then
        self:Log("Invoke timeout: " .. tostring(args[1]))
        return nil
    end
    if not packed or not packed[1] then
        self:Log("Invoke failed: " .. tostring(packed and packed[2]))
        return nil
    end
    return table.unpack(packed, 2, packed.n)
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


function Core:FlatDistance(a, b)
    return ((a - b) * Vector3.new(1, 0, 1)).Magnitude
end

function Core:GetBoatFolder()
    return Workspace:FindFirstChild("Boats")
end

function Core:FindPlayerBoat()
    local boats = Workspace:FindFirstChild("Boats")
    if not boats then return nil end
    local fallback
    for _, boat in ipairs(boats:GetChildren()) do
        local owner = boat:FindFirstChild("Owner")
        local seat = boat:FindFirstChildWhichIsA("VehicleSeat", true)
        if owner and owner.Value == player and seat then
            if seat.CFrame.UpVector.Y >= 0.5 and seat.Position.Y >= 2 then
                return boat
            end
            fallback = fallback or boat
        end
    end
    return fallback
end

function Core:GetBoatSeat(boat)
    boat = boat or self:FindPlayerBoat()
    return boat and boat:FindFirstChildWhichIsA("VehicleSeat", true) or nil
end

function Core:GetBoatKey(displayName)
    local modules = ReplicatedStorage:FindFirstChild("Modules")
    local boatInfoModule = modules and modules:FindFirstChild("BoatInfo")
    if not boatInfoModule then return nil end
    local ok, boatInfo = pcall(require, boatInfoModule)
    if not ok or type(boatInfo) ~= "table" or type(boatInfo.getForDealer) ~= "function" then return nil end
    local teamName = player.Team and player.Team.Name == "Pirates" and "Pirate" or "Marine"
    local okList, list = pcall(boatInfo.getForDealer, teamName)
    if not okList then return nil end
    for _, key in ipairs(list) do
        local info = boatInfo.List and boatInfo.List[key]
        if info and info.DisplayName == displayName then return key end
    end
    return nil
end

function Core:BuyBoat(boatKey)
    if type(boatKey) ~= "string" or boatKey == "" then return false end
    local response, status = self:Invoke("BuyBoat", boatKey)
    if status ~= nil and status ~= 1 then
        self:Log("Compra de barco recusada: " .. tostring(boatKey) .. " / " .. tostring(status))
    end
    return response, status
end

function Core:SitInBoat(boat, job)
    local character, humanoid, root = self:GetCharacter()
    local seat = self:GetBoatSeat(boat)
    if not character or not humanoid or not root or not boat or not seat then return false end
    if (seat.Position - root.Position).Magnitude > 15 then
        if not self:MoveTo(seat.Position + Vector3.new(0, 3, 0), job, "Boat Seat", 8) then return false end
    end
    if (seat.Position - root.Position).Magnitude > 15 then return false end
    if seat.Occupant and seat.Occupant ~= humanoid then return false end
    humanoid.PlatformStand = false
    for _ = 1, 3 do
        if job and not self:IsActive(job) then return false end
        if humanoid.SeatPart == seat and seat:FindFirstChild("SeatWeld") then return true end
        root.AssemblyLinearVelocity = Vector3.zero
        root.CFrame = seat.CFrame * CFrame.new(0, 2.5, 0)
        pcall(function() seat:Sit(humanoid) end)
        local untilAt = os.clock() + 2
        repeat
            if job and not self:IsActive(job) then return false end
            if humanoid.SeatPart == seat and seat:FindFirstChild("SeatWeld") then return true end
            task.wait(0.1)
        until os.clock() >= untilAt
    end
    return humanoid.SeatPart == seat
end

function Core:BoatObstacle(origin, direction, boat)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local excluded = {player.Character}
    if boat then table.insert(excluded, boat) end
    params.FilterDescendantsInstances = excluded
    params.IgnoreWater = false
    local result = Workspace:Raycast(origin, direction, params)
    if not result then return nil end
    return result.Instance, result.Position, result.Normal, result.Material
end

function Core:ApproachBoatTarget(targetPosition, job, label)
    local _, _, root = self:GetCharacter()
    if not root then return false end
    if self:FlatDistance(targetPosition, root.Position) > 100 then
        if root.Position.Y < 70 then
            return self:MoveTo(Vector3.new(root.Position.X, 80, root.Position.Z), job, "Climb Above Sea", 12)
        end
        return self:MoveTo(Vector3.new(targetPosition.X, 80, targetPosition.Z), job, label or "Boat Target", 18)
    end
    return self:MoveTo(targetPosition, job, label or "Boat Target", 12)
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


Core.SeaEvent = {
    Zones = {
        ["Level 1"] = Vector3.new(-21767.48, 0, 5815.41),
        ["Level 2"] = Vector3.new(-26017.93, 0, 5657.88),
        ["Level 3"] = Vector3.new(-29545.7, 0, 6377.99),
        ["Level 4"] = Vector3.new(-33609.76, 0, 7422.89),
        ["Level 5"] = Vector3.new(-38480.43, 0, 10350.94),
        ["Level 6"] = Vector3.new(-32975.99, 0, 25963.71)
    },
    MobKinds = {
        Terrorshark = "Terrorshark",
        Shark = "Shark",
        ["Fish Crew Member"] = "Shark",
        Piranha = "Piranha"
    },
    Priority = {"Threat", "Piranha", "Sea Beast", "Terrorshark", "Ship", "Shark"},
    Selected = {
        ["Sea Beast"] = true,
        Ship = true,
        Shark = true,
        Terrorshark = true,
        Piranha = true,
        Leviathan = true
    },
    MaxScanDistance = 2000,
    ThreatDistance = 300,
    ShipDistance = 2000,
    Seen = setmetatable({}, {__mode = "k"}),
    CurrentZone = "Level 6",
    CircleWhileWaiting = false,
    CircleRadius = 800
}

function Core:GetSeaEventHealth(model)
    if not model then return nil end
    local health = model:FindFirstChild("Health")
    if health and (health:IsA("NumberValue") or health:IsA("IntValue")) then
        return health.Value
    end
    local board = model:FindFirstChild("HealthBBG")
    local label = board and board:FindFirstChildWhichIsA("TextLabel", true)
    local text = label and label.Text
    local current = text and text:match("^([%d,]+)/")
    return current and tonumber((current:gsub(",", ""))) or nil
end

function Core:GetSeaEventRoot(model)
    if not model then return nil end
    local root = model:FindFirstChild("HumanoidRootPart")
    if root and root:IsA("BasePart") then return root end
    local engine = model:FindFirstChild("Engine")
    if engine and engine:IsA("BasePart") then return engine end
    if model.PrimaryPart then return model.PrimaryPart end
    return nil
end

function Core:SeaEventKind(model, isSeaBeast)
    if not model or not model:IsA("Model") then return nil end
    if isSeaBeast then return "Sea Beast" end
    local lowerName = string.lower(model.Name)
    if string.find(lowerName, "ghost", 1, true) or string.find(lowerName, "haunted", 1, true)
        or string.find(lowerName, "ship", 1, true) then
        return "Ship"
    end
    if string.find(lowerName, "leviathan", 1, true) then return "Leviathan" end
    return self.SeaEvent.MobKinds[model.Name]
end

function Core:SeaThreatNear(position)
    local folders = {"SeaBeasts", "Enemies"}
    for _, folderName in ipairs(folders) do
        local folder = Workspace:FindFirstChild(folderName)
        if folder then
            for _, model in ipairs(folder:GetChildren()) do
                local isBeast = folderName == "SeaBeasts"
                local kind = self:SeaEventKind(model, isBeast)
                if isBeast or kind == "Ship" or kind == "Terrorshark" or kind == "Leviathan" then
                    local pivotOk, pivot = pcall(function() return model:GetPivot() end)
                    if pivotOk and (pivot.Position - position).Magnitude < 3000 then
                        return true, model, kind
                    end
                end
            end
        end
    end
    local map = Workspace:FindFirstChild("Map")
    local frozenHeart = map and map:FindFirstChild("FrozenHeart")
    if frozenHeart then
        local ok, pivot = pcall(function() return frozenHeart:GetPivot() end)
        if ok and (pivot.Position - position).Magnitude < 3000 then
            return true, frozenHeart, "FrozenHeart"
        end
    end
    if self:WasLeviathanRecentlySeen() then return true, nil, "Recent Leviathan" end
    return false
end

function Core:ScanSeaEvents(origin)
    local buckets = {}
    local function consider(model, folderName)
        local isBeast = folderName == "SeaBeasts"
        local kind = self:SeaEventKind(model, isBeast)
        if not kind then return end
        if not self:IsSeaEventSelected(kind) then return end
        local root = self:GetSeaEventRoot(model)
        if not root then return end
        local health = self:GetSeaEventHealth(model)
        if kind == "Ship" and health == nil then return end
        if health ~= nil and health <= 0 then return end
        local distance = (root.Position - origin).Magnitude
        local limit = kind == "Threat" and self.SeaEvent.ThreatDistance or self.SeaEvent.MaxScanDistance
        if distance > limit then return end
        local entry = {
            Model = model,
            Root = root,
            Kind = kind,
            Health = health,
            Distance = distance,
            Folder = folderName
        }
        local current = buckets[kind]
        if not current or distance < current.Distance then
            buckets[kind] = entry
        end
        if self:RecordSeaEvent(model) then
            self:Log(("[SeaEvent] Detected %s at %.0f studs"):format(model.Name, distance))
        end
    end

    local enemies = Workspace:FindFirstChild("Enemies")
    if enemies then
        for _, model in ipairs(enemies:GetChildren()) do
            consider(model, "Enemies")
        end
    end
    local beasts = Workspace:FindFirstChild("SeaBeasts")
    if beasts then
        for _, model in ipairs(beasts:GetChildren()) do
            consider(model, "SeaBeasts")
        end
    end
    self:WatchSeaBeastAnimations()
    self:GetSeaEventDodgeState()

    local threat
    for _, name in ipairs({"Enemies", "SeaBeasts"}) do
        local folder = Workspace:FindFirstChild(name)
        if folder then
            for _, model in ipairs(folder:GetChildren()) do
                local root = self:GetSeaEventRoot(model)
                if root then
                    local kind = self:SeaEventKind(model, name == "SeaBeasts")
                    if kind and (root.Position - origin).Magnitude <= self.SeaEvent.ThreatDistance then
                        if kind == "Leviathan" then self:MarkLeviathanSeen() end
                        threat = {Model = model, Root = root, Kind = "Threat", ThreatKind = kind,
                            Health = self:GetSeaEventHealth(model), Distance = (root.Position - origin).Magnitude,
                            Folder = name}
                        break
                    end
                end
            end
        end
        if threat then break end
    end
    if threat then buckets.Threat = threat end

    local ordered = {}
    for _, kind in ipairs(self.SeaEvent.Priority) do
        if buckets[kind] then table.insert(ordered, buckets[kind]) end
    end
    for kind, entry in pairs(buckets) do
        if kind == "Leviathan" then table.insert(ordered, entry) end
    end
    table.sort(ordered, function(a, b)
        local pa, pb = table.find(self.SeaEvent.Priority, a.Kind) or 99, table.find(self.SeaEvent.Priority, b.Kind) or 99
        if pa == pb then return a.Distance < b.Distance end
        return pa < pb
    end)
    return ordered, buckets
end

function Core:GetSeaZonePosition(zoneName)
    return self.SeaEvent.Zones[zoneName or self.SeaEvent.CurrentZone]
end

function Core:IsGhostShip(model)
    if not model then return false end
    local name = string.lower(model.Name)
    return string.find(name, "ghost", 1, true) ~= nil
        or string.find(name, "haunted", 1, true) ~= nil
end

function Core:GetSeaEventSpot(model)
    if not model or not model.Parent then return nil end
    local kind = self:SeaEventKind(model, model.Parent.Name == "SeaBeasts")
    if not kind then return nil end

    if kind == "Ship" then
        local engine = model:FindFirstChild("Engine")
        local health = self:GetSeaEventHealth(model)
        if engine and engine:IsA("BasePart") and (health == nil or health > 0) then
            return engine.Position
        end
    end

    local root = self:GetSeaEventRoot(model)
    if root then
        local health = self:GetSeaEventHealth(model)
        if health == nil or health > 0 then
            return root.Position
        end
    end
    return nil
end

function Core:FindFarSeaEvent(origin, maxDistance)
    if typeof(origin) ~= "Vector3" then return nil end
    local limit = maxDistance or 6000
    local nearest, nearestDistance
    local function inspect(folderName)
        local folder = Workspace:FindFirstChild(folderName)
        if not folder then return end
        for _, model in ipairs(folder:GetChildren()) do
            local isBeast = folderName == "SeaBeasts"
            local kind = self:SeaEventKind(model, isBeast)
            if kind and self:IsSeaEventSelected(kind) then
                local spot = self:GetSeaEventSpot(model)
                if spot then
                    local distance = (spot - origin).Magnitude
                    if distance <= limit and (not nearestDistance or distance < nearestDistance) then
                        nearest = {Model = model, Root = self:GetSeaEventRoot(model), Kind = kind,
                            Health = self:GetSeaEventHealth(model), Distance = distance,
                            Position = spot, Folder = folderName}
                        nearestDistance = distance
                    end
                end
            end
        end
    end
    inspect("Enemies")
    inspect("SeaBeasts")
    return nearest
end

function Core:GetAvailableBoatNames()
    local modules = ReplicatedStorage:FindFirstChild("Modules")
    local boatInfoModule = modules and modules:FindFirstChild("BoatInfo")
    if not boatInfoModule then return {} end
    local ok, info = pcall(require, boatInfoModule)
    if not ok or type(info) ~= "table" or type(info.getForDealer) ~= "function" then return {} end
    local team = player.Team and player.Team.Name == "Pirates" and "Pirate" or "Marine"
    local okList, keys = pcall(info.getForDealer, team)
    if not okList or type(keys) ~= "table" then return {} end
    local names, seen = {}, {}
    for _, key in ipairs(keys) do
        local item = info.List and info.List[key]
        local name = item and item.DisplayName
        if type(name) == "string" and not seen[name] then
            seen[name] = true
            table.insert(names, name)
        end
    end
    table.sort(names)
    return names
end

function Core:GetBoatHealth(boat)
    local value = boat and boat:FindFirstChild("Humanoid")
    if value and value:IsA("Humanoid") then return value.Health end
    if value and (value:IsA("NumberValue") or value:IsA("IntValue")) then return value.Value end
    local health = boat and boat:FindFirstChild("Health")
    if health and (health:IsA("NumberValue") or health:IsA("IntValue")) then return health.Value end
    return nil
end


function Core:GetBoatRoot(boat)
    if not boat then return nil end
    local seat = self:GetBoatSeat(boat)
    if seat then return seat end
    if boat.PrimaryPart then return boat.PrimaryPart end
    return boat:FindFirstChild("Engine", true) or boat:FindFirstChildWhichIsA("BasePart", true)
end

function Core:SetBoatControls(boat, throttle, steer)
    local seat = self:GetBoatSeat(boat)
    if not seat then return false end
    throttle = math.clamp(tonumber(throttle) or 0, -1, 1)
    steer = math.clamp(tonumber(steer) or 0, -1, 1)
    local throttleSet, steerSet = false, false
    local okThrottle = pcall(function() seat.Throttle = throttle end)
    throttleSet = okThrottle
    local okSteer = pcall(function() seat.Steer = steer end)
    steerSet = okSteer
    if not throttleSet then pcall(function() seat.ThrottleFloat = throttle end) end
    if not steerSet then pcall(function() seat.SteerFloat = steer end) end
    return throttleSet or steerSet
end

function Core:StopBoat(boat)
    return self:SetBoatControls(boat, 0, 0)
end

function Core:DriveBoatStep(boat, destination, stopDistance, memory)
    local root = self:GetBoatRoot(boat)
    local seat = self:GetBoatSeat(boat)
    if not root or not seat or typeof(destination) ~= "Vector3" then return false, "Boat or seat unavailable" end
    memory = memory or {}
    stopDistance = math.max(20, tonumber(stopDistance) or 250)
    local current = root.Position
    local delta = Vector3.new(destination.X - current.X, 0, destination.Z - current.Z)
    local distance = delta.Magnitude
    if distance <= stopDistance then
        self:StopBoat(boat)
        memory.LastPosition = current
        memory.LastProgressAt = os.clock()
        return true, "Holding position"
    end

    local forward = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
    if forward.Magnitude < 0.05 then forward = Vector3.new(0, 0, -1) end
    forward = forward.Unit
    local direction = delta.Unit
    local cross = forward:Cross(direction).Y
    local dot = math.clamp(forward:Dot(direction), -1, 1)
    local angle = math.atan2(cross, dot)
    local steer = math.clamp(angle / 0.85, -1, 1)
    local throttle = math.abs(angle) > 2.45 and -0.35 or 1

    local hit = self:BoatObstacle(current + Vector3.new(0, 4, 0), forward * 95, boat)
    if hit and distance > 100 then
        local side = (os.clock() % 2 < 1) and 1 or -1
        steer = side
        throttle = 0.35
    end

    local now = os.clock()
    if not memory.LastPosition then
        memory.LastPosition = current
        memory.LastProgressAt = now
    elseif (current - memory.LastPosition).Magnitude >= 5 then
        memory.LastPosition = current
        memory.LastProgressAt = now
    elseif now - (memory.LastProgressAt or now) >= 5 then
        memory.RecoveryUntil = now + 1.4
        memory.LastProgressAt = now
        memory.LastPosition = current
    end
    if now < (memory.RecoveryUntil or 0) then
        throttle = -0.55
        steer = (memory.RecoverySteer or 1)
    elseif memory.RecoveryUntil then
        memory.RecoverySteer = -(memory.RecoverySteer or 1)
        memory.RecoveryUntil = nil
    end

    local controlled = self:SetBoatControls(boat, throttle, steer)
    if not controlled then return false, "VehicleSeat controls are not writable" end
    return true, string.format("Navigating | %d studs", math.floor(distance))
end

function Core:GetSeaDangerLevel()
    local attribute = player:GetAttribute("DangerLevel")
    local raw = tonumber(attribute) or 0
    local util = ReplicatedStorage:FindFirstChild("Util")
    local dangerModule = util and util:FindFirstChild("GetDangerLevel")
    if dangerModule then
        local ok, fn = pcall(require, dangerModule)
        if ok and type(fn) == "function" then
            local success, data = pcall(fn, raw)
            if success and type(data) == "table" and tonumber(data.level) then
                return math.max(0, tonumber(data.level) - 1), raw
            end
        end
    end
    return math.max(0, raw), raw
end


function Core:ActivateSeaEventSkill(key)
    local keyCode = Enum.KeyCode[key]
    if not keyCode then return false, "Invalid skill key" end
    local ok, input = pcall(function()
        return game:GetService("VirtualInputManager")
    end)
    if not ok or not input then return false, "VirtualInputManager unavailable" end
    local pressed, pressError = pcall(function()
        input:SendKeyEvent(true, keyCode, false, game)
    end)
    if not pressed then
        pcall(function() input:SendKeyEvent(false, keyCode, false, game) end)
        return false, "Skill input blocked: " .. tostring(pressError)
    end
    task.wait(0.07)
    local released, releaseError = pcall(function()
        input:SendKeyEvent(false, keyCode, false, game)
    end)
    if not released then
        return false, "Skill key release failed: " .. tostring(releaseError)
    end
    return true
end

function Core:GetSeaEventTargetSnapshot(target)
    if not target or not target.Model or not target.Model.Parent then return nil end
    local position = self:GetSeaEventSpot(target.Model)
    if not position then return nil end
    local _, _, root = self:GetCharacter()
    if not root then return nil end
    local health = self:GetSeaEventHealth(target.Model)
    if health and health <= 0 then return nil end
    return {
        Model = target.Model,
        Kind = target.Kind,
        Position = position,
        Distance = (position - root.Position).Magnitude,
        Health = health,
        Root = self:GetSeaEventRoot(target.Model)
    }
end


Core.SeaEvent.BoatRefusalReasons = {
    [0] = "Not Enough Beli",
    [3] = "Needs Game Pass",
    [4] = "Boat Locked"
}
Core.SeaEvent.TikiBoatDealerPosition = Vector3.new(-16204.08, 9.09, 479.23)
Core.SeaEvent.SeaBeastAttacks = {
    WaterBeam = 1,
    Angry = 0.7,
    BiteAttack = 0.7,
    Submerge = 0.7
}
Core.SeaEvent.EndlessSeaPoint = Vector3.new(-118834.52, 0, 999920.06)
Core.SeaEvent.SkillKeysByWeapon = {
    Melee = {"Z", "X", "C"},
    Sword = {"Z", "X"},
    Gun = {"Z", "X"},
    ["Blox Fruit"] = {"Z", "X", "C", "V", "F"}
}
Core.SeaEvent.SkillWeaponLabels = {
    {Type = "Melee", English = "Melee"},
    {Type = "Sword", English = "Sword"},
    {Type = "Gun", English = "Gun"},
    {Type = "Blox Fruit", English = "Fruit"}
}
Core.SeaEvent.SkillAimRenderName = "NightHubSkillAim"
Core.SeaEvent.SkillState = {
    Picked = {
        Melee = {"Z", "X", "C"},
        Sword = {"Z", "X"},
        Gun = {"Z", "X"},
        ["Blox Fruit"] = {"Z", "X", "C", "V", "F"}
    },
    UsedAt = {},
    HoldSeconds = {},
    CooldownSeconds = {},
    ReadyAt = {}
}
Core.SeaEvent.TerrorsharkDodgeUntil = 0
Core.SeaEvent.SeaBeastDodgeTracks = {}
Core.SeaEvent.DodgePosition = nil
Core.SeaEvent.Watchers = {}
Core.SeaEvent.WatchedAt = 0

function Core:RecordSeaEvent(model)
    if not model then return false end
    for seen in pairs(self.SeaEvent.Seen) do
        if not seen.Parent then self.SeaEvent.Seen[seen] = nil end
    end
    if self.SeaEvent.Seen[model] then return false end
    self.SeaEvent.Seen[model] = true
    return true
end

function Core:IsSeaEventSelected(kind)
    return self.SeaEvent.Selected[kind] == true
end

function Core:IsSeaEventLowHealth()
    local _, humanoid = self:GetCharacter()
    return humanoid ~= nil and humanoid.MaxHealth > 0
        and humanoid.Health < humanoid.MaxHealth * 0.5
end

function Core:GetSeaEventSkillKeys(weaponType)
    local keys = self.SeaEvent.SkillKeysByWeapon[weaponType]
    return keys and table.clone(keys) or {}
end

function Core:GetSeaThreatNear(position)
    return self:SeaThreatNear(position)
end

function Core:GetSeaEventDodgeState()
    local now = os.clock()
    for track, expiresAt in pairs(self.SeaEvent.SeaBeastDodgeTracks) do
        if now >= expiresAt then
            self.SeaEvent.SeaBeastDodgeTracks[track] = nil
        end
    end
    return next(self.SeaEvent.SeaBeastDodgeTracks) ~= nil
        or now < self.SeaEvent.TerrorsharkDodgeUntil
end

function Core:WatchSeaBeastAnimations()
    local now = os.clock()
    if now - self.SeaEvent.WatchedAt < 1 then return end
    self.SeaEvent.WatchedAt = now
    local folder = Workspace:FindFirstChild("SeaBeasts")
    for model, connection in pairs(self.SeaEvent.Watchers) do
        if not model.Parent then
            pcall(function() connection:Disconnect() end)
            self.SeaEvent.Watchers[model] = nil
        end
    end
    if not folder then return end
    for _, model in ipairs(folder:GetChildren()) do
        if not self.SeaEvent.Watchers[model] then
            local animator = model:FindFirstChildWhichIsA("Animator", true)
            if animator then
                self.SeaEvent.Watchers[model] = animator.AnimationPlayed:Connect(function(track)
                    if not self:IsSeaEventLowHealth() then return end
                    local animName = track.Animation and track.Animation.Name or ""
                    local anims = model:FindFirstChild("Anims")
                    if anims and track.Animation then
                        for _, animation in ipairs(anims:GetChildren()) do
                            if animation:IsA("Animation") and animation.AnimationId == track.Animation.AnimationId then
                                animName = animation.Name
                                break
                            end
                        end
                    end
                    local multiplier = self.SeaEvent.SeaBeastAttacks[animName]
                    if not multiplier then return end
                    local _, _, playerRoot = self:GetCharacter()
                    local beastRoot = model:FindFirstChild("HumanoidRootPart")
                    if not playerRoot or not beastRoot then return end
                    local distance = (beastRoot.Position - playerRoot.Position).Magnitude
                    if distance > 1500 then return end
                    local target = self.SeaEvent.SeaBeastDodgeTracks
                    target[track] = os.clock() + (track.Length * multiplier) + 0.3
                    local offset = (playerRoot.Position - beastRoot.Position) * Vector3.new(1, 0, 1)
                    local side = offset.Magnitude > 1
                        and Vector3.new(-offset.Z, 0, offset.X).Unit
                        or Vector3.new(1, 0, 0)
                    self.SeaEvent.DodgePosition = Vector3.new(
                        beastRoot.Position.X,
                        math.max(playerRoot.Position.Y, 60),
                        beastRoot.Position.Z
                    ) + side * 220
                    self:Log(("[SeaEvent] Dodge %s / %s"):format(model.Name, animName))
                end)
            end
        end
    end
end


Core.SeaEvent.LeviathanSeenAt = 0
Core.SeaEvent.TerrorsharkWarningNames = {
    SharkSplash = true,
    ChargeUp = true
}

function Core:FindNearestSeaMob(position, radius, requiredName)
    local enemies = Workspace:FindFirstChild("Enemies")
    if not enemies then return nil end
    local nearest, nearestDistance
    for _, model in ipairs(enemies:GetChildren()) do
        if model:IsA("Model") and (not requiredName or model.Name == requiredName) then
            local root = self:GetSeaEventRoot(model)
            if root then
                local distance = (root.Position - position).Magnitude
                if distance <= radius and (not nearestDistance or distance < nearestDistance) then
                    nearest = model
                    nearestDistance = distance
                end
            end
        end
    end
    return nearest, nearestDistance
end

function Core:HandleTerrorsharkWarning(object)
    if not object or not object:IsA("BasePart") then return false end
    if not self.SeaEvent.TerrorsharkWarningNames[object.Name] then return false end
    local terrorshark = self:FindNearestSeaMob(object.Position, 20, "Terrorshark")
    if not terrorshark or not self:IsSeaEventLowHealth() then return false end
    local duration = object.Name == "ChargeUp" and 2 or 1
    self.SeaEvent.TerrorsharkDodgeUntil = math.max(
        self.SeaEvent.TerrorsharkDodgeUntil,
        os.clock() + duration
    )
    self:Log("[SeaEvent] Terrorshark warning: " .. object.Name)
    return true
end

function Core:StartTerrorsharkWarningMonitor()
    if self.SeaEvent.WarningConnection then
        self.SeaEvent.WarningConnection:Disconnect()
    end
    self.SeaEvent.WarningConnection = Workspace.DescendantAdded:Connect(function(object)
        self:HandleTerrorsharkWarning(object)
    end)
    table.insert(self.Connections, self.SeaEvent.WarningConnection)
    for _, object in ipairs(Workspace:GetDescendants()) do
        if self.SeaEvent.TerrorsharkWarningNames[object.Name] then
            self:HandleTerrorsharkWarning(object)
        end
    end
end

function Core:GetSeaEventDodgePosition()
    if not self:GetSeaEventDodgeState() then
        self.SeaEvent.DodgePosition = nil
        return nil
    end
    return self.SeaEvent.DodgePosition
end

function Core:GetSeaEventBoatRefusal(status)
    return self.SeaEvent.BoatRefusalReasons[tonumber(status)]
end

function Core:MarkLeviathanSeen()
    self.SeaEvent.LeviathanSeenAt = os.clock()
end

function Core:WasLeviathanRecentlySeen()
    return os.clock() - self.SeaEvent.LeviathanSeenAt < 30
end


Core.Heartbeat = RunService.Heartbeat:Connect(function()
    if Core.Alive then Core:_heartbeat() end
end)
table.insert(Core.Connections, Core.Heartbeat)

local playerGui = player:WaitForChild("PlayerGui")
local env = (type(getgenv) == "function" and getgenv()) or _G
if env.SeaHubLoaded == "SeaHub-2026-12-18" then return end

local function loadGodLib()
    SEA_HUB_DEBUG_STAGE = "Carregando GodLib"
    seaHubDebug("Iniciando download da biblioteca.")
    local ok, source = pcall(function() return game:HttpGet(GODLIB_URL) end)
    if not ok or type(source) ~= "string" then error("Falha ao baixar GodLib: " .. tostring(source)) end
    local chunk, compileError = loadstring(source)
    if not chunk then error("Falha ao compilar GodLib: " .. tostring(compileError)) end
    local success, library = pcall(chunk)
    if not success or type(library) ~= "table" then error("GodLib inválida: " .. tostring(library)) end
    seaHubDebug("GodLib executada; tipo=" .. typeof(library))
    return library
end

SEA_HUB_DEBUG_STAGE = "Executando loadGodLib"
local GodLib = loadGodLib()
seaHubDebug("GodLib carregada; versão=" .. tostring(GodLib.GetVersion and GodLib:GetVersion() or "indisponível"))
Core:StartTerrorsharkWarningMonitor()
Core.NotifyCallback = function(title, message)
    if GodLib.NotifyInfo then GodLib:NotifyInfo(title, message) end
end
SEA_HUB_DEBUG_STAGE = "Criando janela"
seaHubDebug("Criando janela principal.")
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
local ExpeditionTab = Window:AddTab({Title = "Expedition", Icon = "compass"})
local OperationsTab = Window:AddTab({Title = "Sea Operations", Icon = "ship"})

SEA_HUB_DEBUG_STAGE = "Criando abas"
local SettingsTab = Window:AddTab({Title = "Settings", Icon = "settings"})
seaHubDebug("Abas criadas.")

local function SEA_HUB_DEBUG_STAGE = "Validando GodLib API"
validateGodLibAPI()
seaHubDebug("API validada; iniciando montagem dos recursos.")
    local requiredLibraryMethods = {"NotifyInfo", "NotifySuccess", "GetVersion", "Unload"}
    for _, methodName in ipairs(requiredLibraryMethods) do
        assert(type(GodLib[methodName]) == "function", "GodLib incompatível: método " .. methodName .. " ausente")
    end

    local tabs = {SeaTab, LeviathanTab, KitsuneTab, ExpeditionTab, OperationsTab, SettingsTab}
    local requiredTabMethods = {"AddSection", "AddParagraph", "AddLabel", "AddButton", "AddToggle", "AddSlider", "AddDropdown"}
    for _, tab in ipairs(tabs) do
        for _, methodName in ipairs(requiredTabMethods) do
            assert(type(tab[methodName]) == "function", "GodLib incompatível: " .. tostring(tab._name) .. "." .. methodName .. " ausente")
        end

        local originalAddSection = tab.AddSection
        tab.AddSection = function(self, title, ...)
            originalAddSection(self, title, ...)
            return self
        end
    end
end

validateGodLibAPI()

local Config = {
    ESP = true,
    Health = true,
    AutoAttack = false,
    Weapon = "Melee",
    Range = 180,
    BoatDisplayName = "PirateBasic",
    AutoEquip = true,
    AttackInterval = 0.28,
    LeviathanAlert = true,
    KitsuneAlert = true,
    ScanRate = 0.6,
    AutoBuyBoat = false,
    AutoSkills = false,
    SkillInterval = 1.35,
    PilotStopDistance = 280
}
local State = {
    Running = true,
    Targets = {},
    Target = nil,
    ESP = {},
    Connections = {},
    LastScan = 0,
    LastAttack = 0,
    Alerts = {},
    PilotEnabled = false,
    PilotStatus = nil,
    PilotTarget = nil,
    SkillCursor = {},
    LastSkill = 0,
    BoatCriticalSince = nil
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
    local _, _, characterRoot = Core:GetCharacter()
    if not characterRoot then return {} end
    local targets = Core:ScanSeaEvents(characterRoot.Position)
    if #targets == 0 then
        local farTarget = Core:FindFarSeaEvent(characterRoot.Position, 6000)
        if farTarget then
            table.insert(targets, farTarget)
        end
    end
    return targets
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

local function getToolCategory(tool)
    if not tool then return nil end
    local category = tool:GetAttribute("WeaponType") or tool:GetAttribute("ToolType")
    if type(category) == "string" then
        local normalized = string.lower(category)
        if normalized:find("fruit", 1, true) then return "Blox Fruit" end
        if normalized:find("gun", 1, true) then return "Gun" end
        if normalized:find("sword", 1, true) then return "Sword" end
        if normalized:find("melee", 1, true) then return "Melee" end
    end
    local tip = string.lower(tool.ToolTip or "")
    if tip:find("gun", 1, true) then return "Gun" end
    if tip:find("sword", 1, true) then return "Sword" end
    if tip:find("fruit", 1, true) then return "Blox Fruit" end
    return "Melee"
end

local function findWeapon()
    local character = player.Character
    local backpack = player:FindFirstChildOfClass("Backpack")
    local containers = {character, backpack}
    local fallback
    for _, container in ipairs(containers) do
        if container then
            for _, tool in ipairs(container:GetChildren()) do
                if tool:IsA("Tool") then
                    local category = getToolCategory(tool)
                    if Config.Weapon == "Any" or category == Config.Weapon then
                        if tool.Parent == character then return tool end
                        fallback = fallback or tool
                    end
                end
            end
        end
    end
    return fallback
end

local function getCurrentTarget()
    local target = State.Target
    if not target then return nil end
    local snapshot = Core:GetSeaEventTargetSnapshot(target)
    if not snapshot then return nil end
    return snapshot
end

local function attackTarget()
    if not Config.AutoAttack then return end
    local target = getCurrentTarget()
    if not target then return end
    if target.Distance > Config.Range or os.clock() - State.LastAttack < Config.AttackInterval then return end
    if Core:GetSeaEventDodgeState() then return end

    local character, humanoid = Core:GetCharacter()
    if not character or not humanoid then return end
    local tool = findWeapon()
    if not tool then
        if not State.MissingWeaponNotice then
            State.MissingWeaponNotice = true
            GodLib:NotifyInfo("Sea Combat", "Nenhuma ferramenta da categoria selecionada está no inventário.", 5)
        end
        return
    end
    State.MissingWeaponNotice = nil

    if tool.Parent ~= character then
        if Config.AutoEquip then
            pcall(function() humanoid:EquipTool(tool) end)
        end
        return
    end

    State.LastAttack = os.clock()
    local ok, err = pcall(function() tool:Activate() end)
    if not ok then warn("[Sea Hub] Tool activation: " .. tostring(err)) end
end


local function useSeaEventSkill(target)
    if not Config.AutoSkills or not target or not target.Model or not target.Model.Parent then return end
    if Core:GetSeaEventDodgeState() then return end
    if os.clock() - State.LastSkill < Config.SkillInterval then return end
    local weapon = findWeapon()
    if not weapon then return end
    local category = getToolCategory(weapon)
    if Config.Weapon ~= "Any" then category = Config.Weapon end
    local keys = Core:GetSeaEventSkillKeys(category)
    if #keys == 0 then return end
    local cursor = (State.SkillCursor[category] or 0) % #keys + 1
    local key = keys[cursor]
    State.SkillCursor[category] = cursor
    local character, humanoid = Core:GetCharacter()
    if not character or not humanoid then return end
    if weapon.Parent ~= character then
        if Config.AutoEquip then pcall(function() humanoid:EquipTool(weapon) end) end
        return
    end
    local ok = Core:ActivateSeaEventSkill(key)
    if ok then
        State.LastSkill = os.clock()
        Core:Log("Sea skill activated: " .. category .. " / " .. key)
    end
end

local function refreshBoatStatus()
    local boat = Core:FindPlayerBoat()
    local seat = boat and Core:GetBoatSeat(boat)
    local health = Core:GetBoatHealth(boat)
    State.Boat = boat
    State.BoatSeat = seat
    State.BoatHealth = health
    return boat, seat, health
end


local function updatePilotStatus(message)
    State.PilotMessage = tostring(message)
    if State.PilotStatus then State.PilotStatus.Text = "Autopilot: " .. State.PilotMessage end
end

local function getPilotTarget(origin)
    local targets = Core:ScanSeaEvents(origin)
    if #targets == 0 then
        local farTarget = Core:FindFarSeaEvent(origin, 6000)
        if farTarget then table.insert(targets, farTarget) end
    end
    return targets[1]
end

local function startSeaEventPilot()
    State.PilotEnabled = true
    Core:StartJob("SeaEventAutopilot", function(job)
        local boatRequestAt = 0
        local lastTargetScan = 0
        local target = nil
        local driveMemory = {}
        while Core:IsActive(job) and State.PilotEnabled do
            local boat = Core:FindPlayerBoat()
            if not boat then
                State.BoatCriticalSince = nil
                Core:StopBoat(State.Boat)
                updatePilotStatus("Waiting for your boat")
                if Config.AutoBuyBoat and os.clock() - boatRequestAt >= 15 then
                    boatRequestAt = os.clock()
                    local key = Core:GetBoatKey(Config.BoatDisplayName)
                    if key then
                        local response, code = Core:BuyBoat(key)
                        local refusal = Core:GetSeaEventBoatRefusal(code)
                        if refusal then updatePilotStatus("Purchase denied: " .. refusal)
                        elseif response ~= nil then updatePilotStatus("Boat purchase requested")
                        else updatePilotStatus("Purchase not confirmed") end
                    else
                        updatePilotStatus("Selected boat is unavailable for your team")
                    end
                end
                if not Core:Wait(job, 2) then break end
            else
                local seat = Core:GetBoatSeat(boat)
                local _, humanoid = Core:GetCharacter()
                if not seat or not humanoid then
                    updatePilotStatus("Waiting for character or boat seat")
                    Core:Wait(job, 1)
                elseif humanoid.SeatPart ~= seat then
                    updatePilotStatus("Boarding your boat")
                    Core:SitInBoat(boat, job)
                    Core:Wait(job, 0.5)
                else
                    local boatHealth = Core:GetBoatHealth(boat)
                    if boatHealth ~= nil and boatHealth <= 0 then
                        Core:StopBoat(boat)
                        State.BoatCriticalSince = State.BoatCriticalSince or os.clock()
                        updatePilotStatus("Boat destroyed; waiting for removal")
                        if os.clock() - State.BoatCriticalSince >= 8 and Config.AutoBuyBoat and os.clock() - boatRequestAt >= 15 then
                            boatRequestAt = os.clock()
                            local key = Core:GetBoatKey(Config.BoatDisplayName)
                            if key then
                                local response, code = Core:BuyBoat(key)
                                local refusal = Core:GetSeaEventBoatRefusal(code)
                                updatePilotStatus(refusal and ("Replacement denied: " .. refusal) or (response and "Replacement requested" or "Replacement not confirmed"))
                            end
                        end
                        Core:Wait(job, 1)
                    else
                    State.BoatCriticalSince = nil
                    local boatRoot = Core:GetBoatRoot(boat)
                    if not boatRoot then
                        updatePilotStatus("Boat root not found")
                        Core:Wait(job, 1)
                    else
                        if os.clock() - lastTargetScan >= 1.1 then
                            lastTargetScan = os.clock()
                            target = getPilotTarget(boatRoot.Position)
                            State.PilotTarget = target
                            State.Target = target
                        end
                        local destination
                        local stopDistance = Config.PilotStopDistance
                        if target and target.Model and target.Model.Parent then
                            destination = Core:GetSeaEventSpot(target.Model)
                            updatePilotStatus("Target: " .. tostring(target.Kind))
                        else
                            target = nil
                            State.PilotTarget = nil
                            State.Target = nil
                            local zone = Core.SeaEvent.Zones[Core.SeaEvent.CurrentZone] or Core.SeaEvent.Zones["Level 6"]
                            if Core.SeaEvent.CircleWhileWaiting then
                                local radius = math.clamp(Core.SeaEvent.CircleRadius, 150, 3000)
                                local phase = os.clock() * 0.22
                                destination = zone + Vector3.new(math.cos(phase) * radius, 0, math.sin(phase) * radius)
                                stopDistance = 90
                                updatePilotStatus("Patrolling " .. Core.SeaEvent.CurrentZone)
                            else
                                destination = zone
                                updatePilotStatus("Searching " .. Core.SeaEvent.CurrentZone)
                            end
                        end
                        if destination then
                            local ok, message
                            if target and (destination - boatRoot.Position).Magnitude <= stopDistance then
                                Core:StopBoat(boat)
                                ok, message = true, "Target in engagement range"
                                State.Target = target
                                useSeaEventSkill(target)
                                attackTarget()
                            else
                                ok, message = Core:DriveBoatStep(boat, destination, stopDistance, driveMemory)
                            end
                            if not ok then updatePilotStatus(message or "Navigation unavailable")
                            elseif target then
                                local targetRoot = Core:GetSeaEventRoot(target.Model)
                                if targetRoot and (targetRoot.Position - boatRoot.Position).Magnitude <= stopDistance then
                                    updatePilotStatus("In range: " .. tostring(target.Kind))
                                end
                            end
                        else
                            Core:StopBoat(boat)
                            updatePilotStatus("Waiting for target position")
                        end
                        if not Core:Wait(job, 0.18) then break end
                    end
                    end
                end
            end
        end
        Core:StopBoat(Core:FindPlayerBoat())
        updatePilotStatus("Stopped")
    end)
end

local function stopSeaEventPilot()
    State.PilotEnabled = false
    Core:StopJob("SeaEventAutopilot")
    Core:StopBoat(Core:FindPlayerBoat())
    updatePilotStatus("Stopped")
end

local function buySelectedBoat()
    local boatKey = Core:GetBoatKey(Config.BoatDisplayName)
    if not boatKey then
        GodLib:NotifyInfo("Boat", "Não foi possível localizar a chave desse barco para sua equipe.", 5)
        return
    end
    local response, code = Core:BuyBoat(boatKey)
    if response == nil and code == nil then
        GodLib:NotifyInfo("Boat", "A compra não retornou confirmação. Verifique Beli e permissões.", 5)
        return
    end
    local refusal = Core:GetSeaEventBoatRefusal(code)
    if refusal then
        GodLib:NotifyInfo("Boat", "Compra recusada: " .. refusal, 5)
    else
        GodLib:NotifyInfo("Boat", "Solicitação de compra enviada: " .. Config.BoatDisplayName, 5)
    end
end

SeaTab:AddSection("Sea Event Configuration")
SeaTab:AddDropdown("Sea Event Zone", {
    Title = "Zona marítima",
    Description = "Zona usada como destino do sistema de eventos.",
    Icon = "map-pin",
    Values = {"Level 1", "Level 2", "Level 3", "Level 4", "Level 5", "Level 6"},
    Default = "Level 6",
    Callback = function(value) Core.SeaEvent.CurrentZone = value end
})
SeaTab:AddSlider("Sea Event Scan Distance", {
    Title = "Distância de detecção",
    Description = "Raio máximo para localizar eventos marítimos.",
    Icon = "radar",
    Min = 500,
    Max = 5000,
    Default = 2000,
    Suffix = " studs",
    Callback = function(value) Core.SeaEvent.MaxScanDistance = value end
})
for _, eventName in ipairs({"Sea Beast", "Ship", "Shark", "Terrorshark", "Piranha", "Leviathan"}) do
    SeaTab:AddToggle("Sea Event " .. eventName, {
        Title = "Detectar " .. eventName,
        Description = "Inclui este tipo na seleção de alvos marítimos.",
        Icon = "waves",
        Default = true,
        Callback = function(value) Core.SeaEvent.Selected[eventName] = value end
    })
end

SeaTab:AddSection("Boat Control")
local boatNames = Core:GetAvailableBoatNames()
if #boatNames == 0 then boatNames = {"Sloop"} end
Config.BoatDisplayName = boatNames[1]
SeaTab:AddDropdown("Sea Event Boat", {
    Title = "Barco para eventos",
    Description = "Seleciona o modelo usado na compra manual.",
    Icon = "ship",
    Values = boatNames,
    Default = Config.BoatDisplayName,
    Callback = function(value) Config.BoatDisplayName = value end
})
SeaTab:AddButton("Buy Sea Event Boat", {
    Title = "Comprar barco selecionado",
    Description = "Envia uma solicitação de compra pelo sistema oficial do jogo.",
    Icon = "shopping-cart",
    ButtonTitle = "Comprar",
    Callback = buySelectedBoat
})
local boatStatus = SeaTab:AddLabel("Barco: verificando...")
State.PilotStatus = SeaTab:AddLabel("Autopilot: stopped")
SeaTab:AddToggle("Sea Event Auto Buy Boat", {
    Title = "Comprar barco automaticamente",
    Description = "Permite que o piloto solicite a compra quando não encontrar um barco próprio.",
    Icon = "shopping-cart",
    Default = false,
    Callback = function(value) Config.AutoBuyBoat = value end
})
SeaTab:AddSlider("Sea Event Boat Stop Distance", {
    Title = "Distância para parar no alvo",
    Description = "Mantém o barco afastado do evento para evitar colisões.",
    Icon = "target",
    Min = 100,
    Max = 600,
    Default = 280,
    Suffix = " studs",
    Callback = function(value) Config.PilotStopDistance = value end
})
SeaTab:AddToggle("Sea Event Circle Wait", {
    Title = "Circular enquanto procura",
    Description = "Faz patrulha circular na zona selecionada quando não há eventos detectados.",
    Icon = "orbit",
    Default = false,
    Callback = function(value) Core.SeaEvent.CircleWhileWaiting = value end
})
SeaTab:AddSlider("Sea Event Circle Radius", {
    Title = "Raio da patrulha",
    Description = "Distância do centro da zona durante a busca circular.",
    Icon = "circle-dot",
    Min = 150,
    Max = 3000,
    Default = 800,
    Suffix = " studs",
    Callback = function(value) Core.SeaEvent.CircleRadius = value end
})
SeaTab:AddToggle("Sea Event Auto Skills", {
    Title = "Auto Sea Skills",
    Description = "Alterna as habilidades da categoria de arma selecionada enquanto um alvo está ao alcance.",
    Icon = "zap",
    Default = false,
    Callback = function(value) Config.AutoSkills = value end
})
SeaTab:AddSlider("Sea Event Skill Interval", {
    Title = "Intervalo das habilidades",
    Description = "Tempo mínimo entre ativações automáticas de habilidades.",
    Icon = "timer",
    Min = 0.6,
    Max = 4,
    Default = 1.35,
    Suffix = " s",
    Callback = function(value) Config.SkillInterval = value end
})
SeaTab:AddToggle("Sea Event Autopilot", {
    Title = "Auto Sea Event",
    Description = "Entra no seu barco e navega até eventos detectados ou patrulha a zona escolhida.",
    Icon = "ship-wheel",
    Default = false,
    Callback = function(value)
        if value then
            startSeaEventPilot()
            GodLib:NotifyInfo("Sea Autopilot", "Navegação iniciada. A compra automática permanece desligada por padrão.", 5)
        else
            stopSeaEventPilot()
        end
    end
})
SeaTab:AddButton("Refresh Boat Status", {
    Title = "Atualizar barco",
    Description = "Verifica barco próprio, assento e vida disponível.",
    Icon = "refresh-cw",
    ButtonTitle = "Atualizar",
    Callback = function()
        local boat, seat, health = refreshBoatStatus()
        boatStatus.Text = boat and string.format("Barco: %s | Assento: %s | HP: %s", boat.Name,
            seat and "OK" or "Não encontrado", health and tostring(math.floor(health)) or "N/D") or "Barco: não encontrado"
    end
})
SeaTab:AddButton("Board Sea Event Boat", {
    Title = "Entrar no meu barco",
    Description = "Aproxima-se e tenta sentar no assento do seu barco atual.",
    Icon = "anchor",
    ButtonTitle = "Entrar",
    Callback = function()
        local boat = Core:FindPlayerBoat()
        if not boat then
            GodLib:NotifyInfo("Boat", "Nenhum barco próprio foi encontrado.", 5)
            return
        end
        Core:StartJob("SeaBoatBoarding", function(job)
            local success = Core:SitInBoat(boat, job)
            if success then
                GodLib:NotifySuccess("Boat", "Você entrou no barco.", 4)
            else
                GodLib:NotifyInfo("Boat", "Não foi possível entrar no barco.", 5)
            end
        end)
    end
})
SeaTab:AddButton("Leave Sea Event Boat", {
    Title = "Sair do barco",
    Description = "Libera o assento atual.",
    Icon = "log-out",
    ButtonTitle = "Sair",
    Callback = function()
        local _, humanoid = Core:GetCharacter()
        if humanoid and humanoid.SeatPart then
            humanoid.Sit = false
            GodLib:NotifyInfo("Boat", "Saindo do assento.", 3)
        end
    end
})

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
SeaTab:AddToggle("Sea Auto Equip", {
    Title = "Equipar automaticamente",
    Description = "Equipa a ferramenta selecionada antes de atacar.",
    Icon = "hand",
    Default = true,
    Callback = function(value) Config.AutoEquip = value end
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
SeaTab:AddSlider("Sea Attack Interval", {
    Title = "Intervalo entre ataques",
    Description = "Controla a frequência de ativação da ferramenta.",
    Icon = "timer",
    Min = 0.15,
    Max = 1.5,
    Default = 0.28,
    Suffix = " s",
    Callback = function(value) Config.AttackInterval = value end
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


local Intel = {
    Enabled = true,
    History = {},
    HistoryOrder = {},
    MaxHistory = 160,
    LastUpdate = 0,
    LastLeviathan = nil,
    LastKitsune = nil,
    LastFrozenHeart = nil,
    LastResourceScan = 0,
    ResourceCache = {},
    SegmentCache = {},
    TargetLocks = {},
    EventCounters = {},
    EventStartedAt = {},
    LastKnownHealth = {},
    HealthSamples = {},
    HealthRate = {},
    Phase = {},
    Warnings = {},
    Diagnostics = {},
    DiagnosticsOrder = {},
    MaxDiagnostics = 100,
    LastNotification = {},
    ResourceNames = {
        "Azure Ember",
        "EmberTemplate",
        "FrozenHeart",
        "Frozen Dimension",
        "Leviathan",
        "Kitsune Island",
        "KitsuneIsland",
        "Mirage Island"
    }
}

Config.IntelEnabled = true
Config.LeviathanTracking = true
Config.LeviathanSegments = true
Config.KitsuneTracking = true
Config.KitsuneResourceESP = true
Config.SeaEventHistory = true
Config.SeaEventSmartLock = true
Config.SeaEventHealthTracking = true
Config.SeaEventDodge = true
Config.SeaEventCombatAssist = true
Config.SeaEventAutoTarget = true
Config.KitsuneAlertCooldown = 20
Config.LeviathanAlertCooldown = 20
Config.IntelRefreshRate = 0.35
Config.ResourceScanRate = 1.2
Config.SegmentScanRate = 0.8
Config.TargetLockDuration = 8
Config.HealthSampleWindow = 6
Config.ResourceMaxDistance = 6000
Config.KitsuneEmberRadius = 2500
Config.LeviathanSegmentRadius = 1800
Config.SeaCombatPreferredDistance = 220
Config.SeaCombatRetargetDelay = 1.5
Config.SeaCombatDodgeDuration = 1.1
Config.SeaCombatDodgeDistance = 180

local function intelNow()
    return os.clock()
end

local function intelSafeName(object)
    if not object then return "Unknown" end
    local ok, value = pcall(function() return object.Name end)
    return ok and tostring(value) or "Unknown"
end

local function intelSafeFullName(object)
    if not object then return "nil" end
    local ok, value = pcall(function() return object:GetFullName() end)
    return ok and tostring(value) or intelSafeName(object)
end

local function intelIsAlive(object)
    if not object then return false end
    local ok, parent = pcall(function() return object.Parent end)
    return ok and parent ~= nil
end

local function intelGetAttribute(object, name)
    if not object then return nil end
    local ok, value = pcall(function() return object:GetAttribute(name) end)
    if ok then return value end
    return nil
end

local function intelGetPosition(object)
    if not object then return nil end
    local ok, position = pcall(function()
        if object:IsA("BasePart") then return object.Position end
        if object:IsA("Model") then
            local root = rootOf(object)
            return root and root.Position or nil
        end
        return nil
    end)
    return ok and position or nil
end

local function intelDistance(a, b)
    if not a or not b then return math.huge end
    local ok, distance = pcall(function() return (a - b).Magnitude end)
    return ok and distance or math.huge
end

local function intelPlayerPosition()
    local _, _, root = Core:GetCharacter()
    return root and root.Position or nil
end

local function intelPushDiagnostic(category, message, data)
    local item = {
        Time = intelNow(),
        Category = tostring(category),
        Message = tostring(message),
        Data = data
    }
    table.insert(Intel.Diagnostics, item)
    table.insert(Intel.DiagnosticsOrder, item)
    while #Intel.DiagnosticsOrder > Intel.MaxDiagnostics do
        local removed = table.remove(Intel.DiagnosticsOrder, 1)
        for index, current in ipairs(Intel.Diagnostics) do
            if current == removed then
                table.remove(Intel.Diagnostics, index)
                break
            end
        end
    end
end

local function intelNotify(key, title, message, cooldown)
    local now = intelNow()
    local previous = Intel.LastNotification[key] or 0
    if now - previous < (cooldown or 10) then return false end
    Intel.LastNotification[key] = now
    pcall(function() GodLib:NotifyInfo(title, message, 5) end)
    return true
end

local function intelCountEvent(kind)
    Intel.EventCounters[kind] = (Intel.EventCounters[kind] or 0) + 1
    return Intel.EventCounters[kind]
end

local function intelRecord(kind, subject, detail)
    if not Config.SeaEventHistory then return end
    local entry = {
        Time = intelNow(),
        Kind = tostring(kind),
        Subject = tostring(subject or "Unknown"),
        Detail = tostring(detail or "")
    }
    table.insert(Intel.History, entry)
    while #Intel.History > Intel.MaxHistory do
        table.remove(Intel.History, 1)
    end
    intelCountEvent(kind)
    intelPushDiagnostic("History", entry.Kind .. ": " .. entry.Subject, entry.Detail)
end

local function intelGetHistory(limit)
    local output = {}
    local first = math.max(1, #Intel.History - (limit or 20) + 1)
    for index = first, #Intel.History do
        table.insert(output, Intel.History[index])
    end
    return output
end

local function intelFindAncestorModel(object)
    local current = object
    for _ = 1, 8 do
        if not current then return nil end
        if current:IsA("Model") then return current end
        current = current.Parent
    end
    return nil
end

local function intelGetModelParts(model)
    local parts = {}
    if not model then return parts end
    local ok, descendants = pcall(function() return model:GetDescendants() end)
    if not ok then return parts end
    for _, descendant in ipairs(descendants) do
        if descendant:IsA("BasePart") then
            table.insert(parts, descendant)
        end
    end
    return parts
end

local function intelGetHealthValue(object)
    if not object then return nil end
    local health = healthOf(object)
    if type(health) == "number" then return health end
    local attributes = {"Health", "HP", "CurrentHealth", "HumanoidHealth"}
    for _, attribute in ipairs(attributes) do
        local value = intelGetAttribute(object, attribute)
        if type(value) == "number" then return value end
    end
    return nil
end

local function intelGetMaxHealth(object)
    if not object then return nil end
    local humanoid = object:FindFirstChildOfClass("Humanoid")
    if humanoid then return humanoid.MaxHealth end
    local names = {"MaxHealth", "MaxHP", "MaximumHealth"}
    for _, name in ipairs(names) do
        local value = intelGetAttribute(object, name)
        if type(value) == "number" then return value end
        local child = object:FindFirstChild(name)
        if child and (child:IsA("NumberValue") or child:IsA("IntValue")) then
            return child.Value
        end
    end
    return nil
end

local function intelHealthPercent(model)
    local current = intelGetHealthValue(model)
    local maximum = intelGetMaxHealth(model)
    if not current or not maximum or maximum <= 0 then return nil end
    return math.clamp(current / maximum, 0, 1) * 100
end

local function intelUpdateHealth(model)
    if not model then return nil end
    local current = intelGetHealthValue(model)
    if not current then return nil end
    local previous = Intel.LastKnownHealth[model]
    local now = intelNow()
    local samples = Intel.HealthSamples[model] or {}
    table.insert(samples, {Time = now, Health = current})
    while #samples > 24 or (#samples > 1 and now - samples[1].Time > Config.HealthSampleWindow) do
        table.remove(samples, 1)
    end
    Intel.HealthSamples[model] = samples
    if previous and now > previous.Time then
        local delta = current - previous.Health
        Intel.HealthRate[model] = delta / (now - previous.Time)
        if delta < 0 then
            intelPushDiagnostic("Damage", intelSafeName(model), string.format("%.1f HP lost", -delta))
        elseif delta > 0 then
            intelPushDiagnostic("Healing", intelSafeName(model), string.format("%.1f HP restored", delta))
        end
    end
    Intel.LastKnownHealth[model] = {Time = now, Health = current}
    return current
end

local function intelGetHealthTrend(model)
    local samples = Intel.HealthSamples[model]
    if not samples or #samples < 2 then return 0 end
    local first = samples[1]
    local last = samples[#samples]
    local elapsed = last.Time - first.Time
    if elapsed <= 0 then return 0 end
    return (last.Health - first.Health) / elapsed
end

local function intelGetHealthETA(model)
    local current = intelGetHealthValue(model)
    local rate = intelGetHealthTrend(model)
    if not current or rate >= -0.01 then return nil end
    return current / -rate
end

local function intelSetPhase(model, phase, detail)
    if not model then return end
    local previous = Intel.Phase[model]
    if previous and previous.Name == phase then
        previous.Detail = detail or previous.Detail
        previous.Updated = intelNow()
        return
    end
    Intel.Phase[model] = {
        Name = tostring(phase),
        Detail = tostring(detail or ""),
        Updated = intelNow(),
        Previous = previous and previous.Name or nil
    }
    intelRecord("Phase", intelSafeName(model), tostring(phase) .. " " .. tostring(detail or ""))
end

local function intelGetPhase(model)
    local phase = model and Intel.Phase[model]
    return phase and phase.Name or "Unknown"
end

local function intelGetPhaseAge(model)
    local phase = model and Intel.Phase[model]
    return phase and intelNow() - phase.Updated or math.huge
end

local function intelFindNamed(root, names, recursive)
    if not root then return nil end
    for _, name in ipairs(names) do
        local found = root:FindFirstChild(name, recursive == true)
        if found then return found end
    end
    return nil
end

local function intelFindNamedContains(root, fragments)
    if not root then return nil end
    local ok, descendants = pcall(function() return root:GetDescendants() end)
    if not ok then return nil end
    for _, object in ipairs(descendants) do
        local lowerName = string.lower(object.Name)
        for _, fragment in ipairs(fragments) do
            if lowerName:find(string.lower(fragment), 1, true) then
                return object
            end
        end
    end
    return nil
end

local function intelGetWorldFolders()
    local folders = {}
    local candidates = {
        Workspace:FindFirstChild("Enemies"),
        Workspace:FindFirstChild("SeaBeasts"),
        Workspace:FindFirstChild("Boats"),
        Workspace:FindFirstChild("Map"),
        Workspace:FindFirstChild("NPCs"),
        Workspace:FindFirstChild("Characters")
    }
    for _, folder in ipairs(candidates) do
        if folder then table.insert(folders, folder) end
    end
    return folders
end

local function intelGetMap()
    return Workspace:FindFirstChild("Map")
end

local function intelGetFrozenHeart()
    local map = intelGetMap()
    return map and intelFindNamed(map, {"FrozenHeart", "Frozen Heart"}, true) or nil
end

local function intelGetKitsuneIsland()
    local map = intelGetMap()
    return map and intelFindNamed(map, {"KitsuneIsland", "Kitsune Island"}, true) or nil
end

local function intelIsKitsuneObject(object)
    if not object then return false end
    local name = string.lower(intelSafeName(object))
    return name:find("ember", 1, true) ~= nil
        or name:find("kitsune", 1, true) ~= nil
        or name:find("fox", 1, true) ~= nil
end

local function intelGetAzureEmbers()
    local output = {}
    for _, object in ipairs(Workspace:GetDescendants()) do
        local name = string.lower(object.Name)
        if name == "embertemplate" or name == "azureember" or name == "azure ember" then
            local model = intelFindAncestorModel(object)
            local part = object:IsA("BasePart") and object or (model and rootOf(model))
            if part then
                table.insert(output, {
                    Object = model or object,
                    Part = part,
                    Position = part.Position,
                    Name = object.Name
                })
            end
        end
    end
    return output
end

local function intelGetKitsuneResources()
    local resources = {}
    local island = intelGetKitsuneIsland()
    if island then
        table.insert(resources, {Object = island, Name = "Kitsune Island", Position = intelGetPosition(island), Type = "Island"})
    end
    local embers = intelGetAzureEmbers()
    for _, ember in ipairs(embers) do
        table.insert(resources, {
            Object = ember.Object,
            Name = ember.Name,
            Position = ember.Position,
            Type = "Azure Ember"
        })
    end
    return resources
end

local function intelGetNearestResource(resources, origin)
    local best
    local bestDistance = math.huge
    for _, resource in ipairs(resources) do
        if resource.Position then
            local distance = intelDistance(resource.Position, origin)
            if distance < bestDistance then
                bestDistance = distance
                best = resource
                best.Distance = distance
            end
        end
    end
    return best
end

local function intelScanKitsune()
    if not Config.KitsuneTracking then return end
    local now = intelNow()
    if now - Intel.LastResourceScan < Config.ResourceScanRate then return end
    Intel.LastResourceScan = now
    local island = intelGetKitsuneIsland()
    local heart = intelGetFrozenHeart()
    local resources = intelGetKitsuneResources()
    local playerPosition = intelPlayerPosition()
    local nearest = playerPosition and intelGetNearestResource(resources, playerPosition) or nil
    Intel.ResourceCache = resources
    Intel.LastKitsune = island
    Intel.LastFrozenHeart = heart
    if island and island ~= Intel.LastKitsuneRecorded then
        Intel.LastKitsuneRecorded = island
        intelRecord("Kitsune Island", intelSafeName(island), intelSafeFullName(island))
        intelNotify("KitsuneIslandIntel", "Kitsune", "Kitsune Island apareceu no mapa.", Config.KitsuneAlertCooldown)
    elseif not island then
        Intel.LastKitsuneRecorded = nil
    end
    if heart and heart ~= Intel.LastFrozenRecorded then
        Intel.LastFrozenRecorded = heart
        intelRecord("Frozen Heart", intelSafeName(heart), intelSafeFullName(heart))
        intelNotify("FrozenHeartIntel", "Leviathan", "Frozen Heart detectado.", Config.LeviathanAlertCooldown)
    elseif not heart then
        Intel.LastFrozenRecorded = nil
    end
    if nearest and nearest.Distance <= Config.KitsuneEmberRadius then
        Intel.NearestKitsuneResource = nearest
    else
        Intel.NearestKitsuneResource = nil
    end
end

local function intelIsLeviathanModel(model)
    if not model or not model:IsA("Model") then return false end
    return string.lower(model.Name):find("leviathan", 1, true) ~= nil
end

local function intelFindLeviathan()
    local candidates = {}
    local roots = {
        Workspace:FindFirstChild("Enemies"),
        Workspace:FindFirstChild("SeaBeasts"),
        Workspace:FindFirstChild("Map"),
        Workspace
    }
    local seen = {}
    for _, root in ipairs(roots) do
        if root then
            local objects = root == Workspace and root:GetChildren() or root:GetDescendants()
            for _, object in ipairs(objects) do
                if object:IsA("Model") and not seen[object] and intelIsLeviathanModel(object) then
                    seen[object] = true
                    table.insert(candidates, object)
                end
            end
        end
    end
    local playerPosition = intelPlayerPosition()
    table.sort(candidates, function(a, b)
        local pa = intelGetPosition(a)
        local pb = intelGetPosition(b)
        return intelDistance(pa, playerPosition) < intelDistance(pb, playerPosition)
    end)
    return candidates
end

local function intelIsLikelyLeviathanSegment(part)
    if not part or not part:IsA("BasePart") then return false end
    local name = string.lower(part.Name)
    local fragments = {"segment", "body", "head", "tail", "fin", "spine", "neck", "leviathan"}
    for _, fragment in ipairs(fragments) do
        if name:find(fragment, 1, true) then return true end
    end
    return false
end

local function intelGetLeviathanSegments(model)
    local segments = {}
    if not model then return segments end
    local parts = intelGetModelParts(model)
    local seen = {}
    for _, part in ipairs(parts) do
        if intelIsLikelyLeviathanSegment(part) and not seen[part] then
            seen[part] = true
            local hp = intelGetHealthValue(part)
            table.insert(segments, {
                Part = part,
                Name = part.Name,
                Position = part.Position,
                Health = hp,
                Distance = intelDistance(part.Position, intelPlayerPosition())
            })
        end
    end
    table.sort(segments, function(a, b) return a.Distance < b.Distance end)
    return segments
end

local function intelGetLeviathanSummary(model)
    if not model then return nil end
    local segments = intelGetLeviathanSegments(model)
    local health = intelGetHealthValue(model)
    local maximum = intelGetMaxHealth(model)
    local aliveSegments = 0
    local nearest
    for _, segment in ipairs(segments) do
        if not segment.Health or segment.Health > 0 then aliveSegments += 1 end
        if not nearest or segment.Distance < nearest.Distance then nearest = segment end
    end
    return {
        Model = model,
        Name = model.Name,
        Health = health,
        MaxHealth = maximum,
        Percent = intelHealthPercent(model),
        SegmentCount = #segments,
        AliveSegments = aliveSegments,
        NearestSegment = nearest,
        Segments = segments
    }
end

local function intelUpdateLeviathan()
    if not Config.LeviathanTracking then return end
    local candidates = intelFindLeviathan()
    local model = candidates[1]
    if model ~= Intel.LastLeviathan then
        Intel.LastLeviathan = model
        if model then
            intelRecord("Leviathan", model.Name, intelSafeFullName(model))
            intelNotify("LeviathanFound", "Leviathan", "Modelo Leviathan detectado.", Config.LeviathanAlertCooldown)
        end
    end
    if not model then
        Intel.LeviathanSummary = nil
        return
    end
    intelUpdateHealth(model)
    local summary = intelGetLeviathanSummary(model)
    Intel.LeviathanSummary = summary
    if summary and summary.Health and summary.Health <= 0 then
        intelSetPhase(model, "Defeated", "Health reached zero")
    elseif summary and summary.Percent and summary.Percent <= 25 then
        intelSetPhase(model, "Critical", "Below 25 percent health")
    elseif summary and summary.Percent then
        intelSetPhase(model, "Engaged", string.format("%.1f%% health", summary.Percent))
    else
        intelSetPhase(model, "Detected", "Health unavailable")
    end
    if Config.LeviathanSegments and summary and summary.NearestSegment then
        Intel.SegmentCache[model] = summary.Segments
    end
end

local function intelRefreshTargetLock()
    if not Config.SeaEventSmartLock then return end
    local current = State.Target
    local now = intelNow()
    if current and current.Model and intelIsAlive(current.Model) then
        local lock = Intel.TargetLocks[current.Model]
        if lock then lock.Expires = now + Config.TargetLockDuration end
    end
    for model, lock in pairs(Intel.TargetLocks) do
        if not intelIsAlive(model) or now > lock.Expires then
            Intel.TargetLocks[model] = nil
        end
    end
end

local function intelLockTarget(target, reason)
    if not target or not target.Model then return false end
    local now = intelNow()
    Intel.TargetLocks[target.Model] = {
        Expires = now + Config.TargetLockDuration,
        Reason = tostring(reason or "manual"),
        LockedAt = now
    }
    Intel.LockedTarget = target.Model
    intelRecord("Target Lock", target.Kind, reason or "manual")
    return true
end

local function intelGetLockedTarget()
    local model = Intel.LockedTarget
    local lock = model and Intel.TargetLocks[model]
    if model and lock and intelIsAlive(model) and intelNow() <= lock.Expires then
        for _, target in ipairs(State.Targets) do
            if target.Model == model then return target end
        end
    end
    Intel.LockedTarget = nil
    return nil
end

local function intelChooseTarget()
    local locked = intelGetLockedTarget()
    if locked then return locked end
    if not Config.SeaEventAutoTarget then return State.Targets[1] end
    local best
    local bestScore = math.huge
    for _, target in ipairs(State.Targets) do
        if target.Model and intelIsAlive(target.Model) then
            local priority = Core.SeaEvent.Priority[target.Kind] or 99
            local distance = target.Distance or math.huge
            local health = target.Health or 0
            local healthPenalty = health > 0 and math.min(health / 100000, 10) or 0
            local score = priority * 1000 + distance + healthPenalty
            if score < bestScore then
                bestScore = score
                best = target
            end
        end
    end
    return best
end

local function intelGetTargetAge(target)
    if not target or not target.Model then return math.huge end
    local started = Intel.EventStartedAt[target.Model]
    return started and intelNow() - started or 0
end

local function intelTrackTargets()
    for _, target in ipairs(State.Targets) do
        local model = target.Model
        if model then
            if not Intel.EventStartedAt[model] then
                Intel.EventStartedAt[model] = intelNow()
                intelRecord("Event Detected", target.Kind, model.Name)
            end
            if Config.SeaEventHealthTracking then
                intelUpdateHealth(model)
            end
            if not intelIsAlive(model) then
                Intel.EventStartedAt[model] = nil
                Intel.LastKnownHealth[model] = nil
                Intel.HealthSamples[model] = nil
                Intel.HealthRate[model] = nil
                Intel.Phase[model] = nil
            end
        end
    end
end

local function intelGetTargetReport(target)
    if not target then return "No target" end
    local model = target.Model
    local health = model and intelGetHealthValue(model)
    local percent = model and intelHealthPercent(model)
    local trend = model and intelGetHealthTrend(model) or 0
    local eta = model and intelGetHealthETA(model)
    local phase = model and intelGetPhase(model) or "Unknown"
    local lines = {
        "Type: " .. tostring(target.Kind),
        "Name: " .. tostring(model and model.Name or "Unknown"),
        "Distance: " .. tostring(math.floor(target.Distance or 0)),
        "Phase: " .. phase,
        "Health: " .. tostring(health or "N/A"),
        "Health %: " .. tostring(percent and math.floor(percent) or "N/A"),
        "Health rate: " .. string.format("%.2f", trend) .. " HP/s",
        "Estimated defeat: " .. tostring(eta and math.floor(eta) .. "s" or "N/A"),
        "Tracked: " .. tostring(math.floor(intelGetTargetAge(target))) .. "s"
    }
    return table.concat(lines, "\n")
end

local function intelGetNearestThreat(position, maxDistance)
    local nearest
    local nearestDistance = maxDistance or math.huge
    for _, target in ipairs(State.Targets) do
        local distance = target.Root and intelDistance(target.Root.Position, position) or math.huge
        if distance < nearestDistance then
            nearestDistance = distance
            nearest = target
        end
    end
    return nearest, nearestDistance
end

local function intelGetBoatPosition()
    local boat = Core:FindPlayerBoat()
    local root = boat and Core:GetBoatRoot(boat)
    return root and root.Position or nil
end

local function intelGetBoatThreat()
    local position = intelGetBoatPosition()
    if not position then return nil end
    return intelGetNearestThreat(position, Config.ResourceMaxDistance)
end

local function intelGetSafeOrbitPoint(center, radius, index, height)
    local angle = (index or 0) * 0.78539816339
    local distance = radius or 200
    return center + Vector3.new(math.cos(angle) * distance, height or 0, math.sin(angle) * distance)
end

local function intelGetCombatPosition(target, preferredDistance)
    if not target or not target.Root then return nil end
    local playerPosition = intelPlayerPosition()
    if not playerPosition then return nil end
    local direction = playerPosition - target.Root.Position
    if direction.Magnitude < 0.01 then direction = Vector3.new(1, 0, 0) end
    direction = direction.Unit
    return target.Root.Position + direction * (preferredDistance or Config.SeaCombatPreferredDistance)
end

local function intelGetDodgeVector()
    local state = Core:GetSeaEventDodgeState()
    if not state then return nil end
    local position = intelPlayerPosition()
    if not position then return nil end
    local target = State.Target
    local targetPosition = target and target.Root and target.Root.Position
    local direction
    if targetPosition then
        direction = position - targetPosition
    else
        direction = Vector3.new(1, 0, 0)
    end
    if direction.Magnitude < 0.01 then direction = Vector3.new(1, 0, 0) end
    return direction.Unit
end

local function intelTryDodge()
    if not Config.SeaEventDodge then return false end
    if not Core:GetSeaEventDodgeState() then return false end
    if Core.Jobs["SeaIntelDodge"] then return true end
    local direction = intelGetDodgeVector()
    if not direction then return false end
    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then return false end
    local destination = root.Position + direction * Config.SeaCombatDodgeDistance
    Core:StartJob("SeaIntelDodge", function(job)
        Core:MoveTo(destination, job, "Sea threat dodge", 12)
    end)
    intelPushDiagnostic("Dodge", "Threat avoidance movement", destination)
    return true
end

local function intelGetResourceReport()
    local output = {}
    local origin = intelPlayerPosition()
    for _, resource in ipairs(Intel.ResourceCache) do
        local distance = origin and resource.Position and intelDistance(origin, resource.Position) or math.huge
        table.insert(output, string.format("%s | %s | %s studs",
            resource.Type or "Resource",
            resource.Name or "Unknown",
            distance < math.huge and tostring(math.floor(distance)) or "N/A"))
    end
    if #output == 0 then return "No Kitsune resources detected" end
    return table.concat(output, "\n")
end

local function intelGetLeviathanReport()
    local summary = Intel.LeviathanSummary
    if not summary then return "Leviathan not detected" end
    local lines = {
        "Name: " .. tostring(summary.Name),
        "Phase: " .. intelGetPhase(summary.Model),
        "Health: " .. tostring(summary.Health or "N/A"),
        "Maximum: " .. tostring(summary.MaxHealth or "N/A"),
        "Health: " .. tostring(summary.Percent and math.floor(summary.Percent) .. "%" or "N/A"),
        "Segments found: " .. tostring(summary.SegmentCount),
        "Segments alive/unknown: " .. tostring(summary.AliveSegments)
    }
    if summary.NearestSegment then
        table.insert(lines, "Nearest part: " .. summary.NearestSegment.Name)
        table.insert(lines, "Part distance: " .. tostring(math.floor(summary.NearestSegment.Distance)))
    end
    return table.concat(lines, "\n")
end

local function intelGetEventCountersReport()
    local keys = {}
    for kind in pairs(Intel.EventCounters) do table.insert(keys, kind) end
    table.sort(keys)
    local output = {}
    for _, kind in ipairs(keys) do
        table.insert(output, kind .. ": " .. tostring(Intel.EventCounters[kind]))
    end
    return #output > 0 and table.concat(output, "\n") or "No events recorded"
end

local function intelGetDiagnosticsReport()
    local output = {}
    local first = math.max(1, #Intel.DiagnosticsOrder - 14)
    for index = first, #Intel.DiagnosticsOrder do
        local item = Intel.DiagnosticsOrder[index]
        table.insert(output, string.format("[%s] %s: %s",
            item.Category,
            item.Message,
            tostring(item.Data or "")))
    end
    return #output > 0 and table.concat(output, "\n") or "No diagnostics"
end

local function intelCleanCaches()
    for model in pairs(Intel.LastKnownHealth) do
        if not intelIsAlive(model) then
            Intel.LastKnownHealth[model] = nil
            Intel.HealthSamples[model] = nil
            Intel.HealthRate[model] = nil
            Intel.Phase[model] = nil
            Intel.EventStartedAt[model] = nil
            Intel.SegmentCache[model] = nil
            Intel.TargetLocks[model] = nil
        end
    end
    for model in pairs(Intel.TargetLocks) do
        local lock = Intel.TargetLocks[model]
        if not intelIsAlive(model) or not lock or intelNow() > lock.Expires then
            Intel.TargetLocks[model] = nil
            if Intel.LockedTarget == model then Intel.LockedTarget = nil end
        end
    end
end

local function intelRunUpdate()
    if not Intel.Enabled or not Config.IntelEnabled or not State.Running then return end
    local now = intelNow()
    if now - Intel.LastUpdate < Config.IntelRefreshRate then return end
    Intel.LastUpdate = now
    intelScanKitsune()
    intelUpdateLeviathan()
    intelTrackTargets()
    intelRefreshTargetLock()
    intelCleanCaches()
    if Config.SeaEventSmartLock then
        local selected = intelChooseTarget()
        if selected and (not State.Target or State.Target.Model ~= selected.Model) then
            State.Target = selected
        end
    end
    if Config.SeaEventCombatAssist and Core:GetSeaEventDodgeState() then
        intelTryDodge()
    end
end

local function intelForceScan()
    Intel.LastResourceScan = 0
    Intel.LastUpdate = 0
    pcall(intelScanKitsune)
    pcall(intelUpdateLeviathan)
    pcall(intelTrackTargets)
    intelPushDiagnostic("Manual Scan", "Intel scan requested", "")
    GodLib:NotifySuccess("Sea Intel", "Varredura de inteligência concluída.", 4)
end

local function intelSetEnabled(value)
    Intel.Enabled = value
    Config.IntelEnabled = value
    if not value then
        Intel.LockedTarget = nil
        table.clear(Intel.TargetLocks)
    end
end

local function intelSetTargetLock(value)
    Config.SeaEventSmartLock = value
    if not value then
        Intel.LockedTarget = nil
        table.clear(Intel.TargetLocks)
    elseif State.Target then
        intelLockTarget(State.Target, "auto-enable")
    end
end

local function intelSetTracking(value)
    Config.SeaEventHistory = value
    if not value then table.clear(Intel.History) end
end

local function intelSetKitsuneTracking(value)
    Config.KitsuneTracking = value
    if not value then
        Intel.ResourceCache = {}
        Intel.NearestKitsuneResource = nil
    end
end

local function intelSetLeviathanTracking(value)
    Config.LeviathanTracking = value
    if not value then
        Intel.LastLeviathan = nil
        Intel.LeviathanSummary = nil
        table.clear(Intel.SegmentCache)
    end
end

local function intelLockCurrentTarget()
    local target = getCurrentTarget()
    if not target then
        GodLib:NotifyInfo("Target Lock", "Nenhum alvo válido para travar.", 4)
        return
    end
    intelLockTarget(target, "manual")
    GodLib:NotifySuccess("Target Lock", "Alvo travado: " .. tostring(target.Kind), 4)
end

local function intelClearTargetLock()
    Intel.LockedTarget = nil
    table.clear(Intel.TargetLocks)
    GodLib:NotifyInfo("Target Lock", "Trava de alvo removida.", 4)
end

local function intelShowTargetReport()
    local target = getCurrentTarget()
    GodLib:NotifyInfo("Sea Event Report", intelGetTargetReport(target), 8)
end

local function intelShowLeviathanReport()
    GodLib:NotifyInfo("Leviathan Intel", intelGetLeviathanReport(), 8)
end

local function intelShowKitsuneReport()
    GodLib:NotifyInfo("Kitsune Intel", intelGetResourceReport(), 8)
end

local function intelShowHistoryReport()
    GodLib:NotifyInfo("Sea Event History", intelGetEventCountersReport(), 8)
end

local function intelShowDiagnosticsReport()
    GodLib:NotifyInfo("Sea Diagnostics", intelGetDiagnosticsReport(), 8)
end

local function intelGetCurrentSeaStatus()
    local target = getCurrentTarget()
    local boat = Core:FindPlayerBoat()
    local boatHealth = Core:GetBoatHealth(boat)
    local targetName = target and target.Model and target.Model.Name or "None"
    local targetKind = target and target.Kind or "None"
    local targetDistance = target and math.floor(target.Distance or 0) or 0
    local lock = Intel.LockedTarget and intelSafeName(Intel.LockedTarget) or "None"
    return string.format(
        "Target: %s (%s)\nDistance: %d\nLock: %s\nBoat: %s\nBoat HP: %s\nLeviathan: %s\nKitsune: %s",
        targetName,
        targetKind,
        targetDistance,
        lock,
        boat and boat.Name or "None",
        boatHealth and tostring(math.floor(boatHealth)) or "N/A",
        Intel.LastLeviathan and "Detected" or "Not detected",
        intelGetKitsuneIsland() and "Island detected" or "Not detected"
    )
end

local function intelShowStatus()
    GodLib:NotifyInfo("Sea Hub Status", intelGetCurrentSeaStatus(), 8)
end

local function intelGetTargetPriority(target)
    if not target then return math.huge end
    local priority = Core.SeaEvent.Priority[target.Kind] or 99
    local distance = target.Distance or math.huge
    local kindBonus = target.Kind == "Leviathan" and -500 or 0
    local threatBonus = target.Kind == "Terrorshark" and -100 or 0
    return priority * 1000 + distance + kindBonus + threatBonus
end

local function intelSortTargets()
    table.sort(State.Targets, function(a, b)
        return intelGetTargetPriority(a) < intelGetTargetPriority(b)
    end)
    return State.Targets
end

local function intelRefreshTargetSnapshot()
    local refreshed = {}
    for _, target in ipairs(State.Targets) do
        local snapshot = Core:GetSeaEventTargetSnapshot(target)
        if snapshot and snapshot.Model and intelIsAlive(snapshot.Model) then
            table.insert(refreshed, snapshot)
        end
    end
    State.Targets = refreshed
    intelSortTargets()
    local locked = intelGetLockedTarget()
    State.Target = locked or intelChooseTarget()
    return State.Targets
end

local function intelFindTargetByKind(kind)
    for _, target in ipairs(State.Targets) do
        if target.Kind == kind then return target end
    end
    return nil
end

local function intelGetTargetByName(fragment)
    local query = string.lower(tostring(fragment or ""))
    if query == "" then return nil end
    for _, target in ipairs(State.Targets) do
        if string.lower(target.Model.Name):find(query, 1, true) then return target end
    end
    return nil
end

local function intelLockLeviathan()
    local target = intelFindTargetByKind("Leviathan")
    if not target and Intel.LastLeviathan then
        local snapshot = Core:GetSeaEventTargetSnapshot({
            Model = Intel.LastLeviathan,
            Kind = "Leviathan",
            Root = rootOf(Intel.LastLeviathan)
        })
        target = snapshot
    end
    if not target then
        GodLib:NotifyInfo("Leviathan", "Nenhum Leviathan ativo foi localizado.", 5)
        return
    end
    intelLockTarget(target, "leviathan-priority")
    State.Target = target
    GodLib:NotifySuccess("Leviathan", "Leviathan selecionado como alvo prioritário.", 5)
end

local function intelLockNearestSeaBeast()
    local target = intelFindTargetByKind("Sea Beast")
    if not target then
        GodLib:NotifyInfo("Sea Beast", "Nenhum Sea Beast foi detectado.", 5)
        return
    end
    intelLockTarget(target, "sea-beast-priority")
    State.Target = target
    GodLib:NotifySuccess("Sea Beast", "Sea Beast selecionado.", 5)
end

local function intelLockNearestTerrorshark()
    local target = intelFindTargetByKind("Terrorshark")
    if not target then
        GodLib:NotifyInfo("Terrorshark", "Nenhum Terrorshark foi detectado.", 5)
        return
    end
    intelLockTarget(target, "terrorshark-priority")
    State.Target = target
    GodLib:NotifySuccess("Terrorshark", "Terrorshark selecionado.", 5)
end

local function intelSetTargetKind(kind)
    local target = intelFindTargetByKind(kind)
    if not target then return false end
    State.Target = target
    intelLockTarget(target, "kind-selection")
    return true
end

local function intelGetSegmentList()
    local summary = Intel.LeviathanSummary
    if not summary then return {} end
    return summary.Segments or {}
end

local function intelGetNearestLeviathanSegment()
    local summary = Intel.LeviathanSummary
    return summary and summary.NearestSegment or nil
end

local function intelGetLeviathanSegmentCount()
    local summary = Intel.LeviathanSummary
    return summary and summary.SegmentCount or 0
end

local function intelGetLeviathanHealth()
    local summary = Intel.LeviathanSummary
    return summary and summary.Health or nil
end

local function intelGetLeviathanHealthPercent()
    local summary = Intel.LeviathanSummary
    return summary and summary.Percent or nil
end

local function intelIsLeviathanCritical()
    local percent = intelGetLeviathanHealthPercent()
    return percent ~= nil and percent <= 25
end

local function intelIsLeviathanDefeated()
    local health = intelGetLeviathanHealth()
    return health ~= nil and health <= 0
end

local function intelGetKitsuneEmberCount()
    local count = 0
    for _, resource in ipairs(Intel.ResourceCache) do
        if resource.Type == "Azure Ember" then count += 1 end
    end
    return count
end

local function intelGetKitsuneIslandPosition()
    local island = intelGetKitsuneIsland()
    return intelGetPosition(island)
end

local function intelGetFrozenHeartPosition()
    local heart = intelGetFrozenHeart()
    return intelGetPosition(heart)
end

local function intelIsNearKitsuneResource()
    local nearest = Intel.NearestKitsuneResource
    return nearest ~= nil and nearest.Distance <= Config.KitsuneEmberRadius
end

local function intelGetNearestKitsuneDistance()
    local nearest = Intel.NearestKitsuneResource
    return nearest and nearest.Distance or math.huge
end

local function intelGetNearestKitsuneName()
    local nearest = Intel.NearestKitsuneResource
    return nearest and nearest.Name or "None"
end

local function intelGetTargetHealthPercent()
    local target = getCurrentTarget()
    if not target or not target.Model then return nil end
    return intelHealthPercent(target.Model)
end

local function intelGetTargetHealthTrend()
    local target = getCurrentTarget()
    if not target or not target.Model then return 0 end
    return intelGetHealthTrend(target.Model)
end

local function intelGetTargetPhase()
    local target = getCurrentTarget()
    return target and target.Model and intelGetPhase(target.Model) or "Unknown"
end

local function intelGetTargetLockRemaining()
    local model = Intel.LockedTarget
    local lock = model and Intel.TargetLocks[model]
    return lock and math.max(0, lock.Expires - intelNow()) or 0
end

local function intelIsTargetLocked()
    return intelGetTargetLockRemaining() > 0
end

local function intelGetTargetCount()
    return #State.Targets
end

local function intelGetTargetCountByKind(kind)
    local count = 0
    for _, target in ipairs(State.Targets) do
        if target.Kind == kind then count += 1 end
    end
    return count
end

local function intelGetThreatLevel()
    local target = getCurrentTarget()
    if not target then return "Clear" end
    if target.Kind == "Terrorshark" or target.Kind == "Leviathan" then return "High" end
    if target.Kind == "Sea Beast" or target.Kind == "Piranha" then return "Medium" end
    return "Low"
end

local function intelGetBoatHealthPercent()
    local boat = Core:FindPlayerBoat()
    local health = Core:GetBoatHealth(boat)
    if not health then return nil end
    local maximum = intelGetMaxHealth(boat)
    if not maximum or maximum <= 0 then return nil end
    return math.clamp(health / maximum, 0, 1) * 100
end

local function intelIsBoatCritical()
    local percent = intelGetBoatHealthPercent()
    return percent ~= nil and percent <= 20
end

local function intelGetBoatStatus()
    local boat = Core:FindPlayerBoat()
    if not boat then return "No boat" end
    local health = Core:GetBoatHealth(boat)
    local percent = intelGetBoatHealthPercent()
    if health and health <= 0 then return "Destroyed" end
    if percent and percent <= 20 then return "Critical" end
    if percent and percent <= 50 then return "Damaged" end
    return "Operational"
end

local function intelShouldPauseCombat()
    if Core:GetSeaEventDodgeState() then return true end
    if intelIsBoatCritical() then return true end
    local _, humanoid = Core:GetCharacter()
    if humanoid and humanoid.Health <= 0 then return true end
    return false
end

local function intelGetCombatRecommendation()
    local target = getCurrentTarget()
    if not target then return "Search for sea events" end
    if intelShouldPauseCombat() then return "Defensive pause" end
    if target.Kind == "Leviathan" then return "Prioritize Leviathan segments when exposed" end
    if target.Kind == "Sea Beast" then return "Maintain distance and monitor attack animations" end
    if target.Kind == "Terrorshark" then return "Watch warning effects and evade charges" end
    if target.Kind == "Ghost Ship" or target.Kind == "Ship" then return "Keep boat aligned with the ship engine" end
    return "Engage selected sea event"
end

local function intelApplyCombatAssist()
    if not Config.SeaEventCombatAssist then return end
    if intelShouldPauseCombat() then
        Core:StopBoat(Core:FindPlayerBoat())
        return
    end
    local target = getCurrentTarget()
    if not target then return end
    if target.Kind == "Leviathan" then
        intelSetPhase(target.Model, intelIsLeviathanCritical() and "Critical" or "Engaged", "Leviathan combat assist")
    elseif target.Kind == "Sea Beast" then
        local dodge = Core:GetSeaEventDodgeState()
        intelSetPhase(target.Model, dodge and "Evading" or "Engaged", "Sea Beast combat assist")
    end
end

local function intelUpdate()
    local ok, err = pcall(intelRunUpdate)
    if not ok then
        intelPushDiagnostic("Error", "Intel update failed", tostring(err))
        warn("[Sea Hub] Intel update: " .. tostring(err))
    end
end

local function intelCreateSection(tab, title)
    return tab:AddSection(title)
end

local function intelBuildLeviathanUI()
    local section = intelCreateSection(LeviathanTab, "Leviathan Intelligence")
    section:AddToggle("Leviathan Intel Tracking", {
        Title = "Leviathan tracking",
        Description = "Monitora presença, fase, saúde e alterações do alvo.",
        Icon = "radar",
        Default = true,
        Callback = intelSetLeviathanTracking
    })
    section:AddToggle("Leviathan Segment Tracking", {
        Title = "Detectar segmentos",
        Description = "Lista partes com nomes relacionados a cabeça, corpo, cauda e segmentos.",
        Icon = "scan",
        Default = true,
        Callback = function(value) Config.LeviathanSegments = value end
    })
    section:AddButton("Leviathan Intel Report", {
        Title = "Relatório do Leviathan",
        Description = "Exibe saúde, fase e segmentos reconhecidos.",
        Icon = "file-text",
        ButtonTitle = "Relatório",
        Callback = intelShowLeviathanReport
    })
    section:AddButton("Leviathan Priority Lock", {
        Title = "Priorizar Leviathan",
        Description = "Trava o alvo atual no Leviathan detectado.",
        Icon = "target",
        ButtonTitle = "Priorizar",
        Callback = intelLockLeviathan
    })
    section:AddSlider("Leviathan Segment Radius", {
        Title = "Raio de análise dos segmentos",
        Description = "Distância máxima exibida no relatório de partes.",
        Icon = "scan",
        Min = 250,
        Max = 6000,
        Default = 1800,
        Suffix = " studs",
        Callback = function(value) Config.LeviathanSegmentRadius = value end
    })
end

local function intelBuildKitsuneUI()
    local section = intelCreateSection(KitsuneTab, "Kitsune Intelligence")
    section:AddToggle("Kitsune Intel Tracking", {
        Title = "Kitsune tracking",
        Description = "Monitora ilha e objetos Azure Ember reconhecidos no Workspace.",
        Icon = "moon",
        Default = true,
        Callback = intelSetKitsuneTracking
    })
    section:AddToggle("Kitsune Resource ESP", {
        Title = "Resource ESP",
        Description = "Mantém os recursos no cache para relatório e proximidade.",
        Icon = "scan-eye",
        Default = true,
        Callback = function(value) Config.KitsuneResourceESP = value end
    })
    section:AddSlider("Kitsune Ember Radius", {
        Title = "Raio de proximidade",
        Description = "Distância usada para sinalizar Azure Ember próximo.",
        Icon = "radius",
        Min = 100,
        Max = 6000,
        Default = 2500,
        Suffix = " studs",
        Callback = function(value) Config.KitsuneEmberRadius = value end
    })
    section:AddButton("Kitsune Resource Report", {
        Title = "Relatório Kitsune",
        Description = "Lista os recursos detectados e as distâncias.",
        Icon = "file-text",
        ButtonTitle = "Relatório",
        Callback = intelShowKitsuneReport
    })
end

local function intelBuildTargetUI()
    local section = intelCreateSection(SeaTab, "Target Intelligence")
    section:AddToggle("Sea Intel Enabled", {
        Title = "Sea Intel",
        Description = "Ativa histórico, rastreamento de saúde, fases e relatórios.",
        Icon = "activity",
        Default = true,
        Callback = intelSetEnabled
    })
    section:AddToggle("Sea Event Smart Lock", {
        Title = "Smart target lock",
        Description = "Mantém o alvo selecionado durante a janela de trava.",
        Icon = "lock",
        Default = true,
        Callback = intelSetTargetLock
    })
    section:AddToggle("Sea Event History", {
        Title = "Histórico de eventos",
        Description = "Registra detecções, mudanças de fase e alterações de saúde.",
        Icon = "history",
        Default = true,
        Callback = intelSetTracking
    })
    section:AddToggle("Sea Event Health Tracking", {
        Title = "Monitorar saúde",
        Description = "Calcula tendência de HP usando amostras recentes.",
        Icon = "heart-pulse",
        Default = true,
        Callback = function(value) Config.SeaEventHealthTracking = value end
    })
    section:AddToggle("Sea Event Dodge Assist", {
        Title = "Dodge assist",
        Description = "Tenta afastar o personagem quando o monitor de ataques sinaliza perigo.",
        Icon = "move",
        Default = true,
        Callback = function(value) Config.SeaEventDodge = value end
    })
    section:AddToggle("Sea Event Combat Assist", {
        Title = "Combat safety assist",
        Description = "Pausa o barco durante esquiva ou quando a embarcação está crítica.",
        Icon = "shield",
        Default = true,
        Callback = function(value) Config.SeaEventCombatAssist = value end
    })
    section:AddToggle("Sea Event Auto Target", {
        Title = "Auto target priority",
        Description = "Seleciona o alvo de maior prioridade segundo a tabela do Sea Hub.",
        Icon = "crosshair",
        Default = true,
        Callback = function(value) Config.SeaEventAutoTarget = value end
    })
    section:AddSlider("Sea Target Lock Duration", {
        Title = "Duração da trava",
        Description = "Tempo renovado enquanto o alvo travado continuar válido.",
        Icon = "timer",
        Min = 2,
        Max = 30,
        Default = 8,
        Suffix = " s",
        Callback = function(value) Config.TargetLockDuration = value end
    })
    section:AddSlider("Sea Intel Refresh Rate", {
        Title = "Frequência do Intel",
        Description = "Intervalo entre atualizações internas de análise.",
        Icon = "gauge",
        Min = 0.2,
        Max = 2,
        Default = 0.35,
        Suffix = " s",
        Callback = function(value) Config.IntelRefreshRate = value end
    })
    section:AddButton("Sea Lock Current Target", {
        Title = "Travar alvo atual",
        Description = "Mantém o alvo atual como prioridade.",
        Icon = "lock",
        ButtonTitle = "Travar",
        Callback = intelLockCurrentTarget
    })
    section:AddButton("Sea Clear Target Lock", {
        Title = "Limpar trava",
        Description = "Remove todas as travas de alvo.",
        Icon = "unlock",
        ButtonTitle = "Limpar",
        Callback = intelClearTargetLock
    })
    section:AddButton("Sea Target Report", {
        Title = "Relatório do alvo",
        Description = "Exibe saúde, tendência, fase e tempo de rastreamento.",
        Icon = "file-text",
        ButtonTitle = "Relatório",
        Callback = intelShowTargetReport
    })
    section:AddButton("Sea Intel Status", {
        Title = "Status geral",
        Description = "Exibe barco, alvo, Leviathan e Kitsune.",
        Icon = "activity",
        ButtonTitle = "Status",
        Callback = intelShowStatus
    })
    section:AddButton("Sea Intel Manual Scan", {
        Title = "Varredura completa",
        Description = "Atualiza imediatamente os módulos de inteligência.",
        Icon = "refresh-cw",
        ButtonTitle = "Scan",
        Callback = intelForceScan
    })
    section:AddButton("Sea Event Counters", {
        Title = "Contadores de eventos",
        Description = "Mostra quantos eventos foram registrados por categoria.",
        Icon = "chart-no-axes-column",
        ButtonTitle = "Contadores",
        Callback = intelShowHistoryReport
    })
    section:AddButton("Sea Intel Diagnostics", {
        Title = "Diagnósticos recentes",
        Description = "Mostra alterações e avisos internos recentes.",
        Icon = "clipboard-list",
        ButtonTitle = "Diagnósticos",
        Callback = intelShowDiagnosticsReport
    })
    section:AddButton("Sea Lock Sea Beast", {
        Title = "Priorizar Sea Beast",
        Description = "Seleciona o Sea Beast detectado mais próximo.",
        Icon = "fish",
        ButtonTitle = "Priorizar",
        Callback = intelLockNearestSeaBeast
    })
    section:AddButton("Sea Lock Terrorshark", {
        Title = "Priorizar Terrorshark",
        Description = "Seleciona o Terrorshark detectado mais próximo.",
        Icon = "target",
        ButtonTitle = "Priorizar",
        Callback = intelLockNearestTerrorshark
    })
end

intelBuildLeviathanUI()
intelBuildKitsuneUI()
intelBuildTargetUI()

table.insert(State.Connections, RunService.Heartbeat:Connect(function()
    if not State.Running then return end
    intelUpdate()
    if Config.SeaEventCombatAssist then
        local ok, err = pcall(intelApplyCombatAssist)
        if not ok then warn("[Sea Hub] Combat assist: " .. tostring(err)) end
    end
end))



local Expedition = {
    Enabled = true,
    LastTick = 0,
    LastSpyQuery = 0,
    LastSpyPurchase = 0,
    LastGateAttempt = 0,
    LastPrayer = 0,
    LastEmberScan = 0,
    LastPrehistoricScan = 0,
    LastIslandScan = 0,
    LastNotification = {},
    SpyCode = nil,
    SpyText = "Not queried",
    Frozen = false,
    FrozenGate = nil,
    FrozenLocation = nil,
    KitsuneIsland = nil,
    KitsuneShrine = nil,
    EmberParts = {},
    NearestEmber = nil,
    PrehistoricIsland = nil,
    DragonEggPrompts = {},
    BoneParts = {},
    IslandRecords = {},
    IslandSeenAt = {},
    EventRecords = {},
    EventOrder = {},
    MaxEventRecords = 180,
    LastStatus = {},
    Jobs = {},
    PromptCooldowns = setmetatable({}, {__mode = "k"}),
    ObjectCooldowns = setmetatable({}, {__mode = "k"}),
    LastInventory = {},
    InventoryAt = 0,
    Materials = {},
    LastMaterialQuery = 0,
    LastMaterialError = nil,
    LastItemValueQuery = 0,
    ItemQuantities = {},
    ItemValuesAt = 0,
    ItemValueConnection = nil,
    InventorySource = "Not read",
    InventoryReadable = {},
    PendingLoot = {},
    LootAudit = {
        Attempts = 0,
        Confirmed = 0,
        Unconfirmed = 0,
        LastResult = "No loot verification yet"
    },
    Prehistoric = {
        Phase = "Searching",
        Active = false,
        ActiveVents = 0,
        TotalVents = 0,
        LivingGolems = 0,
        FreeGolems = 0,
        RelicHealth = nil,
        RelicMaxHealth = nil,
        RelicPercent = nil,
        PressurePercent = nil,
        RelicMeterSource = nil,
        PressureMeterSource = nil,
        GuiHits = {},
        LastScan = 0,
        LastStartAttempt = 0,
        LastReason = "Waiting for island",
        WasActive = false,
        Participant = false
    },
    LastSegmentPick = 0,
    LastAction = "Idle",
    LastError = nil,
    Counters = {
        SpyQueries = 0,
        GateAttempts = 0,
        EmbersVisited = 0,
        ShrinePrayers = 0,
        EggsCollected = 0,
        EggsConfirmed = 0,
        BonesVisited = 0,
        BonesConfirmed = 0,
        EmbersConfirmed = 0,
        DragonFruitRewards = 0,
        VentsClosed = 0,
        PrehistoricStarts = 0,
        PrehistoricCompletions = 0,
        IslandDiscoveries = 0,
        PromptAttempts = 0,
        RemoteFailures = 0
    }
}

Config.ExpeditionEnabled = true
Config.FrozenDimensionMonitor = true
Config.FrozenAutoApproach = false
Config.FrozenAutoOpenGate = false
Config.FrozenGateDistance = 18
Config.FrozenGateCooldown = 15
Config.FrozenSpyMonitor = true
Config.FrozenSpyInterval = 60
Config.FrozenAutoBuySpy = false
Config.KitsuneAutoCollect = false
Config.KitsuneAutoShrine = false
Config.KitsuneAutoTrade = false
Config.KitsuneEmberGoal = 20
Config.KitsunePrayerCooldown = 12
Config.KitsuneMoveHeight = 8
Config.KitsuneCollectRadius = 18
Config.PrehistoricMonitor = true
Config.PrehistoricAutoEgg = false
Config.PrehistoricAutoBones = false
Config.PrehistoricAutoGolemCombat = false
Config.PrehistoricAutoCloseVents = false
Config.PrehistoricGolemContainment = false
Config.PrehistoricGolemContainmentDistance = 45
Config.PrehistoricGolemWeaponName = "Cursed Dual Katana"
Config.PrehistoricVentWeaponCategory = "Gun"
Config.PrehistoricVentKeys = {Z = true, X = true, C = true, V = false}
Config.PrehistoricVentCastInterval = 1.2
Config.PrehistoricVentM1Fallback = true
Config.PrehistoricVentDistance = 12
Config.PrehistoricPromptDistance = 12
Config.PrehistoricLootCooldown = 1.5
Config.ExpeditionRefresh = 0.75
Config.ExpeditionIslandAlerts = true
Config.ExpeditionEventLog = true
Config.ExpeditionPromptActions = true
Config.ExpeditionMoveTimeout = 45
Config.ExpeditionUseSafeMovement = true
Config.ExpeditionAutoStopOnDeath = true
Config.ExpeditionAutoStopOnSeaChange = false
Config.ExpeditionMaterialRefresh = 4
Config.ExpeditionVerifyLoot = true
Config.ExpeditionLootVerifyTimeout = 10
Config.ExpeditionAutoStartPrehistoric = false
Config.ExpeditionAutoSearchPrehistoric = false
Config.ExpeditionAutoSearchKitsune = false
Config.ExpeditionPrehistoricStartDistance = 14
Config.ExpeditionPrehistoricScanInterval = 0.75
Config.PrehistoricRelicMin = 90
Config.PrehistoricPressureMax = 70
Config.ExpeditionShowWorldMarkers = true
Config.ExpeditionMarkerDistance = 6000
Config.ExpeditionMaxActionsPerMinute = 18
Config.ExpeditionRequireThirdSea = true
Config.ExpeditionDebug = false
Config.LeviathanSegmentAssist = false
Config.LeviathanSegmentPickInterval = 2

local function expeditionNow()
    return os.clock()
end

local function expeditionLog(message)
    Expedition.LastAction = tostring(message)
    if Config.ExpeditionDebug then
        print("[Sea Hub/Expedition] " .. tostring(message))
    end
end

local function expeditionError(where, err)
    Expedition.LastError = tostring(where) .. ": " .. tostring(err)
    Expedition.Counters.RemoteFailures += 1
    warn("[Sea Hub/Expedition] " .. Expedition.LastError)
end

local function expeditionSafe(callback, ...)
    if type(callback) ~= "function" then return false, "callback missing" end
    local args = table.pack(...)
    local result = table.pack(pcall(function()
        return callback(table.unpack(args, 1, args.n))
    end))
    if not result[1] then
        expeditionError("protected operation", result[2])
        return false, result[2]
    end
    return true, table.unpack(result, 2, result.n)
end

local function expeditionFind(root, names, recursive)
    if not root then return nil end
    for _, name in ipairs(names) do
        local ok, object = pcall(function()
            return root:FindFirstChild(name, recursive == true)
        end)
        if ok and object then return object end
    end
    return nil
end

local function expeditionDescendants(root)
    if not root then return {} end
    local ok, result = pcall(function() return root:GetDescendants() end)
    return ok and result or {}
end

local function expeditionIsAlive(object)
    if not object then return false end
    local ok, parent = pcall(function() return object.Parent end)
    return ok and parent ~= nil
end

local function expeditionPosition(object)
    if not object then return nil end
    local ok, position = pcall(function()
        if object:IsA("BasePart") then return object.Position end
        if object:IsA("Model") then return object:GetPivot().Position end
        if object:IsA("Attachment") then return object.WorldPosition end
        return nil
    end)
    return ok and position or nil
end

local function expeditionDistance(a, b)
    if not a or not b then return math.huge end
    local ok, result = pcall(function() return (a - b).Magnitude end)
    return ok and result or math.huge
end

local function expeditionPlayerRoot()
    local _, _, root = Core:GetCharacter()
    return root
end

local function expeditionPlayerPosition()
    local root = expeditionPlayerRoot()
    return root and root.Position or nil
end

local function expeditionWorldOrigin()
    return Workspace:FindFirstChild("_WorldOrigin")
end

local function expeditionLocations()
    local origin = expeditionWorldOrigin()
    return origin and origin:FindFirstChild("Locations") or nil
end

local function expeditionLocation(name)
    local locations = expeditionLocations()
    return locations and locations:FindFirstChild(name) or nil
end

local function expeditionMap()
    return Workspace:FindFirstChild("Map")
end

local function expeditionFindMapObject(names)
    local map = expeditionMap()
    return expeditionFind(map, names, true)
end

local function expeditionSeaNumber()
    local ok, sea = pcall(function() return Core:GetSea() end)
    if not ok then return nil end
    if type(sea) == "number" then return sea end
    if type(sea) == "string" then
        local number = sea:match("%d+")
        return number and tonumber(number) or nil
    end
    return nil
end

local function expeditionIsThirdSea()
    local sea = expeditionSeaNumber()
    if sea then return sea == 3 end
    local place = game.PlaceId
    return place == 7449423635 or place == 100117331123089
end

local function expeditionAllowedForSea()
    if not Config.ExpeditionRequireThirdSea then return true end
    return expeditionIsThirdSea()
end

local function expeditionNotify(key, title, message, cooldown)
    local now = expeditionNow()
    local last = Expedition.LastNotification[key] or 0
    if now - last < (cooldown or 12) then return false end
    Expedition.LastNotification[key] = now
    pcall(function() GodLib:NotifyInfo(title, message, 5) end)
    return true
end

local function expeditionRecord(category, name, detail)
    if not Config.ExpeditionEventLog then return end
    local record = {
        Time = os.time(),
        Clock = expeditionNow(),
        Category = tostring(category),
        Name = tostring(name or "Unknown"),
        Detail = tostring(detail or "")
    }
    table.insert(Expedition.EventRecords, record)
    table.insert(Expedition.EventOrder, record)
    while #Expedition.EventOrder > Expedition.MaxEventRecords do
        local removed = table.remove(Expedition.EventOrder, 1)
        for index, item in ipairs(Expedition.EventRecords) do
            if item == removed then
                table.remove(Expedition.EventRecords, index)
                break
            end
        end
    end
end

local function expeditionGetRecentEvents(limit)
    local result = {}
    local first = math.max(1, #Expedition.EventOrder - (limit or 20) + 1)
    for index = first, #Expedition.EventOrder do
        table.insert(result, Expedition.EventOrder[index])
    end
    return result
end

local function expeditionSetIsland(key, object, title, detail)
    local previous = Expedition.IslandRecords[key]
    local isUp = object ~= nil and expeditionIsAlive(object)
    if isUp and (not previous or not previous.Up or previous.Object ~= object) then
        Expedition.Counters.IslandDiscoveries += 1
        Expedition.IslandSeenAt[key] = expeditionNow()
        expeditionRecord("Island", title, detail or "Island marker detected")
        if Config.ExpeditionIslandAlerts then
            expeditionNotify("Island_" .. key, title, detail or "Detected", 15)
        end
    elseif not isUp and previous and previous.Up then
        expeditionRecord("Island Lost", title, "Marker is no longer present")
    end
    Expedition.IslandRecords[key] = {
        Up = isUp,
        Object = isUp and object or nil,
        Position = isUp and expeditionPosition(object) or nil,
        Updated = expeditionNow(),
        SeenAt = Expedition.IslandSeenAt[key]
    }
    return isUp
end

local function expeditionGetIslandAge(key)
    local seen = Expedition.IslandSeenAt[key]
    return seen and expeditionNow() - seen or nil
end

local function expeditionGetIslandRecord(key)
    return Expedition.IslandRecords[key] or {Up = false}
end

local function expeditionFindFrozenLocation()
    return expeditionLocation("Frozen Dimension")
        or expeditionFindMapObject({"FrozenDimension", "Frozen Dimension"})
end

local function expeditionFindFrozenGate()
    return expeditionFindMapObject({"LeviathanGate", "Leviathan Gate"})
end

local function expeditionFindFrozenHeartObject()
    return expeditionFindMapObject({"FrozenHeart", "Frozen Heart"})
end

local function expeditionFindKitsuneIsland()
    return expeditionFindMapObject({"KitsuneIsland", "Kitsune Island"})
        or expeditionLocation("Kitsune Island")
end

local function expeditionIsKitsuneIslandLoaded()
    local map = Workspace:FindFirstChild("Map")
    return (map and (map:FindFirstChild("KitsuneIsland") or map:FindFirstChild("Kitsune Island")))
        or Workspace:FindFirstChild("KitsuneIsland")
        or Workspace:FindFirstChild("Kitsune Island")
end

local function expeditionFindKitsuneShrine(island)
    if not island then return nil end
    local active = expeditionFind(island, {"ShrineActive", "Shrine"}, true)
    if not active then return nil end
    return expeditionFind(active, {"NeonShrinePart", "ShrinePart", "Part"}, true)
        or (active:IsA("BasePart") and active or nil)
end

local function expeditionFindPrehistoricIsland()
    return expeditionFindMapObject({"PrehistoricIsland", "Prehistoric Island", "HistoricIsland", "Historic Island"})
        or expeditionLocation("Prehistoric Island")
        or expeditionLocation("Historic Island")
end

local function expeditionIsPrehistoricIslandLoaded()
    local map = Workspace:FindFirstChild("Map")
    return (map and (map:FindFirstChild("PrehistoricIsland") or map:FindFirstChild("Prehistoric Island")
        or map:FindFirstChild("HistoricIsland") or map:FindFirstChild("Historic Island")))
        or Workspace:FindFirstChild("PrehistoricIsland")
        or Workspace:FindFirstChild("Prehistoric Island")
        or Workspace:FindFirstChild("HistoricIsland")
        or Workspace:FindFirstChild("Historic Island")
end

local function expeditionFindMirageIsland()
    return expeditionFindMapObject({"MysticIsland", "MirageIsland", "Mirage Island"})
        or expeditionLocation("Mirage Island")
end

local function expeditionFindIslandMarker(key)
    local definitions = {
        frozen = {"Frozen Dimension", "FrozenDimension", "Frozen Dimension"},
        kitsune = {"Kitsune Island", "KitsuneIsland", "Kitsune Island"},
        prehistoric = {"Prehistoric Island", "PrehistoricIsland", "Prehistoric Island"},
        mirage = {"Mirage Island", "MysticIsland", "Mirage Island"}
    }
    local definition = definitions[key]
    if not definition then return nil end
    return expeditionFindMapObject({definition[2], definition[1]})
        or expeditionLocation(definition[3])
end

local function expeditionScanIslands()
    if not Config.ExpeditionEnabled then return end
    local frozen = expeditionFindFrozenLocation()
    local kitsune = expeditionFindKitsuneIsland()
    local prehistoric = expeditionFindPrehistoricIsland()
    local mirage = expeditionFindMirageIsland()
    Expedition.FrozenLocation = frozen
    Expedition.KitsuneIsland = kitsune
    Expedition.PrehistoricIsland = prehistoric
    Expedition.HistoricIsland = prehistoric
    Expedition.Frozen = frozen ~= nil
    expeditionSetIsland("frozen", frozen, "Frozen Dimension", "Leviathan event location detected")
    expeditionSetIsland("kitsune", kitsune, "Kitsune Island", "Azure Ember and shrine area detected")
    expeditionSetIsland("prehistoric", prehistoric, "Prehistoric / Historic Island", "Volcano event area detected")
    expeditionSetIsland("mirage", mirage, "Mirage Island", "Mirage Island detected")
    Expedition.FrozenGate = expeditionFindFrozenGate()
    Expedition.KitsuneShrine = expeditionFindKitsuneShrine(kitsune)
end

local function expeditionFindSpyRemote()
    local remotes = ReplicatedStorage:FindFirstChild("Remotes")
    local commF = remotes and remotes:FindFirstChild("CommF_")
    if commF and commF:IsA("RemoteFunction") then return commF end
    return nil
end

local function expeditionSpyText(code)
    if code == 1 then return "On cooldown - spy has no new information" end
    if code == 2 then return "Cooldown passed - fragment stage 1" end
    if code == 3 then return "Cooldown passed - fragment stage 2" end
    if code == 4 then return "Cooldown passed - fragment stage 3" end
    if code == 5 then return "The Leviathan is out there" end
    return "Unknown response: " .. tostring(code)
end

local function expeditionQuerySpy(force)
    if not Config.FrozenSpyMonitor then return false end
    local now = expeditionNow()
    if not force and now - Expedition.LastSpyQuery < Config.FrozenSpyInterval then
        return false
    end
    Expedition.LastSpyQuery = now
    local remote = expeditionFindSpyRemote()
    if not remote then
        Expedition.SpyText = "CommF_ unavailable"
        return false
    end
    local ok, response = pcall(function()
        return remote:InvokeServer("InfoLeviathan", "1")
    end)
    Expedition.Counters.SpyQueries += 1
    if not ok then
        Expedition.SpyText = "Spy query failed"
        expeditionError("InfoLeviathan", response)
        return false
    end
    local code = tonumber(response)
    if not code and type(response) == "string" then
        code = tonumber(response:match("%d+"))
    end
    Expedition.SpyCode = code
    Expedition.SpyText = expeditionSpyText(code)
    expeditionRecord("Leviathan Spy", "InfoLeviathan", Expedition.SpyText)
    return true
end

local function expeditionBuySpy()
    local now = expeditionNow()
    if now - Expedition.LastSpyPurchase < 3 then
        GodLib:NotifyInfo("Leviathan Spy", "Wait before trying again.", 4)
        return
    end
    Expedition.LastSpyPurchase = now
    local result = Core:Invoke("InfoLeviathan", "2")
    if result == nil then
        GodLib:NotifyInfo("Leviathan Spy", "The request did not return a confirmation.", 5)
        return
    end
    expeditionRecord("Spy Purchase", "InfoLeviathan", tostring(result))
    GodLib:NotifyInfo("Leviathan Spy", "Request sent: " .. tostring(result), 5)
    expeditionQuerySpy(true)
end

local function expeditionGetGatePart(gate)
    if not gate then return nil end
    if gate:IsA("BasePart") then return gate end
    return expeditionFind(gate, {"Gate", "Main", "Door", "Part"}, true)
        or gate:FindFirstChildWhichIsA("BasePart", true)
end

local function expeditionMoveToObject(object, job, height)
    local position = expeditionPosition(object)
    if not position then return false end
    local target = position + Vector3.new(0, height or 5, 0)
    return Core:MoveTo(target, job, "Expedition navigation", 8)
end

local function expeditionCanMove()
    local character, humanoid, root = Core:GetCharacter()
    if not character or not humanoid or not root then return false end
    if humanoid.Health <= 0 then return false end
    if humanoid.SeatPart then return false end
    return true
end

local function expeditionStartMove(name, targetGetter, height, onArrival)
    if Core.Jobs[name] then return false end
    Core:StartJob(name, function(job)
        local started = expeditionNow()
        while Core:IsActive(job) and expeditionNow() - started < Config.ExpeditionMoveTimeout do
            if not Config.ExpeditionEnabled then break end
            if Config.ExpeditionAutoStopOnDeath then
                local _, humanoid = Core:GetCharacter()
                if not humanoid or humanoid.Health <= 0 then break end
            end
            local object = targetGetter()
            if not object or not expeditionIsAlive(object) then break end
            if not expeditionCanMove() then
                task.wait(0.5)
            else
                local position = expeditionPosition(object)
                local root = expeditionPlayerRoot()
                if not position or not root then break end
                if expeditionDistance(position, root.Position) <= 10 then
                    if type(onArrival) == "function" then
                        pcall(onArrival, object)
                    end
                    break
                end
                local reached = Core:MoveTo(position + Vector3.new(0, height or 6, 0), job, name, 8)
                if reached then
                    if type(onArrival) == "function" then
                        pcall(onArrival, object)
                    end
                    break
                end
            end
            task.wait(0.2)
        end
    end, function()
        Expedition.Jobs[name] = nil
    end)
    Expedition.Jobs[name] = true
    return true
end

local function expeditionStopJob(name)
    Core:StopJob(name)
    Expedition.Jobs[name] = nil
end

local function expeditionStopAllJobs()
    local names = {}
    for name in pairs(Expedition.Jobs) do table.insert(names, name) end
    for _, name in ipairs(names) do expeditionStopJob(name) end
    for name in pairs(Core.Jobs) do
        if tostring(name):find("^Expedition") then Core:StopJob(name) end
    end
    Core:StopMovement()
end

local function expeditionOpenFrozenGate()
    if not Config.FrozenAutoOpenGate then return false end
    local now = expeditionNow()
    if now - Expedition.LastGateAttempt < Config.FrozenGateCooldown then return false end
    local gate = expeditionFindFrozenGate()
    local part = expeditionGetGatePart(gate)
    if not part then return false end
    local root = expeditionPlayerRoot()
    if not root then return false end
    local distance = expeditionDistance(root.Position, part.Position)
    if distance > Config.FrozenGateDistance then
        if not Core.Jobs["ExpeditionFrozenGate"] then
            expeditionStartMove("ExpeditionFrozenGate", expeditionFindFrozenGate, 6, function()
                Expedition.LastGateAttempt = 0
            end)
        end
        return false
    end
    Expedition.LastGateAttempt = now
    Expedition.Counters.GateAttempts += 1
    local result = Core:Invoke("OpenLeviathanGate")
    expeditionRecord("Frozen Gate", "OpenLeviathanGate", tostring(result))
    expeditionLog("Frozen gate open request sent")
    return result ~= nil
end

local function expeditionFrozenApproach()
    if not Config.FrozenAutoApproach then return false end
    if not Expedition.Frozen then return false end
    local gate = expeditionFindFrozenGate()
    if not gate then return false end
    if not Core.Jobs["ExpeditionFrozenGate"] then
        expeditionStartMove("ExpeditionFrozenGate", expeditionFindFrozenGate, 6, function()
            expeditionLog("Reached Leviathan gate")
            if Config.FrozenAutoOpenGate then
                Expedition.LastGateAttempt = 0
                expeditionOpenFrozenGate()
            end
        end)
    end
    return true
end

local EXPEDITION_ITEM_IDS = {
    ["Dinosaur Bones"] = {585},
    ["Dragon Egg"] = {565},
    ["Volcanic Magnet"] = {550},
    ["Blaze Ember"] = {587},
    ["Scrap Metal"] = {566}
}

local function expeditionFindItemRemote(groupName, remoteName)
    local modules = ReplicatedStorage:FindFirstChild("Modules")
    local net = modules and modules:FindFirstChild("Net")
    local group = net and net:FindFirstChild(groupName)
    local remote = group and group:FindFirstChild(remoteName)
    if remote then return remote end
    local flat = net and net:FindFirstChild(groupName .. "/" .. remoteName)
    return flat
end

local function expeditionReadItemValues(force)
    expeditionConnectItemValueUpdates()
    local now = expeditionNow()
    if not force and now - Expedition.LastItemValueQuery < 2 then
        return Expedition.ItemValuesAt > 0
    end
    Expedition.LastItemValueQuery = now
    local remote = expeditionFindItemRemote("RF", "GetAllItemValues")
    if not remote or not remote:IsA("RemoteFunction") then
        Expedition.LastMaterialError = "GetAllItemValues remote unavailable"
        return false
    end
    local ok, list = pcall(function() return remote:InvokeServer() end)
    if not ok or type(list) ~= "table" then
        Expedition.LastMaterialError = "GetAllItemValues failed: " .. tostring(list)
        return false
    end
    local quantities = {}
    for _, item in pairs(list) do
        if type(item) == "table" and item.Key == "Quantity" then
            local id = tonumber(item.ItemId)
            if id then quantities[id] = (quantities[id] or 0) + (tonumber(item.Value) or 0) end
        end
    end
    Expedition.ItemQuantities = quantities
    Expedition.ItemValuesAt = now
    Expedition.InventorySource = "ItemReplicationService"
    return true
end

local function expeditionConnectItemValueUpdates()
    if Expedition.ItemValueConnection then
        local connected = false
        pcall(function() connected = Expedition.ItemValueConnection.Connected end)
        if connected then return true end
        Expedition.ItemValueConnection = nil
    end
    local remote = expeditionFindItemRemote("RE", "OnItemValueChanged")
    if not remote or not remote:IsA("RemoteEvent") then return false end
    local ok, connection = pcall(function()
        return remote.OnClientEvent:Connect(function(items)
            if not State.Running or type(items) ~= "table" then return end
            for _, item in pairs(items) do
                if type(item) == "table" and item.Key == "Quantity" then
                    local id = tonumber(item.ItemId)
                    if id then Expedition.ItemQuantities[id] = tonumber(item.Value) or 0 end
                end
            end
            for name, ids in pairs(EXPEDITION_ITEM_IDS) do
                local total = 0
                for _, id in ipairs(ids) do total += Expedition.ItemQuantities[id] or 0 end
                Expedition.Materials[name] = total
                Expedition.InventoryReadable[name] = true
            end
            Expedition.ItemValuesAt = expeditionNow()
            Expedition.InventorySource = "ItemReplicationService push"
            Expedition.LastMaterialError = nil
        end)
    end)
    if not ok or not connection then return false end
    Expedition.ItemValueConnection = connection
    table.insert(State.Connections, connection)
    return true
end

local function expeditionReadLegacyInventory()
    local inventory = Core:Invoke("getInventory")
    if type(inventory) ~= "table" then
        Expedition.LastMaterialError = "getInventory did not return a table"
        return false
    end
    local materials = {}
    for _, item in pairs(inventory) do
        if type(item) == "table" and item.Name then
            materials[tostring(item.Name)] = tonumber(item.Count) or 0
        end
    end
    Expedition.Materials = materials
    Expedition.LastInventory = inventory
    Expedition.InventoryAt = expeditionNow()
    Expedition.InventorySource = "getInventory"
    for name in pairs(materials) do Expedition.InventoryReadable[name] = true end
    for _, name in ipairs({"Azure Ember", "Dinosaur Bones", "Dragon Egg"}) do
        Expedition.InventoryReadable[name] = true
        Expedition.Materials[name] = Expedition.Materials[name] or 0
    end
    Expedition.LastMaterialError = nil
    return true
end

local function expeditionRefreshInventory(force)
    local now = expeditionNow()
    if not force and now - Expedition.LastMaterialQuery < Config.ExpeditionMaterialRefresh then
        return Expedition.InventoryAt > 0 or Expedition.ItemValuesAt > 0
    end
    Expedition.LastMaterialQuery = now
    local itemValuesOk = expeditionReadItemValues(force == true)
    local legacyOk = expeditionReadLegacyInventory()
    for name, ids in pairs(EXPEDITION_ITEM_IDS) do
        local total = 0
        for _, id in ipairs(ids) do total += Expedition.ItemQuantities[id] or 0 end
        if itemValuesOk then
            Expedition.Materials[name] = total
            Expedition.InventoryReadable[name] = true
        elseif not Expedition.InventoryReadable[name] then
            Expedition.Materials[name] = Expedition.Materials[name] or 0
        end
    end
    if legacyOk then
        Expedition.InventorySource = itemValuesOk and "ItemReplicationService + getInventory" or "getInventory"
    elseif itemValuesOk then
        Expedition.InventorySource = "ItemReplicationService"
    end
    if not legacyOk and not itemValuesOk then
        Expedition.LastMaterialError = Expedition.LastMaterialError or "Inventory sources unavailable"
        return false
    end
    return true
end

local function expeditionGetMaterialCount(materialName, force)
    if force or expeditionNow() - Expedition.LastMaterialQuery >= Config.ExpeditionMaterialRefresh then
        expeditionRefreshInventory(force == true)
    end
    return Expedition.Materials[materialName] or 0
end

local function expeditionIsPhysicalFruit(tool)
    if not tool or not tool:IsA("Tool") then return false end
    if string.match(tool.Name, " Fruit$") then return true end
    local ok, remote = pcall(function() return tool:FindFirstChild("EatRemote", true) end)
    return ok and remote ~= nil
end

local function expeditionSnapshotPhysicalFruits()
    local snapshot = {}
    for _, holder in ipairs({player:FindFirstChildOfClass("Backpack"), player.Character}) do
        for _, tool in ipairs(holder and holder:GetChildren() or {}) do
            if expeditionIsPhysicalFruit(tool) then snapshot[tool] = true end
        end
    end
    return snapshot
end

local function expeditionBeginLootAudit(materialName, object, source, beforeOverride, readableOverride, fruitSnapshot)
    if not Config.ExpeditionVerifyLoot then return false end
    local before = beforeOverride
    local readable = readableOverride
    if readable == nil then
        before = expeditionGetMaterialCount(materialName, true)
        readable = Expedition.InventoryReadable[materialName] == true
    end
    local pending = {
        Material = materialName,
        Object = object,
        Source = source or "Expedition",
        Before = readable and before or nil,
        FruitSnapshot = fruitSnapshot,
        Started = expeditionNow(),
        Deadline = expeditionNow() + math.max(3, Config.ExpeditionLootVerifyTimeout),
        LastCheck = 0
    }
    Expedition.PendingLoot[object or (materialName .. ":" .. tostring(pending.Started))] = pending
    Expedition.LootAudit.Attempts += 1
    Expedition.LootAudit.LastResult = "Waiting for " .. materialName .. " inventory confirmation"
    expeditionRecord("Loot Audit", materialName, "Pickup attempted from " .. pending.Source)
    return true
end

local function expeditionStartCollectibleTouch(jobName, object, materialName, source, height)
    if not object or not object.Parent or Core.Jobs[jobName] then return false end
    local before
    local beforeReadable = false
    if Config.ExpeditionVerifyLoot then
        before = expeditionGetMaterialCount(materialName, true)
        beforeReadable = Expedition.InventoryReadable[materialName] == true
    end
    Core:StartJob(jobName, function(job)
        local deadline = expeditionNow() + 30
        local baselineRefreshed = false
        while Core:IsActive(job) and expeditionNow() < deadline do
            if not expeditionIsAlive(object) then return end
            if not expeditionCanMove() then
                task.wait(0.25)
                continue
            end
            local position = expeditionPosition(object)
            local root = expeditionPlayerRoot()
            if not position or not root then return end
            local distance = expeditionDistance(root.Position, position)
            if distance <= 8 and not baselineRefreshed and Config.ExpeditionVerifyLoot then
                before = expeditionGetMaterialCount(materialName, true)
                beforeReadable = Expedition.InventoryReadable[materialName] == true
                baselineRefreshed = true
            end
            if distance <= 2.5 then
                Expedition.ObjectCooldowns[object] = expeditionNow() + 12
                if materialName == "Azure Ember" then Expedition.Counters.EmbersVisited += 1 end
                if materialName == "Dinosaur Bones" then Expedition.Counters.BonesVisited += 1 end
                expeditionBeginLootAudit(materialName, object, source, before, beforeReadable)
                expeditionRecord("Collectible Contact", materialName, "Reached object contact range")
                return
            end
            local reached = Core:MoveTo(position + Vector3.new(0, height or 1, 0), job, jobName, 2.5)
            if not Core:IsActive(job) then return end
            if reached then
                local currentRoot = expeditionPlayerRoot()
                if currentRoot and expeditionDistance(currentRoot.Position, position) <= 3.5 then
                    Expedition.ObjectCooldowns[object] = expeditionNow() + 12
                    if materialName == "Azure Ember" then Expedition.Counters.EmbersVisited += 1 end
                    if materialName == "Dinosaur Bones" then Expedition.Counters.BonesVisited += 1 end
                    expeditionBeginLootAudit(materialName, object, source, before, beforeReadable)
                    expeditionRecord("Collectible Contact", materialName, "Reached object contact range")
                end
                return
            end
            task.wait(0.15)
        end
    end)
    return true
end

local function expeditionUpdateLootAudit()
    if not Config.ExpeditionVerifyLoot or next(Expedition.PendingLoot) == nil then return end
    local now = expeditionNow()
    if now - (Expedition.LastLootAuditRefresh or 0) < 1.5 then return end
    Expedition.LastLootAuditRefresh = now
    expeditionRefreshInventory(true)
    for key, pending in pairs(Expedition.PendingLoot) do
        local readable = Expedition.InventoryReadable[pending.Material] == true
        local current = Expedition.Materials[pending.Material]
        local fruitReward
        if pending.Material == "Dragon Egg" and pending.FruitSnapshot then
            for tool in pairs(expeditionSnapshotPhysicalFruits()) do
                if not pending.FruitSnapshot[tool] then fruitReward = tool break end
            end
        end
        if fruitReward then
            Expedition.LootAudit.Confirmed += 1
            Expedition.Counters.DragonFruitRewards = (Expedition.Counters.DragonFruitRewards or 0) + 1
            Expedition.LootAudit.LastResult = "Dragon Egg reward: " .. fruitReward.Name
            expeditionRecord("Dragon Egg Reward", fruitReward.Name, "Physical fruit appeared in Backpack or Character")
            Expedition.PendingLoot[key] = nil
        elseif readable and pending.Before ~= nil and current ~= nil and current > pending.Before then
            local gained = current - pending.Before
            Expedition.LootAudit.Confirmed += 1
            Expedition.LootAudit.LastResult = pending.Material .. " confirmed +" .. tostring(gained)
            if pending.Material == "Dinosaur Bones" then Expedition.Counters.BonesConfirmed += gained end
            if pending.Material == "Dragon Egg" then
                Expedition.Counters.EggsConfirmed += gained
                Expedition.Counters.EggsCollected += gained
            end
            if pending.Material == "Azure Ember" then Expedition.Counters.EmbersConfirmed += gained end
            expeditionRecord("Loot Confirmed", pending.Material, "+" .. tostring(gained) .. " confirmed by inventory")
            Expedition.PendingLoot[key] = nil
        elseif now >= pending.Deadline then
            Expedition.LootAudit.Unconfirmed += 1
            local reason = readable and "Inventory count did not increase" or "Inventory could not be read"
            Expedition.LootAudit.LastResult = pending.Material .. " unconfirmed: " .. reason
            expeditionRecord("Loot Unconfirmed", pending.Material, reason)
            Expedition.PendingLoot[key] = nil
        end
    end
end

local function expeditionGetLootAuditReport()
    local pending = 0
    for _ in pairs(Expedition.PendingLoot) do pending += 1 end
    return table.concat({
        "Verification enabled: " .. tostring(Config.ExpeditionVerifyLoot),
        "Inventory source: " .. tostring(Expedition.InventorySource),
        "Inventory updated: " .. tostring(Expedition.InventoryAt > 0 and math.floor(expeditionNow() - Expedition.InventoryAt) .. "s ago" or "Never"),
        "Attempts: " .. tostring(Expedition.LootAudit.Attempts),
        "Confirmed: " .. tostring(Expedition.LootAudit.Confirmed),
        "Dragon Fruit rewards: " .. tostring(Expedition.Counters.DragonFruitRewards or 0),
        "Unconfirmed: " .. tostring(Expedition.LootAudit.Unconfirmed),
        "Pending: " .. tostring(pending),
        "Last result: " .. tostring(Expedition.LootAudit.LastResult),
        "Read error: " .. tostring(Expedition.LastMaterialError or "None")
    }, "\n")
end

local function expeditionFindEmberTemplate()
    return Workspace:FindFirstChild("EmberTemplate")
end

local function expeditionGetEmberTemplate()
    return expeditionFindEmberTemplate()
end

local function expeditionGetEmberPart(template)
    if not template then return nil end
    local part = template:IsA("BasePart") and template or expeditionFind(template, {"Part", "Handle"}, true)
    if part and part:IsA("BasePart") then return part end
    if template:IsA("Model") then return template.PrimaryPart or template:FindFirstChildWhichIsA("BasePart", true) end
    return nil
end

local function expeditionFindAttachedEmber()
    local attached = Workspace:FindFirstChild("AttachedAzureEmber")
    if not attached then return nil end
    if attached:IsA("BasePart") then return attached end
    local model = attached:IsA("Model") and attached or nil
    if model then return model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true) end
    return expeditionFind(attached, {"Part", "Handle"}, true)
end

local function expeditionFindAllEmbers()
    local result = {}
    local seen = {}
    local attached = expeditionFindAttachedEmber()
    Expedition.AttachedEmber = attached
    local template = expeditionGetEmberTemplate()
    local templatePart = expeditionGetEmberPart(template)
    if templatePart and templatePart.Position.Y > 0 and not seen[templatePart] then
        seen[templatePart] = true
        table.insert(result, templatePart)
    end
    for _, object in ipairs(Workspace:GetDescendants()) do
        local name = string.lower(object.Name)
        if object:IsA("BasePart") and object ~= templatePart
            and (not template or not object:IsDescendantOf(template))
            and (not attached or not object:IsDescendantOf(attached))
            and (name == "azureember" or name == "azure ember" or name == "ember") then
            if not seen[object] then
                seen[object] = true
                table.insert(result, object)
            end
        end
    end
    return result
end

local function expeditionScanEmbers()
    local now = expeditionNow()
    if now - Expedition.LastEmberScan < 1 then return Expedition.EmberParts end
    Expedition.LastEmberScan = now
    local parts = expeditionFindAllEmbers()
    local playerPosition = expeditionPlayerPosition()
    local nearest
    local nearestDistance = math.huge
    for _, part in ipairs(parts) do
        local distance = playerPosition and expeditionDistance(part.Position, playerPosition) or math.huge
        if distance < nearestDistance and expeditionNow() >= (Expedition.ObjectCooldowns[part] or 0) then
            nearestDistance = distance
            nearest = part
        end
    end
    Expedition.EmberParts = parts
    Expedition.NearestEmber = nearest and {Part = nearest, Distance = nearestDistance} or nil
    return parts
end

local function expeditionCollectEmber()
    if not Config.KitsuneAutoCollect then return false end
    if not expeditionAllowedForSea() then return false end
    if not Expedition.KitsuneIsland then return false end
    local parts = expeditionScanEmbers()
    local root = expeditionPlayerRoot()
    if not root then return false end
    local best
    local bestDistance = math.huge
    for _, part in ipairs(parts) do
        if expeditionIsAlive(part) and expeditionNow() >= (Expedition.ObjectCooldowns[part] or 0) then
            local distance = expeditionDistance(root.Position, part.Position)
            if distance < bestDistance then
                best = part
                bestDistance = distance
            end
        end
    end
    if not best then return false end
    expeditionStartCollectibleTouch("ExpeditionCollectEmber", best, "Azure Ember", "Kitsune Island", 0.5)
    return true
end

local function expeditionFindShrinePrompt(shrine)
    if not shrine then return nil end
    for _, object in ipairs(shrine:GetDescendants()) do
        if object:IsA("ProximityPrompt") and object.Enabled then return object end
    end
    return nil
end

local function expeditionActivatePrompt(prompt, cooldownKey)
    if not Config.ExpeditionPromptActions then return false end
    if not prompt or not prompt:IsA("ProximityPrompt") or not prompt.Enabled then return false end
    local now = expeditionNow()
    local last = Expedition.PromptCooldowns[prompt] or 0
    if now - last < 1 then return false end
    Expedition.PromptCooldowns[prompt] = now
    Expedition.Counters.PromptAttempts += 1
    local ok, err = pcall(function()
        prompt:InputHoldBegin()
        task.wait(math.max(0.1, prompt.HoldDuration))
        prompt:InputHoldEnd()
    end)
    if not ok then
        expeditionError("ProximityPrompt " .. tostring(cooldownKey), err)
        return false
    end
    expeditionRecord("Prompt", cooldownKey or prompt.Name, "InputHoldBegin/End")
    return true
end

local function expeditionShrinePrayer()
    if not Config.KitsuneAutoShrine then return false end
    if not expeditionAllowedForSea() then return false end
    if not Expedition.KitsuneIsland then return false end
    local now = expeditionNow()
    if now - Expedition.LastPrayer < Config.KitsunePrayerCooldown then return false end
    local shrine = Expedition.KitsuneShrine
    if not shrine then return false end
    local root = expeditionPlayerRoot()
    if not root then return false end
    local distance = expeditionDistance(root.Position, shrine.Position)
    if distance > 18 then
        if not Core.Jobs["ExpeditionKitsuneShrine"] then
            expeditionStartMove("ExpeditionKitsuneShrine", function()
                return expeditionFindKitsuneShrine(expeditionFindKitsuneIsland())
            end, 8)
        end
        return false
    end
    Expedition.LastPrayer = now
    local remote = Core:FindRemote("RF/KitsuneStatuePray")
    if remote and remote:IsA("RemoteFunction") then
        local ok, response = pcall(function() return remote:InvokeServer() end)
        if not ok then
            expeditionError("KitsuneStatuePray", response)
            return false
        end
        Expedition.Counters.ShrinePrayers += 1
        expeditionRecord("Kitsune Shrine", "RF/KitsuneStatuePray", tostring(response))
        return true
    end
    local ok, response = pcall(function() return Core:Invoke("KitsuneStatuePray") end)
    if not ok then
        expeditionError("KitsuneStatuePray", response)
        return false
    end
    Expedition.Counters.ShrinePrayers += 1
    expeditionRecord("Kitsune Shrine", "KitsuneStatuePray", tostring(response))
    return true
end

local function expeditionTradeEmbers()
    if not Config.KitsuneAutoTrade then return false end
    if not Expedition.KitsuneIsland then return false end
    local count = expeditionGetMaterialCount("Azure Ember")
    if count < Config.KitsuneEmberGoal then return false end
    local shrine = Expedition.KitsuneShrine or expeditionFindKitsuneShrine(Expedition.KitsuneIsland)
    if not shrine then return false end
    local root = expeditionPlayerRoot()
    if not root then return false end
    local distance = expeditionDistance(root.Position, shrine.Position)
    if distance > 18 then
        if not Core.Jobs["ExpeditionKitsuneShrine"] then
            expeditionStartMove("ExpeditionKitsuneShrine", function()
                return expeditionFindKitsuneShrine(expeditionFindKitsuneIsland())
            end, 8)
        end
        return false
    end
    local now = expeditionNow()
    if now - Expedition.LastPrayer < Config.KitsunePrayerCooldown then return false end
    Expedition.LastPrayer = now
    local remote = Core:FindRemote("RF/KitsuneStatuePray")
    if not remote or not remote:IsA("RemoteFunction") then
        expeditionError("Kitsune trade", "RF/KitsuneStatuePray missing")
        return false
    end
    local ok, response = pcall(function() return remote:InvokeServer() end)
    if not ok then
        expeditionError("Kitsune trade", response)
        return false
    end
    Expedition.Counters.ShrinePrayers += 1
    expeditionRecord("Kitsune Trade", "Azure Ember", tostring(response))
    expeditionNotify("KitsuneTrade", "Kitsune Shrine", "Trade request sent with " .. tostring(count) .. " Azure Ember.", 10)
    return true
end

local function expeditionFindDragonEggPrompt(island)
    if not island then return nil end
    local core = island:FindFirstChild("Core", true)
    local eggs = core and core:FindFirstChild("SpawnedDragonEggs", true)
    if not eggs then return nil end
    for _, object in ipairs(eggs:GetDescendants()) do
        if object:IsA("ProximityPrompt") and object.Enabled then
            return object
        end
    end
    return nil
end

local function expeditionFindDinosaurBones()
    local result = {}
    local seen = {}
    for _, object in ipairs(Workspace:GetChildren()) do
        if object.Name == "DinoBone" and not seen[object] then
            seen[object] = true
            if object:IsA("BasePart") then
                table.insert(result, object)
            elseif object:IsA("Model") then
                local part = object.PrimaryPart or object:FindFirstChildWhichIsA("BasePart", true)
                if part then table.insert(result, part) end
            end
        end
    end
    local island = Expedition.PrehistoricIsland
    if island then
        for _, object in ipairs(island:GetDescendants()) do
            if object.Name == "DinoBone" and not seen[object] then
                seen[object] = true
                if object:IsA("BasePart") then
                    table.insert(result, object)
                elseif object:IsA("Model") then
                    local part = object.PrimaryPart or object:FindFirstChildWhichIsA("BasePart", true)
                    if part then table.insert(result, part) end
                end
            end
        end
    end
    return result
end

local function expeditionCollectDragonEgg()
    if not Config.PrehistoricAutoEgg then return false end
    if not Expedition.PrehistoricIsland then return false end
    local prompt = expeditionFindDragonEggPrompt(Expedition.PrehistoricIsland)
    if not prompt then return false end
    local part = prompt.Parent
    while part and not part:IsA("BasePart") do part = part.Parent end
    if not part then return false end
    local root = expeditionPlayerRoot()
    if not root then return false end
    local distance = expeditionDistance(root.Position, part.Position)
    if distance > Config.PrehistoricPromptDistance then
        if not Core.Jobs["ExpeditionDragonEgg"] then
            expeditionStartMove("ExpeditionDragonEgg", function()
                local island = expeditionFindPrehistoricIsland()
                local eggPrompt = expeditionFindDragonEggPrompt(island)
                if not eggPrompt then return nil end
                local parent = eggPrompt.Parent
                while parent and not parent:IsA("BasePart") do parent = parent.Parent end
                return parent
            end, 5)
        end
        return false
    end
    local last = Expedition.ObjectCooldowns[prompt] or 0
    if expeditionNow() - last < 8 then return false end
    Expedition.ObjectCooldowns[prompt] = expeditionNow()
    local eggBefore = expeditionGetMaterialCount("Dragon Egg", true)
    local eggReadable = Expedition.InventoryReadable["Dragon Egg"] == true
    local fruitsBefore = expeditionSnapshotPhysicalFruits()
    local activated = expeditionActivatePrompt(prompt, "Dragon Egg")
    if activated then
        expeditionBeginLootAudit("Dragon Egg", prompt, "Prehistoric Island", eggBefore, eggReadable, fruitsBefore)
        expeditionRecord("Prehistoric Loot", "Dragon Egg", "Prompt activated; material or physical fruit confirmation pending")
    end
    return activated
end

local function expeditionCollectBone()
    if not Config.PrehistoricAutoBones then return false end
    if not Expedition.PrehistoricIsland then return false end
    local bones = expeditionFindDinosaurBones()
    local root = expeditionPlayerRoot()
    if not root or #bones == 0 then return false end
    local best
    local bestDistance = math.huge
    for _, bone in ipairs(bones) do
        if expeditionIsAlive(bone) and expeditionNow() >= (Expedition.ObjectCooldowns[bone] or 0) then
            local distance = expeditionDistance(root.Position, bone.Position)
            if distance < bestDistance then
                best = bone
                bestDistance = distance
            end
        end
    end
    if not best then return false end
    expeditionStartCollectibleTouch("ExpeditionDinosaurBone", best, "Dinosaur Bones", "Prehistoric Island", 0.5)
    return true
end

local function expeditionScanPrehistoric()
    if not Config.PrehistoricMonitor then return end
    local now = expeditionNow()
    if now - Expedition.LastPrehistoricScan < 1 then return end
    Expedition.LastPrehistoricScan = now
    Expedition.PrehistoricIsland = expeditionFindPrehistoricIsland()
    local island = Expedition.PrehistoricIsland
    if island then
        local core = island:FindFirstChild("Core", true)
        local eggFolder = core and core:FindFirstChild("SpawnedDragonEggs", true)
        local prompt = expeditionFindDragonEggPrompt(island)
        Expedition.DragonEggPrompts = {}
        if eggFolder then
            for _, object in ipairs(eggFolder:GetDescendants()) do
                if object:IsA("ProximityPrompt") then
                    table.insert(Expedition.DragonEggPrompts, object)
                end
            end
        end
        Expedition.BoneParts = expeditionFindDinosaurBones()
        if prompt then
            expeditionNotify("DragonEggAvailable", "Prehistoric Island", "Dragon Egg prompt detected.", 20)
        end
    else
        Expedition.DragonEggPrompts = {}
        Expedition.BoneParts = {}
    end
end

local function expeditionPrehistoricVentIsActive(vent)
    if not vent then return false end
    local vfx = expeditionFind(vent, {"VFXLayer"}, true)
    local specs = vfx and vfx:FindFirstChild("Specs")
    if specs then
        local ok, enabled = pcall(function() return specs.Enabled end)
        if ok and enabled then return true end
    end
    local at0 = vfx and vfx:FindFirstChild("At0")
    local glow = at0 and at0:FindFirstChild("Glow")
    if glow then
        local ok, enabled = pcall(function() return glow.Enabled end)
        if ok and enabled then return true end
    end
    local beam = expeditionFind(vent, {"At1Beam"}, true)
    if beam then
        local ok, enabled = pcall(function() return beam.Enabled end)
        if ok and enabled then return true end
    end
    local rock = expeditionFind(vent, {"volcanorock"}, true)
    if rock and rock:IsA("BasePart") then
        local color = rock.Color
        if math.abs(color.R * 255 - 185) < 1.5
            and math.abs(color.G * 255 - 53) < 1.5
            and math.abs(color.B * 255 - 56.5) < 1.5 then
            return true
        end
    end
    return false
end

local function expeditionGetPrehistoricRelic(island)
    local core = island and expeditionFind(island, {"Core"}, true)
    local relic = core and expeditionFind(core, {"PrehistoricRelic"}, true)
    if not relic then return nil, nil, nil end
    local health, maximum
    local humanoid = relic:FindFirstChildOfClass("Humanoid")
    if humanoid then health, maximum = humanoid.Health, humanoid.MaxHealth end
    local healthValue = expeditionFind(relic, {"Health", "CurrentHealth"}, true)
    local maxValue = expeditionFind(relic, {"MaxHealth", "MaximumHealth"}, true)
    if not health and healthValue and healthValue:IsA("ValueBase") then health = tonumber(healthValue.Value) end
    if not maximum and maxValue and maxValue:IsA("ValueBase") then maximum = tonumber(maxValue.Value) end
    health = health or tonumber(relic:GetAttribute("Health"))
    maximum = maximum or tonumber(relic:GetAttribute("MaxHealth"))
    return relic, health, maximum
end

local function expeditionParsePercentText(value)
    local text = tostring(value or "")
    local percent = text:match("([%d%.]+)%s*%%")
    if percent then return math.clamp(tonumber(percent) or 0, 0, 100) end
    local current, maximum = text:match("([%d,%.]+)%s*/%s*([%d,%.]+)")
    if current and maximum then
        current = tonumber((current:gsub(",", "")))
        maximum = tonumber((maximum:gsub(",", "")))
        if current and maximum and maximum > 0 then
            return math.clamp(current / maximum * 100, 0, 100)
        end
    end
    local number = tonumber(text:match("([%d%.]+)"))
    if number and number >= 0 and number <= 100 then return number end
    return nil
end

local function expeditionValuePercent(value, maximum)
    value, maximum = tonumber(value), tonumber(maximum)
    if not value then return nil end
    if maximum and maximum > 0 then return math.clamp(value / maximum * 100, 0, 100) end
    if value >= 0 and value <= 1 then return value * 100 end
    if value >= 0 and value <= 100 then return value end
    return nil
end

local function expeditionAttributePercent(instance, words)
    if not instance then return nil end
    local ok, attributes = pcall(function() return instance:GetAttributes() end)
    if not ok or type(attributes) ~= "table" then return nil end
    for name, value in pairs(attributes) do
        local lower = string.lower(tostring(name))
        if type(value) == "number" and not lower:find("max", 1, true) then
            for _, word in ipairs(words) do
                if lower:find(word, 1, true) then
                    local maximum
                    for maxName, maxValue in pairs(attributes) do
                        if type(maxValue) == "number" and string.lower(tostring(maxName)):find("max", 1, true) then
                            maximum = maxValue
                            break
                        end
                    end
                    local percent = expeditionValuePercent(value, maximum)
                    if percent then return percent, instance.Name .. " attribute " .. tostring(name) end
                end
            end
        end
    end
    return nil
end

local function expeditionFindMeterText(root, words, cacheKey)
    local cache = Expedition.Prehistoric.GuiHits
    local cached = cache[cacheKey]
    if cached and cached.Parent then
        local value = expeditionParsePercentText(cached.Text)
        if value then return value, "text " .. cached:GetFullName() end
    end
    if not root then return nil end
    for _, item in ipairs(root:GetDescendants()) do
        if item:IsA("TextLabel") or item:IsA("TextButton") then
            local combined = string.lower(tostring(item.Text) .. " " .. item.Name .. " "
                .. tostring(item.Parent and item.Parent.Name or ""))
            for _, word in ipairs(words) do
                if combined:find(word, 1, true) then
                    local value = expeditionParsePercentText(item.Text)
                    if value then
                        cache[cacheKey] = item
                        return value, "text " .. item:GetFullName()
                    end
                end
            end
        end
    end
    return nil
end

local function expeditionGetPrehistoricMeters(island, relic, health, maximum)
    local relicPercent, relicSource
    if health and maximum and maximum > 0 then
        relicPercent = expeditionValuePercent(health, maximum)
        relicSource = "PrehistoricRelic Humanoid"
    end
    if not relicPercent then
        local candidates = {}
        local core = island and expeditionFind(island, {"Core"}, true)
        if relic then table.insert(candidates, relic) end
        if core then table.insert(candidates, core) end
        if island then table.insert(candidates, island) end
        for _, instance in ipairs(candidates) do
            local value, source = expeditionAttributePercent(instance, {"relic"})
            if value then relicPercent, relicSource = value, source break end
        end
    end
    if not relicPercent then
        local value, source = expeditionAttributePercent(relic, {"health", "hp"})
        if value then relicPercent, relicSource = value, source end
    end
    if not relicPercent and relic then
        for _, item in ipairs(relic:GetDescendants()) do
            if (item:IsA("NumberValue") or item:IsA("IntValue"))
                and (string.lower(item.Name):find("health", 1, true) or string.lower(item.Name) == "hp") then
                local maxValue = item.Parent and (item.Parent:FindFirstChild("MaxHealth") or item.Parent:FindFirstChild("Max"))
                local value = expeditionValuePercent(item.Value, maxValue and maxValue.Value)
                if value then relicPercent, relicSource = value, "value " .. item:GetFullName() break end
            end
        end
    end
    local playerGui = player:FindFirstChildOfClass("PlayerGui")
    if not relicPercent then
        local value, source = expeditionFindMeterText(relic, {""}, "RelicBoard")
        if value then relicPercent, relicSource = value, source end
    end
    if not relicPercent then
        local value, source = expeditionFindMeterText(playerGui, {"relic"}, "Relic")
        if value then relicPercent, relicSource = value, source end
    end
    local pressurePercent, pressureSource
    local pressureCandidates = {}
    local pressureCore = island and expeditionFind(island, {"Core"}, true)
    if island then table.insert(pressureCandidates, island) end
    if pressureCore then table.insert(pressureCandidates, pressureCore) end
    for _, instance in ipairs(pressureCandidates) do
        local value, source = expeditionAttributePercent(instance, {"pressure", "heat", "erupt"})
        if value then pressurePercent, pressureSource = value, source break end
    end
    if not pressurePercent then
        local core = island and expeditionFind(island, {"Core"}, true)
        for _, item in ipairs(core and core:GetChildren() or {}) do
            if (item:IsA("NumberValue") or item:IsA("IntValue"))
                and string.lower(item.Name):find("pressure", 1, true) then
                pressurePercent = expeditionValuePercent(item.Value)
                if pressurePercent then pressureSource = "value " .. item:GetFullName() break end
            end
        end
    end
    if not pressurePercent then
        local value, source = expeditionFindMeterText(playerGui, {"pressure", "heat", "erupt"}, "Pressure")
        if value then pressurePercent, pressureSource = value, source end
    end
    return relicPercent, relicSource, pressurePercent, pressureSource
end

local function expeditionGetPrehistoricGolems()
    local folder = Workspace:FindFirstChild("Enemies")
    local result = {}
    for _, model in ipairs(folder and folder:GetChildren() or {}) do
        if model:IsA("Model") and string.lower(model.Name):find("lava golem", 1, true) then
            local humanoid = model:FindFirstChildOfClass("Humanoid")
            if not humanoid or humanoid.Health > 0 then table.insert(result, model) end
        end
    end
    return result
end

local function expeditionGetPrehistoricVentSnapshot(island)
    local core = island and expeditionFind(island, {"Core"}, true)
    local folder = core and expeditionFind(core, {"VolcanoRocks"}, true)
    local snapshot = {}
    for _, vent in ipairs(folder and folder:GetChildren() or {}) do
        local position = expeditionPosition(vent)
        if not position then
            local part = vent:IsA("BasePart") and vent or vent:FindFirstChildWhichIsA("BasePart", true)
            position = part and part.Position or nil
        end
        if position then
            table.insert(snapshot, {
                Object = vent,
                Name = vent.Name,
                Position = position,
                Active = expeditionPrehistoricVentIsActive(vent)
            })
        end
    end
    return snapshot
end

local function expeditionScanPrehistoricEvent()
    local now = expeditionNow()
    local data = Expedition.Prehistoric
    if now - (data.LastScan or 0) < Config.ExpeditionPrehistoricScanInterval then return data end
    data.LastScan = now
    local island = expeditionFindPrehistoricIsland()
    if not island then
        data.Phase = "Searching Island"
        data.Active = false
        data.ActiveVents = 0
        data.TotalVents = 0
        data.LivingGolems = 0
        data.FreeGolems = 0
        data.Vents = {}
        data.Golems = {}
        data.Relic = nil
        data.RelicHealth = nil
        data.RelicMaxHealth = nil
        data.RelicPercent = nil
        data.PressurePercent = nil
        data.RelicMeterSource = nil
        data.PressureMeterSource = nil
        data.ContainedGolems = 0
        data.GolemCagePosition = nil
        data.WasActive = false
        data.Participant = false
        data.LastReason = "Prehistoric Island is not streamed"
        return data
    end
    local core = expeditionFind(island, {"Core"}, true)
    local relic, relicHealth, relicMax = expeditionGetPrehistoricRelic(island)
    local relicPercent, relicSource, pressurePercent, pressureSource =
        expeditionGetPrehistoricMeters(island, relic, relicHealth, relicMax)
    local active = island:GetAttribute("IsMinigameActive") == true
        or (core and core:GetAttribute("IsMinigameActive") == true)
        or (relic and relic:GetAttribute("IsMinigameActive") == true)
    local participant = player:GetAttribute("PrehistoricIslandParticipant") == true
    if active and not data.WasActive then
        Expedition.Counters.PrehistoricStarts += 1
        expeditionRecord("Prehistoric Event", "Started", "IsMinigameActive became true")
    elseif not active and data.WasActive then
        Expedition.Counters.PrehistoricCompletions += 1
        expeditionRecord("Prehistoric Event", "Ended", "IsMinigameActive became false")
    end
    data.WasActive = active == true
    data.Participant = participant
    local vents = expeditionGetPrehistoricVentSnapshot(island)
    local activeVents = 0
    for _, vent in ipairs(vents) do
        if vent.Active then activeVents += 1 end
    end
    local golems = expeditionGetPrehistoricGolems()
    local freeGolems = 0
    local heldMemory = data.GolemMemory or {}
    for _, golem in ipairs(golems) do
        if not heldMemory[golem] then freeGolems += 1 end
    end
    local egg = expeditionFindDragonEggPrompt(island)
    local bones = expeditionFindDinosaurBones()
    local activation = core and expeditionFind(core, {"ActivationPrompt"}, true)
    local startPrompt = activation and (activation:IsA("ProximityPrompt")
        and activation or activation:FindFirstChildWhichIsA("ProximityPrompt", true))
    local startPart = startPrompt and startPrompt.Parent
    while startPart and not startPart:IsA("BasePart") do startPart = startPart.Parent end
    local startPosition = startPart and startPart.Position or expeditionPosition(activation)
    local phase, reason
    if active then
        local pressing = activeVents > 0 and pressurePercent ~= nil
            and pressurePercent >= Config.PrehistoricPressureMax
            and (relicPercent == nil or relicPercent >= Config.PrehistoricRelicMin)
        if freeGolems > 0 and not pressing then
            phase, reason = "Defeat Lava Golems", tostring(freeGolems) .. " free golem(s) can reach the relic"
        elseif activeVents > 0 then
            phase, reason = "Close Vents", tostring(activeVents) .. " active vent(s)"
        elseif #golems > 0 then
            phase, reason = "Defeat Lava Golems", tostring(#golems) .. " living golem(s)"
        elseif egg or #bones > 0 then
            phase, reason = "Collect Loot", tostring(#bones) .. " bone(s), egg " .. tostring(egg ~= nil)
        else
            phase, reason = "Event Stabilizing", "No active vent, golem or visible loot"
        end
    elseif participant and (egg or #bones > 0) then
        phase, reason = "Collect Loot", "Event ended; reward objects are available"
    elseif participant then
        phase, reason = "Event Complete", "Participant flag remains active; waiting for reward objects"
    elseif startPrompt and startPrompt.Enabled then
        phase, reason = "Ready to Start", "Relic activation prompt is available"
    else
        phase, reason = "Waiting for Event", "Island found; activation prompt unavailable"
    end
    data.Active = active == true
    data.Participant = participant
    data.Phase = phase
    data.ActiveVents = activeVents
    data.TotalVents = #vents
    data.LivingGolems = #golems
    data.FreeGolems = freeGolems
    data.Relic = relic
    data.RelicHealth = relicHealth
    data.RelicMaxHealth = relicMax
    data.RelicPercent = relicPercent
    data.PressurePercent = pressurePercent
    data.RelicMeterSource = relicSource
    data.PressureMeterSource = pressureSource
    data.StartPrompt = startPrompt
    data.Vents = vents
    data.Golems = golems
    data.LastReason = reason
    if data.LastPhase ~= phase then
        expeditionRecord("Prehistoric Phase", phase, reason)
        data.LastPhase = phase
        expeditionNotify("PrehistoricPhase_" .. phase, "Prehistoric Event", phase .. ": " .. reason, 10)
    end
    if Config.ExpeditionAutoStartPrehistoric and not active and startPrompt and startPrompt.Enabled
        and startPosition and now - (data.LastStartAttempt or 0) >= 8 then
        local root = expeditionPlayerRoot()
        local distance = root and expeditionDistance(root.Position, startPosition) or math.huge
        if distance <= Config.ExpeditionPrehistoricStartDistance then
            data.LastStartAttempt = now
            local started = expeditionActivatePrompt(startPrompt, "Prehistoric Relic")
            if started then
                expeditionRecord("Prehistoric Event", "Relic activation", "Start prompt activated")
                data.LastReason = "Activation prompt pressed; waiting for server state"
            end
        elseif not Core.Jobs["ExpeditionPrehistoricRelic"] then
            expeditionStartMove("ExpeditionPrehistoricRelic", function()
                local currentIsland = expeditionFindPrehistoricIsland()
                local currentCore = currentIsland and expeditionFind(currentIsland, {"Core"}, true)
                local currentActivation = currentCore and expeditionFind(currentCore, {"ActivationPrompt"}, true)
                local currentPrompt = currentActivation and (currentActivation:IsA("ProximityPrompt")
                    and currentActivation or currentActivation:FindFirstChildWhichIsA("ProximityPrompt", true))
                local currentPart = currentPrompt and currentPrompt.Parent
                while currentPart and not currentPart:IsA("BasePart") do currentPart = currentPart.Parent end
                return currentPart or currentActivation
            end, 4)
        end
    end
    return data
end

local function expeditionGetPrehistoricEventReport()
    local data = expeditionScanPrehistoricEvent()
    local health, maximum = data.RelicHealth, data.RelicMaxHealth
    local percent = health and maximum and maximum > 0 and math.floor(health / maximum * 100) or nil
    local lines = {
        "Phase: " .. tostring(data.Phase),
        "Reason: " .. tostring(data.LastReason),
        "Event active: " .. tostring(data.Active),
        "Active vents: " .. tostring(data.ActiveVents) .. " / " .. tostring(data.TotalVents),
        "Vents closed this session: " .. tostring(Expedition.Counters.VentsClosed or 0),
        "Prehistoric starts: " .. tostring(Expedition.Counters.PrehistoricStarts or 0),
        "Prehistoric completions: " .. tostring(Expedition.Counters.PrehistoricCompletions or 0),
        "Living Lava Golems: " .. tostring(data.LivingGolems),
        "Free Lava Golems: " .. tostring(data.FreeGolems or 0),
        "Relic percent: " .. tostring(data.RelicPercent and (math.floor(data.RelicPercent) .. "%") or "Unknown"),
        "Pressure percent: " .. tostring(data.PressurePercent and (math.floor(data.PressurePercent) .. "%") or "Unknown"),
        "Relic meter source: " .. tostring(data.RelicMeterSource or "Unknown"),
        "Pressure meter source: " .. tostring(data.PressureMeterSource or "Unknown"),
        "Contained Golems: " .. tostring(data.ContainedGolems or 0),
        "Golem cage position: " .. tostring(data.GolemCagePosition),
        "Relic health: " .. tostring(health or "Unknown") .. " / " .. tostring(maximum or "Unknown"),
        "Relic health percent: " .. tostring(data.RelicPercent and (math.floor(data.RelicPercent) .. "%") or (percent and (percent .. "%") or "Unknown")),
        "Pressure percent: " .. tostring(data.PressurePercent and (math.floor(data.PressurePercent) .. "%") or "Unknown"),
        "Participant: " .. tostring(player:GetAttribute("PrehistoricIslandParticipant")),
        "Dragon Egg prompt: " .. tostring(expeditionFindDragonEggPrompt(Expedition.PrehistoricIsland) ~= nil),
        "Visible Dinosaur Bones: " .. tostring(#expeditionFindDinosaurBones()),
        "Auto search: " .. tostring(Config.ExpeditionAutoSearchPrehistoric),
        "Auto start: " .. tostring(Config.ExpeditionAutoStartPrehistoric),
        "Auto egg: " .. tostring(Config.PrehistoricAutoEgg),
        "Auto bones: " .. tostring(Config.PrehistoricAutoBones)
    }
    for _, vent in ipairs(data.Vents or {}) do
        table.insert(lines, vent.Name .. " | Active: " .. tostring(vent.Active) .. " | " .. tostring(vent.Position))
    end
    return table.concat(lines, "\n")
end

local function expeditionGetLeviathanModels()
    local folder = Workspace:FindFirstChild("SeaBeasts")
    local result = {}
    if not folder then return result end
    for _, model in ipairs(folder:GetChildren()) do
        if model:IsA("Model") and string.lower(model.Name):find("leviathan", 1, true) then
            table.insert(result, model)
        end
    end
    return result
end

local function expeditionPartHealth(part)
    if not part then return nil end
    local health = part:FindFirstChild("Health")
    if health and (health:IsA("NumberValue") or health:IsA("IntValue")) then
        return health.Value
    end
    local attribute = part:GetAttribute("Health")
    if type(attribute) == "number" then return attribute end
    return nil
end

local function expeditionHealthEnabled(part)
    if not part then return false end
    local value = part:GetAttribute("HealthEnabled")
    if value == nil then
        local child = part:FindFirstChild("HealthEnabled")
        if child and child:IsA("BoolValue") then value = child.Value end
    end
    return value == true
end

local function expeditionGetLeviathanParts(model)
    local result = {}
    if not model then return result end
    for _, object in ipairs(model:GetDescendants()) do
        if object:IsA("Model") then
            local name = string.lower(object.Name)
            local relevant = name:find("segment", 1, true)
                or name:find("tail", 1, true)
                or name == "leviathan"
            if relevant then
                local root = object:FindFirstChild("HumanoidRootPart")
                    or object:FindFirstChild("Head")
                    or object.PrimaryPart
                    or object:FindFirstChildWhichIsA("BasePart", true)
                if root then
                    table.insert(result, {
                        Model = object,
                        Root = root,
                        Name = object.Name,
                        Health = healthOf(object),
                        HealthEnabled = expeditionHealthEnabled(object),
                        Distance = expeditionDistance(root.Position, expeditionPlayerPosition())
                    })
                end
            end
        end
    end
    table.sort(result, function(a, b)
        local aEnabled = a.HealthEnabled and 0 or 1
        local bEnabled = b.HealthEnabled and 0 or 1
        if aEnabled ~= bEnabled then return aEnabled < bEnabled end
        local aHealth = a.Health or math.huge
        local bHealth = b.Health or math.huge
        if aHealth ~= bHealth then return aHealth < bHealth end
        return a.Distance < b.Distance
    end)
    return result
end

local function expeditionGetLeviathanReport()
    local models = expeditionGetLeviathanModels()
    if #models == 0 then return "No Leviathan model in Workspace.SeaBeasts" end
    local output = {}
    for _, model in ipairs(models) do
        local parts = expeditionGetLeviathanParts(model)
        table.insert(output, model.Name .. " | HP: " .. tostring(healthOf(model) or "N/A"))
        for _, part in ipairs(parts) do
            table.insert(output, string.format("  %s | HP %s | Enabled %s | %d studs",
                part.Name,
                tostring(part.Health or "N/A"),
                tostring(part.HealthEnabled),
                math.floor(part.Distance)))
        end
    end
    return table.concat(output, "\n")
end

local LeviathanHunt

local function expeditionGetLeviathanPriorityPart(modelFilter)
    local tracked = LeviathanHunt and LeviathanHunt.BestSegment
    if tracked and tracked.Root and tracked.Root.Parent
        and tracked.HealthEnabled and tracked.Alive ~= false
        and (not modelFilter or tracked.Root:IsDescendantOf(modelFilter)) then
        return tracked
    end
    local models = modelFilter and {modelFilter} or expeditionGetLeviathanModels()
    local selected
    local selectedDistance = math.huge
    for _, model in ipairs(models) do
        for _, part in ipairs(expeditionGetLeviathanParts(model)) do
            if part.HealthEnabled and part.Health and part.Health > 0
                and part.Root and part.Root.Parent and part.Distance < selectedDistance then
                selected = part
                selectedDistance = part.Distance
            end
        end
    end
    return selected
end

local function expeditionLockLeviathan()
    local target
    for _, candidate in ipairs(State.Targets) do
        if candidate.Kind == "Leviathan" then target = candidate break end
    end
    if not target then
        local model = expeditionGetLeviathanModels()[1]
        if model then
            local position = Core:GetSeaEventSpot(model)
            if position then
                target = {
                    Model = model,
                    Kind = "Leviathan",
                    Position = position,
                    Root = Core:GetSeaEventRoot(model),
                    Distance = expeditionDistance(position, expeditionPlayerPosition()),
                    Health = healthOf(model)
                }
            end
        end
    end
    if not target then
        GodLib:NotifyInfo("Leviathan", "No active Leviathan target found.", 5)
        return false
    end
    State.Target = target
    intelLockTarget(target, "expedition-leviathan")
    GodLib:NotifySuccess("Leviathan", "Leviathan locked as current target.", 5)
    return true
end

local function expeditionRunLeviathanSegmentAssist()
    if not Config.LeviathanSegmentAssist then return false end
    local now = expeditionNow()
    if now - Expedition.LastSegmentPick < Config.LeviathanSegmentPickInterval then return false end
    local current = State.Target
    local preferredModel = current and current.Kind == "Leviathan" and current.Model or nil
    local segment = expeditionGetLeviathanPriorityPart(preferredModel)
    if not segment or not segment.Root or not segment.Root.Parent then return false end
    local leviathanModel
    for _, candidate in ipairs(expeditionGetLeviathanModels()) do
        if segment.Root:IsDescendantOf(candidate) then
            leviathanModel = candidate
            break
        end
    end
    if not leviathanModel or not expeditionIsAlive(leviathanModel) then return false end
    Expedition.LastSegmentPick = now
    local position = segment.Root.Position
    local target = {
        Model = leviathanModel,
        Kind = "Leviathan",
        Root = segment.Root,
        Position = position,
        Distance = expeditionDistance(position, expeditionPlayerPosition()),
        Health = healthOf(leviathanModel),
        Segment = segment
    }
    State.Target = target
    intelLockTarget(target, "leviathan-segment-assist")
    expeditionRecord("Leviathan Segment", segment.Name, "Shared hunt/combat focus selected")
    return true
end

local function expeditionGetFrozenReport()
    local frozen = expeditionGetIslandRecord("frozen")
    local gate = expeditionFindFrozenGate()
    local heart = expeditionFindFrozenHeartObject()
    local models = expeditionGetLeviathanModels()
    local lines = {
        "Frozen Dimension: " .. tostring(frozen.Up),
        "Gate: " .. tostring(gate ~= nil),
        "Frozen Heart: " .. tostring(heart ~= nil),
        "Leviathan models: " .. tostring(#models),
        "Spy: " .. tostring(Expedition.SpyText),
        "Spy code: " .. tostring(Expedition.SpyCode or "N/A")
    }
    local age = expeditionGetIslandAge("frozen")
    if age then table.insert(lines, "Seen for: " .. tostring(math.floor(age)) .. "s") end
    return table.concat(lines, "\n")
end

local function expeditionGetKitsuneReport()
    expeditionScanEmbers()
    local root = expeditionPlayerRoot()
    local nearest = Expedition.NearestEmber
    local count = expeditionGetMaterialCount("Azure Ember")
    local lines = {
        "Kitsune Island: " .. tostring(Expedition.KitsuneIsland ~= nil),
        "Shrine: " .. tostring(Expedition.KitsuneShrine ~= nil),
        "Ember objects: " .. tostring(#Expedition.EmberParts),
        "Azure Ember inventory: " .. tostring(count),
        "Confirmed Azure Ember pickups: " .. tostring(Expedition.Counters.EmbersConfirmed),
        "Nearest Ember: " .. tostring(nearest and nearest.Part.Name or "None"),
        "Nearest distance: " .. tostring(nearest and math.floor(nearest.Distance) or "N/A"),
        "Auto collect: " .. tostring(Config.KitsuneAutoCollect),
        "Auto shrine: " .. tostring(Config.KitsuneAutoShrine),
        "Auto trade: " .. tostring(Config.KitsuneAutoTrade)
    }
    return table.concat(lines, "\n")
end

local function expeditionGetPrehistoricReport()
    local island = Expedition.PrehistoricIsland
    local egg = island and expeditionFindDragonEggPrompt(island)
    local bones = island and expeditionFindDinosaurBones() or {}
    local participant = player:GetAttribute("PrehistoricIslandParticipant")
    return table.concat({
        "Prehistoric / Historic Island: " .. tostring(island ~= nil),
        "Participant: " .. tostring(participant),
        "Event phase: " .. tostring(Expedition.Prehistoric.Phase),
        "Event active: " .. tostring(Expedition.Prehistoric.Active),
        "Active vents: " .. tostring(Expedition.Prehistoric.ActiveVents) .. " / " .. tostring(Expedition.Prehistoric.TotalVents),
        "Living Lava Golems: " .. tostring(Expedition.Prehistoric.LivingGolems),
        "Dragon Egg prompt: " .. tostring(egg ~= nil),
        "Dinosaur Bones visible: " .. tostring(#bones),
        "Eggs confirmed: " .. tostring(Expedition.Counters.EggsConfirmed),
        "Bones confirmed: " .. tostring(Expedition.Counters.BonesConfirmed),
        "Auto Egg: " .. tostring(Config.PrehistoricAutoEgg),
        "Auto Bones: " .. tostring(Config.PrehistoricAutoBones),
        "Auto Start: " .. tostring(Config.ExpeditionAutoStartPrehistoric)
    }, "\n")
end

local function expeditionGetEventLogReport()
    local output = {}
    for _, item in ipairs(expeditionGetRecentEvents(18)) do
        table.insert(output, string.format("[%s] %s: %s",
            os.date("%H:%M:%S", item.Time),
            item.Category,
            item.Name .. " - " .. item.Detail))
    end
    return #output > 0 and table.concat(output, "\n") or "No expedition events recorded"
end

local function expeditionGetCountersReport()
    local output = {}
    for key, value in pairs(Expedition.Counters) do
        table.insert(output, tostring(key) .. ": " .. tostring(value))
    end
    table.sort(output)
    return table.concat(output, "\n")
end

local function expeditionGetStatusReport()
    local root = expeditionPlayerRoot()
    local boat = Core:FindPlayerBoat()
    local target = getCurrentTarget()
    local lines = {
        "Sea: " .. tostring(expeditionSeaNumber() or "Unknown"),
        "Third Sea: " .. tostring(expeditionIsThirdSea()),
        "Player position: " .. tostring(root and tostring(root.Position) or "Unavailable"),
        "Boat: " .. tostring(boat and boat.Name or "None"),
        "Target: " .. tostring(target and target.Model and target.Model.Name or "None"),
        "Target kind: " .. tostring(target and target.Kind or "None"),
        "Frozen Dimension: " .. tostring(Expedition.Frozen),
        "Kitsune Island: " .. tostring(Expedition.KitsuneIsland ~= nil),
        "Prehistoric Island: " .. tostring(Expedition.PrehistoricIsland ~= nil),
        "Last action: " .. tostring(Expedition.LastAction),
        "Last error: " .. tostring(Expedition.LastError or "None")
    }
    return table.concat(lines, "\n")
end

local function expeditionForceRefresh()
    Expedition.LastIslandScan = 0
    Expedition.LastEmberScan = 0
    Expedition.LastPrehistoricScan = 0
    Expedition.LastMaterialQuery = 0
    expeditionScanIslands()
    expeditionScanPrehistoric()
    expeditionScanEmbers()
    expeditionQuerySpy(true)
    expeditionRecord("Manual Refresh", "Expedition", "Manual refresh requested")
    GodLib:NotifySuccess("Expedition", "World scan refreshed.", 4)
end

local function expeditionStopAll()
    expeditionStopAllJobs()
    Config.FrozenAutoApproach = false
    Config.FrozenAutoOpenGate = false
    Config.KitsuneAutoCollect = false
    Config.KitsuneAutoShrine = false
    Config.KitsuneAutoTrade = false
    Config.PrehistoricAutoEgg = false
    Config.PrehistoricAutoBones = false
    Config.PrehistoricAutoGolemCombat = false
    Config.PrehistoricAutoCloseVents = false
    Config.PrehistoricGolemContainment = false
    Config.ExpeditionAutoStartPrehistoric = false
    Config.ExpeditionAutoSearchPrehistoric = false
    Config.ExpeditionAutoSearchKitsune = false
    if Expedition.PreviousSeaZone then
        Config.SeaEventEngineZone = Expedition.PreviousSeaZone
        Expedition.PreviousSeaZone = nil
    end
    GodLib:NotifyInfo("Expedition", "All expedition automation stopped.", 4)
end

local function expeditionSetEnabled(value)
    Config.ExpeditionEnabled = value
    Expedition.Enabled = value
    if not value then expeditionStopAllJobs() end
end


LeviathanHunt = {
    Version = "1.0.0",
    Enabled = true,
    State = "Searching",
    StateReason = "Waiting for Leviathan intelligence",
    StateAt = expeditionNow(),
    LastScan = 0,
    LastAlert = 0,
    LastModel = nil,
    LastHealth = nil,
    LastHealthAt = 0,
    HealthTrend = "Unknown",
    HealthDelta = 0,
    BestSegment = nil,
    BestSegmentAt = 0,
    SegmentSnapshot = {},
    ModelSnapshot = {},
    History = {},
    HistoryLimit = 80,
    Counters = {
        Scans = 0,
        StateChanges = 0,
        ModelAppearances = 0,
        ModelDisappears = 0,
        SegmentChanges = 0,
        HealthSamples = 0,
        Alerts = 0,
        Locks = 0
    },
    Snapshot = {
        Frozen = false,
        Gate = false,
        Heart = false,
        SpyCode = nil,
        ModelCount = 0,
        ActiveSegments = 0,
        TotalSegments = 0,
        Boat = false,
        BoatHealth = nil,
        PlayerDistance = nil
    }
}

Config.LeviathanHuntIntel = true
Config.LeviathanHuntAlerts = true
Config.LeviathanHuntAutoLock = false
Config.LeviathanHuntSegmentTracking = true
Config.LeviathanHuntScanRate = 1
Config.LeviathanHuntAlertCooldown = 15
Config.LeviathanHuntSegmentLock = 3
Config.LeviathanHuntMaxLockDistance = 1800

function LeviathanHunt:Record(category, detail)
    local item = {
        Time = expeditionNow(),
        Category = tostring(category),
        Detail = tostring(detail)
    }
    table.insert(self.History, item)
    while #self.History > self.HistoryLimit do
        table.remove(self.History, 1)
    end
    Expedition.LastAction = item.Category .. ": " .. item.Detail
end

function LeviathanHunt:SetState(state, reason)
    reason = tostring(reason or "")
    if self.State == state then
        self.StateReason = reason
        return false
    end
    local previous = self.State
    self.State = state
    self.StateReason = reason
    self.StateAt = expeditionNow()
    self.Counters.StateChanges += 1
    self:Record("State", previous .. " -> " .. state .. " | " .. reason)
    return true
end

function LeviathanHunt:Alert(title, message)
    if not Config.LeviathanHuntAlerts then return false end
    local now = expeditionNow()
    if now - self.LastAlert < Config.LeviathanHuntAlertCooldown then return false end
    self.LastAlert = now
    self.Counters.Alerts += 1
    GodLib:NotifyInfo(title, message, 6)
    return true
end

function LeviathanHunt:GetRoot(model)
    if not model then return nil end
    return model:FindFirstChild("HumanoidRootPart")
        or model:FindFirstChild("Head")
        or model.PrimaryPart
        or model:FindFirstChildWhichIsA("BasePart", true)
end

function LeviathanHunt:GetModelHealth(model)
    if not model then return nil end
    local health = healthOf(model)
    if type(health) == "number" then return health end
    local humanoid = model:FindFirstChildOfClass("Humanoid")
    if humanoid then return humanoid.Health end
    return nil
end

function LeviathanHunt:GetNearestModel(models, playerPosition)
    local selected
    local selectedDistance = math.huge
    for _, model in ipairs(models) do
        local root = self:GetRoot(model)
        if root and root.Parent then
            local distance = expeditionDistance(root.Position, playerPosition)
            if distance < selectedDistance then
                selected = model
                selectedDistance = distance
            end
        end
    end
    return selected, selectedDistance
end

function LeviathanHunt:BuildSegmentSnapshot(model, playerPosition)
    local snapshot = {}
    local active = 0
    local parts = expeditionGetLeviathanParts(model)
    for _, item in ipairs(parts) do
        local root = item.Root
        if root and root.Parent then
            local distance = playerPosition and expeditionDistance(root.Position, playerPosition) or math.huge
            local health = item.Health
            local enabled = item.HealthEnabled == true
            if enabled then active += 1 end
            table.insert(snapshot, {
                Model = item.Model,
                Root = root,
                Name = item.Name,
                Health = health,
                HealthEnabled = enabled,
                Distance = distance,
                Alive = health == nil or health > 0
            })
        end
    end
    table.sort(snapshot, function(a, b)
        if a.HealthEnabled ~= b.HealthEnabled then return a.HealthEnabled end
        local aHealth = a.Health or math.huge
        local bHealth = b.Health or math.huge
        if aHealth ~= bHealth then return aHealth < bHealth end
        return a.Distance < b.Distance
    end)
    return snapshot, active, #snapshot
end

function LeviathanHunt:ChooseSegment(snapshot)
    local now = expeditionNow()
    local current = self.BestSegment
    if current and current.Root and current.Root.Parent and now - self.BestSegmentAt < Config.LeviathanHuntSegmentLock then
        for _, item in ipairs(snapshot) do
            if item.Root == current.Root and item.HealthEnabled and item.Alive then
                return item
            end
        end
    end
    local best
    local bestScore = math.huge
    for _, item in ipairs(snapshot) do
        if item.Root and item.Root.Parent and item.HealthEnabled and item.Alive then
            local score = item.Distance
            if item.Health then score += math.min(item.Health, 100000) * 0.001 end
            if score < bestScore then
                best = item
                bestScore = score
            end
        end
    end
    if best and (not current or current.Root ~= best.Root) then
        self.Counters.SegmentChanges += 1
        self:Record("Segment", "Priority changed to " .. best.Name)
    end
    if best then
        self.BestSegment = best
        self.BestSegmentAt = now
    elseif current and (not current.Root or not current.Root.Parent) then
        self.BestSegment = nil
    end
    return best
end

function LeviathanHunt:TrackHealth(model)
    local health = self:GetModelHealth(model)
    if health == nil then
        self.HealthTrend = "Unknown"
        return nil
    end
    local delta = self.LastHealth and health - self.LastHealth or 0
    self.HealthDelta = delta
    self.HealthTrend = delta < -0.01 and "Decreasing"
        or (delta > 0.01 and "Increasing" or "Stable")
    self.LastHealth = health
    self.LastHealthAt = expeditionNow()
    self.Counters.HealthSamples += 1
    return health
end

function LeviathanHunt:GetSpyStage()
    local code = Expedition.SpyCode
    if code == 5 then return "Leviathan reported" end
    if code == 4 then return "Spy stage 3" end
    if code == 3 then return "Spy stage 2" end
    if code == 2 then return "Spy stage 1" end
    if code == 1 then return "Spy cooldown" end
    return "No spy data"
end

function LeviathanHunt:Evaluate(snapshot)
    local modelCount = snapshot.ModelCount or 0
    if modelCount > 0 then
        if snapshot.ActiveSegments > 0 then
            return "Segment Combat", snapshot.ActiveSegments .. " active segment(s)"
        end
        return "Leviathan Detected", "Model found; no active segment reported"
    end
    if snapshot.Frozen and snapshot.Gate and not snapshot.Heart then
        return "Gate Phase", "Frozen Dimension and Leviathan Gate detected"
    end
    if snapshot.Frozen and snapshot.Heart then
        return "Frozen Heart", "Frozen Heart object detected"
    end
    if snapshot.Frozen then
        return "Frozen Dimension", "Frozen Dimension location detected"
    end
    if snapshot.SpyCode == 5 then
        return "Spy Confirmed", "Leviathan Spy reports that it is out there"
    end
    if snapshot.SpyCode and snapshot.SpyCode >= 2 then
        return "Spy Progress", self:GetSpyStage()
    end
    return "Searching", "No Leviathan encounter currently detected"
end

function LeviathanHunt:Scan(force)
    if not self.Enabled or not Config.LeviathanHuntIntel then return false end
    local now = expeditionNow()
    if not force and now - self.LastScan < Config.LeviathanHuntScanRate then return false end
    self.LastScan = now
    self.Counters.Scans += 1
    local root = expeditionPlayerRoot()
    local playerPosition = root and root.Position or nil
    local models = expeditionGetLeviathanModels()
    local model, distance = self:GetNearestModel(models, playerPosition)
    local gate = expeditionFindFrozenGate()
    local heart = expeditionFindFrozenHeartObject()
    local boat = Core:FindPlayerBoat()
    local boatHealth = boat and Core:GetBoatHealth(boat) or nil
    local frozen = Expedition.Frozen == true or expeditionFindFrozenLocation() ~= nil
    local segmentSnapshot, activeSegments, totalSegments = {}, 0, 0
    if model and Config.LeviathanHuntSegmentTracking then
        segmentSnapshot, activeSegments, totalSegments = self:BuildSegmentSnapshot(model, playerPosition)
    end
    local previousModel = self.LastModel
    if model ~= previousModel then
        if model then
            self.Counters.ModelAppearances += 1
            self:Record("Encounter", "Leviathan model detected: " .. model.Name)
            self:Alert("Leviathan detected", "A Leviathan model appeared in SeaBeasts.")
        elseif previousModel then
            self.Counters.ModelDisappears += 1
            self:Record("Encounter", "Leviathan model disappeared")
            self:Alert("Leviathan lost", "The tracked Leviathan model is no longer present.")
        end
        self.LastModel = model
        self.LastHealth = nil
        self.BestSegment = nil
    end
    if model then self:TrackHealth(model) end
    local nextSnapshot = {
        Frozen = frozen,
        Gate = gate ~= nil,
        Heart = heart ~= nil,
        SpyCode = Expedition.SpyCode,
        ModelCount = #models,
        ActiveSegments = activeSegments,
        TotalSegments = totalSegments,
        Boat = boat ~= nil,
        BoatHealth = boatHealth,
        PlayerDistance = distance
    }
    self.Snapshot = nextSnapshot
    self.ModelSnapshot = models
    self.SegmentSnapshot = segmentSnapshot
    local state, reason = self:Evaluate(nextSnapshot)
    self:SetState(state, reason)
    if model and Config.LeviathanHuntAutoLock and distance <= Config.LeviathanHuntMaxLockDistance then
        local current = getCurrentTarget()
        if not current or current.Kind ~= "Leviathan" or current.Model ~= model then
            local position = Core:GetSeaEventSpot(model)
            if position then
                local target = {
                    Model = model,
                    Kind = "Leviathan",
                    Position = position,
                    Root = Core:GetSeaEventRoot(model),
                    Distance = distance,
                    Health = self:GetModelHealth(model)
                }
                State.Target = target
                intelLockTarget(target, "leviathan-hunt-auto-lock")
                self.Counters.Locks += 1
            end
        end
    end
    if model and Config.LeviathanSegmentTracking then
        local selected = self:ChooseSegment(segmentSnapshot)
        if selected and Config.LeviathanSegmentAssist then
            expeditionRunLeviathanSegmentAssist()
        end
    end
    return true
end

function LeviathanHunt:GetReport()
    local snap = self.Snapshot
    local model = self.LastModel
    local selected = self.BestSegment
    local age = self.StateAt > 0 and expeditionNow() - self.StateAt or 0
    local lines = {
        "Leviathan Hunt Intel v" .. self.Version,
        "State: " .. self.State,
        "Reason: " .. self.StateReason,
        "State age: " .. tostring(math.floor(age)) .. "s",
        "Frozen Dimension: " .. tostring(snap.Frozen),
        "Gate: " .. tostring(snap.Gate),
        "Frozen Heart: " .. tostring(snap.Heart),
        "Spy: " .. self:GetSpyStage(),
        "Spy code: " .. tostring(snap.SpyCode or "N/A"),
        "Models: " .. tostring(snap.ModelCount),
        "Tracked model: " .. tostring(model and model.Name or "None"),
        "Distance: " .. tostring(snap.PlayerDistance and math.floor(snap.PlayerDistance) or "N/A"),
        "Health: " .. tostring(self.LastHealth or "N/A"),
        "Health trend: " .. self.HealthTrend,
        "Health delta: " .. tostring(self.HealthDelta),
        "Segments: " .. tostring(snap.ActiveSegments) .. "/" .. tostring(snap.TotalSegments),
        "Priority segment: " .. tostring(selected and selected.Name or "None"),
        "Boat: " .. tostring(snap.Boat),
        "Boat health: " .. tostring(snap.BoatHealth or "N/A"),
        "Scans: " .. tostring(self.Counters.Scans),
        "State changes: " .. tostring(self.Counters.StateChanges),
        "Model appearances: " .. tostring(self.Counters.ModelAppearances),
        "Model disappearances: " .. tostring(self.Counters.ModelDisappears),
        "Segment changes: " .. tostring(self.Counters.SegmentChanges),
        "Health samples: " .. tostring(self.Counters.HealthSamples),
        "Alerts: " .. tostring(self.Counters.Alerts),
        "Auto lock: " .. tostring(Config.LeviathanHuntAutoLock),
        "Segment assist: " .. tostring(Config.LeviathanSegmentAssist)
    }
    return table.concat(lines, "\n")
end

function LeviathanHunt:GetSegmentReport()
    local lines = {"Leviathan segment intelligence"}
    for index, item in ipairs(self.SegmentSnapshot) do
        table.insert(lines, string.format(
            "%02d. %s | enabled=%s | HP=%s | distance=%s | alive=%s",
            index,
            tostring(item.Name),
            tostring(item.HealthEnabled),
            tostring(item.Health or "N/A"),
            item.Distance < math.huge and tostring(math.floor(item.Distance)) or "N/A",
            tostring(item.Alive)
        ))
    end
    return #lines > 1 and table.concat(lines, "\n") or "No Leviathan segments found"
end

function LeviathanHunt:GetHistory(limit)
    local lines = {}
    local start = math.max(1, #self.History - (tonumber(limit) or 25) + 1)
    for index = start, #self.History do
        local item = self.History[index]
        table.insert(lines, string.format("[%.1f] %s: %s", item.Time, item.Category, item.Detail))
    end
    return #lines > 0 and table.concat(lines, "\n") or "No hunt history"
end

function LeviathanHunt:Reset()
    self.LastModel = nil
    self.LastHealth = nil
    self.BestSegment = nil
    self.SegmentSnapshot = {}
    self.ModelSnapshot = {}
    self.History = {}
    self:SetState("Searching", "Manual reset")
    self:Record("System", "Hunt intelligence reset")
    return true
end

function LeviathanHunt:SetEnabled(value)
    self.Enabled = value == true
    if not self.Enabled then
        self:SetState("Disabled", "Hunt intelligence disabled")
    else
        self:SetState("Searching", "Hunt intelligence enabled")
    end
    return self.Enabled
end


local LeviathanReadiness = {
    Enabled = true,
    LastScan = 0,
    LastState = "Unknown",
    LastReason = "Not scanned",
    Crew = {},
    Snapshot = {},
    Counters = {
        Scans = 0,
        ReadyTransitions = 0,
        BlockedTransitions = 0,
        CrewChanges = 0,
        BoatChanges = 0
    },
    LastCrewKey = "",
    LastBoat = nil
}

Config.LeviathanReadinessEnabled = true
Config.LeviathanReadinessInterval = 2
Config.LeviathanReadinessCrewRadius = 2500
Config.LeviathanReadinessMinBoatHealth = 35
Config.LeviathanReadinessMinCrew = 1

function LeviathanReadiness:GetCharacterData(targetPlayer)
    if not targetPlayer then return nil end
    local character = targetPlayer.Character
    if not character then return nil end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
        or character:FindFirstChild("UpperTorso")
        or character:FindFirstChild("Torso")
    if not root then return nil end
    return {
        Player = targetPlayer,
        Character = character,
        Humanoid = humanoid,
        Root = root,
        Health = humanoid and humanoid.Health or nil,
        Seat = humanoid and humanoid.SeatPart or nil
    }
end

function LeviathanReadiness:IsSeatInsideBoat(seat, boat)
    if not seat or not boat then return false end
    local ok, result = pcall(function() return seat:IsDescendantOf(boat) end)
    return ok and result
end

function LeviathanReadiness:GetBoatSeats(boat)
    local seats = {}
    if not boat then return seats end
    local ok, descendants = pcall(function() return boat:GetDescendants() end)
    if not ok then return seats end
    for _, object in ipairs(descendants) do
        if object:IsA("Seat") or object:IsA("VehicleSeat") then
            table.insert(seats, {
                Seat = object,
                Occupant = object.Occupant,
                Name = object.Name
            })
        end
    end
    return seats
end

function LeviathanReadiness:ScanCrew(playerPosition)
    local crew = {}
    local radius = Config.LeviathanReadinessCrewRadius
    for _, targetPlayer in ipairs(Players:GetPlayers()) do
        local data = self:GetCharacterData(targetPlayer)
        if data then
            local distance = playerPosition and expeditionDistance(data.Root.Position, playerPosition) or math.huge
            if targetPlayer == player or distance <= radius then
                table.insert(crew, {
                    Name = targetPlayer.Name,
                    UserId = targetPlayer.UserId,
                    Distance = distance,
                    Health = data.Health,
                    Seated = data.Seat ~= nil,
                    SeatName = data.Seat and data.Seat.Name or nil,
                    IsLocal = targetPlayer == player,
                    SameTeam = player.Team ~= nil and targetPlayer.Team == player.Team
                })
            end
        end
    end
    table.sort(crew, function(a, b)
        if a.IsLocal ~= b.IsLocal then return a.IsLocal end
        return a.Distance < b.Distance
    end)
    return crew
end

function LeviathanReadiness:BuildCrewKey(crew)
    local names = {}
    for _, member in ipairs(crew) do
        table.insert(names, tostring(member.UserId) .. ":" .. tostring(member.Seated) .. ":" .. tostring(member.SameTeam))
    end
    table.sort(names)
    return table.concat(names, "|")
end

function LeviathanReadiness:Evaluate(snapshot)
    local blockers = {}
    if not snapshot.Boat then table.insert(blockers, "No player boat detected") end
    if snapshot.Boat and not snapshot.SeatInsideBoat then
        table.insert(blockers, "Player is not seated in the detected boat")
    end
    if snapshot.BoatHealthPercent and snapshot.BoatHealthPercent < Config.LeviathanReadinessMinBoatHealth then
        table.insert(blockers, "Boat health below configured threshold")
    end
    if snapshot.CrewCount < Config.LeviathanReadinessMinCrew then
        table.insert(blockers, "Not enough nearby players (crew membership is not verified)")
    end
    if not snapshot.PlayerAlive then table.insert(blockers, "Player character is not alive") end
    if snapshot.ActiveSegments > 0 and snapshot.ModelCount > 0 then
        table.insert(blockers, "Leviathan encounter already active")
    end
    if #blockers == 0 then
        return "Ready", "Boat and crew checks passed"
    end
    return "Preparation", table.concat(blockers, "; ")
end

function LeviathanReadiness:Scan(force)
    if not self.Enabled or not Config.LeviathanReadinessEnabled then return false end
    local now = expeditionNow()
    if not force and now - self.LastScan < Config.LeviathanReadinessInterval then return false end
    self.LastScan = now
    self.Counters.Scans += 1
    local localData = self:GetCharacterData(player)
    local playerPosition = localData and localData.Root.Position or nil
    local boat = Core:FindPlayerBoat()
    local boatHealth = boat and Core:GetBoatHealth(boat) or nil
    local boatMaxHealth
    if boat then
        local humanoid = boat:FindFirstChildOfClass("Humanoid")
        if humanoid and humanoid.MaxHealth > 0 then
            boatMaxHealth = humanoid.MaxHealth
        else
            local maxValue = boat:FindFirstChild("MaxHealth")
            if maxValue and (maxValue:IsA("NumberValue") or maxValue:IsA("IntValue")) then
                boatMaxHealth = maxValue.Value
            end
        end
    end
    local boatHealthPercent = boatMaxHealth and boatHealth
        and math.clamp(boatHealth / boatMaxHealth * 100, 0, 100) or nil
    local seat = localData and localData.Seat or nil
    local seatInsideBoat = self:IsSeatInsideBoat(seat, boat)
    local seats = self:GetBoatSeats(boat)
    local occupiedSeats = 0
    for _, item in ipairs(seats) do
        if item.Occupant then occupiedSeats += 1 end
    end
    local crew = self:ScanCrew(playerPosition)
    local crewKey = self:BuildCrewKey(crew)
    if crewKey ~= self.LastCrewKey then
        if self.LastCrewKey ~= "" then self.Counters.CrewChanges += 1 end
        self.LastCrewKey = crewKey
    end
    if boat ~= self.LastBoat then
        if self.LastBoat ~= nil then self.Counters.BoatChanges += 1 end
        self.LastBoat = boat
    end
    local hunt = LeviathanHunt.Snapshot
    local snapshot = {
        Boat = boat ~= nil,
        BoatName = boat and boat.Name or nil,
        BoatHealth = boatHealth,
        BoatMaxHealth = boatMaxHealth,
        BoatHealthPercent = boatHealthPercent,
        SeatInsideBoat = seatInsideBoat,
        SeatName = seat and seat.Name or nil,
        SeatCount = #seats,
        OccupiedSeats = occupiedSeats,
        Crew = crew,
        CrewCount = #crew,
        PlayerAlive = localData ~= nil and (not localData.Humanoid or localData.Humanoid.Health > 0),
        PlayerHealth = localData and localData.Health or nil,
        PlayerPosition = playerPosition,
        ModelCount = hunt.ModelCount or 0,
        ActiveSegments = hunt.ActiveSegments or 0,
        SpyCode = hunt.SpyCode
    }
    self.Crew = crew
    self.Snapshot = snapshot
    local state, reason = self:Evaluate(snapshot)
    if state ~= self.LastState then
        if state == "Ready" then
            self.Counters.ReadyTransitions += 1
        else
            self.Counters.BlockedTransitions += 1
        end
        LeviathanHunt:Record("Readiness", self.LastState .. " -> " .. state .. " | " .. reason)
        self.LastState = state
    end
    self.LastReason = reason
    return true
end

function LeviathanReadiness:GetReport()
    local snap = self.Snapshot
    local lines = {
        "Leviathan crew readiness",
        "Status: " .. tostring(self.LastState),
        "Reason: " .. tostring(self.LastReason),
        "Boat: " .. tostring(snap.BoatName or "None"),
        "Boat health: " .. tostring(snap.BoatHealth or "N/A"),
        "Boat health percent: " .. tostring(snap.BoatHealthPercent and math.floor(snap.BoatHealthPercent) .. "%" or "N/A"),
        "Seat inside boat: " .. tostring(snap.SeatInsideBoat),
        "Seat: " .. tostring(snap.SeatName or "None"),
        "Boat seats: " .. tostring(snap.OccupiedSeats or 0) .. "/" .. tostring(snap.SeatCount or 0),
        "Nearby players (including you): " .. tostring(snap.CrewCount or 0),
        "Same-team nearby: " .. tostring((function()
            local count = 0
            for _, member in ipairs(self.Crew) do if member.SameTeam then count += 1 end end
            return count
        end)()),
        "Crew membership: Not verified by client data",
        "Player alive: " .. tostring(snap.PlayerAlive),
        "Player health: " .. tostring(snap.PlayerHealth or "N/A"),
        "Encounter models: " .. tostring(snap.ModelCount or 0),
        "Active segments: " .. tostring(snap.ActiveSegments or 0),
        "Minimum boat HP: " .. tostring(Config.LeviathanReadinessMinBoatHealth) .. "%",
        "Minimum crew: " .. tostring(Config.LeviathanReadinessMinCrew),
        "Scans: " .. tostring(self.Counters.Scans),
        "Crew changes: " .. tostring(self.Counters.CrewChanges),
        "Boat changes: " .. tostring(self.Counters.BoatChanges)
    }
    for index, member in ipairs(self.Crew) do
        table.insert(lines, string.format(
            "%02d. %s | %s studs | HP %s | seated %s",
            index,
            member.Name,
            member.Distance < math.huge and tostring(math.floor(member.Distance)) or "N/A",
            tostring(member.Health or "N/A"),
            tostring(member.Seated)
        ))
    end
    return table.concat(lines, "\n")
end

function LeviathanReadiness:SetEnabled(value)
    self.Enabled = value == true
    if not self.Enabled then
        self.LastState = "Disabled"
        self.LastReason = "Readiness monitor disabled"
    end
    return self.Enabled
end

local function expeditionBuildLeviathanReadinessUI()
    local section = LeviathanTab:AddSection("Crew and Boat Readiness")
    section:AddToggle("Leviathan Readiness", {
        Title = "Monitor crew and boat readiness",
        Description = "Checks player health, boat health, seat connection, occupied seats and nearby crew. It does not control other players.",
        Icon = "users",
        Default = true,
        Callback = function(value)
            Config.LeviathanReadinessEnabled = value
            LeviathanReadiness:SetEnabled(value)
        end
    })
    section:AddSlider("Leviathan Readiness Interval", {
        Title = "Readiness scan interval",
        Description = "Delay between crew and boat checks.",
        Icon = "timer",
        Min = 1,
        Max = 10,
        Default = 2,
        Suffix = " s",
        Callback = function(value) Config.LeviathanReadinessInterval = value end
    })
    section:AddSlider("Leviathan Readiness Radius", {
        Title = "Nearby player radius",
        Description = "Maximum distance used to count nearby players; actual Crew membership is not inferred.",
        Icon = "radius",
        Min = 250,
        Max = 10000,
        Default = 2500,
        Suffix = " studs",
        Callback = function(value) Config.LeviathanReadinessCrewRadius = value end
    })
    section:AddSlider("Leviathan Readiness Boat Health", {
        Title = "Minimum boat health",
        Description = "Readiness threshold when the boat exposes current and maximum health.",
        Icon = "shield",
        Min = 5,
        Max = 100,
        Default = 35,
        Suffix = "%",
        Callback = function(value) Config.LeviathanReadinessMinBoatHealth = value end
    })
    section:AddSlider("Leviathan Readiness Crew Count", {
        Title = "Minimum nearby players",
        Description = "Minimum number of nearby players, including yourself; this is not a Crew-membership check.",
        Icon = "users",
        Min = 1,
        Max = 12,
        Default = 1,
        Suffix = " players",
        Callback = function(value) Config.LeviathanReadinessMinCrew = value end
    })
    section:AddButton("Leviathan Readiness Report", {
        Title = "Crew and boat report",
        Description = "Shows boat health, seat state, crew proximity and encounter blockers.",
        Icon = "clipboard-list",
        ButtonTitle = "Report",
        Callback = function()
            GodLib:NotifyInfo("Leviathan Readiness", LeviathanReadiness:GetReport(), 10)
        end
    })
end

local function expeditionBuildLeviathanHuntUI()
    local section = LeviathanTab:AddSection("Leviathan Hunt Intelligence")
    section:AddToggle("Leviathan Hunt Intel", {
        Title = "Enable hunt intelligence",
        Description = "Tracks Leviathan discovery, Frozen Dimension stages, spy status, health and active segments.",
        Icon = "radar",
        Default = true,
        Callback = function(value)
            Config.LeviathanHuntIntel = value
            LeviathanHunt:SetEnabled(value)
        end
    })
    section:AddToggle("Leviathan Hunt Alerts", {
        Title = "Encounter alerts",
        Description = "Notifies when the Leviathan appears or disappears.",
        Icon = "bell",
        Default = true,
        Callback = function(value) Config.LeviathanHuntAlerts = value end
    })
    section:AddToggle("Leviathan Hunt Auto Lock", {
        Title = "Auto lock Leviathan",
        Description = "Locks the detected Leviathan as the current target inside the configured distance.",
        Icon = "target",
        Default = false,
        Callback = function(value) Config.LeviathanHuntAutoLock = value end
    })
    section:AddToggle("Leviathan Hunt Segment Tracking", {
        Title = "Track active segments",
        Description = "Builds a health-enabled segment snapshot and preserves the selected segment briefly to prevent target flicker.",
        Icon = "scan",
        Default = true,
        Callback = function(value)
            Config.LeviathanHuntSegmentTracking = value
            if not value then
                LeviathanHunt.BestSegment = nil
                LeviathanHunt.SegmentSnapshot = {}
            end
        end
    })
    section:AddSlider("Leviathan Hunt Scan Rate", {
        Title = "Intel scan interval",
        Description = "Controls how often Leviathan world state is sampled.",
        Icon = "timer",
        Min = 0.5,
        Max = 5,
        Default = 1,
        Suffix = " s",
        Callback = function(value) Config.LeviathanHuntScanRate = value end
    })
    section:AddSlider("Leviathan Hunt Alert Cooldown", {
        Title = "Alert cooldown",
        Description = "Minimum time between hunt notifications.",
        Icon = "bell-ring",
        Min = 5,
        Max = 60,
        Default = 15,
        Suffix = " s",
        Callback = function(value) Config.LeviathanHuntAlertCooldown = value end
    })
    section:AddSlider("Leviathan Hunt Segment Lock", {
        Title = "Segment lock duration",
        Description = "Keeps a valid active segment selected to reduce target switching.",
        Icon = "lock",
        Min = 1,
        Max = 12,
        Default = 3,
        Suffix = " s",
        Callback = function(value) Config.LeviathanHuntSegmentLock = value end
    })
    section:AddSlider("Leviathan Hunt Max Distance", {
        Title = "Auto-lock distance",
        Description = "Maximum range for optional automatic target locking.",
        Icon = "radius",
        Min = 300,
        Max = 6000,
        Default = 1800,
        Suffix = " studs",
        Callback = function(value) Config.LeviathanHuntMaxLockDistance = value end
    })
    section:AddButton("Leviathan Hunt Report", {
        Title = "Full hunt report",
        Description = "Shows encounter phase, spy progression, model health, segments and boat readiness.",
        Icon = "file-text",
        ButtonTitle = "Report",
        Callback = function()
            GodLib:NotifyInfo("Leviathan Hunt", LeviathanHunt:GetReport(), 10)
        end
    })
    section:AddButton("Leviathan Segment Report", {
        Title = "Active segment report",
        Description = "Lists the current segment snapshot sorted by active state, health and distance.",
        Icon = "list",
        ButtonTitle = "Segments",
        Callback = function()
            GodLib:NotifyInfo("Leviathan Segments", LeviathanHunt:GetSegmentReport(), 10)
        end
    })
    section:AddButton("Leviathan Hunt History", {
        Title = "Encounter timeline",
        Description = "Displays recent hunt state changes and segment switches.",
        Icon = "history",
        ButtonTitle = "History",
        Callback = function()
            GodLib:NotifyInfo("Leviathan Timeline", LeviathanHunt:GetHistory(20), 10)
        end
    })
    section:AddButton("Leviathan Hunt Reset", {
        Title = "Reset hunt intelligence",
        Description = "Clears local tracking history and starts a fresh hunt session.",
        Icon = "refresh-cw",
        ButtonTitle = "Reset",
        Callback = function()
            LeviathanHunt:Reset()
            GodLib:NotifySuccess("Leviathan Hunt", "Local hunt intelligence reset.", 4)
        end
    })
end

local function expeditionRunFrozen()
    if not Config.ExpeditionEnabled or not Config.FrozenDimensionMonitor then return end
    if not expeditionAllowedForSea() then return end
    if Config.FrozenAutoApproach then expeditionFrozenApproach() end
    if Config.FrozenAutoOpenGate then expeditionOpenFrozenGate() end
    expeditionRunLeviathanSegmentAssist()
end

local function expeditionRunKitsune()
    if not Config.ExpeditionEnabled then return end
    if not Expedition.KitsuneIsland then return end
    if Config.KitsuneAutoCollect then expeditionCollectEmber() end
    if Config.KitsuneAutoShrine then expeditionShrinePrayer() end
    if Config.KitsuneAutoTrade then expeditionTradeEmbers() end
end

local function expeditionRunPrehistoric()
    if not Config.ExpeditionEnabled or not Expedition.PrehistoricIsland then return end
    if Config.PrehistoricAutoEgg then expeditionCollectDragonEgg() end
    if Config.PrehistoricAutoBones then expeditionCollectBone() end
end


local CIAEventEngine = {
    Version = "1.0.0",
    Enabled = true,
    LastScan = 0,
    ScanInterval = 1.25,
    CurrentEvent = "Searching",
    CurrentPhase = "Idle",
    CurrentFocus = nil,
    LastReason = "Waiting for world scan",
    LastBoat = nil,
    BoatHealth = nil,
    BoatHealthPercent = nil,
    Crew = {},
    CrewCount = 0,
    NearbyCrewCount = 0,
    EventCounts = {},
    Profiles = {
        Leviathan = {Weapon = "Gun", Skill = "Active Leviathan segment", Range = 220},
        ["Sea Beast"] = {Weapon = "Gun", Skill = "Surface / animation window", Range = 240},
        Terrorshark = {Weapon = "Gun", Skill = "Dodge-aware rotation", Range = 190},
        Ship = {Weapon = "Gun", Skill = "Hull / engine focus", Range = 130},
        ["Ghost Ship"] = {Weapon = "Gun", Skill = "Hull / engine focus", Range = 130},
        Piranha = {Weapon = "Melee", Skill = "Close-range rotation", Range = 85},
        Shark = {Weapon = "Melee", Skill = "Close-range rotation", Range = 95}
    },
    History = {},
    Counters = {Scans = 0, EventChanges = 0, CrewChanges = 0, BoatChanges = 0, SkillChecks = 0},
    LastCrewKey = "",
    LastEventKey = "",
    LastBoatKey = ""
}

Config.CIAEventEngineEnabled = true
Config.CIAEventEngineInterval = 1.25
Config.CIAEventEngineCrewRadius = 3500
Config.CIAEventEngineMinCrew = 1
Config.CIAEventEngineBoatWarning = 35
Config.CIAEventEngineAutoProfile = true

function CIAEventEngine:Record(kind, detail)
    table.insert(self.History, {
        Time = os.time(),
        Kind = tostring(kind or "Info"),
        Detail = tostring(detail or "")
    })
    while #self.History > 100 do table.remove(self.History, 1) end
end

function CIAEventEngine:GetRoot()
    local character = player.Character
    return character and character:FindFirstChild("HumanoidRootPart")
end

function CIAEventEngine:GetCrewSnapshot()
    local root = self:GetRoot()
    local crew = {}
    local nearby = 0
    local sameTeamNearby = 0
    local team = player.Team
    for _, member in ipairs(Players:GetPlayers()) do
        if member ~= player then
            local character = member.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local memberRoot = character and character:FindFirstChild("HumanoidRootPart")
            if humanoid and humanoid.Health > 0 and memberRoot then
                local sameTeam = team and member.Team == team
                local distance = root and (memberRoot.Position - root.Position).Magnitude or math.huge
                local record = {
                    Name = member.Name,
                    DisplayName = member.DisplayName,
                    UserId = member.UserId,
                    Health = humanoid.Health,
                    MaxHealth = humanoid.MaxHealth,
                    Distance = distance,
                    SameTeam = sameTeam == true,
                    InRange = distance <= Config.CIAEventEngineCrewRadius
                }
                table.insert(crew, record)
                if record.InRange then
                    nearby += 1
                    if record.SameTeam then sameTeamNearby += 1 end
                end
            end
        end
    end
    table.sort(crew, function(a, b) return a.Distance < b.Distance end)
    return crew, nearby, sameTeamNearby
end

function CIAEventEngine:GetEventSnapshot()
    local results = {}
    local folders = {
        {Folder = Workspace:FindFirstChild("SeaBeasts"), SeaBeast = true},
        {Folder = Workspace:FindFirstChild("Enemies"), SeaBeast = false}
    }
    local origin = self:GetRoot()
    for _, entry in ipairs(folders) do
        local folder = entry.Folder
        if folder then
            for _, model in ipairs(folder:GetChildren()) do
                if model:IsA("Model") then
                    local kind = Core:SeaEventKind(model, entry.SeaBeast)
                    local root = Core:GetSeaEventRoot(model)
                    local health = Core:GetSeaEventHealth(model)
                    if kind and root then
                        local distance = origin and (root.Position - origin.Position).Magnitude or math.huge
                        table.insert(results, {
                            Model = model,
                            Name = model.Name,
                            Kind = kind,
                            Root = root,
                            Health = health,
                            Distance = distance,
                            Alive = health == nil or health > 0
                        })
                    end
                end
            end
        end
    end
    table.sort(results, function(a, b)
        if a.Kind == "Leviathan" and b.Kind ~= "Leviathan" then return true end
        if b.Kind == "Leviathan" and a.Kind ~= "Leviathan" then return false end
        return a.Distance < b.Distance
    end)
    return results
end

function CIAEventEngine:SelectFocus(events)
    for _, event in ipairs(events) do
        if event.Alive and event.Distance <= (Config.SeaEventEngineScanRadius or 6000) then
            local selected = Config.SeaEventEngineSelectedKinds
            if not selected or selected[event.Kind] ~= false then
                return event
            end
        end
    end
    return nil
end

function CIAEventEngine:GetPhase(event)
    if not event then return "Searching" end
    if event.Kind == "Leviathan" then
        return LeviathanHunt and LeviathanHunt.State or "Leviathan detected"
    end
    if event.Kind == "Sea Beast" then
        local root = event.Root
        if root and root.Position.Y < -5 then return "Submerged / wait for surface" end
        return "Surface / combat window"
    end
    if event.Health and event.Health <= 0 then return "Defeated" end
    return "Engagement"
end

function CIAEventEngine:GetBoatSnapshot()
    local boat = Core:FindPlayerBoat()
    if not boat then return nil end
    local health = Core:GetBoatHealth(boat)
    local humanoid = boat:FindFirstChildOfClass("Humanoid")
    local maxValue = boat:FindFirstChild("MaxHealth")
    local maxHealth = humanoid and humanoid.MaxHealth or (maxValue and (maxValue:IsA("NumberValue") or maxValue:IsA("IntValue")) and maxValue.Value or nil)
    local percent = maxHealth and maxHealth > 0 and health and (health / maxHealth) * 100 or nil
    local seat = Core:GetBoatSeat(boat)
    return {
        Model = boat,
        Name = boat.Name,
        Health = health,
        MaxHealth = maxHealth,
        Percent = percent,
        Seat = seat,
        Occupant = seat and seat.Occupant or nil,
        Position = Core:GetBoatRoot(boat) and Core:GetBoatRoot(boat).Position or boat:GetPivot().Position
    }
end

function CIAEventEngine:Scan(force)
    if not self.Enabled or not Config.CIAEventEngineEnabled then return false end
    local now = os.clock()
    if not force and now - self.LastScan < Config.CIAEventEngineInterval then return false end
    self.LastScan = now
    self.Counters.Scans += 1

    local crew, nearby, sameTeamNearby = self:GetCrewSnapshot()
    local crewNames = {}
    for _, member in ipairs(crew) do
        table.insert(crewNames, tostring(member.UserId))
    end
    local crewKey = table.concat(crewNames, ":")
    if crewKey ~= self.LastCrewKey then
        self.Counters.CrewChanges += 1
        self:Record("Crew", "Crew roster changed: " .. tostring(#crew) .. " active players")
        self.LastCrewKey = crewKey
    end
    self.Crew = crew
    self.CrewCount = #crew
    self.NearbyCrewCount = nearby
    self.SameTeamCount = sameTeamNearby

    local boat = self:GetBoatSnapshot()
    local boatKey = boat and (boat.Name .. ":" .. tostring(boat.Model)) or "none"
    if boatKey ~= self.LastBoatKey then
        self.Counters.BoatChanges += 1
        self:Record("Boat", boat and ("Active boat: " .. boat.Name) or "No owned boat detected")
        self.LastBoatKey = boatKey
    end
    self.LastBoat = boat and boat.Model or nil
    self.BoatHealth = boat and boat.Health or nil
    self.BoatHealthPercent = boat and boat.Percent or nil

    local events = self:GetEventSnapshot()
    self.EventCounts = {}
    for _, event in ipairs(events) do
        self.EventCounts[event.Kind] = (self.EventCounts[event.Kind] or 0) + 1
    end
    local focus = self:SelectFocus(events)
    local eventKey = focus and (focus.Kind .. ":" .. focus.Name) or "searching"
    if eventKey ~= self.LastEventKey then
        self.Counters.EventChanges += 1
        self:Record("Event", focus and ("Focus changed to " .. focus.Kind .. " / " .. focus.Name) or "No active sea event in scan range")
        self.LastEventKey = eventKey
    end
    self.CurrentFocus = focus
    self.CurrentEvent = focus and focus.Kind or "Searching"
    self.CurrentPhase = self:GetPhase(focus)
    self.LastReason = focus and (focus.Name .. " at " .. tostring(math.floor(focus.Distance)) .. " studs") or "No selected event detected"

    if Config.CIAEventEngineAutoProfile and focus then
        local profile = self.Profiles[focus.Kind]
        if profile then
            self.RecommendedWeapon = profile.Weapon
            self.RecommendedSkill = profile.Skill
            self.RecommendedRange = profile.Range
        end
    end
    self.Counters.SkillChecks += 1
    return true
end

function CIAEventEngine:GetSeaBeastReport()
    local events = self:GetEventSnapshot()
    local lines = {
        "CIA Beast Intelligence",
        "Sea Beast scan radius: " .. tostring(Config.SeaEventEngineScanRadius or 6000) .. " studs"
    }
    local count = 0
    for _, event in ipairs(events) do
        if event.Kind == "Sea Beast" then
            count += 1
            local phase = event.Root and event.Root.Position.Y < -5 and "Submerged / wait" or "Surface"
            local memory = SeaEventPhaseDirector and SeaEventPhaseDirector:GetMemory(event.Model) or nil
            table.insert(lines, string.format(
                "%02d. %s | %s | HP %s | %.0f studs | Y %.1f | Director: %s",
                count, event.Name, phase, tostring(event.Health or "N/A"),
                event.Distance, event.Root and event.Root.Position.Y or 0,
                tostring(memory and memory.Phase or "Not tracked")
            ))
        end
    end
    if count == 0 then
        table.insert(lines, "No Sea Beast model found in Workspace.SeaBeasts / Enemies.")
    end
    table.insert(lines, "Total Sea Beasts: " .. tostring(count))
    table.insert(lines, "Read-only report; it does not force attacks while a beast is submerged.")
    return table.concat(lines, "\n")
end

function CIAEventEngine:GetReport()
    local focus = self.CurrentFocus
    local boat = self.LastBoat
    local lines = {
        "CIA Event Engine v" .. self.Version,
        "Enabled: " .. tostring(self.Enabled and Config.CIAEventEngineEnabled),
        "Event: " .. tostring(self.CurrentEvent),
        "Phase: " .. tostring(self.CurrentPhase),
        "Focus: " .. tostring(focus and focus.Name or "None"),
        "Distance: " .. tostring(focus and math.floor(focus.Distance) or "N/A"),
        "Reason: " .. tostring(self.LastReason),
        "Boat: " .. tostring(boat and boat.Name or "None"),
        "Boat HP: " .. tostring(self.BoatHealthPercent and string.format("%.1f%%", self.BoatHealthPercent) or "N/A"),
        "Active nearby-player records: " .. tostring(self.CrewCount),
        "Nearby players: " .. tostring(self.NearbyCrewCount),
        "Same-team nearby: " .. tostring(self.SameTeamCount or 0),
        "Actual Crew membership: Not verified",
        "Nearby-player requirement: " .. tostring(Config.CIAEventEngineMinCrew),
        "Recommended weapon: " .. tostring(self.RecommendedWeapon or "Auto profile unavailable"),
        "Recommended skill: " .. tostring(self.RecommendedSkill or "Profile default"),
        "Recommended range: " .. tostring(self.RecommendedRange or "N/A"),
        "Sea autopilot: " .. tostring(self.AutomationSnapshot and self.AutomationSnapshot.Enabled or false),
        "Sea automation state: " .. tostring(self.AutomationSnapshot and self.AutomationSnapshot.State or "Not synced"),
        "Sea target: " .. tostring(self.AutomationSnapshot and self.AutomationSnapshot.Target or "None"),
        "Sea boat orbit: " .. tostring(self.AutomationSnapshot and self.AutomationSnapshot.BoatOrbit or false),
        "Prehistoric phase: " .. tostring(self.AutomationSnapshot and self.AutomationSnapshot.PrehistoricPhase or "Not scanned"),
        "Boat warning: " .. tostring(self.BoatHealthPercent and self.BoatHealthPercent <= Config.CIAEventEngineBoatWarning or false),
        "Scans: " .. tostring(self.Counters.Scans),
        "Event changes: " .. tostring(self.Counters.EventChanges),
        "Crew changes: " .. tostring(self.Counters.CrewChanges),
        "Boat changes: " .. tostring(self.Counters.BoatChanges)
    }
    for kind, count in pairs(self.EventCounts) do
        table.insert(lines, kind .. ": " .. tostring(count))
    end
    return table.concat(lines, "\n")
end

function CIAEventEngine:GetCrewReport()
    local lines = {
        "Nearby player / team report",
        "Active player records: " .. tostring(self.CrewCount),
        "Nearby players: " .. tostring(self.NearbyCrewCount),
        "Same-team nearby: " .. tostring(self.SameTeamCount or 0),
        "Local team: " .. tostring(player.Team and player.Team.Name or "None"),
        "Actual Crew membership: Not verified",
        "Required nearby players: " .. tostring(Config.CIAEventEngineMinCrew)
    }
    for index, member in ipairs(self.Crew) do
        if index > 12 then break end
        table.insert(lines, string.format("%s | %d studs | HP %.0f/%.0f | %s",
            member.DisplayName, math.floor(member.Distance), member.Health, member.MaxHealth,
            (member.InRange and "Nearby" or "Far") .. (member.SameTeam and " | Same team" or "")))
    end
    return table.concat(lines, "\n")
end

function CIAEventEngine:SetEnabled(value)
    self.Enabled = value == true
    Config.CIAEventEngineEnabled = self.Enabled
    self:Record("Engine", self.Enabled and "CIA Event Engine enabled" or "CIA Event Engine disabled")
    return self.Enabled
end

local function expeditionUpdate()
    if not State.Running or not Config.ExpeditionEnabled then return end
    local now = expeditionNow()
    if now - Expedition.LastTick < Config.ExpeditionRefresh then return end
    Expedition.LastTick = now
    if not expeditionAllowedForSea() then
        if Config.ExpeditionAutoStopOnSeaChange then expeditionStopAllJobs() end
        return
    end
    local ok, err = pcall(expeditionScanIslands)
    if not ok then expeditionError("Island scan", err) end
    ok, err = pcall(expeditionScanPrehistoric)
    if not ok then expeditionError("Prehistoric scan", err) end
    ok, err = pcall(function() LeviathanHunt:Scan(false) end)
    if not ok then expeditionError("Leviathan hunt intelligence", err) end
    ok, err = pcall(function() LeviathanReadiness:Scan(false) end)
    if not ok then expeditionError("Leviathan readiness", err) end
    ok, err = pcall(function() CIAEventEngine:Scan(false) end)
    if not ok then expeditionError("CIA Event Engine", err) end
    if Config.FrozenSpyMonitor and now - Expedition.LastSpyQuery >= Config.FrozenSpyInterval then
        task.spawn(function() pcall(expeditionQuerySpy, false) end)
    end
    ok, err = pcall(expeditionRunFrozen)
    if not ok then expeditionError("Frozen Dimension", err) end
    ok, err = pcall(expeditionRunKitsune)
    if not ok then expeditionError("Kitsune", err) end
    ok, err = pcall(expeditionRunPrehistoric)
    if not ok then expeditionError("Prehistoric automation", err) end
    ok, err = pcall(expeditionUpdateLootAudit)
    if not ok then expeditionError("Loot inventory audit", err) end
    ok, err = pcall(expeditionScanPrehistoricEvent)
    if not ok then expeditionError("Prehistoric event director", err) end
end


local SeaOperations = {
    Enabled = true,
    LastUpdate = 0,
    LastThreatScan = 0,
    LastTelemetry = 0,
    LastTargetCycle = 0,
    LastCombatAction = 0,
    LastBoatScan = 0,
    LastResourceScan = 0,
    LastRouteUpdate = 0,
    Threats = {},
    ThreatByModel = setmetatable({}, {__mode = "k"}),
    TargetHistory = {},
    TargetHistoryLimit = 120,
    Telemetry = {},
    BoatTelemetry = {},
    Resources = {},
    ResourceByName = {},
    Route = {},
    RouteIndex = 1,
    RouteJob = nil,
    CombatJob = nil,
    ThreatJob = nil,
    LastTargetName = nil,
    LastTargetKind = nil,
    LastTargetChanged = 0,
    LastHealth = nil,
    LastHealthAt = 0,
    LastBoatHealth = nil,
    LastBoatHealthAt = 0,
    LastPosition = nil,
    LastProgressAt = 0,
    StuckCount = 0,
    LastDodgeAt = 0,
    LastDodgePosition = nil,
    LastWarning = {},
    LastPromptAt = {},
    LastResourceAt = {},
    EventCounter = 0,
    ActionCounter = 0,
    Errors = {},
    ErrorLimit = 40,
    SessionStarted = os.time(),
    SessionStats = {
        Scans = 0,
        TargetsSeen = 0,
        TargetChanges = 0,
        ThreatAlerts = 0,
        CombatActions = 0,
        BoatRecoveries = 0,
        ResourcesSeen = 0,
        RouteArrivals = 0,
        Errors = 0
    }
}

Config.SeaOperationsEnabled = true
Config.SeaThreatMonitor = true
Config.SeaThreatInterval = 0.75
Config.SeaThreatAlertDistance = 1800
Config.SeaThreatAlertCooldown = 12
Config.SeaTargetLock = false
Config.SeaTargetPriority = "Balanced"
Config.SeaTargetRefresh = 1.2
Config.SeaTargetMemory = 8
Config.SeaTargetIgnoreDead = true
Config.SeaTargetIgnoreDistance = 12000
Config.SeaCombatProfiles = true
Config.SeaCombatAssist = false
Config.SeaCombatApproach = false
Config.SeaCombatStopDistance = 95
Config.SeaCombatReposition = false
Config.SeaCombatRepositionDistance = 55
Config.SeaCombatMaxApproach = 600
Config.SeaCombatAutoWeapon = false
Config.SeaCombatAutoAttack = false
Config.SeaCombatAutoSkills = false
Config.SeaCombatAttackCooldown = 0.32
Config.SeaCombatSkillCooldown = 1.25
Config.SeaCombatRespectDodge = true
Config.SeaCombatUseTargetHealth = true
Config.SeaCombatShipFocus = true
Config.SeaCombatSeaBeastFocus = true
Config.SeaCombatTerrorsharkDodge = true
Config.SeaCombatLeviathanSegments = true
Config.SeaBoatTelemetry = true
Config.SeaBoatStuckMonitor = true
Config.SeaBoatStuckSeconds = 9
Config.SeaBoatRecoveryEnabled = false
Config.SeaBoatRecoveryReverse = 1.5
Config.SeaBoatHealthAlert = 0.35
Config.SeaBoatLowHealthStop = false
Config.SeaRouteEnabled = false
Config.SeaRouteLoop = false
Config.SeaRouteStopDistance = 260
Config.SeaRouteWaypointPause = 2
Config.SeaRouteUseZones = true
Config.SeaResourceMonitor = true
Config.SeaResourceInterval = 2
Config.SeaResourceAlert = true
Config.SeaResourceAlertDistance = 2500
Config.SeaResourceMaxRecords = 100
Config.SeaResourceAutoApproach = false
Config.SeaResourceApproachDistance = 18
Config.SeaResourceApproachHeight = 7
Config.SeaResourceNames = {
    ["Chest"] = true,
    ["Chest1"] = true,
    ["Chest2"] = true,
    ["Chest3"] = true,
    ["Fruit"] = true,
    ["BloxFruit"] = true,
    ["AzureEmber"] = true,
    ["Azure Ember"] = true,
    ["DinoBone"] = true,
    ["DragonEgg"] = true,
    ["MirageChest"] = true
}
Config.SeaOperationLog = true
Config.SeaOperationDebug = false
Config.SeaOperationMaxActionsPerMinute = 24
Config.SeaOperationRequireThirdSea = true
Config.SeaOperationStopOnDeath = true
Config.SeaOperationSafeMode = true
Config.SeaOperationHistoryLimit = 120
Config.SeaOperationScanBudget = 3500
Config.SeaOperationDistanceUnits = "studs"
Config.SeaOperationShowDiagnostics = true
Config.SeaOperationAutoSelectTarget = false
Config.SeaOperationAutoClearTarget = true
Config.SeaOperationTargetLockSeconds = 20
Config.SeaOperationRouteName = "Level 6"

local SeaOperationPriority = {
    Threat = 1,
    Leviathan = 2,
    ["Sea Beast"] = 3,
    Terrorshark = 4,
    ["Ghost Ship"] = 5,
    Ship = 6,
    Piranha = 7,
    Shark = 8
}

local SeaOperationProfiles = {
    Leviathan = {
        StopDistance = 150,
        PreferredRange = 220,
        MaxApproach = 1200,
        Weapon = "Gun",
        UseSkills = true,
        Dodge = true,
        Focus = "ActiveSegment"
    },
    ["Sea Beast"] = {
        StopDistance = 170,
        PreferredRange = 240,
        MaxApproach = 1200,
        Weapon = "Gun",
        UseSkills = true,
        Dodge = true,
        Focus = "SeaBeastRoot"
    },
    Terrorshark = {
        StopDistance = 125,
        PreferredRange = 190,
        MaxApproach = 1000,
        Weapon = "Gun",
        UseSkills = true,
        Dodge = true,
        Focus = "Root"
    },
    ["Ghost Ship"] = {
        StopDistance = 90,
        PreferredRange = 130,
        MaxApproach = 1500,
        Weapon = "Gun",
        UseSkills = true,
        Dodge = false,
        Focus = "Engine"
    },
    Ship = {
        StopDistance = 90,
        PreferredRange = 130,
        MaxApproach = 1500,
        Weapon = "Gun",
        UseSkills = true,
        Dodge = false,
        Focus = "Engine"
    },
    Piranha = {
        StopDistance = 55,
        PreferredRange = 85,
        MaxApproach = 700,
        Weapon = "Melee",
        UseSkills = true,
        Dodge = false,
        Focus = "Root"
    },
    Shark = {
        StopDistance = 65,
        PreferredRange = 95,
        MaxApproach = 700,
        Weapon = "Melee",
        UseSkills = true,
        Dodge = false,
        Focus = "Root"
    }
}

local function seaOpNow()
    return os.clock()
end

local function seaOpLog(message)
    if Config.SeaOperationDebug then
        print("[Sea Hub/Operations] " .. tostring(message))
    end
end

local function seaOpError(scope, err)
    local entry = {
        At = os.time(),
        Scope = tostring(scope),
        Error = tostring(err)
    }
    table.insert(SeaOperations.Errors, entry)
    while #SeaOperations.Errors > SeaOperations.ErrorLimit do
        table.remove(SeaOperations.Errors, 1)
    end
    SeaOperations.SessionStats.Errors += 1
    Expedition.LastError = entry.Scope .. ": " .. entry.Error
    warn("[Sea Hub/Operations] " .. entry.Scope .. ": " .. entry.Error)
end

local function seaOpProtected(scope, callback, ...)
    if type(callback) ~= "function" then return false, "callback unavailable" end
    local args = table.pack(...)
    local packed = table.pack(pcall(function()
        return callback(table.unpack(args, 1, args.n))
    end))
    if not packed[1] then
        seaOpError(scope, packed[2])
        return false, packed[2]
    end
    return true, table.unpack(packed, 2, packed.n)
end

local function seaOpIsAlive(instance)
    if not instance then return false end
    local ok, parent = pcall(function() return instance.Parent end)
    return ok and parent ~= nil
end

local function seaOpRoot(model)
    if not model then return nil end
    return Core:GetSeaEventRoot(model) or rootOf(model)
end

local function seaOpPosition(instance)
    if not instance then return nil end
    local ok, position = pcall(function()
        if instance:IsA("BasePart") then return instance.Position end
        if instance:IsA("Attachment") then return instance.WorldPosition end
        if instance:IsA("Model") then return instance:GetPivot().Position end
        return nil
    end)
    return ok and position or nil
end

local function seaOpDistance(a, b)
    if not a or not b then return math.huge end
    local ok, distance = pcall(function() return (a - b).Magnitude end)
    return ok and distance or math.huge
end

local function seaOpPlayer()
    local character, humanoid, root = Core:GetCharacter()
    return character, humanoid, root
end

local function seaOpPlayerPosition()
    local _, _, root = seaOpPlayer()
    return root and root.Position or nil
end

local function seaOpSeaAllowed()
    if not Config.SeaOperationRequireThirdSea then return true end
    return expeditionIsThirdSea()
end

local function seaOpNormalizeKind(kind)
    if type(kind) ~= "string" then return "Unknown" end
    if kind == "Ghost Ship" then return "Ghost Ship" end
    if kind == "Ship" then return "Ship" end
    if kind:lower():find("leviathan", 1, true) then return "Leviathan" end
    if kind:lower():find("beast", 1, true) then return "Sea Beast" end
    if kind:lower():find("terror", 1, true) then return "Terrorshark" end
    return kind
end

local function seaOpTargetValid(target)
    if type(target) ~= "table" or not target.Model then return false end
    if not seaOpIsAlive(target.Model) then return false end
    local root = seaOpRoot(target.Model)
    if not root or not seaOpIsAlive(root) then return false end
    local health = Core:GetSeaEventHealth(target.Model)
    if Config.SeaTargetIgnoreDead and health and health <= 0 then return false end
    local position = Core:GetSeaEventSpot(target.Model)
    if not position then return false end
    local playerPosition = seaOpPlayerPosition()
    if playerPosition and seaOpDistance(playerPosition, position) > Config.SeaTargetIgnoreDistance then
        return false
    end
    return true
end

local function seaOpRecord(category, name, detail, extra)
    if not Config.SeaOperationLog then return end
    SeaOperations.EventCounter += 1
    local record = {
        Id = SeaOperations.EventCounter,
        Time = os.time(),
        Clock = seaOpNow(),
        Category = tostring(category),
        Name = tostring(name or "Unknown"),
        Detail = tostring(detail or ""),
        Extra = extra
    }
    table.insert(SeaOperations.TargetHistory, record)
    while #SeaOperations.TargetHistory > Config.SeaOperationHistoryLimit do
        table.remove(SeaOperations.TargetHistory, 1)
    end
    expeditionRecord(category, name, detail)
end

local function seaOpNotify(key, title, message, cooldown)
    local now = seaOpNow()
    local last = SeaOperations.LastWarning[key] or 0
    if now - last < (cooldown or Config.SeaThreatAlertCooldown) then return false end
    SeaOperations.LastWarning[key] = now
    pcall(function() GodLib:NotifyInfo(title, message, 5) end)
    return true
end

local function seaOpGetThreatClass(kind, distance, health)
    if kind == "Threat" or kind == "Leviathan" or kind == "Terrorshark" then
        return "Critical"
    end
    if kind == "Sea Beast" or kind == "Ghost Ship" then
        return distance <= 900 and "High" or "Medium"
    end
    if kind == "Ship" then
        return distance <= 600 and "Medium" or "Low"
    end
    if kind == "Shark" or kind == "Piranha" then
        return distance <= 250 and "Medium" or "Low"
    end
    return "Info"
end

local function seaOpThreatScore(target)
    local kind = seaOpNormalizeKind(target.Kind)
    local base = SeaOperationPriority[kind] or 20
    local distance = tonumber(target.Distance) or math.huge
    local health = tonumber(target.Health)
    local healthBonus = health and health <= 0 and 1000 or 0
    local distanceBonus = math.min(distance / 1000, 15)
    local priorityMode = Config.SeaTargetPriority
    if priorityMode == "Nearest" then
        return distance + healthBonus
    elseif priorityMode == "Danger" then
        return base * 100 - distanceBonus + healthBonus
    end
    return base * 100 + distanceBonus + healthBonus
end

local function seaOpSortTargets(targets)
    table.sort(targets, function(a, b)
        local scoreA = seaOpThreatScore(a)
        local scoreB = seaOpThreatScore(b)
        if Config.SeaTargetPriority == "Nearest" then
            return scoreA < scoreB
        end
        return scoreA < scoreB
    end)
    return targets
end

local function seaOpRefreshTargetSnapshot(target)
    if not seaOpTargetValid(target) then return nil end
    local snapshot = Core:GetSeaEventTargetSnapshot(target)
    if not snapshot then return nil end
    snapshot.Kind = seaOpNormalizeKind(snapshot.Kind)
    snapshot.Priority = SeaOperationPriority[snapshot.Kind] or 20
    snapshot.Threat = seaOpGetThreatClass(snapshot.Kind, snapshot.Distance, snapshot.Health)
    snapshot.HealthPercent = nil
    local maxHealth = target.MaxHealth or target.Model:GetAttribute("MaxHealth")
    if type(maxHealth) == "number" and maxHealth > 0 and snapshot.Health then
        snapshot.HealthPercent = math.clamp(snapshot.Health / maxHealth, 0, 1)
    end
    return snapshot
end

local function seaOpGetAllTargets()
    local position = seaOpPlayerPosition()
    if not position then return {} end
    local targets = {}
    local seen = {}
    local function add(target)
        if not target or not target.Model or seen[target.Model] then return end
        seen[target.Model] = true
        local snapshot = seaOpRefreshTargetSnapshot(target)
        if snapshot then table.insert(targets, snapshot) end
    end
    local scanned = Core:ScanSeaEvents(position)
    for _, target in ipairs(scanned) do add(target) end
    local enemies = Workspace:FindFirstChild("Enemies")
    local beasts = Workspace:FindFirstChild("SeaBeasts")
    local function inspect(folder, isBeast)
        if not folder then return end
        for _, model in ipairs(folder:GetChildren()) do
            if model:IsA("Model") then
                local kind = Core:SeaEventKind(model, isBeast)
                if kind and Core:IsSeaEventSelected(kind) and not seen[model] then
                    local spot = Core:GetSeaEventSpot(model)
                    if spot then
                        add({
                            Model = model,
                            Root = seaOpRoot(model),
                            Kind = kind,
                            Position = spot,
                            Distance = seaOpDistance(position, spot),
                            Health = Core:GetSeaEventHealth(model)
                        })
                    end
                end
            end
        end
    end
    inspect(enemies, false)
    inspect(beasts, true)
    return seaOpSortTargets(targets)
end

local function seaOpFindByKind(kind)
    kind = seaOpNormalizeKind(kind)
    for _, target in ipairs(seaOpGetAllTargets()) do
        if target.Kind == kind then return target end
    end
    return nil
end

local function seaOpGetTargetReport(target)
    if not target then return "No active target" end
    local snapshot = seaOpRefreshTargetSnapshot(target)
    if not snapshot then return "Target disappeared or is no longer valid" end
    return table.concat({
        "Name: " .. tostring(snapshot.Model.Name),
        "Kind: " .. tostring(snapshot.Kind),
        "Threat: " .. tostring(snapshot.Threat),
        "Distance: " .. tostring(math.floor(snapshot.Distance)) .. " studs",
        "Health: " .. tostring(snapshot.Health or "Unknown"),
        "Position: " .. tostring(snapshot.Position),
        "Root: " .. tostring(snapshot.Root and snapshot.Root.Name or "None"),
        "Parent: " .. tostring(snapshot.Model.Parent and snapshot.Model.Parent.Name or "None")
    }, "\n")
end

local function seaOpSetTarget(target, reason)
    if not target or not seaOpTargetValid(target) then return false end
    local snapshot = seaOpRefreshTargetSnapshot(target)
    if not snapshot then return false end
    local previous = State.Target
    if previous and previous.Model == snapshot.Model then
        State.Target = snapshot
        return true
    end
    State.Target = snapshot
    SeaOperations.LastTargetName = snapshot.Model.Name
    SeaOperations.LastTargetKind = snapshot.Kind
    SeaOperations.LastTargetChanged = seaOpNow()
    SeaOperations.LastHealth = snapshot.Health
    SeaOperations.LastHealthAt = seaOpNow()
    SeaOperations.SessionStats.TargetChanges += 1
    seaOpRecord("Target Lock", snapshot.Model.Name, reason or snapshot.Kind, {
        Kind = snapshot.Kind,
        Distance = snapshot.Distance
    })
    Expedition.LastAction = "Target: " .. snapshot.Model.Name
    return true
end

local function seaOpClearTarget(reason)
    local old = State.Target
    State.Target = nil
    if old and old.Model then
        seaOpRecord("Target Clear", old.Model.Name, reason or "Cleared")
    end
    SeaOperations.LastTargetName = nil
    SeaOperations.LastTargetKind = nil
    return true
end

local function seaOpSelectTarget(force)
    local now = seaOpNow()
    if not force and now - SeaOperations.LastTargetCycle < Config.SeaTargetRefresh then
        return State.Target
    end
    SeaOperations.LastTargetCycle = now
    if Config.SeaTargetLock and State.Target and seaOpTargetValid(State.Target) then
        local locked = seaOpRefreshTargetSnapshot(State.Target)
        if locked then
            State.Target = locked
            return locked
        end
    end
    local targets = seaOpGetAllTargets()
    SeaOperations.SessionStats.TargetsSeen += #targets
    local selected = targets[1]
    if selected then
        seaOpSetTarget(selected, "Automatic priority selection")
    elseif Config.SeaOperationAutoClearTarget then
        seaOpClearTarget("No valid sea event target")
    end
    return selected
end

local function seaOpGetProfile(target)
    if not Config.SeaCombatProfiles or not target then
        return {
            StopDistance = Config.SeaCombatStopDistance,
            PreferredRange = Config.Range,
            MaxApproach = Config.SeaCombatMaxApproach,
            Weapon = Config.Weapon,
            UseSkills = Config.SeaCombatAutoSkills,
            Dodge = true,
            Focus = "Root"
        }
    end
    local profile = SeaOperationProfiles[seaOpNormalizeKind(target.Kind)]
    if not profile then
        return {
            StopDistance = Config.SeaCombatStopDistance,
            PreferredRange = Config.Range,
            MaxApproach = Config.SeaCombatMaxApproach,
            Weapon = Config.Weapon,
            UseSkills = Config.SeaCombatAutoSkills,
            Dodge = true,
            Focus = "Root"
        }
    end
    return profile
end

local function seaOpGetTargetFocus(target)
    if not target or not target.Model then return nil end
    local kind = seaOpNormalizeKind(target.Kind)
    if kind == "Leviathan" and Config.SeaCombatLeviathanSegments then
        local segment = expeditionGetLeviathanPriorityPart(target.Model)
        if segment and segment.Root and seaOpIsAlive(segment.Root) then
            return segment.Root, segment.Model
        end
    end
    if kind == "Ship" or kind == "Ghost Ship" then
        local engine = target.Model:FindFirstChild("Engine")
        if engine and engine:IsA("BasePart") then return engine, target.Model end
    end
    return seaOpRoot(target.Model), target.Model
end

local function seaOpGetBoatStatus()
    local boat = Core:FindPlayerBoat()
    if not boat then
        return {
            Exists = false,
            Name = "None",
            Health = nil,
            MaxHealth = nil,
            HealthPercent = nil,
            Seat = nil,
            Root = nil,
            Position = nil,
            Speed = 0,
            Occupied = false
        }
    end
    local root = Core:GetBoatRoot(boat)
    local seat = Core:GetBoatSeat(boat)
    local health = Core:GetBoatHealth(boat)
    local maxHealth = boat:GetAttribute("MaxHealth")
    if type(maxHealth) ~= "number" then
        local value = boat:FindFirstChild("MaxHealth", true)
        if value and (value:IsA("NumberValue") or value:IsA("IntValue")) then
            maxHealth = value.Value
        end
    end
    local percent
    if health and maxHealth and maxHealth > 0 then
        percent = math.clamp(health / maxHealth, 0, 1)
    end
    local velocity = root and root.AssemblyLinearVelocity or Vector3.zero
    return {
        Exists = true,
        Model = boat,
        Name = boat.Name,
        Health = health,
        MaxHealth = maxHealth,
        HealthPercent = percent,
        Seat = seat,
        Root = root,
        Position = root and root.Position or nil,
        Speed = velocity.Magnitude,
        Occupied = seat and seat.Occupant ~= nil or false,
        SeatOccupant = seat and seat.Occupant or nil
    }
end

local function seaOpUpdateBoatTelemetry()
    local status = seaOpGetBoatStatus()
    SeaOperations.BoatTelemetry = status
    if not status.Exists then
        SeaOperations.LastBoatHealth = nil
        return status
    end
    local now = seaOpNow()
    if status.Health ~= nil then
        if SeaOperations.LastBoatHealth and status.Health < SeaOperations.LastBoatHealth then
            local lost = SeaOperations.LastBoatHealth - status.Health
            seaOpRecord("Boat Damage", status.Name, "Health decreased by " .. tostring(math.floor(lost)))
        end
        SeaOperations.LastBoatHealth = status.Health
        SeaOperations.LastBoatHealthAt = now
    end
    if status.HealthPercent and status.HealthPercent <= Config.SeaBoatHealthAlert then
        seaOpNotify("BoatLowHealth", "Boat integrity", "Boat health is low (" .. tostring(math.floor(status.HealthPercent * 100)) .. "%).", 15)
        if Config.SeaBoatLowHealthStop then
            Core:StopBoat(status.Model)
        end
    end
    return status
end

local function seaOpDetectStuckBoat(status)
    if not status or not status.Exists or not status.Position then
        SeaOperations.LastPosition = nil
        SeaOperations.StuckCount = 0
        return false
    end
    local now = seaOpNow()
    if not SeaOperations.LastPosition then
        SeaOperations.LastPosition = status.Position
        SeaOperations.LastProgressAt = now
        return false
    end
    local moved = seaOpDistance(status.Position, SeaOperations.LastPosition)
    if moved >= 7 then
        SeaOperations.LastPosition = status.Position
        SeaOperations.LastProgressAt = now
        SeaOperations.StuckCount = 0
        return false
    end
    if now - SeaOperations.LastProgressAt >= Config.SeaBoatStuckSeconds then
        SeaOperations.StuckCount += 1
        SeaOperations.LastProgressAt = now
        seaOpRecord("Boat Stuck", status.Name, "No meaningful movement detected")
        seaOpNotify("BoatStuck", "Boat navigation", "Boat may be stuck. Recovery is " .. (Config.SeaBoatRecoveryEnabled and "enabled" or "disabled") .. ".", 12)
        return true
    end
    return false
end

local function seaOpRecoverBoat(status)
    if not Config.SeaBoatRecoveryEnabled or not status or not status.Exists then return false end
    local boat = status.Model
    local seat = status.Seat
    if not boat or not seat then return false end
    Core:SetBoatControls(boat, -0.45, (SeaOperations.StuckCount % 2 == 0) and 0.75 or -0.75)
    local untilAt = seaOpNow() + Config.SeaBoatRecoveryReverse
    while seaOpNow() < untilAt do
        if not State.Running or not Config.SeaOperationsEnabled then break end
        task.wait(0.1)
    end
    Core:StopBoat(boat)
    SeaOperations.SessionStats.BoatRecoveries += 1
    seaOpRecord("Boat Recovery", boat.Name, "Reverse and steering pulse")
    return true
end

local function seaOpThreatScan()
    if not Config.SeaThreatMonitor then return {} end
    local now = seaOpNow()
    if now - SeaOperations.LastThreatScan < Config.SeaThreatInterval then
        return SeaOperations.Threats
    end
    SeaOperations.LastThreatScan = now
    local targets = seaOpGetAllTargets()
    local threats = {}
    for _, target in ipairs(targets) do
        local class = seaOpGetThreatClass(target.Kind, target.Distance, target.Health)
        target.Threat = class
        target.Score = seaOpThreatScore(target)
        table.insert(threats, target)
        local previous = SeaOperations.ThreatByModel[target.Model]
        if not previous then
            SeaOperations.SessionStats.ThreatAlerts += 1
            seaOpRecord("Threat Detected", target.Model.Name, class .. " / " .. tostring(math.floor(target.Distance)) .. " studs")
            if target.Distance <= Config.SeaThreatAlertDistance then
                seaOpNotify("Threat_" .. target.Model:GetDebugId(), "Sea threat: " .. target.Kind,
                    target.Model.Name .. " detected at " .. tostring(math.floor(target.Distance)) .. " studs.", Config.SeaThreatAlertCooldown)
            end
        end
        SeaOperations.ThreatByModel[target.Model] = {
            Kind = target.Kind,
            Distance = target.Distance,
            Health = target.Health,
            Threat = class,
            Updated = now
        }
    end
    for model in pairs(SeaOperations.ThreatByModel) do
        if not seaOpIsAlive(model) then
            SeaOperations.ThreatByModel[model] = nil
        end
    end
    SeaOperations.Threats = threats
    SeaOperations.SessionStats.Scans += 1
    return threats
end

local function seaOpGetThreatReport()
    local threats = seaOpThreatScan()
    local lines = {}
    for index, target in ipairs(threats) do
        table.insert(lines, string.format("%d. %s | %s | %s | %d studs | HP %s",
            index,
            target.Model.Name,
            target.Kind,
            target.Threat,
            math.floor(target.Distance),
            tostring(target.Health or "N/A")))
    end
    return #lines > 0 and table.concat(lines, "\n") or "No sea threats detected"
end

local function seaOpFindShipComponents(model)
    if not model then return {} end
    local components = {}
    local seen = {}
    for _, object in ipairs(model:GetDescendants()) do
        if object:IsA("BasePart") then
            local lower = string.lower(object.Name)
            local kind
            if lower == "engine" or lower:find("engine", 1, true) then
                kind = "Engine"
            elseif lower:find("cannon", 1, true) then
                kind = "Cannon"
            elseif lower:find("mast", 1, true) then
                kind = "Mast"
            elseif lower:find("wheel", 1, true) then
                kind = "Wheel"
            elseif lower:find("hull", 1, true) then
                kind = "Hull"
            end
            if kind and not seen[object] then
                seen[object] = true
                table.insert(components, {
                    Part = object,
                    Name = object.Name,
                    Kind = kind,
                    Position = object.Position,
                    Distance = seaOpDistance(object.Position, seaOpPlayerPosition())
                })
            end
        end
    end
    table.sort(components, function(a, b)
        local order = {Engine = 1, Cannon = 2, Hull = 3, Mast = 4, Wheel = 5}
        if order[a.Kind] ~= order[b.Kind] then return order[a.Kind] < order[b.Kind] end
        return a.Distance < b.Distance
    end)
    return components
end

local function seaOpGetShipReport()
    local target = State.Target
    if not target or (target.Kind ~= "Ship" and target.Kind ~= "Ghost Ship") then
        for _, candidate in ipairs(SeaOperations.Threats) do
            if candidate.Kind == "Ship" or candidate.Kind == "Ghost Ship" then
                target = candidate
                break
            end
        end
    end
    if not target then return "No ship target selected" end
    local components = seaOpFindShipComponents(target.Model)
    local lines = {
        "Ship: " .. tostring(target.Model.Name),
        "Health: " .. tostring(Core:GetSeaEventHealth(target.Model) or "Unknown"),
        "Distance: " .. tostring(math.floor(target.Distance or 0)) .. " studs"
    }
    for _, component in ipairs(components) do
        table.insert(lines, string.format("%s: %s (%d studs)", component.Kind, component.Name, math.floor(component.Distance)))
    end
    return table.concat(lines, "\n")
end

local function seaOpGetLeviathanFocusReport()
    local model = expeditionGetLeviathanModels()[1]
    if not model then return "No Leviathan detected" end
    local segments = expeditionGetLeviathanParts(model)
    local lines = {"Leviathan: " .. model.Name, "Segments: " .. tostring(#segments)}
    for _, segment in ipairs(segments) do
        table.insert(lines, string.format("%s | Health=%s | Enabled=%s | Distance=%d",
            segment.Name,
            tostring(segment.Health or "N/A"),
            tostring(segment.HealthEnabled),
            math.floor(segment.Distance or 0)))
    end
    return table.concat(lines, "\n")
end

local function seaOpGetCombatPosition(target)
    if not target then return nil end
    local profile = seaOpGetProfile(target)
    local focus = seaOpGetTargetFocus(target)
    if not focus then return nil end
    local targetPosition = focus.Position
    local playerPosition = seaOpPlayerPosition()
    if not playerPosition then return nil end
    local horizontal = Vector3.new(playerPosition.X - targetPosition.X, 0, playerPosition.Z - targetPosition.Z)
    if horizontal.Magnitude < 0.1 then horizontal = Vector3.new(1, 0, 0) end
    local direction = horizontal.Unit
    local offset = math.max(profile.PreferredRange or 150, profile.StopDistance or 100)
    local destination = targetPosition + direction * offset
    local kind = seaOpNormalizeKind(target.Kind)
    if kind == "Sea Beast" or kind == "Leviathan" or kind == "Terrorshark" then
        destination += Vector3.new(0, 8, 0)
    else
        destination += Vector3.new(0, 3, 0)
    end
    return destination
end

local function seaOpIsSubmerged(target)
    if not target or not target.Model then return false end
    local model = target.Model
    local attributes = {"Submerged", "IsSubmerged", "Underwater", "IsUnderwater"}
    for _, attribute in ipairs(attributes) do
        local value = model:GetAttribute(attribute)
        if value == true then return true end
    end
    local humanoid = model:FindFirstChildOfClass("Humanoid")
    if humanoid and humanoid:GetState() == Enum.HumanoidStateType.Swimming then
        return true
    end
    local root = seaOpRoot(model)
    if root and root.Position.Y < -15 then return true end
    return false
end

local function seaOpIsTargetInvulnerable(target)
    if not target or not target.Model then return false end
    local model = target.Model
    for _, attribute in ipairs({"Invulnerable", "IsInvulnerable", "Shielded", "DamageDisabled"}) do
        if model:GetAttribute(attribute) == true then return true end
    end
    local healthEnabled = model:GetAttribute("HealthEnabled")
    if healthEnabled == false then return true end
    return false
end

local function seaOpTargetHealthChanged(target)
    if not target or not target.Model then return false, nil end
    local health = Core:GetSeaEventHealth(target.Model)
    if health == nil then return false, nil end
    local previous = SeaOperations.Telemetry[target.Model]
    local changed = previous and previous.Health ~= health or false
    SeaOperations.Telemetry[target.Model] = {
        Health = health,
        Updated = seaOpNow(),
        Kind = target.Kind,
        Distance = target.Distance
    }
    return changed, health
end

local function seaOpRecordCombat(target, action, detail)
    SeaOperations.ActionCounter += 1
    SeaOperations.SessionStats.CombatActions += 1
    seaOpRecord("Combat", target and target.Model and target.Model.Name or "Unknown",
        tostring(action) .. " / " .. tostring(detail or ""), {
            Kind = target and target.Kind or "Unknown",
            Action = action
        })
end

local function seaOpEquipPreferredWeapon(target)
    if not Config.SeaCombatAutoWeapon then return false end
    local profile = seaOpGetProfile(target)
    local preferred = profile.Weapon or Config.Weapon
    local old = Config.Weapon
    Config.Weapon = preferred
    local tool = findWeapon()
    Config.Weapon = old
    if not tool then return false end
    local character, humanoid = Core:GetCharacter()
    if not character or not humanoid then return false end
    if tool.Parent == character then return true end
    local ok = pcall(function() humanoid:EquipTool(tool) end)
    if ok then
        seaOpRecordCombat(target, "Equip", tool.Name)
        return true
    end
    return false
end

local function seaOpCanAttack(target)
    if not target or not seaOpTargetValid(target) then return false end
    if Config.SeaCombatRespectDodge and Core:GetSeaEventDodgeState() then return false end
    if seaOpIsSubmerged(target) then return false end
    if seaOpIsTargetInvulnerable(target) then return false end
    local profile = seaOpGetProfile(target)
    if target.Distance > (profile.PreferredRange or Config.Range) then return false end
    return true
end

local function seaOpActivateWeapon(target)
    if not Config.SeaCombatAutoAttack or not seaOpCanAttack(target) then return false end
    local now = seaOpNow()
    if now - SeaOperations.LastCombatAction < Config.SeaCombatAttackCooldown then return false end
    local character, humanoid = Core:GetCharacter()
    if not character or not humanoid then return false end
    local oldWeapon = Config.Weapon
    if Config.SeaCombatAutoWeapon then
        local profile = seaOpGetProfile(target)
        Config.Weapon = profile.Weapon or oldWeapon
    end
    local tool = findWeapon()
    Config.Weapon = oldWeapon
    if not tool then
        seaOpNotify("SeaOpsNoWeapon", "Sea Combat", "No weapon found for the selected combat profile.", 20)
        return false
    end
    if tool.Parent ~= character then
        if Config.AutoEquip then
            pcall(function() humanoid:EquipTool(tool) end)
        end
        return false
    end
    local ok, err = pcall(function() tool:Activate() end)
    if not ok then
        seaOpError("Weapon activation", err)
        return false
    end
    SeaOperations.LastCombatAction = now
    seaOpRecordCombat(target, "Attack", tool.Name)
    return true
end

local function seaOpActivateSkills(target)
    if not Config.SeaCombatAutoSkills or not target or not target.Model then return false end
    if Config.SeaCombatRespectDodge and Core:GetSeaEventDodgeState() then return false end
    if seaOpIsSubmerged(target) or seaOpIsTargetInvulnerable(target) then return false end
    local profile = seaOpGetProfile(target)
    if profile.UseSkills == false then return false end
    if seaOpNow() - State.LastSkill < Config.SeaCombatSkillCooldown then return false end
    local oldWeapon = Config.Weapon
    if Config.SeaCombatAutoWeapon then Config.Weapon = profile.Weapon or oldWeapon end
    local tool = findWeapon()
    Config.Weapon = oldWeapon
    if not tool then return false end
    local category = getToolCategory(tool)
    if Config.SeaCombatAutoWeapon then category = profile.Weapon or category end
    local keys = Core:GetSeaEventSkillKeys(category)
    if #keys == 0 then return false end
    local cursor = (State.SkillCursor[category] or 0) % #keys + 1
    local key = keys[cursor]
    State.SkillCursor[category] = cursor
    local character, humanoid = Core:GetCharacter()
    if not character or not humanoid then return false end
    if tool.Parent ~= character then
        if Config.AutoEquip then pcall(function() humanoid:EquipTool(tool) end) end
        return false
    end
    local ok = Core:ActivateSeaEventSkill(key)
    if ok then
        State.LastSkill = seaOpNow()
        seaOpRecordCombat(target, "Skill", category .. " " .. key)
        return true
    end
    return false
end

local function seaOpCombatStep(target)
    if not Config.SeaCombatAssist or not target then return false end
    if not seaOpTargetValid(target) then return false end
    local snapshot = seaOpRefreshTargetSnapshot(target)
    if not snapshot then return false end
    local profile = seaOpGetProfile(snapshot)
    local kind = seaOpNormalizeKind(snapshot.Kind)
    if kind == "Sea Beast" and Config.SeaCombatSeaBeastFocus then
        if seaOpIsSubmerged(snapshot) then
            seaOpNotify("SeaBeastSubmerged", "Sea Beast", "Target appears submerged; attack paused until it surfaces.", 10)
            return false
        end
    end
    if kind == "Terrorshark" and Config.SeaCombatTerrorsharkDodge then
        local dodge = Core:GetSeaEventDodgeState()
        if dodge then
            local position = Core:GetSeaEventDodgePosition()
            if position then
                SeaOperations.LastDodgePosition = position
                SeaOperations.LastDodgeAt = seaOpNow()
            end
            return false
        end
    end
    if kind == "Leviathan" and Config.SeaCombatLeviathanSegments then
        local segment = expeditionGetLeviathanPriorityPart()
        if segment and segment.Model and segment.Root then
            snapshot.Model = segment.Model
            snapshot.Root = segment.Root
            snapshot.Position = segment.Root.Position
            snapshot.Distance = seaOpDistance(segment.Root.Position, seaOpPlayerPosition())
            snapshot.Health = segment.Health
            snapshot.FocusSegment = segment.Name
        end
    end
    seaOpEquipPreferredWeapon(snapshot)
    if Config.SeaCombatApproach and snapshot.Distance <= Config.SeaCombatMaxApproach
        and snapshot.Distance > (profile.StopDistance or Config.SeaCombatStopDistance) then
        local destination = seaOpGetCombatPosition(snapshot)
        if destination and not Core.Jobs["SeaOperationsCombatApproach"] then
            expeditionStartMove("SeaOperationsCombatApproach", function()
                local latest = seaOpRefreshTargetSnapshot(snapshot)
                if not latest then return nil end
                return latest.Root
            end, 7)
        end
    end
    if Config.SeaCombatReposition and snapshot.Distance < Config.SeaCombatRepositionDistance then
        local destination = seaOpGetCombatPosition(snapshot)
        if destination and not Core.Jobs["SeaOperationsReposition"] then
            expeditionStartMove("SeaOperationsReposition", function()
                return destination
            end, 6)
        end
    end
    seaOpActivateWeapon(snapshot)
    seaOpActivateSkills(snapshot)
    return true
end

local function seaOpSelectByButton(kind)
    local target = seaOpFindByKind(kind)
    if not target then
        GodLib:NotifyInfo("Sea Operations", "No " .. tostring(kind) .. " target detected.", 5)
        return false
    end
    if seaOpSetTarget(target, "Manual " .. kind .. " selection") then
        GodLib:NotifySuccess("Sea Operations", kind .. " target selected.", 4)
        return true
    end
    return false
end

local function seaOpCycleTarget(direction)
    local targets = seaOpGetAllTargets()
    if #targets == 0 then
        seaOpClearTarget("No targets available")
        return false
    end
    local currentIndex = 0
    for index, target in ipairs(targets) do
        if State.Target and target.Model == State.Target.Model then
            currentIndex = index
            break
        end
    end
    local nextIndex = currentIndex + (direction or 1)
    if nextIndex > #targets then nextIndex = 1 end
    if nextIndex < 1 then nextIndex = #targets end
    return seaOpSetTarget(targets[nextIndex], "Manual target cycle")
end

local function seaOpGetTargetHealthHistory()
    local target = State.Target
    if not target or not target.Model then return "No target selected" end
    local current = Core:GetSeaEventHealth(target.Model)
    local telemetry = SeaOperations.Telemetry[target.Model]
    local previous = telemetry and telemetry.Health or nil
    local lines = {
        "Target: " .. target.Model.Name,
        "Current health: " .. tostring(current or "Unknown"),
        "Previous sample: " .. tostring(previous or "Unknown"),
        "Health changed: " .. tostring(previous ~= nil and current ~= previous),
        "Last sample: " .. tostring(telemetry and telemetry.Updated or "None")
    }
    return table.concat(lines, "\n")
end

local function seaOpFindResourceObjects()
    local result = {}
    local seen = {}
    local roots = {
        Workspace:FindFirstChild("Map"),
        Workspace:FindFirstChild("_WorldOrigin"),
        Workspace:FindFirstChild("ChestModels"),
        Workspace:FindFirstChild("Resources")
    }
    local budget = Config.SeaOperationScanBudget
    local examined = 0
    for _, root in ipairs(roots) do
        if root then
            local descendants = root:GetDescendants()
            for _, object in ipairs(descendants) do
                examined += 1
                if examined > budget then break end
                if Config.SeaResourceNames[object.Name] then
                    local part = object:IsA("BasePart") and object
                        or (object:IsA("Model") and (object.PrimaryPart or object:FindFirstChildWhichIsA("BasePart", true)))
                    if part and not seen[object] then
                        seen[object] = true
                        table.insert(result, {
                            Object = object,
                            Part = part,
                            Name = object.Name,
                            Position = part.Position,
                            Distance = seaOpDistance(part.Position, seaOpPlayerPosition()),
                            ClassName = object.ClassName
                        })
                    end
                end
            end
        end
        if examined > budget then break end
    end
    table.sort(result, function(a, b) return a.Distance < b.Distance end)
    return result
end

local function seaOpScanResources(force)
    local now = seaOpNow()
    if not force and now - SeaOperations.LastResourceScan < Config.SeaResourceInterval then
        return SeaOperations.Resources
    end
    SeaOperations.LastResourceScan = now
    local resources = seaOpFindResourceObjects()
    local previous = SeaOperations.ResourceByName
    local current = {}
    for _, resource in ipairs(resources) do
        local key = resource.Name .. ":" .. tostring(resource.Object)
        current[key] = resource
        if not previous[key] then
            SeaOperations.SessionStats.ResourcesSeen += 1
            seaOpRecord("Resource", resource.Name, tostring(math.floor(resource.Distance)) .. " studs")
            if Config.SeaResourceAlert and resource.Distance <= Config.SeaResourceAlertDistance then
                seaOpNotify("Resource_" .. key, "Sea resource", resource.Name .. " detected nearby.", 25)
            end
        end
    end
    SeaOperations.ResourceByName = current
    SeaOperations.Resources = resources
    return resources
end

local function seaOpGetResourceReport()
    local resources = seaOpScanResources(true)
    local lines = {}
    for index, resource in ipairs(resources) do
        if index > 30 then break end
        table.insert(lines, string.format("%d. %s | %d studs | %s",
            index, resource.Name, math.floor(resource.Distance), resource.ClassName))
    end
    return #lines > 0 and table.concat(lines, "\n") or "No recognized resources detected"
end

local function seaOpApproachNearestResource()
    if not Config.SeaResourceAutoApproach then return false end
    local resources = seaOpScanResources(true)
    local resource = resources[1]
    if not resource or not resource.Part then return false end
    if resource.Distance <= Config.SeaResourceApproachDistance then
        seaOpRecord("Resource Reached", resource.Name, "Within interaction radius")
        return true
    end
    if Core.Jobs["SeaOperationsResourceApproach"] then return false end
    expeditionStartMove("SeaOperationsResourceApproach", function()
        if not seaOpIsAlive(resource.Part) then return nil end
        return resource.Part
    end, Config.SeaResourceApproachHeight, function()
        seaOpRecord("Resource Arrival", resource.Name, "Navigation reached resource")
    end)
    return true
end

local function seaOpGetZonePosition(name)
    local zone = Core:GetSeaZonePosition(name)
    if typeof(zone) == "Vector3" then return zone end
    if type(zone) == "table" and typeof(zone.Position) == "Vector3" then return zone.Position end
    return nil
end

local function seaOpBuildRoute(name)
    local route = {}
    local zonePosition = seaOpGetZonePosition(name)
    if zonePosition then
        table.insert(route, {Name = name, Position = zonePosition, StopDistance = Config.SeaRouteStopDistance})
    end
    if name == "Level 6" then
        local endless = Core.SeaEvent and Core.SeaEvent.EndlessSeaPoint
        if typeof(endless) == "Vector3" then
            table.insert(route, {Name = "Endless Sea", Position = endless, StopDistance = 900})
        end
    end
    return route
end

local function seaOpSetRoute(route)
    if type(route) ~= "table" then return false end
    local valid = {}
    for _, waypoint in ipairs(route) do
        if type(waypoint) == "table" and typeof(waypoint.Position) == "Vector3" then
            table.insert(valid, {
                Name = tostring(waypoint.Name or ("Waypoint " .. tostring(#valid + 1))),
                Position = waypoint.Position,
                StopDistance = tonumber(waypoint.StopDistance) or Config.SeaRouteStopDistance
            })
        end
    end
    SeaOperations.Route = valid
    SeaOperations.RouteIndex = 1
    return #valid > 0
end

local function seaOpStartRoute()
    if Core.Jobs["SeaOperationsRoute"] then return false end
    if #SeaOperations.Route == 0 then
        if Config.SeaRouteUseZones then
            seaOpSetRoute(seaOpBuildRoute(Config.SeaOperationRouteName))
        end
    end
    if #SeaOperations.Route == 0 then
        GodLib:NotifyInfo("Sea Route", "No valid route or zone selected.", 5)
        return false
    end
    Core:StartJob("SeaOperationsRoute", function(job)
        while Core:IsActive(job) and Config.SeaRouteEnabled do
            if not seaOpSeaAllowed() then
                updatePilotStatus("Route paused: Third Sea guard")
                break
            end
            local boat = Core:FindPlayerBoat()
            if not boat then
                updatePilotStatus("Route waiting for boat")
                task.wait(1)
            else
                local waypoint = SeaOperations.Route[SeaOperations.RouteIndex]
                if not waypoint then
                    if Config.SeaRouteLoop then
                        SeaOperations.RouteIndex = 1
                        waypoint = SeaOperations.Route[1]
                    else
                        break
                    end
                end
                if waypoint then
                    local root = Core:GetBoatRoot(boat)
                    if not root then break end
                    local _, humanoid = Core:GetCharacter()
                    if humanoid and humanoid.SeatPart ~= Core:GetBoatSeat(boat) then
                        Core:SitInBoat(boat, job)
                        task.wait(0.2)
                    end
                    local reached = seaOpDistance(root.Position, waypoint.Position) <= waypoint.StopDistance
                    if reached then
                        SeaOperations.SessionStats.RouteArrivals += 1
                        seaOpRecord("Route Arrival", waypoint.Name, "Waypoint reached")
                        updatePilotStatus("Route: reached " .. waypoint.Name)
                        task.wait(Config.SeaRouteWaypointPause)
                        SeaOperations.RouteIndex += 1
                    else
                        Core:DriveBoatStep(boat, waypoint.Position, waypoint.StopDistance, {})
                    end
                end
            end
            task.wait(0.12)
        end
        local boat = Core:FindPlayerBoat()
        if boat then Core:StopBoat(boat) end
    end, function()
        SeaOperations.RouteJob = nil
    end)
    SeaOperations.RouteJob = true
    return true
end

local function seaOpStopRoute()
    Config.SeaRouteEnabled = false
    Core:StopJob("SeaOperationsRoute")
    SeaOperations.RouteJob = nil
    local boat = Core:FindPlayerBoat()
    if boat then Core:StopBoat(boat) end
end

local function seaOpGetRouteReport()
    local lines = {
        "Route enabled: " .. tostring(Config.SeaRouteEnabled),
        "Route name: " .. tostring(Config.SeaOperationRouteName),
        "Waypoint count: " .. tostring(#SeaOperations.Route),
        "Current index: " .. tostring(SeaOperations.RouteIndex)
    }
    for index, waypoint in ipairs(SeaOperations.Route) do
        table.insert(lines, string.format("%d. %s | %s | %d studs",
            index, waypoint.Name, tostring(waypoint.Position), waypoint.StopDistance))
    end
    return table.concat(lines, "\n")
end

local function seaOpGetSessionReport()
    local stats = {}
    for key, value in pairs(SeaOperations.SessionStats) do
        table.insert(stats, tostring(key) .. ": " .. tostring(value))
    end
    table.sort(stats)
    table.insert(stats, 1, "Session seconds: " .. tostring(os.time() - SeaOperations.SessionStarted))
    table.insert(stats, "Target: " .. tostring(SeaOperations.LastTargetName or "None"))
    table.insert(stats, "Target kind: " .. tostring(SeaOperations.LastTargetKind or "None"))
    table.insert(stats, "Recent errors: " .. tostring(#SeaOperations.Errors))
    return table.concat(stats, "\n")
end

local function seaOpGetErrorReport()
    local lines = {}
    for index = math.max(1, #SeaOperations.Errors - 19), #SeaOperations.Errors do
        local item = SeaOperations.Errors[index]
        table.insert(lines, os.date("%H:%M:%S", item.At) .. " | " .. item.Scope .. " | " .. item.Error)
    end
    return #lines > 0 and table.concat(lines, "\n") or "No errors recorded"
end

local function seaOpGetHistoryReport()
    local lines = {}
    for index = math.max(1, #SeaOperations.TargetHistory - 24), #SeaOperations.TargetHistory do
        local item = SeaOperations.TargetHistory[index]
        table.insert(lines, string.format("%s | %s | %s: %s",
            os.date("%H:%M:%S", item.Time), item.Category, item.Name, item.Detail))
    end
    return #lines > 0 and table.concat(lines, "\n") or "No Sea Operations events recorded"
end

local function seaOpUpdateTelemetry()
    local target = State.Target
    if target and seaOpTargetValid(target) then
        local snapshot = seaOpRefreshTargetSnapshot(target)
        if snapshot then
            State.Target = snapshot
            local changed, health = seaOpTargetHealthChanged(snapshot)
            if changed then
                seaOpRecord("Target Health", snapshot.Model.Name, "Health now " .. tostring(health))
            end
        end
    end
    seaOpUpdateBoatTelemetry()
end

local function seaOpUpdate()
    if not State.Running or not Config.SeaOperationsEnabled or not SeaOperations.Enabled then return end
    if not seaOpSeaAllowed() then return end
    local now = seaOpNow()
    if now - SeaOperations.LastUpdate < 0.25 then return end
    SeaOperations.LastUpdate = now
    if Config.SeaThreatMonitor then
        local ok, err = pcall(seaOpThreatScan)
        if not ok then seaOpError("Threat scan", err) end
    end
    if Config.SeaOperationAutoSelectTarget then
        local ok, err = pcall(seaOpSelectTarget, false)
        if not ok then seaOpError("Target selection", err) end
    end
    if now - SeaOperations.LastTelemetry >= 1 then
        SeaOperations.LastTelemetry = now
        local ok, err = pcall(seaOpUpdateTelemetry)
        if not ok then seaOpError("Telemetry", err) end
    end
    if Config.SeaBoatTelemetry and now - SeaOperations.LastBoatScan >= 2 then
        SeaOperations.LastBoatScan = now
        local status = seaOpUpdateBoatTelemetry()
        if Config.SeaBoatStuckMonitor then
            local stuck = seaOpDetectStuckBoat(status)
            if stuck then seaOpRecoverBoat(status) end
        end
    end
    if Config.SeaResourceMonitor then
        local ok, err = pcall(seaOpScanResources, false)
        if not ok then seaOpError("Resource scan", err) end
    end
    if Config.SeaResourceAutoApproach then
        local ok, err = pcall(seaOpApproachNearestResource)
        if not ok then seaOpError("Resource approach", err) end
    end
    if Config.SeaCombatAssist and State.Target then
        local ok, err = pcall(seaOpCombatStep, State.Target)
        if not ok then seaOpError("Combat assist", err) end
    end
end

local function seaOpSetEnabled(value)
    Config.SeaOperationsEnabled = value
    SeaOperations.Enabled = value
    if not value then
        seaOpStopRoute()
        expeditionStopJob("SeaOperationsCombatApproach")
        expeditionStopJob("SeaOperationsReposition")
        expeditionStopJob("SeaOperationsResourceApproach")
    end
end

local function seaOpStopAll()
    Config.SeaOperationsEnabled = false
    Config.SeaCombatAssist = false
    Config.SeaCombatApproach = false
    Config.SeaCombatAutoAttack = false
    Config.SeaCombatAutoSkills = false
    Config.SeaResourceAutoApproach = false
    Config.SeaRouteEnabled = false
    Config.SeaBoatRecoveryEnabled = false
    seaOpStopRoute()
    expeditionStopJob("SeaOperationsCombatApproach")
    expeditionStopJob("SeaOperationsReposition")
    expeditionStopJob("SeaOperationsResourceApproach")
    local boat = Core:FindPlayerBoat()
    if boat then Core:StopBoat(boat) end
    GodLib:NotifyInfo("Sea Operations", "All Sea Operations movement and combat assists stopped.", 5)
end

local function seaOpManualRefresh()
    SeaOperations.LastThreatScan = 0
    SeaOperations.LastResourceScan = 0
    pcall(seaOpThreatScan)
    pcall(seaOpScanResources, true)
    pcall(seaOpUpdateTelemetry)
    seaOpRecord("Manual Refresh", "Sea Operations", "Full scan requested")
    GodLib:NotifySuccess("Sea Operations", "Threats, resources and telemetry refreshed.", 4)
end



local SeaNavigation = {
    Version = "1.0.0",
    Active = true,
    Token = 0,
    Connections = {},
    BoatMemory = setmetatable({}, {__mode = "k"}),
    Settings = {
        Smooth = true,
        Flat = true,
        CruiseHeight = 35,
        MaxCruiseHeight = 700,
        Speed = 90,
        MaxSpeed = 90,
        LiftEnabled = true,
        ObstacleEnabled = true,
        OrbitEnabled = true,
        RecoveryEnabled = true,
        CollisionOptimization = true,
        SeatRetry = true,
        Timeout = 300,
        ArrivalDistance = 200,
        StuckDistance = 5,
        StuckSeconds = 5,
        ReboardTimeout = 2,
        LiftSteps = {0, 450, 800, 1200},
        LiftInterval = 0.15,
        RaycastHeight = {4, 30, 70},
        RaycastLength = 260,
        ReverseThrottle = -0.55,
        ForwardThrottle = 1,
        SteeringGain = 2.2,
        MinimumSteer = 0.08,
        MaximumSteer = 1,
        VerticalSpeed = 90,
        MaximumVerticalDelta = 200,
        BoatCollisionRefresh = 2,
        CharacterCollisionRefresh = 0.15,
        StatusInterval = 1,
        ProgressInterval = 0.5,
        RecoveryCooldown = 8,
        OrbitTurnGain = 0.8,
        OrbitMinimumTurn = 0.05,
        OrbitMaximumTurn = 0.7,
        OwnershipCheck = true,
        ForceVelocityReset = true,
        RestoreCollisions = true,
        RequireSeatWeld = true,
        RequireAliveCharacter = true,
        RequireBoatParent = true,
        IgnoreWater = true,
        RespectCanCollide = true,
        RaycastRetries = 3,
        RouteSmoothing = true,
        RouteSmoothingFactor = 0.22,
        RouteWaypointDistance = 180,
        RouteReplanDistance = 90,
        RouteMaxDeviation = 900,
        RouteMinimumDistance = 20,
        RouteMaximumDistance = 1000000,
        RouteSafetyMargin = 80,
        RouteHeightMargin = 45,
        RouteMaxSlope = 0.75,
        RouteAvoidanceSide = 1,
        RouteAvoidanceDuration = 1.5,
        RouteAvoidanceCooldown = 0.3,
        RouteReverseDuration = 1.4,
        RouteReverseCooldown = 2,
        RouteProgressGrace = 2,
        RouteProgressSamples = 4,
        RouteProgressMinimum = 3,
        RouteArrivalSamples = 2,
        RouteTargetSamples = 3,
        RouteMaximumTurn = 0.95,
        RouteTurnDeadzone = 0.04,
        RouteThrottleDeadzone = 0.12,
        RouteThrottleSlowAngle = 1.9,
        RouteThrottleReverseAngle = 2.45,
        RouteObstacleSlowdown = 0.35,
        RouteObstacleReverse = -0.2,
        RouteObstacleSteer = 0.85,
        RouteObstacleClearance = 120,
        RouteObstacleVerticalClearance = 18,
        RouteObstacleRetry = 0.25,
        RouteObstacleMemory = 2.5,
        RouteObstacleMaxMemory = 6,
        RouteBoatLiftMaximum = 1200,
        RouteBoatLiftMinimum = 0,
        RouteBoatLiftStep = 450,
        RouteBoatLiftCooldown = 15,
        RouteSeatRetryInterval = 0.2,
        RouteSeatRetryCount = 3,
        RouteSeatWeldGrace = 2,
        RouteCharacterOffset = 2.5,
        RouteCharacterApproachHeight = 20,
        RouteCharacterFarDistance = 2000,
        RouteCharacterNearDistance = 12,
        RouteCharacterFlyHeight = 30,
        RouteCharacterDealerHeight = 30,
        RouteCharacterBoatHeight = 3,
        RouteCharacterFarBoatHeight = 20,
        RouteCharacterTeleportThreshold = 3000,
        RouteCharacterTeleportDistance = 1500,
        RouteCharacterMoveTolerance = 8,
        RouteCharacterMoveTimeout = 30,
        RouteHealthMinimum = 0,
        RouteHealthMaximum = 100,
        RouteHealthWarning = 0.2,
        RouteHealthCritical = 0.08,
        RouteHealthStop = true,
        RouteNetworkOwnerDistance = 2000,
        RouteNetworkOwnerRetry = 1,
        RouteNetworkOwnerGrace = 3,
        RouteCleanupRetry = 3,
        RouteCleanupDelay = 0.1,
        RouteCleanupTimeout = 2,
        RouteHeartbeatInterval = 0.05,
        RouteWaitInterval = 0.1,
        RouteYieldInterval = 0.2,
        RouteStatusHistory = 30,
        RoutePositionHistory = 12,
        RouteEventHistory = 50,
        RouteMaximumRetries = 5,
        RouteErrorCooldown = 2,
        RouteWarnCooldown = 5,
        RouteDebug = false
    },
    Telemetry = {
        State = "Idle",
        Substate = "None",
        Destination = nil,
        CurrentPosition = nil,
        Distance = 0,
        Speed = 0,
        VerticalSpeed = 0,
        Lift = 0,
        Orbiting = false,
        Obstacle = false,
        Stuck = false,
        Recovery = "None",
        LastError = nil,
        LastUpdated = 0,
        StartedAt = 0,
        FinishedAt = 0,
        TotalDistance = 0,
        TotalRecoveries = 0,
        TotalReboards = 0,
        TotalObstacles = 0,
        TotalRouteChanges = 0,
        TotalArrivals = 0,
        TotalCompletedRoutes = 0,
        TotalInterruptedRoutes = 0,
        TotalTimeouts = 0,
        TotalCancellations = 0,
        TotalErrors = 0,
        LastArrival = 0,
        LastObstacle = 0,
        LastRecovery = 0,
        LastReboard = 0,
        LastProgress = 0,
        LastStatus = 0,
        LastTarget = nil,
        LastBoat = nil,
        LastBoatHealth = nil,
        LastBoatHealthPercent = nil,
        LastSeat = nil,
        LastSeatWeld = false,
        LastOwner = false,
        LastReason = "Not started"
    },
    History = {},
    RouteProfiles = {
        SeaEvent = {Arrival = 200, Height = 35, Speed = 90, Smooth = true, Flat = true, Orbit = false},
        Leviathan = {Arrival = 250, Height = 15, Speed = 90, Smooth = true, Flat = true, Orbit = false},
        SeaBeast = {Arrival = 180, Height = 30, Speed = 80, Smooth = true, Flat = true, Orbit = false},
        Ship = {Arrival = 150, Height = 40, Speed = 85, Smooth = true, Flat = true, Orbit = false},
        Patrol = {Arrival = 90, Height = 30, Speed = 65, Smooth = true, Flat = true, Orbit = true},
        EndlessSea = {Arrival = 300, Height = 0, Speed = 90, Smooth = true, Flat = true, Orbit = false},
        Dealer = {Arrival = 12, Height = 30, Speed = 70, Smooth = false, Flat = true, Orbit = false},
        Recovery = {Arrival = 40, Height = 25, Speed = 45, Smooth = true, Flat = true, Orbit = false}
    },
    ObstacleProfiles = {
        Default = {Distance = 260, Height = {4, 30, 70}, Clearance = 120, Slowdown = 0.35},
        Island = {Distance = 320, Height = {4, 30, 70}, Clearance = 180, Slowdown = 0.25},
        Ship = {Distance = 220, Height = {4, 20, 45}, Clearance = 100, Slowdown = 0.4},
        SeaBeast = {Distance = 160, Height = {4, 18, 35}, Clearance = 80, Slowdown = 0.5},
        Leviathan = {Distance = 300, Height = {4, 30, 70}, Clearance = 150, Slowdown = 0.3},
        Patrol = {Distance = 180, Height = {4, 25, 55}, Clearance = 90, Slowdown = 0.4}
    },
    StateTransitions = {
        Idle = {"Preparing", "Stopped", "Error"},
        Preparing = {"Boarding", "Navigating", "Stopped", "Error"},
        Boarding = {"Navigating", "Reboarding", "Stopped", "Error"},
        Navigating = {"Avoiding", "Lifting", "Recovering", "Arrived", "Stopped", "Timeout", "Error"},
        Avoiding = {"Navigating", "Recovering", "Stopped", "Error"},
        Lifting = {"Navigating", "Recovering", "Stopped", "Error"},
        Recovering = {"Reboarding", "Navigating", "Stopped", "Error"},
        Reboarding = {"Navigating", "Recovering", "Stopped", "Error"},
        Arrived = {"Preparing", "Stopped", "Idle"},
        Timeout = {"Preparing", "Stopped", "Idle"},
        Stopped = {"Preparing", "Idle"},
        Error = {"Preparing", "Stopped", "Idle"}
    }
}

function SeaNavigation:Now()
    return os.clock()
end

function SeaNavigation:Log(message)
    if self.Settings.RouteDebug then
        Core:Log("[SeaNavigation] " .. tostring(message))
    end
end

function SeaNavigation:Record(kind, detail)
    local item = {
        Time = os.time(),
        Clock = self:Now(),
        Kind = tostring(kind or "Info"),
        Detail = tostring(detail or "")
    }
    table.insert(self.History, item)
    while #self.History > self.Settings.RouteEventHistory do
        table.remove(self.History, 1)
    end
    self.Telemetry.LastReason = item.Detail
    return item
end

function SeaNavigation:SetState(state, detail)
    local previous = self.Telemetry.State
    if previous ~= state then
        local allowed = self.StateTransitions[previous]
        local valid = not allowed
        if allowed then
            for _, candidate in ipairs(allowed) do
                if candidate == state then
                    valid = true
                    break
                end
            end
        end
        if not valid then
            self:Log("Transition accepted as recovery: " .. tostring(previous) .. " -> " .. tostring(state))
        end
        self.Telemetry.State = state
        self:Record("State", tostring(previous) .. " -> " .. tostring(state) .. " / " .. tostring(detail or ""))
    end
    self.Telemetry.Substate = tostring(detail or "None")
    self.Telemetry.LastUpdated = self:Now()
    return true
end

function SeaNavigation:Clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

function SeaNavigation:Flat(vector)
    if typeof(vector) ~= "Vector3" then return nil end
    return Vector3.new(vector.X, 0, vector.Z)
end

function SeaNavigation:Distance(a, b)
    if typeof(a) ~= "Vector3" or typeof(b) ~= "Vector3" then
        return math.huge
    end
    return (self:Flat(a) - self:Flat(b)).Magnitude
end

function SeaNavigation:Unit(vector, fallback)
    if typeof(vector) ~= "Vector3" then
        return fallback or Vector3.new(0, 0, -1)
    end
    local flat = self:Flat(vector)
    if flat.Magnitude < 0.001 then
        return fallback or Vector3.new(0, 0, -1)
    end
    return flat.Unit
end

function SeaNavigation:IsAlive(instance)
    return instance ~= nil and instance.Parent ~= nil
end

function SeaNavigation:GetCharacter()
    local character, humanoid, root = Core:GetCharacter()
    if not character or not humanoid or not root then return nil end
    return character, humanoid, root
end

function SeaNavigation:GetSeat(boat)
    if not self:IsAlive(boat) then return nil end
    return Core:GetBoatSeat(boat)
end

function SeaNavigation:GetRoot(boat)
    if not self:IsAlive(boat) then return nil end
    return Core:GetBoatRoot(boat)
end

function SeaNavigation:GetBoatMemory(boat)
    if not boat then return {} end
    local memory = self.BoatMemory[boat]
    if not memory then
        memory = {
            StartedAt = self:Now(),
            LastPosition = nil,
            LastProgressAt = self:Now(),
            LastDistance = math.huge,
            LastDestination = nil,
            LastDestinationAt = 0,
            LastObstacleAt = 0,
            LastObstaclePosition = nil,
            ObstacleSide = 1,
            ObstacleUntil = 0,
            LastLiftAt = 0,
            LiftIndex = 1,
            Lift = 0,
            LastRecoveryAt = 0,
            RecoveryUntil = 0,
            RecoverySide = 1,
            LastReboardAt = 0,
            ReboardAttempts = 0,
            ArrivalSamples = 0,
            ProgressSamples = {},
            PositionSamples = {},
            CollisionParts = {},
            CharacterCollisionParts = {},
            Seat = nil,
            Boat = boat,
            LastSpeed = 0,
            LastVerticalSpeed = 0,
            LastError = nil,
            LastStatus = "Created",
            LastStatusAt = 0,
            LastTarget = nil,
            OrbitAngle = nil,
            OrbitCenter = nil,
            OrbitRadius = nil,
            OrbitLastUpdate = 0,
            OrbitDirection = 1,
            LastRaycast = nil,
            LastRaycastAt = 0,
            LastHealth = nil,
            LastHealthAt = 0,
            LastOwnerCheck = 0,
            HasOwnership = false,
            HasSeatWeld = false,
            IsRunning = false,
            IsStopped = false,
            Token = 0
        }
        self.BoatMemory[boat] = memory
    end
    return memory
end

function SeaNavigation:GetHealth(boat)
    local health = Core:GetBoatHealth(boat)
    if not health then return nil, nil end
    local maximum
    local humanoid = boat and boat:FindFirstChildOfClass("Humanoid")
    if humanoid then
        maximum = humanoid.MaxHealth
    end
    if not maximum or maximum <= 0 then
        local maxValue = boat and (boat:FindFirstChild("MaxHealth") or boat:FindFirstChild("MaxHP"))
        if maxValue and (maxValue:IsA("NumberValue") or maxValue:IsA("IntValue")) then
            maximum = maxValue.Value
        end
    end
    if not maximum or maximum <= 0 then maximum = 100 end
    return health, self:Clamp(health / maximum, 0, 1)
end

function SeaNavigation:GetSeatWeld(seat)
    if not seat then return nil end
    return seat:FindFirstChild("SeatWeld")
end

function SeaNavigation:IsSeated(boat, humanoid)
    local seat = self:GetSeat(boat)
    if not seat or not humanoid then return false end
    local weld = self:GetSeatWeld(seat)
    return humanoid.SeatPart == seat and (not self.Settings.RequireSeatWeld or weld ~= nil)
end

function SeaNavigation:CheckOwnership(seat, memory)
    if not self.Settings.OwnershipCheck then return true end
    if not seat then return false end
    local now = self:Now()
    if memory and now - (memory.LastOwnerCheck or 0) < self.Settings.RouteNetworkOwnerRetry then
        return memory.HasOwnership == true
    end
    if memory then memory.LastOwnerCheck = now end
    local owner = false
    if type(isnetworkowner) == "function" then
        local ok, result = pcall(isnetworkowner, seat)
        owner = ok and result == true
    elseif type(getnetworkowner) == "function" then
        local ok, result = pcall(getnetworkowner, seat)
        owner = ok and result == player
    else
        owner = true
    end
    if memory then memory.HasOwnership = owner end
    self.Telemetry.LastOwner = owner
    return owner
end

function SeaNavigation:BuildRaycastParams(boat, character)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.IgnoreWater = self.Settings.IgnoreWater
    pcall(function() params.RespectCanCollide = self.Settings.RespectCanCollide end)
    local excluded = {}
    if boat then table.insert(excluded, boat) end
    if character then table.insert(excluded, character) end
    local effects = Workspace:FindFirstChild("_Effects")
    if effects then table.insert(excluded, effects) end
    params.FilterDescendantsInstances = excluded
    return params
end

function SeaNavigation:Raycast(origin, direction, params)
    if typeof(origin) ~= "Vector3" or typeof(direction) ~= "Vector3" then return nil end
    local ok, result = pcall(Workspace.Raycast, Workspace, origin, direction, params)
    if ok then return result end
    self.Telemetry.LastError = tostring(result)
    return nil
end

function SeaNavigation:GetObstacleProfile(kind)
    return self.ObstacleProfiles[kind] or self.ObstacleProfiles.Default
end

function SeaNavigation:ScanObstacle(position, direction, params, kind)
    if not self.Settings.ObstacleEnabled then return nil end
    local profile = self:GetObstacleProfile(kind)
    local unit = self:Unit(direction)
    local best
    for _, height in ipairs(profile.Height or self.Settings.RaycastHeight) do
        local origin = position + Vector3.new(0, height, 0)
        local result = self:Raycast(origin, unit * (profile.Distance or self.Settings.RaycastLength), params)
        if result and result.Instance and result.Instance.CanCollide then
            if not best or result.Distance < best.Distance then
                best = {
                    Instance = result.Instance,
                    Position = result.Position,
                    Normal = result.Normal,
                    Distance = result.Distance,
                    Height = height,
                    Material = result.Material
                }
            end
        end
    end
    return best
end

function SeaNavigation:FindGroundHeight(position, params)
    local origin = position + Vector3.new(0, 1500, 0)
    local direction = Vector3.new(0, -1600, 0)
    local result = self:Raycast(origin, direction, params)
    return result and result.Position.Y or nil
end

function SeaNavigation:GetSafeCruiseHeight(destination, seat, params, smooth)
    local desired = tonumber(self.Settings.CruiseHeight) or 35
    local ground = self:FindGroundHeight(destination, params)
    if ground then
        desired = math.max(desired, ground + self.Settings.RouteHeightMargin)
    end
    if smooth then
        desired = math.min(desired, self.Settings.MaxCruiseHeight)
    else
        desired = math.max(desired, 160)
    end
    if seat and seat.Position.Y > desired + 350 then
        desired = math.min(seat.Position.Y, self.Settings.MaxCruiseHeight)
    end
    return self:Clamp(desired, -50, self.Settings.MaxCruiseHeight)
end

function SeaNavigation:NormalizeDestination(destination, seat, options, params)
    if typeof(destination) ~= "Vector3" or not seat then return nil end
    options = options or {}
    local height = options.CruiseHeight
    if height == nil then
        height = self:GetSafeCruiseHeight(destination, seat, params, options.Smooth ~= false)
    end
    local normalized = Vector3.new(destination.X, height, destination.Z)
    if options.Flat == true then
        normalized = Vector3.new(destination.X, seat.Position.Y, destination.Z)
    end
    return normalized
end

function SeaNavigation:GetOrbitDestination(seat, options, memory)
    local orbit = options and options.Orbit
    if type(orbit) ~= "table" or typeof(orbit.Center) ~= "Vector3" then return nil end
    local center = orbit.Center
    local radius = self:Clamp(tonumber(orbit.Radius) or 800, 100, 10000)
    local current = seat.Position
    local offset = Vector3.new(current.X - center.X, 0, current.Z - center.Z)
    local angle = offset.Magnitude > 1 and math.atan2(offset.Z, offset.X) or 0
    local speed = tonumber(options.Speed) or self.Settings.Speed
    local turn = self:Clamp(speed * self.Settings.OrbitTurnGain / radius,
        self.Settings.OrbitMinimumTurn, self.Settings.OrbitMaximumTurn)
    local direction = memory.OrbitDirection or 1
    angle += turn * direction
    memory.OrbitAngle = angle
    memory.OrbitCenter = center
    memory.OrbitRadius = radius
    memory.OrbitLastUpdate = self:Now()
    local height = tonumber(options.CruiseHeight) or self.Settings.CruiseHeight
    return Vector3.new(center.X + math.cos(angle) * radius, height, center.Z + math.sin(angle) * radius)
end

function SeaNavigation:GetSteering(seat, destination, memory, options)
    local current = seat.Position
    local delta = Vector3.new(destination.X - current.X, 0, destination.Z - current.Z)
    local distance = delta.Magnitude
    if distance < 1 then return 0, 0, distance, Vector3.zero end
    local forward = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
    if forward.Magnitude < 0.05 then forward = Vector3.new(0, 0, -1) end
    forward = forward.Unit
    local desired = delta.Unit
    local dot = self:Clamp(forward:Dot(desired), -1, 1)
    local cross = forward:Cross(desired).Y
    local angle = math.atan2(cross, dot)
    local gain = tonumber(options.SteeringGain) or self.Settings.SteeringGain
    local steer = self:Clamp(angle * gain, -self.Settings.MaximumSteer, self.Settings.MaximumSteer)
    if math.abs(steer) < self.Settings.RouteTurnDeadzone then steer = 0 end
    local throttle = self.Settings.ForwardThrottle
    if math.abs(angle) >= self.Settings.RouteThrottleReverseAngle then
        throttle = self.Settings.ReverseThrottle
    elseif math.abs(angle) >= self.Settings.RouteThrottleSlowAngle then
        throttle = self.Settings.RouteObstacleSlowdown
    end
    return throttle, steer, distance, desired
end

function SeaNavigation:UpdateProgress(memory, position, distance)
    local now = self:Now()
    if not memory.LastPosition then
        memory.LastPosition = position
        memory.LastProgressAt = now
        memory.LastDistance = distance
        return true
    end
    local moved = self:Distance(position, memory.LastPosition)
    local improved = distance < (memory.LastDistance or math.huge) - 2
    if moved >= self.Settings.StuckDistance or improved then
        memory.LastPosition = position
        memory.LastProgressAt = now
        memory.LastDistance = distance
        table.insert(memory.ProgressSamples, {Time = now, Distance = distance, Position = position})
        while #memory.ProgressSamples > self.Settings.RouteProgressSamples do
            table.remove(memory.ProgressSamples, 1)
        end
        return true
    end
    return now - (memory.LastProgressAt or now) < self.Settings.StuckSeconds
end

function SeaNavigation:IsStuck(memory)
    if not memory then return false end
    return self:Now() - (memory.LastProgressAt or self:Now()) >= self.Settings.StuckSeconds
end

function SeaNavigation:NextLift(memory)
    if not self.Settings.LiftEnabled then return 0 end
    local now = self:Now()
    if now - (memory.LastLiftAt or 0) < self.Settings.LiftInterval then
        return memory.Lift or 0
    end
    memory.LastLiftAt = now
    memory.LiftIndex = math.min((memory.LiftIndex or 1) + 1, #self.Settings.LiftSteps)
    memory.Lift = self.Settings.LiftSteps[memory.LiftIndex] or 0
    self.Telemetry.Lift = memory.Lift
    self:Record("Boat Lift", "Lift adjusted to " .. tostring(memory.Lift))
    return memory.Lift
end

function SeaNavigation:ResetLift(memory)
    if not memory then return end
    memory.LiftIndex = 1
    memory.Lift = 0
    self.Telemetry.Lift = 0
end

function SeaNavigation:BeginAvoidance(memory, obstacle)
    if not memory or not obstacle then return false end
    local now = self:Now()
    if now - (memory.LastObstacleAt or 0) < self.Settings.RouteAvoidanceCooldown then
        return false
    end
    memory.LastObstacleAt = now
    memory.LastObstaclePosition = obstacle.Position
    memory.ObstacleSide = -(memory.ObstacleSide or 1)
    memory.ObstacleUntil = now + self.Settings.RouteAvoidanceDuration
    self.Telemetry.TotalObstacles += 1
    self.Telemetry.LastObstacle = now
    self.Telemetry.Obstacle = true
    self:Record("Obstacle", obstacle.Instance and obstacle.Instance.Name or "Unknown")
    return true
end

function SeaNavigation:GetAvoidanceControls(memory, throttle, steer)
    if not memory or self:Now() >= (memory.ObstacleUntil or 0) then
        if memory then memory.ObstacleUntil = 0 end
        self.Telemetry.Obstacle = false
        return throttle, steer
    end
    self.Telemetry.Obstacle = true
    return self.Settings.RouteObstacleSlowdown,
        self:Clamp(memory.ObstacleSide * self.Settings.RouteObstacleSteer, -1, 1)
end

function SeaNavigation:BeginRecovery(memory, reason)
    if not memory or not self.Settings.RecoveryEnabled then return false end
    local now = self:Now()
    if now - (memory.LastRecoveryAt or 0) < self.Settings.RecoveryCooldown then return false end
    memory.LastRecoveryAt = now
    memory.RecoveryUntil = now + self.Settings.RouteReverseDuration
    memory.RecoverySide = -(memory.RecoverySide or 1)
    memory.LastProgressAt = now
    memory.LastPosition = nil
    memory.LastDistance = math.huge
    self.Telemetry.TotalRecoveries += 1
    self.Telemetry.LastRecovery = now
    self.Telemetry.Recovery = tostring(reason or "Stuck")
    self.Telemetry.Stuck = true
    self:SetState("Recovering", reason or "No progress")
    self:Record("Recovery", reason or "Stuck")
    return true
end

function SeaNavigation:GetRecoveryControls(memory)
    if not memory or self:Now() >= (memory.RecoveryUntil or 0) then
        self.Telemetry.Stuck = false
        self.Telemetry.Recovery = "None"
        return nil
    end
    return self.Settings.ReverseThrottle, memory.RecoverySide or 1
end

function SeaNavigation:CaptureCollisions(container, storage)
    if not container or not storage then return 0 end
    local count = 0
    for _, item in ipairs(container:GetDescendants()) do
        if item:IsA("BasePart") and item.CanCollide then
            storage[item] = true
            pcall(function() item.CanCollide = false end)
            count += 1
        end
    end
    return count
end

function SeaNavigation:RestoreCollisionTable(storage)
    if type(storage) ~= "table" then return 0 end
    local restored = 0
    for part, wasCollidable in pairs(storage) do
        if part and part.Parent and wasCollidable then
            pcall(function() part.CanCollide = true end)
            restored += 1
        end
        storage[part] = nil
    end
    return restored
end

function SeaNavigation:OptimizeCollisions(boat, character, memory)
    if not self.Settings.CollisionOptimization or not memory then return end
    local now = self:Now()
    if now - (memory.LastCollisionRefresh or 0) >= self.Settings.BoatCollisionRefresh then
        memory.LastCollisionRefresh = now
        self:CaptureCollisions(boat, memory.CollisionParts)
    end
    if now - (memory.LastCharacterCollisionRefresh or 0) >= self.Settings.CharacterCollisionRefresh then
        memory.LastCharacterCollisionRefresh = now
        self:CaptureCollisions(character, memory.CharacterCollisionParts)
    end
end

function SeaNavigation:RestoreCollisions(memory)
    if not memory or not self.Settings.RestoreCollisions then return end
    self:RestoreCollisionTable(memory.CollisionParts)
    self:RestoreCollisionTable(memory.CharacterCollisionParts)
end

function SeaNavigation:ApplyCruiseHeight(seat, destination, memory, deltaTime, options, params)
    local targetHeight = destination.Y
    local obstacleHeight = memory and memory.Lift or 0
    if obstacleHeight > 0 then
        targetHeight = math.max(targetHeight, obstacleHeight)
    end
    local currentY = seat.Position.Y
    local verticalRate = tonumber(options.VerticalSpeed) or self.Settings.VerticalSpeed
    local maximumChange = math.min(self.Settings.MaximumVerticalDelta, verticalRate * math.max(deltaTime, 0.01))
    local nextY = currentY
    if currentY < targetHeight then
        nextY = math.min(targetHeight, currentY + maximumChange)
    elseif currentY > targetHeight then
        nextY = math.max(targetHeight, currentY - maximumChange)
    end
    return nextY
end

function SeaNavigation:ApplySeatMotion(seat, position, lookVector, memory, deltaTime, options)
    if not seat or not seat.Parent then return false end
    if not self:CheckOwnership(seat, memory) then
        self.Telemetry.LastError = "Network ownership unavailable"
        return false
    end
    local ok = pcall(function()
        local look = self:Unit(lookVector, seat.CFrame.LookVector)
        seat.CFrame = CFrame.lookAt(position, position + look)
        if self.Settings.ForceVelocityReset then
            seat.AssemblyLinearVelocity = Vector3.zero
            seat.AssemblyAngularVelocity = Vector3.zero
        end
    end)
    if not ok then return false end
    return true
end

function SeaNavigation:ApplyOrbitMotion(seat, position, center, angle, memory)
    if not seat or not center then return false end
    if not self:CheckOwnership(seat, memory) then return false end
    local look = Vector3.new(-math.sin(angle), 0, math.cos(angle))
    return self:ApplySeatMotion(seat, position, look, memory, 0.05, {})
end

function SeaNavigation:CheckSeat(boat, seat, humanoid, memory)
    if not boat or not seat or not humanoid then return false end
    if not self:IsAlive(boat) or not self:IsAlive(seat) then return false end
    local weld = self:GetSeatWeld(seat)
    memory.HasSeatWeld = weld ~= nil
    self.Telemetry.LastSeatWeld = memory.HasSeatWeld
    if humanoid.SeatPart ~= seat then return false end
    if self.Settings.RequireSeatWeld and not weld then return false end
    return true
end

function SeaNavigation:TryReboard(boat, seat, humanoid, memory)
    if not self.Settings.SeatRetry or not boat or not seat or not humanoid then return false end
    local now = self:Now()
    if now - (memory.LastReboardAt or 0) < self.Settings.RouteSeatRetryInterval then return false end
    memory.LastReboardAt = now
    memory.ReboardAttempts = (memory.ReboardAttempts or 0) + 1
    if memory.ReboardAttempts > self.Settings.RouteSeatRetryCount then
        memory.ReboardAttempts = 0
        self.Telemetry.LastError = "Seat retry limit reached"
        self:Record("Seat Retry", "Retry limit reached")
        return false
    end
    pcall(function() humanoid.Sit = false end)
    task.wait(0.1)
    pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.GettingUp) end)
    task.wait(0.1)
    pcall(function() seat:Sit(humanoid) end)
    self.Telemetry.TotalReboards += 1
    self.Telemetry.LastReboard = now
    self:SetState("Reboarding", "Attempt " .. tostring(memory.ReboardAttempts))
    return true
end

function SeaNavigation:CheckBoatHealth(boat, memory)
    local health, percent = self:GetHealth(boat)
    memory.LastHealth = health
    memory.LastHealthAt = self:Now()
    self.Telemetry.LastBoatHealth = health
    self.Telemetry.LastBoatHealthPercent = percent
    if percent and percent <= self.Settings.RouteHealthCritical then
        self:Record("Critical Boat Health", tostring(math.floor(percent * 100)) .. "%")
        if self.Settings.RouteHealthStop then
            Core:StopBoat(boat)
            return false, "Boat health critical"
        end
    end
    return true, health
end

function SeaNavigation:UpdateTelemetry(boat, seat, destination, memory)
    if not seat then return end
    local position = seat.Position
    local distance = destination and self:Distance(position, destination) or 0
    local velocity = seat.AssemblyLinearVelocity
    self.Telemetry.CurrentPosition = position
    self.Telemetry.Destination = destination
    self.Telemetry.Distance = distance
    self.Telemetry.Speed = velocity.Magnitude
    self.Telemetry.VerticalSpeed = velocity.Y
    self.Telemetry.LastBoat = boat and boat.Name or nil
    self.Telemetry.LastSeat = seat.Name
    self.Telemetry.LastUpdated = self:Now()
    if memory then
        memory.LastSpeed = velocity.Magnitude
        memory.LastVerticalSpeed = velocity.Y
    end
end

function SeaNavigation:ValidateRoute(boat, seat, destination, options)
    if not self.Active then return false, "Navigation module disabled" end
    if not self:IsAlive(boat) then return false, "Boat unavailable" end
    if not self:IsAlive(seat) then return false, "VehicleSeat unavailable" end
    if typeof(destination) ~= "Vector3" then return false, "Destination must be Vector3" end
    if self:Distance(seat.Position, destination) > self.Settings.RouteMaximumDistance then
        return false, "Destination exceeds maximum route distance"
    end
    if options and options.ShouldStop then
        local ok, result = pcall(options.ShouldStop)
        if ok and result then return false, "Stop condition returned true" end
    end
    return true
end

function SeaNavigation:ComputeNextPosition(seat, destination, memory, options, params, deltaTime)
    local current = seat.Position
    local orbitPoint
    if options.Orbit and self.Settings.OrbitEnabled then
        orbitPoint = self:GetOrbitDestination(seat, options, memory)
    end
    local target = orbitPoint or destination
    local normalized = self:NormalizeDestination(target, seat, options, params)
    if not normalized then return nil end
    local throttle, steer, distance, desired = self:GetSteering(seat, normalized, memory, options)
    local obstacle = self:ScanObstacle(current, desired, params, options.ObstacleKind)
    if obstacle and distance > self.Settings.RouteObstacleClearance then
        self:BeginAvoidance(memory, obstacle)
    end
    throttle, steer = self:GetAvoidanceControls(memory, throttle, steer)
    local recoveryThrottle, recoverySteer = self:GetRecoveryControls(memory)
    if recoveryThrottle then
        throttle, steer = recoveryThrottle, recoverySteer
    end
    local progress = self:UpdateProgress(memory, current, distance)
    if not progress and self.Settings.RecoveryEnabled then
        self:BeginRecovery(memory, "Boat stopped making progress")
        throttle, steer = self:GetRecoveryControls(memory)
    end
    local nextY = self:ApplyCruiseHeight(seat, normalized, memory, deltaTime, options, params)
    local delta = Vector3.new(normalized.X - current.X, 0, normalized.Z - current.Z)
    local speed = self:Clamp(tonumber(options.Speed) or self.Settings.Speed, 10, self.Settings.MaxSpeed)
    local horizontal = delta.Magnitude > 1 and delta.Unit * math.min(delta.Magnitude, speed * deltaTime) or Vector3.zero
    local nextPosition = Vector3.new(current.X, nextY, current.Z) + horizontal
    local look = delta.Magnitude > 1 and delta.Unit or seat.CFrame.LookVector
    if memory.ObstacleUntil and self:Now() < memory.ObstacleUntil then
        local side = Vector3.new(-look.Z, 0, look.X) * (memory.ObstacleSide or 1)
        nextPosition += side * speed * deltaTime * 0.35
    end
    return nextPosition, look, distance, normalized, obstacle, throttle, steer
end

function SeaNavigation:Step(boat, destination, stopDistance, memory, options, deltaTime)
    options = options or {}
    memory = memory or self:GetBoatMemory(boat)
    local seat = self:GetSeat(boat)
    local character, humanoid, root = self:GetCharacter()
    local valid, reason = self:ValidateRoute(boat, seat, destination, options)
    if not valid then
        self.Telemetry.LastError = reason
        return false, reason
    end
    if not character or not humanoid or not root then
        return false, "Character unavailable"
    end
    if humanoid.SeatPart ~= seat then
        self:RestoreCollisions(memory)
        self:TryReboard(boat, seat, humanoid, memory)
        return false, "Boarding boat"
    end
    if not self:CheckSeat(boat, seat, humanoid, memory) then
        self:RestoreCollisions(memory)
        self:TryReboard(boat, seat, humanoid, memory)
        return false, "Seat weld missing"
    end
    local healthOk, healthReason = self:CheckBoatHealth(boat, memory)
    if not healthOk then
        self:RestoreCollisions(memory)
        return false, healthReason
    end
    local distance = self:Distance(seat.Position, destination)
    local arrival = math.max(self.Settings.RouteMinimumDistance, tonumber(stopDistance) or self.Settings.ArrivalDistance)
    if not options.Orbit and distance <= arrival then
        memory.ArrivalSamples = (memory.ArrivalSamples or 0) + 1
        if memory.ArrivalSamples >= self.Settings.RouteArrivalSamples then
            Core:StopBoat(boat)
            self:RestoreCollisions(memory)
            self:ResetLift(memory)
            self.Telemetry.TotalArrivals += 1
            self.Telemetry.LastArrival = self:Now()
            self:SetState("Arrived", "Within " .. tostring(math.floor(distance)) .. " studs")
            return true, "Arrived"
        end
    else
        memory.ArrivalSamples = 0
    end
    if options.Smooth ~= false and self.Settings.Smooth then
        self:OptimizeCollisions(boat, character, memory)
    end
    local params = self:BuildRaycastParams(boat, character)
    local dt = self:Clamp(tonumber(deltaTime) or self.Settings.RouteHeartbeatInterval, 0.01, 0.2)
    local nextPosition, look, remaining, normalized, obstacle, throttle, steer =
        self:ComputeNextPosition(seat, destination, memory, options, params, dt)
    if not nextPosition then return false, "Could not compute route point" end
    if options.Smooth ~= false and self.Settings.Smooth then
        local applied = self:ApplySeatMotion(seat, nextPosition, look, memory, dt, options)
        if not applied then
            self:RestoreCollisions(memory)
            Core:SetBoatControls(boat, throttle, steer)
            return false, "Smooth movement unavailable; fallback controls active"
        end
    else
        Core:SetBoatControls(boat, throttle, steer)
    end
    memory.LastDestination = destination
    memory.LastDestinationAt = self:Now()
    memory.LastStatus = obstacle and "Avoiding obstacle" or "Navigating"
    self:UpdateTelemetry(boat, seat, destination, memory)
    if self:Now() - (memory.LastStatusAt or 0) >= self.Settings.StatusInterval then
        memory.LastStatusAt = self:Now()
        self:SetState(obstacle and "Avoiding" or "Navigating",
            string.format("%s | %d studs", memory.LastStatus, math.floor(remaining)))
    end
    return false, memory.LastStatus
end

function SeaNavigation:StopBoat(boat, reason, completed)
    if boat then pcall(Core.StopBoat, Core, boat) end
    local memory = boat and self.BoatMemory[boat]
    if memory then
        memory.IsRunning = false
        memory.IsStopped = true
        self:RestoreCollisions(memory)
        self:ResetLift(memory)
    end
    self.Telemetry.FinishedAt = self:Now()
    if not completed then
        self.Telemetry.TotalCancellations += 1
    end
    self:SetState("Stopped", reason or "Navigation stopped")
    self:Record(completed and "Route Cleanup" or "Stop", reason or "Manual stop")
    return true
end

function SeaNavigation:CancelAll(reason)
    self.Token += 1
    local cancelled = 0
    for boat, memory in pairs(self.BoatMemory) do
        if memory.IsRunning then cancelled += 1 end
        if boat and boat.Parent then
            pcall(Core.StopBoat, Core, boat)
        end
        self:RestoreCollisions(memory)
        memory.IsRunning = false
        memory.IsStopped = true
    end
    self.Telemetry.TotalCancellations += cancelled
    self.Telemetry.FinishedAt = self:Now()
    for _, connection in ipairs(self.Connections) do
        pcall(function() connection:Disconnect() end)
    end
    table.clear(self.Connections)
    self:SetState("Stopped", reason or "All navigation cancelled")
    return true
end

function SeaNavigation:Start(boat, destination, options)
    options = options or {}
    if not boat or not boat.Parent then return false, "Boat unavailable" end
    if typeof(destination) ~= "Vector3" then return false, "Destination unavailable" end
    self.Token += 1
    local token = self.Token
    local memory = self:GetBoatMemory(boat)
    memory.Token = token
    memory.IsRunning = true
    memory.IsStopped = false
    memory.StartedAt = self:Now()
    memory.LastProgressAt = self:Now()
    self.Telemetry.StartedAt = self:Now()
    self.Telemetry.TotalRouteChanges += 1
    self.Telemetry.Destination = destination
    self:SetState("Preparing", "Starting route")
    local started = self:Now()
    local previous = nil
    local lastTick = self:Now()
    while self.Active and self.Token == token and memory.IsRunning do
        if not boat.Parent then
            self.Telemetry.TotalErrors += 1
            self.Telemetry.LastError = "Boat removed"
            self:SetState("Error", "Boat removed from Workspace")
            break
        end
        local target = options.GetDestination and options.GetDestination() or destination
        if typeof(target) ~= "Vector3" then
            self:SetState("Error", "Dynamic destination unavailable")
            break
        end
        if previous and self:Distance(previous, target) >= self.Settings.RouteReplanDistance then
            self.Telemetry.TotalRouteChanges += 1
            memory.LastProgressAt = self:Now()
            memory.LastPosition = nil
            self:Record("Route Replan", tostring(target))
        end
        previous = target
        if options.ShouldStop then
            local ok, stop = pcall(options.ShouldStop)
            if ok and stop then
                self:SetState("Arrived", "Stop callback")
                break
            end
        end
        if self:Now() - started >= (tonumber(options.Timeout) or self.Settings.Timeout) then
            self.Telemetry.TotalTimeouts += 1
            self:SetState("Timeout", "Route timeout")
            break
        end
        local now = self:Now()
        local dt = now - lastTick
        lastTick = now
        local arrived, status = self:Step(boat, target, options.StopDistance, memory, options, dt)
        if arrived then break end
        if status and status ~= memory.LastStatus then
            memory.LastStatus = status
        end
        task.wait(self.Settings.RouteWaitInterval)
    end
    local finalState = self.Telemetry.State
    local stillOwnsRoute = memory.Token == token and self.Token == token
    if stillOwnsRoute then
        if finalState == "Arrived" then
            self.Telemetry.TotalCompletedRoutes += 1
        elseif finalState ~= "Timeout" then
            self.Telemetry.TotalInterruptedRoutes += 1
        end
        self:StopBoat(boat, "Route completed", true)
        if finalState == "Arrived" or finalState == "Timeout" then
            self:SetState(finalState, "Route finished")
        end
    else
        self:Record("Route Superseded", "A newer route owns this boat; previous route cleanup skipped")
    end
    return finalState == "Arrived", finalState
end

function SeaNavigation:GetTelemetryReport()
    local telemetry = self.Telemetry
    local lines = {
        "Navigation version: " .. self.Version,
        "State: " .. tostring(telemetry.State),
        "Substate: " .. tostring(telemetry.Substate),
        "Boat: " .. tostring(telemetry.LastBoat),
        "Seat: " .. tostring(telemetry.LastSeat),
        "Seat weld: " .. tostring(telemetry.LastSeatWeld),
        "Network owner: " .. tostring(telemetry.LastOwner),
        "Destination: " .. tostring(telemetry.Destination),
        "Current position: " .. tostring(telemetry.CurrentPosition),
        "Distance: " .. tostring(math.floor(telemetry.Distance or 0)),
        "Speed: " .. string.format("%.1f", telemetry.Speed or 0),
        "Vertical speed: " .. string.format("%.1f", telemetry.VerticalSpeed or 0),
        "Lift: " .. tostring(telemetry.Lift),
        "Orbiting: " .. tostring(telemetry.Orbiting),
        "Obstacle: " .. tostring(telemetry.Obstacle),
        "Stuck: " .. tostring(telemetry.Stuck),
        "Recovery: " .. tostring(telemetry.Recovery),
        "Boat health: " .. tostring(telemetry.LastBoatHealth),
        "Boat health percent: " .. tostring(telemetry.LastBoatHealthPercent),
        "Recoveries: " .. tostring(telemetry.TotalRecoveries),
        "Reboards: " .. tostring(telemetry.TotalReboards),
        "Obstacles: " .. tostring(telemetry.TotalObstacles),
        "Route changes: " .. tostring(telemetry.TotalRouteChanges),
        "Arrivals: " .. tostring(telemetry.TotalArrivals),
        "Completed routes: " .. tostring(telemetry.TotalCompletedRoutes or 0),
        "Interrupted routes: " .. tostring(telemetry.TotalInterruptedRoutes or 0),
        "Cancellations: " .. tostring(telemetry.TotalCancellations or 0),
        "Timeouts: " .. tostring(telemetry.TotalTimeouts),
        "Errors: " .. tostring(telemetry.TotalErrors),
        "Last error: " .. tostring(telemetry.LastError),
        "Last reason: " .. tostring(telemetry.LastReason)
    }
    return table.concat(lines, "\n")
end

function SeaNavigation:GetHistoryReport(limit)
    local lines = {}
    local start = math.max(1, #self.History - (tonumber(limit) or 25) + 1)
    for index = start, #self.History do
        local item = self.History[index]
        table.insert(lines, os.date("%H:%M:%S", item.Time) .. " | " .. item.Kind .. " | " .. item.Detail)
    end
    return #lines > 0 and table.concat(lines, "\n") or "No navigation history"
end

function SeaNavigation:GetRouteProfile(name)
    local profile = self.RouteProfiles[name]
    if not profile then return nil end
    local copy = {}
    for key, value in pairs(profile) do copy[key] = value end
    return copy
end

function SeaNavigation:SetRouteProfile(name, values)
    if type(name) ~= "string" or type(values) ~= "table" then return false end
    local profile = self.RouteProfiles[name] or {}
    for key, value in pairs(values) do
        if profile[key] ~= nil and type(profile[key]) == type(value) then
            profile[key] = value
        end
    end
    self.RouteProfiles[name] = profile
    self:Record("Profile", name .. " updated")
    return true
end

function SeaNavigation:SetSetting(name, value)
    if self.Settings[name] == nil then return false end
    local current = self.Settings[name]
    if type(current) == "number" then
        value = tonumber(value)
        if not value then return false end
    elseif type(current) == "boolean" then
        value = value == true
    elseif type(current) == "table" then
        if type(value) ~= "table" then return false end
    else
        value = tostring(value)
    end
    self.Settings[name] = value
    self:Record("Setting", name .. " = " .. tostring(value))
    return true
end

function SeaNavigation:ValidateSettings()
    local numeric = {
        "CruiseHeight", "MaxCruiseHeight", "Speed", "MaxSpeed", "Timeout",
        "ArrivalDistance", "StuckDistance", "StuckSeconds", "VerticalSpeed",
        "MaximumVerticalDelta", "BoatCollisionRefresh", "CharacterCollisionRefresh",
        "RecoveryCooldown", "OrbitTurnGain", "OrbitMinimumTurn", "OrbitMaximumTurn",
        "RouteWaypointDistance", "RouteReplanDistance", "RouteMaxDeviation",
        "RouteMinimumDistance", "RouteMaximumDistance", "RouteSafetyMargin",
        "RouteHeightMargin", "RouteMaxSlope", "RouteAvoidanceDuration",
        "RouteReverseDuration", "RouteProgressGrace", "RouteMaximumTurn",
        "RouteObstacleClearance", "RouteBoatLiftMaximum", "RouteBoatLiftMinimum",
        "RouteBoatLiftStep", "RouteSeatRetryInterval", "RouteSeatRetryCount",
        "RouteCharacterFarDistance", "RouteCharacterNearDistance",
        "RouteNetworkOwnerDistance", "RouteNetworkOwnerRetry",
        "RouteCleanupTimeout", "RouteHeartbeatInterval", "RouteWaitInterval",
        "RouteYieldInterval", "RouteMaximumRetries", "RouteErrorCooldown"
    }
    for _, key in ipairs(numeric) do
        local value = tonumber(self.Settings[key])
        if not value then
            self.Settings[key] = 1
        elseif value < 0 then
            self.Settings[key] = 0
        end
    end
    self.Settings.Speed = self:Clamp(self.Settings.Speed, 10, 300)
    self.Settings.MaxSpeed = self:Clamp(self.Settings.MaxSpeed, 10, 300)
    self.Settings.CruiseHeight = self:Clamp(self.Settings.CruiseHeight, -50, 700)
    self.Settings.MaxCruiseHeight = self:Clamp(self.Settings.MaxCruiseHeight, 100, 2000)
    self.Settings.ArrivalDistance = self:Clamp(self.Settings.ArrivalDistance, 20, 2000)
    self.Settings.StuckSeconds = self:Clamp(self.Settings.StuckSeconds, 2, 30)
    self.Settings.RouteSeatRetryCount = math.floor(self:Clamp(self.Settings.RouteSeatRetryCount, 1, 10))
    self.Settings.RouteProgressSamples = math.floor(self:Clamp(self.Settings.RouteProgressSamples, 2, 20))
    self.Settings.RouteEventHistory = math.floor(self:Clamp(self.Settings.RouteEventHistory, 10, 500))
    return true
end

function SeaNavigation:ResetTelemetry()
    local fresh = {
        State = "Idle",
        Substate = "Reset",
        Destination = nil,
        CurrentPosition = nil,
        Distance = 0,
        Speed = 0,
        VerticalSpeed = 0,
        Lift = 0,
        Orbiting = false,
        Obstacle = false,
        Stuck = false,
        Recovery = "None",
        LastError = nil,
        LastUpdated = self:Now(),
        StartedAt = 0,
        FinishedAt = 0,
        TotalDistance = 0,
        TotalRecoveries = 0,
        TotalReboards = 0,
        TotalObstacles = 0,
        TotalRouteChanges = 0,
        TotalArrivals = 0,
        TotalCompletedRoutes = 0,
        TotalInterruptedRoutes = 0,
        TotalTimeouts = 0,
        TotalCancellations = 0,
        TotalErrors = 0,
        LastArrival = 0,
        LastObstacle = 0,
        LastRecovery = 0,
        LastReboard = 0,
        LastProgress = 0,
        LastStatus = 0,
        LastTarget = nil,
        LastBoat = nil,
        LastBoatHealth = nil,
        LastBoatHealthPercent = nil,
        LastSeat = nil,
        LastSeatWeld = false,
        LastOwner = false,
        LastReason = "Reset"
    }
    self.Telemetry = fresh
    table.clear(self.History)
    return true
end

function SeaNavigation:Stop()
    self.Active = false
    return self:CancelAll("Navigation module stopped")
end

function SeaNavigation:Enable()
    self.Active = true
    self:ValidateSettings()
    self:SetState("Idle", "Navigation module enabled")
    return true
end

SeaNavigation:ValidateSettings()


local SeaEventRuntime = {
    Enabled = true,
    LastTick = 0,
    LastTargetScan = 0,
    LastCombatTick = 0,
    LastBoatTick = 0,
    LastZoneTick = 0,
    LastStatsTick = 0,
    LastSeaBeastTick = 0,
    LastTerrorTick = 0,
    LastShipTick = 0,
    LastLeviathanTick = 0,
    LastStatusTick = 0,
    LastSelectedAt = 0,
    LastTargetHealth = nil,
    LastTargetHealthAt = 0,
    LastTargetModel = nil,
    LastTargetKind = nil,
    LastAttackPosition = nil,
    LastAttackPositionAt = 0,
    LastShipHealth = nil,
    LastShipHealthAt = 0,
    LastBoatModel = nil,
    LastBoatHealth = nil,
    LastBoatHealthAt = 0,
    LastBoatPurchase = 0,
    LastBoatBoard = 0,
    LastBoatStuck = 0,
    LastZoneReached = 0,
    LastDodge = 0,
    LastSkill = 0,
    LastSkillByKind = {},
    LastSkillByKey = {},
    LastSkillByCategory = {},
    SkillCooldowns = {},
    SkillFailures = 0,
    LastSkillFailure = "None",
    SkillHistory = {},
    LastM1 = 0,
    LastSpawnScan = 0,
    LastFarScan = 0,
    LastTargetLost = 0,
    LastReport = 0,
    CurrentState = "Idle",
    CurrentSubstate = "None",
    CurrentZone = "Level 6",
    CurrentTarget = nil,
    CurrentBoat = nil,
    CurrentBoatSeat = nil,
    CurrentBoatKey = nil,
    CurrentDestination = nil,
    CurrentCombatPoint = nil,
    CurrentAttackSide = 1,
    CurrentAttackHeight = "Low",
    CurrentSpawnIndex = 1,
    CurrentSpawnName = nil,
    CurrentCircleAngle = 0,
    CurrentCircleCenter = nil,
    CurrentCircleRadius = 800,
    TargetHistory = {},
    SpawnHistory = {},
    StateHistory = {},
    DamageHistory = {},
    BoatHistory = {},
    EventCounts = {},
    KindCounts = {},
    SeenModels = setmetatable({}, {__mode = "k"}),
    FledShipModels = setmetatable({}, {__mode = "k"}),
    SpawnTimes = setmetatable({}, {__mode = "k"}),
    TargetHealth = setmetatable({}, {__mode = "k"}),
    AnimationConnections = setmetatable({}, {__mode = "k"}),
    DodgeTracks = {},
    WarningTimes = {},
    SpawnPoints = {},
    SpawnPointCache = {},
    BoatFailures = {},
    ShipStall = {},
    SeaBeastMemory = {},
    LeviathanMemory = {},
    ResourceMemory = {},
    Session = {
        StartedAt = os.time(),
        EventsSeen = 0,
        EventsDefeated = 0,
        TargetsChanged = 0,
        DamageEvents = 0,
        BoatPurchases = 0,
        BoatFailures = 0,
        BoatRecoveries = 0,
        Dodges = 0,
        Skills = 0,
        M1Actions = 0,
        ZoneChanges = 0,
        SpawnEvents = 0,
        DespawnEvents = 0,
        CombatPauses = 0,
        NavigationPauses = 0,
        ShipFlees = 0,
        LastEvent = "None"
    },
    Profiles = {
        Leviathan = {
            StopDistance = 150,
            PreferredRange = 220,
            MaxRange = 1200,
            Weapon = "Gun",
            Skill = true,
            Dodge = true,
            Focus = "ActiveSegment",
            Height = 145,
            MoveHeight = 120,
            ScanRadius = 6000,
            Priority = 100
        },
        ["Sea Beast"] = {
            StopDistance = 170,
            PreferredRange = 240,
            MaxRange = 1200,
            Weapon = "Gun",
            Skill = true,
            Dodge = true,
            Focus = "SeaBeastRoot",
            Height = 140,
            MoveHeight = 120,
            ScanRadius = 6000,
            Priority = 95
        },
        Terrorshark = {
            StopDistance = 125,
            PreferredRange = 190,
            MaxRange = 1000,
            Weapon = "Gun",
            Skill = true,
            Dodge = true,
            Focus = "Root",
            Height = 130,
            MoveHeight = 100,
            ScanRadius = 4000,
            Priority = 90
        },
        ["Ghost Ship"] = {
            StopDistance = 90,
            PreferredRange = 130,
            MaxRange = 1500,
            Weapon = "Gun",
            Skill = true,
            Dodge = false,
            Focus = "Engine",
            Height = 95,
            MoveHeight = 90,
            ScanRadius = 3000,
            Priority = 80
        },
        Ship = {
            StopDistance = 90,
            PreferredRange = 130,
            MaxRange = 1500,
            Weapon = "Gun",
            Skill = true,
            Dodge = false,
            Focus = "Engine",
            Height = 95,
            MoveHeight = 90,
            ScanRadius = 3000,
            Priority = 75
        },
        Piranha = {
            StopDistance = 85,
            PreferredRange = 120,
            MaxRange = 700,
            Weapon = "Melee",
            Skill = true,
            Dodge = true,
            Focus = "Root",
            Height = 80,
            MoveHeight = 70,
            ScanRadius = 2000,
            Priority = 65
        },
        ["Lava Golem"] = {
            StopDistance = 55,
            PreferredRange = 85,
            MaxRange = 900,
            Weapon = "Melee",
            Skill = false,
            Dodge = false,
            Focus = "Root",
            Height = 55,
            MoveHeight = 45,
            ScanRadius = 2500,
            Priority = 88
        },
        ["Volcano Vent"] = {
            StopDistance = 8,
            PreferredRange = 12,
            MaxRange = 150,
            Weapon = "Gun",
            Skill = true,
            Dodge = false,
            Focus = "Root",
            Height = 8,
            MoveHeight = 4,
            ScanRadius = 500,
            Priority = 105
        },
        Shark = {
            StopDistance = 85,
            PreferredRange = 120,
            MaxRange = 700,
            Weapon = "Melee",
            Skill = true,
            Dodge = true,
            Focus = "Root",
            Height = 80,
            MoveHeight = 70,
            ScanRadius = 2000,
            Priority = 60
        },
        Threat = {
            StopDistance = 100,
            PreferredRange = 150,
            MaxRange = 300,
            Weapon = "Melee",
            Skill = false,
            Dodge = true,
            Focus = "Root",
            Height = 80,
            MoveHeight = 70,
            ScanRadius = 300,
            Priority = 110
        }
    },
    Transitions = {
        Idle = {"Checking Sea", "Disabled"},
        Disabled = {"Idle", "Checking Sea"},
        ["Checking Sea"] = {"Waiting for Boat", "Scanning Events", "Third Sea Required", "Disabled"},
        ["Third Sea Required"] = {"Checking Sea", "Disabled"},
        ["Waiting for Boat"] = {"Buying Boat", "Boarding Boat", "Scanning Events", "Disabled"},
        ["Buying Boat"] = {"Waiting for Boat", "Boarding Boat", "Navigation Error", "Disabled"},
        ["Boarding Boat"] = {"Sailing to Zone", "Scanning Events", "Waiting for Boat", "Navigation Error"},
        ["Sailing to Zone"] = {"Scanning Events", "Recovering Boat", "Waiting for Boat", "Disabled"},
        ["Scanning Events"] = {"Selecting Target", "Sailing to Zone", "Waiting for Event", "Disabled"},
        ["Selecting Target"] = {"Engaging Target", "Scanning Events", "Waiting for Event", "Sailing to Zone"},
        ["Engaging Target"] = {"Dodging", "Attacking Sea Beast", "Attacking Ship", "Attacking Leviathan", "Attacking Target", "Scanning Events", "Recovering Boat"},
        Dodging = {"Engaging Target", "Scanning Events", "Attacking Sea Beast"},
        ["Attacking Sea Beast"] = {"Dodging", "Engaging Target", "Scanning Events"},
        ["Attacking Ship"] = {"Engaging Target", "Scanning Events"},
        ["Attacking Leviathan"] = {"Engaging Target", "Scanning Events"},
        ["Attacking Target"] = {"Dodging", "Engaging Target", "Scanning Events"},
        ["Waiting for Event"] = {"Scanning Events", "Sailing to Zone", "Disabled"},
        ["Recovering Boat"] = {"Waiting for Boat", "Boarding Boat", "Sailing to Zone", "Navigation Error"},
        ["Navigation Error"] = {"Waiting for Boat", "Boarding Boat", "Scanning Events", "Disabled"}
    }
}

Config.SeaEventEngineEnabled = true
Config.SeaEventEngineAutoPilot = false
Config.SeaEventEngineRequireThirdSea = true
Config.SeaEventEngineAutoBuyBoat = false
Config.SeaEventEngineAutoBoard = true
Config.SeaEventEngineAutoCombat = true
Config.SeaEventEngineAutoSkills = true
Config.SeaEventEngineAutoM1 = true
Config.SeaEventEngineAutoDodge = true
Config.SeaEventEngineAutoRecoverBoat = true
Config.SeaEventEngineKeepTarget = true
Config.SeaEventEngineTargetLock = true
Config.SeaEventEngineUseFarScan = true
Config.SeaEventEngineUseSpawnPoints = true
Config.SeaEventEngineCircleWhenIdle = true
Config.SeaEventEngineKeepBoatMoving = true
Config.SeaEventEngineCombatOrbitRadius = 1100
Config.SeaEventEngineFleeShipRaids = true
Config.SeaEventEngineFleeDistance = 1500
Config.SeaEventEngineRespectSelectedKinds = true
Config.SeaEventEngineUseProfileWeapons = true
Config.SeaEventEngineShipSideSwitch = true
Config.SeaEventEngineShipHeightSwitch = true
Config.SeaEventEngineSeaBeastPositioning = true
Config.SeaEventEnginePauseWhenSubmerged = true
Config.SeaEventEnginePauseWhenDodging = true
Config.SeaEventEngineAvoidLowHealth = true
Config.SeaEventEngineStopAtLowBoatHealth = true
Config.SeaEventEngineAutoRespawnBoat = false
Config.SeaEventEngineResetStuckBoat = false
Config.SeaEventEngineLogTransitions = true
Config.SeaEventEngineLogDamage = true
Config.SeaEventEngineSpawnAlerts = true
Config.SeaEventEngineDespawnAlerts = false
Config.SeaEventEnginePhaseAlerts = true
Config.SeaEventEngineHealthAlerts = true
Config.SeaEventEngineBoatAlerts = true
Config.SeaEventEngineTerrorAlerts = true
Config.SeaEventEngineSeaBeastAlerts = true
Config.SeaEventEngineLeviathanAlerts = true
Config.SeaEventEngineShipAlerts = true
Config.SeaEventEngineZone = "Level 6"
Config.SeaEventEngineBoatName = "PirateBasic"
Config.SeaEventEngineScanRadius = 6000
Config.SeaEventEngineTargetRadius = 2000
Config.SeaEventEngineThreatRadius = 300
Config.SeaEventEngineStopDistance = 150
Config.SeaEventEngineCircleRadius = 800
Config.SeaEventEngineCircleSpeed = 0.8
Config.SeaEventEngineScanInterval = 0.75
Config.SeaEventEngineCombatInterval = 0.18
Config.SeaEventEngineSkillInterval = 1.35
Config.SeaEventEngineSkillDefaultCooldown = 2
Config.SeaEventEngineSkillKeyCooldown = 0.8
Config.SeaEventEngineSkillCategoryCooldown = 0.3
Config.SeaEventEngineM1Interval = 0.28
Config.SeaEventEngineBoatInterval = 1
Config.SeaEventEnginePurchaseInterval = 15
Config.SeaEventEngineBoardInterval = 2
Config.SeaEventEngineStuckSeconds = 12
Config.SeaEventEngineBoatRecoverySeconds = 1.2
Config.SeaEventEngineBoatHealthLimit = 0.18
Config.SeaEventEnginePlayerHealthLimit = 0.35
Config.SeaEventEngineDodgeHeight = 220
Config.SeaEventEngineDodgeDistance = 220
Config.SeaEventEngineShipSideDistance = 28
Config.SeaEventEngineShipHeight = 95
Config.SeaEventEngineSeaBeastSideDistance = 100
Config.SeaEventEngineSeaBeastHeight = 140
Config.SeaEventEngineSeaBeastRange = 1500
Config.SeaEventEngineLeviathanRange = 1500
Config.SeaEventEngineSkillKeys = {
    Melee = {"Z", "X", "C"},
    Sword = {"Z", "X"},
    Gun = {"Z", "X"},
    ["Blox Fruit"] = {"Z", "X", "C", "V", "F"}
}
Config.SeaEventEngineSkillTargets = {
    Leviathan = true,
    ["Sea Beast"] = true,
    Terrorshark = true,
    Ship = true,
    ["Ghost Ship"] = true,
    Shark = true,
    Piranha = true,
    ["Lava Golem"] = true,
    ["Volcano Vent"] = true
}
Config.SeaEventEngineSkillKeyEnabled = {
    Melee = {Z = true, X = true, C = true},
    Sword = {Z = true, X = true},
    Gun = {Z = true, X = true},
    ["Blox Fruit"] = {Z = true, X = true, C = true, V = true, F = true}
}
Config.SeaEventEngineSkillIntervalByKind = {
    Leviathan = 1.1,
    ["Sea Beast"] = 1.1,
    Terrorshark = 1.2,
    Ship = 1.35,
    ["Ghost Ship"] = 1.35,
    Shark = 1.25,
    Piranha = 1.25
}
Config.SeaEventEngineSelectedKinds = {
    ["Sea Beast"] = true,
    Ship = true,
    ["Ghost Ship"] = true,
    Shark = true,
    Terrorshark = true,
    Piranha = true,
    Leviathan = true
}

local function seaEngineNow()
    return os.clock()
end

local function seaEngineSafeCall(label, callback, ...)
    local args = table.pack(...)
    local ok, a, b, c, d = pcall(function()
        return callback(table.unpack(args, 1, args.n))
    end)
    if not ok then
        seaOpError(label, a)
        return nil, a
    end
    return a, b, c, d
end

local function seaEngineIsAlive(instance)
    return instance ~= nil and instance.Parent ~= nil
end

local function seaEngineDistance(a, b)
    if typeof(a) ~= "Vector3" or typeof(b) ~= "Vector3" then return math.huge end
    return (a - b).Magnitude
end

local function seaEnginePlayer()
    local character, humanoid, root = Core:GetCharacter()
    return character, humanoid, root
end

local function seaEnginePlayerPosition()
    local _, _, root = seaEnginePlayer()
    return root and root.Position or nil
end

local function seaEngineSetState(nextState, detail)
    if type(nextState) ~= "string" then return false end
    if SeaEventRuntime.CurrentState == nextState then
        if detail then SeaEventRuntime.CurrentSubstate = tostring(detail) end
        return true
    end
    local allowed = SeaEventRuntime.Transitions[SeaEventRuntime.CurrentState]
    if allowed and not table.find(allowed, nextState) then
        seaOpRecord("Engine Transition Rejected", SeaEventRuntime.CurrentState,
            "Rejected " .. nextState .. " / " .. tostring(detail))
        return false
    end
    local previous = SeaEventRuntime.CurrentState
    SeaEventRuntime.CurrentState = nextState
    SeaEventRuntime.CurrentSubstate = tostring(detail or "None")
    table.insert(SeaEventRuntime.StateHistory, {
        Time = os.time(),
        From = previous,
        To = nextState,
        Detail = tostring(detail or "")
    })
    while #SeaEventRuntime.StateHistory > 100 do
        table.remove(SeaEventRuntime.StateHistory, 1)
    end
    if Config.SeaEventEngineLogTransitions then
        seaOpRecord("Engine State", previous, nextState .. " / " .. tostring(detail or ""))
    end
    return true
end

local function seaEngineSetZone(zoneName)
    local position = Core:GetSeaZonePosition(zoneName)
    if not position then return false end
    if SeaEventRuntime.CurrentZone ~= zoneName then
        SeaEventRuntime.CurrentZone = zoneName
        SeaEventRuntime.CurrentCircleCenter = nil
        SeaEventRuntime.Session.ZoneChanges += 1
        seaOpRecord("Sea Zone", zoneName, "Selected sea-event zone changed")
    end
    Core.SeaEvent.CurrentZone = zoneName
    Config.SeaEventEngineZone = zoneName
    return true
end

local function seaEngineIsThirdSea()
    if not Config.SeaEventEngineRequireThirdSea then return true end
    local ok, result = pcall(expeditionIsThirdSea)
    if ok then return result == true end
    return false
end

local function seaEngineGetHealth(model)
    if not model then return nil end
    local health = Core:GetSeaEventHealth(model)
    if type(health) == "number" then return health end
    local humanoid = model:FindFirstChildOfClass("Humanoid")
    if humanoid then return humanoid.Health end
    return nil
end

local function seaEngineGetMaxHealth(model)
    if not model then return nil end
    local attribute = model:GetAttribute("MaxHealth")
    if type(attribute) == "number" and attribute > 0 then return attribute end
    local value = model:FindFirstChild("MaxHealth", true)
    if value and (value:IsA("NumberValue") or value:IsA("IntValue")) and value.Value > 0 then
        return value.Value
    end
    local humanoid = model:FindFirstChildOfClass("Humanoid")
    if humanoid and humanoid.MaxHealth > 0 then return humanoid.MaxHealth end
    local board = model:FindFirstChild("HealthBBG")
    local label = board and board:FindFirstChildWhichIsA("TextLabel", true)
    if label then
        local maximum = label.Text:match("/%s*([%d,]+)")
        if maximum then return tonumber((maximum:gsub(",", ""))) end
    end
    return nil
end

local function seaEngineGetHealthPercent(model)
    local health = seaEngineGetHealth(model)
    local maximum = seaEngineGetMaxHealth(model)
    if not health or not maximum or maximum <= 0 then return nil end
    return math.clamp(health / maximum, 0, 1)
end

local function seaEngineGetTargetRoot(model, kind)
    if not model then return nil end
    kind = seaOpNormalizeKind(kind or Core:SeaEventKind(model, model.Parent and model.Parent.Name == "SeaBeasts"))
    if kind == "Ship" or kind == "Ghost Ship" then
        local engine = model:FindFirstChild("Engine")
        if engine and engine:IsA("BasePart") then return engine end
    end
    if kind == "Leviathan" then
        local segment = expeditionGetLeviathanPriorityPart(model)
        if segment and segment.Root and segment.Root:IsA("BasePart") then return segment.Root end
    elseif kind == "Volcano Vent" then
        if model:IsA("BasePart") then return model end
        if model:IsA("Model") then
            return model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
        end
        return model:FindFirstChildWhichIsA("BasePart", true)
    end
    return Core:GetSeaEventRoot(model)
end

local function seaEngineGetTargetPosition(target)
    if not target or not target.Model then return nil end
    local kind = seaOpNormalizeKind(target.Kind)
    local root = seaEngineGetTargetRoot(target.Model, kind)
    if root then return root.Position end
    return Core:GetSeaEventSpot(target.Model)
end

local function seaEngineGetTargetPhase(target)
    if not target or not target.Model or not seaEngineIsAlive(target.Model) then return "Despawned" end
    local model = target.Model
    local health = seaEngineGetHealth(model)
    if health and health <= 0 then return "Defeated" end
    if model:GetAttribute("Defeated") == true or model:GetAttribute("Dead") == true then
        return "Defeated"
    end
    local kind = seaOpNormalizeKind(target.Kind)
    if kind == "Sea Beast" then
        if seaOpIsSubmerged(target) then return "Submerged" end
        return "Surface"
    end
    if kind == "Leviathan" then
        local segment = expeditionGetLeviathanPriorityPart(model)
        if segment then return "Active Segment" end
        return "Waiting Segment"
    end
    if kind == "Ship" or kind == "Ghost Ship" then
        local percent = seaEngineGetHealthPercent(model)
        if percent and percent < 0.99 then return "Under Attack" end
        return "Sailing"
    end
    local percent = seaEngineGetHealthPercent(model)
    if percent and percent < 0.2 then return "Critical" end
    if percent and percent < 0.99 then return "Damaged" end
    return "Active"
end

local function seaEngineGetProfile(target)
    if not target then return SeaEventRuntime.Profiles.Threat end
    local kind = seaOpNormalizeKind(target.Kind)
    return SeaEventRuntime.Profiles[kind] or SeaEventRuntime.Profiles.Threat
end

local function seaEngineGetKindFromModel(model)
    if not model or not model:IsA("Model") then return nil end
    local isBeast = model.Parent and model.Parent.Name == "SeaBeasts"
    local kind = Core:SeaEventKind(model, isBeast)
    local lower = string.lower(model.Name)
    if lower:find("lava golem", 1, true) then
        kind = "Lava Golem"
    elseif not kind then
        if lower:find("ghost", 1, true) or lower:find("haunted", 1, true) then
            kind = "Ghost Ship"
        elseif lower:find("leviathan", 1, true) then
            kind = "Leviathan"
        end
    end
    if kind == "Ship" and Core:IsGhostShip(model) then kind = "Ghost Ship" end
    return kind
end

local function seaEngineIsSelectedKind(kind)
    if kind == "Lava Golem" then
        return Config.PrehistoricAutoGolemCombat == true and Expedition.Prehistoric.Active == true
    elseif kind == "Volcano Vent" then
        return Config.PrehistoricAutoCloseVents == true and Expedition.Prehistoric.Active == true
    end
    if not Config.SeaEventEngineRespectSelectedKinds then return true end
    if Config.SeaEventEngineSelectedKinds[kind] then return true end
    if kind == "Ghost Ship" and Config.SeaEventEngineSelectedKinds.Ship then return true end
    return false
end

local function seaEngineBuildTarget(model, kind)
    if not model or not seaEngineIsAlive(model) then return nil end
    kind = seaOpNormalizeKind(kind or seaEngineGetKindFromModel(model))
    if not seaEngineIsSelectedKind(kind) then return nil end
    local position = seaEngineGetTargetPosition({Model = model, Kind = kind})
    if not position then return nil end
    local playerPosition = seaEnginePlayerPosition()
    local distance = playerPosition and seaEngineDistance(playerPosition, position) or math.huge
    local health = seaEngineGetHealth(model)
    if health and health <= 0 then return nil end
    return {
        Model = model,
        Kind = kind,
        Position = position,
        Root = seaEngineGetTargetRoot(model, kind),
        Distance = distance,
        Health = health,
        MaxHealth = seaEngineGetMaxHealth(model),
        HealthPercent = seaEngineGetHealthPercent(model),
        Phase = seaEngineGetTargetPhase({Model = model, Kind = kind}),
        Threat = seaOpGetThreatClass(kind, distance, health),
        Profile = seaEngineGetProfile({Kind = kind})
    }
end

local function seaEngineTargetScore(target)
    local profile = seaEngineGetProfile(target)
    local distance = tonumber(target.Distance) or math.huge
    local healthPercent = target.HealthPercent
    local urgency = profile.Priority * 100
    if target.Kind == "Threat" then urgency += 5000 end
    if target.Kind == "Terrorshark" and distance < 500 then urgency += 500 end
    if target.Kind == "Leviathan" and target.Phase == "Active Segment" then urgency += 1000 end
    if target.Kind == "Sea Beast" and target.Phase == "Surface" then urgency += 250 end
    if healthPercent and healthPercent < 0.15 then urgency += 100 end
    return urgency - math.min(distance / 100, 100)
end

local function seaEngineSortTargets(targets)
    table.sort(targets, function(a, b)
        local scoreA = seaEngineTargetScore(a)
        local scoreB = seaEngineTargetScore(b)
        if scoreA == scoreB then return a.Distance < b.Distance end
        return scoreA > scoreB
    end)
    return targets
end

local function seaEngineRecordSpawn(target)
    local model = target.Model
    if SeaEventRuntime.SeenModels[model] then return false end
    SeaEventRuntime.SeenModels[model] = true
    SeaEventRuntime.SpawnTimes[model] = seaEngineNow()
    SeaEventRuntime.Session.EventsSeen += 1
    SeaEventRuntime.Session.SpawnEvents += 1
    SeaEventRuntime.EventCounts[target.Kind] = (SeaEventRuntime.EventCounts[target.Kind] or 0) + 1
    SeaEventRuntime.Session.LastEvent = target.Kind .. " / " .. model.Name
    table.insert(SeaEventRuntime.SpawnHistory, {
        Time = os.time(),
        Name = model.Name,
        Kind = target.Kind,
        Distance = target.Distance,
        Health = target.Health
    })
    while #SeaEventRuntime.SpawnHistory > 120 do table.remove(SeaEventRuntime.SpawnHistory, 1) end
    seaOpRecord("Sea Event Spawn", model.Name,
        target.Kind .. " detected at " .. tostring(math.floor(target.Distance)) .. " studs")
    if Config.SeaEventEngineSpawnAlerts then
        seaOpNotify("EngineSpawn_" .. model.Name, target.Kind,
            model.Name .. " detected at " .. tostring(math.floor(target.Distance)) .. " studs.", 12)
    end
    return true
end

local function seaEngineRecordDespawn(model, kind)
    if not SeaEventRuntime.SeenModels[model] then return false end
    SeaEventRuntime.SeenModels[model] = nil
    SeaEventRuntime.SpawnTimes[model] = nil
    SeaEventRuntime.TargetHealth[model] = nil
    SeaEventRuntime.Session.DespawnEvents += 1
    seaOpRecord("Sea Event Despawn", model.Name, tostring(kind or "Unknown") .. " removed")
    if Config.SeaEventEngineDespawnAlerts then
        seaOpNotify("EngineDespawn_" .. model.Name, tostring(kind or "Sea Event"),
            model.Name .. " is no longer present.", 10)
    end
    return true
end

local function seaEngineScanFolder(folder, targets, seen)
    if not folder then return end
    for _, model in ipairs(folder:GetChildren()) do
        if model:IsA("Model") and not seen[model] then
            local kind = seaEngineGetKindFromModel(model)
            if kind then
                seen[model] = true
                local target = seaEngineBuildTarget(model, kind)
                if target then
                    table.insert(targets, target)
                    seaEngineRecordSpawn(target)
                end
            end
        end
    end
end

local function seaEngineScanTargets(force)
    local now = seaEngineNow()
    if not force and now - SeaEventRuntime.LastTargetScan < Config.SeaEventEngineScanInterval then
        return SeaOperations.Threats
    end
    SeaEventRuntime.LastTargetScan = now
    local targets = {}
    local seen = {}
    seaEngineScanFolder(Workspace:FindFirstChild("Enemies"), targets, seen)
    seaEngineScanFolder(Workspace:FindFirstChild("SeaBeasts"), targets, seen)
    local existing = SeaOperations.Threats or {}
    for _, target in ipairs(existing) do
        if target and target.Model and not seen[target.Model] then
            local rebuilt = seaEngineBuildTarget(target.Model, target.Kind)
            if rebuilt then
                seen[target.Model] = true
                table.insert(targets, rebuilt)
            end
        end
    end
    for model, kind in pairs(SeaEventRuntime.SeenModels) do
        if not seaEngineIsAlive(model) or not seen[model] then
            seaEngineRecordDespawn(model, kind)
        end
    end
    seaEngineSortTargets(targets)
    SeaOperations.Threats = targets
    SeaEventRuntime.Session.EventsSeen = math.max(SeaEventRuntime.Session.EventsSeen, #SeaEventRuntime.SpawnHistory)
    return targets
end

local function seaEngineFindTarget(kind, maxDistance)
    kind = seaOpNormalizeKind(kind)
    for _, target in ipairs(seaEngineScanTargets(true)) do
        if target.Kind == kind and target.Distance <= (maxDistance or Config.SeaEventEngineScanRadius) then
            return target
        end
    end
    return nil
end

local function seaEngineGetPriorityTarget()
    local targets = seaEngineScanTargets(false)
    local playerPosition = seaEnginePlayerPosition()
    if not playerPosition then return nil end
    if Config.SeaEventEngineTargetLock and SeaEventRuntime.CurrentTarget then
        local locked = seaEngineBuildTarget(
            SeaEventRuntime.CurrentTarget.Model,
            SeaEventRuntime.CurrentTarget.Kind
        )
        if locked and locked.Distance <= Config.SeaEventEngineScanRadius then
            SeaEventRuntime.CurrentTarget = locked
            return locked
        end
    end
    local selected
    for _, target in ipairs(targets) do
        if target.Distance <= Config.SeaEventEngineScanRadius then
            if not selected or seaEngineTargetScore(target) > seaEngineTargetScore(selected) then
                selected = target
            end
        end
    end
    if selected then
        SeaEventRuntime.CurrentTarget = selected
        SeaEventRuntime.LastSelectedAt = seaEngineNow()
        SeaEventRuntime.Session.TargetsChanged += 1
        seaOpSetTarget(selected, "Sea Event Engine priority")
    end
    return selected
end

local function seaEngineSetCurrentTarget(target, reason)
    if not target or not seaEngineIsAlive(target.Model) then return false end
    SeaEventRuntime.CurrentTarget = target
    State.Target = target
    SeaEventRuntime.LastTargetModel = target.Model
    SeaEventRuntime.LastTargetKind = target.Kind
    SeaEventRuntime.LastTargetHealth = target.Health
    SeaEventRuntime.LastTargetHealthAt = seaEngineNow()
    seaOpSetTarget(target, reason or "Sea Event Engine")
    return true
end

local function seaEngineClearCurrentTarget(reason)
    local old = SeaEventRuntime.CurrentTarget
    SeaEventRuntime.CurrentTarget = nil
    SeaEventRuntime.LastTargetModel = nil
    SeaEventRuntime.LastTargetKind = nil
    SeaEventRuntime.LastTargetHealth = nil
    if State.Target and (not old or State.Target.Model == old.Model) then
        seaOpClearTarget(reason or "Sea Event Engine cleared target")
    end
    return true
end

local function seaEngineTrackHealth(target)
    if not target or not target.Model then return end
    local health = seaEngineGetHealth(target.Model)
    local previous = SeaEventRuntime.TargetHealth[target.Model]
    if health ~= nil and previous ~= nil and health < previous then
        local lost = previous - health
        SeaEventRuntime.Session.DamageEvents += 1
        table.insert(SeaEventRuntime.DamageHistory, {
            Time = os.time(),
            Name = target.Model.Name,
            Kind = target.Kind,
            Before = previous,
            After = health,
            Lost = lost
        })
        while #SeaEventRuntime.DamageHistory > 120 do table.remove(SeaEventRuntime.DamageHistory, 1) end
        if Config.SeaEventEngineLogDamage then
            seaOpRecord("Target Damage", target.Model.Name,
                tostring(math.floor(lost)) .. " HP lost; " .. tostring(math.floor(health)) .. " remaining")
        end
    end
    if health ~= nil then SeaEventRuntime.TargetHealth[target.Model] = health end
    if health and health <= 0 then
        SeaEventRuntime.Session.EventsDefeated += 1
        seaEngineRecordDespawn(target.Model, target.Kind)
        if SeaEventRuntime.CurrentTarget and SeaEventRuntime.CurrentTarget.Model == target.Model then
            seaEngineClearCurrentTarget("Target defeated")
        end
    end
end

local function seaEngineGetSpawnPoints(mobName)
    if not Config.SeaEventEngineUseSpawnPoints then return {} end
    if SeaEventRuntime.SpawnPointCache[mobName] then
        return SeaEventRuntime.SpawnPointCache[mobName]
    end
    local points = {}
    local origin = Workspace:FindFirstChild("_WorldOrigin")
    local folder = origin and origin:FindFirstChild("EnemySpawns")
    if folder then
        for _, object in ipairs(folder:GetChildren()) do
            if object.Name == mobName or object.Name:find(mobName .. " [", 1, true) == 1 then
                local position
                if object:IsA("BasePart") then
                    position = object.Position
                elseif object:IsA("Model") then
                    local ok, pivot = pcall(function() return object:GetPivot() end)
                    if ok then position = pivot.Position end
                end
                if position then table.insert(points, position) end
            end
        end
    end
    SeaEventRuntime.SpawnPointCache[mobName] = points
    return points
end

local function seaEngineGetSpawnCyclePoint(mobName, origin)
    local points = seaEngineGetSpawnPoints(mobName)
    if #points == 0 then return nil end
    if SeaEventRuntime.CurrentSpawnName ~= mobName then
        SeaEventRuntime.CurrentSpawnName = mobName
        SeaEventRuntime.CurrentSpawnIndex = 1
    end
    local selected = points[(SeaEventRuntime.CurrentSpawnIndex - 1) % #points + 1]
    if seaEngineDistance(origin, selected) <= 60 then
        SeaEventRuntime.CurrentSpawnIndex = SeaEventRuntime.CurrentSpawnIndex % #points + 1
        selected = points[(SeaEventRuntime.CurrentSpawnIndex - 1) % #points + 1]
    end
    return selected
end

local function seaEngineInvalidateSpawnCache()
    table.clear(SeaEventRuntime.SpawnPointCache)
    SeaEventRuntime.CurrentSpawnName = nil
    SeaEventRuntime.CurrentSpawnIndex = 1
end

local function seaEngineGetBoatStatus()
    local status = seaOpGetBoatStatus()
    SeaEventRuntime.CurrentBoat = status.Model
    SeaEventRuntime.CurrentBoatSeat = status.Seat
    if status.Model ~= SeaEventRuntime.LastBoatModel then
        SeaEventRuntime.LastBoatModel = status.Model
        SeaEventRuntime.LastBoatHealth = status.Health
        SeaEventRuntime.LastBoatHealthAt = seaEngineNow()
        if status.Model then
            seaOpRecord("Engine Boat", status.Name, "Current player boat detected")
        end
    elseif status.Health and SeaEventRuntime.LastBoatHealth and status.Health < SeaEventRuntime.LastBoatHealth then
        seaOpRecord("Engine Boat Damage", status.Name,
            tostring(math.floor(SeaEventRuntime.LastBoatHealth - status.Health)) .. " HP lost")
        SeaEventRuntime.LastBoatHealth = status.Health
    end
    return status
end

local function seaEngineGetBoatKey()
    local selected = Config.SeaEventEngineBoatName or Config.BoatDisplayName
    local key = Core:GetBoatKey(selected)
    if key then SeaEventRuntime.CurrentBoatKey = key end
    return key
end

local function seaEngineTryBuyBoat(force)
    if not Config.SeaEventEngineAutoBuyBoat then return false end
    local now = seaEngineNow()
    if not force and now - SeaEventRuntime.LastBoatPurchase < Config.SeaEventEnginePurchaseInterval then
        return false
    end
    SeaEventRuntime.LastBoatPurchase = now
    local key = seaEngineGetBoatKey()
    if not key then
        SeaEventRuntime.Session.BoatFailures += 1
        seaEngineSetState("Navigation Error", "Selected boat key unavailable")
        seaOpNotify("EngineBoatKey", "Boat purchase", "Selected boat is not available for this team.", 15)
        return false
    end
    local response, code = Core:BuyBoat(key)
    local refusal = Core:GetSeaEventBoatRefusal(code)
    if refusal then
        SeaEventRuntime.Session.BoatFailures += 1
        SeaEventRuntime.BoatFailures[refusal] = (SeaEventRuntime.BoatFailures[refusal] or 0) + 1
        seaOpRecord("Engine Boat Refusal", key, refusal)
        seaOpNotify("EngineBoatRefusal", "Boat purchase denied", refusal, 15)
        return false
    end
    if response ~= nil then
        SeaEventRuntime.Session.BoatPurchases += 1
        seaOpRecord("Engine Boat Purchase", key, "Purchase request sent")
        return true
    end
    SeaEventRuntime.Session.BoatFailures += 1
    seaOpRecord("Engine Boat Purchase", key, "Purchase response was not confirmed")
    return false
end

local function seaEngineBoardBoat(boat, job)
    if not Config.SeaEventEngineAutoBoard or not boat then return false end
    local _, humanoid, root = seaEnginePlayer()
    local seat = Core:GetBoatSeat(boat)
    if not humanoid or not root or not seat then return false end
    if humanoid.SeatPart == seat then return true end
    if seaEngineNow() - SeaEventRuntime.LastBoatBoard < Config.SeaEventEngineBoardInterval then
        return false
    end
    SeaEventRuntime.LastBoatBoard = seaEngineNow()
    local distance = seaEngineDistance(root.Position, seat.Position)
    if distance > 18 then
        Core:MoveTo(seat.Position + Vector3.new(0, 3, 0), job, "Board sea-event boat", 8)
    end
    if job and not Core:IsActive(job) then return false end
    pcall(function() humanoid.Sit = true end)
    Core:SitInBoat(boat, job)
    task.wait(0.25)
    return humanoid.SeatPart == seat
end

local function seaEngineStopBoat(boat)
    if boat then
        pcall(function() Core:StopBoat(boat) end)
        pcall(function() Core:SetBoatControls(boat, 0, 0) end)
        local memory = SeaNavigation.BoatMemory[boat]
        if memory then
            pcall(function() SeaNavigation:RestoreCollisions(memory) end)
            pcall(function() SeaNavigation:ResetLift(memory) end)
        end
    end
end

local function seaEngineGetZonePoint()
    local position = Core:GetSeaZonePosition(Config.SeaEventEngineZone)
    if position then return position end
    return Core:GetSeaZonePosition("Level 6")
end

local function seaEngineGetDangerLevel()
    local attribute = player:GetAttribute("DangerLevel")
    local danger = tonumber(attribute) or 0
    local util = ReplicatedStorage:FindFirstChild("Util")
    local getDanger = util and util:FindFirstChild("GetDangerLevel")
    if getDanger and getDanger:IsA("ModuleScript") then
        local ok, module = pcall(require, getDanger)
        if ok and type(module) == "function" then
            local success, result = pcall(module, danger)
            if success and type(result) == "table" then
                return tonumber(result.level) or danger
            end
        end
    end
    return danger
end

local function seaEngineGetEndlessPoint()
    return Core.SeaEvent.EndlessSeaPoint or Vector3.new(-118834.52, 0, 999920.06)
end

local function seaEngineGetSailingDestination(boatStatus, target)
    if target and target.Position then return target.Position end
    local zone = seaEngineGetZonePoint()
    if not zone then return nil end
    local danger = seaEngineGetDangerLevel()
    if Config.SeaEventEngineZone == "Level 6" and danger < 6 then
        local seatPosition = boatStatus and boatStatus.Position or seaEnginePlayerPosition()
        if seatPosition then
            local direction = seaEngineGetEndlessPoint() - seatPosition
            local flat = Vector3.new(direction.X, 0, direction.Z)
            if flat.Magnitude > 1 then
                return Vector3.new(seatPosition.X, 0, seatPosition.Z) + flat.Unit * Config.SeaEventEngineCircleRadius
            end
        end
    end
    return zone
end

local function seaEngineGetCirclePoint(center, radius)
    if typeof(center) ~= "Vector3" then return nil end
    local step = math.max(0.1, Config.SeaEventEngineCircleSpeed)
    SeaEventRuntime.CurrentCircleAngle = (SeaEventRuntime.CurrentCircleAngle + step) % (math.pi * 2)
    return center + Vector3.new(math.cos(SeaEventRuntime.CurrentCircleAngle) * radius, 0,
        math.sin(SeaEventRuntime.CurrentCircleAngle) * radius)
end

local function seaEngineShouldCircle(target, danger)
    if not Config.SeaEventEngineCircleWhenIdle or target then return false end
    if Config.SeaEventEngineZone == "Level 6" and danger < 6 then return true end
    return true
end

local function seaEngineGetShipStand(model, playerPosition)
    if not model then return nil end
    local engine = model:FindFirstChild("Engine")
    if not engine or not engine:IsA("BasePart") then return nil end
    local ok, boxCFrame, boxSize = pcall(function() return model:GetBoundingBox() end)
    if not ok then
        boxCFrame = engine.CFrame
        boxSize = engine.Size
    end
    local right = Vector3.new(boxCFrame.RightVector.X, 0, boxCFrame.RightVector.Z)
    if right.Magnitude < 0.1 then right = Vector3.new(1, 0, 0) else right = right.Unit end
    if SeaEventRuntime.LastTargetModel ~= model then
        SeaEventRuntime.CurrentAttackSide = (right:Dot(playerPosition - engine.Position) < 0) and -1 or 1
        SeaEventRuntime.CurrentAttackHeight = "Low"
        SeaEventRuntime.ShipStall[model] = {
            Health = seaEngineGetHealth(model),
            ChangedAt = seaEngineNow(),
            LastSideChange = seaEngineNow(),
            LastPosition = playerPosition
        }
    end
    local memory = SeaEventRuntime.ShipStall[model]
    local health = seaEngineGetHealth(model)
    if memory and health and memory.Health and health < memory.Health then
        memory.Health = health
        memory.ChangedAt = seaEngineNow()
    elseif memory and health and memory.Health == nil then
        memory.Health = health
    end
    if memory and seaEngineNow() - memory.ChangedAt > 2 and Config.SeaEventEngineShipSideSwitch then
        if seaEngineDistance(memory.LastPosition, playerPosition) < 12 then
            SeaEventRuntime.CurrentAttackSide *= -1
            memory.LastSideChange = seaEngineNow()
            memory.ChangedAt = seaEngineNow()
            memory.LastPosition = playerPosition
        end
    end
    local height = math.max(engine.Position.Y + 3, 12)
    if SeaEventRuntime.CurrentAttackHeight == "High" then height = engine.Position.Y + Config.SeaEventEngineShipHeight end
    local sideDistance = math.min(boxSize.X / 2, Config.SeaEventEngineShipSideDistance) + 12
    local destination = Vector3.new(engine.Position.X, height, engine.Position.Z)
        + right * SeaEventRuntime.CurrentAttackSide * sideDistance
    if Config.SeaEventEngineShipHeightSwitch and memory and seaEngineNow() - memory.ChangedAt > 5 then
        SeaEventRuntime.CurrentAttackHeight = SeaEventRuntime.CurrentAttackHeight == "High" and "Low" or "High"
        memory.ChangedAt = seaEngineNow()
    end
    return destination, engine.Position, memory
end

local function seaEngineGetSeaBeastStand(model, playerPosition)
    if not model then return nil end
    local root = model:FindFirstChild("HumanoidRootPart")
    if not root or not root:IsA("BasePart") then return nil end
    local memory = SeaEventRuntime.SeaBeastMemory[model]
    if not memory then
        local delta = Vector3.new(playerPosition.X - root.Position.X, 0, playerPosition.Z - root.Position.Z)
        local side = delta.Magnitude > 1 and delta.Unit or Vector3.new(1, 0, 0)
        memory = {
            Side = side,
            LastPosition = root.Position,
            LastJumpAt = 0,
            LastSurfaceAt = seaEngineNow(),
            LastAttackAt = 0
        }
        SeaEventRuntime.SeaBeastMemory[model] = memory
    end
    local delta = Vector3.new(playerPosition.X - root.Position.X, 0, playerPosition.Z - root.Position.Z)
    if delta.Magnitude > 1 then memory.Side = delta.Unit end
    if seaOpIsSubmerged({Model = model}) then
        memory.SubmergedAt = memory.SubmergedAt or seaEngineNow()
        return nil, root.Position, "Submerged"
    end
    memory.SubmergedAt = nil
    memory.LastSurfaceAt = seaEngineNow()
    local height = math.max(100, root.Position.Y + 60)
    if math.abs(root.Position.Y + 60) > 175 then height = 140 end
    local stand = Vector3.new(root.Position.X, height, root.Position.Z)
        + memory.Side * Config.SeaEventEngineSeaBeastSideDistance
    return stand, root.Position, "Surface"
end

local function seaEngineGetLeviathanStand(target, playerPosition)
    if not target or not target.Model then return nil end
    local segment = expeditionGetLeviathanPriorityPart(target.Model)
    local root = segment and segment.Root or seaEngineGetTargetRoot(target.Model, "Leviathan")
    if not root then return nil end
    local direction = Vector3.new(playerPosition.X - root.Position.X, 0, playerPosition.Z - root.Position.Z)
    if direction.Magnitude < 1 then direction = Vector3.new(1, 0, 0) else direction = direction.Unit end
    local destination = root.Position + direction * Config.SeaEventEngineStopDistance
    destination = Vector3.new(destination.X, math.max(root.Position.Y + 35, Config.SeaEventEngineShipHeight), destination.Z)
    return destination, root.Position, segment
end

local function seaEngineGetCombatPosition(target)
    if not target then return nil end
    local playerPosition = seaEnginePlayerPosition()
    if not playerPosition then return nil end
    local kind = seaOpNormalizeKind(target.Kind)
    if kind == "Ship" or kind == "Ghost Ship" then
        return seaEngineGetShipStand(target.Model, playerPosition)
    elseif kind == "Sea Beast" and Config.SeaEventEngineSeaBeastPositioning then
        return seaEngineGetSeaBeastStand(target.Model, playerPosition)
    elseif kind == "Leviathan" then
        return seaEngineGetLeviathanStand(target, playerPosition)
    end
    local root = seaEngineGetTargetRoot(target.Model, kind)
    if not root then return nil end
    local offset = Vector3.new(playerPosition.X - root.Position.X, 0, playerPosition.Z - root.Position.Z)
    if offset.Magnitude < 1 then offset = Vector3.new(1, 0, 0) else offset = offset.Unit end
    local profile = seaEngineGetProfile(target)
    local position = root.Position + offset * (profile.StopDistance or Config.SeaEventEngineStopDistance)
    return Vector3.new(position.X, math.max(root.Position.Y + (profile.Height or 80), 40), position.Z), root.Position
end

local function seaEngineGetWeaponForTarget(target)
    if target and target.Kind == "Lava Golem" then
        local preferred = Config.PrehistoricGolemWeaponName
        local exact = preferred and preferred ~= "Any" and Core:GetTool(preferred)
        if exact then return exact, getToolCategory(exact) end
    elseif target and target.Kind == "Volcano Vent" then
        local previous = Config.Weapon
        Config.Weapon = Config.PrehistoricVentWeaponCategory or "Gun"
        local selected = findWeapon()
        Config.Weapon = previous
        if selected then return selected, getToolCategory(selected) end
    end
    local profile = seaEngineGetProfile(target)
    local wanted = Config.SeaEventEngineUseProfileWeapons and profile.Weapon or Config.Weapon
    local previous = Config.Weapon
    if wanted and wanted ~= "Any" then Config.Weapon = wanted end
    local tool = findWeapon()
    Config.Weapon = previous
    return tool, wanted
end

local function seaEngineEquipWeapon(tool)
    if not tool then return false end
    local character, humanoid = seaEnginePlayer()
    if not character or not humanoid then return false end
    if tool.Parent == character then return true end
    if Config.AutoEquip then
        local ok = pcall(function() humanoid:EquipTool(tool) end)
        return ok and tool.Parent == character
    end
    return false
end

local function seaEngineCanAttack(target)
    if not target or not target.Model or not seaEngineIsAlive(target.Model) then return false end
    if seaEngineGetHealth(target.Model) and seaEngineGetHealth(target.Model) <= 0 then return false end
    if Config.SeaEventEnginePauseWhenSubmerged and target.Kind == "Sea Beast" then
        if seaOpIsSubmerged(target) then return false end
    end
    if Config.SeaEventEnginePauseWhenDodging and Core:GetSeaEventDodgeState() then return false end
    if seaOpIsTargetInvulnerable(target) then return false end
    return true
end

local function seaEngineGetSkillCooldownBar(toolName, key)
    local gui = player:FindFirstChildOfClass("PlayerGui")
    local main = gui and gui:FindFirstChild("Main")
    local skills = main and main:FindFirstChild("Skills")
    local weapon = skills and skills:FindFirstChild(toolName)
    local skill = weapon and weapon:FindFirstChild(key)
    local cooldown = skill and skill:FindFirstChild("Cooldown")
    if cooldown and cooldown:IsA("GuiObject") then
        return cooldown.AbsoluteSize.X <= 0
    end
    return nil
end

local function seaEngineGetSkillMemory(toolName, key)
    SeaEventRuntime.SkillCooldowns[toolName] = SeaEventRuntime.SkillCooldowns[toolName] or {}
    local memory = SeaEventRuntime.SkillCooldowns[toolName][key]
    if not memory then
        memory = {LastCast = nil, CoolStart = nil, Learned = nil, Attempts = 0}
        SeaEventRuntime.SkillCooldowns[toolName][key] = memory
    end
    return memory
end

local function seaEngineUpdateSkillCooldowns()
    local now = seaEngineNow()
    for toolName, keys in pairs(SeaEventRuntime.SkillCooldowns) do
        for key, memory in pairs(keys) do
            local ready = seaEngineGetSkillCooldownBar(toolName, key)
            if ready == false then
                memory.CoolStart = memory.CoolStart or now
            elseif ready == true and memory.CoolStart then
                memory.Learned = math.clamp(now - memory.CoolStart, 0.1, 30)
                memory.CoolStart = nil
                memory.LastCast = nil
            end
        end
    end
end

local function seaEngineSkillReady(toolName, key)
    local tool = Core:GetTool(toolName)
    local disabled = false
    pcall(function() disabled = tool and tool:GetAttribute("DisabledSkill" .. key) == true end)
    if disabled then return false end
    local ready = seaEngineGetSkillCooldownBar(toolName, key)
    if ready == false then return false end
    local character = player.Character
    local held = character and character:FindFirstChild(toolName)
    if held and ready ~= nil then return ready end
    local memory = seaEngineGetSkillMemory(toolName, key)
    if memory.LastCast then
        return seaEngineNow() - memory.LastCast >= (memory.Learned or Config.SeaEventEngineSkillDefaultCooldown)
    end
    return true
end

local function seaEngineRecordSkillCast(toolName, key)
    local memory = seaEngineGetSkillMemory(toolName, key)
    memory.LastCast = seaEngineNow()
    memory.CoolStart = nil
    memory.Attempts += 1
end

local function seaEngineTryUseSkill(target, tool, category)
    if not Config.SeaEventEngineAutoSkills then return false end
    local profile = seaEngineGetProfile(target)
    if not profile.Skill then return false end
    local kind = seaOpNormalizeKind(target.Kind)
    if Config.SeaEventEngineSkillTargets and Config.SeaEventEngineSkillTargets[kind] == false then return false end
    local now = seaEngineNow()
    local lastSkill = SeaEventRuntime.LastSkillByKind[kind] or 0
    local interval = (Config.SeaEventEngineSkillIntervalByKind and Config.SeaEventEngineSkillIntervalByKind[kind])
        or Config.SeaEventEngineSkillInterval
    if now - lastSkill < interval then return false end
    if not tool or not seaEngineEquipWeapon(tool) then return false end
    category = category or getToolCategory(tool)
    local configured = Config.SeaEventEngineSkillKeys[category] or {}
    local enabled = Config.SeaEventEngineSkillKeyEnabled[category] or {}
    local keys = {}
    for _, key in ipairs(configured) do
        if enabled[key] ~= false then table.insert(keys, key) end
    end
    if #keys == 0 then return false end
    seaEngineUpdateSkillCooldowns()
    local startCursor = (State.SkillCursor[category] or 0) % #keys + 1
    local keyCooldown = tonumber(Config.SeaEventEngineSkillKeyCooldown) or 0.8
    local categoryCooldown = tonumber(Config.SeaEventEngineSkillCategoryCooldown) or 0.3
    if now - (SeaEventRuntime.LastSkillByCategory[category] or 0) < categoryCooldown then return false end
    for offset = 0, #keys - 1 do
        local cursor = (startCursor + offset - 1) % #keys + 1
        local key = keys[cursor]
        local keyId = category .. ":" .. key
        if now - (SeaEventRuntime.LastSkillByKey[keyId] or 0) >= keyCooldown
            and seaEngineSkillReady(tool.Name, key) then
            local ok, reason = Core:ActivateSeaEventSkill(key)
            if ok then
                State.SkillCursor[category] = cursor
                State.LastSkill = now
                SeaEventRuntime.LastSkill = now
                SeaEventRuntime.LastSkillByKind[kind] = now
                SeaEventRuntime.LastSkillByKey[keyId] = now
                SeaEventRuntime.LastSkillByCategory[category] = now
                seaEngineRecordSkillCast(tool.Name, key)
                SeaEventRuntime.Session.Skills += 1
                SeaEventRuntime.LastSkillFailure = "None"
                table.insert(SeaEventRuntime.SkillHistory, {
                    Time = now,
                    Kind = kind,
                    Category = category,
                    Key = key,
                    Tool = tool.Name,
                    Target = target.Model.Name
                })
                while #SeaEventRuntime.SkillHistory > 40 do table.remove(SeaEventRuntime.SkillHistory, 1) end
                seaOpRecord("Sea Skill", tool.Name, category .. " " .. key .. " on " .. target.Model.Name)
                return true
            end
            SeaEventRuntime.SkillFailures += 1
            SeaEventRuntime.LastSkillFailure = tostring(reason or "Input failed") .. " (" .. category .. " " .. key .. ")"
            SeaEventRuntime.LastSkillByKey[keyId] = now
            SeaEventRuntime.LastSkillByCategory[category] = now
        end
    end
    return false
end

local function seaEngineTryM1(target, tool)
    if not Config.SeaEventEngineAutoM1 or not tool then return false end
    local now = seaEngineNow()
    if now - SeaEventRuntime.LastM1 < Config.SeaEventEngineM1Interval then return false end
    if not seaEngineEquipWeapon(tool) then return false end
    if not seaEngineCanAttack(target) then return false end
    local focus = seaEngineGetTargetRoot(target.Model, target.Kind)
    if not focus then return false end
    local playerPosition = seaEnginePlayerPosition()
    if not playerPosition then return false end
    local range = Config.Range
    local kind = seaOpNormalizeKind(target.Kind)
    if kind == "Ship" or kind == "Ghost Ship" then range = math.max(range, 400) end
    if kind == "Sea Beast" then range = math.max(range, 350) end
    if seaEngineDistance(playerPosition, focus.Position) > range then return false end
    SeaEventRuntime.LastM1 = now
    State.LastAttack = now
    local ok = pcall(function() tool:Activate() end)
    if ok then
        SeaEventRuntime.Session.M1Actions += 1
        return true
    end
    return false
end

local function seaEngineGetPlayerHealthPercent()
    local _, humanoid = seaEnginePlayer()
    if not humanoid or humanoid.MaxHealth <= 0 then return 1 end
    return humanoid.Health / humanoid.MaxHealth
end

local function seaEngineIsPlayerLow()
    return seaEngineGetPlayerHealthPercent() <= Config.SeaEventEnginePlayerHealthLimit
end

local function seaEngineStartDodge(position, reason)
    if typeof(position) ~= "Vector3" then return false end
    SeaEventRuntime.LastDodge = seaEngineNow()
    SeaEventRuntime.Session.Dodges += 1
    SeaEventRuntime.CurrentSubstate = "Dodge: " .. tostring(reason or "Threat")
    SeaOperations.LastDodgePosition = position
    SeaOperations.LastDodgeAt = seaEngineNow()
    if Config.SeaEventEngineAutoDodge then
        local _, humanoid, root = seaEnginePlayer()
        if root and humanoid and not humanoid.SeatPart then
            Core:MoveTo(position, nil, "Sea Event dodge", 8)
        end
    end
    seaOpRecord("Sea Event Dodge", tostring(reason or "Threat"), "Dodge destination selected")
    return true
end

local function seaEngineHandleTerrorshark()
    if not Config.SeaEventEngineAutoDodge then return false end
    local now = seaEngineNow()
    if now < Core.SeaEvent.TerrorsharkDodgeUntil then
        local position = Core:GetSeaEventDodgePosition()
        if position then seaEngineStartDodge(position, "Terrorshark warning") end
        return true
    end
    return false
end

local function seaEngineHandleSeaBeastDodge()
    if not Config.SeaEventEngineAutoDodge then return false end
    if Core:GetSeaEventDodgeState() then
        local position = Core:GetSeaEventDodgePosition()
        if position then
            seaEngineStartDodge(position, "Sea Beast animation")
            return true
        end
    end
    return false
end

local function seaEngineHandleDodge(target)
    if not target then return false end
    if seaEngineHandleTerrorshark() then return true end
    if target.Kind == "Sea Beast" and seaEngineHandleSeaBeastDodge() then return true end
    if Config.SeaEventEnginePauseWhenDodging and Core:GetSeaEventDodgeState() then
        SeaEventRuntime.Session.CombatPauses += 1
        return true
    end
    return false
end

local function seaEngineUpdateSeaBeastWatchers()
    Core:WatchSeaBeastAnimations()
    local folder = Workspace:FindFirstChild("SeaBeasts")
    if not folder then return end
    for _, model in ipairs(folder:GetChildren()) do
        if model:IsA("Model") and not SeaEventRuntime.AnimationConnections[model] then
            local animator = model:FindFirstChildWhichIsA("Animator", true)
            if animator then
                SeaEventRuntime.AnimationConnections[model] = animator.AnimationPlayed:Connect(function(track)
                    local name = track.Animation and track.Animation.Name or "Unknown"
                    local multiplier = Core.SeaEvent.SeaBeastAttackMultipliers[name]
                    if multiplier and Config.SeaEventEngineAutoDodge then
                        local duration = math.max(0.2, (track.Length or 1) * multiplier + 0.3)
                        SeaEventRuntime.DodgeTracks[track] = seaEngineNow() + duration
                        SeaEventRuntime.Session.Dodges += 1
                        seaOpRecord("Sea Beast Animation", model.Name, name .. " / " .. tostring(duration) .. " seconds")
                    end
                end)
            end
        end
    end
    for model, connection in pairs(SeaEventRuntime.AnimationConnections) do
        if not seaEngineIsAlive(model) then
            pcall(function() connection:Disconnect() end)
            SeaEventRuntime.AnimationConnections[model] = nil
        end
    end
    local now = seaEngineNow()
    for track, expiresAt in pairs(SeaEventRuntime.DodgeTracks) do
        if now >= expiresAt then SeaEventRuntime.DodgeTracks[track] = nil end
    end
end

local function seaEngineGetTerrorWarningReport()
    local warning = Core.SeaEvent.TerrorsharkDodgeUntil
    local remaining = math.max(0, warning - seaEngineNow())
    local nearby = seaEngineFindTarget("Terrorshark", 500)
    return table.concat({
        "Terrorshark nearby: " .. tostring(nearby ~= nil),
        "Target: " .. tostring(nearby and nearby.Model.Name or "None"),
        "Distance: " .. tostring(nearby and math.floor(nearby.Distance) or "N/A"),
        "Warning remaining: " .. string.format("%.2f", remaining) .. " s",
        "Player health: " .. tostring(math.floor(seaEngineGetPlayerHealthPercent() * 100)) .. "%"
    }, "\n")
end

local function seaEngineGetSeaBeastReport()
    local target = seaEngineFindTarget("Sea Beast", Config.SeaEventEngineSeaBeastRange)
    if not target then return "No Sea Beast detected in configured range" end
    local memory = SeaEventRuntime.SeaBeastMemory[target.Model]
    local stand, focus, phase = seaEngineGetSeaBeastStand(target.Model, seaEnginePlayerPosition() or Vector3.zero)
    return table.concat({
        "Name: " .. target.Model.Name,
        "Phase: " .. tostring(phase),
        "Health: " .. tostring(target.Health or "Unknown"),
        "Distance: " .. tostring(math.floor(target.Distance)),
        "Submerged: " .. tostring(seaOpIsSubmerged(target)),
        "Stand position: " .. tostring(stand),
        "Focus position: " .. tostring(focus),
        "Side vector: " .. tostring(memory and memory.Side or "Unknown"),
        "Dodge tracks: " .. tostring(#SeaEventRuntime.DodgeTracks)
    }, "\n")
end

local function seaEngineGetShipReport()
    local target = seaEngineFindTarget("Ship", Config.SeaEventEngineScanRadius)
        or seaEngineFindTarget("Ghost Ship", Config.SeaEventEngineScanRadius)
    if not target then return "No ship detected" end
    local stand, focus = seaEngineGetShipStand(target.Model, seaEnginePlayerPosition())
    local components = seaOpFindShipComponents(target.Model)
    local lines = {
        "Ship: " .. target.Model.Name,
        "Kind: " .. target.Kind,
        "Health: " .. tostring(target.Health or "Unknown"),
        "Phase: " .. tostring(target.Phase),
        "Distance: " .. tostring(math.floor(target.Distance)),
        "Stand: " .. tostring(stand),
        "Engine: " .. tostring(focus)
    }
    for _, component in ipairs(components) do
        table.insert(lines, component.Kind .. " / " .. component.Name .. " / " .. tostring(math.floor(component.Distance)))
    end
    return table.concat(lines, "\n")
end

local function seaEngineGetLeviathanReport()
    local model = expeditionGetLeviathanModels()[1]
    if not model then return "No Leviathan detected" end
    local segments = expeditionGetLeviathanParts(model)
    local active = 0
    local health = 0
    local known = 0
    local lines = {"Leviathan: " .. model.Name, "Segment count: " .. tostring(#segments)}
    for _, segment in ipairs(segments) do
        if segment.HealthEnabled then active += 1 end
        if segment.Health then
            health += segment.Health
            known += 1
        end
        table.insert(lines, string.format("%s | HP %s | Active %s | %d studs",
            segment.Name, tostring(segment.Health or "N/A"),
            tostring(segment.HealthEnabled), math.floor(segment.Distance or 0)))
    end
    table.insert(lines, "Active segments: " .. tostring(active))
    table.insert(lines, "Known total health: " .. tostring(known > 0 and health or "N/A"))
    table.insert(lines, "Selected segment: " .. tostring(expeditionGetLeviathanPriorityPart() and expeditionGetLeviathanPriorityPart().Name or "None"))
    return table.concat(lines, "\n")
end

local function seaEngineGetTargetReport()
    local target = SeaEventRuntime.CurrentTarget
    if not target then return "No Sea Event target selected" end
    local current = seaEngineBuildTarget(target.Model, target.Kind)
    if not current then return "Target is no longer valid" end
    local profile = seaEngineGetProfile(current)
    local duration = seaEngineNow() - (SeaEventRuntime.SpawnTimes[current.Model] or seaEngineNow())
    return table.concat({
        "Name: " .. current.Model.Name,
        "Kind: " .. current.Kind,
        "Phase: " .. current.Phase,
        "Health: " .. tostring(current.Health or "Unknown"),
        "Max health: " .. tostring(current.MaxHealth or "Unknown"),
        "Health percent: " .. tostring(current.HealthPercent and math.floor(current.HealthPercent * 100) .. "%" or "Unknown"),
        "Distance: " .. tostring(math.floor(current.Distance)) .. " studs",
        "Threat: " .. tostring(current.Threat),
        "Profile: " .. tostring(profile.Weapon),
        "Stop distance: " .. tostring(profile.StopDistance),
        "Tracked for: " .. tostring(math.floor(duration)) .. " seconds",
        "Position: " .. tostring(current.Position)
    }, "\n")
end

local function seaEngineGetBoatReport()
    local status = seaEngineGetBoatStatus()
    if not status.Exists then return "No player boat found" end
    local _, humanoid = seaEnginePlayer()
    return table.concat({
        "Boat: " .. status.Name,
        "Health: " .. tostring(status.Health or "Unknown"),
        "Max health: " .. tostring(status.MaxHealth or "Unknown"),
        "Health percent: " .. tostring(status.HealthPercent and math.floor(status.HealthPercent * 100) .. "%" or "Unknown"),
        "Speed: " .. tostring(math.floor(status.Speed)),
        "Position: " .. tostring(status.Position),
        "Seat: " .. tostring(status.Seat),
        "Player seated: " .. tostring(humanoid and status.Seat and humanoid.SeatPart == status.Seat or false),
        "Stuck count: " .. tostring(SeaOperations.StuckCount),
        "Last recovery: " .. tostring(SeaEventRuntime.LastBoatStuck)
    }, "\n")
end

local function seaEngineGetSessionReport()
    local session = SeaEventRuntime.Session
    local elapsed = math.max(0, os.time() - session.StartedAt)
    local lines = {
        "Runtime: " .. tostring(math.floor(elapsed)) .. " seconds",
        "Events seen: " .. tostring(session.EventsSeen),
        "Events defeated: " .. tostring(session.EventsDefeated),
        "Spawn events: " .. tostring(session.SpawnEvents),
        "Despawn events: " .. tostring(session.DespawnEvents),
        "Target changes: " .. tostring(session.TargetsChanged),
        "Damage changes: " .. tostring(session.DamageEvents),
        "Boat purchases: " .. tostring(session.BoatPurchases),
        "Boat failures: " .. tostring(session.BoatFailures),
        "Boat recoveries: " .. tostring(session.BoatRecoveries),
        "Dodges: " .. tostring(session.Dodges),
        "Skills: " .. tostring(session.Skills),
        "Skill failures: " .. tostring(SeaEventRuntime.SkillFailures or 0),
        "Last skill failure: " .. tostring(SeaEventRuntime.LastSkillFailure or "None"),
        "M1 actions: " .. tostring(session.M1Actions),
        "Zone changes: " .. tostring(session.ZoneChanges),
        "Combat pauses: " .. tostring(session.CombatPauses),
        "Ship raid evasions: " .. tostring(session.ShipFlees or 0),
        "Boat orbit enabled: " .. tostring(Config.SeaEventEngineKeepBoatMoving),
        "Last combat boat orbit: " .. tostring(SeaEventRuntime.LastCombatBoatOrbit or "None"),
        "Last event: " .. tostring(session.LastEvent)
    }
    for kind, count in pairs(SeaEventRuntime.EventCounts) do
        table.insert(lines, kind .. ": " .. tostring(count))
    end
    return table.concat(lines, "\n")
end

function CIAEventEngine:SyncSeaEngine()
    local target = SeaEventRuntime.CurrentTarget
    local boat = SeaEventRuntime.CurrentBoat
    self.AutomationSnapshot = {
        Enabled = Config.SeaEventEngineEnabled and Config.SeaEventEngineAutoPilot,
        State = SeaEventRuntime.CurrentState,
        Target = target and (target.Kind .. " / " .. target.Model.Name) or "None",
        Boat = boat and boat.Name or "None",
        BoatOrbit = Config.SeaEventEngineKeepBoatMoving,
        ShipFlees = SeaEventRuntime.Session.ShipFlees or 0,
        PrehistoricPhase = Expedition.Prehistoric and Expedition.Prehistoric.Phase or "Not scanned",
        PrehistoricVents = Expedition.Prehistoric and Expedition.Prehistoric.ActiveVents or 0,
        PrehistoricGolems = Expedition.Prehistoric and Expedition.Prehistoric.LivingGolems or 0,
        SyncedAt = os.clock()
    }
    return self.AutomationSnapshot
end

function CIAEventEngine:GetUnifiedReport()
    self:SyncSeaEngine()
    return table.concat({
        self:GetReport(),
        "SEA EVENT AUTOMATION",
        seaEngineGetSessionReport(),
        "LEVIATHAN HUNT",
        LeviathanHunt:GetReport(),
        "CREW AND BOAT READINESS",
        LeviathanReadiness:GetReport(),
        "PREHISTORIC EVENT",
        expeditionGetPrehistoricEventReport(),
        "EXPEDITION LOOT AUDIT",
        expeditionGetLootAuditReport()
    }, "\n\n")
end

local function seaEngineGetStateReport()
    return table.concat({
        "Engine: " .. tostring(Config.SeaEventEngineEnabled),
        "Autopilot: " .. tostring(Config.SeaEventEngineAutoPilot),
        "State: " .. SeaEventRuntime.CurrentState,
        "Substate: " .. SeaEventRuntime.CurrentSubstate,
        "Zone: " .. tostring(SeaEventRuntime.CurrentZone),
        "Danger level: " .. tostring(seaEngineGetDangerLevel()),
        "Target: " .. tostring(SeaEventRuntime.CurrentTarget and SeaEventRuntime.CurrentTarget.Model.Name or "None"),
        "Target kind: " .. tostring(SeaEventRuntime.CurrentTarget and SeaEventRuntime.CurrentTarget.Kind or "None"),
        "Boat: " .. tostring(SeaEventRuntime.CurrentBoat and SeaEventRuntime.CurrentBoat.Name or "None"),
        "Destination: " .. tostring(SeaEventRuntime.CurrentDestination),
        "Combat point: " .. tostring(SeaEventRuntime.CurrentCombatPoint),
        "Third Sea: " .. tostring(seaEngineIsThirdSea())
    }, "\n")
end

local function seaEngineGetHistoryReport()
    local lines = {}
    for index = math.max(1, #SeaEventRuntime.StateHistory - 25), #SeaEventRuntime.StateHistory do
        local item = SeaEventRuntime.StateHistory[index]
        table.insert(lines, os.date("%H:%M:%S", item.Time) .. " | " .. item.From .. " -> " .. item.To .. " | " .. item.Detail)
    end
    return #lines > 0 and table.concat(lines, "\n") or "No state transitions"
end

local function seaEngineGetDamageReport()
    local lines = {}
    for index = math.max(1, #SeaEventRuntime.DamageHistory - 25), #SeaEventRuntime.DamageHistory do
        local item = SeaEventRuntime.DamageHistory[index]
        table.insert(lines, os.date("%H:%M:%S", item.Time) .. " | " .. item.Name .. " | -" .. tostring(math.floor(item.Lost)) .. " HP")
    end
    return #lines > 0 and table.concat(lines, "\n") or "No target damage changes recorded"
end

local function seaEngineGetSpawnReport()
    local lines = {}
    for index = math.max(1, #SeaEventRuntime.SpawnHistory - 30), #SeaEventRuntime.SpawnHistory do
        local item = SeaEventRuntime.SpawnHistory[index]
        table.insert(lines, os.date("%H:%M:%S", item.Time) .. " | " .. item.Kind .. " | " .. item.Name .. " | " .. tostring(math.floor(item.Distance)) .. " studs")
    end
    return #lines > 0 and table.concat(lines, "\n") or "No event spawns recorded"
end

local function seaEngineRefreshAll()
    seaEngineInvalidateSpawnCache()
    SeaEventRuntime.LastTargetScan = 0
    SeaOperations.LastThreatScan = 0
    SeaOperations.LastResourceScan = 0
    local targets = seaEngineScanTargets(true)
    seaOpThreatScan()
    seaOpScanResources(true)
    seaOpUpdateTelemetry()
    seaOpRecord("Engine Refresh", "Sea Events", tostring(#targets) .. " target(s) scanned")
    return targets
end

local function seaEngineGetNearestTarget(kind)
    local best
    local bestDistance = math.huge
    for _, target in ipairs(seaEngineScanTargets(true)) do
        if (not kind or target.Kind == kind) and target.Distance < bestDistance then
            best = target
            bestDistance = target.Distance
        end
    end
    return best
end

local function seaEngineGetThreatTarget()
    local position = seaEnginePlayerPosition()
    if not position then return nil end
    local best
    local bestDistance = Config.SeaEventEngineThreatRadius
    for _, folderName in ipairs({"Enemies", "SeaBeasts"}) do
        local folder = Workspace:FindFirstChild(folderName)
        if folder then
            for _, model in ipairs(folder:GetChildren()) do
                if model:IsA("Model") and model.Name ~= "Shark" and model.Name ~= "Piranha" then
                    local name = string.lower(model.Name)
                    local isThreat = name:find("terror", 1, true) or name:find("leviathan", 1, true)
                    if isThreat then
                        local root = Core:GetSeaEventRoot(model)
                        if root then
                            local distance = seaEngineDistance(position, root.Position)
                            if distance < bestDistance then
                                bestDistance = distance
                                best = {
                                    Model = model,
                                    Kind = "Threat",
                                    Position = root.Position,
                                    Root = root,
                                    Distance = distance,
                                    Health = seaEngineGetHealth(model)
                                }
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end

local function seaEngineGetPrehistoricVentTarget()
    if not Config.PrehistoricAutoCloseVents or not Expedition.Prehistoric.Active
        or Expedition.Prehistoric.Phase ~= "Close Vents" then return nil end
    local playerPosition = seaEnginePlayerPosition()
    if not playerPosition then return nil end
    local selected
    local selectedDistance = math.huge
    for _, vent in ipairs(Expedition.Prehistoric.Vents or {}) do
        if vent.Active and vent.Object and vent.Object.Parent then
            local memory = Expedition.Prehistoric.VentMemory
            if not memory then memory = setmetatable({}, {__mode = "k"}); Expedition.Prehistoric.VentMemory = memory end
            local state = memory[vent.Object]
            if not state or seaEngineNow() - (state.LastAttempt or 0) >= Config.PrehistoricVentCastInterval then
                local target = seaEngineBuildTarget(vent.Object, "Volcano Vent")
                if target and target.Distance < selectedDistance then
                    selected = target
                    selectedDistance = target.Distance
                end
            end
        end
    end
    return selected
end

local function seaEngineRestorePrehistoricGolem(model, memory)
    memory = memory or (Expedition.Prehistoric.GolemMemory and Expedition.Prehistoric.GolemMemory[model])
    if not memory then return false end
    local humanoid = memory.Humanoid
    local root = memory.Root
    if humanoid and humanoid.Parent then
        pcall(function()
            humanoid.WalkSpeed = memory.WalkSpeed
            humanoid.JumpPower = memory.JumpPower
            humanoid.PlatformStand = memory.PlatformStand
            humanoid.AutoRotate = memory.AutoRotate
        end)
    end
    if root and root.Parent and memory.RootCFrame then
        pcall(function()
            root.CFrame = memory.RootCFrame
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
        end)
    end
    if Expedition.Prehistoric.GolemMemory then
        Expedition.Prehistoric.GolemMemory[model] = nil
    end
    return true
end

local function seaEngineRestorePrehistoricGolems()
    local memory = Expedition.Prehistoric.GolemMemory
    if not memory then return 0 end
    local restored = 0
    for model, state in pairs(memory) do
        if seaEngineRestorePrehistoricGolem(model, state) then restored += 1 end
    end
    return restored
end

local function seaEngineUpdatePrehistoricGolemContainment()
    local data = Expedition.Prehistoric
    if not Config.PrehistoricGolemContainment or not data.Active or not data.Relic then
        seaEngineRestorePrehistoricGolems()
        return false
    end
    local relicPosition = expeditionPosition(data.Relic)
    if not relicPosition then
        seaEngineRestorePrehistoricGolems()
        return false
    end
    local vents = data.Vents or {}
    local volcanoPosition, count = Vector3.zero, 0
    for _, vent in ipairs(vents) do
        if vent.Position then
            volcanoPosition += vent.Position
            count += 1
        end
    end
    if count > 0 then volcanoPosition /= count else volcanoPosition = relicPosition + Vector3.new(0, 0, -100) end
    local away = Vector3.new(relicPosition.X - volcanoPosition.X, 0, relicPosition.Z - volcanoPosition.Z)
    if away.Magnitude < 0.1 then away = Vector3.new(0, 0, 1) else away = away.Unit end
    local cage = relicPosition + away * Config.PrehistoricGolemContainmentDistance + Vector3.new(0, 28, 0)
    local memory = data.GolemMemory
    if not memory then memory = setmetatable({}, {__mode = "k"}); data.GolemMemory = memory end
    local currentTarget = SeaEventRuntime.CurrentTarget
    local fighting = currentTarget and currentTarget.Kind == "Lava Golem" and currentTarget.Model or nil
    local activeModels = {}
    local index = 0
    for _, model in ipairs(data.Golems or {}) do
        if model and model.Parent then
            activeModels[model] = true
            if model == fighting then
                seaEngineRestorePrehistoricGolem(model)
            else
                local humanoid = model:FindFirstChildOfClass("Humanoid")
                local root = Core:GetSeaEventRoot(model)
                if humanoid and root then
                    local state = memory[model]
                    if not state then
                        state = {
                            Humanoid = humanoid,
                            Root = root,
                            WalkSpeed = humanoid.WalkSpeed,
                            JumpPower = humanoid.JumpPower,
                            PlatformStand = humanoid.PlatformStand,
                            AutoRotate = humanoid.AutoRotate,
                            RootCFrame = root.CFrame
                        }
                        memory[model] = state
                    end
                    index += 1
                    local angle = index * (math.pi * (3 - math.sqrt(5)))
                    local destination = cage + Vector3.new(math.cos(angle) * 8, 0, math.sin(angle) * 8)
                    pcall(function()
                        humanoid.WalkSpeed = 0
                        humanoid.JumpPower = 0
                        humanoid.PlatformStand = true
                        humanoid.AutoRotate = false
                        root.CFrame = CFrame.new(destination)
                        root.AssemblyLinearVelocity = Vector3.zero
                        root.AssemblyAngularVelocity = Vector3.zero
                    end)
                    state.LastCageDestination = destination
                end
            end
        end
    end
    for model, state in pairs(memory) do
        if not activeModels[model] then seaEngineRestorePrehistoricGolem(model, state) end
    end
    data.ContainedGolems = index
    data.GolemCagePosition = cage
    return index > 0
end

local function seaEngineGetPrehistoricGolemTarget()
    if not Config.PrehistoricAutoGolemCombat or not Expedition.Prehistoric.Active
        or Expedition.Prehistoric.Phase ~= "Defeat Lava Golems" then return nil end
    local playerPosition = seaEnginePlayerPosition()
    if not playerPosition then return nil end
    local selected
    local selectedDistance = math.huge
    for _, model in ipairs(Expedition.Prehistoric.Golems or {}) do
        if model and model.Parent then
            local target = seaEngineBuildTarget(model, "Lava Golem")
            if target and target.Distance < selectedDistance then
                selected = target
                selectedDistance = target.Distance
            end
        end
    end
    return selected
end

local function seaEngineChooseTarget()
    local threat = seaEngineGetThreatTarget()
    if threat then return threat end
    local prehistoricVent = seaEngineGetPrehistoricVentTarget()
    if prehistoricVent then return prehistoricVent end
    local prehistoric = seaEngineGetPrehistoricGolemTarget()
    if prehistoric then return prehistoric end
    local target = seaEngineGetPriorityTarget()
    if target then return target end
    if Config.SeaEventEngineUseFarScan then
        local position = seaEnginePlayerPosition()
        if position then
            local far = Core:FindFarSeaEvent(position, Config.SeaEventEngineScanRadius)
            if far then
                local kind = seaEngineGetKindFromModel(far)
                if kind then return seaEngineBuildTarget(far, kind) end
            end
        end
    end
    return nil
end

local function seaEngineUpdateTarget(target)
    if not target or not target.Model then return false end
    local refreshed = seaEngineBuildTarget(target.Model, target.Kind)
    if not refreshed then
        seaEngineRecordDespawn(target.Model, target.Kind)
        seaEngineClearCurrentTarget("Target invalid or despawned")
        return false
    end
    SeaEventRuntime.CurrentTarget = refreshed
    State.Target = refreshed
    seaEngineTrackHealth(refreshed)
    return true
end

local function seaEngineMoveToCombatPosition(target, job, destinationOverride)
    local destination, focus, extra
    if typeof(destinationOverride) == "Vector3" then
        destination = destinationOverride
    else
        destination, focus, extra = seaEngineGetCombatPosition(target)
    end
    if not destination then return false end
    SeaEventRuntime.CurrentCombatPoint = destination
    local _, humanoid, root = seaEnginePlayer()
    if not root or not humanoid then return false end
    if humanoid.SeatPart then
        local seat = humanoid.SeatPart
        pcall(function() humanoid.Sit = false end)
        task.wait(0.15)
        if humanoid.SeatPart == seat then
            pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.GettingUp) end)
            task.wait(0.15)
        end
        if humanoid.SeatPart then return false end
    end
    local distance = seaEngineDistance(root.Position, destination)
    local profile = seaEngineGetProfile(target)
    local tolerance = math.max(12, math.min(profile.StopDistance or Config.SeaEventEngineStopDistance, 40))
    if distance <= tolerance then return true end
    Core:MoveTo(destination, job, "Sea Event combat position", tolerance)
    return true
end


local SeaEventPhaseDirector = {
    Version = "1.0.0",
    Enabled = true,
    Memory = setmetatable({}, {__mode = "k"}),
    Profiles = {
        ["Sea Beast"] = {
            SurfaceRange = 280,
            SubmergedRange = 360,
            PreferredSide = 230,
            RearOffset = 110,
            Height = 145,
            SubmergedHeight = 70,
            AttackCooldown = 0.45,
            SkillCooldown = 1.25,
            DodgeCooldown = 1.5,
            HealthWarning = 0.35,
            HealthCritical = 0.15,
            HealthRetreat = 0.08,
            MaxTargetDistance = 1600,
            RepositionThreshold = 85,
            SideSwitchInterval = 18,
            PhaseRefresh = 0.25
        },
        Leviathan = {
            SegmentRange = 450,
            PreferredRange = 260,
            Height = 155,
            RearOffset = 180,
            AttackCooldown = 0.5,
            SkillCooldown = 1.4,
            SegmentRefresh = 0.65,
            HealthWarning = 0.4,
            HealthCritical = 0.18,
            HealthRetreat = 0.1,
            MaxTargetDistance = 1800,
            RepositionThreshold = 100,
            SegmentLockDuration = 5,
            SegmentLostGrace = 2
        },
        Ship = {
            ComponentRange = 500,
            PreferredRange = 170,
            Height = 115,
            AttackCooldown = 0.35,
            SkillCooldown = 1.1,
            ComponentRefresh = 1,
            HealthWarning = 0.45,
            HealthCritical = 0.2,
            HealthRetreat = 0.1,
            MaxTargetDistance = 2000,
            RepositionThreshold = 70
        },
        Terrorshark = {
            PreferredRange = 220,
            Height = 145,
            AttackCooldown = 0.55,
            SkillCooldown = 1.5,
            DodgeRange = 550,
            HealthWarning = 0.4,
            HealthCritical = 0.18,
            HealthRetreat = 0.1,
            MaxTargetDistance = 1400
        },
        Piranha = {
            PreferredRange = 125,
            Height = 90,
            AttackCooldown = 0.3,
            SkillCooldown = 0.8,
            HealthWarning = 0.45,
            HealthCritical = 0.2,
            HealthRetreat = 0.12,
            MaxTargetDistance = 650
        },
        Shark = {
            PreferredRange = 135,
            Height = 95,
            AttackCooldown = 0.35,
            SkillCooldown = 0.9,
            HealthWarning = 0.45,
            HealthCritical = 0.2,
            HealthRetreat = 0.12,
            MaxTargetDistance = 700
        }
    },
    Events = {},
    Counters = {
        PhaseChanges = 0,
        SegmentSwitches = 0,
        ComponentSwitches = 0,
        Repositions = 0,
        SurfaceWaits = 0,
        DodgeWindows = 0,
        HealthRetreats = 0,
        TargetInvalidations = 0,
        AttackWindows = 0,
        SkillWindows = 0
    },
    LastReportAt = 0,
    LastTarget = nil,
    LastPhase = "Idle",
    LastReason = "Not initialized",
    LastUpdated = 0,
    LastHealthPercent = 1,
    LastFocus = nil,
    LastStand = nil,
    LastSegment = nil,
    LastComponent = nil,
    LastDodgeAt = 0,
    LastRepositionAt = 0
}

function SeaEventPhaseDirector:Now()
    return os.clock()
end

function SeaEventPhaseDirector:GetProfile(kind)
    local normalized = kind and seaOpNormalizeKind(kind) or nil
    return self.Profiles[kind] or (normalized and self.Profiles[normalized]) or self.Profiles.Shark
end

function SeaEventPhaseDirector:GetMemory(model)
    if not model then return {} end
    local memory = self.Memory[model]
    if not memory then
        memory = {
            Phase = "Detected",
            PhaseAt = self:Now(),
            LastHealth = nil,
            LastHealthAt = 0,
            LastPosition = nil,
            LastPositionAt = 0,
            LastFocus = nil,
            LastFocusAt = 0,
            LastSegment = nil,
            LastSegmentAt = 0,
            LastComponent = nil,
            LastComponentAt = 0,
            LastAttackAt = 0,
            LastSkillAt = 0,
            LastDodgeAt = 0,
            LastRepositionAt = 0,
            Side = 1,
            SideChangedAt = self:Now(),
            LostAt = nil,
            Submerged = false,
            HealthPercent = 1,
            HealthTrend = "Unknown",
            HealthDelta = 0,
            PhaseHistory = {},
            SegmentHistory = {},
            ComponentHistory = {},
            LastWarning = nil,
            LastWarningAt = 0,
            LastReason = "Initial detection"
        }
        self.Memory[model] = memory
    end
    return memory
end

function SeaEventPhaseDirector:Record(memory, category, detail)
    if not memory then return end
    local item = {
        Time = self:Now(),
        Category = tostring(category),
        Detail = tostring(detail)
    }
    table.insert(memory.PhaseHistory, item)
    while #memory.PhaseHistory > 40 do
        table.remove(memory.PhaseHistory, 1)
    end
    memory.LastReason = item.Detail
    self.LastReason = item.Detail
end

function SeaEventPhaseDirector:SetPhase(memory, phase, reason)
    if not memory then return false end
    if memory.Phase ~= phase then
        local previous = memory.Phase
        memory.Phase = phase
        memory.PhaseAt = self:Now()
        self.Counters.PhaseChanges += 1
        self:Record(memory, "Phase", previous .. " -> " .. phase .. " / " .. tostring(reason or ""))
    end
    return true
end

function SeaEventPhaseDirector:TrackHealth(model, memory)
    local health = seaEngineGetHealth(model)
    if not health then
        memory.HealthTrend = "Unknown"
        return nil, nil
    end
    local now = self:Now()
    local previous = memory.LastHealth
    local delta = previous and health - previous or 0
    memory.HealthDelta = delta
    memory.HealthTrend = delta < -0.01 and "Decreasing" or (delta > 0.01 and "Increasing" or "Stable")
    memory.LastHealth = health
    memory.LastHealthAt = now
    local maximum
    local humanoid = model and model:FindFirstChildOfClass("Humanoid")
    if humanoid then maximum = humanoid.MaxHealth end
    if not maximum or maximum <= 0 then
        local maxValue = model and (model:FindFirstChild("MaxHealth") or model:FindFirstChild("MaxHP"))
        if maxValue and (maxValue:IsA("NumberValue") or maxValue:IsA("IntValue")) then
            maximum = maxValue.Value
        end
    end
    local percent = maximum and maximum > 0 and math.clamp(health / maximum, 0, 1) or nil
    if percent then memory.HealthPercent = percent end
    self.LastHealthPercent = percent or 1
    return health, percent
end

function SeaEventPhaseDirector:IsSubmerged(target)
    if not target or target.Kind ~= "Sea Beast" then return false end
    local submerged = seaOpIsSubmerged(target)
    local memory = self:GetMemory(target.Model)
    if memory.Submerged ~= submerged then
        memory.Submerged = submerged
        self.Counters.SurfaceWaits += submerged and 1 or 0
        self:Record(memory, "Surface", submerged and "Sea Beast submerged" or "Sea Beast surfaced")
    end
    return submerged
end

function SeaEventPhaseDirector:GetSeaBeastFocus(target, playerPosition)
    if not target or not target.Model then return nil end
    local model = target.Model
    local memory = self:GetMemory(model)
    local root = seaEngineGetTargetRoot(model, "Sea Beast")
    if not root then return nil end
    local now = self:Now()
    if now - memory.SideChangedAt >= self.Profiles["Sea Beast"].SideSwitchInterval then
        memory.Side = -(memory.Side or 1)
        memory.SideChangedAt = now
    end
    local offset = Vector3.new(playerPosition.X - root.Position.X, 0, playerPosition.Z - root.Position.Z)
    if offset.Magnitude < 1 then offset = Vector3.new(1, 0, 0) else offset = offset.Unit end
    local profile = self.Profiles["Sea Beast"]
    local stand = root.Position + offset * profile.PreferredSide
    local phase = self:IsSubmerged(target) and "Submerged" or "Surface"
    local height = phase == "Submerged" and profile.SubmergedHeight or profile.Height
    stand = Vector3.new(stand.X, math.max(root.Position.Y + height, 40), stand.Z)
    local lateral = Vector3.new(-offset.Z, 0, offset.X) * profile.RearOffset * memory.Side
    stand += lateral
    memory.LastFocus = root
    memory.LastFocusAt = now
    self.LastFocus = root.Position
    self.LastStand = stand
    return stand, root.Position, phase
end

function SeaEventPhaseDirector:GetLeviathanFocus(target, playerPosition)
    if not target or not target.Model then return nil end
    local memory = self:GetMemory(target.Model)
    local segmentInfo = expeditionGetLeviathanPriorityPart(target.Model)
    local segment = segmentInfo and segmentInfo.Root or nil
    if not segment or not segment:IsDescendantOf(target.Model) then
        local parts = expeditionGetLeviathanParts(target.Model)
        local best
        local bestDistance = math.huge
        for _, item in ipairs(parts) do
            if item.HealthEnabled and item.Root and item.Root.Parent then
                local distance = (item.Root.Position - playerPosition).Magnitude
                if distance < bestDistance then
                    best = item
                    bestDistance = distance
                end
            end
        end
        segment = best and best.Root or nil
    end
    if not segment then
        local root = seaEngineGetTargetRoot(target.Model, "Leviathan")
        if root then
            local offset = Vector3.new(playerPosition.X - root.Position.X, 0, playerPosition.Z - root.Position.Z)
            if offset.Magnitude < 1 then offset = Vector3.new(1, 0, 0) else offset = offset.Unit end
            local stand = root.Position + offset * self.Profiles.Leviathan.PreferredRange
            stand = Vector3.new(stand.X, root.Position.Y + self.Profiles.Leviathan.Height, stand.Z)
            self.LastFocus = root.Position
            self.LastStand = stand
            return stand, root.Position, nil
        end
        return nil
    end
    if memory.LastSegment ~= segment then
        memory.LastSegment = segment
        memory.LastSegmentAt = self:Now()
        self.Counters.SegmentSwitches += 1
        table.insert(memory.SegmentHistory, {Time = self:Now(), Name = segment.Name})
        while #memory.SegmentHistory > 30 do table.remove(memory.SegmentHistory, 1) end
        self:Record(memory, "Segment", "Focus switched to " .. segment.Name)
    end
    local offset = Vector3.new(playerPosition.X - segment.Position.X, 0, playerPosition.Z - segment.Position.Z)
    if offset.Magnitude < 1 then offset = Vector3.new(1, 0, 0) else offset = offset.Unit end
    local profile = self.Profiles.Leviathan
    local stand = segment.Position + offset * profile.PreferredRange
    stand = Vector3.new(stand.X, math.max(segment.Position.Y + profile.Height, 40), stand.Z)
    self.LastSegment = segment
    self.LastFocus = segment.Position
    self.LastStand = stand
    return stand, segment.Position, segment
end

function SeaEventPhaseDirector:GetShipFocus(target, playerPosition)
    if not target or not target.Model then return nil end
    local memory = self:GetMemory(target.Model)
    local components = seaOpFindShipComponents(target.Model)
    local selected
    local selectedDistance = math.huge
    for _, component in ipairs(components) do
        if component.Part and component.Part.Parent then
            local distance = (component.Part.Position - playerPosition).Magnitude
            local weight = component.Kind == "Engine" and 0 or (component.Kind == "Hull" and 30 or 60)
            local score = distance + weight
            if score < selectedDistance then
                selectedDistance = score
                selected = component
            end
        end
    end
    local focus = selected and selected.Part or seaEngineGetTargetRoot(target.Model, target.Kind)
    if not focus then return nil end
    if memory.LastComponent ~= focus then
        memory.LastComponent = focus
        memory.LastComponentAt = self:Now()
        self.Counters.ComponentSwitches += 1
        table.insert(memory.ComponentHistory, {Time = self:Now(), Name = focus.Name})
        while #memory.ComponentHistory > 30 do table.remove(memory.ComponentHistory, 1) end
        self:Record(memory, "Ship Component", focus.Name)
    end
    local offset = Vector3.new(playerPosition.X - focus.Position.X, 0, playerPosition.Z - focus.Position.Z)
    if offset.Magnitude < 1 then offset = Vector3.new(1, 0, 0) else offset = offset.Unit end
    local profile = self.Profiles.Ship
    local stand = focus.Position + offset * profile.PreferredRange
    stand = Vector3.new(stand.X, math.max(focus.Position.Y + profile.Height, 40), stand.Z)
    self.LastComponent = focus
    self.LastFocus = focus.Position
    self.LastStand = stand
    return stand, focus.Position, focus
end

function SeaEventPhaseDirector:GetFocus(target, playerPosition)
    if not target or not target.Model or typeof(playerPosition) ~= "Vector3" then return nil end
    if target.Kind == "Sea Beast" then
        return self:GetSeaBeastFocus(target, playerPosition)
    elseif target.Kind == "Leviathan" then
        return self:GetLeviathanFocus(target, playerPosition)
    elseif target.Kind == "Ship" or target.Kind == "Ghost Ship" then
        return self:GetShipFocus(target, playerPosition)
    end
    local root = seaEngineGetTargetRoot(target.Model, target.Kind)
    if not root then return nil end
    local profile = self:GetProfile(target.Kind)
    local offset = Vector3.new(playerPosition.X - root.Position.X, 0, playerPosition.Z - root.Position.Z)
    if offset.Magnitude < 1 then offset = Vector3.new(1, 0, 0) else offset = offset.Unit end
    local stand = root.Position + offset * (profile.PreferredRange or 150)
    stand = Vector3.new(stand.X, math.max(root.Position.Y + (profile.Height or 100), 40), stand.Z)
    self.LastFocus = root.Position
    self.LastStand = stand
    return stand, root.Position, root
end

function SeaEventPhaseDirector:Update(target)
    if not target or not target.Model or not target.Model.Parent then
        self.LastTarget = nil
        self.LastPhase = "Idle"
        self.LastReason = "No active target"
        return nil
    end
    local memory = self:GetMemory(target.Model)
    local health, percent = self:TrackHealth(target.Model, memory)
    local phase = "Engaging"
    if target.Kind == "Sea Beast" then
        phase = self:IsSubmerged(target) and "Waiting Surface" or "Surface Attack"
    elseif target.Kind == "Leviathan" then
        local active = expeditionGetLeviathanPriorityPart(target.Model)
        phase = active and "Active Segment" or "Searching Segment"
    elseif target.Kind == "Ship" or target.Kind == "Ghost Ship" then
        phase = "Component Attack"
    elseif target.Kind == "Terrorshark" then
        phase = Core:GetSeaEventDodgeState() and "Warning Window" or "Engaging"
    end
    if percent and percent <= (self:GetProfile(target.Kind).HealthRetreat or 0.08) then
        phase = "Critical Target"
    elseif percent and percent <= (self:GetProfile(target.Kind).HealthCritical or 0.18) then
        phase = "Finishing"
    elseif percent and percent <= (self:GetProfile(target.Kind).HealthWarning or 0.4) then
        phase = "Weakening"
    end
    self:SetPhase(memory, phase, "Health " .. tostring(percent and math.floor(percent * 100) or "N/A") .. "%")
    self.LastTarget = target.Model
    self.LastPhase = phase
    self.LastUpdated = self:Now()
    self.LastHealthPercent = percent or 1
    return {
        Phase = phase,
        Health = health,
        HealthPercent = percent,
        Trend = memory.HealthTrend,
        Delta = memory.HealthDelta,
        Memory = memory
    }
end

function SeaEventPhaseDirector:CanAttack(target)
    if not target or not target.Model or not target.Model.Parent then return false, "Target unavailable" end
    local memory = self:GetMemory(target.Model)
    if target.Kind == "Sea Beast" and self:IsSubmerged(target) then
        self:SetPhase(memory, "Waiting Surface", "Submerged")
        return false, "Sea Beast submerged"
    end
    if Core:GetSeaEventDodgeState() then
        self.Counters.DodgeWindows += 1
        memory.LastDodgeAt = self:Now()
        self:SetPhase(memory, "Dodging", "Detected attack animation")
        return false, "Dodge window active"
    end
    local health, percent = self:TrackHealth(target.Model, memory)
    local profile = self:GetProfile(target.Kind)
    if percent and percent <= (profile.HealthRetreat or 0.08) then
        self.Counters.HealthRetreats += 1
        self:SetPhase(memory, "Critical Target", "Target health critically low")
        return false, "Target health critical"
    end
    return true, "Attack window"
end

function SeaEventPhaseDirector:CanUseSkill(target)
    if not target or not target.Model then return false end
    local memory = self:GetMemory(target.Model)
    local profile = self:GetProfile(target.Kind)
    if self:Now() - (memory.LastSkillAt or 0) < (profile.SkillCooldown or 1.2) then
        return false
    end
    memory.LastSkillAt = self:Now()
    self.Counters.SkillWindows += 1
    return true
end

function SeaEventPhaseDirector:CanUseM1(target)
    if not target or not target.Model then return false end
    local memory = self:GetMemory(target.Model)
    local profile = self:GetProfile(target.Kind)
    if self:Now() - (memory.LastAttackAt or 0) < (profile.AttackCooldown or 0.4) then
        return false
    end
    memory.LastAttackAt = self:Now()
    self.Counters.AttackWindows += 1
    return true
end

function SeaEventPhaseDirector:ShouldReposition(target, playerPosition)
    if not target or not target.Model then return false end
    local memory = self:GetMemory(target.Model)
    local focus = seaEngineGetTargetRoot(target.Model, target.Kind)
    if not focus then return false end
    local profile = self:GetProfile(target.Kind)
    local desired = profile.PreferredRange or 180
    local distance = (focus.Position - playerPosition).Magnitude
    if distance > desired + (profile.RepositionThreshold or 80) then
        memory.LastRepositionAt = self:Now()
        self.Counters.Repositions += 1
        return true
    end
    return false
end

function SeaEventPhaseDirector:GetReport(target)
    target = target or (self.LastTarget and {Model = self.LastTarget, Kind = seaEngineGetKindFromModel(self.LastTarget)})
    if not target or not target.Model then
        return "No active phase target"
    end
    local memory = self:GetMemory(target.Model)
    local health, percent = self:TrackHealth(target.Model, memory)
    local lines = {
        "Director version: " .. self.Version,
        "Target: " .. target.Model.Name,
        "Kind: " .. tostring(target.Kind),
        "Phase: " .. tostring(memory.Phase),
        "Health: " .. tostring(health),
        "Health percent: " .. tostring(percent and math.floor(percent * 100) or "N/A"),
        "Health trend: " .. tostring(memory.HealthTrend),
        "Health delta: " .. tostring(memory.HealthDelta),
        "Submerged: " .. tostring(memory.Submerged),
        "Side: " .. tostring(memory.Side),
        "Last focus: " .. tostring(memory.LastFocus),
        "Last segment: " .. tostring(memory.LastSegment and memory.LastSegment.Name),
        "Last component: " .. tostring(memory.LastComponent and memory.LastComponent.Name),
        "Last reason: " .. tostring(memory.LastReason),
        "Phase changes: " .. tostring(self.Counters.PhaseChanges),
        "Segment switches: " .. tostring(self.Counters.SegmentSwitches),
        "Component switches: " .. tostring(self.Counters.ComponentSwitches),
        "Repositions: " .. tostring(self.Counters.Repositions),
        "Surface waits: " .. tostring(self.Counters.SurfaceWaits),
        "Dodge windows: " .. tostring(self.Counters.DodgeWindows),
        "Health retreats: " .. tostring(self.Counters.HealthRetreats),
        "Attack windows: " .. tostring(self.Counters.AttackWindows),
        "Skill windows: " .. tostring(self.Counters.SkillWindows)
    }
    return table.concat(lines, "\n")
end

function SeaEventPhaseDirector:GetHistory(target, limit)
    if not target or not target.Model then return "No target history" end
    local memory = self:GetMemory(target.Model)
    local lines = {}
    local start = math.max(1, #memory.PhaseHistory - (tonumber(limit) or 20) + 1)
    for index = start, #memory.PhaseHistory do
        local item = memory.PhaseHistory[index]
        table.insert(lines, string.format("%.1f | %s | %s", item.Time, item.Category, item.Detail))
    end
    return #lines > 0 and table.concat(lines, "\n") or "No phase history"
end

function SeaEventPhaseDirector:Reset(target)
    if target and target.Model then
        self.Memory[target.Model] = nil
    else
        self.Memory = setmetatable({}, {__mode = "k"})
    end
    self.LastTarget = nil
    self.LastPhase = "Idle"
    self.LastReason = "Reset"
    return true
end

function SeaEventPhaseDirector:SetEnabled(value)
    self.Enabled = value == true
    if not self.Enabled then
        self.LastPhase = "Disabled"
        self.LastReason = "Phase director disabled"
    end
    return self.Enabled
end


local function seaEngineCombatStep(target)
    if not Config.SeaEventEngineAutoCombat or not target then return false end
    if not seaEngineUpdateTarget(target) then return false end
    target = SeaEventRuntime.CurrentTarget
    if not seaEngineCanAttack(target) then
        SeaEventRuntime.Session.CombatPauses += 1
        if target.Kind == "Sea Beast" and seaOpIsSubmerged(target) then
            seaEngineSetState("Attacking Sea Beast", "Waiting for surface")
        end
        return false
    end
    if seaEngineHandleDodge(target) then
        seaEngineSetState("Dodging", target.Kind .. " attack window")
        return false
    end
    local kind = seaOpNormalizeKind(target.Kind)
    if kind == "Sea Beast" then
        seaEngineSetState("Attacking Sea Beast", target.Model.Name)
    elseif kind == "Leviathan" then
        seaEngineSetState("Attacking Leviathan", target.Model.Name)
    elseif kind == "Ship" or kind == "Ghost Ship" then
        seaEngineSetState("Attacking Ship", target.Model.Name)
    else
        seaEngineSetState("Attacking Target", target.Model.Name)
    end
    local tool, category = seaEngineGetWeaponForTarget(target)
    if not tool then
        seaOpNotify("EngineNoWeapon", "Sea Combat", "No weapon found for the selected combat profile.", 15)
        return false
    end
    if not seaEngineEquipWeapon(tool) then return false end
    local profile = seaEngineGetProfile(target)
    local playerPosition = seaEnginePlayerPosition()
    local focus = seaEngineGetTargetRoot(target.Model, target.Kind)
    if not playerPosition or not focus then return false end
    local phase
    local stand, phaseFocus
    if SeaEventPhaseDirector.Enabled then
        phase = SeaEventPhaseDirector:Update(target)
        stand, phaseFocus = SeaEventPhaseDirector:GetFocus(target, playerPosition)
    end
    if phase and phase.Phase == "Waiting Surface" then
        SeaEventRuntime.CurrentSubstate = "Sea Beast submerged; waiting for surface"
        return false
    end
    if phase and phase.Phase == "Critical Target" then
        SeaEventRuntime.CurrentSubstate = "Target health critical; holding safe range"
        return false
    end
    local range = profile.PreferredRange or Config.Range
    if Config.SeaEventEngineAvoidLowHealth and seaEngineIsPlayerLow() then
        range = math.max(range, (profile.StopDistance or Config.SeaEventEngineStopDistance) + 80)
    end
    local actualFocus = phaseFocus and typeof(phaseFocus) == "Vector3" and phaseFocus or focus.Position
    local targetDistance = seaEngineDistance(playerPosition, actualFocus)
    if targetDistance > range then
        if stand then
            seaEngineMoveToCombatPosition(target, nil, stand)
            SeaEventRuntime.CurrentCombatPoint = stand
        else
            seaEngineMoveToCombatPosition(target)
        end
        return false
    end
    if SeaEventPhaseDirector.Enabled and not SeaEventPhaseDirector:CanAttack(target) then return false end
    local skill = false
    local m1 = false
    if not SeaEventPhaseDirector.Enabled or SeaEventPhaseDirector:CanUseSkill(target) then
        skill = seaEngineTryUseSkill(target, tool, category)
    end
    if not SeaEventPhaseDirector.Enabled or SeaEventPhaseDirector:CanUseM1(target) then
        m1 = seaEngineTryM1(target, tool)
    end
    if skill or m1 then
        SeaEventRuntime.LastCombatTick = seaEngineNow()
        return true
    end
    return false
end

local function seaEngineHandleBoatHealth(status)
    if not status or not status.Exists then return false end
    if status.HealthPercent and status.HealthPercent <= Config.SeaEventEngineBoatHealthLimit then
        if Config.SeaEventEngineStopAtLowBoatHealth then
            seaEngineStopBoat(status.Model)
        end
        if Config.SeaEventEngineBoatAlerts then
            seaOpNotify("EngineBoatCritical", "Boat integrity critical",
                "Boat health is at " .. tostring(math.floor(status.HealthPercent * 100)) .. "%.", 10)
        end
        return true
    end
    return false
end

local function seaEngineHandleBoatStuck(status)
    if not Config.SeaEventEngineAutoRecoverBoat then return false end
    if not seaOpDetectStuckBoat(status) then return false end
    SeaEventRuntime.LastBoatStuck = seaEngineNow()
    SeaEventRuntime.Session.BoatRecoveries += 1
    seaEngineSetState("Recovering Boat", status.Name)
    Core:SetBoatControls(status.Model, -0.45, (SeaOperations.StuckCount % 2 == 0) and 0.75 or -0.75)
    local finish = seaEngineNow() + Config.SeaEventEngineBoatRecoverySeconds
    while seaEngineNow() < finish do
        if not State.Running or not Config.SeaEventEngineEnabled then break end
        task.wait(0.1)
    end
    seaEngineStopBoat(status.Model)
    seaOpRecord("Engine Boat Recovery", status.Name, "Reverse and steering recovery pulse")
    return true
end

local function seaEngineShouldReplaceBoat(status)
    if not Config.SeaEventEngineAutoRespawnBoat then return false end
    if not status or not status.Exists then return true end
    if status.Health and status.Health <= 0 then return true end
    if status.HealthPercent and status.HealthPercent <= 0.02 then return true end
    return false
end

local function seaEngineWaitForBoatRemoval(previousBoat, job)
    local started = seaEngineNow()
    while seaEngineNow() - started < 10 do
        if job and not Core:IsActive(job) then return false end
        local current = Core:FindPlayerBoat()
        if not current or current ~= previousBoat then return true end
        task.wait(0.25)
    end
    return false
end

local function seaEngineUpdateBoat(job)
    local status = seaEngineGetBoatStatus()
    local prehistoricMode = Expedition.Prehistoric.Active
        and (Config.PrehistoricAutoCloseVents or Config.PrehistoricAutoGolemCombat)
    if not status.Exists then
        if prehistoricMode then return true end
        seaEngineSetState("Waiting for Boat", "No player boat found")
        if Config.SeaEventEngineAutoBuyBoat and seaEngineNow() - SeaEventRuntime.LastBoatPurchase >= Config.SeaEventEnginePurchaseInterval then
            seaEngineSetState("Buying Boat", Config.SeaEventEngineBoatName)
            seaEngineTryBuyBoat(false)
        end
        return false
    end
    if prehistoricMode then
        local _, humanoid = seaEnginePlayer()
        if humanoid and humanoid.SeatPart then
            pcall(function() humanoid.Sit = false end)
            task.wait(0.12)
        end
        return true
    end
    if seaEngineHandleBoatHealth(status) then
        if seaEngineShouldReplaceBoat(status) then
            seaEngineStopBoat(status.Model)
            seaEngineWaitForBoatRemoval(status.Model, job)
            if Config.SeaEventEngineAutoBuyBoat then seaEngineTryBuyBoat(true) end
            return false
        end
    end
    if seaEngineHandleBoatStuck(status) then return false end
    local _, humanoid = seaEnginePlayer()
    local activeTarget = SeaEventRuntime.CurrentTarget
    if activeTarget and activeTarget.Model and activeTarget.Model.Parent and Config.SeaEventEngineAutoCombat then
        return true
    end
    for _, expeditionJob in ipairs({
        "ExpeditionCollectEmber",
        "ExpeditionKitsuneShrine",
        "ExpeditionDragonEgg",
        "ExpeditionDinosaurBone",
        "ExpeditionPrehistoricRelic"
    }) do
        if Core.Jobs[expeditionJob] then return true end
    end
    if Config.SeaEventEngineAutoBoard and humanoid and status.Seat and humanoid.SeatPart ~= status.Seat then
        seaEngineSetState("Boarding Boat", status.Name)
        seaEngineBoardBoat(status.Model, job)
        return false
    end
    return true
end

local function seaEngineDriveToward(destination, boatStatus, job)
    if typeof(destination) ~= "Vector3" or not boatStatus or not boatStatus.Model then return false end
    local boat = boatStatus.Model
    local seat = boatStatus.Seat or Core:GetBoatSeat(boat)
    if not seat then return false end
    if job and not Core:IsActive(job) then
        seaEngineStopBoat(boat)
        return false
    end
    SeaEventRuntime.CurrentDestination = destination
    local profile = SeaNavigation:GetRouteProfile("SeaEvent") or {}
    profile.StopDistance = 100
    profile.Speed = Config.SeaEventEngineNavigationSpeed or SeaNavigation.Settings.Speed
    profile.CruiseHeight = Config.SeaEventEngineCruiseHeight or SeaNavigation.Settings.CruiseHeight
    profile.Smooth = Config.SeaEventEngineSmoothNavigation ~= false
    profile.Flat = Config.SeaEventEngineFlatNavigation ~= false
    profile.ObstacleKind = SeaEventRuntime.CurrentTarget and SeaEventRuntime.CurrentTarget.Kind or "Default"
    profile.ShouldStop = function()
        return (job and not Core:IsActive(job)) or not State.Running
    end
    local memory = SeaNavigation:GetBoatMemory(boat)
    local arrived, status = SeaNavigation:Step(
        boat,
        destination,
        Config.SeaEventEngineNavigationArrival or 100,
        memory,
        profile,
        0.12
    )
    SeaEventRuntime.NavigationStatus = status
    if arrived then
        seaEngineStopBoat(boat)
        return true
    end
    return false
end

local function seaEngineNavigateZone(boatStatus, target, job)
    if not boatStatus or not boatStatus.Exists or not boatStatus.Seat then return false end
    local destination = seaEngineGetSailingDestination(boatStatus, target)
    if not destination then
        seaEngineSetState("Navigation Error", "Zone position unavailable")
        return false
    end
    local danger = seaEngineGetDangerLevel()
    if Config.SeaEventEngineZone == "Level 6" and danger < 6 then
        SeaEventRuntime.CurrentSubstate = "Traveling toward danger level 6"
    end
    if target and target.Position then
        seaEngineSetState("Sailing to Zone", "Approaching " .. target.Model.Name)
    else
        seaEngineSetState("Sailing to Zone", Config.SeaEventEngineZone)
    end
    return seaEngineDriveToward(destination, boatStatus, job)
end

local function seaEngineCircleZone(boatStatus, job)
    if not boatStatus or not boatStatus.Seat then return false end
    local center = SeaEventRuntime.CurrentCircleCenter or seaEngineGetZonePoint()
    if not center then return false end
    SeaEventRuntime.CurrentCircleCenter = center
    local point = seaEngineGetCirclePoint(center, Config.SeaEventEngineCircleRadius)
    if not point then return false end
    SeaEventRuntime.CurrentDestination = point
    return seaEngineDriveToward(point, boatStatus, job)
end

local function seaEngineReleaseSeatForCombat()
    local _, humanoid = seaEnginePlayer()
    if not humanoid or not humanoid.SeatPart then return true end
    local seat = humanoid.SeatPart
    pcall(function() humanoid.Sit = false end)
    task.wait(0.12)
    if humanoid.SeatPart == seat then
        pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.GettingUp) end)
        task.wait(0.12)
    end
    return humanoid.SeatPart == nil
end

local function seaEngineCircleTarget(boatStatus, job, target)
    if not Config.SeaEventEngineKeepBoatMoving or not boatStatus or not boatStatus.Seat or not target then return false end
    if not seaEngineReleaseSeatForCombat() then return false end
    SeaEventRuntime.CurrentCircleCenter = target.Position
    local point = seaEngineGetCirclePoint(target.Position, Config.SeaEventEngineCombatOrbitRadius)
    if not point then return false end
    SeaEventRuntime.CurrentDestination = point
    local moved = seaEngineDriveToward(point, boatStatus, job)
    if moved then SeaEventRuntime.LastCombatBoatOrbit = seaEngineNow() end
    return moved
end

local function seaEngineGetShipFleeDestination(boatStatus, target)
    if not boatStatus or not target or not target.Position then return nil end
    local origin = boatStatus.Position
        or (boatStatus.Seat and boatStatus.Seat.Position)
        or seaEnginePlayerPosition()
    if typeof(origin) ~= "Vector3" then return nil end
    local away = Vector3.new(origin.X - target.Position.X, 0, origin.Z - target.Position.Z)
    if away.Magnitude < 1 then
        local look = boatStatus.Seat and boatStatus.Seat.CFrame.LookVector or Vector3.new(0, 0, -1)
        away = Vector3.new(-look.X, 0, -look.Z)
    end
    if away.Magnitude < 0.1 then away = Vector3.new(1, 0, 0) end
    local distance = math.max(500, tonumber(Config.SeaEventEngineFleeDistance) or 1500)
    return Vector3.new(origin.X, origin.Y, origin.Z) + away.Unit * distance
end

local function seaEngineRunPrehistoricVent(target, job)
    if not target or not target.Model or not target.Model.Parent then return false end
    local vent = target.Model
    if not expeditionPrehistoricVentIsActive(vent) then return false end
    local memory = Expedition.Prehistoric.VentMemory
    if not memory then memory = setmetatable({}, {__mode = "k"}); Expedition.Prehistoric.VentMemory = memory end
    local state = memory[vent] or {KeyCursor = 0, Attempts = 0, Closed = false}
    memory[vent] = state
    local now = seaEngineNow()
    if now - (state.LastAttempt or 0) < Config.PrehistoricVentCastInterval then return false end
    local position = seaEngineGetTargetPosition(target)
    local _, humanoid, root = seaEnginePlayer()
    if not position or not humanoid or not root then return false end
    if humanoid.SeatPart then
        local seat = humanoid.SeatPart
        pcall(function() humanoid.Sit = false end)
        task.wait(0.12)
        if humanoid.SeatPart == seat then
            pcall(function() humanoid:ChangeState(Enum.HumanoidStateType.GettingUp) end)
            task.wait(0.12)
        end
        if humanoid.SeatPart then return false end
    end
    local offset = Vector3.new(root.Position.X - position.X, 0, root.Position.Z - position.Z)
    if offset.Magnitude < 0.1 then offset = Vector3.new(1, 0, 0) else offset = offset.Unit end
    local stand = position + offset * Config.PrehistoricVentDistance + Vector3.new(0, 4, 0)
    if seaEngineDistance(root.Position, stand) > 5 then
        Core:MoveTo(stand, job, "Approach Prehistoric vent", 4)
        return true
    end
    local tool, category = seaEngineGetWeaponForTarget(target)
    if not tool or not seaEngineEquipWeapon(tool) then
        SeaEventRuntime.CurrentSubstate = "Vent active; waiting for selected weapon"
        return false
    end
    local configured = Config.SeaEventEngineSkillKeys[category] or {}
    local enabled = Config.SeaEventEngineSkillKeyEnabled[category] or {}
    local keys = {}
    for _, key in ipairs(configured) do
        if Config.PrehistoricVentKeys[key] ~= false and enabled[key] ~= false then
            table.insert(keys, key)
        end
    end
    local key
    if #keys > 0 then
        state.KeyCursor = (state.KeyCursor or 0) % #keys + 1
        key = keys[state.KeyCursor]
    end
    state.LastAttempt = now
    state.Attempts = (state.Attempts or 0) + 1
    local camera = Workspace.CurrentCamera
    local originalCamera
    if camera then
        originalCamera = camera.CFrame
        pcall(function() camera.CFrame = CFrame.lookAt(camera.CFrame.Position, position) end)
        RunService.Heartbeat:Wait()
    end
    local fired = false
    local action = "None"
    local gunM1 = Config.PrehistoricVentM1Fallback
        and (tool.Name == "Skull Guitar" or tool.Name == "Bazooka" or tool.Name == "Cannon")
    if gunM1 then
        if tool.Name == "Skull Guitar" then
            local remote = tool:FindFirstChild("RemoteEvent")
            local character = player.Character
            local energyValue = character and character:FindFirstChild("Energy")
            local beforeEnergy = energyValue and tonumber(energyValue.Value)
            if remote and remote:IsA("RemoteEvent") then
                local remoteOk = pcall(function() remote:FireServer("TAP", position) end)
                task.wait(0.15)
                local afterEnergy = energyValue and tonumber(energyValue.Value)
                if remoteOk and beforeEnergy and afterEnergy and afterEnergy < beforeEnergy - 1 then
                    fired = true
                    action = "Skull Guitar TAP"
                end
            end
        end
        if not fired then
            fired = pcall(function() tool:Activate() end)
            if fired then action = tool.Name .. " M1" end
        end
    end
    if not fired and key and Config.SeaEventEngineSkillTargets["Volcano Vent"] ~= false
        and seaEngineSkillReady(tool.Name, key) then
        fired = Core:ActivateSeaEventSkill(key)
        if fired then
            action = category .. " " .. key
            seaEngineRecordSkillCast(tool.Name, key)
        end
    end
    task.wait(0.65)
    if camera and originalCamera and Workspace.CurrentCamera == camera then
        pcall(function() camera.CFrame = originalCamera end)
    end
    local stillActive = expeditionPrehistoricVentIsActive(vent)
    state.LastKey = action
    state.LastResult = stillActive and (fired and "Cast sent; vent still active" or "No cast sent")
        or "Vent closed"
    if not stillActive then
        state.Closed = true
        Expedition.Counters.VentsClosed = (Expedition.Counters.VentsClosed or 0) + 1
        expeditionRecord("Prehistoric Vent", vent.Name, "Closed by " .. tostring(state.LastKey))
        expeditionNotify("VentClosed_" .. vent.Name, "Prehistoric Volcano", "Vent closed: " .. vent.Name, 8)
        Expedition.LastPrehistoricScan = 0
        expeditionScanPrehistoricEvent()
        return true
    end
    expeditionRecord("Prehistoric Vent Attempt", vent.Name,
        tostring(state.LastKey) .. " / " .. tostring(state.LastResult))
    return fired
end

local function seaEngineCheckTerrorThreats()
    local target = seaEngineFindTarget("Terrorshark", 500)
    if target then
        local key = "Terror_" .. target.Model.Name
        local last = SeaEventRuntime.WarningTimes[key] or 0
        if seaEngineNow() - last > 12 and Config.SeaEventEngineTerrorAlerts then
            SeaEventRuntime.WarningTimes[key] = seaEngineNow()
            seaOpNotify(key, "Terrorshark warning",
                target.Model.Name .. " is " .. tostring(math.floor(target.Distance)) .. " studs away.", 12)
        end
    end
    return target
end

local function seaEngineCheckSeaBeast()
    local target = seaEngineFindTarget("Sea Beast", Config.SeaEventEngineSeaBeastRange)
    if target and Config.SeaEventEngineSeaBeastAlerts then
        local key = "SeaBeast_" .. target.Model.Name
        local last = SeaEventRuntime.WarningTimes[key] or 0
        if seaEngineNow() - last > 15 then
            SeaEventRuntime.WarningTimes[key] = seaEngineNow()
            seaOpNotify(key, "Sea Beast detected",
                target.Model.Name .. " / " .. tostring(math.floor(target.Distance)) .. " studs.", 15)
        end
    end
    return target
end

local function seaEngineCheckLeviathan()
    local model = expeditionGetLeviathanModels()[1]
    if model and Config.SeaEventEngineLeviathanAlerts then
        local key = "Leviathan_" .. model:GetDebugId()
        local last = SeaEventRuntime.WarningTimes[key] or 0
        if seaEngineNow() - last > 20 then
            SeaEventRuntime.WarningTimes[key] = seaEngineNow()
            seaOpNotify(key, "Leviathan detected", "Leviathan model found in the world.", 20)
        end
    end
    return model
end

local function seaEngineUpdateSpecialMonitors()
    local now = seaEngineNow()
    if now - SeaEventRuntime.LastTerrorTick >= 1 then
        SeaEventRuntime.LastTerrorTick = now
        seaEngineCheckTerrorThreats()
    end
    if now - SeaEventRuntime.LastSeaBeastTick >= 1 then
        SeaEventRuntime.LastSeaBeastTick = now
        seaEngineCheckSeaBeast()
    end
    if now - SeaEventRuntime.LastLeviathanTick >= 2 then
        SeaEventRuntime.LastLeviathanTick = now
        seaEngineCheckLeviathan()
    end
    if now - SeaEventRuntime.LastShipTick >= 2 then
        SeaEventRuntime.LastShipTick = now
        local ship = seaEngineFindTarget("Ship", Config.SeaEventEngineScanRadius)
            or seaEngineFindTarget("Ghost Ship", Config.SeaEventEngineScanRadius)
        if ship and Config.SeaEventEngineShipAlerts then
            seaOpNotify("EngineShip_" .. ship.Model.Name, "Ship detected",
                ship.Model.Name .. " / " .. tostring(math.floor(ship.Distance)) .. " studs.", 15)
        end
    end
end

local function seaEngineRunAutomation(job)
    if not Config.SeaEventEngineEnabled or not Config.SeaEventEngineAutoPilot then
        seaEngineSetState("Disabled", "Autopilot disabled")
        return
    end
    if not seaEngineIsThirdSea() then
        seaEngineSetState("Third Sea Required", "Sea Events automation is restricted to Sea 3")
        seaOpNotify("EngineThirdSea", "Sea Events", "This automation requires the Third Sea.", 30)
        return
    end
    seaEngineSetState("Checking Sea", "Validating boat and event scan")
    local boatReady = seaEngineUpdateBoat(job)
    if not boatReady then return end
    local boatStatus = seaEngineGetBoatStatus()
    local searchingPrehistoric = Config.ExpeditionAutoSearchPrehistoric and not expeditionIsPrehistoricIslandLoaded()
    local searchingKitsune = Config.ExpeditionAutoSearchKitsune and not expeditionIsKitsuneIslandLoaded()
    if searchingPrehistoric or searchingKitsune then
        Config.SeaEventEngineZone = "Level 6"
        local destinationName = searchingPrehistoric and "Prehistoric Island" or "Kitsune Island"
        seaEngineSetState("Sailing to Zone", "Searching for " .. destinationName .. " in Sea Danger 6")
        seaEngineNavigateZone(boatStatus, nil, job)
        return
    end
    seaEngineUpdatePrehistoricGolemContainment()
    local target = seaEngineChooseTarget()
    if target then
        seaEngineSetCurrentTarget(target, "Sea Event Engine target selection")
        seaEngineSetState("Selecting Target", target.Kind .. " / " .. target.Model.Name)
        if (target.Kind == "Ship" or target.Kind == "Ghost Ship") and Config.SeaEventEngineFleeShipRaids then
            local _, humanoid = seaEnginePlayer()
            if humanoid and boatStatus.Seat and humanoid.SeatPart ~= boatStatus.Seat then
                seaEngineBoardBoat(boatStatus.Model, job)
                return
            end
            local destination = seaEngineGetShipFleeDestination(boatStatus, target)
            if destination then
                if not SeaEventRuntime.FledShipModels[target.Model] then
                    SeaEventRuntime.FledShipModels[target.Model] = true
                    SeaEventRuntime.Session.ShipFlees += 1
                    seaOpRecord("Ship Raid Evasion", target.Model.Name,
                        "Sailing away from ship raid; " .. tostring(math.floor(target.Distance)) .. " studs")
                end
                seaEngineSetState("Sailing to Zone", "Fleeing ship raid: " .. target.Model.Name)
                seaEngineDriveToward(destination, boatStatus, job)
                return
            end
        end
        if target.Kind == "Volcano Vent" then
            seaEngineSetState("Attacking Target", "Closing Prehistoric vent: " .. target.Model.Name)
            seaEngineRunPrehistoricVent(target, job)
            return
        end
        if target.Distance > Config.SeaEventEngineTargetRadius then
            seaEngineSetState("Sailing to Zone", "Target outside combat radius")
            seaEngineNavigateZone(boatStatus, target, job)
            return
        end
        if target.Kind == "Sea Beast" and Config.SeaEventEnginePauseWhenSubmerged and seaOpIsSubmerged(target) then
            seaEngineSetState("Attacking Sea Beast", "Waiting for Sea Beast to resurface")
            if Config.SeaEventEngineKeepBoatMoving then
                seaEngineCircleTarget(boatStatus, job, target)
            else
                seaEngineStopBoat(boatStatus.Model)
            end
            return
        end
        seaEngineSetState("Engaging Target", target.Model.Name)
        if Config.SeaEventEngineKeepBoatMoving then
            seaEngineCircleTarget(boatStatus, job, target)
        elseif boatStatus.Seat then
            seaEngineStopBoat(boatStatus.Model)
            seaEngineReleaseSeatForCombat()
        end
        seaEngineCombatStep(target)
        return
    end
    seaEngineClearCurrentTarget("No sea events in scan range")
    if Expedition.Prehistoric.Active and (Config.PrehistoricAutoCloseVents or Config.PrehistoricAutoGolemCombat) then
        seaEngineStopBoat(boatStatus.Model)
        seaEngineSetState("Waiting for Event", "Prehistoric event active; waiting for the next objective")
        return
    end
    if Config.SeaEventEngineCircleWhenIdle then
        seaEngineSetState("Waiting for Event", "Patrolling " .. Config.SeaEventEngineZone)
        seaEngineCircleZone(boatStatus, job)
    else
        seaEngineSetState("Waiting for Event", "Holding current position")
        seaEngineStopBoat(boatStatus.Model)
    end
end

local function seaEngineStartAutomation()
    if not Config.SeaEventEngineEnabled then return false end
    if SeaEventRuntime.AutomationJob and Core:IsActive(SeaEventRuntime.AutomationJob) then
        return true
    end
    SeaEventRuntime.AutomationJob = Core:StartJob("SeaEventEngineFull", function(job)
        while Core:IsActive(job) and State.Running and Config.SeaEventEngineEnabled and Config.SeaEventEngineAutoPilot do
            local ok, err = pcall(seaEngineRunAutomation, job)
            if not ok then
                seaOpError("Sea Event Engine automation", err)
                seaEngineSetState("Navigation Error", tostring(err))
            end
            pcall(function() CIAEventEngine:SyncSeaEngine() end)
            if not Core:Wait(job, Config.SeaEventEngineCombatInterval) then break end
        end
        seaEngineSetState("Idle", "Automation job ended")
        seaEngineStopBoat(SeaEventRuntime.CurrentBoat)
        SeaEventRuntime.AutomationJob = nil
    end)
    return SeaEventRuntime.AutomationJob ~= nil
end

local function seaEngineStopAutomation()
    Config.SeaEventEngineAutoPilot = false
    seaEngineRestorePrehistoricGolems()
    if SeaEventRuntime.AutomationJob then
        Core:StopJob("SeaEventEngineFull")
        SeaEventRuntime.AutomationJob = nil
    end
    seaEngineStopBoat(SeaEventRuntime.CurrentBoat)
    seaEngineSetState("Idle", "Stopped by user")
    return true
end

local function seaEngineToggleAutomation(value)
    Config.SeaEventEngineAutoPilot = value == true
    if Config.SeaEventEngineAutoPilot then
        if not seaEngineStartAutomation() then
            Config.SeaEventEngineAutoPilot = false
            seaOpNotify("EngineStartFailed", "Sea Events", "Could not start the automation job.", 10)
        end
    else
        seaEngineStopAutomation()
    end
end

local function seaEngineSetSelectedKinds(values)
    local selected = {}
    if type(values) == "table" then
        for _, kind in ipairs(values) do selected[kind] = true end
    end
    Config.SeaEventEngineSelectedKinds = selected
    SeaEventRuntime.CurrentTarget = nil
    seaOpClearTarget("Sea Event selection changed")
end

local function seaEngineGetSelectedKinds()
    local values = {}
    for kind, selected in pairs(Config.SeaEventEngineSelectedKinds) do
        if selected then table.insert(values, kind) end
    end
    table.sort(values)
    return values
end

local function seaEngineSetWeaponKeys(category, keys)
    if not Config.SeaEventEngineSkillKeys[category] then return false end
    local filtered = {}
    local seen = {}
    for _, key in ipairs(keys or {}) do
        if type(key) == "string" and Enum.KeyCode[key] and not seen[key] then
            seen[key] = true
            table.insert(filtered, key)
        end
    end
    Config.SeaEventEngineSkillKeys[category] = filtered
    return true
end

local function seaEngineSetProfile(kind, property, value)
    local profile = SeaEventRuntime.Profiles[kind]
    if not profile or profile[property] == nil then return false end
    if type(profile[property]) == "number" then
        value = tonumber(value)
        if not value then return false end
    elseif type(profile[property]) == "boolean" then
        value = value == true
    elseif type(profile[property]) == "string" then
        value = tostring(value)
    end
    profile[property] = value
    return true
end

local function seaEngineResetSession()
    SeaEventRuntime.Session = {
        StartedAt = os.time(),
        EventsSeen = 0,
        EventsDefeated = 0,
        TargetsChanged = 0,
        DamageEvents = 0,
        BoatPurchases = 0,
        BoatFailures = 0,
        BoatRecoveries = 0,
        Dodges = 0,
        Skills = 0,
        M1Actions = 0,
        ZoneChanges = 0,
        SpawnEvents = 0,
        DespawnEvents = 0,
        CombatPauses = 0,
        NavigationPauses = 0,
        LastEvent = "None"
    }
    table.clear(SeaEventRuntime.EventCounts)
    table.clear(SeaEventRuntime.SpawnHistory)
    table.clear(SeaEventRuntime.DamageHistory)
    table.clear(SeaEventRuntime.StateHistory)
    SeaEventRuntime.CurrentState = "Idle"
    SeaEventRuntime.CurrentSubstate = "Session reset"
end

local function seaEngineGetProfileReport()
    local lines = {}
    for kind, profile in pairs(SeaEventRuntime.Profiles) do
        table.insert(lines, string.format("%s | weapon=%s | stop=%s | range=%s | priority=%s | skills=%s",
            kind, tostring(profile.Weapon), tostring(profile.StopDistance),
            tostring(profile.PreferredRange), tostring(profile.Priority), tostring(profile.Skill)))
    end
    table.sort(lines)
    return table.concat(lines, "\n")
end

local function seaEngineGetZoneReport()
    local lines = {}
    for _, name in ipairs({"Level 1", "Level 2", "Level 3", "Level 4", "Level 5", "Level 6"}) do
        local position = Core:GetSeaZonePosition(name)
        table.insert(lines, name .. ": " .. tostring(position))
    end
    table.insert(lines, "Selected: " .. tostring(Config.SeaEventEngineZone))
    table.insert(lines, "Historic Island alias: " .. tostring(Expedition.HistoricIsland ~= nil))
    table.insert(lines, "Danger level: " .. tostring(seaEngineGetDangerLevel()))
    table.insert(lines, "Endless Sea point: " .. tostring(seaEngineGetEndlessPoint()))
    return table.concat(lines, "\n")
end

local function seaEngineGetWeaponReport()
    local lines = {}
    for _, category in ipairs({"Melee", "Sword", "Gun", "Blox Fruit"}) do
        local tool
        local previous = Config.Weapon
        Config.Weapon = category
        tool = findWeapon()
        Config.Weapon = previous
        table.insert(lines, category .. ": " .. tostring(tool and tool.Name or "Not found"))
        table.insert(lines, "  Skills: " .. table.concat(Config.SeaEventEngineSkillKeys[category] or {}, ", "))
    end
    return table.concat(lines, "\n")
end

local function seaEngineBuildUI()
    local main = OperationsTab:AddSection("Sea Event Engine")
    main:AddToggle("SeaEngine Enabled", {
        Title = "Sea Event Engine",
        Description = "Enables the advanced event state machine and specialized combat profiles.",
        Icon = "cpu",
        Default = true,
        Callback = function(value)
            Config.SeaEventEngineEnabled = value
            if not value then seaEngineStopAutomation() end
        end
    })
    main:AddToggle("SeaEngine Autopilot", {
        Title = "Full Sea Events autopilot",
        Description = "Scans, selects events, manages the boat, patrols the zone and engages targets.",
        Icon = "ship",
        Default = false,
        Callback = seaEngineToggleAutomation
    })
    main:AddToggle("SeaEngine ThirdSea", {
        Title = "Require Third Sea",
        Description = "Stops the autopilot outside Sea 3.",
        Icon = "shield-check",
        Default = true,
        Callback = function(value) Config.SeaEventEngineRequireThirdSea = value end
    })
    main:AddToggle("SeaEngine BuyBoat", {
        Title = "Automatic boat purchase",
        Description = "Requests the selected boat when no player boat exists.",
        Icon = "shopping-cart",
        Default = false,
        Callback = function(value) Config.SeaEventEngineAutoBuyBoat = value end
    })
    main:AddToggle("SeaEngine AutoBoard", {
        Title = "Automatic boat boarding",
        Description = "Moves to the current boat seat and attempts to sit.",
        Icon = "anchor",
        Default = true,
        Callback = function(value) Config.SeaEventEngineAutoBoard = value end
    })
    local availableSeaBoats = Core:GetAvailableBoatNames()
    if #availableSeaBoats == 0 then
        availableSeaBoats = {"Dinghy", "Sloop", "Brigade", "Grand Brigade", "Miracle", "The Sentinel", "Guardian", "Lantern", "Sleigh", "Beast Hunter"}
    end
    local defaultSeaBoat = table.find(availableSeaBoats, Config.SeaEventEngineBoatName or "Brigade") and (Config.SeaEventEngineBoatName or "Brigade") or availableSeaBoats[1]
    Config.SeaEventEngineBoatName = defaultSeaBoat
    Config.BoatDisplayName = defaultSeaBoat
    main:AddDropdown("SeaEngine Boat", {
        Title = "Sea Events boat",
        Description = "Uses the boat names currently exposed by the game's BoatInfo module.",
        Icon = "ship-wheel",
        Values = availableSeaBoats,
        Default = defaultSeaBoat,
        Callback = function(value)
            Config.SeaEventEngineBoatName = value
            Config.BoatDisplayName = value
        end
    })
    main:AddButton("SeaEngine Refresh Boats", {
        Title = "Refresh boat catalogue",
        Description = "Reads the current game's boat dealer catalogue again.",
        Icon = "refresh-cw",
        ButtonTitle = "Refresh",
        Callback = function()
            local refreshed = Core:GetAvailableBoatNames()
            GodLib:NotifyInfo("Boat Catalogue", #refreshed > 0 and table.concat(refreshed, ", ") or "BoatInfo catalogue unavailable.", 8)
        end
    })
    main:AddDropdown("SeaEngine Zone", {
        Title = "Sea event zone",
        Description = "Selects the target Danger Level zone.",
        Icon = "map-pin",
        Values = {"Level 1", "Level 2", "Level 3", "Level 4", "Level 5", "Level 6"},
        Default = "Level 6",
        Callback = seaEngineSetZone
    })
    for _, kind in ipairs({"Sea Beast", "Ship", "Ghost Ship", "Shark", "Terrorshark", "Piranha", "Leviathan"}) do
        main:AddToggle("SeaEngine Kind " .. kind, {
            Title = "Select " .. kind,
            Description = "Allows the engine to scan and select " .. kind .. " events.",
            Icon = "check-circle",
            Default = true,
            Callback = function(value)
                Config.SeaEventEngineSelectedKinds[kind] = value == true
                SeaEventRuntime.CurrentTarget = nil
                if State.Target and seaOpNormalizeKind(State.Target.Kind) == kind then
                    seaOpClearTarget("Selected event kind disabled")
                end
            end
        })
    end
    main:AddSlider("SeaEngine ScanRadius", {
        Title = "Event scan radius",
        Description = "Maximum range used by the event scanner.",
        Icon = "scan",
        Min = 500,
        Max = 10000,
        Default = 6000,
        Suffix = " studs",
        Callback = function(value) Config.SeaEventEngineScanRadius = value end
    })
    main:AddSlider("SeaEngine CircleRadius", {
        Title = "Patrol circle radius",
        Description = "Radius used while waiting for a sea event.",
        Icon = "circle",
        Min = 300,
        Max = 3000,
        Default = 800,
        Suffix = " studs",
        Callback = function(value)
            Config.SeaEventEngineCircleRadius = value
            SeaEventRuntime.CurrentCircleCenter = nil
        end
    })
    main:AddToggle("SeaEngine Circle", {
        Title = "Patrol while waiting",
        Description = "Circles the selected zone while no event is found.",
        Icon = "orbit",
        Default = true,
        Callback = function(value) Config.SeaEventEngineCircleWhenIdle = value end
    })
    main:AddSlider("SeaEngine SkillDefaultCooldown", {
        Title = "Fallback skill cooldown",
        Description = "Used when the game does not expose a readable cooldown bar for a weapon skill.",
        Icon = "timer",
        Min = 0.5,
        Max = 6,
        Default = 2,
        Suffix = " s",
        Callback = function(value) Config.SeaEventEngineSkillDefaultCooldown = value end
    })
    main:AddToggle("SeaEngine KeepBoatMoving", {
        Title = "Keep boat travelling during combat",
        Description = "Releases the seat and keeps the boat orbiting the active target while the character fights.",
        Icon = "route",
        Default = true,
        Callback = function(value) Config.SeaEventEngineKeepBoatMoving = value end
    })
    main:AddSlider("SeaEngine CombatOrbitRadius", {
        Title = "Combat boat orbit radius",
        Description = "Distance the boat maintains around the current sea-event target.",
        Icon = "orbit",
        Min = 400,
        Max = 3000,
        Default = 1100,
        Suffix = " studs",
        Callback = function(value) Config.SeaEventEngineCombatOrbitRadius = value end
    })
    main:AddToggle("SeaEngine FleeShips", {
        Title = "Avoid ship raids",
        Description = "Sails away from Pirate Brigades and Ghost Ships instead of engaging them.",
        Icon = "shield",
        Default = true,
        Callback = function(value) Config.SeaEventEngineFleeShipRaids = value end
    })
    main:AddSlider("SeaEngine FleeDistance", {
        Title = "Ship raid escape distance",
        Description = "Distance of each escape leg away from the ship raid.",
        Icon = "route",
        Min = 500,
        Max = 4000,
        Default = 1500,
        Suffix = " studs",
        Callback = function(value) Config.SeaEventEngineFleeDistance = value end
    })

    local safety = OperationsTab:AddSection("Sea Combat Safety / Event Profiles")
    safety:AddToggle("SeaEngine PauseDodging", {
        Title = "Pause attacks during dodge windows",
        Description = "Stops combat input while an incoming attack warning is active.",
        Icon = "shield",
        Default = true,
        Callback = function(value) Config.SeaEventEnginePauseWhenDodging = value end
    })
    safety:AddToggle("SeaEngine AvoidLowHealth", {
        Title = "Avoid combat at critical player health",
        Description = "Pauses engagement when player health falls below the configured safety ratio.",
        Icon = "heart-pulse",
        Default = true,
        Callback = function(value) Config.SeaEventEngineAvoidLowHealth = value end
    })
    safety:AddToggle("SeaEngine StopLowBoatHealth", {
        Title = "Stop autopilot at critical boat health",
        Description = "Stops the current route when the boat health ratio reaches the safety limit.",
        Icon = "ship",
        Default = true,
        Callback = function(value) Config.SeaEventEngineStopAtLowBoatHealth = value end
    })
    safety:AddToggle("SeaEngine AutoRecoverBoat", {
        Title = "Recover a stuck / damaged boat",
        Description = "Allows the engine to run its existing boat recovery routine.",
        Icon = "wrench",
        Default = true,
        Callback = function(value) Config.SeaEventEngineAutoRecoverBoat = value end
    })
    safety:AddToggle("SeaEngine AutoRespawnBoat", {
        Title = "Automatically replace a lost boat",
        Description = "Attempts to purchase a replacement after the current boat is lost; requires boat purchase enabled.",
        Icon = "refresh-cw",
        Default = false,
        Callback = function(value) Config.SeaEventEngineAutoRespawnBoat = value end
    })
    safety:AddToggle("SeaEngine ResetStuckBoat", {
        Title = "Allow stuck-boat reset recovery",
        Description = "Enables the engine's configured reset recovery path when normal navigation recovery fails.",
        Icon = "rotate-ccw",
        Default = false,
        Callback = function(value) Config.SeaEventEngineResetStuckBoat = value end
    })
    safety:AddSlider("SeaEngine BeastHeight", {
        Title = "Sea Beast combat height",
        Description = "Vertical offset used by the Sea Beast combat positioning profile.",
        Icon = "arrow-up",
        Min = 30,
        Max = 300,
        Default = 140,
        Suffix = " studs",
        Callback = function(value) Config.SeaEventEngineSeaBeastHeight = value end
    })
    safety:AddSlider("SeaEngine BeastSideDistance", {
        Title = "Sea Beast side distance",
        Description = "Horizontal offset from the Sea Beast during combat.",
        Icon = "move-horizontal",
        Min = 30,
        Max = 400,
        Default = 100,
        Suffix = " studs",
        Callback = function(value) Config.SeaEventEngineSeaBeastSideDistance = value end
    })
    safety:AddSlider("SeaEngine LeviathanRange", {
        Title = "Leviathan engagement range",
        Description = "Maximum preferred engagement distance for Leviathan segments.",
        Icon = "target",
        Min = 300,
        Max = 4000,
        Default = 1500,
        Suffix = " studs",
        Callback = function(value) Config.SeaEventEngineLeviathanRange = value end
    })
    safety:AddSlider("SeaEngine DodgeHeight", {
        Title = "Threat dodge height",
        Description = "Vertical clearance used during supported sea-event dodge windows.",
        Icon = "arrow-up",
        Min = 50,
        Max = 500,
        Default = 220,
        Suffix = " studs",
        Callback = function(value) Config.SeaEventEngineDodgeHeight = value end
    })
    safety:AddSlider("SeaEngine DodgeDistance", {
        Title = "Threat dodge distance",
        Description = "Horizontal clearance used during supported sea-event dodge windows.",
        Icon = "move-horizontal",
        Min = 50,
        Max = 500,
        Default = 220,
        Suffix = " studs",
        Callback = function(value) Config.SeaEventEngineDodgeDistance = value end
    })

    local navigation = OperationsTab:AddSection("Advanced Boat Navigation")
    navigation:AddToggle("SeaEngine SmoothNavigation", {
        Title = "Smooth boat navigation",
        Description = "Uses the migrated smooth sailing controller with adaptive steering and position smoothing.",
        Icon = "ship-wheel",
        Default = true,
        Callback = function(value)
            Config.SeaEventEngineSmoothNavigation = value
            SeaNavigation.Settings.Smooth = value
        end
    })
    navigation:AddToggle("SeaEngine FlatNavigation", {
        Title = "Keep route flat",
        Description = "Maintains a stable cruise plane while navigating event zones.",
        Icon = "waves",
        Default = true,
        Callback = function(value)
            Config.SeaEventEngineFlatNavigation = value
        end
    })
    navigation:AddToggle("SeaEngine ObstacleNavigation", {
        Title = "Advanced obstacle avoidance",
        Description = "Uses multi-height raycasts, obstacle memory and alternate steering sides.",
        Icon = "shield",
        Default = true,
        Callback = function(value)
            SeaNavigation.Settings.ObstacleEnabled = value
        end
    })
    navigation:AddToggle("SeaEngine CollisionOptimization", {
        Title = "Temporary collision optimization",
        Description = "Temporarily disables boat and character collisions during smooth sailing, then restores them.",
        Icon = "move",
        Default = true,
        Callback = function(value)
            SeaNavigation.Settings.CollisionOptimization = value
        end
    })
    navigation:AddToggle("SeaEngine LiftRecovery", {
        Title = "Vertical stuck recovery",
        Description = "Raises the boat in controlled stages when it stops progressing.",
        Icon = "arrow-up",
        Default = true,
        Callback = function(value)
            SeaNavigation.Settings.LiftEnabled = value
        end
    })
    navigation:AddToggle("SeaEngine SeatRetry", {
        Title = "Automatic seat weld recovery",
        Description = "Retries boarding when the VehicleSeat weld is missing or detached.",
        Icon = "anchor",
        Default = true,
        Callback = function(value)
            SeaNavigation.Settings.SeatRetry = value
        end
    })
    navigation:AddToggle("SeaEngine OrbitNavigation", {
        Title = "Smooth orbital patrol",
        Description = "Uses angular movement around the selected center while waiting for events.",
        Icon = "orbit",
        Default = true,
        Callback = function(value)
            SeaNavigation.Settings.OrbitEnabled = value
        end
    })
    navigation:AddSlider("SeaEngine NavigationSpeed", {
        Title = "Navigation speed",
        Description = "Speed limit used by the smooth boat controller.",
        Icon = "gauge",
        Min = 20,
        Max = 150,
        Default = 90,
        Suffix = " studs/s",
        Callback = function(value)
            Config.SeaEventEngineNavigationSpeed = value
            SeaNavigation.Settings.Speed = value
        end
    })
    navigation:AddSlider("SeaEngine CruiseHeight", {
        Title = "Cruise height",
        Description = "Preferred boat height used by smooth routes.",
        Icon = "arrow-up-down",
        Min = 0,
        Max = 250,
        Default = 35,
        Suffix = " studs",
        Callback = function(value)
            Config.SeaEventEngineCruiseHeight = value
            SeaNavigation.Settings.CruiseHeight = value
        end
    })
    navigation:AddSlider("SeaEngine NavigationArrival", {
        Title = "Navigation arrival distance",
        Description = "Distance at which the boat stops before engaging a target.",
        Icon = "target",
        Min = 50,
        Max = 500,
        Default = 100,
        Suffix = " studs",
        Callback = function(value)
            Config.SeaEventEngineNavigationArrival = value
            SeaNavigation.Settings.ArrivalDistance = value
        end
    })
    navigation:AddSlider("SeaEngine StuckSeconds", {
        Title = "Stuck detection window",
        Description = "Seconds without measurable progress before recovery starts.",
        Icon = "timer",
        Min = 2,
        Max = 15,
        Default = 5,
        Suffix = " s",
        Callback = function(value)
            SeaNavigation.Settings.StuckSeconds = value
        end
    })
    navigation:AddSlider("SeaEngine OrbitTurnGain", {
        Title = "Orbit turn gain",
        Description = "Controls how quickly the boat advances around the patrol circle.",
        Icon = "rotate-cw",
        Min = 0.1,
        Max = 2,
        Default = 0.8,
        Callback = function(value)
            SeaNavigation.Settings.OrbitTurnGain = value
        end
    })
    local director = OperationsTab:AddSection("Event Phase Director")
    director:AddToggle("SeaEngine PhaseDirector", {
        Title = "Specialized event phase director",
        Description = "Tracks Sea Beast surface state, Leviathan active segments and ship components.",
        Icon = "workflow",
        Default = true,
        Callback = function(value)
            SeaEventPhaseDirector:SetEnabled(value)
        end
    })
    director:AddButton("SeaEngine PhaseReport", {
        Title = "Current event phase report",
        Description = "Shows current phase, health trend, selected segment and component transitions.",
        Icon = "activity",
        ButtonTitle = "Phase",
        Callback = function()
            GodLib:NotifyInfo("Event Phase Director", SeaEventPhaseDirector:GetReport(), 10)
        end
    })
    director:AddButton("SeaEngine PhaseHistory", {
        Title = "Current event phase history",
        Description = "Shows the latest phase changes for the current target.",
        Icon = "history",
        ButtonTitle = "History",
        Callback = function()
            local target = SeaEventRuntime.CurrentTarget
            GodLib:NotifyInfo("Phase History", SeaEventPhaseDirector:GetHistory(target, 25), 10)
        end
    })
    director:AddButton("SeaEngine NavigationReport", {
        Title = "Advanced boat navigation report",
        Description = "Shows smooth sailing state, speed, obstacle avoidance, lift and recovery counters.",
        Icon = "ship",
        ButtonTitle = "Navigation",
        Callback = function()
            GodLib:NotifyInfo("Sea Navigation", SeaNavigation:GetTelemetryReport(), 10)
        end
    })
    director:AddButton("SeaEngine NavigationHistory", {
        Title = "Boat navigation history",
        Description = "Shows recent route, obstacle, recovery and seat events.",
        Icon = "list",
        ButtonTitle = "History",
        Callback = function()
            GodLib:NotifyInfo("Navigation History", SeaNavigation:GetHistoryReport(25), 10)
        end
    })
    director:AddButton("SeaEngine NavigationReset", {
        Title = "Reset navigation telemetry",
        Description = "Resets counters and the recent navigation history.",
        Icon = "refresh-cw",
        ButtonTitle = "Reset",
        Callback = function()
            SeaNavigation:ResetTelemetry()
            GodLib:NotifySuccess("Sea Navigation", "Navigation telemetry reset.", 4)
        end
    })

    local combat = OperationsTab:AddSection("Sea Event Combat")
    combat:AddToggle("SeaEngine AutoCombat", {
        Title = "Automatic event combat",
        Description = "Uses the specialized target position and weapon profile.",
        Icon = "swords",
        Default = true,
        Callback = function(value) Config.SeaEventEngineAutoCombat = value end
    })
    combat:AddToggle("SeaEngine Skills", {
        Title = "Automatic weapon skills",
        Description = "Cycles the selected weapon category's configured skill keys.",
        Icon = "zap",
        Default = true,
        Callback = function(value) Config.SeaEventEngineAutoSkills = value end
    })
    combat:AddToggle("SeaEngine M1", {
        Title = "Automatic M1",
        Description = "Uses Tool:Activate while the target is inside the configured range.",
        Icon = "crosshair",
        Default = true,
        Callback = function(value) Config.SeaEventEngineAutoM1 = value end
    })
    combat:AddToggle("SeaEngine ProfileWeapon", {
        Title = "Use event weapon profiles",
        Description = "Prefers Gun for large sea targets and the configured profile category.",
        Icon = "target",
        Default = true,
        Callback = function(value) Config.SeaEventEngineUseProfileWeapons = value end
    })
    combat:AddToggle("SeaEngine Submerged", {
        Title = "Pause on submerged Sea Beast",
        Description = "Pauses combat while the Sea Beast is detected underwater.",
        Icon = "waves",
        Default = true,
        Callback = function(value) Config.SeaEventEnginePauseWhenSubmerged = value end
    })
    combat:AddToggle("SeaEngine Dodge", {
        Title = "Sea Beast and Terrorshark dodge",
        Description = "Uses detected animation and warning windows to pause or evade.",
        Icon = "shield",
        Default = true,
        Callback = function(value) Config.SeaEventEngineAutoDodge = value end
    })
    combat:AddToggle("SeaEngine SeaBeastPosition", {
        Title = "Sea Beast attack positioning",
        Description = "Uses a lateral stand point and tracks the beast's movement.",
        Icon = "waves",
        Default = true,
        Callback = function(value) Config.SeaEventEngineSeaBeastPositioning = value end
    })
    combat:AddSlider("SeaEngine StopDistance", {
        Title = "Combat stop distance",
        Description = "Preferred distance from ordinary sea-event targets.",
        Icon = "radius",
        Min = 50,
        Max = 500,
        Default = 150,
        Suffix = " studs",
        Callback = function(value) Config.SeaEventEngineStopDistance = value end
    })
    combat:AddSlider("SeaEngine SkillInterval", {
        Title = "Skill interval",
        Description = "Minimum delay between automatic skill key presses.",
        Icon = "timer",
        Min = 0.25,
        Max = 5,
        Default = 1.35,
        Suffix = " s",
        Callback = function(value) Config.SeaEventEngineSkillInterval = value end
    })
    local section = OperationsTab:AddSection("Sea Combat Skill Profiles")
    for _, kind in ipairs({"Leviathan", "Sea Beast", "Terrorshark", "Ship", "Ghost Ship", "Shark", "Piranha", "Lava Golem", "Volcano Vent"}) do
        section:AddToggle("SeaEngine Skill Target " .. kind, {
            Title = "Use skills against " .. kind,
            Description = "Allows or blocks the configured skill keys for this event type.",
            Icon = "zap",
            Default = true,
            Callback = function(value) Config.SeaEventEngineSkillTargets[kind] = value == true end
        })
    end
    for _, category in ipairs({"Melee", "Sword", "Gun", "Blox Fruit"}) do
        local keys = Config.SeaEventEngineSkillKeys[category] or {}
        for _, key in ipairs(keys) do
            section:AddToggle("SeaEngine Skill Key " .. category .. " " .. key, {
                Title = category .. " " .. key,
                Description = "Enables this skill key in the sea-event rotation.",
                Icon = "keyboard",
                Default = true,
                Callback = function(value) Config.SeaEventEngineSkillKeyEnabled[category][key] = value == true end
            })
        end
    end
    section:AddSlider("SeaEngine SkillKeyCooldown", {
        Title = "Same-key cooldown",
        Description = "Minimum time before the same skill key can be pressed again, even after switching event targets.",
        Icon = "timer",
        Min = 0.25,
        Max = 3,
        Default = 0.8,
        Suffix = " s",
        Callback = function(value) Config.SeaEventEngineSkillKeyCooldown = value end
    })
    section:AddSlider("SeaEngine SkillCategoryCooldown", {
        Title = "Weapon category cooldown",
        Description = "Prevents rapid skill switching within the same weapon category.",
        Icon = "clock",
        Min = 0,
        Max = 2,
        Default = 0.3,
        Suffix = " s",
        Callback = function(value) Config.SeaEventEngineSkillCategoryCooldown = value end
    })
    section:AddButton("SeaEngine SkillRuntimeReport", {
        Title = "Skill execution diagnostics",
        Description = "Shows successful activations, blocked inputs, last failure and recent skill history.",
        Icon = "activity",
        ButtonTitle = "Diagnostics",
        Callback = function()
            local lines = {
                "Successful skills: " .. tostring(SeaEventRuntime.Session.Skills),
                "Failed inputs: " .. tostring(SeaEventRuntime.SkillFailures),
                "Last failure: " .. tostring(SeaEventRuntime.LastSkillFailure)
            }
            for i = math.max(1, #SeaEventRuntime.SkillHistory - 11), #SeaEventRuntime.SkillHistory do
                local entry = SeaEventRuntime.SkillHistory[i]
                table.insert(lines, string.format("%s | %s %s | %s | %s",
                    os.date("%H:%M:%S", os.time() - math.max(0, math.floor(os.clock() - entry.Time))),
                    entry.Category, entry.Key, entry.Kind, entry.Target))
            end
            GodLib:NotifyInfo("Skill Diagnostics", table.concat(lines, "\n"), 12)
        end
    })
    section:AddButton("SeaEngine Skill Policy Report", {
        Title = "Skill policy report",
        Description = "Shows enabled event profiles and active skill keys.",
        Icon = "file-text",
        ButtonTitle = "Report",
        Callback = function()
            local lines = {}
            for kind, enabled in pairs(Config.SeaEventEngineSkillTargets) do
                table.insert(lines, kind .. ": " .. tostring(enabled))
            end
            for category, keys in pairs(Config.SeaEventEngineSkillKeyEnabled) do
                local active = {}
                for key, enabled in pairs(keys) do if enabled then table.insert(active, key) end end
                table.sort(active)
                table.insert(lines, category .. ": " .. table.concat(active, ", "))
            end
            table.sort(lines)
            GodLib:NotifyInfo("Sea Skill Policy", table.concat(lines, "\n"), 10)
        end
    })

    local safety = OperationsTab:AddSection("Sea Event Safety and Recovery")
    safety:AddToggle("SeaEngine BoatRecovery", {
        Title = "Recover stuck boat",
        Description = "Uses a short reverse and steering pulse after no movement is detected.",
        Icon = "life-buoy",
        Default = true,
        Callback = function(value) Config.SeaEventEngineAutoRecoverBoat = value end
    })
    safety:AddToggle("SeaEngine BoatLowStop", {
        Title = "Stop at critical boat health",
        Description = "Stops boat controls when boat health is below the configured threshold.",
        Icon = "alert-triangle",
        Default = true,
        Callback = function(value) Config.SeaEventEngineStopAtLowBoatHealth = value end
    })
    safety:AddToggle("SeaEngine BoatRespawn", {
        Title = "Request replacement boat",
        Description = "Waits for the destroyed boat to disappear before requesting a replacement.",
        Icon = "refresh-cw",
        Default = false,
        Callback = function(value) Config.SeaEventEngineAutoRespawnBoat = value end
    })
    safety:AddToggle("SeaEngine TargetLock", {
        Title = "Keep current target",
        Description = "Keeps the current target until it is no longer valid.",
        Icon = "lock",
        Default = true,
        Callback = function(value) Config.SeaEventEngineTargetLock = value end
    })
    safety:AddToggle("SeaEngine FarScan", {
        Title = "Search distant sea events",
        Description = "Uses the extended event search when the local scan is empty.",
        Icon = "radar",
        Default = true,
        Callback = function(value) Config.SeaEventEngineUseFarScan = value end
    })
    safety:AddSlider("SeaEngine BoatHealth", {
        Title = "Boat health warning threshold",
        Description = "Stops the boat at or below this health percentage.",
        Icon = "heart-pulse",
        Min = 5,
        Max = 50,
        Default = 18,
        Suffix = "%",
        Callback = function(value) Config.SeaEventEngineBoatHealthLimit = value / 100 end
    })
    local alerts = OperationsTab:AddSection("Sea Event Alerts")
    alerts:AddToggle("SeaEngine SpawnAlerts", {
        Title = "Event spawn alerts",
        Description = "Notifies when a selected sea event first appears.",
        Icon = "bell",
        Default = true,
        Callback = function(value) Config.SeaEventEngineSpawnAlerts = value end
    })
    alerts:AddToggle("SeaEngine PhaseAlerts", {
        Title = "Phase alerts",
        Description = "Notifies about Sea Beast, Leviathan and ship state changes.",
        Icon = "activity",
        Default = true,
        Callback = function(value) Config.SeaEventEnginePhaseAlerts = value end
    })
    alerts:AddToggle("SeaEngine TerrorAlerts", {
        Title = "Terrorshark alerts",
        Description = "Warns when a Terrorshark appears nearby.",
        Icon = "alert-octagon",
        Default = true,
        Callback = function(value) Config.SeaEventEngineTerrorAlerts = value end
    })
    alerts:AddToggle("SeaEngine BeastAlerts", {
        Title = "Sea Beast alerts",
        Description = "Warns when a Sea Beast is detected.",
        Icon = "waves",
        Default = true,
        Callback = function(value) Config.SeaEventEngineSeaBeastAlerts = value end
    })
    alerts:AddToggle("SeaEngine LeviAlerts", {
        Title = "Leviathan alerts",
        Description = "Warns when a Leviathan model is detected.",
        Icon = "fish",
        Default = true,
        Callback = function(value) Config.SeaEventEngineLeviathanAlerts = value end
    })
    local reports = OperationsTab:AddSection("Sea Event Engine Reports")
    reports:AddButton("SeaEngine Refresh", {
        Title = "Refresh all sea-event data",
        Description = "Invalidates spawn cache and refreshes events, resources and boat telemetry.",
        Icon = "refresh-cw",
        ButtonTitle = "Refresh",
        Callback = function()
            local targets = seaEngineRefreshAll()
            GodLib:NotifySuccess("Sea Events", tostring(#targets) .. " target(s) scanned.", 5)
        end
    })
    reports:AddButton("SeaEngine StateReport", {
        Title = "Engine state report",
        Description = "Shows state machine, zone, danger level, target and boat.",
        Icon = "activity",
        ButtonTitle = "State",
        Callback = function() GodLib:NotifyInfo("Sea Event Engine", seaEngineGetStateReport(), 10) end
    })
    reports:AddButton("SeaEngine TargetReport", {
        Title = "Current target report",
        Description = "Shows target phase, health, distance and profile.",
        Icon = "target",
        ButtonTitle = "Target",
        Callback = function() GodLib:NotifyInfo("Sea Event Target", seaEngineGetTargetReport(), 10) end
    })
    reports:AddButton("SeaEngine BoatReport", {
        Title = "Boat telemetry report",
        Description = "Shows boat health, speed, seat and recovery information.",
        Icon = "ship",
        ButtonTitle = "Boat",
        Callback = function() GodLib:NotifyInfo("Boat Telemetry", seaEngineGetBoatReport(), 10) end
    })
    reports:AddButton("SeaEngine SeaBeastReport", {
        Title = "Sea Beast report",
        Description = "Shows surface state, positioning and dodge status.",
        Icon = "waves",
        ButtonTitle = "Beast",
        Callback = function() GodLib:NotifyInfo("Sea Beast", seaEngineGetSeaBeastReport(), 10) end
    })
    reports:AddButton("SeaEngine ShipReport", {
        Title = "Ship report",
        Description = "Shows ship health, engine position and detected components.",
        Icon = "sailboat",
        ButtonTitle = "Ship",
        Callback = function() GodLib:NotifyInfo("Ship Analysis", seaEngineGetShipReport(), 10) end
    })
    reports:AddButton("SeaEngine LeviathanReport", {
        Title = "Leviathan segment report",
        Description = "Shows segment health, enabled state and active focus.",
        Icon = "fish",
        ButtonTitle = "Leviathan",
        Callback = function() GodLib:NotifyInfo("Leviathan", seaEngineGetLeviathanReport(), 10) end
    })
    reports:AddButton("SeaEngine TerrorReport", {
        Title = "Terrorshark warning report",
        Description = "Shows nearby Terrorshark and current dodge window.",
        Icon = "alert-triangle",
        ButtonTitle = "Terror",
        Callback = function() GodLib:NotifyInfo("Terrorshark", seaEngineGetTerrorWarningReport(), 10) end
    })
    reports:AddButton("SeaEngine SessionReport", {
        Title = "Session statistics",
        Description = "Shows event counts, attacks, dodges and boat recoveries.",
        Icon = "chart-no-axes-column",
        ButtonTitle = "Stats",
        Callback = function() GodLib:NotifyInfo("Sea Event Session", seaEngineGetSessionReport(), 10) end
    })
    reports:AddButton("SeaEngine HistoryReport", {
        Title = "State transition history",
        Description = "Displays recent state-machine transitions.",
        Icon = "history",
        ButtonTitle = "History",
        Callback = function() GodLib:NotifyInfo("Sea Event History", seaEngineGetHistoryReport(), 10) end
    })
    reports:AddButton("SeaEngine DamageReport", {
        Title = "Target damage history",
        Description = "Displays observed health reductions for sea-event targets.",
        Icon = "heart-pulse",
        ButtonTitle = "Damage",
        Callback = function() GodLib:NotifyInfo("Damage History", seaEngineGetDamageReport(), 10) end
    })
    reports:AddButton("SeaEngine SpawnReport", {
        Title = "Event spawn history",
        Description = "Displays recent event spawn records.",
        Icon = "list",
        ButtonTitle = "Spawns",
        Callback = function() GodLib:NotifyInfo("Spawn History", seaEngineGetSpawnReport(), 10) end
    })
    reports:AddButton("SeaEngine ZoneReport", {
        Title = "Sea zone coordinates",
        Description = "Shows configured Sea Event zone coordinates and danger level.",
        Icon = "map",
        ButtonTitle = "Zones",
        Callback = function() GodLib:NotifyInfo("Sea Zones", seaEngineGetZoneReport(), 10) end
    })
    reports:AddButton("SeaEngine WeaponReport", {
        Title = "Weapon availability",
        Description = "Checks the available weapon in each category.",
        Icon = "swords",
        ButtonTitle = "Weapons",
        Callback = function() GodLib:NotifyInfo("Weapon Inventory", seaEngineGetWeaponReport(), 10) end
    })
    reports:AddButton("SeaEngine ProfileReport", {
        Title = "Combat profiles",
        Description = "Shows the per-event weapon and positioning profiles.",
        Icon = "sliders-horizontal",
        ButtonTitle = "Profiles",
        Callback = function() GodLib:NotifyInfo("Sea Event Profiles", seaEngineGetProfileReport(), 10) end
    })
    reports:AddButton("SeaEngine ResetSession", {
        Title = "Reset session statistics",
        Description = "Clears the local event, damage and transition history.",
        Icon = "rotate-ccw",
        ButtonTitle = "Reset",
        Callback = function()
            seaEngineResetSession()
            GodLib:NotifySuccess("Sea Events", "Session statistics reset.", 4)
        end
    })
    reports:AddButton("SeaEngine Stop", {
        Title = "Stop Sea Event Engine",
        Description = "Stops the full autopilot and releases boat controls.",
        Icon = "square",
        ButtonTitle = "Stop",
        Callback = seaEngineStopAutomation
    })
end

seaEngineBuildUI()

table.insert(State.Connections, RunService.Heartbeat:Connect(function()
    if not State.Running or not Config.SeaEventEngineEnabled then return end
    local now = seaEngineNow()
    if now - SeaEventRuntime.LastTick < 0.2 then return end
    SeaEventRuntime.LastTick = now
    local ok, err = pcall(function()
        seaEngineUpdateSeaBeastWatchers()
        seaEngineUpdateSpecialMonitors()
        if now - SeaEventRuntime.LastStatsTick >= 1 then
            SeaEventRuntime.LastStatsTick = now
            local target = SeaEventRuntime.CurrentTarget
            if target then seaEngineUpdateTarget(target) end
            seaOpUpdateTelemetry()
        end
        if not Config.SeaEventEngineAutoPilot then
            if now - SeaEventRuntime.LastTargetScan >= Config.SeaEventEngineScanInterval then
                seaEngineScanTargets(false)
            end
        end
    end)
    if not ok then seaOpError("Sea Event Engine heartbeat", err) end
end))


local function seaOpBuildTargetUI()
    local section = OperationsTab:AddSection("Target Control")
    section:AddToggle("SeaOps Auto Select", {
        Title = "Automatic target selection",
        Description = "Selects the highest-priority valid sea event target.",
        Icon = "target",
        Default = false,
        Callback = function(value) Config.SeaOperationAutoSelectTarget = value end
    })
    section:AddToggle("SeaOps Target Lock", {
        Title = "Keep current target locked",
        Description = "Maintains the selected target while it remains valid.",
        Icon = "lock",
        Default = false,
        Callback = function(value) Config.SeaTargetLock = value end
    })
    section:AddDropdown("SeaOps Target Priority", {
        Title = "Target priority",
        Description = "Controls whether the selector prefers danger, balanced priority or nearest target.",
        Icon = "list-filter",
        Values = {"Balanced", "Danger", "Nearest"},
        Default = "Balanced",
        Callback = function(value) Config.SeaTargetPriority = value end
    })
    section:AddSlider("SeaOps Target Refresh", {
        Title = "Target refresh interval",
        Description = "Delay between automatic target selection updates.",
        Icon = "timer",
        Min = 0.3,
        Max = 5,
        Default = 1.2,
        Suffix = " s",
        Callback = function(value) Config.SeaTargetRefresh = value end
    })
    section:AddButton("SeaOps Refresh Target", {
        Title = "Select best target now",
        Description = "Scans all visible sea event targets and selects the best match.",
        Icon = "crosshair",
        ButtonTitle = "Select",
        Callback = function()
            local target = seaOpSelectTarget(true)
            if target then GodLib:NotifySuccess("Target", target.Model.Name .. " selected.", 4)
            else GodLib:NotifyInfo("Target", "No valid target found.", 4) end
        end
    })
    section:AddButton("SeaOps Next Target", {
        Title = "Next target",
        Description = "Cycles to the next target in the current priority list.",
        Icon = "arrow-right",
        ButtonTitle = "Next",
        Callback = function() seaOpCycleTarget(1) end
    })
    section:AddButton("SeaOps Previous Target", {
        Title = "Previous target",
        Description = "Cycles backward through detected targets.",
        Icon = "arrow-left",
        ButtonTitle = "Previous",
        Callback = function() seaOpCycleTarget(-1) end
    })
    section:AddButton("SeaOps Clear Target", {
        Title = "Clear target lock",
        Description = "Clears the currently selected sea event target.",
        Icon = "x-circle",
        ButtonTitle = "Clear",
        Callback = function() seaOpClearTarget("Manual clear") end
    })
    section:AddButton("SeaOps Target Report", {
        Title = "Current target report",
        Description = "Shows target kind, health, distance, root and threat class.",
        Icon = "file-text",
        ButtonTitle = "Report",
        Callback = function()
            GodLib:NotifyInfo("Current Target", seaOpGetTargetReport(State.Target), 9)
        end
    })
    section:AddButton("SeaOps Health Report", {
        Title = "Target health telemetry",
        Description = "Shows health samples and whether target health changed.",
        Icon = "heart-pulse",
        ButtonTitle = "Health",
        Callback = function()
            GodLib:NotifyInfo("Target Health", seaOpGetTargetHealthHistory(), 8)
        end
    })
    section:AddButton("SeaOps Lock Leviathan", {
        Title = "Select Leviathan",
        Description = "Finds and locks the nearest detected Leviathan.",
        Icon = "fish",
        ButtonTitle = "Lock",
        Callback = function() seaOpSelectByButton("Leviathan") end
    })
    section:AddButton("SeaOps Lock Sea Beast", {
        Title = "Select Sea Beast",
        Description = "Finds and locks the nearest Sea Beast.",
        Icon = "waves",
        ButtonTitle = "Lock",
        Callback = function() seaOpSelectByButton("Sea Beast") end
    })
    section:AddButton("SeaOps Lock Terrorshark", {
        Title = "Select Terrorshark",
        Description = "Finds and locks the nearest Terrorshark.",
        Icon = "fish",
        ButtonTitle = "Lock",
        Callback = function() seaOpSelectByButton("Terrorshark") end
    })
    section:AddButton("SeaOps Lock Ship", {
        Title = "Select Ghost Ship / Ship",
        Description = "Finds and locks the nearest ship event.",
        Icon = "ship",
        ButtonTitle = "Lock",
        Callback = function()
            local target = seaOpFindByKind("Ghost Ship") or seaOpFindByKind("Ship")
            if target then seaOpSetTarget(target, "Manual ship selection") end
        end
    })
end

local function seaOpBuildCombatUI()
    local section = OperationsTab:AddSection("Specialized Sea Combat")
    section:AddToggle("SeaOps Combat Profiles", {
        Title = "Use event combat profiles",
        Description = "Adjusts preferred weapon category and engagement range by target type.",
        Icon = "sliders-horizontal",
        Default = true,
        Callback = function(value) Config.SeaCombatProfiles = value end
    })
    section:AddToggle("SeaOps Combat Assist", {
        Title = "Enable combat assistant",
        Description = "Runs safe target checks, dodge checks and the selected attack actions.",
        Icon = "swords",
        Default = false,
        Callback = function(value) Config.SeaCombatAssist = value end
    })
    section:AddToggle("SeaOps Combat Approach", {
        Title = "Approach target",
        Description = "Moves the character toward a target using the existing movement controller.",
        Icon = "navigation",
        Default = false,
        Callback = function(value)
            Config.SeaCombatApproach = value
            if not value then expeditionStopJob("SeaOperationsCombatApproach") end
        end
    })
    section:AddToggle("SeaOps Reposition", {
        Title = "Reposition when too close",
        Description = "Creates distance when the character is inside the configured close-range threshold.",
        Icon = "move",
        Default = false,
        Callback = function(value)
            Config.SeaCombatReposition = value
            if not value then expeditionStopJob("SeaOperationsReposition") end
        end
    })
    section:AddToggle("SeaOps Auto Weapon", {
        Title = "Select profile weapon",
        Description = "Temporarily selects the weapon category assigned to the event profile.",
        Icon = "crosshair",
        Default = false,
        Callback = function(value) Config.SeaCombatAutoWeapon = value end
    })
    section:AddToggle("SeaOps Auto Attack", {
        Title = "Auto attack selected target",
        Description = "Activates the equipped tool only when the target is in the profile range.",
        Icon = "swords",
        Default = false,
        Callback = function(value) Config.SeaCombatAutoAttack = value end
    })
    section:AddToggle("SeaOps Auto Skills", {
        Title = "Auto rotate weapon skills",
        Description = "Cycles the supported Z/X/C/V/F key set using the existing key handler.",
        Icon = "zap",
        Default = false,
        Callback = function(value) Config.SeaCombatAutoSkills = value end
    })
    section:AddToggle("SeaOps Respect Dodge", {
        Title = "Respect incoming attack dodge",
        Description = "Pauses combat actions while Sea Beast or Terrorshark dodge state is active.",
        Icon = "shield",
        Default = true,
        Callback = function(value) Config.SeaCombatRespectDodge = value end
    })
    section:AddToggle("SeaOps Leviathan Segments", {
        Title = "Prioritize active Leviathan segments",
        Description = "Focuses a segment only when its HealthEnabled state and health are valid.",
        Icon = "target",
        Default = true,
        Callback = function(value) Config.SeaCombatLeviathanSegments = value end
    })
    section:AddToggle("SeaOps Sea Beast Focus", {
        Title = "Pause on submerged Sea Beast",
        Description = "Pauses attack actions while the Sea Beast appears underwater.",
        Icon = "waves",
        Default = true,
        Callback = function(value) Config.SeaCombatSeaBeastFocus = value end
    })
    section:AddSlider("SeaOps Combat Stop", {
        Title = "Combat stop distance",
        Description = "Preferred minimum engagement distance.",
        Icon = "radius",
        Min = 30,
        Max = 350,
        Default = 95,
        Suffix = " studs",
        Callback = function(value) Config.SeaCombatStopDistance = value end
    })
    section:AddSlider("SeaOps Combat Range", {
        Title = "Combat approach range",
        Description = "Maximum target distance for approach logic.",
        Icon = "move-horizontal",
        Min = 100,
        Max = 2000,
        Default = 600,
        Suffix = " studs",
        Callback = function(value) Config.SeaCombatMaxApproach = value end
    })
    section:AddSlider("SeaOps Attack Cooldown", {
        Title = "Attack interval",
        Description = "Minimum time between tool activations.",
        Icon = "timer",
        Min = 0.15,
        Max = 2,
        Default = 0.32,
        Suffix = " s",
        Callback = function(value) Config.SeaCombatAttackCooldown = value end
    })
    section:AddSlider("SeaOps Skill Cooldown", {
        Title = "Skill interval",
        Description = "Minimum time between skill key activations.",
        Icon = "timer",
        Min = 0.5,
        Max = 5,
        Default = 1.25,
        Suffix = " s",
        Callback = function(value) Config.SeaCombatSkillCooldown = value end
    })
    section:AddButton("SeaOps Leviathan Parts", {
        Title = "Leviathan segment analysis",
        Description = "Lists segment names, health, active state and distance.",
        Icon = "list",
        ButtonTitle = "Analyze",
        Callback = function()
            GodLib:NotifyInfo("Leviathan Segments", seaOpGetLeviathanFocusReport(), 10)
        end
    })
    section:AddButton("SeaOps Ship Components", {
        Title = "Ship component analysis",
        Description = "Lists engine, cannon, mast, wheel and hull parts.",
        Icon = "ship",
        ButtonTitle = "Analyze",
        Callback = function()
            GodLib:NotifyInfo("Ship Components", seaOpGetShipReport(), 10)
        end
    })
end

local function seaOpBuildThreatUI()
    local section = OperationsTab:AddSection("Threat Monitor")
    section:AddToggle("SeaOps Threat Monitor", {
        Title = "Monitor sea threats",
        Description = "Tracks nearby sea events and records newly detected targets.",
        Icon = "radar",
        Default = true,
        Callback = function(value) Config.SeaThreatMonitor = value end
    })
    section:AddSlider("SeaOps Threat Distance", {
        Title = "Threat alert distance",
        Description = "Maximum distance for a notification.",
        Icon = "radius",
        Min = 250,
        Max = 6000,
        Default = 1800,
        Suffix = " studs",
        Callback = function(value) Config.SeaThreatAlertDistance = value end
    })
    section:AddSlider("SeaOps Threat Interval", {
        Title = "Threat scan interval",
        Description = "Controls scan frequency.",
        Icon = "timer",
        Min = 0.25,
        Max = 3,
        Default = 0.75,
        Suffix = " s",
        Callback = function(value) Config.SeaThreatInterval = value end
    })
    section:AddButton("SeaOps Threat Report", {
        Title = "Threat report",
        Description = "Lists current threats by priority and distance.",
        Icon = "alert-triangle",
        ButtonTitle = "Report",
        Callback = function()
            GodLib:NotifyInfo("Sea Threats", seaOpGetThreatReport(), 10)
        end
    })
    section:AddButton("SeaOps Operations History", {
        Title = "Recent operation history",
        Description = "Displays the most recent target and combat events.",
        Icon = "history",
        ButtonTitle = "History",
        Callback = function()
            GodLib:NotifyInfo("Operations History", seaOpGetHistoryReport(), 10)
        end
    })
    section:AddButton("SeaOps Error Report", {
        Title = "Diagnostics errors",
        Description = "Shows recent protected-operation errors.",
        Icon = "bug",
        ButtonTitle = "Errors",
        Callback = function()
            GodLib:NotifyInfo("Sea Operations Errors", seaOpGetErrorReport(), 10)
        end
    })
end

local function seaOpBuildBoatUI()
    local section = OperationsTab:AddSection("Boat Diagnostics")
    section:AddToggle("SeaOps Boat Telemetry", {
        Title = "Boat health and speed monitor",
        Description = "Tracks boat health, position, speed and seat occupancy.",
        Icon = "gauge",
        Default = true,
        Callback = function(value) Config.SeaBoatTelemetry = value end
    })
    section:AddToggle("SeaOps Boat Stuck", {
        Title = "Detect stuck boat",
        Description = "Detects when the boat stops making meaningful progress.",
        Icon = "anchor",
        Default = true,
        Callback = function(value) Config.SeaBoatStuckMonitor = value end
    })
    section:AddToggle("SeaOps Boat Recovery", {
        Title = "Automatic stuck recovery",
        Description = "Applies a short reverse and steering pulse after stuck detection.",
        Icon = "rotate-cw",
        Default = false,
        Callback = function(value) Config.SeaBoatRecoveryEnabled = value end
    })
    section:AddToggle("SeaOps Low Boat Stop", {
        Title = "Stop boat at low health",
        Description = "Stops boat controls when health falls below the configured percentage.",
        Icon = "shield-alert",
        Default = false,
        Callback = function(value) Config.SeaBoatLowHealthStop = value end
    })
    section:AddSlider("SeaOps Boat Stuck Seconds", {
        Title = "Stuck detection delay",
        Description = "Time without movement before stuck state is recorded.",
        Icon = "timer",
        Min = 4,
        Max = 30,
        Default = 9,
        Suffix = " s",
        Callback = function(value) Config.SeaBoatStuckSeconds = value end
    })
    section:AddSlider("SeaOps Boat Health Alert", {
        Title = "Low health threshold",
        Description = "Alert threshold for boat health.",
        Icon = "heart",
        Min = 0.1,
        Max = 0.8,
        Default = 0.35,
        Suffix = " %",
        Callback = function(value) Config.SeaBoatHealthAlert = value end
    })
    section:AddButton("SeaOps Boat Report", {
        Title = "Boat telemetry report",
        Description = "Shows boat health, speed, root, seat and occupancy.",
        Icon = "file-text",
        ButtonTitle = "Report",
        Callback = function()
            local status = seaOpUpdateBoatTelemetry()
            local report = table.concat({
                "Exists: " .. tostring(status.Exists),
                "Name: " .. tostring(status.Name),
                "Health: " .. tostring(status.Health or "N/A"),
                "Max health: " .. tostring(status.MaxHealth or "N/A"),
                "Health percent: " .. tostring(status.HealthPercent and math.floor(status.HealthPercent * 100) or "N/A"),
                "Speed: " .. tostring(math.floor(status.Speed or 0)),
                "Occupied: " .. tostring(status.Occupied),
                "Position: " .. tostring(status.Position)
            }, "\n")
            GodLib:NotifyInfo("Boat Telemetry", report, 9)
        end
    })
end

local function seaOpBuildRouteUI()
    local section = OperationsTab:AddSection("Sea Route Planner")
    section:AddDropdown("SeaOps Route Zone", {
        Title = "Route destination",
        Description = "Selects one of the existing Sea Hub event zones.",
        Icon = "map",
        Values = {"Level 1", "Level 2", "Level 3", "Level 4", "Level 5", "Level 6"},
        Default = "Level 6",
        Callback = function(value) Config.SeaOperationRouteName = value end
    })
    section:AddToggle("SeaOps Route Loop", {
        Title = "Loop route",
        Description = "Returns to the first waypoint after the final waypoint.",
        Icon = "repeat",
        Default = false,
        Callback = function(value) Config.SeaRouteLoop = value end
    })
    section:AddSlider("SeaOps Route Stop Distance", {
        Title = "Waypoint stop distance",
        Description = "Distance at which the route considers a waypoint reached.",
        Icon = "radius",
        Min = 80,
        Max = 900,
        Default = 260,
        Suffix = " studs",
        Callback = function(value) Config.SeaRouteStopDistance = value end
    })
    section:AddSlider("SeaOps Route Pause", {
        Title = "Waypoint pause",
        Description = "Delay after reaching each waypoint.",
        Icon = "timer",
        Min = 0,
        Max = 15,
        Default = 2,
        Suffix = " s",
        Callback = function(value) Config.SeaRouteWaypointPause = value end
    })
    section:AddButton("SeaOps Build Route", {
        Title = "Build route",
        Description = "Builds a route from the selected event zone.",
        Icon = "route",
        ButtonTitle = "Build",
        Callback = function()
            local route = seaOpBuildRoute(Config.SeaOperationRouteName)
            if seaOpSetRoute(route) then
                GodLib:NotifySuccess("Sea Route", "Route built with " .. tostring(#route) .. " waypoint(s).", 4)
            else
                GodLib:NotifyInfo("Sea Route", "Selected zone is unavailable.", 4)
            end
        end
    })
    section:AddToggle("SeaOps Route Enabled", {
        Title = "Start automatic boat route",
        Description = "Drives the current boat through the built route.",
        Icon = "navigation",
        Default = false,
        Callback = function(value)
            Config.SeaRouteEnabled = value
            if value then seaOpStartRoute() else seaOpStopRoute() end
        end
    })
    section:AddButton("SeaOps Stop Route", {
        Title = "Stop route",
        Description = "Stops the route job and boat controls.",
        Icon = "square",
        ButtonTitle = "Stop",
        Callback = seaOpStopRoute
    })
    section:AddButton("SeaOps Route Report", {
        Title = "Route report",
        Description = "Shows waypoints and current route progress.",
        Icon = "file-text",
        ButtonTitle = "Report",
        Callback = function()
            GodLib:NotifyInfo("Sea Route", seaOpGetRouteReport(), 10)
        end
    })
end

local function seaOpBuildResourceUI()
    local section = OperationsTab:AddSection("Sea Resource Scanner")
    section:AddToggle("SeaOps Resource Monitor", {
        Title = "Monitor sea resources",
        Description = "Scans known resource object names within the configured workspace budget.",
        Icon = "scan-search",
        Default = true,
        Callback = function(value) Config.SeaResourceMonitor = value end
    })
    section:AddToggle("SeaOps Resource Alerts", {
        Title = "Resource alerts",
        Description = "Notifies when a recognized resource appears within alert distance.",
        Icon = "bell",
        Default = true,
        Callback = function(value) Config.SeaResourceAlert = value end
    })
    section:AddToggle("SeaOps Resource Approach", {
        Title = "Approach nearest resource",
        Description = "Moves toward the nearest recognized resource; does not automatically collect it.",
        Icon = "navigation",
        Default = false,
        Callback = function(value)
            Config.SeaResourceAutoApproach = value
            if not value then expeditionStopJob("SeaOperationsResourceApproach") end
        end
    })
    section:AddSlider("SeaOps Resource Interval", {
        Title = "Resource scan interval",
        Description = "Delay between resource scans.",
        Icon = "timer",
        Min = 0.5,
        Max = 10,
        Default = 2,
        Suffix = " s",
        Callback = function(value) Config.SeaResourceInterval = value end
    })
    section:AddSlider("SeaOps Resource Alert Distance", {
        Title = "Resource alert distance",
        Description = "Maximum distance for resource notifications.",
        Icon = "radius",
        Min = 250,
        Max = 8000,
        Default = 2500,
        Suffix = " studs",
        Callback = function(value) Config.SeaResourceAlertDistance = value end
    })
    section:AddButton("SeaOps Resource Report", {
        Title = "Resource report",
        Description = "Lists recognized objects and their distance.",
        Icon = "file-text",
        ButtonTitle = "Report",
        Callback = function()
            GodLib:NotifyInfo("Sea Resources", seaOpGetResourceReport(), 10)
        end
    })
end

local function seaOpBuildSystemUI()
    local section = OperationsTab:AddSection("System Controls")
    section:AddToggle("SeaOps Master", {
        Title = "Sea Operations master switch",
        Description = "Enables or disables all Sea Operations monitoring and assists.",
        Icon = "power",
        Default = true,
        Callback = seaOpSetEnabled
    })
    section:AddToggle("SeaOps Third Sea Guard", {
        Title = "Require Third Sea",
        Description = "Prevents Sea Operations from running outside the Third Sea.",
        Icon = "shield-check",
        Default = true,
        Callback = function(value) Config.SeaOperationRequireThirdSea = value end
    })
    section:AddToggle("SeaOps Stop On Death", {
        Title = "Stop on death",
        Description = "Stops movement automation when the character dies.",
        Icon = "heart-crack",
        Default = true,
        Callback = function(value) Config.SeaOperationStopOnDeath = value end
    })
    section:AddToggle("SeaOps Debug", {
        Title = "Debug logging",
        Description = "Prints Sea Operations diagnostics to the executor output.",
        Icon = "terminal",
        Default = false,
        Callback = function(value) Config.SeaOperationDebug = value end
    })
    section:AddButton("SeaOps Refresh All", {
        Title = "Refresh all systems",
        Description = "Refreshes targets, threats, boat telemetry and resources.",
        Icon = "refresh-cw",
        ButtonTitle = "Refresh",
        Callback = seaOpManualRefresh
    })
    section:AddButton("SeaOps Session Report", {
        Title = "Session statistics",
        Description = "Shows scans, targets, threats, combat actions, recoveries and errors.",
        Icon = "chart-no-axes-column",
        ButtonTitle = "Statistics",
        Callback = function()
            GodLib:NotifyInfo("Sea Operations", seaOpGetSessionReport(), 10)
        end
    })
    section:AddButton("SeaOps Stop All", {
        Title = "Emergency stop",
        Description = "Stops route, approach, combat and resource movement jobs.",
        Icon = "octagon-x",
        ButtonTitle = "STOP",
        Callback = seaOpStopAll
    })
end

seaOpBuildTargetUI()
seaOpBuildCombatUI()
seaOpBuildThreatUI()
seaOpBuildBoatUI()
seaOpBuildRouteUI()
seaOpBuildResourceUI()
seaOpBuildSystemUI()

table.insert(State.Connections, RunService.Heartbeat:Connect(function()
    if not State.Running then return end
    local ok, err = pcall(seaOpUpdate)
    if not ok then seaOpError("Heartbeat", err) end
end))


local function expeditionBuildFrozenUI()
    local section = ExpeditionTab:AddSection("Frozen Dimension")
    section:AddToggle("Expedition Frozen Monitor", {
        Title = "Monitor Frozen Dimension",
        Description = "Detects the world location, Leviathan Gate, Frozen Heart and nearby Leviathan models.",
        Icon = "scan",
        Default = true,
        Callback = function(value) Config.FrozenDimensionMonitor = value end
    })
    section:AddToggle("Expedition Frozen Approach", {
        Title = "Approach Leviathan Gate",
        Description = "Moves your character to the detected gate using the existing movement controller.",
        Icon = "navigation",
        Default = false,
        Callback = function(value)
            Config.FrozenAutoApproach = value
            if not value then expeditionStopJob("ExpeditionFrozenGate") end
        end
    })
    section:AddToggle("Expedition Frozen Open", {
        Title = "Auto open gate",
        Description = "Sends OpenLeviathanGate only after reaching the gate range.",
        Icon = "door-open",
        Default = false,
        Callback = function(value) Config.FrozenAutoOpenGate = value end
    })
    section:AddToggle("Expedition Spy Monitor", {
        Title = "Monitor Leviathan Spy",
        Description = "Reads InfoLeviathan status at a limited interval.",
        Icon = "eye",
        Default = true,
        Callback = function(value) Config.FrozenSpyMonitor = value end
    })
    section:AddSlider("Expedition Spy Interval", {
        Title = "Spy refresh interval",
        Description = "Cooldown between read-only spy status queries.",
        Icon = "timer",
        Min = 15,
        Max = 300,
        Default = 60,
        Suffix = " s",
        Callback = function(value) Config.FrozenSpyInterval = value end
    })
    section:AddSlider("Expedition Gate Distance", {
        Title = "Gate interaction distance",
        Description = "Maximum range before sending the gate request.",
        Icon = "radius",
        Min = 5,
        Max = 40,
        Default = 18,
        Suffix = " studs",
        Callback = function(value) Config.FrozenGateDistance = value end
    })
    section:AddButton("Expedition Buy Spy", {
        Title = "Buy / query Spy",
        Description = "Sends the documented InfoLeviathan stage 2 request once.",
        Icon = "user-search",
        ButtonTitle = "Request",
        Callback = expeditionBuySpy
    })
    section:AddToggle("Expedition Leviathan Segment Assist", {
        Title = "Prioritize active Leviathan segment",
        Description = "Selects the nearest segment reporting HealthEnabled=true; it does not force damage on inactive parts.",
        Icon = "crosshair",
        Default = false,
        Callback = function(value) Config.LeviathanSegmentAssist = value end
    })
    section:AddSlider("Expedition Leviathan Segment Interval", {
        Title = "Segment selection interval",
        Description = "Delay between segment target refreshes.",
        Icon = "timer",
        Min = 1,
        Max = 10,
        Default = 2,
        Suffix = " s",
        Callback = function(value) Config.LeviathanSegmentPickInterval = value end
    })
    section:AddButton("Expedition Leviathan Lock", {
        Title = "Lock Leviathan target",
        Description = "Selects the detected Leviathan as the current Sea Hub target.",
        Icon = "target",
        ButtonTitle = "Lock",
        Callback = expeditionLockLeviathan
    })
    section:AddButton("Expedition Frozen Report", {
        Title = "Frozen Dimension report",
        Description = "Shows gate, heart, spy and Leviathan detection.",
        Icon = "file-text",
        ButtonTitle = "Report",
        Callback = function()
            GodLib:NotifyInfo("Frozen Dimension", expeditionGetFrozenReport(), 8)
        end
    })
    section:AddButton("Expedition Leviathan Parts", {
        Title = "Leviathan parts report",
        Description = "Lists recognized segments, health and HealthEnabled state.",
        Icon = "list",
        ButtonTitle = "Parts",
        Callback = function()
            GodLib:NotifyInfo("Leviathan Parts", expeditionGetLeviathanReport(), 10)
        end
    })
end

local function expeditionBuildKitsuneUI()
    local section = ExpeditionTab:AddSection("Kitsune Island")
    section:AddToggle("Expedition Kitsune Collect", {
        Title = "Auto collect Azure Ember",
        Description = "Navigates to detected Azure Ember objects while Kitsune Island is present.",
        Icon = "flame",
        Default = false,
        Callback = function(value)
            Config.KitsuneAutoCollect = value
            if not value then expeditionStopJob("ExpeditionCollectEmber") end
        end
    })
    section:AddToggle("Expedition Kitsune Shrine", {
        Title = "Auto approach and pray",
        Description = "Approaches the active shrine and invokes the Kitsune statue interaction on cooldown.",
        Icon = "moon",
        Default = false,
        Callback = function(value)
            Config.KitsuneAutoShrine = value
            if not value then expeditionStopJob("ExpeditionKitsuneShrine") end
        end
    })
    section:AddToggle("Expedition Kitsune Trade", {
        Title = "Auto trade Azure Ember",
        Description = "Invokes KitsuneStatuePray only after the configured material threshold is reached.",
        Icon = "gem",
        Default = false,
        Callback = function(value) Config.KitsuneAutoTrade = value end
    })
    section:AddSlider("Expedition Ember Goal", {
        Title = "Azure Ember trade threshold",
        Description = "Minimum inventory count before the statue trade request.",
        Icon = "layers",
        Min = 1,
        Max = 25,
        Default = 20,
        Suffix = " embers",
        Callback = function(value) Config.KitsuneEmberGoal = value end
    })
    section:AddSlider("Expedition Shrine Cooldown", {
        Title = "Shrine action cooldown",
        Description = "Minimum delay between statue requests.",
        Icon = "timer",
        Min = 5,
        Max = 60,
        Default = 12,
        Suffix = " s",
        Callback = function(value) Config.KitsunePrayerCooldown = value end
    })
    section:AddButton("Expedition Kitsune Report", {
        Title = "Kitsune status report",
        Description = "Shows island, shrine, ember objects and inventory count.",
        Icon = "file-text",
        ButtonTitle = "Report",
        Callback = function()
            GodLib:NotifyInfo("Kitsune Expedition", expeditionGetKitsuneReport(), 9)
        end
    })
    section:AddButton("Expedition Kitsune Shrine Move", {
        Title = "Move to active shrine",
        Description = "Starts a one-time navigation job to the shrine part.",
        Icon = "navigation",
        ButtonTitle = "Go",
        Callback = function()
            if not Expedition.KitsuneShrine then
                GodLib:NotifyInfo("Kitsune", "Active shrine part not found.", 4)
                return
            end
            expeditionStartMove("ExpeditionKitsuneShrine", function()
                return expeditionFindKitsuneShrine(expeditionFindKitsuneIsland())
            end, 8)
        end
    })
end

local function expeditionBuildPrehistoricUI()
    local section = ExpeditionTab:AddSection("Prehistoric Island")
    section:AddToggle("Expedition Prehistoric Monitor", {
        Title = "Monitor Prehistoric Island",
        Description = "Detects the island, Dragon Egg prompt and Dinosaur Bones.",
        Icon = "volcano",
        Default = true,
        Callback = function(value) Config.PrehistoricMonitor = value end
    })
    section:AddToggle("Expedition Prehistoric Egg", {
        Title = "Auto collect Dragon Egg",
        Description = "Navigates to the visible Dragon Egg and activates its enabled proximity prompt.",
        Icon = "egg",
        Default = false,
        Callback = function(value)
            Config.PrehistoricAutoEgg = value
            if not value then expeditionStopJob("ExpeditionDragonEgg") end
        end
    })
    section:AddToggle("Expedition Prehistoric Bones", {
        Title = "Auto collect Dinosaur Bones",
        Description = "Navigates to visible DinoBone objects on the Prehistoric Island.",
        Icon = "bone",
        Default = false,
        Callback = function(value)
            Config.PrehistoricAutoBones = value
            if not value then expeditionStopJob("ExpeditionDinosaurBone") end
        end
    })
    section:AddSlider("Expedition Prompt Distance", {
        Title = "Prompt interaction distance",
        Description = "Range used before activating a Dragon Egg prompt.",
        Icon = "radius",
        Min = 5,
        Max = 30,
        Default = 12,
        Suffix = " studs",
        Callback = function(value) Config.PrehistoricPromptDistance = value end
    })
    section:AddSlider("Expedition Prehistoric PressureMax", {
        Title = "Pressure priority threshold",
        Description = "Close vents immediately when pressure reaches this percentage and the relic remains healthy.",
        Icon = "gauge",
        Min = 20,
        Max = 100,
        Default = 70,
        Suffix = "%",
        Callback = function(value) Config.PrehistoricPressureMax = value end
    })
    section:AddSlider("Expedition Prehistoric RelicMin", {
        Title = "Relic minimum health",
        Description = "Pressure threshold only takes priority while the relic is at or above this percentage.",
        Icon = "heart",
        Min = 20,
        Max = 100,
        Default = 90,
        Suffix = "%",
        Callback = function(value) Config.PrehistoricRelicMin = value end
    })
    section:AddToggle("Expedition Prehistoric VentCombat", {
        Title = "Auto close volcano vents",
        Description = "Requires Sea Event Engine autopilot. Moves to live vents, aims the selected weapon and cycles configured skills or supported gun M1 until the vent closes.",
        Icon = "flame",
        Default = false,
        Callback = function(value) Config.PrehistoricAutoCloseVents = value end
    })
    section:AddDropdown("Expedition Prehistoric VentWeapon", {
        Title = "Vent weapon category",
        Description = "Weapon category used for vent skills. Skull Guitar, Bazooka and Cannon can also use M1.",
        Icon = "crosshair",
        Values = {"Gun", "Blox Fruit", "Sword", "Melee"},
        Default = "Gun",
        Callback = function(value) Config.PrehistoricVentWeaponCategory = value end
    })
    section:AddToggle("Expedition Prehistoric VentM1", {
        Title = "Gun M1 fallback",
        Description = "Uses supported gun M1 when vent skills are unavailable.",
        Icon = "target",
        Default = true,
        Callback = function(value) Config.PrehistoricVentM1Fallback = value end
    })
    section:AddToggle("Expedition Prehistoric GolemContainment", {
        Title = "Keep Golems away from relic",
        Description = "Requires Sea Event Engine autopilot. Holds non-target Lava Golems in a safe ring away from the relic while the event is active. Restores their movement when disabled.",
        Icon = "shield",
        Default = false,
        Callback = function(value) Config.PrehistoricGolemContainment = value end
    })
    section:AddSlider("Expedition Prehistoric GolemDistance", {
        Title = "Golem containment distance",
        Description = "Distance of the holding ring from the relic, away from the volcano.",
        Icon = "radius",
        Min = 20,
        Max = 100,
        Default = 45,
        Suffix = " studs",
        Callback = function(value) Config.PrehistoricGolemContainmentDistance = value end
    })
    section:AddToggle("Expedition Prehistoric GolemCombat", {
        Title = "Auto combat Lava Golems",
        Description = "Adds living Lava Golems to Sea Event Engine targeting while the Prehistoric event is active. Uses M1 only and requires Sea Event Engine autopilot.",
        Icon = "swords",
        Default = false,
        Callback = function(value) Config.PrehistoricAutoGolemCombat = value end
    })
    section:AddDropdown("Expedition Prehistoric GolemWeapon", {
        Title = "Lava Golem M1 weapon",
        Description = "Preferred carried weapon for Lava Golem M1. Falls back to the configured melee weapon if unavailable.",
        Icon = "swords",
        Values = {"Cursed Dual Katana", "Hallow Scythe", "Any"},
        Default = "Cursed Dual Katana",
        Callback = function(value) Config.PrehistoricGolemWeaponName = value end
    })
    section:AddToggle("Expedition Kitsune AutoSearch", {
        Title = "Search for Kitsune Island by boat",
        Description = "Sets the Sea Event Engine route to Level 6 and searches until Kitsune Island is streamed. Requires Sea Event Engine autopilot and boat access.",
        Icon = "ship",
        Default = false,
        Callback = function(value)
            if value then
                Expedition.PreviousSeaZone = Expedition.PreviousSeaZone or Config.SeaEventEngineZone
                Config.ExpeditionAutoSearchPrehistoric = false
                Config.ExpeditionAutoSearchKitsune = true
                Config.SeaEventEngineZone = "Level 6"
            else
                Config.ExpeditionAutoSearchKitsune = false
                if not Config.ExpeditionAutoSearchPrehistoric and Expedition.PreviousSeaZone then
                    Config.SeaEventEngineZone = Expedition.PreviousSeaZone
                    Expedition.PreviousSeaZone = nil
                end
            end
        end
    })
    section:AddToggle("Expedition Prehistoric AutoSearch", {
        Title = "Search for Prehistoric Island by boat",
        Description = "Sets the Sea Event Engine route to Level 6 and searches until the island is streamed. Requires Sea Event Engine autopilot and boat access.",
        Icon = "ship",
        Default = false,
        Callback = function(value)
            if value then
                Expedition.PreviousSeaZone = Expedition.PreviousSeaZone or Config.SeaEventEngineZone
                Config.ExpeditionAutoSearchKitsune = false
                Config.ExpeditionAutoSearchPrehistoric = true
                Config.SeaEventEngineZone = "Level 6"
            else
                Config.ExpeditionAutoSearchPrehistoric = false
                if not Config.ExpeditionAutoSearchKitsune and Expedition.PreviousSeaZone then
                    Config.SeaEventEngineZone = Expedition.PreviousSeaZone
                    Expedition.PreviousSeaZone = nil
                end
            end
        end
    })
    section:AddToggle("Expedition Prehistoric AutoStart", {
        Title = "Auto start relic event",
        Description = "Approaches the relic activation prompt and starts the event when it is in range.",
        Icon = "play",
        Default = false,
        Callback = function(value)
            Config.ExpeditionAutoStartPrehistoric = value
            if not value then expeditionStopJob("ExpeditionPrehistoricRelic") end
        end
    })
    section:AddSlider("Expedition Prehistoric StartDistance", {
        Title = "Relic activation distance",
        Description = "Maximum distance before the activation prompt is pressed.",
        Icon = "radius",
        Min = 5,
        Max = 30,
        Default = 14,
        Suffix = " studs",
        Callback = function(value) Config.ExpeditionPrehistoricStartDistance = value end
    })
    section:AddToggle("Expedition Loot Verification", {
        Title = "Verify pickups in inventory",
        Description = "Counts Azure Ember, Dragon Egg and Dinosaur Bones only after the inventory count increases.",
        Icon = "shield-check",
        Default = true,
        Callback = function(value) Config.ExpeditionVerifyLoot = value end
    })
    section:AddButton("Expedition Prehistoric Event Report", {
        Title = "Prehistoric event phases",
        Description = "Shows relic state, live vents, Lava Golems and the current event phase.",
        Icon = "activity",
        ButtonTitle = "Phases",
        Callback = function()
            GodLib:NotifyInfo("Prehistoric Event", expeditionGetPrehistoricEventReport(), 10)
        end
    })
    section:AddButton("Expedition Loot Audit Report", {
        Title = "Inventory pickup verification",
        Description = "Shows confirmed, pending and unconfirmed material pickups.",
        Icon = "package-check",
        ButtonTitle = "Audit",
        Callback = function()
            GodLib:NotifyInfo("Loot Verification", expeditionGetLootAuditReport(), 10)
        end
    })
    section:AddButton("Expedition Prehistoric Report", {
        Title = "Prehistoric status report",
        Description = "Shows island, participant attribute, egg prompt, bones and event phases.",
        Icon = "file-text",
        ButtonTitle = "Report",
        Callback = function()
            GodLib:NotifyInfo("Prehistoric Island", expeditionGetPrehistoricReport(), 8)
        end
    })
    section:AddButton("Expedition Prehistoric Egg Move", {
        Title = "Navigate to Dragon Egg",
        Description = "Starts a one-time navigation job to the current egg prompt.",
        Icon = "navigation",
        ButtonTitle = "Go",
        Callback = function()
            expeditionStartMove("ExpeditionDragonEgg", function()
                local prompt = expeditionFindDragonEggPrompt(expeditionFindPrehistoricIsland())
                if not prompt then return nil end
                local parent = prompt.Parent
                while parent and not parent:IsA("BasePart") do parent = parent.Parent end
                return parent
            end, 5)
        end
    })
end


local function expeditionBuildCIAEventUI()
    local section = OperationsTab:AddSection("CIA Event Engine / Crew Command")
    section:AddToggle("CIA Event Engine Master", {
        Title = "CIA Event Engine",
        Description = "Unifies event focus, phase, boat telemetry, crew roster and combat profile diagnostics.",
        Icon = "cpu",
        Default = true,
        Callback = function(value)
            CIAEventEngine:SetEnabled(value)
        end
    })
    section:AddToggle("CIA Event Auto Profile", {
        Title = "Recommend event combat profile",
        Description = "Reads the existing event profile and displays its preferred weapon and skill set.",
        Icon = "crosshair",
        Default = true,
        Callback = function(value) Config.CIAEventEngineAutoProfile = value end
    })
    section:AddSlider("CIA Event Scan Interval", {
        Title = "Command scan interval",
        Description = "Controls the unified event and crew monitor refresh rate.",
        Icon = "timer",
        Min = 0.5,
        Max = 5,
        Default = 1.25,
        Suffix = " s",
        Callback = function(value) Config.CIAEventEngineInterval = value end
    })
    section:AddSlider("CIA Event Crew Radius", {
        Title = "Nearby player radius",
        Description = "Range used to count nearby active players. Actual Crew membership is not inferred.",
        Icon = "users",
        Min = 500,
        Max = 10000,
        Default = 3500,
        Suffix = " studs",
        Callback = function(value) Config.CIAEventEngineCrewRadius = value end
    })
    section:AddSlider("CIA Event Minimum Crew", {
        Title = "Minimum nearby players",
        Description = "Readiness threshold only; nearby players are not assumed to be Crew members.",
        Icon = "user-check",
        Min = 1,
        Max = 10,
        Default = 1,
        Callback = function(value) Config.CIAEventEngineMinCrew = value end
    })
    section:AddSlider("CIA Event Boat Warning", {
        Title = "Boat health warning threshold",
        Description = "Percentage used by the command report to flag a damaged boat.",
        Icon = "shield-alert",
        Min = 10,
        Max = 90,
        Default = 35,
        Suffix = "%",
        Callback = function(value) Config.CIAEventEngineBoatWarning = value end
    })
    section:AddButton("CIA Unified Intelligence", {
        Title = "Full sea intelligence report",
        Description = "Combines CIA event analysis, Sea Event Engine telemetry, Leviathan hunt, crew readiness and expedition progress.",
        Icon = "file-chart-line",
        ButtonTitle = "Full report",
        Callback = function()
            CIAEventEngine:Scan(true)
            GodLib:NotifyInfo("CIA Unified Intelligence", CIAEventEngine:GetUnifiedReport(), 12)
        end
    })
    section:AddButton("CIA Event Full Report", {
        Title = "Unified event and boat report",
        Description = "Shows event focus, phase, boat condition, crew count and recommended combat profile.",
        Icon = "file-text",
        ButtonTitle = "Report",
        Callback = function()
            CIAEventEngine:Scan(true)
            GodLib:NotifyInfo("CIA Event Engine", CIAEventEngine:GetReport(), 12)
        end
    })
    section:AddButton("CIA Event Crew Report", {
        Title = "Crew roster report",
        Description = "Lists active nearby players, same-team status and health; does not claim Crew membership.",
        Icon = "users",
        ButtonTitle = "Crew",
        Callback = function()
            CIAEventEngine:Scan(true)
            GodLib:NotifyInfo("Crew Command", CIAEventEngine:GetCrewReport(), 12)
        end
    })
    section:AddButton("CIA Beast Intelligence Report", {
        Title = "Sea Beast phase and health report",
        Description = "Lists detected Sea Beasts, surface/submerged state, health, distance and phase director state.",
        Icon = "waves",
        ButtonTitle = "Beast report",
        Callback = function()
            CIAEventEngine:Scan(true)
            GodLib:NotifyInfo("CIA Beast Intelligence", CIAEventEngine:GetSeaBeastReport(), 12)
        end
    })
    section:AddButton("CIA Event History", {
        Title = "Engine event history",
        Description = "Shows recent event, boat and crew state changes.",
        Icon = "history",
        ButtonTitle = "History",
        Callback = function()
            local lines = {}
            for i = math.max(1, #CIAEventEngine.History - 14), #CIAEventEngine.History do
                local item = CIAEventEngine.History[i]
                table.insert(lines, os.date("%H:%M:%S", item.Time) .. " | " .. item.Kind .. " | " .. item.Detail)
            end
            GodLib:NotifyInfo("CIA Event History", #lines > 0 and table.concat(lines, "\n") or "No events recorded.", 12)
        end
    })
end

local function expeditionBuildWorldUI()
    local section = ExpeditionTab:AddSection("World Monitor")
    section:AddToggle("Expedition Global Enable", {
        Title = "Expedition systems",
        Description = "Master switch for world scanning and expedition automation.",
        Icon = "power",
        Default = true,
        Callback = expeditionSetEnabled
    })
    section:AddToggle("Expedition Island Alerts", {
        Title = "Island discovery alerts",
        Description = "Notifies when Frozen, Kitsune, Prehistoric or Mirage islands appear.",
        Icon = "bell",
        Default = true,
        Callback = function(value) Config.ExpeditionIslandAlerts = value end
    })
    section:AddToggle("Expedition Event History", {
        Title = "Expedition event history",
        Description = "Stores recent island, spy, prompt and resource events in memory.",
        Icon = "history",
        Default = true,
        Callback = function(value) Config.ExpeditionEventLog = value end
    })
    section:AddSlider("Expedition Refresh", {
        Title = "World scan interval",
        Description = "Controls how often the expedition monitor updates.",
        Icon = "refresh-cw",
        Min = 0.25,
        Max = 3,
        Default = 0.75,
        Suffix = " s",
        Callback = function(value) Config.ExpeditionRefresh = value end
    })
    section:AddToggle("Expedition Third Sea Guard", {
        Title = "Require Third Sea",
        Description = "Prevents sea-event automation from running outside the Third Sea.",
        Icon = "shield-check",
        Default = true,
        Callback = function(value) Config.ExpeditionRequireThirdSea = value end
    })
    section:AddToggle("Expedition Prompt Actions", {
        Title = "Allow proximity prompt actions",
        Description = "Enables client-side InputHoldBegin/InputHoldEnd for detected prompts.",
        Icon = "mouse-pointer-click",
        Default = true,
        Callback = function(value) Config.ExpeditionPromptActions = value end
    })
    section:AddButton("Expedition Manual Refresh", {
        Title = "Refresh world data",
        Description = "Scans island markers, resources, prehistoric loot and Spy status.",
        Icon = "refresh-cw",
        ButtonTitle = "Refresh",
        Callback = expeditionForceRefresh
    })
    section:AddButton("Expedition World Status", {
        Title = "World status",
        Description = "Shows sea, boat, target and island detection.",
        Icon = "activity",
        ButtonTitle = "Status",
        Callback = function()
            GodLib:NotifyInfo("Expedition Status", expeditionGetStatusReport(), 9)
        end
    })
    section:AddButton("Expedition Event History Report", {
        Title = "Recent expedition events",
        Description = "Displays the latest island and expedition activity.",
        Icon = "clipboard-list",
        ButtonTitle = "History",
        Callback = function()
            GodLib:NotifyInfo("Expedition History", expeditionGetEventLogReport(), 10)
        end
    })
    section:AddButton("Expedition Counters", {
        Title = "Expedition counters",
        Description = "Shows the number of scans, prompts and successful actions.",
        Icon = "chart-no-axes-column",
        ButtonTitle = "Counters",
        Callback = function()
            GodLib:NotifyInfo("Expedition Counters", expeditionGetCountersReport(), 10)
        end
    })
    section:AddButton("Expedition Stop All", {
        Title = "Stop all expedition automation",
        Description = "Stops movement jobs and disables expedition action toggles.",
        Icon = "square",
        ButtonTitle = "Stop",
        Callback = expeditionStopAll
    })
end

expeditionBuildFrozenUI()
expeditionBuildLeviathanHuntUI()
expeditionBuildLeviathanReadinessUI()
expeditionBuildKitsuneUI()
expeditionBuildPrehistoricUI()
expeditionBuildCIAEventUI()
expeditionBuildWorldUI()

table.insert(State.Connections, RunService.Heartbeat:Connect(function()
    if not State.Running then return end
    local ok, err = pcall(expeditionUpdate)
    if not ok then expeditionError("Heartbeat update", err) end
end))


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
        Core.Alive = false
        Core:StopMovement()
        SeaNavigation:CancelAll("Sea Hub unloading")
        SeaEventPhaseDirector:SetEnabled(false)
        LeviathanHunt:SetEnabled(false)
        LeviathanReadiness:SetEnabled(false)
        CIAEventEngine:SetEnabled(false)
        stopSeaEventPilot()
        for name in pairs(Core.Jobs) do Core:StopJob(name) end
        for _, connection in ipairs(Core.Connections) do
            pcall(function() connection:Disconnect() end)
        end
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
    if boatStatus and os.clock() - (State.LastBoatRefresh or 0) >= 2 then
        State.LastBoatRefresh = os.clock()
        local boat, seat, health = refreshBoatStatus()
        boatStatus.Text = boat and string.format("Barco: %s | Assento: %s | HP: %s", boat.Name,
            seat and "OK" or "Não encontrado", health and tostring(math.floor(health)) or "N/D") or "Barco: não encontrado"
    end
end))

SEA_HUB_DEBUG_STAGE = "Finalizando inicialização"
seaHubDebug("Montagem concluída; marcando SeaHubLoaded.")
env.SeaHubLoaded = "SeaHub-2026-12-18"
GodLib:NotifySuccess("Sea Hub", "Carregado com GodLib " .. tostring(GodLib:GetVersion()), 5)
