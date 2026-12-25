local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local running = true
local targets, pool = {}, {}
local MAX_TARGETS = 16

local bones = {
    {"Head", "UpperTorso"}, {"UpperTorso", "LowerTorso"},
    {"UpperTorso", "LeftUpperArm"}, {"UpperTorso", "RightUpperArm"},
    {"LowerTorso", "LeftUpperLeg"}, {"LowerTorso", "RightUpperLeg"},
    {"LeftUpperArm", "LeftLowerArm"}, {"RightUpperArm", "RightLowerArm"},
    {"LeftUpperLeg", "LeftLowerLeg"}, {"RightUpperLeg", "RightLowerLeg"},
    {"LeftLowerArm", "LeftHand"}, {"RightLowerArm", "RightHand"},
    {"LeftLowerLeg", "LeftFoot"}, {"RightLowerLeg", "RightFoot"},
}

local alias = {
    UpperTorso = "Torso", LowerTorso = "Torso",
    LeftUpperArm = "Left Arm", LeftLowerArm = "Left Arm", LeftHand = "Left Arm",
    RightUpperArm = "Right Arm", RightLowerArm = "Right Arm", RightHand = "Right Arm",
    LeftUpperLeg = "Left Leg", LeftLowerLeg = "Left Leg", LeftFoot = "Left Leg",
    RightUpperLeg = "Right Leg", RightLowerLeg = "Right Leg", RightFoot = "Right Leg",
}

local function findPart(model, name)
    return model:FindFirstChild(name) or (alias[name] and model:FindFirstChild(alias[name]))
end

local function isCharacter(model)
    return model.ClassName == "Model"
        and model:FindFirstChild("Humanoid")
        and model:FindFirstChild("HumanoidRootPart")
        and model:FindFirstChild("Head")
end

local function getWeaponName(model)
    local tool = model:FindFirstChildOfClass("Tool")
    if tool then return tool.Name end
    local equipped = model:GetAttribute("EquippedWeapon")
    if type(equipped) == "string" then return equipped end
    return ""
end

local function addTarget(model, list)
    if #list >= MAX_TARGETS or not isCharacter(model) then return end
    local item = {
        model = model,
        head = model:FindFirstChild("Head"),
        root = model:FindFirstChild("HumanoidRootPart"),
        leftFoot = findPart(model, "LeftFoot"),
        rightFoot = findPart(model, "RightFoot"),
        weapon = getWeaponName(model),
        links = {},
    }
    for _, pair in ipairs(bones) do
        item.links[#item.links + 1] = {findPart(model, pair[1]), findPart(model, pair[2])}
    end
    list[#list + 1] = item
end

local function collectTargets()
    local list = {}
    local function isRandomContainer(name)
        if type(name) ~= "string" or #name ~= 32 then return false end
        return string.match(string.lower(name), "^[0-9a-f]+$") ~= nil
    end

    local function scanContainer(container)
        for _, a in ipairs(container:GetChildren()) do
            if isCharacter(a) then
                addTarget(a, list)
            elseif a.ClassName == "Folder" or a.ClassName == "Model" then
                for _, b in ipairs(a:GetChildren()) do
                    if isCharacter(b) then
                        addTarget(b, list)
                    elseif b.ClassName == "Folder" or b.ClassName == "Model" then
                        for _, c in ipairs(b:GetChildren()) do
                            if isCharacter(c) then addTarget(c, list) end
                        end
                    end
                end
            end
        end
    end

    -- Find the game's randomized player container by shape, not by its exact name.
    -- The active container is a top-level 32-character hexadecimal folder.
    for _, child in ipairs(workspace:GetChildren()) do
        if child.ClassName == "Folder" and isRandomContainer(child.Name) then
            scanContainer(child)
            if #list >= MAX_TARGETS then break end
        end
    end

    -- Keep ordinary Player characters as a fallback for other sessions.
    if #list == 0 then
        for _, player in ipairs(Players:GetPlayers()) do
            if player ~= Players.LocalPlayer and player.Character then
                addTarget(player.Character, list)
            end
        end
    end
    return list
end

local function drawingSet(index)
    if pool[index] then return pool[index] end
    local set = {lines = {}, corners = {}, active = false, dot = Drawing.new("Circle"), weapon = Drawing.new("Text")}
    for i = 1, #bones do
        local line = Drawing.new("Line")
        line.Thickness, line.Color, line.Visible = 1, Color3.fromRGB(255, 255, 255), false
        set.lines[i] = line
    end
    for i = 1, 8 do
        local line = Drawing.new("Line")
        line.Thickness, line.Color, line.Visible = 1, Color3.fromRGB(255, 255, 255), false
        set.corners[i] = line
    end
    set.dot.Filled, set.dot.NumSides, set.dot.Radius = true, 16, 3
    set.dot.Color, set.dot.Visible = Color3.fromRGB(255, 255, 255), false
    set.weapon.Size, set.weapon.Color = 13, Color3.fromRGB(255, 220, 140)
    set.weapon.Center, set.weapon.Outline, set.weapon.Visible = true, true, false
    pool[index] = set
    return set
end

local function hide(set)
    if not set.active then return end
    set.active = false
    set.dot.Visible = false
    for _, line in ipairs(set.lines) do line.Visible = false end
    for _, line in ipairs(set.corners) do line.Visible = false end
    set.weapon.Visible = false
end

task.spawn(function()
    while running do
        targets = collectTargets()
        task.wait(0.5)
    end
end)

local function predictedPosition(part, velocity, lead)
    return part.Position + velocity * lead
end

local renderAccumulator = 0
local connection = RunService.RenderStepped:Connect(function(deltaTime)
    renderAccumulator = renderAccumulator + (deltaTime or 0)
    if renderAccumulator < (1 / 60) then return end
    renderAccumulator = 0
    local localCharacter = Players.LocalPlayer and Players.LocalPlayer.Character
    local lead = math.min(math.max(deltaTime or (1 / 60), 0), 1 / 30) * 1.25
    local visibleCount = 0
    for _, target in ipairs(targets) do
        if target.model ~= localCharacter then
            local velocity = target.root.Velocity or Vector3.new(0, 0, 0)
            local headPosition = predictedPosition(target.head, velocity, lead)
            local rootPosition = predictedPosition(target.root, velocity, lead)
            local topWorld = headPosition + Vector3.new(0, target.head.Size.Y * 0.5, 0)
            local bottomY = rootPosition.Y - target.root.Size.Y * 0.5
            local leftFoot, rightFoot = target.leftFoot, target.rightFoot
            if leftFoot then
                local footPosition = predictedPosition(leftFoot, velocity, lead)
                bottomY = math.min(bottomY, footPosition.Y - leftFoot.Size.Y * 0.5)
            end
            if rightFoot then
                local footPosition = predictedPosition(rightFoot, velocity, lead)
                bottomY = math.min(bottomY, footPosition.Y - rightFoot.Size.Y * 0.5)
            end
            local top, topVisible = WorldToScreen(topWorld)
            local bottom, rootVisible = WorldToScreen(Vector3.new(rootPosition.X, bottomY, rootPosition.Z))
            if topVisible and rootVisible then
                visibleCount = visibleCount + 1
                local set = drawingSet(visibleCount)
                set.active = true
                set.dot.Position, set.dot.Visible = top, true

                local height = math.max(12, math.abs(bottom.Y - top.Y))
                local width = math.max(10, height * 0.52)
                local left, right = top.X - width * 0.5, top.X + width * 0.5
                local topY, bottomY = math.min(top.Y, bottom.Y), math.max(top.Y, bottom.Y)
                local corner = math.min(width * 0.35, height * 0.2)
                set.corners[1].From, set.corners[1].To = Vector2.new(left, topY), Vector2.new(left + corner, topY)
                set.corners[2].From, set.corners[2].To = Vector2.new(left, topY), Vector2.new(left, topY + corner)
                set.corners[3].From, set.corners[3].To = Vector2.new(right, topY), Vector2.new(right - corner, topY)
                set.corners[4].From, set.corners[4].To = Vector2.new(right, topY), Vector2.new(right, topY + corner)
                set.corners[5].From, set.corners[5].To = Vector2.new(left, bottomY), Vector2.new(left + corner, bottomY)
                set.corners[6].From, set.corners[6].To = Vector2.new(left, bottomY), Vector2.new(left, bottomY - corner)
                set.corners[7].From, set.corners[7].To = Vector2.new(right, bottomY), Vector2.new(right - corner, bottomY)
                set.corners[8].From, set.corners[8].To = Vector2.new(right, bottomY), Vector2.new(right, bottomY - corner)
                for i = 1, 8 do set.corners[i].Visible = true end

                set.weapon.Text = target.weapon
                set.weapon.Position = Vector2.new(top.X, topY - 18)
                set.weapon.Visible = target.weapon ~= ""

                for index, link in ipairs(target.links) do
                    local first, second, line = link[1], link[2], set.lines[index]
                    if first and second then
                        local p1, v1 = WorldToScreen(predictedPosition(first, velocity, lead))
                        local p2, v2 = WorldToScreen(predictedPosition(second, velocity, lead))
                        if v1 and v2 then line.From, line.To, line.Visible = p1, p2, true else line.Visible = false end
                    else
                        line.Visible = false
                    end
                end
            end
        end
    end
    for index = visibleCount + 1, #pool do hide(pool[index]) end
end)

local function stop()
    running = false
    pcall(function() connection:Disconnect() end)
    for _, set in ipairs(pool) do
        pcall(function() set.dot:Remove() end)
        for _, line in ipairs(set.lines) do pcall(function() line:Remove() end) end
        for _, line in ipairs(set.corners) do pcall(function() line:Remove() end) end
        pcall(function() set.weapon:Remove() end)
    end
end

