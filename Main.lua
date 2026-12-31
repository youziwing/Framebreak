local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local function rgb(r, g, b) return Color3.fromRGB(r, g, b) end

local cfg = {
    esp = true, hideDead = true, espDistance = 3000,
    box = true, boxStyle = "Corners", skeleton = true, distance = true,
    tracer = false, tracerOrigin = "Bottom",
    textSize = 13, font = "System", boxThickness = 1, skeletonThickness = 1,
    tracerThickness = 1, boxWidth = 52,
    cBox = rgb(255, 60, 60), cSkel = rgb(255, 255, 255), cDist = rgb(170, 200, 255),
    cTracer = rgb(255, 60, 60), cTarget = rgb(255, 210, 60),
    aimEnabled = true, aimDebug = false, aimHoldRmb = true,
    aimMode = "Hold", aimInput = "Right click", aimKey = 0x02, aimSmooth = 25,
    aimSens = 1.0, aimSticky = true, aimHighlight = true, aimSnapline = false,
    aimDistance = 1500, aimBone = "Head", aimPriority = "Crosshair", aimVisible = true,
    fovShow = true, fov = 150, fovThickness = 1, cFov = rgb(125, 185, 255),
    triggerEnabled = false, triggerDelay = 0, triggerFilter = false, triggerWeapons = {"Shotgun"},
    triggerRepeat = false, triggerInterval = 250,
    macrosEnabled = false, dragEdit = true, dragKey = 0x5A, editKey = 0x47, confirmEdit = false,
    quickMode = "Off", quickKey = 0x48, autoPullout = true, checkEditTile = false,
    pickaxeEditKey = 0x4A, shotgunEditKey = 0x4B, equipAfter = "Shotgun",
    pickaxeKey = 0x46, shotgunKey = 0x32, selectDelay = 35, equipDelay = 65,
    tileHold = 35, editGap = 75,
}

local MAX_STEP = 200

local styleVer = 0
local function bump() styleVer = styleVer + 1 end

local running = true
local shown, texts = {}, {}

local function show(o, v)
    if shown[o] ~= v then
        shown[o] = v
        o.Visible = v
    end
end

local function setText(o, s)
    if texts[o] ~= s then
        texts[o] = s
        o.Text = s
    end
end

local function trunc(n)
    if n >= 0 then return math.floor(n) end
    return math.ceil(n)
end

local function keyDown(vk)
    if type(vk) ~= "number" then return false end
    if vk == 0x01 then return ismouse1pressed and ismouse1pressed() or false end
    if vk == 0x02 and ismouse2pressed then return ismouse2pressed() or false end
    if iskeypressed then return iskeypressed(vk) end
    return false
end

local PART_NAMES = {
    "Head", "UpperTorso", "LowerTorso",
    "LeftUpperArm", "RightUpperArm", "LeftLowerArm", "RightLowerArm", "LeftHand", "RightHand",
    "LeftUpperLeg", "RightUpperLeg", "LeftLowerLeg", "RightLowerLeg", "LeftFoot", "RightFoot",
}
local PART_COUNT = #PART_NAMES
local partIndex = {}
for i, n in ipairs(PART_NAMES) do partIndex[n] = i end

local BONE_NAMES = {
    {"Head", "UpperTorso"}, {"UpperTorso", "LowerTorso"},
    {"UpperTorso", "LeftUpperArm"}, {"UpperTorso", "RightUpperArm"},
    {"LowerTorso", "LeftUpperLeg"}, {"LowerTorso", "RightUpperLeg"},
    {"LeftUpperArm", "LeftLowerArm"}, {"RightUpperArm", "RightLowerArm"},
    {"LeftUpperLeg", "LeftLowerLeg"}, {"RightUpperLeg", "RightLowerLeg"},
    {"LeftLowerArm", "LeftHand"}, {"RightLowerArm", "RightHand"},
    {"LeftLowerLeg", "LeftFoot"}, {"RightLowerLeg", "RightFoot"},
}
local BONES = {}
for i, p in ipairs(BONE_NAMES) do BONES[i] = {partIndex[p[1]], partIndex[p[2]]} end
local BONE_COUNT = #BONES
local LEFT_FOOT, RIGHT_FOOT = partIndex.LeftFoot, partIndex.RightFoot

local ALIAS = {
    UpperTorso = "Torso", LowerTorso = "Torso",
    LeftUpperArm = "Left Arm", LeftLowerArm = "Left Arm", LeftHand = "Left Arm",
    RightUpperArm = "Right Arm", RightLowerArm = "Right Arm", RightHand = "Right Arm",
    LeftUpperLeg = "Left Leg", LeftLowerLeg = "Left Leg", LeftFoot = "Left Leg",
    RightUpperLeg = "Right Leg", RightLowerLeg = "Right Leg", RightFoot = "Right Leg",
}

local function findPart(model, name)
    return model:FindFirstChild(name) or (ALIAS[name] and model:FindFirstChild(ALIAS[name]))
end

local function isCharacter(model)
    return model.ClassName == "Model"
        and model:FindFirstChild("Humanoid")
        and model:FindFirstChild("HumanoidRootPart")
        and model:FindFirstChild("Head")
end

local MAX_TARGETS = 32
local SCAN_INTERVAL = 0.5
local targets = {}

local function findCached(model)
    for _, t in ipairs(targets) do
        if not t.isBot and t.model == model then return t end
    end
end

local function makeRig(model, head, root, hum, isBot, practice)
    local parts, partial = {}, false
    local distinct, firstPart = 0, nil
    -- R6 aliases can map several joints to the same part. Keep every bone,
    -- but only project the first occurrence of each part per frame.
    local first, duplicateOf = {}, {}
    for i, n in ipairs(PART_NAMES) do
        local p = i == 1 and head or findPart(model, n)
        parts[i] = p
        if not p then
            partial = true
        elseif first[p] then
            duplicateOf[i] = first[p]
        else
            first[p] = i
            distinct = distinct + 1
            firstPart = firstPart or p
        end
    end
    if isBot then
        -- Arena rigs can lack Humanoid and HumanoidRootPart. Count each
        -- physical part once, even when R6 aliases share a limb.
        if distinct < 6 and not practice then return nil end
        root = root or parts[2] or parts[3] or firstPart
        if not root then return nil end
        head = head or parts[2] or parts[3] or root
    end
    local lf, rf = parts[LEFT_FOOT], parts[RIGHT_FOOT]
    return {
        model = model, head = head, root = root, hum = hum, parts = parts, partial = partial,
        duplicateOf = duplicateOf, isBot = isBot, practice = practice,
        headHalf = head.Size.Y * 0.5, rootHalf = root.Size.Y * 0.5,
        leftFoot = lf, rightFoot = rf,
        lfHalf = lf and lf.Size.Y * 0.5 or 0, rfHalf = rf and rf.Size.Y * 0.5 or 0,
    }
end

local function buildTarget(model)
    local head = model:FindFirstChild("Head")
    local root = model:FindFirstChild("HumanoidRootPart")
    local hum = model:FindFirstChild("Humanoid")
    if not (head and root and hum) then return nil end
    return makeRig(model, head, root, hum, false)
end

local function collectTargets()
    local list, listed = {}, {}

    local function add(model)
        -- Callers check isCharacter. Keep the equality test for different
        -- wrappers that refer to the same model but use different table keys.
        for _, t in ipairs(list) do
            if t.model == model then return end
        end
        local item = findCached(model)
        if not item or item.partial then item = buildTarget(model) end
        if item then
            list[#list + 1] = item
            listed[model] = true
        end
    end

    local function isHexContainer(name)
        if type(name) ~= "string" or #name ~= 32 then return false end
        return string.match(name, "^[0-9a-fA-F]+$") ~= nil
    end

    local function scan(container)
        for _, a in ipairs(container:GetChildren()) do
            if #list >= MAX_TARGETS then return end
            if isCharacter(a) then
                add(a)
            elseif a.ClassName == "Folder" or a.ClassName == "Model" then
                for _, b in ipairs(a:GetChildren()) do
                    if #list >= MAX_TARGETS then return end
                    if isCharacter(b) then
                        add(b)
                    elseif b.ClassName == "Folder" or b.ClassName == "Model" then
                        for _, c in ipairs(b:GetChildren()) do
                            if #list >= MAX_TARGETS then return end
                            if isCharacter(c) then add(c) end
                        end
                    end
                end
            end
        end
    end

    for _, child in ipairs(workspace:GetChildren()) do
        if #list >= MAX_TARGETS then return list end
        if child.ClassName == "Model" then
            if isCharacter(child) then add(child) end
        elseif child.ClassName == "Folder" and isHexContainer(child.Name) then
            scan(child)
        end
    end

    if #list >= MAX_TARGETS then return list end
    local lp = Players.LocalPlayer
    for _, player in ipairs(Players:GetPlayers()) do
        if #list >= MAX_TARGETS then break end
        if player ~= lp then
            local model = player.Character
            if model and not listed[model] and isCharacter(model) then add(model) end
        end
    end

    return list
end

-- Arena bots and the named practice dummy use spare slots after players.
local arenaBots, nextBotScan = {}, 0

local function botEliminated(model)
    return model:GetAttribute("Eliminated") == true
end

local function buildBot(model, cached)
    local practice = string.lower(model.Name) == "practicetarget1"
    if practice and model.ClassName ~= "Model" then
        -- Some practice maps use a single part instead of an avatar.
        if not model:IsA("BasePart") then return nil end
        local half = model.Size.Y * 0.5
        return {model = model, head = model, root = model, parts = {model},
            duplicateOf = {}, isBot = true, practice = true, headHalf = half, rootHalf = half}
    end
    local head = model:FindFirstChild("Head")
    local root = model:FindFirstChild("HumanoidRootPart")
    local hum = model:FindFirstChild("Humanoid")
    if practice and not (head or root) then
        root = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso")
            or model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
    end
    if cached and not cached.partial and cached.head == head and cached.hum == hum
        and cached.root == (root or cached.parts[2]) then
        return cached
    end
    return makeRig(model, head, root, hum, true, practice)
end

local function scanArenaBots()
    local bots = {}
    local arenas = workspace:FindFirstChild("Arenas")
    local previous = {}
    for _, bot in ipairs(arenaBots) do previous[bot.model] = bot end
    local function add(model)
        if not model then return end
        -- A bot may despawn while the arena is being enumerated.
        local ok, bot = pcall(buildBot, model, previous[model])
        if ok and bot then bots[#bots + 1] = bot end
    end
    add(workspace:FindFirstChild("PracticeTarget1"))
    if not arenas then return bots end
    for _, arena in ipairs(arenas:GetChildren()) do
        if string.lower(arena.Name) == "practicetarget1" then
            add(arena)
        else
            for _, model in ipairs(arena:GetChildren()) do
                local name = model.Name
                if string.lower(name) == "practicetarget1"
                    or (model.ClassName == "Model" and string.sub(name, 1, 4) == "BOT ") then
                    add(model)
                    if #bots >= MAX_TARGETS then return bots end
                end
            end
        end
        if #bots >= MAX_TARGETS then return bots end
    end
    return bots
end

local function appendArenaBots(list)
    if #list >= MAX_TARGETS then return end
    local now = tick()
    if now >= nextBotScan then
        arenaBots = scanArenaBots()
        nextBotScan = now + 1
    end
    for _, bot in ipairs(arenaBots) do
        local duplicate = false
        for _, entry in ipairs(list) do
            if entry.model == bot.model then duplicate = true break end
        end
        if not duplicate then
            local ok, eliminated = pcall(botEliminated, bot.model)
            bot.eliminated = ok and eliminated
            list[#list + 1] = bot
            if #list >= MAX_TARGETS then break end
        end
    end
end

local function isDead(t)
    if t.eliminated then return true end
    local hp = t.hum and t.hum.Health
    return type(hp) == "number" and hp <= 0
end

local lastScanErr, lastBotErr
task.spawn(function()
    while running do
        local ok, result = pcall(collectTargets)
        if ok then
            local botOK, err = pcall(appendArenaBots, result)
            if not botOK and tostring(err) ~= lastBotErr then
                lastBotErr = tostring(err)
                print("[Kontra] bot scan error: " .. lastBotErr)
            end
            targets = result
        elseif tostring(result) ~= lastScanErr then
            lastScanErr = tostring(result)
            print("[Kontra] scan error: " .. lastScanErr)
        end
        task.wait(SCAN_INTERVAL)
    end
end)

local pool = {}

local function newLine()
    local l = Drawing.new("Line")
    l.Visible = false
    return l
end

local function newSlot()
    local s = {active = false, styleVer = -1, kind = -1, all = {}}
    s.previousPoints = {}
    s.boxMode = 0
    local function reg(o)
        s.all[#s.all + 1] = o
        shown[o] = false -- Every drawing in the slot starts hidden.
        return o
    end

    s.full = reg(Drawing.new("Square"))
    s.full.Filled, s.full.Visible = false, false
    s.corners = {}
    for i = 1, 8 do s.corners[i] = reg(newLine()) end
    s.bones = {}
    for i = 1, BONE_COUNT do s.bones[i] = reg(newLine()) end
    s.tracer = reg(newLine())
    s.distT = reg(Drawing.new("Text"))
    s.distT.Center, s.distT.Outline, s.distT.Visible = true, true, false
    return s
end

local function getSlot(i)
    local s = pool[i]
    if not s then
        s = newSlot()
        pool[i] = s
    end
    return s
end

local function hideSlot(s)
    if not s.active then return end
    s.active = false
    s.boxMode = 0
    s.skeleton = false
    for _, o in ipairs(s.all) do show(o, false) end
end

local function applyStyle(s, kind)
    local boxC, skelC, trC = cfg.cBox, cfg.cSkel, cfg.cTracer
    if kind == 2 then boxC, skelC, trC = cfg.cTarget, cfg.cTarget, cfg.cTarget end

    -- Any menu control can bump styleVer. Only send the changed properties.
    if s.boxColor ~= boxC then
        s.full.Color = boxC
        for _, l in ipairs(s.corners) do l.Color = boxC end
        s.boxColor = boxC
    end
    if s.boxThickness ~= cfg.boxThickness then
        s.full.Thickness = cfg.boxThickness
        for _, l in ipairs(s.corners) do l.Thickness = cfg.boxThickness end
        s.boxThickness = cfg.boxThickness
    end
    if s.boneColor ~= skelC then
        for _, l in ipairs(s.bones) do l.Color = skelC end
        s.boneColor = skelC
    end
    if s.boneThickness ~= cfg.skeletonThickness then
        for _, l in ipairs(s.bones) do l.Thickness = cfg.skeletonThickness end
        s.boneThickness = cfg.skeletonThickness
    end
    if s.tracerColor ~= trC then
        s.tracer.Color = trC
        s.tracerColor = trC
    end
    if s.tracerThickness ~= cfg.tracerThickness then
        s.tracer.Thickness = cfg.tracerThickness
        s.tracerThickness = cfg.tracerThickness
    end

    local t = s.distT
    if s.textColor ~= cfg.cDist then
        t.Color = cfg.cDist
        s.textColor = cfg.cDist
    end
    if s.font ~= cfg.font or s.textSize ~= cfg.textSize then
        local font = Drawing.Fonts and Drawing.Fonts[cfg.font]
        if font ~= nil then pcall(function() t.Font = font end) end
        pcall(function() t.FontSize = cfg.textSize end)
        pcall(function() t.Size = cfg.textSize end)
        s.font, s.textSize = cfg.font, cfg.textSize
    end

    s.styleVer, s.kind = styleVer, kind
end

local sp, sv, moved, positions = {}, {}, {}, {}
local tracerOrigin, tracerX, tracerY

local function drawESP(vp, camPos, lchar, lockedModel)
    local used = 0
    local boxMode = cfg.box and (cfg.boxStyle == "Full" and 1 or 2) or 0
    if boxMode == 0 and not (cfg.skeleton or cfg.tracer or cfg.distance) then
        for _, s in ipairs(pool) do hideSlot(s) end
        return
    end

    if cfg.tracer then
        local ox, oy = vp.X * 0.5, vp.Y
        if cfg.tracerOrigin == "Center" then oy = vp.Y * 0.5
        elseif cfg.tracerOrigin == "Top" then oy = 0 end
        if ox ~= tracerX or oy ~= tracerY then
            tracerOrigin = Vector2.new(ox, oy)
            tracerX, tracerY = ox, oy
        end
    end

    for _, t in ipairs(targets) do
        if t.model ~= lchar then
            if not cfg.hideDead or not isDead(t) then
                local rootPos = t.root.Position
                local dist = (rootPos - camPos).Magnitude

                if type(dist) == "number" and dist <= cfg.espDistance then
                    local headPos = t.head.Position
                    local top, topVis = WorldToScreen(Vector3.new(headPos.X, headPos.Y + t.headHalf, headPos.Z))
                    local bottom, botVis
                    if topVis then
                        local bottomY = rootPos.Y - t.rootHalf
                        local lf = t.leftFoot and t.leftFoot.Position
                        local rf = t.rightFoot and t.rightFoot.Position
                        if lf then bottomY = math.min(bottomY, lf.Y - t.lfHalf) end
                        if rf then bottomY = math.min(bottomY, rf.Y - t.rfHalf) end
                        positions[1], positions[LEFT_FOOT], positions[RIGHT_FOOT] = headPos, lf, rf
                        bottom, botVis = WorldToScreen(Vector3.new(rootPos.X, bottomY, rootPos.Z))
                    end

                    if botVis then
                        used = used + 1
                        local s = getSlot(used)
                        s.active = true

                        local kind = 0
                        if cfg.aimHighlight and lockedModel and t.model == lockedModel then kind = 2 end
                        if s.styleVer ~= styleVer or s.kind ~= kind then applyStyle(s, kind) end

                        local x, y1, y2 = top.X, top.Y, bottom.Y
                        local topY, botY = math.min(y1, y2), math.max(y1, y2)
                        local modeChanged = s.boxMode ~= boxMode
                        if boxMode ~= 0 and (modeChanged or s.boxX ~= x or s.topY ~= topY
                            or s.botY ~= botY or s.boxWidth ~= cfg.boxWidth) then
                            local height = math.max(12, math.abs(y2 - y1))
                            local width = math.max(10, height * (cfg.boxWidth / 100))
                            local left, right = x - width * 0.5, x + width * 0.5
                            if boxMode == 1 then
                                s.full.Position = Vector2.new(left, topY)
                                s.full.Size = Vector2.new(width, botY - topY)
                            else
                                local c = math.min(width * 0.35, height * 0.2)
                                local k = s.corners
                                local tl, tr = Vector2.new(left, topY), Vector2.new(right, topY)
                                local bl, br = Vector2.new(left, botY), Vector2.new(right, botY)
                                k[1].From, k[1].To = tl, Vector2.new(left + c, topY)
                                k[2].From, k[2].To = tl, Vector2.new(left, topY + c)
                                k[3].From, k[3].To = tr, Vector2.new(right - c, topY)
                                k[4].From, k[4].To = tr, Vector2.new(right, topY + c)
                                k[5].From, k[5].To = bl, Vector2.new(left + c, botY)
                                k[6].From, k[6].To = bl, Vector2.new(left, botY - c)
                                k[7].From, k[7].To = br, Vector2.new(right - c, botY)
                                k[8].From, k[8].To = br, Vector2.new(right, botY - c)
                            end
                            s.boxX, s.topY, s.botY, s.boxWidth = x, topY, botY, cfg.boxWidth
                        end
                        if modeChanged then
                            show(s.full, boxMode == 1)
                            for i = 1, 8 do show(s.corners[i], boxMode == 2) end
                            s.boxMode = boxMode
                        end

                        if cfg.skeleton then
                            local parts, duplicateOf = t.parts, t.duplicateOf
                            -- When the whole rig shifts, write the endpoints directly.
                            -- Otherwise compare individual joints to catch animations.
                            local compare = s.headX == x and s.headY == y1 and s.footY == y2
                            local previous = s.previousPoints
                            for i = 1, PART_COUNT do
                                local src = duplicateOf[i]
                                if src then
                                    sp[i], sv[i] = sp[src], sv[src]
                                elseif parts[i] then
                                    sp[i], sv[i] = WorldToScreen(positions[i] or parts[i].Position)
                                else
                                    sv[i] = false
                                end
                                if compare and sv[i] then
                                    local p, old = sp[i], previous[i]
                                    moved[i] = not old or p.X ~= old.X or p.Y ~= old.Y
                                end
                            end
                            for i = 1, BONE_COUNT do
                                local b, line = BONES[i], s.bones[i]
                                local a, z = b[1], b[2]
                                if sv[a] and sv[z] then
                                    -- A previously hidden line may have missed endpoint changes.
                                    if compare and shown[line] then
                                        if moved[a] then line.From = sp[a] end
                                        if moved[z] then line.To = sp[z] end
                                    else
                                        line.From, line.To = sp[a], sp[z]
                                        show(line, true)
                                    end
                                elseif shown[line] then
                                    show(line, false)
                                end
                            end
                            -- Swap buffers so each slot keeps its own last frame.
                            s.previousPoints, sp = sp, previous
                            s.headX, s.headY, s.footY = x, y1, y2
                            s.skeleton = true
                        elseif s.skeleton then
                            for i = 1, BONE_COUNT do show(s.bones[i], false) end
                            s.skeleton = false
                        end

                        if cfg.tracer then
                            if s.origin ~= tracerOrigin then
                                s.tracer.From = tracerOrigin
                                s.origin = tracerOrigin
                            end
                            if s.traceX ~= x or s.traceY ~= botY then
                                s.tracer.To = Vector2.new(x, botY)
                                s.traceX, s.traceY = x, botY
                            end
                            show(s.tracer, true)
                        else
                            show(s.tracer, false)
                        end

                        if cfg.distance then
                            local meters = math.floor(dist)
                            if s.meters ~= meters then
                                setText(s.distT, meters .. "m")
                                s.meters = meters
                            end
                            if s.labelX ~= x or s.labelY ~= botY then
                                s.distT.Position = Vector2.new(x, botY + 2)
                                s.labelX, s.labelY = x, botY
                            end
                            show(s.distT, true)
                        else
                            show(s.distT, false)
                        end
                    end
                end
            end
        end
    end

    for i = used + 1, #pool do hideSlot(pool[i]) end
end

local fovCircle = Drawing.new("Circle")
fovCircle.Filled, fovCircle.NumSides, fovCircle.Visible = false, 64, false
local snapLine = Drawing.new("Line")
snapLine.Visible = false
local fovVer = -1

local lockModel = nil
local accX, accY = 0, 0
local aimToggled, aimPrevDown = false, false

local function resetAim()
    lockModel = nil
    accX, accY = 0, 0
end

local rmbHeld, rmbPressedAt = false, 0
local RMB_SETTLE = 0.06

local function setRmb(want)
    if want == rmbHeld then return end
    if want then
        if mouse2press then
            pcall(mouse2press)
            rmbHeld = true
            rmbPressedAt = tick()
        end
    else
        if mouse2release then pcall(mouse2release) end
        rmbHeld = false
    end
end

local function aimActive()
    if cfg.aimMode == "Always" then return true end
    local down = keyDown(cfg.aimKey)
    if cfg.aimMode == "Hold" then return down end
    if down and not aimPrevDown then aimToggled = not aimToggled end
    aimPrevDown = down
    return aimToggled
end

local sight = {lastAim = "Ready"}

local function localFilter(character)
    if not RaycastParams or not RaycastParams.new then return nil end
    local params = RaycastParams.new()
    if Enum and Enum.RaycastFilterType then
        params.FilterType = Enum.RaycastFilterType.Exclude
    end
    params.FilterDescendantsInstances = {character}
    return params
end

local function cast(character, origin, direction)
    if sight.character ~= character then
        local ok, params = pcall(localFilter, character)
        sight.params = ok and params or nil
        sight.character = character
    end
    local hit
    if sight.params then hit = workspace:Raycast(origin, direction, sight.params)
    else hit = workspace:Raycast(origin, direction) end
    if hit and hit.Instance and hit.Position then sight.working = true end
    return hit
end

-- In the range, Matcha reports walls and ground but skips the avatar meshes.
-- An empty segment is usable only if the world returned a real hit this frame.
local function worldReady(character)
    if sight.working == nil then
        sight.working = false
        cast(character, sight.camera, Vector3.new(0, -4096, 0))
    end
    return sight.working
end

local function hitBody(rig, part)
    if not part then return false end
    if part == rig.root or part == rig.head then return true end
    for i = 1, PART_COUNT do
        if rig.parts[i] == part then return true end
    end
    return false
end

-- Check the shooter's line as well. A third-person camera can see around cover.
-- Both checks use fresh segments each frame, including on a sticky target.
local function clearFromHead(character, rig, point)
    if not sight.origin then
        local head = character:FindFirstChild("Head")
        if not head then return false, "No local head" end
        sight.origin = head.Position
    end
    local direction = point - sight.origin
    if not (direction.Magnitude > 0) then return false, "Invalid hit point" end
    local hit = cast(character, sight.origin, direction * 1.001)
    if not hit then
        if worldReady(character) then return true end
        return false, "Check Matcha Raycast"
    end
    if not hit.Instance then return false, "Invalid head ray" end
    if not hitBody(rig, hit.Instance) then return false, "Behind cover", hit.Instance end
    return true
end

local function visiblePoint(t, point, camPos, character)
    if not cfg.aimVisible then return true end
    if not character then
        sight.reason = "No local character"
        return false
    end
    local hit = cast(character, camPos, (point - camPos) * 1.001)
    if (hit and not hitBody(t, hit.Instance)) or (not hit and not worldReady(character)) then
        sight.reason = hit and "Camera blocked" or "Check Matcha Raycast"
        sight.blocker = hit and hit.Instance
        return false
    end
    local clear, reason, blocker = clearFromHead(character, t, point)
    if not clear then sight.reason, sight.blocker = reason, blocker end
    return clear
end

local function projectPart(part, center)
    if not part then return nil end
    local point = part.Position
    local pt, on = WorldToScreen(point)
    if not on then return nil end
    local dx, dy = pt.X - center.X, pt.Y - center.Y
    local d = math.sqrt(dx * dx + dy * dy)
    if d ~= d or d == math.huge then return nil end
    return pt, d, point
end

local function aimPoint(t, center, camPos, character, limit)
    local parts = t.parts
    local bone = cfg.aimBone
    if bone == "Closest" then
        local bp, bd
        for i = 1, 3 do
            if not t.duplicateOf[i] then
                local pt, d, point = projectPart(parts[i], center)
                if pt and d <= limit and (not bd or d < bd) and visiblePoint(t, point, camPos, character) then
                    bp, bd = pt, d
                end
            end
        end
        return bp, bd
    end
    local part
    if bone == "Head" then part = parts[1] or t.head
    elseif bone == "UpperTorso" then part = parts[2] or t.root
    elseif bone == "LowerTorso" then part = parts[3] or t.root
    else part = t.root end
    local pt, d, point = projectPart(part, center)
    if pt and d <= limit and visiblePoint(t, point, camPos, character) then return pt, d end
    return nil, nil
end

local function eligible(t, camPos, lchar)
    if t.model == lchar then return nil end
    if cfg.hideDead and isDead(t) then return nil end
    local dist = (t.root.Position - camPos).Magnitude
    if type(dist) ~= "number" or dist > cfg.aimDistance then return nil end
    return dist
end

local lastDbg = 0
local function dbg(msg)
    if not cfg.aimDebug then return end
    local now = tick()
    if now - lastDbg < 0.5 then return end
    lastDbg = now
    print("[Kontra:aim] " .. msg)
end

local function runAim(center, camPos, lchar, dt, menuOpen)
    local rbxActive = (not isrbxactive) or isrbxactive()
    local modeActive = aimActive()
    local engaged = (not menuOpen) and rbxActive and modeActive

    if not engaged then
        if keyDown(cfg.aimKey) then
            dbg(string.format("key 0x%02X is down but aim is blocked: menuOpen=%s robloxActive=%s modeActive=%s mode=%s",
                cfg.aimKey, tostring(menuOpen), tostring(rbxActive), tostring(modeActive), tostring(cfg.aimMode)))
        end
        setRmb(false)
        resetAim()
        return nil, nil
    end

    local physicalRmb = ismouse2pressed and ismouse2pressed() or false
    local wantRmb = cfg.aimHoldRmb and cfg.aimKey ~= 0x02 and (rmbHeld or not physicalRmb)
    setRmb(wantRmb and true or false)

    local target, targetPt, checked
    sight.reason, sight.blocker = nil, nil
    local inRange = false

    if cfg.aimSticky and lockModel then
        for _, t in ipairs(targets) do
            if t.model == lockModel then
                checked = t
                if eligible(t, camPos, lchar) then
                    inRange = true
                    local pt = aimPoint(t, center, camPos, lchar, cfg.fov * 1.5)
                    if pt then target, targetPt = t, pt end
                end
                break
            end
        end
    end

    if not target then
        local bestScore
        local byDistance = cfg.aimPriority == "Distance"
        local limit = cfg.fov
        for _, t in ipairs(targets) do
            local dist = t ~= checked and eligible(t, camPos, lchar)
            if dist and (not byDistance or not bestScore or dist < bestScore) then
                inRange = true
                local pt, d = aimPoint(t, center, camPos, lchar, limit)
                if pt then
                    local score = byDistance and dist or d
                    if not bestScore or score < bestScore then
                        bestScore, target, targetPt = score, t, pt
                        if not byDistance then limit = d end
                    end
                end
            end
        end
    end

    if not target then
        sight.lastAim = sight.reason or (inRange and "Outside FOV or offscreen" or "No live target in range")
        if cfg.aimDebug then
            local detail = sight.blocker and (" by " .. tostring(sight.blocker.Name)) or ""
            dbg(sight.lastAim .. detail .. " (cached targets: " .. #targets .. ")")
        end
        resetAim()
        return nil, nil
    end

    sight.lastAim = "Locked"
    if cfg.aimVisible and lockModel ~= target.model then accX, accY = 0, 0 end
    lockModel = target.model

    if rmbHeld and (tick() - rmbPressedAt) < RMB_SETTLE then
        return lockModel, targetPt
    end

    local dx = targetPt.X - center.X
    local dy = targetPt.Y - center.Y
    if math.abs(dx) < 0.5 and math.abs(dy) < 0.5 then
        accX, accY = 0, 0
        return lockModel, targetPt
    end

    local f = cfg.aimSmooth / 100
    if f < 1 then
        f = 1 - (1 - f) ^ (math.min(dt or (1 / 60), 0.1) * 60)
    end

    local mx = dx * f * cfg.aimSens + accX
    local my = dy * f * cfg.aimSens + accY
    local ix, iy = trunc(mx), trunc(my)
    accX, accY = mx - ix, my - iy

    if ix > MAX_STEP then ix = MAX_STEP elseif ix < -MAX_STEP then ix = -MAX_STEP end
    if iy > MAX_STEP then iy = MAX_STEP elseif iy < -MAX_STEP then iy = -MAX_STEP end

    dbg(string.format("target=%s dx=%.1f dy=%.1f rmbHeld=%s -> mousemoverel(%d, %d)",
        tostring(target.model.Name), dx, dy, tostring(rmbHeld), ix, iy))
    if ix ~= 0 or iy ~= 0 then mousemoverel(ix, iy) end
    return lockModel, targetPt
end

local ui

local lastErr = {}
local function reportError(tag, err)
    local msg = tostring(err)
    if lastErr[tag] ~= msg then
        lastErr[tag] = msg
        print("[Kontra] " .. tag .. " error: " .. msg)
    end
end

-- Run one edit sequence at a time on the existing frame callback.
-- Only release inputs pressed here. The physical edit key belongs to the user.
local macro = {ready = false}
local TAP_TIME = 0.025

local function releaseMacroInputs()
    if macro.left then
        local ok, result = pcall(mouse1release)
        if not ok or result == false then
            reportError("macro", "Could not release left mouse")
            return false
        end
        macro.left = false
    end
    if macro.key then
        local ok, result = pcall(keyrelease, macro.key)
        if not ok or result == false then
            reportError("macro", "Could not release key " .. macro.key)
            return false
        end
        macro.key = nil
    end
    return true
end

local function cancelMacro()
    if not releaseMacroInputs() then
        -- Allow one retry even if this is the last callback before unload.
        releaseMacroInputs()
    end
    macro.phase, macro.quick, macro.ready = nil, nil, false
    macro.target, macro.selected, macro.released = nil, false, false
end

local function equipKey()
    if cfg.equipAfter == "Shotgun" then return cfg.shotgunKey end
    if cfg.equipAfter == "Pickaxe" then return cfg.pickaxeKey end
    return nil
end

local function validMacroKey(vk)
    return type(vk) == "number" and vk >= 9 and vk <= 254 and vk ~= 27
        and (not ui or vk ~= ui.Keybind)
end

local function macroIssue(manual)
    local quick = cfg.quickMode ~= "Off"
    if not (cfg.dragEdit or quick or cfg.autoPullout) then return "Choose an edit mode" end
    if not (iskeypressed and isrbxactive) then return "Focus or key input unavailable" end
    if not ismouse1pressed or (not manual and (cfg.dragEdit or quick) and not (mouse1press and mouse1release)) then
        return "Mouse input unavailable"
    end
    if not (keypress and keyrelease) then
        return "Keyboard output unavailable"
    end
    local keys = {cfg.editKey, cfg.dragEdit and cfg.dragKey or false, quick and cfg.quickKey or false,
        cfg.autoPullout and cfg.pickaxeEditKey or false, cfg.autoPullout and cfg.shotgunEditKey or false,
        cfg.autoPullout and cfg.pickaxeKey or false, cfg.autoPullout and cfg.shotgunKey or false}
    for i, vk in ipairs(keys) do
        if vk then
            if not validMacroKey(vk) then return "Check key bindings" end
            for j = 1, i - 1 do
                if keys[j] == vk then return "Use different keys" end
            end
        end
    end
    return nil
end

-- Some runtimes expose text focus, others only expose game focus.
local inputService
pcall(function() inputService = game:GetService("UserInputService") end)
local function typing()
    return inputService:GetFocusedTextBox() ~= nil
end

local function pressMacroKey(vk, phase, now)
    if keyDown(vk) then
        cancelMacro()
        return
    end
    macro.key = vk
    if keypress(vk) == false then error("Key press failed") end
    macro.phase, macro.due = phase, now + TAP_TIME
end

local function startQuick(now)
    macro.selectAt = now + cfg.selectDelay * 0.001
    pressMacroKey(cfg.editKey, "open", now)
end

local function afterEdit(now)
    if macro.quick == "Double" then
        macro.quick = "Single"
        macro.phase, macro.due = "gap", now + cfg.editGap * 0.001
    elseif macro.quick == "Repeat" and keyDown(cfg.quickKey) then
        macro.phase, macro.due = "gap", now + cfg.editGap * 0.001
    elseif cfg.autoPullout and macro.released and macro.target then
        macro.phase, macro.due = "equip", now + cfg.equipDelay * 0.001
    else
        cancelMacro()
    end
end

-- The two weapon shortcuts open edit mode but never press the mouse. Only
-- a new user selection followed by a release can schedule a weapon swap.
local function startManualEdit(now, target, sendEdit)
    macro.target = target
    macro.selected, macro.released = false, false
    macro.expires = now + 1.5
    macro.phase = "manual"
    if sendEdit then pressMacroKey(cfg.editKey, "manual", now) end
end

-- Matcha Explorer shows tile parts named EditTarget. Check the part under
-- the mouse at selection time, before the game removes the tiles on release.
-- Some runtimes only expose X/Y, so keep the input sequence as a fallback.
local function mouseTargetName()
    local part = Players.LocalPlayer:GetMouse().Target
    return part and part.Name
end

local function updateManualEdit(now, left, edit)
    if macro.key and now >= macro.due then
        if not releaseMacroInputs() then
            cancelMacro()
            return
        end
    end
    if not macro.selected then
        if now >= macro.expires then
            cancelMacro()
            return
        end
        if left then
            if cfg.checkEditTile then
                local ok, name = pcall(mouseTargetName)
                if ok and name and name ~= "EditTarget" then
                    cancelMacro()
                    return
                end
            end
            macro.selected = true
        end
        return
    end
    if left then return end
    macro.released = true
    if macro.key then return end
    if cfg.confirmEdit and not edit then
        macro.phase, macro.due = "confirm", now + TAP_TIME
    else
        afterEdit(now)
    end
end

local function updateMacro(now)
    if not cfg.macrosEnabled or not ui or ui.Visible or not workspace.CurrentCamera
        or (not macro.phase and (macro.left or macro.key))
        or not isrbxactive or not isrbxactive() then
        cancelMacro()
        return
    end
    local phase = macro.phase
    local edit = macro.key ~= cfg.editKey and keyDown(cfg.editKey)
    local drag = cfg.dragEdit and keyDown(cfg.dragKey)
    local quick = cfg.quickMode ~= "Off" and keyDown(cfg.quickKey)
    local pickaxe = cfg.autoPullout and keyDown(cfg.pickaxeEditKey)
    local shotgun = cfg.autoPullout and keyDown(cfg.shotgunEditKey)
    if not phase and not edit and not drag and not quick and not pickaxe and not shotgun then
        macro.ready = true
        return
    end
    if not phase and not macro.ready then return end
    if keyDown(0x08) or keyDown(0x1B) or (phase and now - macro.last > 0.35) then
        cancelMacro()
        return
    end
    if inputService then
        local ok, focused = pcall(typing)
        if not ok then
            inputService = nil
        elseif focused then
            cancelMacro()
            return
        end
    end
    macro.last = now

    if macro.target and not cfg.autoPullout then
        cancelMacro()
        return
    end
    -- A fresh shortcut supersedes a pending switch. Holding the original
    -- shortcut through mouse release must never start another edit.
    local newEdit = (edit and not macro.editHeld) or (pickaxe and not macro.pickHeld)
        or (shotgun and not macro.shotHeld) or (quick and not macro.quickHeld)
        or (drag and not macro.dragHeld)
    if phase == "equip" and newEdit then
        cancelMacro()
        macro.ready, phase = true, nil
    end
    macro.editHeld, macro.pickHeld, macro.shotHeld, macro.quickHeld = edit, pickaxe, shotgun, quick
    macro.dragHeld = drag
    if not phase then
        macro.ready = false
        local count = (edit and 1 or 0) + (drag and 1 or 0) + (quick and 1 or 0)
            + (pickaxe and 1 or 0) + (shotgun and 1 or 0)
        if count ~= 1 or macroIssue(edit or pickaxe or shotgun) or ismouse1pressed() then return end
        if pickaxe or shotgun then
            startManualEdit(now, pickaxe and cfg.pickaxeKey or cfg.shotgunKey, true)
        elseif edit and cfg.autoPullout and equipKey() then
            -- G is a physical press. Only watch for the next left click.
            startManualEdit(now, equipKey(), false)
        elseif drag or quick then
            -- The separate drag and quick shortcuts send G themselves.
            -- Neither can arm a weapon switch.
            macro.quick = quick and cfg.quickMode or nil
            startQuick(now)
        end
        return
    end

    local left = not macro.left and ismouse1pressed()
    if phase == "manual" then
        if newEdit then
            cancelMacro()
            return
        end
        updateManualEdit(now, left, edit)
        return
    end
    if left then
        cancelMacro()
        return
    end
    if (phase == "open" or phase == "select") and not macro.quick and not drag then
        -- A short tap should never turn into a delayed click.
        cancelMacro()
        return
    end
    if phase == "drag" then
        if drag then return end
    elseif now < macro.due then
        return
    end

    if phase == "open" or phase == "drag" or phase == "tile" or phase == "confirmed" then
        if not releaseMacroInputs() then
            cancelMacro()
            return
        end
    end
    if phase == "open" then
        macro.phase, macro.due = "select", macro.selectAt
        if now < macro.due then return end
        phase = "select"
    end
    if phase == "select" then
        macro.left = true
        if mouse1press() == false then error("Mouse press failed") end
        macro.phase = macro.quick and "tile" or "drag"
        macro.due = now + cfg.tileHold * 0.001
    elseif phase == "drag" or phase == "tile" then
        if cfg.confirmEdit then
            macro.phase, macro.due = "confirm", now + TAP_TIME
        else
            afterEdit(now)
        end
    elseif phase == "confirm" then
        pressMacroKey(cfg.editKey, "confirmed", now)
    elseif phase == "confirmed" then
        afterEdit(now)
    elseif phase == "gap" then
        if macro.quick == "Repeat" and not quick then afterEdit(now)
        else startQuick(now) end
    elseif phase == "equip" then
        if macro.released and macro.target then
            pressMacroKey(macro.target, "equipped", now)
        else
            cancelMacro()
        end
    elseif phase == "equipped" then
        cancelMacro()
    end
end

-- Test the center ray independently of Aim assist, its activation key and bone.
local trigger = {nextShot = 0, guardUntil = 0, status = "Off", nextRead = 0}

local function clearTrigger(status)
    trigger.model, trigger.weapon, trigger.since, trigger.fired = nil, nil, nil, false
    if status then trigger.status = status end
end

-- Intersect the center ray with each oriented body part, not the ESP rectangle
-- or the invisible root around an entire avatar. Returns world distance.
local function clipAxis(near, far, delta, direction, axis, half)
    local offset = delta.X * axis.X + delta.Y * axis.Y + delta.Z * axis.Z
    local speed = direction.X * axis.X + direction.Y * axis.Y + direction.Z * axis.Z
    if math.abs(speed) < 0.000001 then
        if math.abs(offset) > half then return nil, nil end
        return near, far
    end
    local first, last = (offset - half) / speed, (offset + half) / speed
    if first > last then first, last = last, first end
    if first > near then near = first end
    if last < far then far = last end
    if near > far then return nil, nil end
    return near, far
end

local function intersectPart(part, origin, direction, limit)
    local size, cf = part.Size, part.CFrame
    if not size or not cf then return nil end
    local delta = part.Position - origin
    local near, far = clipAxis(0, limit, delta, direction, cf.RightVector, size.X * 0.5)
    if not near then return nil end
    near, far = clipAxis(near, far, delta, direction, cf.UpVector, size.Y * 0.5)
    if not near then return nil end
    near = clipAxis(near, far, delta, direction, cf.LookVector, size.Z * 0.5)
    if near and near > 0 and near < limit then return near end
    return nil
end

local function bodyOnRay(character, origin, direction, limit)
    local best
    for _, rig in ipairs(targets) do
        if rig.model ~= character then
            -- Reject distant and off-axis rigs before reading limb transforms.
            local v = rig.root.Position - origin
            local along = v.X * direction.X + v.Y * direction.Y + v.Z * direction.Z
            local radius = math.max(12, rig.rootHalf * 4, rig.headHalf * 12)
            local side2 = v.X*v.X + v.Y*v.Y + v.Z*v.Z - along*along
            if along > -radius and along < limit + radius and side2 <= radius * radius
                and v.Magnitude <= cfg.aimDistance and not isDead(rig) then
                for i = 1, PART_COUNT do
                    local part = rig.parts[i]
                    if part and not rig.duplicateOf[i] then
                        local distance = intersectPart(part, origin, direction, limit)
                        if distance then best, limit = rig, distance end
                    end
                end
            end
        end
    end
    if not best then return nil end
    return best, Vector3.new(origin.X + direction.X * limit, origin.Y + direction.Y * limit,
        origin.Z + direction.Z * limit)
end

local function crosshairTarget(camera, character)
    local cf = camera.CFrame
    local origin, direction = cf.Position, cf.LookVector
    local hit = cast(character, origin, direction * cfg.aimDistance)
    local part = hit and hit.Instance
    local limit = cfg.aimDistance
    if hit then
        if not part or not hit.Position then return nil, "Invalid camera ray" end
        -- Preserve direct hits on runtimes that include characters in raycasts.
        local parent = part.Parent
        for _, rig in ipairs(targets) do
            if (not parent or parent == rig.model or part == rig.model) and hitBody(rig, part) then
                if not eligible(rig, origin, character) or (not cfg.hideDead and isDead(rig)) then
                    return nil, "Ineligible target"
                end
                local clear, reason = clearFromHead(character, rig, hit.Position)
                if not clear then return nil, reason end
                return rig
            end
        end
        -- A world hit in front of the body must win. Background surfaces
        -- farther away than the body don't obstruct it.
        limit = math.min(limit, (hit.Position - origin).Magnitude)
    elseif not worldReady(character) then
        return nil, "Check Matcha Raycast"
    end
    local rig, point = bodyOnRay(character, origin, direction, limit)
    if not rig then return nil, "No clear body hit" end
    local clear, reason = clearFromHead(character, rig, point)
    if not clear then return nil, reason end
    return rig
end

local function attribute(obj, key)
    return obj:GetAttribute(key)
end

local function readName(obj, key)
    local ok, value = pcall(attribute, obj, key)
    if ok and type(value) == "string" and value:find("%S") then return value end
    return nil
end

-- Prefer the actual held item. A stored gun in a different slot must never
-- enable a shot while building, healing or carrying a pickaxe.
local function equippedName(character)
    local player = Players.LocalPlayer
    local name = readName(character, "HeldItemNow") or readName(player, "Equipped")
    if name then return name end
    if character.FindFirstChildOfClass then
        local tool = character:FindFirstChildOfClass("Tool")
        if tool then return tool.Name end
    else
        for _, item in ipairs(character:GetChildren()) do
            if item.ClassName == "Tool" then return item.Name end
        end
    end
    local ok, selected = pcall(attribute, player, "BRSelected")
    local slot = ok and tonumber(selected)
    if slot and slot >= 1 and slot <= 6 and slot == math.floor(slot) then
        local value = readName(player, "BRSlot" .. slot)
        if value then return value:match("^Weapon:([^:]+)") end
    end
    return nil
end

local function weaponClass(name)
    if not name then return nil end
    local words = name:lower():gsub("[^%a%d]+", " ")
    local compact = words:gsub(" ", "")
    if compact:find("shotgun", 1, true) or words:find("pump%f[%A]") then return "Shotgun" end
    if compact:find("smg", 1, true) or compact:find("submachinegun", 1, true) then return "SMG" end
    if compact:find("sniper", 1, true) then return "Sniper" end
    if compact:find("pistol", 1, true) or compact:find("revolver", 1, true) then return "Pistol" end
    if compact:find("rifle", 1, true) or words:find("%f[%a]ar%f[%A]")
        or compact:find("longreachar", 1, true) then return "Rifle" end
    return nil
end

local function readWeapon(now, character)
    local ok, value = pcall(equippedName, character)
    trigger.nextRead = now + 0.25
    if ok and value == trigger.name then return end
    trigger.name = ok and value or nil
    trigger.class = weaponClass(trigger.name)
end

local function updateTrigger(now, camera, character)
    -- Preserve the last result so opening the menu doesn't replace it with "Paused".
    if not ui or ui.Visible then return clearTrigger() end
    if not character then return clearTrigger("No local character") end
    if not isrbxactive or not isrbxactive() then return clearTrigger("Game inactive") end
    if macro.phase or macro.left or macro.key or keyDown(cfg.editKey) then
        trigger.guardUntil = now + (macro.phase and 0.15 or 1.5)
        return clearTrigger("Editing")
    end
    if now < trigger.guardUntil then return clearTrigger("Editing") end
    if not mouse1click or not ismouse1pressed then return clearTrigger("Click unavailable") end
    if ismouse1pressed() or keyDown(0x1B) or keyDown(0x08) then return clearTrigger("Paused") end
    if inputService then
        local ok, focused = pcall(typing)
        if not ok then inputService = nil
        elseif focused then return clearTrigger("Typing") end
    end

    local rig, reason
    if #targets > 0 then
        local ok, result, why = pcall(crosshairTarget, camera, character)
        if not ok then
            reportError("trigger visibility", result)
            return clearTrigger("Raycast unavailable")
        end
        rig, reason = result, why
    end
    -- For menu feedback, poll slowly when idle. Always read the current weapon
    -- again on target before authorizing a click, even during repeat fire.
    local weapon
    if cfg.triggerFilter then
        if rig or now >= trigger.nextRead then readWeapon(now, character) end
        if #cfg.triggerWeapons == 0 then return clearTrigger("Choose a weapon") end
        if not trigger.class then return clearTrigger("Unknown weapon") end
        local allowed = false
        for _, class in ipairs(cfg.triggerWeapons) do
            if class == trigger.class then
                allowed = true
                break
            end
        end
        if not allowed then return clearTrigger("Weapon excluded") end
        weapon = trigger.name
    end
    if not rig then return clearTrigger(reason or "No detected targets") end
    if trigger.model ~= rig.model or trigger.weapon ~= weapon then
        trigger.model, trigger.weapon, trigger.since, trigger.fired = rig.model, weapon, now, false
    end
    if trigger.fired and not cfg.triggerRepeat then return end
    if now < trigger.nextShot or now - trigger.since < cfg.triggerDelay * 0.001 then
        if trigger.status ~= "Click failed" then trigger.status = "Waiting" end
        return
    end
    trigger.nextShot = now + cfg.triggerInterval * 0.001
    local ok, result = pcall(mouse1click)
    if not ok or result == false then
        if not ok then reportError("trigger click", result) end
        return clearTrigger("Click failed")
    end
    trigger.fired = true
    trigger.status = "Click sent"
    return
end

local center, viewX, viewY, circleCenter, circleRadius
local function frame(dt)
    sight.origin, sight.working = nil, nil
    local camera = workspace.CurrentCamera
    if not camera then
        resetAim()
        setRmb(false)
        show(snapLine, false)
        clearTrigger("No camera")
        return
    end
    local vp = camera.ViewportSize
    if viewX ~= vp.X or viewY ~= vp.Y then
        center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
        viewX, viewY = vp.X, vp.Y
    end
    local camPos = camera.CFrame.Position
    sight.camera = camPos
    local lp = Players.LocalPlayer
    local lchar = lp and lp.Character

    if fovVer ~= styleVer then
        fovCircle.Color, fovCircle.Thickness = cfg.cFov, cfg.fovThickness
        snapLine.Color, snapLine.Thickness = cfg.cTarget, 1
        fovVer = styleVer
    end

    local aimOn = cfg.aimEnabled
    local showFov = aimOn and cfg.fovShow
    show(fovCircle, showFov)
    if showFov then
        if circleCenter ~= center then
            fovCircle.Position = center
            circleCenter = center
        end
        if circleRadius ~= cfg.fov then
            fovCircle.Radius = cfg.fov
            circleRadius = cfg.fov
        end
    end

    local lockedModel, lockedPt
    if aimOn then
        local ok, m, p = pcall(runAim, center, camPos, lchar, dt, ui ~= nil and ui.Visible == true)
        if ok then
            lockedModel, lockedPt = m, p
        else
            setRmb(false)
            resetAim()
            sight.lastAim = "Aim error - see Output"
            reportError("aim", m)
        end
    else
        setRmb(false)
        resetAim()
    end

    if cfg.triggerEnabled then
        local ok, err = pcall(updateTrigger, tick(), camera, lchar)
        if not ok then
            clearTrigger("Trigger unavailable")
            reportError("trigger", err)
        end
        if cfg.aimDebug and trigger.status ~= trigger.logged and tick() >= (trigger.nextLog or 0) then
            trigger.logged, trigger.nextLog = trigger.status, tick() + 0.5
            print("[Kontra:trigger] " .. trigger.status)
        end
    elseif trigger.model then
        clearTrigger("Off")
    end

    if cfg.aimSnapline and lockedPt then
        snapLine.From, snapLine.To = center, lockedPt
        show(snapLine, true)
    else
        show(snapLine, false)
    end

    if cfg.esp then
        drawESP(vp, camPos, lchar, lockedModel)
    else
        for _, s in ipairs(pool) do hideSlot(s) end
    end
end

local lastTick = tick()
local connection = RunService.RenderStepped:Connect(function()
    if not running then return end
    local now = tick()
    if now - lastTick > 0.25 or now < lastTick then clearTrigger("Paused") end
    local dt = math.min(math.max(now - lastTick, 0), 0.1)
    lastTick = now
    if cfg.macrosEnabled or macro.phase or macro.left or macro.key then
        local macroOK, macroErr = pcall(updateMacro, now)
        if not macroOK then
            cancelMacro()
            trigger.guardUntil = now + 0.25
            reportError("macro", macroErr)
        end
    end
    local ok, err = pcall(frame, dt)
    if not ok then
        cancelMacro()
        clearTrigger("Paused")
        setRmb(false)
        reportError("render", err)
    end
end)

local origDestroy

local function stop()
    if not running then return end
    running = false
    cancelMacro()
    clearTrigger("Off")
    sight.character, sight.params, sight.origin = nil, nil, nil
    setRmb(false)
    pcall(function() connection:Disconnect() end)
    pcall(function() fovCircle:Remove() end)
    pcall(function() snapLine:Remove() end)
    for _, s in ipairs(pool) do
        for _, o in ipairs(s.all) do pcall(function() o:Remove() end) end
    end
    if ui and ui.Alive and origDestroy then
        pcall(function() origDestroy(ui) end)
    end
end

_G.KontraV2 = {Stop = stop, Config = cfg}

local JDUI_URL = "https://raw.githubusercontent.com/jdev-studio/jdui/refs/heads/main/JDUI"

local function loadJDUI()
    local src
    if httpget then
        local ok, r = pcall(httpget, JDUI_URL)
        if ok and type(r) == "string" and #r > 0 then src = r end
    end
    if not src then
        local ok, r = pcall(function() return game:HttpGet(JDUI_URL) end)
        if ok and type(r) == "string" and #r > 0 then src = r end
    end
    if not src then return nil, "download failed" end
    local ok, result = pcall(function() return loadstring(src)() or _G.JDUI end)
    if ok and type(result) == "table" then return result end
    return nil, tostring(result)
end

local loadErr
ui, loadErr = loadJDUI()

if not ui then
    print("[Kontra] JDUI failed to load (" .. tostring(loadErr) .. "). Running with default settings.")
else
    ui.ReducedMotion = true
    ui.StartupSound = false
    ui:SetLayout("Compact")
    ui:SetOverflow("Scroll")

    -- JDUI calls OpenSearch() on Ctrl+Space even when the menu is closed.
    -- Ignore only that shortcut and leave the keys available to the game.
    local openSearch = ui.OpenSearch
    if openSearch then
        function ui:OpenSearch(query)
            if query == nil and keyDown(0x20)
                and (keyDown(0x11) or keyDown(0xA2) or keyDown(0xA3)) then
                return self
            end
            return openSearch(self, query)
        end
    end

    origDestroy = ui.Destroy
    ui.Destroy = function(self, ...)
        origDestroy(self, ...)
        stop()
    end

    local function T(isl, key, title)
        return isl:AddToggle({Title = title, Default = cfg[key], Callback = function(v) cfg[key] = v bump() end})
    end
    local function S(isl, key, title, mn, mx, step, suffix)
        return isl:AddSlider({Title = title, Min = mn, Max = mx, Step = step, Default = cfg[key], Suffix = suffix,
            Callback = function(v) cfg[key] = v bump() end})
    end
    local function D(isl, key, title, options)
        return isl:AddDropdown({Title = title, Options = options, Default = cfg[key],
            Callback = function(v) cfg[key] = v bump() end})
    end
    local function C(isl, key, title)
        return isl:AddColorPicker({Title = title, Default = cfg[key], Callback = function(c) cfg[key] = c bump() end})
    end

    local checks = {Checkbox = true}

    local espTab = ui:AddTab({Title = "ESP", Icon = "spark"})

    local general = espTab:AddIsland({Title = "General", Column = 1, Style = checks})
    T(general, "esp", "Enabled")
    T(general, "hideDead", "Hide dead players")
    S(general, "espDistance", "Max distance", 100, 10000, 100, " studs")

    local comps = espTab:AddIsland({Title = "Components", Column = 1, Style = checks})
    T(comps, "box", "Box")
    D(comps, "boxStyle", "Box style", {"Corners", "Full"})
    T(comps, "skeleton", "Skeleton")
    T(comps, "distance", "Distance")
    T(comps, "tracer", "Tracer")
    D(comps, "tracerOrigin", "Tracer origin", {"Bottom", "Center", "Top"})

    local style = espTab:AddIsland({Title = "Style", Column = 2})
    D(style, "font", "Font", {"System", "SystemBold", "UI", "Monospace", "Pixel", "Minecraft", "Fortnite", "ProximaSoftBold"})
    S(style, "textSize", "Text size", 8, 24, 1, " px")
    S(style, "boxThickness", "Box thickness", 1, 5, 1)
    S(style, "boxWidth", "Box width", 30, 90, 1, "%")
    S(style, "skeletonThickness", "Skeleton thickness", 1, 5, 1)
    S(style, "tracerThickness", "Tracer thickness", 1, 5, 1)

    local colors = espTab:AddIsland({Title = "Colors", Column = 2})
    C(colors, "cBox", "Box")
    C(colors, "cSkel", "Skeleton")
    C(colors, "cDist", "Distance")
    C(colors, "cTracer", "Tracer")
    C(colors, "cTarget", "Aim target")

    local aimTab = ui:AddTab({Title = "Aim", Icon = "bolt"})

    local aim = aimTab:AddIsland({Title = "Aim assist", Column = 1, Style = checks})
    T(aim, "aimEnabled", "Enabled")
    D(aim, "aimMode", "Activation", {"Hold", "Toggle", "Always"})
    -- JDUI's key recorder only accepts keyboard codes. Keep its saved key
    -- separate so loading a keyboard preset cannot override right click.
    local keyboardKey = 0x45
    local function selectInput(input)
        local vk = input == "Right click" and 0x02 or keyboardKey
        cfg.aimInput = input
        if cfg.aimKey == vk then return end
        setRmb(false)
        resetAim()
        aimToggled, aimPrevDown = false, false
        cfg.aimKey = vk
    end
    local input = aim:AddDropdown({Title = "Aim input", Options = {"Right click", "Keyboard"},
        Default = cfg.aimInput, Callback = selectInput})
    local keybind = aim:AddKeybind({Title = "Aim key", Default = keyboardKey, Callback = function(vk)
        if type(vk) ~= "number" or vk < 8 or vk > 254 then return end
        keyboardKey = vk
        if cfg.aimInput == "Keyboard" then selectInput("Keyboard") end
        print(string.format("[Kontra] aim key set to 0x%02X", vk))
    end})
    local holdRmb = T(aim, "aimHoldRmb", "Hold right mouse while aiming")
    keybind:DependsOn(input, "Keyboard")
    holdRmb:DependsOn(input, "Keyboard")
    S(aim, "aimSmooth", "Smoothing (100 = snap)", 1, 100, 1, "%")
    S(aim, "aimSens", "Mouse sensitivity", 0.1, 3, 0.05, "x")
    T(aim, "aimSticky", "Sticky target")
    T(aim, "aimVisible", "Visible check")
    T(aim, "aimHighlight", "Highlight locked target")
    T(aim, "aimSnapline", "Line to locked target")
    T(aim, "aimDebug", "Debug log (console)")
    aim:AddLabel({Title = function()
        if not cfg.aimEnabled then return "Aim disabled" end
        return "Last aim - " .. sight.lastAim
    end})

    local targeting = aimTab:AddIsland({Title = "Targeting", Column = 2, Style = checks})
    S(targeting, "aimDistance", "Max distance", 100, 10000, 100, " studs")
    D(targeting, "aimBone", "Target bone", {"Head", "UpperTorso", "LowerTorso", "HumanoidRootPart", "Closest"})
    D(targeting, "aimPriority", "Priority", {"Crosshair", "Distance"})

    local fire = aimTab:AddIsland({Title = "Triggerbot", Column = 2, Style = checks,
        Description = "Fires on visible body hits without aim lock."})
    fire:AddToggle({Title = "Enable triggerbot", Default = cfg.triggerEnabled, Callback = function(v)
        cfg.triggerEnabled = v
        clearTrigger(v and "Ready" or "Off")
    end})
    local filter = T(fire, "triggerFilter", "Filter weapons")
    fire:AddDropdown({Title = "Allowed weapons", Multi = true, Default = cfg.triggerWeapons,
        Options = {"Shotgun", "Rifle", "SMG", "Sniper", "Pistol"},
        Tooltip = "Select one or more weapon types. Unrecognized items cannot fire.",
        Callback = function(v) cfg.triggerWeapons = v end}):DependsOn(filter)
    fire:AddLabel({Title = function()
        if not cfg.triggerEnabled then return "Enable to detect weapon" end
        if not trigger.name then return "Weapon unknown" end
        return "Held " .. trigger.name
    end}):DependsOn(filter)
    S(fire, "triggerDelay", "Trigger delay", 0, 500, 5, " ms")
    local repeatShots = T(fire, "triggerRepeat", "Repeat shots")
    S(fire, "triggerInterval", "Shot interval", 80, 1000, 10, " ms"):DependsOn(repeatShots)
    fire:AddLabel({Title = function()
        if not cfg.triggerEnabled then return "Off" end
        return "Last check - " .. trigger.status
    end})

    local fov = aimTab:AddIsland({Title = "FOV circle", Column = 2, Style = checks})
    T(fov, "fovShow", "Show circle")
    S(fov, "fov", "Radius", 25, 600, 5, " px")
    S(fov, "fovThickness", "Thickness", 1, 5, 1)
    C(fov, "cFov", "Color")

    local macrosTab = ui:AddTab({Title = "Macros", Icon = "key"})
    local function bindMacro(isl, key, title)
        return isl:AddKeybind({Title = title, Default = cfg[key], Callback = function(vk)
            cancelMacro()
            cfg[key] = vk
        end})
    end

    local editing = macrosTab:AddIsland({Title = "Editing", Column = 1, Style = checks,
        Description = "Hold drag to select automatically."})
    editing:AddToggle({Title = "Enable macros", Default = cfg.macrosEnabled, Callback = function(on)
        cancelMacro()
        cfg.macrosEnabled = on
    end})
    bindMacro(editing, "editKey", "Edit key")
    T(editing, "dragEdit", "Drag edit")
    bindMacro(editing, "dragKey", "Drag key")
    editing:AddToggle({Title = "Tap edit to confirm", Default = cfg.confirmEdit,
        Tooltip = "Turn on only if releasing left mouse does not confirm the edit.",
        Callback = function(on) cfg.confirmEdit = on end})
    editing:AddLabel({Title = function()
        if not cfg.macrosEnabled then return "Macros off" end
        return macroIssue() or "Backspace cancels"
    end})

    local quick = macrosTab:AddIsland({Title = "Quick edits", Column = 1,
        Description = "Tap for one or two. Hold to repeat."})
    D(quick, "quickMode", "Quick mode", {"Off", "Single", "Double", "Repeat"})
    bindMacro(quick, "quickKey", "Quick key")
    S(quick, "tileHold", "Tile hold", 15, 200, 5, " ms")
    S(quick, "editGap", "Edit interval", 25, 350, 5, " ms")

    local equipment = macrosTab:AddIsland({Title = "Auto equip", Column = 2, Style = checks,
        Description = "Select tiles by hand. Release to equip."})
    equipment:AddToggle({Title = "Auto pull out", Default = cfg.autoPullout, Callback = function(on)
        cancelMacro()
        cfg.autoPullout = on
    end})
    bindMacro(equipment, "pickaxeEditKey", "Pickaxe edit")
    bindMacro(equipment, "shotgunEditKey", "Shotgun edit")
    equipment:AddToggle({Title = "Check edit tile", Default = cfg.checkEditTile,
        Tooltip = "Check for EditTarget when the mouse exposes a target.",
        Callback = function(v) cfg.checkEditTile = v end})
    equipment:AddDropdown({Title = "Regular edit key", Options = {"None", "Shotgun", "Pickaxe"},
        Flag = "Macros/Auto equip/After edit", Default = cfg.equipAfter,
        Tooltip = "After the regular edit key, select with left mouse and release to equip.",
        Callback = function(value) cfg.equipAfter = value end})
    bindMacro(equipment, "shotgunKey", "Shotgun")
    bindMacro(equipment, "pickaxeKey", "Pickaxe")
    S(equipment, "equipDelay", "Switch delay", 0, 300, 5, " ms")

    local timing = macrosTab:AddIsland({Title = "Timing", Column = 2,
        Description = "Wait for edit mode before selecting."})
    S(timing, "selectDelay", "Select delay", 0, 200, 5, " ms")

    ui.Settings:AddButton({Title = "Unload Kontra", ButtonText = "Unload", Risk = true,
        Callback = function() stop() end})

    ui:SetConfig("kontra_v2")
    espTab:Select()
    print("[Kontra] loaded. Right Shift toggles the menu.")
end
