if _G.KontraV2 and _G.KontraV2.Stop then
    pcall(_G.KontraV2.Stop)
end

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
    aimEnabled = true, aimDebug = false, aimHoldRmb = true, aimMouse = "None",
    aimMode = "Hold", aimKey = 0x45, aimSmooth = 25,
    aimSens = 1.0, aimSticky = true, aimHighlight = true, aimSnapline = false,
    aimDistance = 1500, aimBone = "Head", aimPriority = "Crosshair",
    fovShow = true, fov = 150, fovThickness = 1, cFov = rgb(125, 185, 255),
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
    if vk == 0x02 then return ismouse2pressed and ismouse2pressed() or false end
    if iskeypressed then return iskeypressed(vk) end
    return false
end

local MOUSE_KEYS = {
    ["Left Mouse"] = 0x01, ["Right Mouse"] = 0x02, ["Middle Mouse"] = 0x04,
    ["Mouse 4"] = 0x05, ["Mouse 5"] = 0x06,
}

local function aimKeyCode()
    return MOUSE_KEYS[cfg.aimMouse] or cfg.aimKey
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
        if t.model == model then return t end
    end
end

local function buildTarget(model)
    local head = model:FindFirstChild("Head")
    local root = model:FindFirstChild("HumanoidRootPart")
    local hum = model:FindFirstChild("Humanoid")
    if not (head and root and hum) then return nil end
    local parts, partial = {}, false
    for i, n in ipairs(PART_NAMES) do
        local p = findPart(model, n)
        parts[i] = p
        if not p then partial = true end
    end
    local lf, rf = parts[LEFT_FOOT], parts[RIGHT_FOOT]
    return {
        model = model, head = head, root = root, hum = hum, parts = parts, partial = partial,
        headHalf = head.Size.Y * 0.5, rootHalf = root.Size.Y * 0.5,
        leftFoot = lf, rightFoot = rf,
        lfHalf = lf and lf.Size.Y * 0.5 or 0, rfHalf = rf and rf.Size.Y * 0.5 or 0,
    }
end

local function collectTargets()
    local list = {}

    local function add(model)
        if #list >= MAX_TARGETS then return end
        for _, t in ipairs(list) do
            if t.model == model then return end
        end
        if not isCharacter(model) then return end
        local item = findCached(model)
        if not item or item.partial then item = buildTarget(model) end
        if item then list[#list + 1] = item end
    end

    local function isHexContainer(name)
        if type(name) ~= "string" or #name ~= 32 then return false end
        return string.match(string.lower(name), "^[0-9a-f]+$") ~= nil
    end

    local function scan(container)
        for _, a in ipairs(container:GetChildren()) do
            if isCharacter(a) then
                add(a)
            elseif a.ClassName == "Folder" or a.ClassName == "Model" then
                for _, b in ipairs(a:GetChildren()) do
                    if isCharacter(b) then
                        add(b)
                    elseif b.ClassName == "Folder" or b.ClassName == "Model" then
                        for _, c in ipairs(b:GetChildren()) do
                            if isCharacter(c) then add(c) end
                        end
                    end
                end
            end
        end
    end

    for _, child in ipairs(workspace:GetChildren()) do
        if child.ClassName == "Model" then
            add(child)
        elseif child.ClassName == "Folder" and isHexContainer(child.Name) then
            scan(child)
        end
    end

    local lp = Players.LocalPlayer
    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= lp and player.Character then add(player.Character) end
    end

    return list
end

local lastScanErr
task.spawn(function()
    while running do
        local ok, result = pcall(collectTargets)
        if ok then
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
    local function reg(o) s.all[#s.all + 1] = o return o end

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
    for _, o in ipairs(s.all) do show(o, false) end
end

local function applyStyle(s, kind)
    local boxC, skelC, trC = cfg.cBox, cfg.cSkel, cfg.cTracer
    if kind == 2 then boxC, skelC, trC = cfg.cTarget, cfg.cTarget, cfg.cTarget end
    s.full.Color, s.full.Thickness = boxC, cfg.boxThickness
    for _, l in ipairs(s.corners) do l.Color, l.Thickness = boxC, cfg.boxThickness end
    for _, l in ipairs(s.bones) do l.Color, l.Thickness = skelC, cfg.skeletonThickness end
    s.tracer.Color, s.tracer.Thickness = trC, cfg.tracerThickness

    local t = s.distT
    t.Color = cfg.cDist
    local font = Drawing.Fonts and Drawing.Fonts[cfg.font]
    if font ~= nil then pcall(function() t.Font = font end) end
    pcall(function() t.FontSize = cfg.textSize end)
    pcall(function() t.Size = cfg.textSize end)

    s.styleVer, s.kind = styleVer, kind
end

local sp, sv = {}, {}

local function drawESP(vp, camPos, lchar, lockedModel)
    local used = 0

    for _, t in ipairs(targets) do
        if t.model ~= lchar then
            local alive = true
            if cfg.hideDead then
                local hp = t.hum.Health
                if type(hp) == "number" and hp <= 0 then alive = false end
            end

            if alive then
                local rootPos = t.root.Position
                local headPos = t.head.Position
                local dist = (rootPos - camPos).Magnitude

                if type(dist) == "number" and dist <= cfg.espDistance then
                    local top, topVis = WorldToScreen(Vector3.new(headPos.X, headPos.Y + t.headHalf, headPos.Z))
                    local bottomY = rootPos.Y - t.rootHalf
                    if t.leftFoot then
                        bottomY = math.min(bottomY, t.leftFoot.Position.Y - t.lfHalf)
                    end
                    if t.rightFoot then
                        bottomY = math.min(bottomY, t.rightFoot.Position.Y - t.rfHalf)
                    end
                    local bottom, botVis = WorldToScreen(Vector3.new(rootPos.X, bottomY, rootPos.Z))

                    if topVis and botVis then
                        used = used + 1
                        local s = getSlot(used)
                        s.active = true

                        local kind = 0
                        if cfg.aimHighlight and lockedModel and t.model == lockedModel then kind = 2 end
                        if s.styleVer ~= styleVer or s.kind ~= kind then applyStyle(s, kind) end

                        local height = math.max(12, math.abs(bottom.Y - top.Y))
                        local width = math.max(10, height * (cfg.boxWidth / 100))
                        local left, right = top.X - width * 0.5, top.X + width * 0.5
                        local topY = math.min(top.Y, bottom.Y)
                        local botY = math.max(top.Y, bottom.Y)

                        if cfg.box and cfg.boxStyle == "Full" then
                            s.full.Position = Vector2.new(left, topY)
                            s.full.Size = Vector2.new(width, botY - topY)
                            show(s.full, true)
                            for i = 1, 8 do show(s.corners[i], false) end
                        elseif cfg.box then
                            local c = math.min(width * 0.35, height * 0.2)
                            local k = s.corners
                            k[1].From, k[1].To = Vector2.new(left, topY),  Vector2.new(left + c, topY)
                            k[2].From, k[2].To = Vector2.new(left, topY),  Vector2.new(left, topY + c)
                            k[3].From, k[3].To = Vector2.new(right, topY), Vector2.new(right - c, topY)
                            k[4].From, k[4].To = Vector2.new(right, topY), Vector2.new(right, topY + c)
                            k[5].From, k[5].To = Vector2.new(left, botY),  Vector2.new(left + c, botY)
                            k[6].From, k[6].To = Vector2.new(left, botY),  Vector2.new(left, botY - c)
                            k[7].From, k[7].To = Vector2.new(right, botY), Vector2.new(right - c, botY)
                            k[8].From, k[8].To = Vector2.new(right, botY), Vector2.new(right, botY - c)
                            for i = 1, 8 do show(k[i], true) end
                            show(s.full, false)
                        else
                            show(s.full, false)
                            for i = 1, 8 do show(s.corners[i], false) end
                        end

                        if cfg.skeleton then
                            local parts = t.parts
                            for i = 1, PART_COUNT do
                                local p = parts[i]
                                if p then sp[i], sv[i] = WorldToScreen(p.Position) else sv[i] = false end
                            end
                            for i = 1, BONE_COUNT do
                                local b, line = BONES[i], s.bones[i]
                                if sv[b[1]] and sv[b[2]] then
                                    line.From, line.To = sp[b[1]], sp[b[2]]
                                    show(line, true)
                                else
                                    show(line, false)
                                end
                            end
                        else
                            for i = 1, BONE_COUNT do show(s.bones[i], false) end
                        end

                        if cfg.tracer then
                            local oy = vp.Y
                            if cfg.tracerOrigin == "Center" then oy = vp.Y * 0.5
                            elseif cfg.tracerOrigin == "Top" then oy = 0 end
                            s.tracer.From = Vector2.new(vp.X * 0.5, oy)
                            s.tracer.To = Vector2.new(top.X, botY)
                            show(s.tracer, true)
                        else
                            show(s.tracer, false)
                        end

                        if cfg.distance then
                            setText(s.distT, math.floor(dist) .. "m")
                            s.distT.Position = Vector2.new(top.X, botY + 2)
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
    local down = keyDown(aimKeyCode())
    if cfg.aimMode == "Hold" then return down end
    if down and not aimPrevDown then aimToggled = not aimToggled end
    aimPrevDown = down
    return aimToggled
end

local function projectPart(part, center)
    if not part then return nil end
    local pt, on = WorldToScreen(part.Position)
    if not on then return nil end
    local dx, dy = pt.X - center.X, pt.Y - center.Y
    local d = math.sqrt(dx * dx + dy * dy)
    if d ~= d or d == math.huge then return nil end
    return pt, d
end

local function aimPoint(t, center)
    local parts = t.parts
    local bone = cfg.aimBone
    if bone == "Closest" then
        local bp, bd
        for i = 1, 3 do
            local pt, d = projectPart(parts[i], center)
            if pt and (not bd or d < bd) then bp, bd = pt, d end
        end
        return bp, bd
    end
    local part
    if bone == "Head" then part = parts[1] or t.head
    elseif bone == "UpperTorso" then part = parts[2] or t.root
    elseif bone == "LowerTorso" then part = parts[3] or t.root
    else part = t.root end
    return projectPart(part, center)
end

local function eligible(t, camPos, lchar)
    if t.model == lchar then return nil end
    if cfg.hideDead then
        local hp = t.hum.Health
        if type(hp) == "number" and hp <= 0 then return nil end
    end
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
    local aimVk = aimKeyCode()
    local rbxActive = (not isrbxactive) or isrbxactive()
    local modeActive = aimActive()
    local engaged = (not menuOpen) and rbxActive and modeActive

    if not engaged then
        if keyDown(aimVk) then
            dbg(string.format("key 0x%02X is down but aim is blocked: menuOpen=%s robloxActive=%s modeActive=%s mode=%s",
                aimVk, tostring(menuOpen), tostring(rbxActive), tostring(modeActive), tostring(cfg.aimMode)))
        end
        setRmb(false)
        resetAim()
        return nil, nil
    end

    local physicalRmb = ismouse2pressed and ismouse2pressed() or false
    local wantRmb = cfg.aimHoldRmb and aimVk ~= 0x02 and (rmbHeld or not physicalRmb)
    setRmb(wantRmb and true or false)

    local target, targetPt

    if cfg.aimSticky and lockModel then
        for _, t in ipairs(targets) do
            if t.model == lockModel then
                if eligible(t, camPos, lchar) then
                    local pt, d = aimPoint(t, center)
                    if pt and d <= cfg.fov * 1.5 then target, targetPt = t, pt end
                end
                break
            end
        end
    end

    if not target then
        local bestScore
        for _, t in ipairs(targets) do
            local dist = eligible(t, camPos, lchar)
            if dist then
                local pt, d = aimPoint(t, center)
                if pt and d <= cfg.fov then
                    local score = (cfg.aimPriority == "Distance") and dist or d
                    if not bestScore or score < bestScore then
                        bestScore, target, targetPt = score, t, pt
                    end
                end
            end
        end
    end

    if not target then
        dbg("key active, no target inside FOV (cached targets: " .. #targets .. ")")
        resetAim()
        return nil, nil
    end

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

local function frame(dt)
    local camera = workspace.CurrentCamera
    if not camera then return end
    local vp = camera.ViewportSize
    local center = Vector2.new(vp.X * 0.5, vp.Y * 0.5)
    local camPos = camera.CFrame.Position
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
        fovCircle.Position = center
        fovCircle.Radius = cfg.fov
    end

    local lockedModel, lockedPt
    if aimOn then
        local ok, m, p = pcall(runAim, center, camPos, lchar, dt, ui ~= nil and ui.Visible == true)
        if ok then
            lockedModel, lockedPt = m, p
        else
            setRmb(false)
            resetAim()
            reportError("aim", m)
        end
    else
        setRmb(false)
        resetAim()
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
    local dt = math.min(math.max(now - lastTick, 0), 0.1)
    lastTick = now
    local ok, err = pcall(frame, dt)
    if not ok then
        setRmb(false)
        reportError("render", err)
    end
end)

local origDestroy

local function stop()
    if not running then return end
    running = false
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
    aim:AddKeybind({Title = "Aim key", Default = cfg.aimKey, Callback = function(vk)
        cfg.aimKey = vk
        print(string.format("[Kontra] aim key set to 0x%02X", tonumber(vk) or 0))
    end})
    D(aim, "aimMouse", "Mouse button (overrides key)", {"None", "Left Mouse", "Right Mouse", "Middle Mouse", "Mouse 4", "Mouse 5"})
    T(aim, "aimHoldRmb", "Hold right mouse while aiming")
    S(aim, "aimSmooth", "Smoothing (100 = snap)", 1, 100, 1, "%")
    S(aim, "aimSens", "Mouse sensitivity", 0.1, 3, 0.05, "x")
    T(aim, "aimSticky", "Sticky target")
    T(aim, "aimHighlight", "Highlight locked target")
    T(aim, "aimSnapline", "Line to locked target")
    T(aim, "aimDebug", "Debug log (console)")

    local targeting = aimTab:AddIsland({Title = "Targeting", Column = 2, Style = checks})
    S(targeting, "aimDistance", "Max distance", 100, 10000, 100, " studs")
    D(targeting, "aimBone", "Target bone", {"Head", "UpperTorso", "LowerTorso", "HumanoidRootPart", "Closest"})
    D(targeting, "aimPriority", "Priority", {"Crosshair", "Distance"})

    local fov = aimTab:AddIsland({Title = "FOV circle", Column = 2, Style = checks})
    T(fov, "fovShow", "Show circle")
    S(fov, "fov", "Radius", 25, 600, 5, " px")
    S(fov, "fovThickness", "Thickness", 1, 5, 1)
    C(fov, "cFov", "Color")

    ui.Settings:AddButton({Title = "Unload Kontra", ButtonText = "Unload", Risk = true,
        Callback = function() stop() end})

    ui:SetConfig("kontra_v2")
    espTab:Select()
    print("[Kontra] loaded. Right Shift toggles the menu.")
end
