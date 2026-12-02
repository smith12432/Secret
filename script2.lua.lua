-- SERVICES
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local okCoreGui, CoreGui = pcall(function() return game:GetService("CoreGui") end)
if not okCoreGui then CoreGui = nil end

local okVirtualUser, VirtualUser = pcall(function() return game:GetService("VirtualUser") end)
if not okVirtualUser then VirtualUser = nil end

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")



local isScriptRunning = true
local Connections = {}

local function hasKeyword(text, list)
    for _, kw in ipairs(list) do
        if string.find(text, kw, 1, true) then
            return true
        end
    end
    return false
end

local function guiShown(obj)
    local inst = obj
    while inst and inst ~= PlayerGui do
        if inst.Name == "IndoKostUltraHub" then return false end
        if inst:IsA("GuiObject") and not inst.Visible then return false end
        if inst:IsA("ScreenGui") and not inst.Enabled then return false end
        inst = inst.Parent
    end
    return true
end

local TenantConfig = {
    Interval = 1,          -- detik antar permintaan terima penyewa
    SpinAt = 10,           -- spin gratis saat jumlah penyewa mencapai angka ini
    SpinPollInterval = 2,  -- detik antar pengecekan jumlah penyewa
    TenantKeywords = { "penyewa", "tenant" }
}

local TenantState = {
    Running = false,
    CallCount = 0,
    AcceptCount = 0,
    SpinEnabled = false,
    SpinArmed = true,      -- siap spin; aktif lagi setelah jumlah penyewa turun di bawah SpinAt
    SpinBaseline = 0,      -- cadangan: jumlah penyewa diterima yang sudah dipakai untuk spin
    SpinCount = 0,
    DetectedTenants = nil, -- jumlah penyewa terdeteksi
    DetectSource = "-"
}

local tenantRF = nil
local tenantThread = nil
local onTenantUpdate = function() end 

local function getTenantRemote()
    if tenantRF and tenantRF.Parent then return tenantRF end
    pcall(function()
        tenantRF = ReplicatedStorage
            :WaitForChild("NKSystem", 5)
            :WaitForChild("Packages", 5)
            :WaitForChild("Knit", 5)
            :WaitForChild("Services", 5)
            :WaitForChild("PenyewaService", 5)
            :WaitForChild("RF", 5)
            :WaitForChild("Respond", 5)
    end)
    return tenantRF
end

local spinRF = nil
local function getSpinRemote()
    if spinRF and spinRF.Parent then return spinRF end
    pcall(function()
        spinRF = ReplicatedStorage
            :WaitForChild("NKSystem", 5)
            :WaitForChild("Packages", 5)
            :WaitForChild("Knit", 5)
            :WaitForChild("Services", 5)
            :WaitForChild("GachaService", 5)
            :WaitForChild("RF", 5)
            :WaitForChild("SpinX10WithFree", 5)
    end)
    return spinRF
end


local function readTenantCount()
    -- 1) UI: teks seperti "Penyewa: 10/10" atau "Penyewa 10"
    for _, obj in ipairs(PlayerGui:GetDescendants()) do
        if (obj:IsA("TextLabel") or obj:IsA("TextButton")) and obj.Text ~= "" and guiShown(obj) then
            local text = string.lower(obj.Text)

            local parts = { text, string.lower(obj.Name) }
            local inst = obj.Parent
            for _ = 1, 3 do
                if not inst or inst == PlayerGui then break end
                table.insert(parts, string.lower(inst.Name))
                inst = inst.Parent
            end

            if hasKeyword(table.concat(parts, " "), TenantConfig.TenantKeywords) then
                -- Format "x/y" (mis. 10/10)
                local cur = string.match(text, "(%d+)%s*/%s*%d+")
                if cur then return tonumber(cur), "UI" end

                -- Format "penyewa: 10"
                for _, kw in ipairs(TenantConfig.TenantKeywords) do
                    local n = string.match(text, kw .. "%D*(%d+)")
                    if n then return tonumber(n), "UI" end
                end
            end
        end
    end


    local okAttr, attrs = pcall(function() return LocalPlayer:GetAttributes() end)
    if okAttr and attrs then
        for name, value in pairs(attrs) do
            if type(value) == "number" and hasKeyword(string.lower(name), TenantConfig.TenantKeywords) then
                return value, "Attr"
            end
        end
    end


    for _, child in ipairs(LocalPlayer:GetDescendants()) do
        if (child:IsA("NumberValue") or child:IsA("IntValue"))
            and hasKeyword(string.lower(child.Name), TenantConfig.TenantKeywords) then
            return child.Value, "Value"
        end
    end

    return nil, "-"
end

local spinRF = nil
local function getSpinRemote()
    if spinRF and spinRF.Parent then return spinRF end
    pcall(function()
        spinRF = ReplicatedStorage
            :WaitForChild("NKSystem", 5)
            :WaitForChild("Packages", 5)
            :WaitForChild("Knit", 5)
            :WaitForChild("Services", 5)
            :WaitForChild("GachaService", 5)
            :WaitForChild("RF", 5)
            :WaitForChild("SpinX10WithFree", 5)
    end)
    return spinRF
end

local function doSpin()
    local rf = getSpinRemote()
    if not rf then
        warn("[AutoSpin]: Remote GachaService.SpinX10WithFree tidak ditemukan")
        return false
    end

    local ok, result = pcall(function()
        return rf:InvokeServer()
    end)
    if ok then
        TenantState.SpinCount += 1
    else
        warn("[AutoSpin Error]:", result)
    end
    return ok
end


local spinWatcher = nil

local function startSpinWatcher()
    if spinWatcher then return end
    spinWatcher = task.spawn(function()
        while TenantState.SpinEnabled and isScriptRunning do
            local count, source = readTenantCount()
            TenantState.DetectedTenants = count
            TenantState.DetectSource = source

            if count ~= nil then
                if count >= TenantConfig.SpinAt then
                    if TenantState.SpinArmed then
                        TenantState.SpinArmed = false 
                        doSpin()
                    end
                else
                    TenantState.SpinArmed = true 
                end
            else

                if TenantState.AcceptCount - TenantState.SpinBaseline >= TenantConfig.SpinAt then
                    TenantState.SpinBaseline += TenantConfig.SpinAt
                    doSpin()
                end
            end

            onTenantUpdate()
            task.wait(TenantConfig.SpinPollInterval)
        end
        spinWatcher = nil
    end)
end

local function stopSpinWatcher()
    TenantState.SpinEnabled = false
    if spinWatcher then
        task.cancel(spinWatcher)
        spinWatcher = nil
    end
end

local function startTenantWorker()
    if tenantThread then return end
    tenantThread = task.spawn(function()
        while TenantState.Running and isScriptRunning do
            local rf = getTenantRemote()
            if rf then
                local ok, result = pcall(function()
                    return rf:InvokeServer(true)
                end)
                if ok then
                    TenantState.CallCount += 1
                    if result == true then
                        TenantState.AcceptCount += 1
                    end
                    onTenantUpdate()
                else
                    warn("[AutoAccPenyewa Error]:", result)
                end
            else
                warn("[AutoAccPenyewa]: Remote PenyewaService.Respond tidak ditemukan")
            end
            task.wait(TenantConfig.Interval)
        end
        tenantThread = nil
    end)
end

local function stopTenantWorker()
    TenantState.Running = false
    if tenantThread then
        task.cancel(tenantThread)
        tenantThread = nil
    end
end


local isAntiAfkRunning = false
local antiAfkConn = nil
local antiAfkThread = nil
local ANTI_AFK_INTERVAL = 55 

local function antiAfkPulse()
    local ok = pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new(0, 0))
    end)

    if not ok then

        pcall(function()
            local vim = game:GetService("VirtualInputManager")
            vim:SendMouseButtonEvent(0, 0, 1, true, game, 0)
            task.wait(0.05)
            vim:SendMouseButtonEvent(0, 0, 1, false, game, 0)
        end)
    end
end

local function startAntiAfk()
    if antiAfkConn then return end


    antiAfkConn = LocalPlayer.Idled:Connect(antiAfkPulse)

    antiAfkThread = task.spawn(function()
        while isAntiAfkRunning and isScriptRunning do
            task.wait(ANTI_AFK_INTERVAL)
            if not isAntiAfkRunning or not isScriptRunning then break end
            antiAfkPulse()
        end
    end)
end

local function stopAntiAfk()
    isAntiAfkRunning = false
    if antiAfkConn then
        antiAfkConn:Disconnect()
        antiAfkConn = nil
    end
    if antiAfkThread then
        task.cancel(antiAfkThread)
        antiAfkThread = nil
    end
end


local BlindboxHub = (function()
    local GachaConfig = {
        SpinMode = "MONEY",      
        ClaimDelay = 0.20,       
        CycleCooldown = 2.0     
    }

    local GachaState = {
        Running = false,
        Phase = "IDLE",         
        BoxesOpened = 0,
        TotalOpened = 0,
        CycleCount = 0,
        CurrentResults = {},
        LastResultText = "Belum ada riwayat gacha. Tekan START untuk memulai."
    }

    local cb = { blindbox = function() end } 

    local spinMoneyRF = nil
    local spinGoldRF = nil
    local claimRF = nil

    local function getGachaRemote(name)
        local rf = nil
        pcall(function()
            rf = ReplicatedStorage
                :WaitForChild("NKSystem", 5)
                :WaitForChild("Packages", 5)
                :WaitForChild("Knit", 5)
                :WaitForChild("Services", 5)
                :WaitForChild("GachaService", 5)
                :WaitForChild("RF", 5)
                :WaitForChild(name, 5)
        end)
        return rf
    end


    local function parseItemNames(raw)
        local items = {}
        if type(raw) ~= "table" then return items end

        local function checkTable(t, depth)
            if depth > 4 then return end
            if type(t) ~= "table" then return end

            local name = t.nama or t.name or t.Nama or t.Name or t.Item or t.Reward
            if name then
                local qty = t.jumlah or t.count or t.amount or t.stok or 1
                table.insert(items, string.format("%s (x%s)", tostring(name), tostring(qty)))
                return
            end

            for _, val in pairs(t) do
                if type(val) == "table" then
                    checkTable(val, depth + 1)
                elseif type(val) == "string" and #val > 2 and not (val == "ok" or val == "true") then
                    table.insert(items, val)
                end
            end
        end

        checkTable(raw, 1)
        return items
    end


    local function doSpinWithMoney()
        if not spinMoneyRF or not spinMoneyRF.Parent then
            spinMoneyRF = getGachaRemote("SpinX10WithMoney")
        end
        if not spinMoneyRF then
            warn("[AutoGacha]: Remote GachaService.SpinX10WithMoney tidak ditemukan")
            return false, nil
        end

        local ok, res = pcall(function()
            return spinMoneyRF:InvokeServer()
        end)
        return ok, res
    end

    local function doSpinWithGold()
        if not spinGoldRF or not spinGoldRF.Parent then
            spinGoldRF = getGachaRemote("SpinX10Natal")
        end
        if not spinGoldRF then
            warn("[AutoGacha]: Remote GachaService.SpinX10Natal tidak ditemukan")
            return false, nil
        end

        local ok, packed = pcall(function()
            return table.pack(spinGoldRF:InvokeServer())
        end)
        if not ok or type(packed) ~= "table" then
            return false, packed
        end
        return true, packed[1]
    end

    local function doClaimReward(boxIndex)
        if not claimRF or not claimRF.Parent then
            claimRF = getGachaRemote("ClaimOneMultiReward")
        end
        if not claimRF then
            warn("[AutoGacha]: Remote GachaService.ClaimOneMultiReward tidak ditemukan")
            return false, nil
        end

        local ok, res = pcall(function()
           
            return claimRF:InvokeServer(boxIndex or 1)
        end)
        return ok, res
    end

    -- LOGIKA AUTO GACHA LOOP
    local workerThread = nil

    local function updateUI()
        print(string.format("[AutoGacha] %s | Box %d/10 | Putaran %d | %s",
            GachaState.Phase, GachaState.BoxesOpened, GachaState.CycleCount, GachaState.LastResultText))
        cb.blindbox()
    end

    local function runGachaCycle()
        GachaState.Phase = "RESET"
        GachaState.BoxesOpened = 0
        table.clear(GachaState.CurrentResults)
        GachaState.LastResultText = "Mereset data putaran lama... Bersiap memutar."
        updateUI()
        task.wait(0.3)

        local isGold = (GachaConfig.SpinMode == "GOLD")
        GachaState.Phase = "SPINNING"
        GachaState.LastResultText = isGold
            and "Memutar Gacha 10x (Gold / Natal)..."
            or "Memutar Gacha 10x (Pakai Uang)..."
        updateUI()

        local okSpin, spinRes
        if isGold then
            okSpin, spinRes = doSpinWithGold()
        else
            okSpin, spinRes = doSpinWithMoney()
        end
        if not okSpin or not spinRes then
            GachaState.Phase = "ERROR"
            GachaState.LastResultText = "Gagal menghubungi server gacha!"
            updateUI()
            return false
        end

        if type(spinRes) == "table" and spinRes.ok == false then
            GachaState.Phase = "ERROR"
            local msg = spinRes.msg or spinRes.message or "Uang tidak cukup / ditolak server"
            GachaState.LastResultText = "Spin ditolak: " .. tostring(msg)
            updateUI()
            return false
        end

        local rawResults = (type(spinRes) == "table" and (spinRes.results or spinRes.Results)) or spinRes
        local parsedItems = parseItemNames(rawResults)
        GachaState.CurrentResults = parsedItems

        GachaState.Phase = "OPENING"
        for boxIndex = 1, 10 do
            if not GachaState.Running or not isScriptRunning then break end

            local okClaim, claimRes = doClaimReward(boxIndex)
            GachaState.BoxesOpened = boxIndex
            GachaState.TotalOpened += 1

            local itemName = parsedItems[boxIndex] or ("Box #" .. boxIndex)
            GachaState.LastResultText = string.format("Membuka Box %d/10: %s", boxIndex, tostring(itemName))
            updateUI()

            task.wait(GachaConfig.ClaimDelay)
        end

        GachaState.Phase = "COMPLETED"
        GachaState.CycleCount += 1

        if #parsedItems > 0 then
            local preview = {}
            for i = 1, math.min(6, #parsedItems) do
                table.insert(preview, parsedItems[i])
            end
            local listText = table.concat(preview, ", ")
            if #parsedItems > 6 then
                listText = listText .. string.format(" (+%d lagi)", #parsedItems - 6)
            end
            GachaState.LastResultText = string.format("10 Box Selesai! Dapat: %s", listText)
        else
            GachaState.LastResultText = "10 Box Selesai! Hadiah berhasil masuk ke tas."
        end
        updateUI()

        return true
    end

    local function startGachaWorker()
        if workerThread then return end
        workerThread = task.spawn(function()
            while GachaState.Running and isScriptRunning do
                local success = runGachaCycle()
                if not GachaState.Running or not isScriptRunning then break end

                if success then
                    task.wait(GachaConfig.CycleCooldown)
                else
                    task.wait(2.5)
                end
            end
            GachaState.Phase = "IDLE"
            workerThread = nil
            updateUI()
        end)
    end

    local function stopGachaWorker()
        GachaState.Running = false
        if workerThread then
            task.cancel(workerThread)
            workerThread = nil
        end
        GachaState.Phase = "IDLE"
        updateUI()
    end

    return {
        cb = cb,
        GachaConfig = GachaConfig, GachaState = GachaState,
        startGachaWorker = startGachaWorker, stopGachaWorker = stopGachaWorker,
        stopAll = stopGachaWorker
    }
end)()


local viewport = (Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize) or Vector2.new(1280, 720)
local WIN_WIDTH = math.clamp(400 + 92, 340, math.max(340, viewport.X - 20)) -- 92 = lebar sidebar tab kiri
local WIN_HEIGHT = math.clamp(500, 445, math.max(445, viewport.Y - 40))
local MINI_HEIGHT = 46

local TWEEN_SMOOTH = TweenInfo.new(0.25, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
local TWEEN_FAST   = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)


do
    local genv = (typeof(getgenv) == "function" and getgenv()) or _G
    if genv.__IndoKostShutdown then
        pcall(genv.__IndoKostShutdown)
        genv.__IndoKostShutdown = nil
    end
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "IndoKostUltraHub"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

do
    if syn and typeof(syn.protect_gui) == "function" then
        pcall(syn.protect_gui, ScreenGui)
    end

    local mounted = false

    if typeof(gethui) == "function" then
        local okHui, hui = pcall(gethui)
        if okHui and hui then
            pcall(function() ScreenGui.Parent = hui end)
            mounted = ScreenGui.Parent ~= nil
        end
    end

    if not mounted and CoreGui then
        pcall(function() ScreenGui.Parent = CoreGui end)
        mounted = ScreenGui.Parent ~= nil
    end

    if not mounted then
        ScreenGui.Parent = PlayerGui
    end
end

-- Main Window [JJK Theme]
local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Size = UDim2.new(0, WIN_WIDTH, 0, WIN_HEIGHT)
MainFrame.Position = UDim2.new(0.5, -WIN_WIDTH / 2, 0.18, 0)
MainFrame.BackgroundColor3 = Color3.fromRGB(8, 5, 12)
MainFrame.BorderSizePixel = 0
MainFrame.ClipsDescendants = true
MainFrame.Active = true
MainFrame.Parent = ScreenGui

local MainCorner = Instance.new("UICorner", MainFrame)
MainCorner.CornerRadius = UDim.new(0, 16)

local MainStroke = Instance.new("UIStroke", MainFrame)
MainStroke.Color = Color3.fromRGB(160, 20, 40)
MainStroke.Thickness = 1.8

local MainGradient = Instance.new("UIGradient", MainFrame)
MainGradient.Rotation = 135
MainGradient.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0.0, Color3.fromRGB(14, 6, 18)),
    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(10, 4, 14)),
    ColorSequenceKeypoint.new(1.0, Color3.fromRGB(6, 2, 10))
})


local GojoBg = Instance.new("ImageLabel")
GojoBg.Name = "GojoBg"
GojoBg.Size = UDim2.new(1, 0, 1, 0)
GojoBg.Position = UDim2.new(0, 0, 0, 0)
GojoBg.BackgroundTransparency = 1
GojoBg.Image = "rbxassetid://15134244566" 
GojoBg.ScaleType = Enum.ScaleType.Crop
GojoBg.ImageTransparency = 0.72
GojoBg.ZIndex = 0
GojoBg.Parent = MainFrame
Instance.new("UICorner", GojoBg).CornerRadius = UDim.new(0, 16)


local BgOverlay = Instance.new("Frame")
BgOverlay.Name = "BgOverlay"
BgOverlay.Size = UDim2.new(1, 0, 1, 0)
BgOverlay.Position = UDim2.new(0, 0, 0, 0)
BgOverlay.BackgroundColor3 = Color3.fromRGB(5, 2, 10)
BgOverlay.BackgroundTransparency = 0.35
BgOverlay.BorderSizePixel = 0
BgOverlay.ZIndex = 1
BgOverlay.Parent = MainFrame
Instance.new("UICorner", BgOverlay).CornerRadius = UDim.new(0, 16)


local Header = Instance.new("Frame")
Header.Name = "Header"
Header.Size = UDim2.new(1, 0, 0, MINI_HEIGHT)
Header.BackgroundColor3 = Color3.fromRGB(10, 4, 16)
Header.BorderSizePixel = 0
Header.ZIndex = 2
Header.Parent = MainFrame

local HeaderCorner = Instance.new("UICorner", Header)
HeaderCorner.CornerRadius = UDim.new(0, 16)

local HeaderStroke = Instance.new("UIStroke", Header)
HeaderStroke.Color = Color3.fromRGB(140, 15, 35)
HeaderStroke.Thickness = 1.2

local HeaderGrad = Instance.new("UIGradient", Header)
HeaderGrad.Rotation = 90
HeaderGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(18, 6, 24)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(8, 3, 14))
})

local GojoFrame = Instance.new("Frame")
GojoFrame.Size = UDim2.new(0, 36, 0, 36)
GojoFrame.Position = UDim2.new(0, 6, 0.5, -18)
GojoFrame.BackgroundColor3 = Color3.fromRGB(80, 10, 20)
GojoFrame.BorderSizePixel = 0
GojoFrame.Parent = Header
Instance.new("UICorner", GojoFrame).CornerRadius = UDim.new(0, 8)

local GojoFrameStroke = Instance.new("UIStroke", GojoFrame)
GojoFrameStroke.Color = Color3.fromRGB(200, 30, 60)
GojoFrameStroke.Thickness = 1.5

local GojoImage = Instance.new("ImageLabel")
GojoImage.Size = UDim2.new(1, 0, 1, 0)
GojoImage.Position = UDim2.new(0, 0, 0, 0)
GojoImage.BackgroundTransparency = 1
GojoImage.Image = "rbxassetid://11486398809" 
GojoImage.ScaleType = Enum.ScaleType.Crop
GojoImage.Parent = GojoFrame
Instance.new("UICorner", GojoImage).CornerRadius = UDim.new(0, 8)

local TitleLabel = Instance.new("TextLabel")
TitleLabel.Size = UDim2.new(1, -160, 0, 18)
TitleLabel.Position = UDim2.new(0, 50, 0, 6)
TitleLabel.BackgroundTransparency = 1
TitleLabel.Font = Enum.Font.GothamBlack
TitleLabel.Text = "⚔ INDO-KOST HUB"
TitleLabel.TextColor3 = Color3.fromRGB(255, 245, 245)
TitleLabel.TextSize = 12
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
TitleLabel.Parent = Header

local TitleGrad = Instance.new("UIGradient", TitleLabel)
TitleGrad.Rotation = 0
TitleGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 100, 100)),
    ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 255, 255)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(220, 180, 255))
})

local SubTitleLabel = Instance.new("TextLabel")
SubTitleLabel.Size = UDim2.new(1, -160, 0, 14)
SubTitleLabel.Position = UDim2.new(0, 50, 0, 25)
SubTitleLabel.BackgroundTransparency = 1
SubTitleLabel.Font = Enum.Font.GothamBold
SubTitleLabel.Text = "👑 SMITH GANTENG  •  呪術廻戦"
SubTitleLabel.TextColor3 = Color3.fromRGB(220, 160, 50)
SubTitleLabel.TextSize = 9
SubTitleLabel.TextXAlignment = Enum.TextXAlignment.Left
SubTitleLabel.Parent = Header

local HeaderControls = Instance.new("Frame")
HeaderControls.Size = UDim2.new(0, 68, 1, 0)
HeaderControls.Position = UDim2.new(1, -74, 0, 0)
HeaderControls.BackgroundTransparency = 1
HeaderControls.Parent = Header

local ControlsLayout = Instance.new("UIListLayout", HeaderControls)
ControlsLayout.FillDirection = Enum.FillDirection.Horizontal
ControlsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
ControlsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
ControlsLayout.Padding = UDim.new(0, 6)

local function createHeaderIconBtn(symbol, bgHover, txtColor)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, 26, 0, 26)
    btn.BackgroundColor3 = Color3.fromRGB(28, 10, 20)
    btn.BorderSizePixel = 0
    btn.Font = Enum.Font.GothamBold
    btn.Text = symbol
    btn.TextColor3 = txtColor or Color3.fromRGB(200, 150, 160)
    btn.TextSize = 11
    btn.AutoButtonColor = false
    btn.Parent = HeaderControls
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
    local st = Instance.new("UIStroke", btn)
    st.Color = Color3.fromRGB(100, 20, 35)
    st.Thickness = 1

    btn.MouseEnter:Connect(function()
        TweenService:Create(btn, TWEEN_FAST, { BackgroundColor3 = bgHover }):Play()
    end)
    btn.MouseLeave:Connect(function()
        TweenService:Create(btn, TWEEN_FAST, { BackgroundColor3 = Color3.fromRGB(28, 10, 20) }):Play()
    end)

    return btn
end

local MiniBtn = createHeaderIconBtn("—", Color3.fromRGB(60, 20, 40), Color3.fromRGB(220, 160, 180))
local CloseBtn = createHeaderIconBtn("✕", Color3.fromRGB(180, 15, 35), Color3.fromRGB(255, 100, 120))

local SukunaPortrait = Instance.new("ImageLabel")
SukunaPortrait.Name = "SukunaPortrait"
SukunaPortrait.Size = UDim2.new(0, 28, 0, 36)
SukunaPortrait.Position = UDim2.new(1, -108, 0.5, -18)
SukunaPortrait.BackgroundTransparency = 1
SukunaPortrait.Image = "rbxassetid://6521912815" 
SukunaPortrait.ScaleType = Enum.ScaleType.Fit
SukunaPortrait.ImageTransparency = 0.15
SukunaPortrait.Parent = Header


local JJKBanner = Instance.new("Frame")
JJKBanner.Name = "JJKBanner"
JJKBanner.Size = UDim2.new(1, 0, 0, 5)
JJKBanner.Position = UDim2.new(0, 0, 0, MINI_HEIGHT + 1)
JJKBanner.BackgroundColor3 = Color3.fromRGB(180, 15, 35)
JJKBanner.BorderSizePixel = 0
JJKBanner.Parent = MainFrame

local JJKBannerGrad = Instance.new("UIGradient", JJKBanner)
JJKBannerGrad.Rotation = 0
JJKBannerGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(80, 0, 15)),
    ColorSequenceKeypoint.new(0.3, Color3.fromRGB(220, 20, 50)),
    ColorSequenceKeypoint.new(0.7, Color3.fromRGB(220, 20, 50)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(80, 0, 15))
})

local _ = (function()
local TabBar = Instance.new("Frame")
TabBar.Name = "TabBar"
TabBar.Size = UDim2.new(0, 86, 1, -(MINI_HEIGHT + 10 + 30))
TabBar.Position = UDim2.new(0, 8, 0, MINI_HEIGHT + 10)
TabBar.BackgroundColor3 = Color3.fromRGB(12, 5, 18)
TabBar.BorderSizePixel = 0
TabBar.Parent = MainFrame
Instance.new("UICorner", TabBar).CornerRadius = UDim.new(0, 10)
local tabStroke = Instance.new("UIStroke", TabBar)
tabStroke.Color = Color3.fromRGB(120, 15, 30)
tabStroke.Thickness = 1

local TabListLayout = Instance.new("UIListLayout", TabBar)
TabListLayout.FillDirection = Enum.FillDirection.Vertical
TabListLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
TabListLayout.VerticalAlignment = Enum.VerticalAlignment.Top
TabListLayout.SortOrder = Enum.SortOrder.LayoutOrder
TabListLayout.Padding = UDim.new(0, 6)
Instance.new("UIPadding", TabBar).PaddingTop = UDim.new(0, 6)

local function createTabPill(title)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -10, 0, 36)
    btn.BackgroundColor3 = Color3.fromRGB(12, 5, 18)
    btn.BorderSizePixel = 0
    btn.Font = Enum.Font.GothamBold
    btn.Text = title
    btn.TextColor3 = Color3.fromRGB(120, 80, 90)
    btn.TextSize = 10
    btn.TextScaled = true
    btn.AutoButtonColor = false
    btn.Parent = TabBar
    local sizeLimit = Instance.new("UITextSizeConstraint", btn)
    sizeLimit.MaxTextSize = 10
    sizeLimit.MinTextSize = 6
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 6)
    return btn
end

local TabTenantBtn = createTabPill("🏠 SEWA")
local TabBlindboxBtn = createTabPill("🎁 BLINDBOX")


local ContentFrame = Instance.new("Frame")
ContentFrame.Name = "ContentFrame"
ContentFrame.Size = UDim2.new(1, -112, 1, -(MINI_HEIGHT + 44))
ContentFrame.Position = UDim2.new(0, 100, 0, MINI_HEIGHT + 14)
ContentFrame.BackgroundTransparency = 1
ContentFrame.Parent = MainFrame

local function createModernCard(parent, height, posY)
    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, 0, 0, height)
    card.Position = UDim2.new(0, 0, 0, posY)
    card.BackgroundColor3 = Color3.fromRGB(14, 6, 18)
    card.BorderSizePixel = 0
    card.Parent = parent
    Instance.new("UICorner", card).CornerRadius = UDim.new(0, 10)
    local stroke = Instance.new("UIStroke", card)
    stroke.Color = Color3.fromRGB(100, 15, 30)
    stroke.Thickness = 1
    return card
end

local function createHeroToggle(parent, name, text, posY)
    local btn = Instance.new("TextButton")
    btn.Name = name
    btn.Size = UDim2.new(1, 0, 0, 42)
    btn.Position = UDim2.new(0, 0, 1, posY)
    btn.BackgroundColor3 = Color3.fromRGB(225, 29, 72)
    btn.BorderSizePixel = 0
    btn.Font = Enum.Font.GothamBold
    btn.Text = text
    btn.TextColor3 = Color3.fromRGB(255, 255, 255)
    btn.TextSize = 11
    btn.AutoButtonColor = false
    btn.Parent = parent
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 10)

    local grad = Instance.new("UIGradient", btn)
    grad.Rotation = 45
    grad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(244, 63, 94)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(225, 29, 72))
    })
    return btn, grad
end


local TenantPage = Instance.new("Frame")
TenantPage.Name = "TenantPage"
TenantPage.Size = UDim2.new(1, 0, 1, 0)
TenantPage.BackgroundTransparency = 1
TenantPage.Visible = false
TenantPage.Parent = ContentFrame

do
    local statusCard = createModernCard(TenantPage, 48, 0)

    local icon = Instance.new("TextLabel")
    icon.Size = UDim2.new(0, 24, 0, 24)
    icon.Position = UDim2.new(0, 12, 0.5, -12)
    icon.BackgroundTransparency = 1
    icon.Font = Enum.Font.GothamBold
    icon.Text = "🏠"
    icon.TextSize = 16
    icon.Parent = statusCard

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -120, 0, 16)
    title.Position = UDim2.new(0, 42, 0, 8)
    title.BackgroundTransparency = 1
    title.Font = Enum.Font.GothamBold
    title.Text = "Auto Acc Penyewa"
    title.TextColor3 = Color3.fromRGB(240, 240, 250)
    title.TextSize = 11
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = statusCard

    local sub = Instance.new("TextLabel")
    sub.Size = UDim2.new(1, -120, 0, 14)
    sub.Position = UDim2.new(0, 42, 0, 25)
    sub.BackgroundTransparency = 1
    sub.Font = Enum.Font.Gotham
    sub.Text = "Diterima: 0 | Req: 0 | Spin: 0"
    sub.TextColor3 = Color3.fromRGB(140, 145, 165)
    sub.TextSize = 10
    sub.TextXAlignment = Enum.TextXAlignment.Left
    sub.Parent = statusCard

    local badge = Instance.new("Frame")
    badge.Size = UDim2.new(0, 68, 0, 22)
    badge.Position = UDim2.new(1, -78, 0.5, -11)
    badge.BackgroundColor3 = Color3.fromRGB(30, 33, 46)
    badge.BorderSizePixel = 0
    badge.Parent = statusCard
    Instance.new("UICorner", badge).CornerRadius = UDim.new(0, 6)

    local badgeText = Instance.new("TextLabel")
    badgeText.Size = UDim2.new(1, 0, 1, 0)
    badgeText.BackgroundTransparency = 1
    badgeText.Font = Enum.Font.GothamBold
    badgeText.Text = "● OFF"
    badgeText.TextColor3 = Color3.fromRGB(160, 165, 185)
    badgeText.TextSize = 9
    badgeText.Parent = badge

    local infoCard = createModernCard(TenantPage, 48, 54)
    local info = Instance.new("TextLabel")
    info.Size = UDim2.new(1, -24, 1, 0)
    info.Position = UDim2.new(0, 12, 0, 0)
    info.BackgroundTransparency = 1
    info.Font = Enum.Font.GothamMedium
    info.Text = "Penyewa: belum terdeteksi\nSpin otomatis saat penyewa sudah 10 | Anti-AFK"
    info.TextColor3 = Color3.fromRGB(150, 155, 175)
    info.TextSize = 9
    info.TextWrapped = true
    info.Parent = infoCard

    local toggleBtn, toggleGrad = createHeroToggle(TenantPage, "ToggleTenantBtn", "▶  START AUTO ACC PENYEWA", -140)
    local spinBtn, spinGrad = createHeroToggle(TenantPage, "ToggleSpinBtn", "▶  START AUTO SPIN (SAAT 10 PENYEWA)", -92)
    local afkBtn, afkGrad = createHeroToggle(TenantPage, "ToggleAfkBtn", "▶  START ANTI AFK", -44)

    onTenantUpdate = function()
        sub.Text = string.format("Diterima: %d | Req: %d | Spin: %d", TenantState.AcceptCount, TenantState.CallCount, TenantState.SpinCount)
        if TenantState.DetectedTenants ~= nil then
            info.Text = string.format("Penyewa: %d/%d (%s)\nSpin otomatis saat penyewa sudah %d",
                TenantState.DetectedTenants, TenantConfig.SpinAt, TenantState.DetectSource, TenantConfig.SpinAt)
        else
            info.Text = string.format("Penyewa: belum terdeteksi (hitung dari diterima)\nSpin otomatis tiap %d penyewa", TenantConfig.SpinAt)
        end
    end

    local function toggleTenantAcc()
        TenantState.Running = not TenantState.Running

        if TenantState.Running then
            toggleGrad.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromRGB(52, 211, 153)),
                ColorSequenceKeypoint.new(1, Color3.fromRGB(16, 185, 129))
            })
            toggleBtn.Text = "■  STOP AUTO ACC PENYEWA (RUNNING)"
            badgeText.Text = "● ACTIVE"
            badgeText.TextColor3 = Color3.fromRGB(52, 211, 153)
            badge.BackgroundColor3 = Color3.fromRGB(20, 45, 35)
            startTenantWorker()
        else
            toggleGrad.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromRGB(244, 63, 94)),
                ColorSequenceKeypoint.new(1, Color3.fromRGB(225, 29, 72))
            })
            toggleBtn.Text = "▶  START AUTO ACC PENYEWA"
            badgeText.Text = "● OFF"
            badgeText.TextColor3 = Color3.fromRGB(160, 165, 185)
            badge.BackgroundColor3 = Color3.fromRGB(30, 33, 46)
            stopTenantWorker()
        end
    end
    table.insert(Connections, toggleBtn.Activated:Connect(toggleTenantAcc))

    local function toggleAutoSpin()
        TenantState.SpinEnabled = not TenantState.SpinEnabled

        if TenantState.SpinEnabled then
            spinGrad.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromRGB(52, 211, 153)),
                ColorSequenceKeypoint.new(1, Color3.fromRGB(16, 185, 129))
            })
            spinBtn.Text = "■  STOP AUTO SPIN (RUNNING)"
            TenantState.SpinArmed = true
            startSpinWatcher()
        else
            spinGrad.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromRGB(244, 63, 94)),
                ColorSequenceKeypoint.new(1, Color3.fromRGB(225, 29, 72))
            })
            spinBtn.Text = "▶  START AUTO SPIN (SAAT 10 PENYEWA)"
            stopSpinWatcher()
        end
    end
    table.insert(Connections, spinBtn.Activated:Connect(toggleAutoSpin))

    local function toggleAntiAfk()
        isAntiAfkRunning = not isAntiAfkRunning

        if isAntiAfkRunning then
            afkGrad.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromRGB(52, 211, 153)),
                ColorSequenceKeypoint.new(1, Color3.fromRGB(16, 185, 129))
            })
            afkBtn.Text = "■  STOP ANTI AFK (RUNNING)"
            startAntiAfk()
        else
            afkGrad.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromRGB(244, 63, 94)),
                ColorSequenceKeypoint.new(1, Color3.fromRGB(225, 29, 72))
            })
            afkBtn.Text = "▶  START ANTI AFK"
            stopAntiAfk()
        end
    end
    table.insert(Connections, afkBtn.Activated:Connect(toggleAntiAfk))

    toggleTenantAcc()
    toggleAutoSpin()
    toggleAntiAfk()
end


local BlindboxPage = (function()
    local B = BlindboxHub
    local GachaConfig, GachaState = B.GachaConfig, B.GachaState

    local page = Instance.new("Frame")
    page.Name = "BlindboxPage"
    page.Size = UDim2.new(1, 0, 1, 0)
    page.BackgroundTransparency = 1
    page.Visible = false
    page.Parent = ContentFrame

    local statusCard = createModernCard(page, 48, 0)

    local icon = Instance.new("TextLabel")
    icon.Size = UDim2.new(0, 24, 0, 24)
    icon.Position = UDim2.new(0, 12, 0.5, -12)
    icon.BackgroundTransparency = 1
    icon.Font = Enum.Font.GothamBold
    icon.Text = "🎁"
    icon.TextSize = 16
    icon.Parent = statusCard

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -120, 0, 16)
    title.Position = UDim2.new(0, 42, 0, 8)
    title.BackgroundTransparency = 1
    title.Font = Enum.Font.GothamBold
    title.Text = "Auto Gacha Blindbox (Pakai Uang)"
    title.TextColor3 = Color3.fromRGB(240, 240, 250)
    title.TextSize = 11
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = statusCard

    local sub = Instance.new("TextLabel")
    sub.Size = UDim2.new(1, -120, 0, 14)
    sub.Position = UDim2.new(0, 42, 0, 25)
    sub.BackgroundTransparency = 1
    sub.Font = Enum.Font.Gotham
    sub.Text = "Putaran 0 | Box 0/10 | Total 0"
    sub.TextColor3 = Color3.fromRGB(140, 145, 165)
    sub.TextSize = 10
    sub.TextTruncate = Enum.TextTruncate.AtEnd
    sub.TextXAlignment = Enum.TextXAlignment.Left
    sub.Parent = statusCard

    local badge = Instance.new("Frame")
    badge.Size = UDim2.new(0, 68, 0, 22)
    badge.Position = UDim2.new(1, -78, 0.5, -11)
    badge.BackgroundColor3 = Color3.fromRGB(30, 33, 46)
    badge.BorderSizePixel = 0
    badge.Parent = statusCard
    Instance.new("UICorner", badge).CornerRadius = UDim.new(0, 6)

    local badgeText = Instance.new("TextLabel")
    badgeText.Size = UDim2.new(1, 0, 1, 0)
    badgeText.BackgroundTransparency = 1
    badgeText.Font = Enum.Font.GothamBold
    badgeText.Text = "● OFF"
    badgeText.TextColor3 = Color3.fromRGB(160, 165, 185)
    badgeText.TextSize = 9
    badgeText.Parent = badge

    -- Card hasil / riwayat terakhir
    local resultCard = createModernCard(page, 62, 54)

    local resultLbl = Instance.new("TextLabel")
    resultLbl.Size = UDim2.new(1, -20, 1, -10)
    resultLbl.Position = UDim2.new(0, 10, 0, 5)
    resultLbl.BackgroundTransparency = 1
    resultLbl.Font = Enum.Font.Gotham
    resultLbl.Text = "[IDLE] " .. GachaState.LastResultText
    resultLbl.TextColor3 = Color3.fromRGB(190, 195, 215)
    resultLbl.TextSize = 10
    resultLbl.TextWrapped = true
    resultLbl.TextXAlignment = Enum.TextXAlignment.Left
    resultLbl.TextYAlignment = Enum.TextYAlignment.Top
    resultLbl.Parent = resultCard

    local inputsCard = createModernCard(page, 90, 122)

    local function makeInput(name, placeholder, defaultValue, labelText, posY)
        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(1, -24, 0, 12)
        lbl.Position = UDim2.new(0, 12, 0, posY)
        lbl.BackgroundTransparency = 1
        lbl.Font = Enum.Font.GothamBold
        lbl.Text = labelText
        lbl.TextColor3 = Color3.fromRGB(99, 102, 241)
        lbl.TextSize = 8
        lbl.TextXAlignment = Enum.TextXAlignment.Left
        lbl.Parent = inputsCard

        local box = Instance.new("TextBox")
        box.Name = name
        box.Size = UDim2.new(1, -24, 0, 24)
        box.Position = UDim2.new(0, 12, 0, posY + 14)
        box.BackgroundColor3 = Color3.fromRGB(15, 16, 24)
        box.BorderSizePixel = 0
        box.TextColor3 = Color3.fromRGB(240, 240, 250)
        box.Text = tostring(defaultValue)
        box.PlaceholderText = placeholder
        box.PlaceholderColor3 = Color3.fromRGB(100, 105, 125)
        box.Font = Enum.Font.Gotham
        box.TextSize = 10
        box.ClearTextOnFocus = false
        box.Parent = inputsCard
        Instance.new("UICorner", box).CornerRadius = UDim.new(0, 5)
        local bStroke = Instance.new("UIStroke", box)
        bStroke.Color = Color3.fromRGB(42, 46, 66)
        bStroke.Thickness = 1

        table.insert(Connections, box.Focused:Connect(function()
            TweenService:Create(bStroke, TWEEN_FAST, { Color = Color3.fromRGB(99, 102, 241) }):Play()
        end))
        table.insert(Connections, box.FocusLost:Connect(function()
            TweenService:Create(bStroke, TWEEN_FAST, { Color = Color3.fromRGB(42, 46, 66) }):Play()
        end))
        return box
    end

    local CooldownInput = makeInput("GachaCooldownInput", "Detik antar putaran 10x", GachaConfig.CycleCooldown, "JEDA ANTAR PUTARAN (DETIK):", 4)
    local ClaimInput = makeInput("GachaClaimDelayInput", "Detik antar box", GachaConfig.ClaimDelay, "JEDA BUKA TIAP BOX (DETIK):", 46)

    table.insert(Connections, CooldownInput.FocusLost:Connect(function()
        local n = tonumber(CooldownInput.Text)
        if n then
            GachaConfig.CycleCooldown = math.clamp(n, 0, 600)
        end
        CooldownInput.Text = tostring(GachaConfig.CycleCooldown)
    end))

    table.insert(Connections, ClaimInput.FocusLost:Connect(function()
        local n = tonumber(ClaimInput.Text)
        if n then
            GachaConfig.ClaimDelay = math.clamp(n, 0.05, 10)
        end
        ClaimInput.Text = tostring(GachaConfig.ClaimDelay)
    end))

    local modeCard = createModernCard(page, 40, 218)
    local modeLbl = Instance.new("TextLabel")
    modeLbl.Size = UDim2.new(1, -130, 1, 0)
    modeLbl.Position = UDim2.new(0, 12, 0, 0)
    modeLbl.BackgroundTransparency = 1
    modeLbl.Font = Enum.Font.GothamBold
    modeLbl.Text = "🎰 Mode Spin x10:"
    modeLbl.TextColor3 = Color3.fromRGB(230, 230, 245)
    modeLbl.TextSize = 10
    modeLbl.TextXAlignment = Enum.TextXAlignment.Left
    modeLbl.Parent = modeCard

    local modeBtn = Instance.new("TextButton")
    modeBtn.Name = "SpinModeBtn"
    modeBtn.Size = UDim2.new(0, 114, 0, 24)
    modeBtn.Position = UDim2.new(1, -124, 0.5, -12)
    modeBtn.BackgroundColor3 = Color3.fromRGB(16, 185, 129)
    modeBtn.BorderSizePixel = 0
    modeBtn.Font = Enum.Font.GothamBold
    modeBtn.Text = "💰 UANG"
    modeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    modeBtn.TextSize = 9.5
    modeBtn.AutoButtonColor = false
    modeBtn.Parent = modeCard
    Instance.new("UICorner", modeBtn).CornerRadius = UDim.new(0, 6)

    local toggleBtn, toggleGrad = createHeroToggle(page, "ToggleBlindboxBtn", "▶  START AUTO GACHA (PAKAI UANG)", -44)

    local function repaint()
        local isGold = (GachaConfig.SpinMode == "GOLD")
        title.Text = isGold and "Auto Gacha Blindbox (x10 Gold)" or "Auto Gacha Blindbox (Pakai Uang)"
        modeBtn.Text = isGold and "🌟 GOLD (NATAL)" or "💰 UANG"
        modeBtn.BackgroundColor3 = isGold and Color3.fromRGB(217, 119, 6) or Color3.fromRGB(16, 185, 129)

        if GachaState.Running then
            toggleGrad.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromRGB(52, 211, 153)),
                ColorSequenceKeypoint.new(1, Color3.fromRGB(16, 185, 129))
            })
            toggleBtn.Text = isGold and "■  STOP AUTO SPIN x10 GOLD" or "■  STOP AUTO GACHA (RUNNING)"
            badgeText.Text = "● ACTIVE"
            badgeText.TextColor3 = Color3.fromRGB(52, 211, 153)
            badge.BackgroundColor3 = Color3.fromRGB(20, 45, 35)
        else
            toggleGrad.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromRGB(244, 63, 94)),
                ColorSequenceKeypoint.new(1, Color3.fromRGB(225, 29, 72))
            })
            toggleBtn.Text = isGold and "▶  START AUTO SPIN x10 GOLD" or "▶  START AUTO GACHA (PAKAI UANG)"
            badgeText.Text = "● OFF"
            badgeText.TextColor3 = Color3.fromRGB(160, 165, 185)
            badge.BackgroundColor3 = Color3.fromRGB(30, 33, 46)
        end
    end

    table.insert(Connections, modeBtn.Activated:Connect(function()
        GachaConfig.SpinMode = (GachaConfig.SpinMode == "MONEY") and "GOLD" or "MONEY"
        repaint()
    end))

    B.cb.blindbox = function()
        sub.Text = string.format("Putaran %d | Box %d/10 | Total %d",
            GachaState.CycleCount, GachaState.BoxesOpened, GachaState.TotalOpened)
        resultLbl.Text = string.format("[%s] %s", GachaState.Phase, GachaState.LastResultText)
        repaint()
    end

    table.insert(Connections, toggleBtn.Activated:Connect(function()
        GachaState.Running = not GachaState.Running
        if GachaState.Running then
            B.startGachaWorker()
        else
            B.stopGachaWorker()
        end
        repaint()
    end))

    return page
end)()


local Footer = Instance.new("Frame")
Footer.Name = "Footer"
Footer.Size = UDim2.new(1, 0, 0, 22)
Footer.Position = UDim2.new(0, 0, 1, -22)
Footer.BackgroundColor3 = Color3.fromRGB(10, 4, 14)
Footer.BorderSizePixel = 0
Footer.Parent = MainFrame

local FooterStroke = Instance.new("UIStroke", Footer)
FooterStroke.Color = Color3.fromRGB(100, 15, 25)
FooterStroke.Thickness = 1

local FooterLabel = Instance.new("TextLabel")
FooterLabel.Size = UDim2.new(1, 0, 1, 0)
FooterLabel.BackgroundTransparency = 1
FooterLabel.Font = Enum.Font.GothamBold
FooterLabel.Text = "⚔ 呪術廻戦  •  smith ganteng  •  呪術廻戦 ⚔"
FooterLabel.TextColor3 = Color3.fromRGB(180, 20, 40)
FooterLabel.TextSize = 10
FooterLabel.Parent = Footer


local TAB_ACTIVE_BG   = Color3.fromRGB(140, 15, 30)
local TAB_INACTIVE_BG = Color3.fromRGB(12, 5, 18)
local TAB_ACTIVE_TXT  = Color3.fromRGB(255, 230, 235)
local TAB_INACTIVE_TXT = Color3.fromRGB(120, 80, 90)

local TAB_MAP = {
    Tenant = { page = TenantPage, btn = TabTenantBtn },
    Blindbox = { page = BlindboxPage, btn = TabBlindboxBtn },
}

local function switchTab(tab)
    for name, entry in pairs(TAB_MAP) do
        local active = (name == tab)
        entry.page.Visible = active
        TweenService:Create(entry.btn, TWEEN_SMOOTH, {
            BackgroundColor3 = active and TAB_ACTIVE_BG or TAB_INACTIVE_BG,
            TextColor3 = active and TAB_ACTIVE_TXT or TAB_INACTIVE_TXT
        }):Play()
    end
end

-- Tab awal
switchTab("Tenant")

table.insert(Connections, TabTenantBtn.Activated:Connect(function() switchTab("Tenant") end))
table.insert(Connections, TabBlindboxBtn.Activated:Connect(function() switchTab("Blindbox") end))




local isMinimized = false
table.insert(Connections, MiniBtn.Activated:Connect(function()
    isMinimized = not isMinimized
    local targetHeight = isMinimized and MINI_HEIGHT or WIN_HEIGHT

    TabBar.Visible = not isMinimized
    ContentFrame.Visible = not isMinimized
    Footer.Visible = not isMinimized
    MiniBtn.Text = isMinimized and "+" or "—"

    TweenService:Create(MainFrame, TWEEN_SMOOTH, {
        Size = UDim2.new(0, WIN_WIDTH, 0, targetHeight)
    }):Play()
end))

end)()
do
    local dragging = false
    local dragInput, dragStart, startPos

    table.insert(Connections, Header.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = MainFrame.Position

            local endConn
            endConn = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                    if endConn then endConn:Disconnect() end
                end
            end)
        end
    end))

    table.insert(Connections, Header.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end))

    table.insert(Connections, UserInputService.InputChanged:Connect(function(input)
        if dragging and input == dragInput and dragStart then
            local delta = input.Position - dragStart
            MainFrame.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end))
end

local function shutdown()
    isScriptRunning = false
    pcall(stopTenantWorker)
    pcall(stopSpinWatcher)
    pcall(stopAntiAfk)
    pcall(BlindboxHub.stopAll)

    for _, conn in ipairs(Connections) do
        if conn and conn.Disconnect then pcall(function() conn:Disconnect() end) end
    end
    table.clear(Connections)

    pcall(function() ScreenGui:Destroy() end)
end

table.insert(Connections, CloseBtn.Activated:Connect(shutdown))

do
    local genv = (typeof(getgenv) == "function" and getgenv()) or _G
    genv.__IndoKostShutdown = shutdown
end