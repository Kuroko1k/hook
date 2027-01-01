local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local LocalPlayer = Players.LocalPlayer
local Workspace = workspace

print("[LOOT] start")

-- ====== НАСТРОЙКИ ======
local CHECK_INTERVAL = 1.0
local SOUND_FILE = "C:\\Users\\Administrator\\Documents\\getagrip\\digital-droplet.mp3" -- путь к локальному mp3 (для getcustomasset)
local SOUND_FALLBACK_ID = "" -- запасной вариант: "rbxassetid://1234567890" (если локальный файл не загрузился)
local SOUND_VOLUME = 0.5
local SOUND_COOLDOWN = 0.5 -- минимальный интервал между звуками (сек)
local RARE_SOUND_FILE = "" -- путь к своему mp3 для звука выпадения редкого; пусто = тот же файл, что SOUND_FILE
local RARE_SOUND_VOLUME = 0.7
local RARE_SOUND_COOLDOWN = 0.3 -- минимальный интервал между звуками выпадения (сек)
local NOTIFY_DURATION = 2.0 -- сколько секунд показывать уведомление о редкой находке
local GOLD_COLOR = Color3.fromRGB(255, 200, 60)
local RARE_ITEMS = { GP7 = true, GP5 = true, GP4 = true } -- названия редких предметов в ящиках
-- стили редких предметов: цвет надписи/эффекта, цвет обводки текста, тон звука, число частиц
local RARE_STYLES = {
    GP7 = { color = Color3.fromRGB(255, 200, 60), stroke = Color3.fromRGB(80, 50, 0),   pitch = 1.00, particles = 90,  speed = 1.0 }, -- золотой
    GP5 = { color = Color3.fromRGB(190, 90, 255), stroke = Color3.fromRGB(55, 15, 95),  pitch = 1.15, particles = 120, speed = 1.15 }, -- фиолетовый
    GP4 = { color = Color3.fromRGB(90, 200, 255), stroke = Color3.fromRGB(10, 55, 100), pitch = 1.30, particles = 150, speed = 1.3 }, -- голубой
}
local RARE_SHELTER_NAMES = { BombShelter1 = true, BombShelter2 = true, BunkerShelter2 = true } -- только в крейтах этих бункеров
local UNLOOTED_COLOR = Color3.fromRGB(60, 255, 120)
local LOOTED_COLOR   = Color3.fromRGB(200, 60, 60)
local UNKNOWN_COLOR  = Color3.fromRGB(140, 140, 140)
local SCRAP_COLOR    = Color3.fromRGB(255, 180, 60)
local BB1_COLOR      = Color3.fromRGB(60, 180, 255)
local BB2_COLOR      = Color3.fromRGB(180, 120, 255)
local VENT2_COLOR    = Color3.fromRGB(80, 255, 180)
local CRATE_COLOR    = Color3.fromRGB(255, 100, 100)
local BUNKER_SCRAP_COLOR = Color3.fromRGB(255, 220, 80)
local BG_DARK        = Color3.fromRGB(10, 10, 10)
local TEXT_MAIN      = Color3.fromRGB(235, 235, 235)
local BLACK          = Color3.fromRGB(0, 0, 0)

-- состояния бб 2 / двери бб 2
local STATE_UNKNOWN  = 0 -- объекты не найдены/не загружены — нельзя сказать, залутано или нет
local STATE_UNLOOTED = 1 -- не залутано
local STATE_LOOTED   = 2 -- залутано

local ventESP = {}
local vent2ESP = nil
local scrapESP = {}
local ventCache = {}
local bb2ESP = nil
local crateESP = {}
local bunkerScrapESP = {}
local destroyed = false
local ventEverSeen = false -- видели ли мы хоть один незалутанный вентиль

local ventText, ventDot
local vent2Text, vent2Dot
local bb2Text, bb2Dot
local rareNotifyLabel = nil
local rareNotifyGradient = nil
local rareFlashStroke = nil
local addedConn

local bombShelter = nil
local abandHouse = nil
local bunker2 = nil

-- кэш найденных контейнеров/частей: чтобы не искать их рекурсивно каждый тик
local cache = {}

local function corner(parent, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 8)
    c.Parent = parent
    return c
end

local function cachedChild(key, parent, name)
    local ref = cache[key]
    if ref and ref.Parent and (not parent or ref:IsDescendantOf(parent)) then
        return ref
    end
    ref = nil
    if parent then
        ref = parent:FindFirstChild(name, true)
    end
    cache[key] = ref
    return ref
end

-- ====== ЗВУК УВЕДОМЛЕНИЯ О ЛУТЕ ======
local lootSound = nil
local lastLootSet = {}
local lastSoundTime = 0

local function loadSoundId(file)
    file = file or SOUND_FILE
    local destName = file:match("[^\\/]+$") or "loot.mp3"
    local candidates = { file, "file:///" .. file:gsub("\\", "/") }
    if getcustomasset then
        -- 1) пробуем напрямую (в некоторых executor'ах работает абсолютный путь)
        for _, p in ipairs(candidates) do
            local ok, res = pcall(getcustomasset, p)
            if ok and type(res) == "string" and res ~= "" then
                return res
            end
        end
        -- 2) копируем файл в workspace executor'а и берём по имени
        if copyfile then
            local okCopy = pcall(copyfile, file, destName)
            if okCopy then
                local ok, res = pcall(getcustomasset, destName)
                if ok and type(res) == "string" and res ~= "" then
                    return res
                end
            end
        end
        -- 3) через readfile/writefile
        if readfile and writefile then
            local okR, data = pcall(readfile, file)
            if okR and data then
                local okW = pcall(writefile, destName, data)
                if okW then
                    local ok, res = pcall(getcustomasset, destName)
                    if ok and type(res) == "string" and res ~= "" then
                        return res
                    end
                end
            end
        end
    end
    if SOUND_FALLBACK_ID ~= "" then return SOUND_FALLBACK_ID end
    return nil
end

local function initLootSound()
    local id = loadSoundId(SOUND_FILE)
    if not id then
        warn("[LOOT] звук не загружен: " .. SOUND_FILE .. " (укажите SOUND_FALLBACK_ID)")
        return
    end
    local s = Instance.new("Sound")
    s.Name = "LootNotifySound"
    s.SoundId = id
    s.Volume = SOUND_VOLUME
    s.Looped = false
    s.Parent = SoundService
    lootSound = s
    print("[LOOT] звук загружен: " .. tostring(id))
end

-- ====== ЗВУК ВЫПАДЕНИЯ РЕДКОГО ПРЕДМЕТА ======
-- шаблон Sound, на каждое воспроизведение клонируется (чтобы звуки не перебивали друг друга)
local rareSoundTemplate = nil
local rareLastSoundTime = 0
local rareSoundClones = {}

local function initRareSound()
    local file = RARE_SOUND_FILE
    if not file or file == "" then file = SOUND_FILE end
    local id = loadSoundId(file)
    if not id then
        warn("[LOOT] звук выпадения не загружен: " .. tostring(file))
        return
    end
    local s = Instance.new("Sound")
    s.Name = "RareDropSound"
    s.SoundId = id
    s.Volume = RARE_SOUND_VOLUME
    s.Looped = false
    rareSoundTemplate = s
    print("[LOOT] звук выпадения загружен: " .. tostring(id))
end

local function playRareDropSound(style)
    if not rareSoundTemplate then return end
    local now = tick()
    if now - rareLastSoundTime < RARE_SOUND_COOLDOWN then return end
    rareLastSoundTime = now

    local function play(pitch, volume, delaySec)
        task.delay(delaySec or 0, function()
            if destroyed or not rareSoundTemplate then return end
            local s = rareSoundTemplate:Clone()
            s.PlaybackSpeed = pitch
            s.Volume = volume
            s.Parent = SoundService
            table.insert(rareSoundClones, s)
            s:Play()
            s.Ended:Connect(function()
                for i = #rareSoundClones, 1, -1 do
                    if rareSoundClones[i] == s then table.remove(rareSoundClones, i) end
                end
                if s and s.Parent then s:Destroy() end
            end)
            task.delay(5, function()
                if s and s.Parent then s:Destroy() end
            end)
        end)
    end

    -- основной «дроп» + два отголоска, тон зависит от редкости (GP4 выше, GP5 средний, GP7 базовый)
    play(style.pitch, RARE_SOUND_VOLUME, 0)
    play(style.pitch * 1.5, RARE_SOUND_VOLUME * 0.55, 0.11)
    play(style.pitch * 2.0, RARE_SOUND_VOLUME * 0.35, 0.22)
end

local function clearRareSounds()
    for _, s in ipairs(rareSoundClones) do
        if s and s.Parent then s:Destroy() end
    end
    rareSoundClones = {}
end

-- ====== РЕДКИЕ НАХОДКИ (GP7 / GP5 / GP4) ======
local rareSeen = setmetatable({}, { __mode = "k" })
local rareNotifyToken = 0
local rareFx = {} -- активные эффекты в мире (удаляются при выгрузке)

local function getObjPosition(obj)
    if not obj then return nil end
    if obj:IsA("BasePart") then return obj.Position end
    if obj:IsA("Model") then
        if obj.PrimaryPart then return obj.PrimaryPart.Position end
        local ok, pivot = pcall(function() return obj:GetPivot().Position end)
        if ok and pivot then return pivot end
        local part = obj:FindFirstChildWhichIsA("BasePart", true)
        if part then return part.Position end
    end
    return nil
end

-- эффект в мире: цветная подсветка предмета + вспышка света + сноп искр
local function spawnRareWorldEffect(obj, style)
    if not obj or not obj.Parent then return end
    local pos = getObjPosition(obj)
    if not pos then return end
    local color = style.color

    local hl = Instance.new("Highlight")
    hl.Name = "RareHighlight"
    hl.FillColor = color
    hl.FillTransparency = 0.35
    hl.OutlineColor = color
    hl.OutlineTransparency = 0
    pcall(function() hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop end)
    hl.Adornee = obj
    hl.Parent = obj

    local anchor = Instance.new("Part")
    anchor.Name = "RareFxAnchor"
    anchor.Anchored = true
    anchor.CanCollide = false
    anchor.CanQuery = false
    anchor.CanTouch = false
    anchor.Transparency = 1
    anchor.Size = Vector3.new(0.4, 0.4, 0.4)
    anchor.Position = pos
    anchor.Parent = Workspace

    local light = Instance.new("PointLight")
    light.Color = color
    light.Range = 18
    light.Brightness = 3
    light.Parent = anchor

    -- две вспышки: основная + светлее (для объёма)
    local emitter = Instance.new("ParticleEmitter")
    local lightColor = color:Lerp(Color3.new(1, 1, 1), 0.45)
    emitter.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, color),
        ColorSequenceKeypoint.new(0.5, lightColor),
        ColorSequenceKeypoint.new(1, color),
    })
    emitter.LightEmission = 1
    emitter.Size = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.75),
        NumberSequenceKeypoint.new(1, 0),
    })
    emitter.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0),
        NumberSequenceKeypoint.new(0.6, 0.15),
        NumberSequenceKeypoint.new(1, 1),
    })
    local spd = style.speed or 1
    emitter.Lifetime = NumberRange.new(0.6, 1.2)
    emitter.Speed = NumberRange.new(6 * spd, 12 * spd)
    emitter.SpreadAngle = Vector2.new(180, 180)
    emitter.Rate = 0
    emitter.Parent = anchor
    emitter:Emit(style.particles or 90)

    table.insert(rareFx, hl)
    table.insert(rareFx, anchor)

    task.delay(1.6, function()
        if anchor and anchor.Parent then anchor:Destroy() end
        if hl and hl.Parent then
            local tw = TweenService:Create(hl, TweenInfo.new(0.6), {
                FillTransparency = 1,
                OutlineTransparency = 1,
            })
            tw:Play()
            task.delay(0.7, function()
                if hl and hl.Parent then hl:Destroy() end
            end)
        end
    end)
end

local function clearRareFx()
    for _, inst in ipairs(rareFx) do
        if inst and inst.Parent then inst:Destroy() end
    end
    rareFx = {}
end

local function showRareNotify(name, style)
    if not rareNotifyLabel then return end
    rareNotifyToken += 1
    local token = rareNotifyToken
    local label = rareNotifyLabel

    label.Text = "НАЙДЕН " .. name
    label.TextTransparency = 0
    label.TextStrokeTransparency = 0
    label.TextColor3 = style.color
    label.TextStrokeColor3 = style.stroke
    label.Size = UDim2.new(0, 700, 0, 74)
    label.Position = UDim2.new(0.5, -350, 0, 58)

    -- цвет пробегающего блика под редкость (GP7 — золотой, GP5 — фиолетовый, GP4 — голубой)
    if rareNotifyGradient then
        local base = style.color
        local lightCol = base:Lerp(Color3.new(1, 1, 1), 0.6)
        rareNotifyGradient.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, base),
            ColorSequenceKeypoint.new(0.35, lightCol),
            ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 255, 255)),
            ColorSequenceKeypoint.new(0.65, lightCol),
            ColorSequenceKeypoint.new(1, base),
        })
        rareNotifyGradient.Offset = Vector2.new(-1, 0)
    end

    -- выпрыгивание (pop-in)
    TweenService:Create(label, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
        Size = UDim2.new(0, 520, 0, 54),
        Position = UDim2.new(0.5, -260, 0, 70),
    }):Play()

    -- вспышка по краям экрана (цвет под редкость)
    if rareFlashStroke then
        rareFlashStroke.Color = style.color
        rareFlashStroke.Transparency = 0.15
        TweenService:Create(rareFlashStroke, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
            Transparency = 1,
        }):Play()
    end

    -- пробегающий блик по тексту
    if rareNotifyGradient then
        task.spawn(function()
            while token == rareNotifyToken do
                rareNotifyGradient.Offset = Vector2.new(-1, 0)
                TweenService:Create(rareNotifyGradient, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), {
                    Offset = Vector2.new(1, 0),
                }):Play()
                task.wait(1.05)
            end
        end)
    end

    -- исчезновение
    task.delay(NOTIFY_DURATION, function()
        if token ~= rareNotifyToken or not rareNotifyLabel then return end
        rareNotifyToken += 1 -- останавливаем блик
        local fade = TweenService:Create(label, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
            TextTransparency = 1,
            TextStrokeTransparency = 1,
            Size = UDim2.new(0, 420, 0, 44),
            Position = UDim2.new(0.5, -210, 0, 76),
        })
        fade:Play()
    end)
end

-- предмет лежит в крейтах (SpawnedBunkerCrates) внутри BombShelter1/BombShelter2/BunkerShelter2?
-- когда предмет берут в руки, он уходит из крейтов (в персонажа/рюкзак) — эффект не срабатывает
local function isInsideRareCrate(obj)
    local node = obj.Parent
    local crates = false
    local shelter = false
    while node and node ~= Workspace do
        if not crates and node.Name == "SpawnedBunkerCrates" then
            crates = true
        elseif not shelter and RARE_SHELTER_NAMES[node.Name] then
            shelter = true
        end
        node = node.Parent
    end
    return crates and shelter
end

local function checkRare(obj)
    if not RARE_ITEMS[obj.Name] then return end
    if not isInsideRareCrate(obj) then return end
    if rareSeen[obj] then return end
    rareSeen[obj] = true
    local style = RARE_STYLES[obj.Name] or RARE_STYLES.GP7
    spawnRareWorldEffect(obj, style)
    showRareNotify(obj.Name, style)
    playRareDropSound(style)
end

-- ====== ВЕНТИЛЯЦИЯ ("бб") ======
local function isVentUnlooted(vent)
    for _, child in ipairs(vent:GetChildren()) do
        if child.Name == "Part" then return true end
    end
    return false
end

local function scanVents()
    ventCache = {}
    for _, obj in ipairs(Workspace:GetDescendants()) do
        if obj.Name == "Vent" and obj:IsA("Model") and isVentUnlooted(obj) then
            ventCache[obj] = true
        end
        if RARE_ITEMS[obj.Name] then
            checkRare(obj)
        end
    end
end

local function clearVentESP()
    for obj, data in pairs(ventESP) do
        if data.Highlight then data.Highlight:Destroy() end
        if data.Billboard then data.Billboard:Destroy() end
        ventESP[obj] = nil
    end
end

local function updateVentESP()
    local valid = {}
    for vent in pairs(ventCache) do
        if not vent.Parent then
            ventCache[vent] = nil -- удалён из мира
        elseif not isVentUnlooted(vent) then
            ventCache[vent] = nil -- залутано
            ventEverSeen = true
        else
            ventEverSeen = true
            valid[vent] = true
            if not ventESP[vent] then
                local highlight = Instance.new("Highlight")
                highlight.Name = "VentHighlight"
                highlight.FillColor = UNLOOTED_COLOR
                highlight.FillTransparency = 0.5
                highlight.OutlineColor = UNLOOTED_COLOR
                highlight.OutlineTransparency = 0
                pcall(function() highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop end)
                highlight.Adornee = vent
                highlight.Parent = vent

                local billboard = Instance.new("BillboardGui")
                billboard.Name = "VentESP"
                billboard.Adornee = vent
                billboard.Size = UDim2.new(0, 130, 0, 30)
                billboard.StudsOffset = Vector3.new(0, 3, 0)
                billboard.AlwaysOnTop = true
                billboard.MaxDistance = math.huge
                billboard.Parent = vent

                local label = Instance.new("TextLabel")
                label.Size = UDim2.new(1, 0, 1, 0)
                label.BackgroundTransparency = 1
                label.Text = "НЕ ЗАЛУТАНО"
                label.TextColor3 = UNLOOTED_COLOR
                label.TextStrokeTransparency = 0
                label.TextStrokeColor3 = BLACK
                label.Font = Enum.Font.SourceSansBold
                label.TextScaled = true
                label.Parent = billboard

                ventESP[vent] = { Highlight = highlight, Billboard = billboard, Label = label }
            end
        end
    end

    for obj, data in pairs(ventESP) do
        if not valid[obj] or not obj.Parent then
            if data.Highlight then data.Highlight:Destroy() end
            if data.Billboard then data.Billboard:Destroy() end
            ventESP[obj] = nil
        end
    end

    return valid
end

-- ====== ПОИСК TunnelTop в BunkerShelter2 ======
-- в игре он называется "TunnelTop" и лежит в BunkerShelter2 > Structure > Surface > TunnelOfDeath > TunnelTop
local function findTunnelTop(root)
    if not root then return nil end
    local fallback = nil
    for _, desc in ipairs(root:GetDescendants()) do
        if desc:IsA("Model") or desc:IsA("BasePart") then
            local n = string.lower(desc.Name)
            if n == "tunneltop" or n == "tunnel top" then
                if desc.Parent and desc.Parent.Name == "TunnelOfDeath" then
                    return desc
                end
                if not fallback then
                    fallback = desc
                end
            end
        end
    end
    return fallback
end

-- ====== ВЕНТИЛЯЦИЯ 2 ("бб 2" -> TunnelTop) ======
local function clearVent2ESP()
    if vent2ESP then
        if vent2ESP.Highlight then vent2ESP.Highlight:Destroy() end
        if vent2ESP.Billboard then vent2ESP.Billboard:Destroy() end
        vent2ESP = nil
    end
end

-- ищем Vent в BunkerShelter2: сначала в Entrance, потом по всему бункеру
local function findBunker2Vent(bunker)
    local entrance = bunker:FindFirstChild("Entrance", true)
    local vent = entrance and entrance:FindFirstChild("Vent", true)
    if vent then return vent end

    -- запасной поиск: приоритет вентилю с Hitbox (не залутан)
    local anyVent = nil
    for _, desc in ipairs(bunker:GetDescendants()) do
        if desc.Name == "Vent" and desc:IsA("Model") then
            if desc:FindFirstChild("Hitbox", true) then
                return desc
            end
            anyVent = anyVent or desc
        end
    end
    return anyVent
end

local function updateVent2ESP()
    if not bunker2 or not bunker2.Parent then
        bunker2 = Workspace:FindFirstChild("BunkerShelter2", true)
        cache.bunkerEntrance = nil
        cache.bunkerVent = nil
        cache.vent2Hitbox = nil
        cache.vent2Target = nil
    end
    if not bunker2 then
        clearVent2ESP()
        return STATE_UNKNOWN
    end

    local entrance = cachedChild("bunkerEntrance", bunker2, "Entrance")
    local vent = entrance and cachedChild("bunkerVent", entrance, "Vent")
    if not (vent and vent.Parent) then
        vent = findBunker2Vent(bunker2)
        cache.bunkerVent = vent
    end
    if not vent then
        clearVent2ESP()
        return STATE_UNKNOWN
    end

    -- Hitbox лежит прямо в Vent и существует только пока вентиляция не залутана
    local hitbox = cachedChild("vent2Hitbox", vent, "Hitbox")
    if not hitbox then
        clearVent2ESP()
        return STATE_LOOTED
    end

    -- не залутано -> подсвечиваем TunnelTop
    local target = cache.vent2Target
    if not (target and target.Parent) then
        local tunnelOfDeath = bunker2:FindFirstChild("TunnelOfDeath", true)
        target = findTunnelTop(tunnelOfDeath) or findTunnelTop(bunker2)
        cache.vent2Target = target
    end
    if not target then
        -- Hitbox на месте (не залутано), но TunnelTop ещё не прогрузился — подсветится, когда появится
        clearVent2ESP()
        return STATE_UNLOOTED
    end

    if not vent2ESP or vent2ESP.Adornee ~= target or not vent2ESP.Billboard or not vent2ESP.Billboard.Parent then
        clearVent2ESP()

        local highlight = Instance.new("Highlight")
        highlight.Name = "Vent2Highlight"
        highlight.FillColor = VENT2_COLOR
        highlight.FillTransparency = 0.5
        highlight.OutlineColor = VENT2_COLOR
        highlight.OutlineTransparency = 0
        pcall(function() highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop end)
        highlight.Adornee = target
        highlight.Parent = target

        local billboard = Instance.new("BillboardGui")
        billboard.Name = "Vent2ESP"
        billboard.Adornee = target
        billboard.Size = UDim2.new(0, 130, 0, 30)
        billboard.StudsOffset = Vector3.new(0, 3, 0)
        billboard.AlwaysOnTop = true
        billboard.MaxDistance = math.huge
        billboard.Parent = target

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, 0, 1, 0)
        label.BackgroundTransparency = 1
        label.Text = "НЕ ЗАЛУТАНО"
        label.TextColor3 = VENT2_COLOR
        label.TextStrokeTransparency = 0
        label.TextStrokeColor3 = BLACK
        label.Font = Enum.Font.SourceSansBold
        label.TextScaled = true
        label.Parent = billboard

        vent2ESP = {
            Highlight = highlight,
            Billboard = billboard,
            Label = label,
            Adornee = target
        }
    end

    return STATE_UNLOOTED
end

-- ====== ЛОМ (бб 1 + дом) ======
local function collectScrapFrom(container)
    local list = {}
    if container then
        for _, obj in ipairs(container:GetChildren()) do
            if obj:IsA("Model") and string.match(obj.Name, "^MetalScrap%d+$") then
                table.insert(list, obj)
            end
        end
    end
    return list
end

local function clearScrapESP()
    for obj, data in pairs(scrapESP) do
        if data.Highlight then data.Highlight:Destroy() end
        scrapESP[obj] = nil
    end
end

local function updateScrapESP()
    if not bombShelter or not bombShelter.Parent then
        bombShelter = Workspace:FindFirstChild("BombShelter1", true)
        cache.bb1Scrap = nil
    end
    if not abandHouse or not abandHouse.Parent then
        abandHouse = Workspace:FindFirstChild("AbandonedHouse", true)
        cache.houseScrap = nil
    end

    local valid = {}
    local bb1Count = 0
    local houseCount = 0

    local function process(list)
        for _, obj in ipairs(list) do
            valid[obj] = true
            if not scrapESP[obj] then
                local highlight = Instance.new("Highlight")
                highlight.Name = "ScrapHighlight"
                highlight.FillColor = SCRAP_COLOR
                highlight.FillTransparency = 0.5
                highlight.OutlineColor = SCRAP_COLOR
                highlight.OutlineTransparency = 0
                pcall(function() highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop end)
                highlight.Adornee = obj
                highlight.Parent = obj
                scrapESP[obj] = { Highlight = highlight }
            end
        end
    end

    local bb1Scrap = cachedChild("bb1Scrap", bombShelter, "SpawnedScrap")
    local bb1List = collectScrapFrom(bb1Scrap)
    bb1Count = #bb1List
    process(bb1List)

    local houseScrap = cachedChild("houseScrap", abandHouse, "SpawnedScrap")
    local houseList = collectScrapFrom(houseScrap)
    houseCount = #houseList
    process(houseList)

    for obj, data in pairs(scrapESP) do
        if not valid[obj] or not obj.Parent then
            if data.Highlight then data.Highlight:Destroy() end
            scrapESP[obj] = nil
        end
    end

    return bb1Count, houseCount
end

-- ====== ДВЕРЬ ББ 2 (Body) ======
local function clearBB2ESP()
    if bb2ESP then
        if bb2ESP.Highlight then bb2ESP.Highlight:Destroy() end
        if bb2ESP.Billboard then bb2ESP.Billboard:Destroy() end
        bb2ESP = nil
    end
end

local function updateBB2ESP()
    if not bunker2 or not bunker2.Parent then
        bunker2 = Workspace:FindFirstChild("BunkerShelter2", true)
        cache.bb2DoorSystem = nil
        cache.bb2Latch = nil
        cache.bb2Body = nil
    end
    if not bunker2 then
        clearBB2ESP()
        return STATE_UNKNOWN
    end

    local doorSystem = cachedChild("bb2DoorSystem", bunker2, "DoorSystem")
    if not doorSystem then
        clearBB2ESP()
        return STATE_UNKNOWN
    end

    -- дверная система есть; замок/тело исчезают, когда дверь залутана
    local latch = cachedChild("bb2Latch", doorSystem, "LatchPadlock")
    local body = cachedChild("bb2Body", latch, "Body")

    if not body then
        clearBB2ESP()
        return STATE_LOOTED
    end

    if not bb2ESP or bb2ESP.Adornee ~= body or not bb2ESP.Billboard or not bb2ESP.Billboard.Parent then
        clearBB2ESP()
        local highlight = Instance.new("Highlight")
        highlight.Name = "BB2Highlight"
        highlight.FillColor = BB2_COLOR
        highlight.FillTransparency = 0.5
        highlight.OutlineColor = BB2_COLOR
        highlight.OutlineTransparency = 0
        pcall(function() highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop end)
        highlight.Adornee = body
        highlight.Parent = body

        local billboard = Instance.new("BillboardGui")
        billboard.Name = "BB2ESP"
        billboard.Adornee = body
        billboard.Size = UDim2.new(0, 130, 0, 30)
        billboard.StudsOffset = Vector3.new(0, 2, 0)
        billboard.AlwaysOnTop = true
        billboard.MaxDistance = math.huge
        billboard.Parent = body

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, 0, 1, 0)
        label.BackgroundTransparency = 1
        label.Text = "НЕ ЗАЛУТАНО"
        label.TextColor3 = BB2_COLOR
        label.TextStrokeTransparency = 0
        label.TextStrokeColor3 = BLACK
        label.Font = Enum.Font.SourceSansBold
        label.TextScaled = true
        label.Parent = billboard

        bb2ESP = {
            Highlight = highlight,
            Billboard = billboard,
            Label = label,
            Adornee = body
        }
    end

    return STATE_UNLOOTED
end

-- ====== WEAPONS CRATE ======
local function clearCrateESP()
    for obj, data in pairs(crateESP) do
        if data.Highlight then data.Highlight:Destroy() end
        crateESP[obj] = nil
    end
end

local function updateCrateESP()
    if not bombShelter or not bombShelter.Parent then
        bombShelter = Workspace:FindFirstChild("BombShelter1", true)
        cache.bb1Scrap = nil
        cache.crates = nil
    end
    if not bunker2 or not bunker2.Parent then
        bunker2 = Workspace:FindFirstChild("BunkerShelter2", true)
        cache.crates = nil
    end

    local container = cache.crates
    if not (container and container.Parent) then
        container = bombShelter and bombShelter:FindFirstChild("SpawnedBunkerCrates", true)
        if not container and bunker2 then
            container = bunker2:FindFirstChild("SpawnedBunkerCrates", true)
        end
        cache.crates = container
    end

    if not container then
        clearCrateESP()
        return 0
    end

    local valid = {}

    for _, obj in ipairs(container:GetChildren()) do
        if obj.Name == "WeaponsCrate" and obj:IsA("Model") then
            valid[obj] = true
            if not crateESP[obj] then
                local highlight = Instance.new("Highlight")
                highlight.Name = "CrateHighlight"
                highlight.FillColor = CRATE_COLOR
                highlight.FillTransparency = 1 -- без заливки, чтобы было видно, что лежит внутри ящика
                highlight.OutlineColor = CRATE_COLOR
                highlight.OutlineTransparency = 0
                pcall(function() highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop end)
                highlight.Adornee = obj
                highlight.Parent = obj
                crateESP[obj] = { Highlight = highlight }
            end
        end
    end

    for obj, data in pairs(crateESP) do
        if not valid[obj] or not obj.Parent then
            if data.Highlight then data.Highlight:Destroy() end
            crateESP[obj] = nil
        end
    end

    local count = 0
    for _ in pairs(valid) do count += 1 end
    return count
end

-- ====== METAL SCRAP в BunkerShelter2 ======
local function clearBunkerScrapESP()
    for obj, data in pairs(bunkerScrapESP) do
        if data.Highlight then data.Highlight:Destroy() end
        bunkerScrapESP[obj] = nil
    end
end

local function updateBunkerScrapESP()
    if not bunker2 or not bunker2.Parent then
        bunker2 = Workspace:FindFirstChild("BunkerShelter2", true)
        cache.bunkerScrap = nil
    end
    if not bunker2 then
        clearBunkerScrapESP()
        return 0
    end

    local spawnedScrap = cachedChild("bunkerScrap", bunker2, "SpawnedScrap")
    if not spawnedScrap then
        clearBunkerScrapESP()
        return 0
    end

    local valid = {}

    for _, obj in ipairs(spawnedScrap:GetChildren()) do
        if obj:IsA("Model") and string.match(obj.Name, "^MetalScrap%d+$") then
            valid[obj] = true
            if not bunkerScrapESP[obj] then
                local highlight = Instance.new("Highlight")
                highlight.Name = "BunkerScrapHighlight"
                highlight.FillColor = BUNKER_SCRAP_COLOR
                highlight.FillTransparency = 0.5
                highlight.OutlineColor = BUNKER_SCRAP_COLOR
                highlight.OutlineTransparency = 0
                pcall(function() highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop end)
                highlight.Adornee = obj
                highlight.Parent = obj
                bunkerScrapESP[obj] = { Highlight = highlight }
            end
        end
    end

    for obj, data in pairs(bunkerScrapESP) do
        if not valid[obj] or not obj.Parent then
            if data.Highlight then data.Highlight:Destroy() end
            bunkerScrapESP[obj] = nil
        end
    end

    local count = 0
    for _ in pairs(valid) do count += 1 end
    return count
end

-- ====== ПОЛНОЕ ОТКЛЮЧЕНИЕ (крестик на HUD) ======
local function shutdown()
    if destroyed then return end
    destroyed = true
    clearVentESP()
    clearVent2ESP()
    clearScrapESP()
    clearBB2ESP()
    clearCrateESP()
    clearBunkerScrapESP()
    rareNotifyToken += 1
    clearRareFx()
    clearRareSounds()
    if rareSoundTemplate then rareSoundTemplate:Destroy() rareSoundTemplate = nil end
    if lootSound then lootSound:Destroy() lootSound = nil end
    if addedConn then addedConn:Disconnect() addedConn = nil end
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    if pg then
        local hud = pg:FindFirstChild("LootHUD")
        if hud then hud:Destroy() end
    end
    print("[LOOT] скрипт остановлен (крестик)")
end

-- ====== HUD ======
local function createHUD()
    local parent = LocalPlayer:WaitForChild("PlayerGui")
    local gui = Instance.new("ScreenGui")
    gui.Name = "LootHUD"
    gui.ResetOnSpawn = false
    gui.Parent = parent

    local win = Instance.new("Frame")
    win.Size = UDim2.new(0, 250, 0, 78)
    win.Position = UDim2.new(0, 20, 0, 20)
    win.BackgroundColor3 = BG_DARK
    win.BackgroundTransparency = 0.15
    win.BorderSizePixel = 0
    win.Active = true
    win.Parent = gui
    corner(win, 8)

    local function makeRow(yPos)
        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, -12, 0, 22)
        row.Position = UDim2.new(0, 6, 0, yPos)
        row.BackgroundTransparency = 1
        row.Parent = win

        local dot = Instance.new("Frame")
        dot.Size = UDim2.new(0, 10, 0, 10)
        dot.Position = UDim2.new(0, 2, 0.5, -5)
        dot.BackgroundColor3 = Color3.fromRGB(60, 60, 60)
        dot.BorderSizePixel = 0
        dot.Parent = row
        corner(dot, 5)

        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(1, -18, 1, 0)
        lbl.Position = UDim2.new(0, 18, 0, 0)
        lbl.BackgroundTransparency = 1
        lbl.Text = "..."
        lbl.TextColor3 = TEXT_MAIN
        lbl.Font = Enum.Font.SourceSansBold
        lbl.TextSize = 10
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = row

        return dot, lbl
    end

    ventDot, ventText = makeRow(4)
    vent2Dot, vent2Text = makeRow(26)
    bb2Dot, bb2Text = makeRow(48)

    -- крестик закрытия HUD (справа сверху): отключает все функции и убирает HUD
    local closeBtn = Instance.new("TextButton")
    closeBtn.Name = "CloseButton"
    closeBtn.Size = UDim2.new(0, 18, 0, 18)
    closeBtn.Position = UDim2.new(1, -22, 0, 4)
    closeBtn.BackgroundColor3 = Color3.fromRGB(90, 90, 90)
    closeBtn.BackgroundTransparency = 0
    closeBtn.BorderSizePixel = 0
    closeBtn.Text = ""
    closeBtn.AutoButtonColor = true
    closeBtn.ZIndex = 5
    closeBtn.Parent = win
    corner(closeBtn, 4)

    -- крест из двух белых полосок (не зависит от шрифта и всегда рисуется ровно)
    for _, angle in ipairs({ 45, -45 }) do
        local bar = Instance.new("Frame")
        bar.Name = "CrossBar"
        bar.AnchorPoint = Vector2.new(0.5, 0.5)
        bar.Position = UDim2.new(0.5, 0, 0.5, 0)
        bar.Size = UDim2.new(0, 8, 0, 1.5)
        bar.Rotation = angle
        bar.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
        bar.BackgroundTransparency = 0
        bar.BorderSizePixel = 0
        bar.Active = false
        bar.ZIndex = 6
        bar.Parent = closeBtn
    end

    closeBtn.Activated:Connect(function()
        shutdown()
    end)

    -- золотая надпись о редкой находке (сверху экрана)
    local notify = Instance.new("TextLabel")
    notify.Name = "RareNotify"
    notify.Size = UDim2.new(0, 500, 0, 52)
    notify.Position = UDim2.new(0.5, -250, 0, 70)
    notify.BackgroundTransparency = 1
    notify.Text = ""
    notify.TextColor3 = GOLD_COLOR
    notify.TextStrokeColor3 = Color3.fromRGB(80, 50, 0)
    notify.TextStrokeTransparency = 1
    notify.TextTransparency = 1
    notify.Font = Enum.Font.SourceSansBold
    notify.TextScaled = true
    notify.Parent = gui
    rareNotifyLabel = notify

    local grad = Instance.new("UIGradient")
    grad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 170, 0)),
        ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 245, 170)),
        ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 255, 255)),
        ColorSequenceKeypoint.new(0.65, Color3.fromRGB(255, 245, 170)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 170, 0)),
    })
    grad.Offset = Vector2.new(-1, 0)
    grad.Parent = notify
    rareNotifyGradient = grad

    -- вспышка по краям экрана при находке
    local flash = Instance.new("Frame")
    flash.Name = "RareFlash"
    flash.Size = UDim2.new(1, 0, 1, 0)
    flash.BackgroundTransparency = 1
    flash.BorderSizePixel = 0
    flash.Parent = gui
    local stroke = Instance.new("UIStroke")
    stroke.Color = GOLD_COLOR
    stroke.Thickness = 10
    stroke.Transparency = 1
    stroke.Parent = flash
    rareFlashStroke = stroke

    local dragging, dragInput, dragStart, startPos
    win.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = win.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then dragging = false end
            end)
        end
    end)
    win.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if input == dragInput and dragging then
            local delta = input.Position - dragStart
            win.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)

    -- сворачивание HUD по правому Shift (повторное нажатие — развернуть)
    local minimized = false

    local function setMinimized(state)
        minimized = state
        win.Visible = not state
    end

    UserInputService.InputBegan:Connect(function(input, processed)
        if destroyed or processed then return end
        if input.KeyCode == Enum.KeyCode.RightShift then
            setMinimized(not minimized)
        end
    end)
end

createHUD()

initLootSound()
initRareSound()

scanVents() -- полное сканирование один раз при старте

addedConn = Workspace.DescendantAdded:Connect(function(obj)
    -- редкие предметы (GP7/GP5/GP4) — показываем цветную надпись и эффект
    if RARE_ITEMS[obj.Name] then
        checkRare(obj)
    end

    -- инкрементально поддерживаем кэш вентиляций, без повторного сканирования всего Workspace
    if obj.Name == "Vent" and obj:IsA("Model") then
        if isVentUnlooted(obj) then
            ventCache[obj] = true
        end
    elseif obj.Name == "Part" then
        local parent = obj.Parent
        if parent and parent.Name == "Vent" and parent:IsA("Model") then
            ventCache[parent] = true
        end
    end

    -- сбрасываем кэш контейнеров, если появились/сменились важные объекты
    if obj.Name == "SpawnedBunkerCrates" then
        cache.crates = nil
    elseif obj.Name == "SpawnedScrap" then
        cache.bb1Scrap = nil
        cache.houseScrap = nil
        cache.bunkerScrap = nil
    elseif obj.Name == "Hitbox" or string.lower(obj.Name) == "tunneltop" or string.lower(obj.Name) == "tunnel top" then
        cache.vent2Hitbox = nil
        cache.vent2Target = nil
    elseif obj.Name == "LatchPadlock" or obj.Name == "Body" or obj.Name == "DoorSystem" then
        cache.bb2DoorSystem = nil
        cache.bb2Latch = nil
        cache.bb2Body = nil
    end
end)

-- ====== ОСНОВНОЙ ЦИКЛ (task.wait вместо RenderStepped — без работы каждый кадр) ======
local function mainLoop()
    while not destroyed do
        local now = tick()

        local ventValid = updateVentESP()
        local vent2State = updateVent2ESP()
        local bb1Count, houseCount = updateScrapESP()
        local bb2State = updateBB2ESP()
        local crateCount = updateCrateESP()
        local bunkerScrapCount = updateBunkerScrapESP()

        -- "бб 2" = состояние по Hitbox в Vent (есть Hitbox -> НЕ ЗАЛУТАНО)
        -- "Дверь бб 2" = состояние по замку двери (Body), статусы раздельные

        -- ====== ЗВУК: появился новый не залутанный объект ======
        local currentLootSet = {}
        for obj in pairs(ventValid) do currentLootSet[obj] = true end
        for obj in pairs(scrapESP) do currentLootSet[obj] = true end
        for obj in pairs(crateESP) do currentLootSet[obj] = true end
        for obj in pairs(bunkerScrapESP) do currentLootSet[obj] = true end
        if vent2State == STATE_UNLOOTED then currentLootSet["__bb2_vent__"] = true end
        if bb2State == STATE_UNLOOTED then currentLootSet["__bb2_door__"] = true end

        local newLootAppeared = false
        for obj in pairs(currentLootSet) do
            if not lastLootSet[obj] then
                newLootAppeared = true
                break
            end
        end
        if newLootAppeared and lootSound and (now - lastSoundTime >= SOUND_COOLDOWN) then
            lastSoundTime = now
            lootSound:Play()
        end
        lastLootSet = currentLootSet

        local ventCount = 0
        for _ in pairs(ventValid) do ventCount += 1 end

        if ventDot then
            ventDot.BackgroundColor3 = ventCount > 0 and UNLOOTED_COLOR or (ventEverSeen and LOOTED_COLOR or UNKNOWN_COLOR)
        end
        if ventText then
            local txt, col
            if ventCount > 0 then
                txt = "бб: НЕ ЗАЛУТАНО"
                col = UNLOOTED_COLOR
            elseif ventEverSeen then
                txt = "бб: ЗАЛУТАНО"
                col = TEXT_MAIN
            else
                txt = "бб: НЕТ ДАННЫХ"
                col = UNKNOWN_COLOR
            end
            if ventText.Text ~= txt then ventText.Text = txt end
            ventText.TextColor3 = col
        end

        -- Обновляем надписи в мире (ESP существует только пока объект не залутан)
        if vent2ESP and vent2ESP.Label then
            if vent2ESP.Label.Text ~= "НЕ ЗАЛУТАНО" then vent2ESP.Label.Text = "НЕ ЗАЛУТАНО" end
            vent2ESP.Label.TextColor3 = VENT2_COLOR
            if vent2ESP.Highlight then
                vent2ESP.Highlight.FillColor = VENT2_COLOR
                vent2ESP.Highlight.OutlineColor = VENT2_COLOR
            end
        end
        if bb2ESP and bb2ESP.Label then
            if bb2ESP.Label.Text ~= "НЕ ЗАЛУТАНО" then bb2ESP.Label.Text = "НЕ ЗАЛУТАНО" end
            bb2ESP.Label.TextColor3 = BB2_COLOR
            if bb2ESP.Highlight then
                bb2ESP.Highlight.FillColor = BB2_COLOR
                bb2ESP.Highlight.OutlineColor = BB2_COLOR
            end
        end

        if vent2Dot then
            vent2Dot.BackgroundColor3 = vent2State == STATE_UNLOOTED and VENT2_COLOR
                or (vent2State == STATE_LOOTED and LOOTED_COLOR or UNKNOWN_COLOR)
        end
        if vent2Text then
            local txt, col
            if vent2State == STATE_UNLOOTED then
                txt, col = "бб 2: НЕ ЗАЛУТАНО", VENT2_COLOR
            elseif vent2State == STATE_LOOTED then
                txt, col = "бб 2: ЗАЛУТАНО", TEXT_MAIN
            else
                txt, col = "бб 2: НЕТ ДАННЫХ", UNKNOWN_COLOR
            end
            if vent2Text.Text ~= txt then vent2Text.Text = txt end
            vent2Text.TextColor3 = col
        end

        if bb2Dot then
            bb2Dot.BackgroundColor3 = bb2State == STATE_UNLOOTED and BB2_COLOR
                or (bb2State == STATE_LOOTED and LOOTED_COLOR or UNKNOWN_COLOR)
        end
        if bb2Text then
            local txt, col
            if bb2State == STATE_UNLOOTED then
                txt, col = "Дверь бб 2: НЕ ЗАЛУТАНО", BB2_COLOR
            elseif bb2State == STATE_LOOTED then
                txt, col = "Дверь бб 2: ЗАЛУТАНО", TEXT_MAIN
            else
                txt, col = "Дверь бб 2: НЕТ ДАННЫХ", UNKNOWN_COLOR
            end
            if bb2Text.Text ~= txt then bb2Text.Text = txt end
            bb2Text.TextColor3 = col
        end

        task.wait(CHECK_INTERVAL)
    end
end

task.spawn(mainLoop)
