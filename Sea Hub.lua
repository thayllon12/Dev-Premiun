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
    local pressed = pcall(function() input:SendKeyEvent(true, keyCode, false, game) end)
    if not pressed then return false, "Skill input blocked" end
    task.wait(0.07)
    pcall(function() input:SendKeyEvent(false, keyCode, false, game) end)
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
Core:StartTerrorsharkWarningMonitor()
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

GodLib:NotifySuccess("Sea Hub", "Carregado com GodLib " .. tostring(GodLib:GetVersion()), 5)
