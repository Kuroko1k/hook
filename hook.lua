local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local LocalPlayer = Players.LocalPlayer

-- ====== НАСТРОЙКИ ======
local ESP_ENABLED = true
local MENU_ENABLED = true
local SHOW_KILLS = true
local MAX_PLAYERS_SHOWN = 3
local UPDATE_INTERVAL = 0.35

local PLACE1_COLOR = Color3.fromRGB(255, 215, 0)
local PLACE2_COLOR = Color3.fromRGB(200, 200, 200)
local PLACE3_COLOR = Color3.fromRGB(205, 127, 50)
local PLACE_COLORS = { PLACE1_COLOR, PLACE2_COLOR, PLACE3_COLOR }

local BG_DARK       = Color3.fromRGB(10, 10, 10)
local BG_PANEL      = Color3.fromRGB(18, 18, 18)
local BG_CARD       = Color3.fromRGB(26, 26, 26)
local ACCENT_BRIGHT = Color3.fromRGB(130, 130, 130)
local TEXT_MAIN     = Color3.fromRGB(235, 235, 235)
local GREEN_ON      = Color3.fromRGB(100, 255, 120)
local WHITE         = Color3.fromRGB(255, 255, 255)
local BLACK         = Color3.fromRGB(0, 0, 0)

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
local connection
local inputConnection
local destroyed = false
local toggleState = { bounty = true, kills = true }
local lastUpdate = 0
local cachedTopRank = {}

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

-- ====== ESP ======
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
    highlight.FillColor = PLACE1_COLOR
    highlight.FillTransparency = 1
    highlight.OutlineColor = PLACE1_COLOR
    highlight.OutlineTransparency = 1
    highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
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

-- ====== ХЕЛПЕРЫ UI ======
local function corner(parent, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 10)
    c.Parent = parent
    return c
end

local function applyRankColor(rank)
    local color = PLACE_COLORS[rank]
    if not color then return end
    for _, obj in pairs(ESPObjects) do
        if obj.Rank == rank and obj.Highlight then
            obj.Highlight.FillColor = color
            obj.Highlight.OutlineColor = color
            obj.LastColor = nil
        end
    end
end

local function makeCircleColor(parent, posX, posY, size, rankIndex, getColor, setColor)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, size, 0, size)
    btn.Position = UDim2.new(0, posX, 0, posY)
    btn.BackgroundColor3 = getColor()
    btn.BorderSizePixel = 0
    btn.Text = ""
    btn.AutoButtonColor = false
    btn.Parent = parent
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
        applyRankColor(rankIndex)
    end)

    return btn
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

-- ====== ПОЛНОЕ УНИЧТОЖЕНИЕ ======
local function fullDestroy()
    if destroyed then return end
    destroyed = true

    ESP_ENABLED = false
    MENU_ENABLED = false
    toggleState.bounty = false
    toggleState.kills = false

    if connection then connection:Disconnect() connection = nil end
    if inputConnection then inputConnection:Disconnect() inputConnection = nil end

    for p, _ in pairs(ESPObjects) do removeESP(p) end
    ESPObjects = {}

    if HUDGui then HUDGui:Destroy() HUDGui = nil end
    getgenv().ROCKET_SOURCE = nil
end

-- ====== HUD ======
local function createHUD()
    if HUDGui then HUDGui:Destroy() end
    local parent = (gethui and gethui()) or LocalPlayer:WaitForChild("PlayerGui")

    local gui = Instance.new("ScreenGui")
    gui.Name = "MinimalHUD"
    gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.Parent = parent

    UserInputService.MouseIconEnabled = true
    pcall(function() GuiService.MenuIsOpen = false end)

    local win = Instance.new("Frame")
    win.Size = UDim2.new(0, 170, 0, 120)
    win.Position = UDim2.new(0.5, -85, 0.5, -60)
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
    closeBtn.MouseButton1Click:Connect(fullDestroy)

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

    local circleSize = 16
    local startX = 18
    local gap = 30
    local y = 82

    makeCircleColor(win, startX, y, circleSize, 1,
        function() return PLACE_COLORS[1] end,
        function(c) PLACE_COLORS[1] = c end)
    makeCircleColor(win, startX + gap, y, circleSize, 2,
        function() return PLACE_COLORS[2] end,
        function(c) PLACE_COLORS[2] = c end)
    makeCircleColor(win, startX + gap * 2, y, circleSize, 3,
        function() return PLACE_COLORS[3] end,
        function(c) PLACE_COLORS[3] = c end)

    makeDraggable(win, header)
    HUDGui = gui
end

-- ====== РАСЧЁТ ТОП-3 ======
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

-- ====== ОБНОВЛЕНИЕ ESP ======
local function updateESP()
    if destroyed or not ESP_ENABLED then return end

    -- пересчёт топ-3 не каждый кадр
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
            local text
            if SHOW_KILLS then
                text = string.format("%s\n💰 %d\n☠ %d", player.Name, cash, kills)
            else
                text = string.format("%s\n💰 %d", player.Name, cash)
            end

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
            if not obj.Billboard.Enabled then
                obj.Billboard.Enabled = true
            end
        else
            if obj.Billboard.Enabled then
                obj.Billboard.Enabled = false
            end
            if obj.Highlight and obj.Highlight.OutlineTransparency ~= 1 then
                obj.Highlight.FillTransparency = 1
                obj.Highlight.OutlineTransparency = 1
            end
        end
    end
end

-- ====== ПЕРЕКЛЮЧЕНИЕ МЕНЮ ======
inputConnection = UserInputService.InputBegan:Connect(function(input, processed)
    if destroyed or processed then return end
    if input.KeyCode == Enum.KeyCode.RightShift then
        MENU_ENABLED = not MENU_ENABLED
        if HUDGui then HUDGui.Enabled = MENU_ENABLED end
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

createHUD()

connection = RunService.RenderStepped:Connect(function()
    if destroyed then return end
    updateESP()
end)