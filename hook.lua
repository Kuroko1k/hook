local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer = Players.LocalPlayer

print("[HOOK] start")

-- ====== НАСТРОЙКИ ======
local ESP_ENABLED = true
local MENU_ENABLED = true
local SHOW_KILLS = true
local FREECAM_ENABLED = false
local MAX_PLAYERS_SHOWN = 3
local UPDATE_INTERVAL = 0.35
local FREECAM_SPEED = 50
local FREECAM_SENS = 0.003
local FREECAM_KEY = Enum.KeyCode.F4
local BUNKER_CHECK_INTERVAL = 0.5
local CASH_PER_PACK = 2450

local PLACE_COLORS = {
    Color3.fromRGB(255, 215, 0),
    Color3.fromRGB(200, 200, 200),
    Color3.fromRGB(205, 127, 50),
}

local BG_DARK       = Color3.fromRGB(10, 10, 10)
local BG_PANEL      = Color3.fromRGB(18, 18, 18)
local BG_CARD       = Color3.fromRGB(26, 26, 26)
local ACCENT_BRIGHT = Color3.fromRGB(130, 130, 130)
local TEXT_MAIN     = Color3.fromRGB(235, 235, 235)
local GREEN_ON      = Color3.fromRGB(100, 255, 120)
local WHITE         = Color3.fromRGB(255, 255, 255)
local BLACK         = Color3.fromRGB(0, 0, 0)
local FC_COLOR      = Color3.fromRGB(80, 180, 255)
local MONEY_COLOR   = Color3.fromRGB(60, 255, 120)
local PAPER_COLOR   = Color3.fromRGB(255, 220, 100)
local MONEY_OFF     = Color3.fromRGB(60, 60, 60)

local PALETTE = {
    Color3.fromRGB(255, 215, 0),
    Color3.fromRGB(200, 200, 200),
    Color3.fromRGB(205, 127, 50),
    Color3.fromRGB(255, 80, 80),
    Color3.fromRGB(80, 180, 255),
    Color3.fromRGB(100, 255, 120),
    Color3.fromRGB(180, 90, 255),
}

local ESPObjects = {}
local HUDGui
local BunkerGui
local BunkerFrame
local connection
local inputConnection
local destroyed = false
local toggleState = { bounty = true, kills = true }
local lastUpdate = 0
local cachedTopRank = {}

local camEnabled = false
local camSavedCFrame = nil
local camKeys = {}
local camYaw = 0
local camPitch = 0
local savedWalkSpeed = nil
local savedJumpPower = nil
local savedJumpHeight = nil

local lastBunkerCheck = 0
local bunkerDot = nil
local bunkerText = nil
local moneyESP = {}
local paperESP = {}

-- ====== ЧТЕНИЕ ДАННЫХ ======
local function getValue(player, name)
    local ls = player:FindFirstChild("leaderstats")
    if not ls then return 0 end
    local v = ls:FindFirstChild(name)
    if v and (v:IsA("IntValue") or v:IsA("NumberValue")) then
        return v.Value
    end
    return 0
end

local function corner(parent, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 10)
    c.Parent = parent
    return c
end

-- ====== БЛОКИРОВКА ПЕРСОНАЖА ======
local function blockCharacter()
    local char = LocalPlayer.Character
    if not char then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum then
        savedWalkSpeed = hum.WalkSpeed
        savedJumpPower = hum.JumpPower
        savedJumpHeight = hum.JumpHeight
        hum.WalkSpeed = 0
        pcall(function() hum.JumpPower = 0 end)
        pcall(function() hum.JumpHeight = 0 end)
    end
    local root = char:FindFirstChild("HumanoidRootPart")
    if root and root:IsA("BasePart") then
        root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
    end
end

local function unblockCharacter()
    local char = LocalPlayer.Character
    if not char then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum then
        if savedWalkSpeed then hum.WalkSpeed = savedWalkSpeed end
        if savedJumpPower then pcall(function() hum.JumpPower = savedJumpPower end) end
        if savedJumpHeight then pcall(function() hum.JumpHeight = savedJumpHeight end) end
    end
end

-- ====== FREE CAM ======
local function enableFreeCamInternal()
    local cam = workspace.CurrentCamera
    if not cam then return end
    camSavedCFrame = cam.CFrame
    local look = cam.CFrame.LookVector
    camYaw = math.atan2(-look.X, -look.Z)
    camPitch = math.asin(math.clamp(look.Y, -1, 1))
    cam.CameraType = Enum.CameraType.Scriptable
    cam.CameraSubject = nil
    camEnabled = true
    blockCharacter()
end

local function disableFreeCamInternal()
    if not camEnabled then return end
    camEnabled = false
    camKeys = {}
    camYaw = 0
    camPitch = 0
    local cam = workspace.CurrentCamera
    if cam then
        if camSavedCFrame then cam.CFrame = camSavedCFrame end
        cam.CameraType = Enum.CameraType.Custom
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum then cam.CameraSubject = hum end
    end
    unblockCharacter()
end

-- ====== ХРАНИЛИЩА ======
local function clearStorageESP()
    for obj, data in pairs(moneyESP) do
        if data.Highlight then data.Highlight:Destroy() end
        if data.Billboard then data.Billboard:Destroy() end
        moneyESP[obj] = nil
    end
    for obj, data in pairs(paperESP) do
        if data.Highlight then data.Highlight:Destroy() end
        if data.Billboard then data.Billboard:Destroy() end
        paperESP[obj] = nil
    end
    for _, obj in ipairs(workspace:GetDescendants()) do
        if obj.Name == "MoneyHighlight" or obj.Name == "MoneyESP" or
           obj.Name == "PaperHighlight" or obj.Name == "PaperESP" or
           obj.Name == "CashHighlight" or obj.Name == "CashESP" then
            obj:Destroy()
        end
    end
end

local function applyStorageESP(containerName, itemName, color, symbol, cache)
    local container = workspace:FindFirstChild(containerName, true)
    local valid = {}

    if container then
        for _, obj in ipairs(container:GetChildren()) do
            if obj.Name == itemName and (obj:IsA("BasePart") or obj:IsA("Model")) then
                valid[obj] = true
                if not cache[obj] then
                    local highlight = Instance.new("Highlight")
                    highlight.Name = itemName .. "Highlight"
                    highlight.FillColor = color
                    highlight.FillTransparency = 0.5
                    highlight.OutlineColor = color
                    highlight.OutlineTransparency = 0
                    pcall(function()
                        highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                    end)
                    highlight.Adornee = obj
                    highlight.Parent = obj

                    local billboard = Instance.new("BillboardGui")
                    billboard.Name = itemName .. "ESP"
                    billboard.Adornee = obj
                    billboard.Size = UDim2.new(0, 90, 0, 28)
                    billboard.StudsOffset = Vector3.new(0, 2, 0)
                    billboard.AlwaysOnTop = true
                    billboard.MaxDistance = math.huge
                    billboard.Parent = obj

                    local label = Instance.new("TextLabel")
                    label.Size = UDim2.new(1, 0, 1, 0)
                    label.BackgroundTransparency = 1
                    label.Text = symbol
                    label.TextColor3 = color
                    label.TextStrokeTransparency = 0
                    label.TextStrokeColor3 = BLACK
                    label.Font = Enum.Font.SourceSansBold
                    label.TextScaled = true
                    label.Parent = billboard

                    cache[obj] = { Highlight = highlight, Billboard = billboard, Label = label, Symbol = symbol }
                end
            end
        end
    end

    for obj, data in pairs(cache) do
        if not valid[obj] or not obj.Parent then
            if data.Highlight then data.Highlight:Destroy() end
            if data.Billboard then data.Billboard:Destroy() end
            cache[obj] = nil
        end
    end

    local count = 0
    for _ in pairs(valid) do count += 1 end
    return count
end

-- ====== ДИСТАНЦИЯ НА ЛИСТКАХ ======
local function updatePaperDistances()
    local char = LocalPlayer.Character
    if not char then return end
    local root = char:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local myPos = root.Position

    for obj, data in pairs(paperESP) do
        if obj and obj.Parent and data.Label then
            local pos = obj:IsA("Model") and obj:GetPivot().Position or obj.Position
            local dist = (pos - myPos).Magnitude
            data.Label.Text = string.format("%s %dm", data.Symbol, math.floor(dist))
        end
    end
end

-- ====== ПЕРЕТАСКИВАНИЕ ======
local function makeDraggable(frame, dragHandle)
    local dragging, dragInput, dragStart, startPos
    dragHandle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = frame.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then dragging = false end
            end)
        end
    end)
    dragHandle.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if input == dragInput and dragging then
            local delta = input.Position - dragStart
            frame.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)
end

-- ====== ПЛАВАЮЩЕЕ ОКНО ДЕНЕГ ======
local function createBunkerFloat()
    if BunkerGui then BunkerGui:Destroy() end
    local parent = LocalPlayer:WaitForChild("PlayerGui")

    local gui = Instance.new("ScreenGui")
    gui.Name = "BunkerMoneyFloat"
    gui.ResetOnSpawn = false
    gui.Parent = parent

    local frame = Instance.new("Frame")
    frame.Name = "FloatFrame"
    frame.Size = UDim2.new(0, 150, 0, 28)
    frame.Position = UDim2.new(0, 20, 0, 20)
    frame.BackgroundColor3 = BG_DARK
    frame.BackgroundTransparency = 0.15
    frame.BorderSizePixel = 0
    frame.Active = true
    frame.Parent = gui
    corner(frame, 8)

    local dot = Instance.new("Frame")
    dot.Size = UDim2.new(0, 10, 0, 10)
    dot.Position = UDim2.new(0, 8, 0.5, -5)
    dot.BackgroundColor3 = MONEY_OFF
    dot.BorderSizePixel = 0
    dot.Parent = frame
    corner(dot, 5)
    bunkerDot = dot

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -28, 1, 0)
    lbl.Position = UDim2.new(0, 24, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = "Bunker: ..."
    lbl.TextColor3 = TEXT_MAIN
    lbl.Font = Enum.Font.SourceSansBold
    lbl.TextSize = 10
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = frame
    bunkerText = lbl

    makeDraggable(frame, frame)

    BunkerGui = gui
    BunkerFrame = frame
end

-- ====== HUD ======
local function createHUD()
    if HUDGui then HUDGui:Destroy() end
    local parent = LocalPlayer:WaitForChild("PlayerGui")

    local gui = Instance.new("ScreenGui")
    gui.Name = "MinimalHUD"
    gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.Parent = parent

    local win = Instance.new("Frame")
    win.Size = UDim2.new(0, 180, 0, 142)
    win.Position = UDim2.new(0.5, -90, 0.5, -71)
    win.BackgroundColor3 = BG_DARK
    win.BorderSizePixel = 0
    win.Active = true
    win.Parent = gui
    corner(win, 12)

    local header = Instance.new("Frame")
    header.Size = UDim2.new(1, 0, 0, 22)
    header.BackgroundColor3 = BG_PANEL
    header.BorderSizePixel = 0
    header.Parent = win
    corner(header, 12)

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -28, 1, 0)
    title.Position = UDim2.new(0, 8, 0, 0)
    title.BackgroundTransparency = 1
    title.Text = "nikitadbdmogger hook"
    title.TextColor3 = TEXT_MAIN
    title.Font = Enum.Font.SourceSansBold
    title.TextSize = 10
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = header

    local closeBtn = Instance.new("TextButton")
    closeBtn.Size = UDim2.new(0, 16, 0, 16)
    closeBtn.Position = UDim2.new(1, -20, 0.5, -8)
    closeBtn.BackgroundColor3 = BG_DARK
    closeBtn.BorderSizePixel = 0
    closeBtn.Text = "×"
    closeBtn.TextColor3 = TEXT_MAIN
    closeBtn.TextSize = 12
    closeBtn.Font = Enum.Font.SourceSansBold
    closeBtn.Parent = header
    corner(closeBtn, 4)
    closeBtn.MouseButton1Click:Connect(function()
        destroyed = true
        if camEnabled then disableFreeCamInternal() end
        for p, _ in pairs(ESPObjects) do
            if ESPObjects[p].Billboard then ESPObjects[p].Billboard:Destroy() end
            if ESPObjects[p].Highlight then ESPObjects[p].Highlight:Destroy() end
            ESPObjects[p] = nil
        end
        clearStorageESP()
        if BunkerGui then BunkerGui:Destroy() BunkerGui = nil end
        if connection then connection:Disconnect() end
        if inputConnection then inputConnection:Disconnect() end
        if HUDGui then HUDGui:Destroy() HUDGui = nil end
        print("[HOOK] destroyed")
    end)

    local state = toggleState.bounty
    local espSwitch = Instance.new("TextButton")
    espSwitch.Size = UDim2.new(0, 52, 0, 26)
    espSwitch.Position = UDim2.new(0.5, -26, 0, 32)
    espSwitch.BackgroundColor3 = state and ACCENT_BRIGHT or BG_CARD
    espSwitch.BorderSizePixel = 0
    espSwitch.Text = ""
    espSwitch.AutoButtonColor = false
    espSwitch.Parent = win
    corner(espSwitch, 13)

    local espKnob = Instance.new("Frame")
    espKnob.Size = UDim2.new(0, 20, 0, 20)
    espKnob.Position = state and UDim2.new(1, -23, 0.5, -10) or UDim2.new(0, 3, 0.5, -10)
    espKnob.BackgroundColor3 = WHITE
    espKnob.BorderSizePixel = 0
    espKnob.Parent = espSwitch
    corner(espKnob, 10)

    espSwitch.MouseButton1Click:Connect(function()
        state = not state
        toggleState.bounty = state
        ESP_ENABLED = state
        espSwitch.BackgroundColor3 = state and ACCENT_BRIGHT or BG_CARD
        espKnob.Position = state and UDim2.new(1, -23, 0.5, -10) or UDim2.new(0, 3, 0.5, -10)
        for _, obj in pairs(ESPObjects) do
            if obj.Billboard then obj.Billboard.Enabled = state end
            if obj.Highlight and not state then
                obj.Highlight.FillTransparency = 1
                obj.Highlight.OutlineTransparency = 1
            end
        end
    end)

    local killsBtn = Instance.new("TextButton")
    killsBtn.Size = UDim2.new(0, 22, 0, 22)
    killsBtn.Position = UDim2.new(1, -30, 0, 34)
    killsBtn.BackgroundColor3 = SHOW_KILLS and GREEN_ON or BG_CARD
    killsBtn.BorderSizePixel = 0
    killsBtn.Text = ""
    killsBtn.AutoButtonColor = false
    killsBtn.Parent = win
    corner(killsBtn, 11)
    killsBtn.MouseButton1Click:Connect(function()
        SHOW_KILLS = not SHOW_KILLS
        toggleState.kills = SHOW_KILLS
        killsBtn.BackgroundColor3 = SHOW_KILLS and GREEN_ON or BG_CARD
    end)

    local freecamBtn = Instance.new("TextButton")
    freecamBtn.Size = UDim2.new(0, 22, 0, 22)
    freecamBtn.Position = UDim2.new(0, 8, 0, 34)
    freecamBtn.BackgroundColor3 = FREECAM_ENABLED and FC_COLOR or BG_CARD
    freecamBtn.BorderSizePixel = 0
    freecamBtn.Text = "FC"
    freecamBtn.TextColor3 = WHITE
    freecamBtn.TextSize = 9
    freecamBtn.Font = Enum.Font.SourceSansBold
    freecamBtn.AutoButtonColor = false
    freecamBtn.Parent = win
    corner(freecamBtn, 11)
    freecamBtn.MouseButton1Click:Connect(function()
        FREECAM_ENABLED = not FREECAM_ENABLED
        if FREECAM_ENABLED then
            enableFreeCamInternal()
            freecamBtn.BackgroundColor3 = FC_COLOR
        else
            disableFreeCamInternal()
            freecamBtn.BackgroundColor3 = BG_CARD
        end
    end)

    local function makeCircle(posX, posY, size, rankIndex, getColor, setColor)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(0, size, 0, size)
        btn.Position = UDim2.new(0, posX, 0, posY)
        btn.BackgroundColor3 = getColor()
        btn.BorderSizePixel = 0
        btn.Text = ""
        btn.AutoButtonColor = false
        btn.Parent = win
        corner(btn, size / 2)
        local idx = 1
        for i, c in ipairs(PALETTE) do
            if getColor() == c then idx = i break end
        end
        btn.MouseButton1Click:Connect(function()
            idx = idx % #PALETTE + 1
            local c = PALETTE[idx]
            setColor(c)
            btn.BackgroundColor3 = c
            for _, obj in pairs(ESPObjects) do
                if obj.Rank == rankIndex and obj.Highlight then
                    obj.Highlight.FillColor = c
                    obj.Highlight.OutlineColor = c
                    obj.LastColor = nil
                end
            end
        end)
    end

    makeCircle(18, 86, 16, 1, function() return PLACE_COLORS[1] end, function(c) PLACE_COLORS[1] = c end)
    makeCircle(48, 86, 16, 2, function() return PLACE_COLORS[2] end, function(c) PLACE_COLORS[2] = c end)
    makeCircle(78, 86, 16, 3, function() return PLACE_COLORS[3] end, function(c) PLACE_COLORS[3] = c end)

    makeDraggable(win, header)

    HUDGui = gui
    print("[HOOK] HUD создан")
end

-- ====== ESP ИГРОКОВ ======
local function createESP(player)
    if player == LocalPlayer or ESPObjects[player] then return end
    local char = player.Character
    if not char then return end
    local head = char:FindFirstChild("Head")
    if not head then return end

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "RocketESP"
    billboard.Adornee = head
    billboard.Size = UDim2.new(0, 160, 0, 52)
    billboard.StudsOffset = Vector3.new(0, 2.6, 0)
    billboard.AlwaysOnTop = true
    billboard.MaxDistance = math.huge
    billboard.Enabled = false
    billboard.Parent = head

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, 0, 1, 0)
    label.BackgroundTransparency = 1
    label.TextColor3 = WHITE
    label.TextStrokeTransparency = 0
    label.TextStrokeColor3 = BLACK
    label.Font = Enum.Font.SourceSansBold
    label.TextScaled = true
    label.Text = player.Name
    label.Parent = billboard

    local highlight = Instance.new("Highlight")
    highlight.Name = "RocketHighlight"
    highlight.FillColor = PLACE_COLORS[1]
    highlight.FillTransparency = 1
    highlight.OutlineColor = PLACE_COLORS[1]
    highlight.OutlineTransparency = 1
    pcall(function()
        highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    end)
    highlight.Adornee = char
    highlight.Parent = char

    ESPObjects[player] = {
        Billboard = billboard,
        Label = label,
        Highlight = highlight,
        Head = head,
        Char = char,
        Rank = 0,
        LastText = "",
        LastColor = nil
    }
end

local function removeESP(player)
    local obj = ESPObjects[player]
    if obj then
        if obj.Billboard then obj.Billboard:Destroy() end
        if obj.Highlight then obj.Highlight:Destroy() end
        ESPObjects[player] = nil
    end
end

-- ====== FREE CAM UPDATE ======
local function updateFreeCam(dt)
    if not camEnabled or destroyed then return end
    local cam = workspace.CurrentCamera
    if not cam then return end

    local char = LocalPlayer.Character
    if char then
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum and hum.WalkSpeed ~= 0 then hum.WalkSpeed = 0 end
        local root = char:FindFirstChild("HumanoidRootPart")
        if root and root:IsA("BasePart") then
            root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
        end
    end

    pcall(function()
        UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
    end)
    local delta = Vector2.new(0, 0)
    pcall(function()
        delta = UserInputService:GetMouseDelta()
    end)

    camYaw = camYaw - delta.X * FREECAM_SENS
    camPitch = math.clamp(camPitch - delta.Y * FREECAM_SENS, math.rad(-85), math.rad(85))

    local cframe = CFrame.new(cam.CFrame.Position)
        * CFrame.fromEulerAnglesYXZ(camPitch, camYaw, 0)

    local move = Vector3.new(
        (camKeys[Enum.KeyCode.D] and 1 or 0) - (camKeys[Enum.KeyCode.A] and 1 or 0),
        (camKeys[Enum.KeyCode.Space] and 1 or 0) - (camKeys[Enum.KeyCode.LeftShift] and 1 or 0),
        (camKeys[Enum.KeyCode.W] and 1 or 0) - (camKeys[Enum.KeyCode.S] and 1 or 0)
    )
    if move.Magnitude > 0 then
        cframe = cframe + (cframe.LookVector * move.Z + cframe.RightVector * move.X + cframe.UpVector * move.Y) * FREECAM_SPEED * dt
    end

    cam.CFrame = cframe
end

-- ====== РАНЖИРОВАНИЕ ======
local function rebuildRanking()
    local ranked = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer then
            ranked[#ranked + 1] = { player = p, cash = getValue(p, "Cash") }
        end
    end
    table.sort(ranked, function(a, b) return a.cash > b.cash end)
    cachedTopRank = {}
    for i = 1, math.min(MAX_PLAYERS_SHOWN, #ranked) do
        cachedTopRank[ranked[i].player] = i
    end
end

-- ====== ОБНОВЛЕНИЕ ESP ИГРОКОВ ======
local function updateESP()
    if destroyed or not ESP_ENABLED then return end
    local now = tick()
    if now - lastUpdate >= UPDATE_INTERVAL then
        lastUpdate = now
        rebuildRanking()
    end

    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer then
            local obj = ESPObjects[p]
            if not obj then
                createESP(p)
                obj = ESPObjects[p]
            end
            if obj then
                local head = p.Character and p.Character:FindFirstChild("Head")
                local char = p.Character
                if head and obj.Head ~= head then
                    obj.Head = head
                    obj.Billboard.Adornee = head
                    obj.Billboard.Parent = head
                end
                if char and obj.Char ~= char then
                    obj.Char = char
                    obj.Highlight.Adornee = char
                    obj.Highlight.Parent = char
                end
            end
        end
    end

    for player, obj in pairs(ESPObjects) do
        local rank = cachedTopRank[player] or 0
        if rank ~= obj.Rank then
            obj.Rank = rank
            obj.LastColor = nil
        end
        if rank > 0 then
            local cash = getValue(player, "Cash")
            local kills = SHOW_KILLS and getValue(player, "Kills") or 0
            local text = SHOW_KILLS
                and string.format("%s\n💰 %d\n☠ %d", player.Name, cash, kills)
                or string.format("%s\n💰 %d", player.Name, cash)
            local color = PLACE_COLORS[rank]
            if obj.LastText ~= text then
                obj.LastText = text
                obj.Label.Text = text
            end
            if obj.LastColor ~= color then
                obj.LastColor = color
                obj.Label.TextColor3 = color
                if obj.Highlight then
                    obj.Highlight.FillColor = color
                    obj.Highlight.FillTransparency = (rank == 1) and 0.5 or 0.7
                    obj.Highlight.OutlineColor = color
                    obj.Highlight.OutlineTransparency = (rank == 1) and 0 or 0.2
                end
            end
            if not obj.Billboard.Enabled then obj.Billboard.Enabled = true end
        else
            if obj.Billboard.Enabled then obj.Billboard.Enabled = false end
            if obj.Highlight and obj.Highlight.OutlineTransparency ~= 1 then
                obj.Highlight.FillTransparency = 1
                obj.Highlight.OutlineTransparency = 1
            end
        end
    end
end

-- ====== ВВОД ======
inputConnection = UserInputService.InputBegan:Connect(function(input, processed)
    if destroyed then return end
    if input.KeyCode == Enum.KeyCode.RightShift then
        MENU_ENABLED = not MENU_ENABLED
        if HUDGui then HUDGui.Enabled = MENU_ENABLED end
    end
    if input.KeyCode == FREECAM_KEY then
        FREECAM_ENABLED = not FREECAM_ENABLED
        if FREECAM_ENABLED then
            enableFreeCamInternal()
        else
            disableFreeCamInternal()
        end
    end
    if input.UserInputType == Enum.UserInputType.Keyboard then
        camKeys[input.KeyCode] = true
    end
end)

UserInputService.InputEnded:Connect(function(input)
    if destroyed then return end
    if input.UserInputType == Enum.UserInputType.Keyboard then
        camKeys[input.KeyCode] = false
    end
end)

-- ====== SETUP ======
local function setupPlayer(player)
    if player == LocalPlayer then return end
    if player.Character then createESP(player) end
    player.CharacterAdded:Connect(function()
        if destroyed then return end
        task.wait(0.5)
        if destroyed then return end
        removeESP(player)
        createESP(player)
    end)
end

for _, p in ipairs(Players:GetPlayers()) do setupPlayer(p) end
Players.PlayerAdded:Connect(setupPlayer)
Players.PlayerRemoving:Connect(removeESP)

createBunkerFloat()
createHUD()

connection = RunService.RenderStepped:Connect(function(dt)
    if destroyed then return end
    updateESP()
    updateFreeCam(dt)

    local now = tick()
    if now - lastBunkerCheck >= BUNKER_CHECK_INTERVAL then
        lastBunkerCheck = now
        local cashCount = applyStorageESP("VaultCash", "Cash", MONEY_COLOR, "💰", moneyESP)
        applyStorageESP("VaultPapers", "Paper", PAPER_COLOR, "📄", paperESP)

        if bunkerDot then
            bunkerDot.BackgroundColor3 = cashCount > 0 and MONEY_COLOR or MONEY_OFF
        end
        if bunkerText then
            if cashCount > 0 then
                local totalMoney = cashCount * CASH_PER_PACK
                bunkerText.Text = string.format("Bunker: ±%d", totalMoney)
                bunkerText.TextColor3 = MONEY_COLOR
            else
                bunkerText.Text = "Bunker: НЕТ"
                bunkerText.TextColor3 = TEXT_MAIN
            end
        end
    end

    updatePaperDistances()
end)
