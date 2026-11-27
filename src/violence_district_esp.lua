--[[
    Violence District ESP
    ------------------------------------------------------------------
    Generators / teammates / killer, outlined in their own colors.

    Runtime   : Roblox executor (Solara, Delta, Wave, Xeno, Codex, ...)
    Entry     : this file, or dist/violence-district-esp.lua
    Toggle    : RightShift
    Console   : _G.VD.debug("gen"), _G.VD.rescan(), _G.VD.unload()

    The script only draws. It never touches RemoteEvents, never writes
    into the game, and works the same way every session until the game
    renames its own objects (see docs/HOW_IT_WORKS.md).
]]

local VERSION = "1.0.0"

--==================================================================--
-- Services
--==================================================================--
local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS        = game:GetService("UserInputService")
local Workspace  = game:GetService("Workspace")

local LP     = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    Camera = Workspace.CurrentCamera
end)

--==================================================================--
-- Configuration
--==================================================================--
local CONFIG = {
    Version     = VERSION,
    Enabled     = true,
    ToggleKey   = Enum.KeyCode.RightShift,

    MaxDistance = 700,          -- studs; anything further is skipped
    MaxEntities = 400,          -- hard cap on drawn entities per frame

    Show = {
        Boxes      = true,
        Names      = true,
        Distance   = true,
        Tracers    = false,
        Highlights = true,      -- 3D outline, visible through walls
    },

    Colors = {
        Generator = Color3.fromRGB(0, 255, 150),
        Teammate  = Color3.fromRGB(90, 190, 255),
        Killer    = Color3.fromRGB(255, 50, 50),
    },

    Highlight = {
        FillTransparency    = 0.75,
        OutlineTransparency = 0,
    },

    -- How often the world is re-scanned for generators / NPC killers.
    ScanInterval = 2,

    -- true  -> only players on your own team are treated as teammates
    -- false -> everyone who is not the killer is treated as a teammate
    OnlySameTeamPlayers = false,

    -- Substring patterns, case insensitive. Tune these per game using
    -- _G.VD.debug("gen") in the executor console.
    KillerTeamNames     = {
        "killer", "murderer", "hunter", "slasher", "monster",
        "beast", "infected", "zombie", "boss", "brute", "executioner",
    },
    KillerModelPatterns = {
        "killer", "murderer", "hunter", "slasher", "monster",
        "beast", "brute", "boss", "villain",
    },
    GeneratorPatterns   = {
        "generator", "genset", "fuse box", "fusebox", "fuel",
        "engine", "powerbox", "objective", "machine", "task",
    },
    PromptKeywords      = {
        "generator", "repair", "fix", "power", "fuel", "fuse", "start",
    },
}

--==================================================================--
-- Small helpers
--==================================================================--
local Drawing     = rawget(_G, "Drawing")
local HAS_DRAWING = type(Drawing) == "table"

local function lower(s)
    return string.lower(tostring(s))
end

local function matchesAny(name, patterns)
    local n = lower(name)
    for i = 1, #patterns do
        if string.find(n, patterns[i], 1, true) then
            return true
        end
    end
    return false
end

-- Not every executor exposes every Drawing property; failing silently
-- on an unsupported one is better than killing the render loop.
local function ss(obj, prop, value)
    if not obj then return end
    pcall(function()
        obj[prop] = value
    end)
end

local function newDrawing(kind)
    if not HAS_DRAWING then return nil end
    local ok, obj = pcall(Drawing.new, kind)
    if ok then return obj end
    return nil
end

local function getModelBox(model)
    local ok, cf, size = pcall(model.GetBoundingBox, model)
    if ok and typeof(cf) == "CFrame" and typeof(size) == "Vector3" then
        return cf, size
    end
    return nil
end

-- Projects the 8 corners of an oriented box onto the screen and returns
-- the 2D axis-aligned bounding rect. Returns nil if the box is mostly
-- behind the camera or off screen.
local function projectBox(cf, size)
    if not Camera then return nil end

    local minX, minY = math.huge, math.huge
    local maxX, maxY = -math.huge, -math.huge
    local count = 0

    for ix = -1, 1, 2 do
        for iy = -1, 1, 2 do
            for iz = -1, 1, 2 do
                local world = cf * Vector3.new(
                    size.X * ix * 0.5,
                    size.Y * iy * 0.5,
                    size.Z * iz * 0.5
                )
                local sp = Camera:WorldToViewportPoint(world)
                if sp.Z > 0 then
                    count = count + 1
                    if sp.X < minX then minX = sp.X end
                    if sp.X > maxX then maxX = sp.X end
                    if sp.Y < minY then minY = sp.Y end
                    if sp.Y > maxY then maxY = sp.Y end
                end
            end
        end
    end

    if count < 6 then return nil end
    return Vector2.new(minX, minY), Vector2.new(maxX - minX, maxY - minY)
end

local function isInCharacter(obj)
    local anc = obj.Parent
    while anc and anc ~= Workspace do
        if anc:IsA("Model") and Players:GetPlayerFromCharacter(anc) then
            return true
        end
        anc = anc.Parent
    end
    return false
end

--==================================================================--
-- 2D drawing pool
--==================================================================--
local visuals = {}

local function makeText(size)
    local t = newDrawing("Text")
    if not t then return nil end
    ss(t, "Size", size)
    ss(t, "Center", true)
    ss(t, "Outline", true)
    ss(t, "OutlineColor", Color3.new(0, 0, 0))
    ss(t, "Visible", false)
    ss(t, "Font", 2) -- Plex
    return t
end

local function getVisual(id)
    local v = visuals[id]
    if v then return v end

    v = {}
    if HAS_DRAWING then
        v.box = newDrawing("Square")
        ss(v.box, "Thickness", 1)
        ss(v.box, "Filled", false)
        ss(v.box, "Transparency", 1)
        ss(v.box, "Visible", false)

        v.name = makeText(14)
        v.dist = makeText(12)

        v.tracer = newDrawing("Line")
        ss(v.tracer, "Thickness", 1)
        ss(v.tracer, "Transparency", 0.7)
        ss(v.tracer, "Visible", false)
    end

    visuals[id] = v
    return v
end

local function hideVisual(v)
    if not v then return end
    ss(v.box, "Visible", false)
    ss(v.name, "Visible", false)
    ss(v.dist, "Visible", false)
    ss(v.tracer, "Visible", false)
end

local function destroyVisual(id)
    local v = visuals[id]
    if not v then return end
    for _, obj in pairs(v) do
        if obj then
            if typeof(obj) == "Instance" then
                pcall(function() obj:Destroy() end)
            else
                pcall(function() obj:Remove() end)
            end
        end
    end
    visuals[id] = nil
end

local seen = {}

local function beginFrame()
    seen = {}
end

local function touch(id)
    seen[id] = true
    return getVisual(id)
end

local function endFrame()
    local now = os.clock()
    for id, v in pairs(visuals) do
        if seen[id] then
            v.unseenSince = nil
        else
            hideVisual(v)
            if not v.unseenSince then
                v.unseenSince = now
            elseif now - v.unseenSince > 2 then
                destroyVisual(id)
            end
        end
    end
end

--==================================================================--
-- 3D outlines (Highlight)
--==================================================================--
local highlights = {} -- [adornee] = Highlight

local function makeHighlight(inst)
    local h = Instance.new("Highlight")
    h.Name = "VD_ESP"

    local ok = pcall(function()
        h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    end)
    if not ok then
        pcall(function() h:Destroy() end)
        return nil
    end

    h.Adornee = inst
    h.Parent = Camera
    highlights[inst] = h
    return h
end

local function applyHighlight(inst, color)
    local h = highlights[inst]
    if not h or h.Parent == nil or h.Adornee == nil then
        if h then
            pcall(function() h:Destroy() end)
        end
        h = makeHighlight(inst)
        if not h then return nil end
    end

    local cfg = CONFIG.Highlight
    h.FillColor           = color
    h.OutlineColor        = color
    h.FillTransparency    = cfg.FillTransparency
    h.OutlineTransparency = cfg.OutlineTransparency
    return h
end

local function clearHighlight(inst)
    local h = highlights[inst]
    if h then
        pcall(function() h:Destroy() end)
        highlights[inst] = nil
    end
end

local function clearAllHighlights()
    for inst, h in pairs(highlights) do
        pcall(function() h:Destroy() end)
        highlights[inst] = nil
    end
end

local function sweepHighlights()
    for inst, h in pairs(highlights) do
        if not inst.Parent or h.Adornee == nil then
            pcall(function() h:Destroy() end)
            highlights[inst] = nil
        end
    end
end

--==================================================================--
-- Player classification
--==================================================================--
local ATTRIBUTE_KEYS = {
    "Role", "role", "Team", "team", "IsKiller", "Killer",
    "Class", "class", "Type", "type",
}

local function attributesSayKiller(container)
    for i = 1, #ATTRIBUTE_KEYS do
        local key = ATTRIBUTE_KEYS[i]
        local ok, value = pcall(function()
            return container:GetAttribute(key)
        end)
        if ok and value ~= nil and matchesAny(value, CONFIG.KillerTeamNames) then
            return true
        end
    end
    return false
end

local function isKillerPlayer(plr)
    if plr.Team and matchesAny(plr.Team.Name, CONFIG.KillerTeamNames) then
        return true
    end
    if attributesSayKiller(plr) then
        return true
    end
    if plr.Character and attributesSayKiller(plr.Character) then
        return true
    end
    return false
end

-- Returns "killer", "teammate" or nil (hidden).
local function classifyPlayer(plr)
    if plr == LP then return nil end
    if isKillerPlayer(plr) then return "killer" end
    if CONFIG.OnlySameTeamPlayers and plr.Team ~= LP.Team then return nil end
    return "teammate"
end

--==================================================================--
-- World scan (generators + NPC killer)
--==================================================================--
local genList     = {} -- array of BasePart | Model
local genHighlights = {} -- [inst] = true
local killerNpcs  = {} -- array of Model

local function scanWorld()
    local generatorSet  = {}
    local matchedModels = {}
    local npcSet        = {}

    for _, obj in ipairs(Workspace:GetDescendants()) do
        local isModel = obj:IsA("Model")
        local isPart  = obj:IsA("BasePart")

        -- Generators matched by object name.
        if (isModel or isPart)
            and matchesAny(obj.Name, CONFIG.GeneratorPatterns)
            and not isInCharacter(obj)
        then
            if isModel then
                if not matchedModels[obj] then
                    matchedModels[obj] = true
                    generatorSet[obj] = true
                end
            else
                local underMatched = false
                local anc = obj.Parent
                while anc and anc ~= Workspace do
                    if matchedModels[anc] then
                        underMatched = true
                        break
                    end
                    anc = anc.Parent
                end
                if not underMatched then
                    generatorSet[obj] = true
                end
            end
        end

        -- Generators matched by their interaction prompt. This is the
        -- more reliable signal: it is what the game itself uses.
        if obj:IsA("ProximityPrompt") then
            local text = lower(obj.ActionText) .. " " .. lower(obj.ObjectText)
            local hit = false
            for i = 1, #CONFIG.PromptKeywords do
                if string.find(text, CONFIG.PromptKeywords[i], 1, true) then
                    hit = true
                    break
                end
            end
            if hit then
                local parent = obj.Parent
                if parent and parent:IsA("BasePart") and not isInCharacter(parent) then
                    generatorSet[parent] = true
                elseif parent and parent.Parent
                    and parent.Parent:IsA("BasePart")
                    and not isInCharacter(parent.Parent)
                then
                    generatorSet[parent.Parent] = true
                end
            end
        end

        -- NPC killer: a model in the world that is not a player character.
        if isModel
            and matchesAny(obj.Name, CONFIG.KillerModelPatterns)
            and not isInCharacter(obj)
            and not Players:GetPlayerFromCharacter(obj)
        then
            npcSet[obj] = true
        end
    end

    -- Drop generators that no longer exist or no longer match.
    for inst in pairs(genHighlights) do
        if not generatorSet[inst] or not inst.Parent then
            clearHighlight(inst)
            genHighlights[inst] = nil
        end
    end

    genList = {}
    for inst in pairs(generatorSet) do
        table.insert(genList, inst)
        genHighlights[inst] = true
        applyHighlight(inst, CONFIG.Colors.Generator)
    end

    killerNpcs = {}
    for mdl in pairs(npcSet) do
        table.insert(killerNpcs, mdl)
    end

    sweepHighlights()
end

--==================================================================--
-- HUD
--==================================================================--
local status = nil

do
    local ok, pack = pcall(function()
        local gui = Instance.new("ScreenGui")
        gui.Name = "VD_ESP"
        gui.ResetOnSpawn = false
        gui.IgnoreGuiInset = true
        gui.DisplayOrder = 999

        local label = Instance.new("TextLabel")
        label.Size = UDim2.fromOffset(320, 20)
        label.Position = UDim2.new(0, 10, 0, 8)
        label.BackgroundTransparency = 1
        label.Font = Enum.Font.Code
        label.TextSize = 13
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.TextColor3 = CONFIG.Colors.Generator
        label.TextStrokeTransparency = 0.6
        label.Text = ""
        label.Parent = gui

        gui.Parent = (gethui and gethui()) or game:GetService("CoreGui")
        return { gui = gui, label = label }
    end)
    if ok then
        status = pack
    end
end

local function updateStatus()
    if not status then return end
    status.label.Text = string.format(
        "VD ESP v%s [%s]  gens:%d  killerNPC:%d  (%s)",
        VERSION,
        CONFIG.Enabled and "ON" or "OFF",
        #genList,
        #killerNpcs,
        CONFIG.ToggleKey.Name
    )
    status.label.TextColor3 = CONFIG.Enabled and CONFIG.Colors.Generator
        or Color3.fromRGB(150, 150, 150)
end

--==================================================================--
-- Rendering
--==================================================================--
local drawnThisFrame = 0

local function drawEntity(id, cf, size, color, label)
    if drawnThisFrame >= CONFIG.MaxEntities then return end

    local v = touch(id)
    if not HAS_DRAWING or not Camera then
        hideVisual(v)
        return
    end

    local dist = (cf.Position - Camera.CFrame.Position).Magnitude
    if dist > CONFIG.MaxDistance then
        hideVisual(v)
        return
    end

    local topLeft, box = projectBox(cf, size)
    if not topLeft or box.X < 2 or box.Y < 2 then
        hideVisual(v)
        return
    end

    drawnThisFrame = drawnThisFrame + 1

    local centerX = topLeft.X + box.X * 0.5
    local bottom  = topLeft.Y + box.Y

    if CONFIG.Show.Boxes then
        ss(v.box, "Visible", true)
        ss(v.box, "Color", color)
        ss(v.box, "Size", box)
        ss(v.box, "Position", topLeft)
    else
        ss(v.box, "Visible", false)
    end

    if CONFIG.Show.Names then
        ss(v.name, "Visible", true)
        ss(v.name, "Color", color)
        ss(v.name, "Text", label)
        ss(v.name, "Position", Vector2.new(centerX, topLeft.Y - 16))
    else
        ss(v.name, "Visible", false)
    end

    if CONFIG.Show.Distance then
        ss(v.dist, "Visible", true)
        ss(v.dist, "Color", color)
        ss(v.dist, "Text", string.format("%d st", math.floor(dist)))
        ss(v.dist, "Position", Vector2.new(centerX, bottom + 2))
    else
        ss(v.dist, "Visible", false)
    end

    if CONFIG.Show.Tracers then
        local viewport = Camera.ViewportSize
        ss(v.tracer, "Visible", true)
        ss(v.tracer, "Color", color)
        ss(v.tracer, "From", Vector2.new(viewport.X * 0.5, viewport.Y))
        ss(v.tracer, "To", Vector2.new(centerX, bottom))
    else
        ss(v.tracer, "Visible", false)
    end
end

--==================================================================--
-- Main loop
--==================================================================--
local lastScan = 0

local renderConnection = RunService.RenderStepped:Connect(function()
    if not CONFIG.Enabled then return end
    if not Camera then return end

    beginFrame()
    drawnThisFrame = 0

    local now = os.clock()
    if now - lastScan >= CONFIG.ScanInterval then
        lastScan = now
        scanWorld()
        updateStatus()
    end

    -- Players
    for _, plr in ipairs(Players:GetPlayers()) do
        local kind = classifyPlayer(plr)
        if kind then
            local char = plr.Character
            local humanoid = char and char:FindFirstChildOfClass("Humanoid")
            local alive = humanoid and humanoid.Health > 0

            if char and alive then
                local cf, size = getModelBox(char)
                if cf then
                    local isKiller = (kind == "killer")
                    local color = isKiller and CONFIG.Colors.Killer or CONFIG.Colors.Teammate
                    local label = string.format(
                        "%s [%s]",
                        plr.DisplayName,
                        isKiller and "KILLER" or "ally"
                    )
                    drawEntity(plr, cf, size, color, label)

                    if CONFIG.Show.Highlights then
                        applyHighlight(char, color)
                    end
                end
            elseif char then
                -- Dead / respawning: keep the world clean.
                clearHighlight(char)
            end
        end
    end

    -- NPC killer
    for _, mdl in ipairs(killerNpcs) do
        if mdl.Parent then
            local cf, size = getModelBox(mdl)
            if cf then
                drawEntity(mdl, cf, size, CONFIG.Colors.Killer, mdl.Name .. " [KILLER]")
                if CONFIG.Show.Highlights then
                    applyHighlight(mdl, CONFIG.Colors.Killer)
                end
            end
        end
    end

    -- Generators
    for _, inst in ipairs(genList) do
        if inst.Parent then
            local cf, size
            if inst:IsA("BasePart") then
                cf, size = inst.CFrame, inst.Size
            else
                cf, size = getModelBox(inst)
            end
            if cf then
                drawEntity(inst, cf, size, CONFIG.Colors.Generator, "Generator")
            end
        end
    end

    endFrame()
end)

--==================================================================--
-- Lifecycle
--==================================================================--
local function clearAllVisuals()
    for id in pairs(visuals) do
        destroyVisual(id)
    end
end

local function setEnabled(state)
    CONFIG.Enabled = state
    if not state then
        clearAllVisuals()
        clearAllHighlights()
    else
        lastScan = 0
    end
    updateStatus()
    print(string.format("[VD ESP] %s", state and "enabled" or "disabled"))
end

local function unload()
    if renderConnection then
        renderConnection:Disconnect()
        renderConnection = nil
    end
    clearAllVisuals()
    clearAllHighlights()
    if status then
        pcall(function() status.gui:Destroy() end)
        status = nil
    end
    _G.VD = nil
    print("[VD ESP] unloaded")
end

UIS.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if input.KeyCode == CONFIG.ToggleKey then
        setEnabled(not CONFIG.Enabled)
    end
end)

--==================================================================--
-- Public API
--==================================================================--
_G.VD = {
    version = VERSION,
    config  = CONFIG,

    toggle  = function() setEnabled(not CONFIG.Enabled) end,
    enable  = function() setEnabled(true) end,
    disable = function() setEnabled(false) end,
    unload  = unload,

    rescan = function()
        scanWorld()
        updateStatus()
        print(string.format("[VD ESP] rescan: %d generators, %d killer NPCs", #genList, #killerNpcs))
    end,

    -- Prints workspace object names containing `keyword`, so you can tune
    -- CONFIG.GeneratorPatterns / CONFIG.KillerModelPatterns after a game
    -- update. Call with no argument to list everything (capped).
    debug = function(keyword)
        local needle = lower(keyword or "")
        local count = 0
        for _, obj in ipairs(Workspace:GetDescendants()) do
            if obj:IsA("Model") or obj:IsA("BasePart") then
                if needle == "" or string.find(lower(obj.Name), needle, 1, true) then
                    print(obj.ClassName, obj:GetFullName())
                    count = count + 1
                    if count >= 80 then
                        print("... truncated")
                        break
                    end
                end
            end
        end
        print("[VD ESP] matches:", count)
    end,

    -- Shows every object that currently has a ProximityPrompt, which is
    -- where generators usually hide.
    prompts = function()
        local count = 0
        for _, obj in ipairs(Workspace:GetDescendants()) do
            if obj:IsA("ProximityPrompt") then
                print(
                    obj:GetFullName(),
                    "| action: " .. tostring(obj.ActionText),
                    "| object: " .. tostring(obj.ObjectText)
                )
                count = count + 1
                if count >= 80 then
                    print("... truncated")
                    break
                end
            end
        end
        print("[VD ESP] prompts:", count)
    end,
}

if not HAS_DRAWING then
    warn("[VD ESP] Drawing is unavailable in this executor; only Highlight outlines will work.")
end

scanWorld()
updateStatus()
print(string.format(
    "[VD ESP] v%s loaded. RightShift toggles. Tuning: _G.VD.debug('gen') / _G.VD.prompts()",
    VERSION
))
