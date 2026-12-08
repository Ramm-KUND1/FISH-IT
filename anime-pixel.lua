local CONFIG = {
    ROLL_DELAY = 0.45,
    BATTLE_DELAY = 0.35,
    CLAIM_INTERVAL = 2.5,
    UPGRADE_INTERVAL = 1.5,
    AWAKEN_INTERVAL = 3.5,
    MODE_INTERVAL = 2.0,
    GEAR_INTERVAL = 3.0,
    ICON_ASSET_ID = 82229065321568,
    DEFAULT_UPGRADE_ARGS = { "scroll", "avenger", "s", "1" },
}

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")

local CoreGui = nil
pcall(function() CoreGui = game:GetService("CoreGui") end)

local StatsService = nil
pcall(function() StatsService = game:GetService("Stats") end)

local lp = Players and Players.LocalPlayer
if not lp then return end

local pgui = lp:FindFirstChildOfClass("PlayerGui") or lp:FindFirstChild("PlayerGui")
if not pgui then
    pcall(function() pgui = lp:WaitForChild("PlayerGui", 5) end)
end
if not pgui then return end

local gEnv = nil
pcall(function()
    if type(getgenv) == "function" then gEnv = getgenv() end
end)

local GUI_NAME = "RamHubPixelLegendsUI"

for _, tbl in ipairs({ gEnv, _G }) do
    if type(tbl) == "table" and type(tbl.RamHubPixelShutdown) == "function" then
        pcall(tbl.RamHubPixelShutdown)
        tbl.RamHubPixelShutdown = nil
    end
end

do
    local roots = { pgui }
    if CoreGui then table.insert(roots, CoreGui) end
    if type(gethui) == "function" then
        local okH, hui = pcall(gethui)
        if okH and hui then table.insert(roots, hui) end
    end
    for _, root in ipairs(roots) do
        for _, name in ipairs({ GUI_NAME, "ShootForPetsSidebarHubUI" }) do
            pcall(function()
                local old = root:FindFirstChild(name)
                while old do
                    old:Destroy()
                    old = root:FindFirstChild(name)
                end
            end)
        end
    end
end

local function putGui(screenGui)
    if type(gethui) == "function" then
        local okH, hui = pcall(gethui)
        if okH and hui then
            local okP = pcall(function() screenGui.Parent = hui end)
            if okP and screenGui.Parent == hui then return true end
        end
    end
    if CoreGui then
        local ok1 = pcall(function() screenGui.Parent = CoreGui end)
        if ok1 and screenGui.Parent == CoreGui then return true end
    end
    local ok2 = pcall(function() screenGui.Parent = pgui end)
    return ok2 and screenGui.Parent == pgui
end

local function clampToScreen(obj, w, h)
    if not obj then return end
    pcall(function()
        local cam = Workspace.CurrentCamera
        local vp = (cam and cam.ViewportSize) or Vector2.new(800, 600)
        local p = obj.Position
        local x = math.clamp(p.X.Offset, 0, math.max(0, vp.X - w))
        local y = math.clamp(p.Y.Offset, 0, math.max(0, vp.Y - h))
        obj.Position = UDim2.fromOffset(x, y)
    end)
end

local function safeRequire(mod)
    if not mod or not mod:IsA("ModuleScript") then return nil end
    local ok, res = pcall(require, mod)
    if not ok then return nil end
    if type(res) == "table" then return res end
    if type(res) == "string" then
        local okJson, decoded = pcall(function() return HttpService:JSONDecode(res) end)
        if okJson and type(decoded) == "table" then return decoded end
    end
    return nil
end

local function addCorner(inst, offset, scale)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(scale or 0, offset or 0)
    c.Parent = inst
    return c
end

local function addStroke(inst, color, thickness)
    local s = Instance.new("UIStroke")
    s.Color = color
    s.Thickness = thickness or 1
    s.Parent = inst
    return s
end

-- ======================================================
--  LOAD REMOTES & SHARED/CLIENT MODULES
-- ======================================================
local RemotesFolder = ReplicatedStorage and ReplicatedStorage:FindFirstChild("Remotes")
local SharedFolder = ReplicatedStorage and ReplicatedStorage:FindFirstChild("Shared")
local ClientFolder = ReplicatedStorage and ReplicatedStorage:FindFirstChild("Client")

local RF = {}
local RE = {}

if RemotesFolder then
    for _, inst in ipairs(RemotesFolder:GetChildren()) do
        if inst:IsA("RemoteFunction") then
            RF[inst.Name] = inst
        elseif inst:IsA("RemoteEvent") then
            RE[inst.Name] = inst
        end
    end
end

local DefsMod = SharedFolder and safeRequire(SharedFolder:FindFirstChild("Defs"))
local UIMod = ClientFolder and safeRequire(ClientFolder:FindFirstChild("UI"))
local FieldMod = ClientFolder and safeRequire(ClientFolder:FindFirstChild("Field"))
local MenusMod = ClientFolder and safeRequire(ClientFolder:FindFirstChild("Menus"))

local BannerEntries = {
    { key = "1", id = "goldenage", label = "THE GOLDEN AGE", tag = "LIMITED MYTHIC" },
    { key = "2", id = "cloverrivals", label = "CLOVER RIVALS", tag = "LIMITED MYTHIC" },
    { key = "3", id = "tempest", label = "TEMPEST FLAMES", tag = "RATE UP" },
    { key = "4", id = "magus", label = "THORNS AND MAGIC", tag = "RATE UP" },
    { key = "5", id = "greattomb", label = "THE GREAT TOMB", tag = "FEATURED" },
    { key = "6", id = "adolla", label = "ADOLLA BURST", tag = "FEATURED" },
}

do
    if type(DefsMod) == "table" and type(DefsMod.Banners) == "table" then
        local loaded = {}
        for k, v in pairs(DefsMod.Banners) do
            if type(v) == "table" then
                local bKey = tostring(k)
                local bId = tostring(v.id or v.Id or k)
                local bName = tostring(v.name or v.Name or bId):upper()
                local bTag = tostring(v.tag or v.Tag or "")
                table.insert(loaded, {
                    key = bKey,
                    id = bId,
                    label = bName,
                    tag = bTag,
                })
            end
        end
        if #loaded > 0 then
            table.sort(loaded, function(a, b)
                local na, nb = tonumber(a.key), tonumber(b.key)
                if na and nb then return na < nb end
                if na then return true end
                if nb then return false end
                return tostring(a.key) < tostring(b.key)
            end)
            BannerEntries = loaded
        end
    end
end

local function invokeSafe(rf, ...)
    if not (rf and rf:IsA("RemoteFunction")) then return false, nil end
    local args = { ... }
    local ok, res = pcall(function()
        return rf:InvokeServer(table.unpack(args))
    end)
    return ok, res
end

local function fireSafe(re, ...)
    if not (re and re:IsA("RemoteEvent")) then return false end
    local args = { ... }
    local ok = pcall(function()
        re:FireServer(table.unpack(args))
    end)
    return ok
end

-- ======================================================
--  STATE & COUNTERS
-- ======================================================
local state = {
    autoRoll = false,
    rollCount = 1,
    selectedBannerIdx = 1,
    autoBattle = false,
    autoSpecial = false,
    autoSpeed = false,
    autoClaim = false,
    autoMode = false,
    selectedMode = "Story",
    autoUpgrade = false,
    upgradeArgs = {
        CONFIG.DEFAULT_UPGRADE_ARGS[1],
        CONFIG.DEFAULT_UPGRADE_ARGS[2],
        CONFIG.DEFAULT_UPGRADE_ARGS[3],
        CONFIG.DEFAULT_UPGRADE_ARGS[4],
    },
    autoAwaken = false,
    awakenStage = 1,
    autoEquipGear = false,
    notifyEnabled = true,
    totalRolls = 0,
    totalBattles = 0,
    totalClaims = 0,
    totalUpgrades = 0,
    totalAwakens = 0,
    totalGearActions = 0,
}

-- ======================================================
--  THEME & UI BASE
-- ======================================================
local FONT = {
    DISPLAY = Enum.Font.GothamBlack,
    BOLD = Enum.Font.GothamBold,
    SEMI = Enum.Font.GothamMedium,
    REGULAR = Enum.Font.Gotham,
}

local C = {
    BG_DARK = Color3.fromRGB(7, 10, 20),
    BG_SIDEBAR = Color3.fromRGB(11, 16, 31),
    BG_TOPBAR = Color3.fromRGB(10, 15, 29),
    BG_CARD = Color3.fromRGB(18, 25, 45),
    BG_INPUT = Color3.fromRGB(14, 20, 36),
    ACCENT_CYAN = Color3.fromRGB(56, 189, 248),
    TEXT = Color3.fromRGB(255, 255, 255),
    MUTED = Color3.fromRGB(203, 213, 225),
    BORDER = Color3.fromRGB(30, 41, 68),
    ACTIVE_GREEN = Color3.fromRGB(22, 163, 74),
    SUCCESS = Color3.fromRGB(74, 222, 128),
    TRACK_OFF = Color3.fromRGB(255, 255, 255),
    TRACK_ON = Color3.fromRGB(22, 163, 74),
    KNOB_OFF = Color3.fromRGB(15, 23, 42),
    KNOB_ON = Color3.fromRGB(255, 255, 255),
}

local ICON_W, ICON_H = 48, 48
local WIN_W, WIN_H = 556, 304

local gui = Instance.new("ScreenGui")
gui.Name = GUI_NAME
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999999
gui.Enabled = true
if not putGui(gui) then
    warn("[RAMHub Pixel] gagal memasang GUI")
end

local toastHost = Instance.new("Frame")
toastHost.Name = "ToastHost"
toastHost.Size = UDim2.fromOffset(224, 150)
toastHost.Position = UDim2.new(1, -236, 0, 56)
toastHost.BackgroundTransparency = 1
toastHost.ZIndex = 9500
toastHost.Parent = gui

local toastLayout = Instance.new("UIListLayout")
toastLayout.Padding = UDim.new(0, 6)
toastLayout.SortOrder = Enum.SortOrder.LayoutOrder
toastLayout.Parent = toastHost

local toastSeq = 0
local function pushToast(titleText, subText, accentColor)
    if not state.notifyEnabled or not toastHost or not toastHost.Parent then return end
    toastSeq += 1

    local existing = {}
    for _, ch in ipairs(toastHost:GetChildren()) do
        if ch:IsA("Frame") then table.insert(existing, ch) end
    end
    while #existing >= 2 do
        local oldest = table.remove(existing, 1)
        pcall(function() oldest:Destroy() end)
    end

    local col = accentColor or C.SUCCESS
    local card = Instance.new("Frame")
    card.Name = "Toast_" .. tostring(toastSeq)
    card.LayoutOrder = toastSeq
    card.Size = UDim2.new(1, 0, 0, 40)
    card.BackgroundColor3 = Color3.fromRGB(24, 28, 38)
    card.BackgroundTransparency = 0.04
    card.BorderSizePixel = 0
    card.ZIndex = 9501
    card.Parent = toastHost
    addCorner(card, 8)
    addStroke(card, col, 1.2)

    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(0, 3, 1, -10)
    bar.Position = UDim2.fromOffset(5, 5)
    bar.BackgroundColor3 = col
    bar.BorderSizePixel = 0
    bar.ZIndex = 9502
    bar.Parent = card
    addCorner(bar, 0, 1)

    local t1 = Instance.new("TextLabel")
    t1.Size = UDim2.new(1, -16, 0, 14)
    t1.Position = UDim2.fromOffset(12, 5)
    t1.BackgroundTransparency = 1
    t1.Text = tostring(titleText or "Info")
    t1.TextColor3 = col
    t1.Font = FONT.BOLD
    t1.TextSize = 10
    t1.TextXAlignment = Enum.TextXAlignment.Left
    t1.TextTruncate = Enum.TextTruncate.AtEnd
    t1.ZIndex = 9502
    t1.Parent = card

    local t2 = Instance.new("TextLabel")
    t2.Size = UDim2.new(1, -16, 0, 13)
    t2.Position = UDim2.fromOffset(12, 20)
    t2.BackgroundTransparency = 1
    t2.Text = tostring(subText or "")
    t2.TextColor3 = C.TEXT
    t2.Font = FONT.SEMI
    t2.TextSize = 9
    t2.TextXAlignment = Enum.TextXAlignment.Left
    t2.TextTruncate = Enum.TextTruncate.AtEnd
    t2.ZIndex = 9502
    t2.Parent = card

    task.delay(2.4, function()
        pcall(function()
            if card then card:Destroy() end
        end)
    end)
end

local icon = Instance.new("ImageButton")
icon.Name = "RamHubCircleIcon"
icon.Size = UDim2.fromOffset(ICON_W, ICON_H)
icon.Position = UDim2.fromOffset(18, 155)
icon.BackgroundColor3 = C.BG_SIDEBAR
icon.BorderSizePixel = 0
icon.Image = (CONFIG.ICON_ASSET_ID > 0) and ("rbxassetid://" .. tostring(CONFIG.ICON_ASSET_ID)) or ""
icon.ScaleType = Enum.ScaleType.Crop
icon.Active = true
icon.Visible = false
icon.AutoButtonColor = false
icon.ZIndex = 9999
icon.Parent = gui
addCorner(icon, 0, 1)
addStroke(icon, C.ACTIVE_GREEN, 2)
clampToScreen(icon, ICON_W, ICON_H)

local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.fromOffset(WIN_W, WIN_H)
mainFrame.Position = UDim2.new(0.5, -math.floor(WIN_W / 2), 0.12, 0)
mainFrame.BackgroundColor3 = C.BG_DARK
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.ClipsDescendants = true
mainFrame.Visible = true
mainFrame.ZIndex = 100
mainFrame.Parent = gui
addCorner(mainFrame, 12)
addStroke(mainFrame, C.BORDER, 1.2)

local SIDE_W = 166
local sidebar = Instance.new("Frame")
sidebar.Name = "Sidebar"
sidebar.Size = UDim2.new(0, SIDE_W, 1, 0)
sidebar.BackgroundColor3 = C.BG_SIDEBAR
sidebar.BorderSizePixel = 0
sidebar.Active = true
sidebar.ZIndex = 102
sidebar.Parent = mainFrame
addCorner(sidebar, 12)

local sideRightCover = Instance.new("Frame")
sideRightCover.Size = UDim2.new(0, 12, 1, 0)
sideRightCover.Position = UDim2.new(1, -12, 0, 0)
sideRightCover.BackgroundColor3 = C.BG_SIDEBAR
sideRightCover.BorderSizePixel = 0
sideRightCover.ZIndex = 102
sideRightCover.Parent = sidebar

local sideDividerLine = Instance.new("Frame")
sideDividerLine.Size = UDim2.new(0, 1, 1, 0)
sideDividerLine.Position = UDim2.new(1, 0, 0, 0)
sideDividerLine.BackgroundColor3 = C.BORDER
sideDividerLine.BorderSizePixel = 0
sideDividerLine.ZIndex = 103
sideDividerLine.Parent = sidebar

local brandArea = Instance.new("Frame")
brandArea.Size = UDim2.new(1, 0, 0, 48)
brandArea.BackgroundTransparency = 1
brandArea.Active = true
brandArea.ZIndex = 103
brandArea.Parent = sidebar

local logoBox = Instance.new("Frame")
logoBox.Size = UDim2.fromOffset(28, 28)
logoBox.Position = UDim2.fromOffset(10, 10)
logoBox.BackgroundColor3 = C.ACTIVE_GREEN
logoBox.BorderSizePixel = 0
logoBox.ZIndex = 104
logoBox.Parent = brandArea
addCorner(logoBox, 8)
addStroke(logoBox, C.SUCCESS, 1.2)

local logoLetter = Instance.new("TextLabel")
logoLetter.Size = UDim2.fromScale(1, 1)
logoLetter.BackgroundTransparency = 1
logoLetter.Text = "R"
logoLetter.TextColor3 = C.TEXT
logoLetter.Font = FONT.DISPLAY
logoLetter.TextSize = 15
logoLetter.ZIndex = 105
logoLetter.Parent = logoBox

local brandTitle = Instance.new("TextLabel")
brandTitle.Size = UDim2.new(1, -50, 0, 15)
brandTitle.Position = UDim2.fromOffset(43, 9)
brandTitle.BackgroundTransparency = 1
brandTitle.Text = "RAMHUB"
brandTitle.TextColor3 = C.TEXT
brandTitle.Font = FONT.DISPLAY
brandTitle.TextSize = 12
brandTitle.TextXAlignment = Enum.TextXAlignment.Left
brandTitle.ZIndex = 104
brandTitle.Parent = brandArea

local brandSub = Instance.new("TextLabel")
brandSub.Size = UDim2.new(1, -50, 0, 12)
brandSub.Position = UDim2.fromOffset(43, 24)
brandSub.BackgroundTransparency = 1
brandSub.Text = "PIXEL ANIME LEGENDS"
brandSub.TextColor3 = C.ACCENT_CYAN
brandSub.Font = FONT.BOLD
brandSub.TextSize = 8
brandSub.TextXAlignment = Enum.TextXAlignment.Left
brandSub.ZIndex = 104
brandSub.Parent = brandArea

local tabHolder = Instance.new("Frame")
tabHolder.Size = UDim2.new(1, -16, 0, 136)
tabHolder.Position = UDim2.fromOffset(8, 52)
tabHolder.BackgroundTransparency = 1
tabHolder.ZIndex = 103
tabHolder.Parent = sidebar

local sideLayout = Instance.new("UIListLayout")
sideLayout.Padding = UDim.new(0, 5)
sideLayout.SortOrder = Enum.SortOrder.LayoutOrder
sideLayout.Parent = tabHolder

local sideSepLine = Instance.new("Frame")
sideSepLine.Size = UDim2.new(1, -20, 0, 1)
sideSepLine.Position = UDim2.fromOffset(10, 193)
sideSepLine.BackgroundColor3 = C.BORDER
sideSepLine.BorderSizePixel = 0
sideSepLine.ZIndex = 103
sideSepLine.Parent = sidebar

local PING_BARS, FPS_BARS = 14, 14
local pingBars, fpsBars = {}, {}
local pingValLbl, fpsValLbl

do
    local perfBox = Instance.new("Frame")
    perfBox.Name = "PerfTelemetryBox"
    perfBox.Size = UDim2.new(1, -16, 0, 86)
    perfBox.Position = UDim2.fromOffset(8, 205)
    perfBox.BackgroundTransparency = 1
    perfBox.ZIndex = 103
    perfBox.Parent = sidebar

    local function makeHeaderRow(y, titleText, defaultText, valueColor)
        local row = Instance.new("Frame")
        row.Size = UDim2.new(1, -8, 0, 14)
        row.Position = UDim2.fromOffset(8, y)
        row.BackgroundTransparency = 1
        row.ZIndex = 104
        row.Parent = perfBox

        local tl = Instance.new("TextLabel")
        tl.Size = UDim2.new(0.45, 0, 1, 0)
        tl.BackgroundTransparency = 1
        tl.Text = titleText
        tl.TextColor3 = C.MUTED
        tl.Font = FONT.BOLD
        tl.TextSize = 9
        tl.TextXAlignment = Enum.TextXAlignment.Left
        tl.ZIndex = 105
        tl.Parent = row

        local vl = Instance.new("TextLabel")
        vl.Size = UDim2.new(0.55, 0, 1, 0)
        vl.Position = UDim2.fromScale(0.45, 0)
        vl.BackgroundTransparency = 1
        vl.Text = defaultText
        vl.TextColor3 = valueColor
        vl.Font = FONT.BOLD
        vl.TextSize = 9
        vl.TextXAlignment = Enum.TextXAlignment.Right
        vl.ZIndex = 105
        vl.Parent = row
        return vl
    end

    local function makeWaveTrack(y, count, outBars, barColor, initH)
        local track = Instance.new("Frame")
        track.Size = UDim2.new(1, -8, 0, 20)
        track.Position = UDim2.fromOffset(8, y)
        track.BackgroundColor3 = C.BG_INPUT
        track.BorderSizePixel = 0
        track.ZIndex = 104
        track.Parent = perfBox
        addCorner(track, 4)
        addStroke(track, C.BORDER, 0.8)

        for idx = 1, count do
            local b = Instance.new("Frame")
            b.Size = UDim2.new(1 / count, -2, initH, 0)
            b.Position = UDim2.new((idx - 1) / count, 1, 1 - initH, 0)
            b.BackgroundColor3 = barColor
            b.BackgroundTransparency = 0.25
            b.BorderSizePixel = 0
            b.ZIndex = 105
            b.Parent = track
            addCorner(b, 2)
            outBars[idx] = b
        end
    end

    pingValLbl = makeHeaderRow(2, "PING :", "-- ms", C.ACCENT_CYAN)
    makeWaveTrack(17, PING_BARS, pingBars, C.ACCENT_CYAN, 0.3)
    fpsValLbl = makeHeaderRow(42, "FPS :", "--", C.SUCCESS)
    makeWaveTrack(57, FPS_BARS, fpsBars, C.SUCCESS, 0.5)
end

local rightArea = Instance.new("Frame")
rightArea.Name = "RightArea"
rightArea.Size = UDim2.new(1, -SIDE_W - 1, 1, 0)
rightArea.Position = UDim2.fromOffset(SIDE_W + 1, 0)
rightArea.BackgroundTransparency = 1
rightArea.ZIndex = 101
rightArea.Parent = mainFrame

local topBar = Instance.new("Frame")
topBar.Name = "TopBar"
topBar.Size = UDim2.new(1, 0, 0, 44)
topBar.BackgroundColor3 = C.BG_TOPBAR
topBar.BorderSizePixel = 0
topBar.Active = true
topBar.ZIndex = 102
topBar.Parent = rightArea

local topBottomLine = Instance.new("Frame")
topBottomLine.Size = UDim2.new(1, 0, 0, 1)
topBottomLine.Position = UDim2.new(0, 0, 1, -1)
topBottomLine.BackgroundColor3 = C.BORDER
topBottomLine.BorderSizePixel = 0
topBottomLine.ZIndex = 103
topBottomLine.Parent = topBar

local topSubLbl = Instance.new("TextLabel")
topSubLbl.Size = UDim2.new(1, -90, 1, 0)
topSubLbl.Position = UDim2.fromOffset(12, 0)
topSubLbl.BackgroundTransparency = 1
topSubLbl.Active = true
topSubLbl.Text = "Ready • Power: " .. tostring(lp:GetAttribute("Power") or "0")
topSubLbl.TextColor3 = C.TEXT
topSubLbl.Font = FONT.SEMI
topSubLbl.TextSize = 9
topSubLbl.TextXAlignment = Enum.TextXAlignment.Left
topSubLbl.TextTruncate = Enum.TextTruncate.AtEnd
topSubLbl.ZIndex = 103
topSubLbl.Parent = topBar

local minBtn = Instance.new("TextButton")
minBtn.Name = "MinimizeButton"
minBtn.Size = UDim2.fromOffset(24, 24)
minBtn.Position = UDim2.new(1, -34, 0.5, -12)
minBtn.BackgroundColor3 = C.BG_CARD
minBtn.Text = "-"
minBtn.TextColor3 = C.TEXT
minBtn.Font = FONT.DISPLAY
minBtn.TextSize = 14
minBtn.ZIndex = 105
minBtn.Parent = topBar
addCorner(minBtn, 6)
addStroke(minBtn, C.BORDER, 1)

local contentHost = Instance.new("Frame")
contentHost.Name = "ContentHost"
contentHost.Size = UDim2.new(1, -18, 1, -54)
contentHost.Position = UDim2.fromOffset(9, 49)
contentHost.BackgroundTransparency = 1
contentHost.ZIndex = 102
contentHost.Parent = rightArea

local tabButtons = {}
local tabPages = {}

local function createSidebarTab(key, labelText, iconGlyph, order)
    local btn = Instance.new("TextButton")
    btn.Name = "Tab_" .. key
    btn.LayoutOrder = order
    btn.Size = UDim2.new(1, 0, 0, 30)
    btn.BackgroundColor3 = C.BG_SIDEBAR
    btn.Text = ""
    btn.AutoButtonColor = false
    btn.ZIndex = 104
    btn.Parent = tabHolder
    addCorner(btn, 7)

    local glyphLbl = Instance.new("TextLabel")
    glyphLbl.Size = UDim2.new(0, 22, 1, 0)
    glyphLbl.Position = UDim2.fromOffset(7, 0)
    glyphLbl.BackgroundTransparency = 1
    glyphLbl.Text = iconGlyph
    glyphLbl.TextColor3 = C.TEXT
    glyphLbl.Font = FONT.BOLD
    glyphLbl.TextSize = 11
    glyphLbl.ZIndex = 105
    glyphLbl.Parent = btn

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -34, 1, 0)
    lbl.Position = UDim2.fromOffset(30, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = labelText
    lbl.TextColor3 = C.TEXT
    lbl.Font = FONT.SEMI
    lbl.TextSize = 10
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.ZIndex = 105
    lbl.Parent = btn

    local page = Instance.new("ScrollingFrame")
    page.Name = "Page_" .. key
    page.Size = UDim2.fromScale(1, 1)
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.ScrollBarThickness = 2
    page.ScrollBarImageColor3 = C.ACTIVE_GREEN
    page.CanvasSize = UDim2.new(0, 0, 0, 0)
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.Visible = false
    page.ZIndex = 103
    page.Parent = contentHost

    local pageLayout = Instance.new("UIListLayout")
    pageLayout.Padding = UDim.new(0, 6)
    pageLayout.SortOrder = Enum.SortOrder.LayoutOrder
    pageLayout.Parent = page

    local pagePad = Instance.new("UIPadding")
    pagePad.PaddingRight = UDim.new(0, 3)
    pagePad.PaddingBottom = UDim.new(0, 8)
    pagePad.Parent = page

    tabButtons[key] = { btn = btn, lbl = lbl, glyph = glyphLbl }
    tabPages[key] = page

    btn.MouseButton1Click:Connect(function()
        for k, info in pairs(tabButtons) do
            local isAct = (k == key)
            info.btn.BackgroundColor3 = isAct and C.ACTIVE_GREEN or C.BG_SIDEBAR
            info.lbl.TextColor3 = C.TEXT
            info.lbl.Font = isAct and FONT.BOLD or FONT.SEMI
            info.glyph.TextColor3 = C.TEXT
            tabPages[k].Visible = isAct
        end
    end)

    return page
end

local pageMain = createSidebarTab("main", "Main", "⌂", 1)
local pageAuto = createSidebarTab("automation", "Automation", "⚙", 2)
local pageLive = createSidebarTab("livestatus", "Live Status", "〰", 3)
local pageMisc = createSidebarTab("misc", "Misc", "❖", 4)

local function createPillToggleRow(parent, order, labelText)
    local row = Instance.new("TextButton")
    row.LayoutOrder = order
    row.Size = UDim2.new(1, 0, 0, 29)
    row.BackgroundColor3 = C.BG_CARD
    row.Text = ""
    row.AutoButtonColor = true
    row.ZIndex = 104
    row.Parent = parent
    addCorner(row, 7)
    local rowStroke = addStroke(row, C.BORDER, 1)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -48, 1, 0)
    lbl.Position = UDim2.fromOffset(10, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = labelText
    lbl.TextColor3 = C.TEXT
    lbl.Font = FONT.BOLD
    lbl.TextSize = 10
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.TextTruncate = Enum.TextTruncate.AtEnd
    lbl.ZIndex = 105
    lbl.Parent = row

    local track = Instance.new("Frame")
    track.Size = UDim2.fromOffset(30, 14)
    track.Position = UDim2.new(1, -38, 0.5, -7)
    track.BackgroundColor3 = C.TRACK_OFF
    track.BorderSizePixel = 0
    track.ZIndex = 105
    track.Parent = row
    addCorner(track, 0, 1)
    local trackStroke = addStroke(track, C.TEXT, 0.8)

    local knob = Instance.new("Frame")
    knob.Size = UDim2.fromOffset(10, 10)
    knob.Position = UDim2.fromOffset(2, 2)
    knob.BackgroundColor3 = C.KNOB_OFF
    knob.BorderSizePixel = 0
    knob.ZIndex = 106
    knob.Parent = track
    addCorner(knob, 0, 1)

    local function setState(isOn)
        TweenService:Create(track, TweenInfo.new(0.15), {
            BackgroundColor3 = isOn and C.TRACK_ON or C.TRACK_OFF,
        }):Play()
        TweenService:Create(knob, TweenInfo.new(0.15), {
            Position = isOn and UDim2.fromOffset(18, 2) or UDim2.fromOffset(2, 2),
            BackgroundColor3 = isOn and C.KNOB_ON or C.KNOB_OFF,
        }):Play()
        trackStroke.Color = isOn and C.SUCCESS or C.TEXT
        rowStroke.Color = isOn and C.SUCCESS or C.BORDER
        lbl.TextColor3 = isOn and C.SUCCESS or C.TEXT
    end

    setState(false)
    return { button = row, label = lbl, setState = setState }
end

local function createActionButton(parent, order, text, accentColor)
    local b = Instance.new("TextButton")
    b.LayoutOrder = order
    b.Size = UDim2.new(1, 0, 0, 28)
    b.BackgroundColor3 = C.BG_CARD
    b.Text = text
    b.TextColor3 = accentColor or C.TEXT
    b.Font = FONT.BOLD
    b.TextSize = 10
    b.AutoButtonColor = true
    b.ZIndex = 104
    b.Parent = parent
    addCorner(b, 7)
    addStroke(b, C.BORDER, 1)
    return b
end

local function getCurrentBanner()
    return BannerEntries[state.selectedBannerIdx] or BannerEntries[1]
end

local function formatBannerButtonText(entry)
    if not entry then return "  ⟳ Banner: -" end
    return "  ⟳ Banner: " .. tostring(entry.label) .. " [" .. tostring(entry.key) .. "]"
end

-- ======================================================
--  TAB 1: MAIN (AUTO ROLL & AUTO BATTLE)
-- ======================================================
local rollSwitch = createPillToggleRow(pageMain, 1, "Auto Summon / Roll")
local bannerBtn = createActionButton(pageMain, 2, formatBannerButtonText(getCurrentBanner()), C.ACCENT_CYAN)
bannerBtn.TextXAlignment = Enum.TextXAlignment.Left
local countBtn = createActionButton(pageMain, 3, "  ⟳ Roll Mode: 1x", C.TEXT)
countBtn.TextXAlignment = Enum.TextXAlignment.Left
local battleSwitch = createPillToggleRow(pageMain, 4, "Auto Battle & Target")
local specialSwitch = createPillToggleRow(pageMain, 5, "Auto Special Skill")
local speedSwitch = createPillToggleRow(pageMain, 6, "Auto Battle Speed")

-- ======================================================
--  TAB 2: AUTOMATION (UPGRADE, AWAKEN, GEAR, CLAIM & MODE)
-- ======================================================
local upgradeSwitch = createPillToggleRow(pageAuto, 1, "Auto Upgrade (Level)")
local upgradeTargetInput = Instance.new("TextBox")
upgradeTargetInput.LayoutOrder = 2
upgradeTargetInput.Size = UDim2.new(1, 0, 0, 26)
upgradeTargetInput.BackgroundColor3 = C.BG_INPUT
upgradeTargetInput.Text = table.concat(state.upgradeArgs, ",")
upgradeTargetInput.PlaceholderText = "Format: scroll,avenger,s,1"
upgradeTargetInput.TextColor3 = C.TEXT
upgradeTargetInput.PlaceholderColor3 = C.MUTED
upgradeTargetInput.Font = FONT.SEMI
upgradeTargetInput.TextSize = 9
upgradeTargetInput.ClearTextOnFocus = false
upgradeTargetInput.ZIndex = 104
upgradeTargetInput.Parent = pageAuto
addCorner(upgradeTargetInput, 6)
addStroke(upgradeTargetInput, C.BORDER, 1)

local awakenSwitch = createPillToggleRow(pageAuto, 3, "Auto Awaken (Stage 1)")
local awakenStageBtn = createActionButton(pageAuto, 4, "  ⟳ Awaken Stage: 1 (Lv60 • 3K Gems)", C.ACCENT_CYAN)
awakenStageBtn.TextXAlignment = Enum.TextXAlignment.Left
local equipGearSwitch = createPillToggleRow(pageAuto, 5, "Auto Equipment Gear")
local claimSwitch = createPillToggleRow(pageAuto, 6, "Auto Claim Rewards")
local modeSwitch = createPillToggleRow(pageAuto, 7, "Auto Mode Loop")
local modeSelectBtn = createActionButton(pageAuto, 8, "  ⟳ Mode: Story", C.ACCENT_CYAN)
modeSelectBtn.TextXAlignment = Enum.TextXAlignment.Left

-- ======================================================
--  TAB 3: LIVE STATUS
-- ======================================================
local statusCard = Instance.new("Frame")
statusCard.LayoutOrder = 1
statusCard.Size = UDim2.new(1, 0, 0, 112)
statusCard.BackgroundColor3 = C.BG_CARD
statusCard.BorderSizePixel = 0
statusCard.ZIndex = 104
statusCard.Parent = pageLive
addCorner(statusCard, 8)
addStroke(statusCard, C.BORDER, 1)

local statusLines = {}
for i = 1, 5 do
    local l = Instance.new("TextLabel")
    l.Size = UDim2.new(1, -16, 0, 18)
    l.Position = UDim2.fromOffset(10, 8 + ((i - 1) * 19))
    l.BackgroundTransparency = 1
    l.Text = "-"
    l.TextColor3 = C.TEXT
    l.Font = FONT.SEMI
    l.TextSize = 10
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.TextTruncate = Enum.TextTruncate.AtEnd
    l.ZIndex = 105
    l.Parent = statusCard
    statusLines[i] = l
end

-- ======================================================
--  TAB 4: MISC
-- ======================================================
local toastSwitch = createPillToggleRow(pageMisc, 1, "Toast Notifikasi")
toastSwitch.setState(true)
local codeBtn = createActionButton(pageMisc, 2, "Redeem Common Codes", C.SUCCESS)

do
    local t = tabButtons["main"]
    t.btn.BackgroundColor3 = C.ACTIVE_GREEN
    t.lbl.Font = FONT.BOLD
    tabPages["main"].Visible = true
end

-- ======================================================
--  DRAG & MINIMIZE
-- ======================================================
do
    local isOpen = true
    local iconDragging, iconMoved, iconStart, iconPos = false, false, nil, nil
    local winDrag, winMoved, winStart, winPos = false, false, nil, nil

    local function setWindowOpen(open)
        isOpen = (open == true)
        mainFrame.Visible = isOpen
        icon.Visible = not isOpen
        if isOpen then
            clampToScreen(mainFrame, WIN_W, WIN_H)
        else
            clampToScreen(icon, ICON_W, ICON_H)
        end
    end

    minBtn.MouseButton1Click:Connect(function() setWindowOpen(false) end)
    icon.MouseButton1Click:Connect(function() if not iconMoved then setWindowOpen(true) end end)

    local function isPointer(i)
        return i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1
    end
    local function isMove(i)
        return i.UserInputType == Enum.UserInputType.Touch or i.UserInputType.MouseMovement
    end

    icon.InputBegan:Connect(function(i)
        if isPointer(i) then
            iconDragging = true
            iconMoved = false
            iconStart = i.Position
            iconPos = icon.Position
        end
    end)

    local function beginWinDrag(i)
        if isPointer(i) then
            winDrag = true
            winMoved = false
            winStart = i.Position
            winPos = mainFrame.Position
        end
    end

    topBar.InputBegan:Connect(beginWinDrag)
    topSubLbl.InputBegan:Connect(beginWinDrag)
    brandArea.InputBegan:Connect(beginWinDrag)

    UserInputService.InputChanged:Connect(function(i)
        if not isMove(i) then return end
        if iconDragging and iconStart and iconPos then
            local d = i.Position - iconStart
            if d.Magnitude >= 6 then iconMoved = true end
            if iconMoved then
                icon.Position = UDim2.fromOffset(iconPos.X.Offset + d.X, iconPos.Y.Offset + d.Y)
            end
        elseif winDrag and winStart and winPos then
            local d = i.Position - winStart
            if d.Magnitude >= 4 then winMoved = true end
            if winMoved then
                mainFrame.Position = UDim2.new(winPos.X.Scale, winPos.X.Offset + d.X, winPos.Y.Scale, winPos.Y.Offset + d.Y)
            end
        end
    end)

    UserInputService.InputEnded:Connect(function(i)
        if not isPointer(i) then return end
        if iconDragging then
            iconDragging = false
            if iconMoved then clampToScreen(icon, ICON_W, ICON_H) else setWindowOpen(true) end
        end
        if winDrag then
            winDrag = false
            if winMoved then clampToScreen(mainFrame, WIN_W, WIN_H) end
        end
    end)
end

-- ======================================================
--  PING & FPS TELEMETRY
-- ======================================================
local telemetryConn
do
    local pingHistory, fpsHistory = {}, {}
    for i = 1, PING_BARS do pingHistory[i] = 0.25 end
    for i = 1, FPS_BARS do fpsHistory[i] = 0.65 end
    local acc, cnt, lastTick = 0, 0, os.clock()

    telemetryConn = RunService.RenderStepped:Connect(function(dt)
        if not gui or not gui.Parent then return end
        acc += dt
        cnt += 1
        local now = os.clock()
        if (now - lastTick) < 0.3 then return end
        local fps = math.clamp(math.floor((cnt / math.max(0.05, acc)) + 0.5), 1, 240)
        acc, cnt, lastTick = 0, 0, now

        local ping = 40
        if StatsService then
            pcall(function()
                local net = StatsService:FindFirstChild("Network")
                local sp = net and net:FindFirstChild("ServerPing")
                if sp and type(sp.GetValue) == "function" then
                    ping = math.clamp(math.floor(tonumber(sp:GetValue()) + 0.5), 1, 999)
                end
            end)
        end

        table.remove(pingHistory, 1)
        table.insert(pingHistory, math.clamp(ping / 220, 0.12, 1))
        table.remove(fpsHistory, 1)
        table.insert(fpsHistory, math.clamp(fps / 120, 0.12, 1))

        pingValLbl.Text = tostring(ping) .. " ms"
        fpsValLbl.Text = tostring(fps)

        for i = 1, PING_BARS do
            local h = pingHistory[i]
            pingBars[i].Size = UDim2.new(1 / PING_BARS, -2, h, 0)
            pingBars[i].Position = UDim2.new((i - 1) / PING_BARS, 1, 1 - h, 0)
        end
        for i = 1, FPS_BARS do
            local h = fpsHistory[i]
            fpsBars[i].Size = UDim2.new(1 / FPS_BARS, -2, h, 0)
            fpsBars[i].Position = UDim2.new((i - 1) / FPS_BARS, 1, 1 - h, 0)
        end
    end)
end

-- ======================================================
--  UPGRADE, AWAKEN & GEAR HELPERS
-- ======================================================
local AWAKEN_STAGE_INFO = {
    [1] = "1 (Lv60 • 3K Gems)",
    [2] = "2 (Lv60 • 5K Gems)",
    [3] = "3 (Lv60 • 10K Gems)",
    [4] = "4 (Lv60 • 1 Medal)",
}

local function parseUpgradeArgsFromInput()
    local raw = tostring(upgradeTargetInput.Text or "")
    local parts = {}
    for token in raw:gmatch("[^,;|]+") do
        local cleaned = token:match("^%s*(.-)%s*$")
        if cleaned and cleaned ~= "" then
            table.insert(parts, cleaned)
        end
    end
    if #parts > 0 then
        state.upgradeArgs = parts
    else
        state.upgradeArgs = { "scroll", "avenger", "s", "1" }
    end
end

local function canAttemptAwakenStage(stageNum)
    local lvl = tonumber(lp:GetAttribute("Level")) or 0
    if type(DefsMod) == "table" and type(DefsMod.Awaken) == "table" then
        local req = DefsMod.Awaken[stageNum] or DefsMod.Awaken[tostring(stageNum)]
        if type(req) == "table" and tonumber(req.level) then
            if lvl < tonumber(req.level) then
                return false, "Butuh Lv." .. tostring(req.level) .. " (sekarang Lv." .. tostring(lvl) .. ")"
            end
        end
    end
    return true, "Syarat level terpenuhi"
end

-- Memicu UI Gear secara aman tanpa menembak RF.Gear dengan argumen tebakan
local function runAutoGearStep()
    local acted = false
    if type(MenusMod) == "table" and type(MenusMod.RefreshGear) == "function" then
        pcall(function() MenusMod.RefreshGear() end)
        acted = true
    end
    if type(firesignal) == "function" and pgui then
        local hud = pgui:FindFirstChild("RollBrawl") and pgui.RollBrawl:FindFirstChild("HUD")
        local shortGear = hud
            and hud:FindFirstChild("Team")
            and hud.Team:FindFirstChild("panel")
            and hud.Team.panel:FindFirstChild("Shortcuts")
            and hud.Team.panel.Shortcuts:FindFirstChild("Short_gear")
        if shortGear and shortGear:IsA("GuiButton") and shortGear.Visible then
            pcall(function() firesignal(shortGear.MouseButton1Click) end)
            acted = true
        end
    end
    state.totalGearActions += 1
    return acted
end

-- ======================================================
--  GAMEPLAY LOOPS
-- ======================================================
local function refreshLiveStatus()
    local pwr = tostring(lp:GetAttribute("Power") or "0")
    local lvl = tostring(lp:GetAttribute("Level") or "0")
    local b = getCurrentBanner()
    statusLines[1].Text = "Power : " .. pwr .. "  |  Level : " .. lvl
    statusLines[2].Text = "Banner : " .. tostring(b and b.label or "-")
    statusLines[3].Text = "Roll : " .. (state.autoRoll and ("ON (" .. state.rollCount .. "x)") or "OFF")
        .. "  |  Battle : " .. (state.autoBattle and "ON" or "OFF")
    statusLines[4].Text = "Upgrade : " .. (state.autoUpgrade and "ON" or "OFF")
        .. "  |  Gear : " .. (state.autoEquipGear and "ON" or "OFF")
    statusLines[5].Text = "Upgrades : " .. tostring(state.totalUpgrades) .. "  |  GearSteps : " .. tostring(state.totalGearActions)
    topSubLbl.Text = string.format("Pwr:%s | Lv:%s | %s", pwr, lvl, tostring(b and b.label or "Banner"))
end

-- Loop Auto Roll
task.spawn(function()
    while gui and gui.Parent do
        if state.autoRoll and RF.Roll then
            local b = getCurrentBanner()
            local numKey = b and tonumber(b.key)
            local targetId = (numKey ~= nil) and numKey or (b and b.id) or 1
            local ok = invokeSafe(RF.Roll, targetId, state.rollCount)
            if not ok and b and b.id then
                invokeSafe(RF.Roll, b.id, state.rollCount)
            end
            state.totalRolls += state.rollCount
            refreshLiveStatus()
            task.wait(CONFIG.ROLL_DELAY)
        else
            task.wait(0.25)
        end
    end
end)

-- Loop Auto Battle / Target / Special / Speed
task.spawn(function()
    while gui and gui.Parent do
        if state.autoBattle then
            if RE.Target then
                local foeView = FieldMod and type(FieldMod.views) == "table" and FieldMod.views
                if foeView then
                    for foeId, v in pairs(foeView) do
                        if type(v) == "table" and v.alive ~= false then
                            fireSafe(RE.Target, foeId)
                            break
                        end
                    end
                else
                    fireSafe(RE.Target)
                end
            end
            if RE.Battle then
                fireSafe(RE.Battle)
            end
            if state.autoSpecial and RE.Special then
                fireSafe(RE.Special)
            end
            if state.autoSpeed and RF.Speed then
                invokeSafe(RF.Speed)
            end
            state.totalBattles += 1
            refreshLiveStatus()
            task.wait(CONFIG.BATTLE_DELAY)
        else
            task.wait(0.25)
        end
    end
end)

-- Loop Auto Upgrade
task.spawn(function()
    while gui and gui.Parent do
        if state.autoUpgrade and RF.Level then
            parseUpgradeArgsFromInput()
            local ok = invokeSafe(RF.Level, table.unpack(state.upgradeArgs))
            if ok then
                state.totalUpgrades += 1
                refreshLiveStatus()
            end
            task.wait(CONFIG.UPGRADE_INTERVAL)
        else
            task.wait(0.25)
        end
    end
end)

-- Loop Auto Awaken
task.spawn(function()
    while gui and gui.Parent do
        if state.autoAwaken and RF.Evolve then
            local okReq, reason = canAttemptAwakenStage(state.awakenStage)
            if okReq then
                local okInv = invokeSafe(RF.Evolve, state.awakenStage)
                if okInv then
                    state.totalAwakens += 1
                    refreshLiveStatus()
                end
            else
                pushToast("Auto Awaken Tunggu", reason, C.ACCENT_CYAN)
            end
            task.wait(CONFIG.AWAKEN_INTERVAL)
        else
            task.wait(0.3)
        end
    end
end)

-- Loop Auto Equipment Gear
task.spawn(function()
    while gui and gui.Parent do
        if state.autoEquipGear then
            runAutoGearStep()
            refreshLiveStatus()
            task.wait(CONFIG.GEAR_INTERVAL)
        else
            task.wait(0.3)
        end
    end
end)

-- Loop Auto Claim
task.spawn(function()
    while gui and gui.Parent do
        if state.autoClaim then
            if RF.Claim then
                invokeSafe(RF.Claim)
            end
            if RE.Afk then
                fireSafe(RE.Afk, "Claim")
            end
            state.totalClaims += 1
            refreshLiveStatus()
        end
        task.wait(CONFIG.CLAIM_INTERVAL)
    end
end)

-- Loop Auto Mode
local ModesCycle = { "Story", "Dungeon", "Raid", "WorldBoss" }
task.spawn(function()
    while gui and gui.Parent do
        if state.autoMode then
            local targetRf = RF[state.selectedMode]
            if targetRf then
                invokeSafe(targetRf)
            end
        end
        task.wait(CONFIG.MODE_INTERVAL)
    end
end)

-- ======================================================
--  BUTTON CONNECTIONS
-- ======================================================
rollSwitch.button.MouseButton1Click:Connect(function()
    state.autoRoll = not state.autoRoll
    rollSwitch.setState(state.autoRoll)
    if type(UIMod) == "table" and type(UIMod.ToggleAutoSummon) == "function" then
        pcall(function() UIMod.ToggleAutoSummon(state.autoRoll) end)
    end
    local b = getCurrentBanner()
    pushToast(
        "Auto Summon",
        state.autoRoll and ("Aktif • " .. tostring(b and b.label or "")) or "Nonaktif",
        state.autoRoll and C.SUCCESS or C.MUTED
    )
    refreshLiveStatus()
end)

bannerBtn.MouseButton1Click:Connect(function()
    state.selectedBannerIdx = (state.selectedBannerIdx % #BannerEntries) + 1
    local b = getCurrentBanner()
    bannerBtn.Text = formatBannerButtonText(b)
    if b and b.tag and b.tag ~= "" then
        pushToast("Banner: " .. tostring(b.label), tostring(b.tag), C.ACCENT_CYAN)
    end
    refreshLiveStatus()
end)

countBtn.MouseButton1Click:Connect(function()
    state.rollCount = (state.rollCount == 1) and 10 or 1
    countBtn.Text = "  ⟳ Roll Mode: " .. tostring(state.rollCount) .. "x"
    refreshLiveStatus()
end)

battleSwitch.button.MouseButton1Click:Connect(function()
    state.autoBattle = not state.autoBattle
    battleSwitch.setState(state.autoBattle)
    pushToast("Auto Battle", state.autoBattle and "Aktif" or "Nonaktif", state.autoBattle and C.SUCCESS or C.MUTED)
    refreshLiveStatus()
end)

specialSwitch.button.MouseButton1Click:Connect(function()
    state.autoSpecial = not state.autoSpecial
    specialSwitch.setState(state.autoSpecial)
end)

speedSwitch.button.MouseButton1Click:Connect(function()
    state.autoSpeed = not state.autoSpeed
    speedSwitch.setState(state.autoSpeed)
    if state.autoSpeed and RF.Speed then
        invokeSafe(RF.Speed)
    end
end)

upgradeSwitch.button.MouseButton1Click:Connect(function()
    parseUpgradeArgsFromInput()
    state.autoUpgrade = not state.autoUpgrade
    upgradeSwitch.setState(state.autoUpgrade)
    pushToast(
        "Auto Upgrade",
        state.autoUpgrade and ("Aktif (" .. table.concat(state.upgradeArgs, ",") .. ")") or "Nonaktif",
        state.autoUpgrade and C.SUCCESS or C.MUTED
    )
    refreshLiveStatus()
end)

upgradeTargetInput.FocusLost:Connect(function()
    parseUpgradeArgsFromInput()
    upgradeTargetInput.Text = table.concat(state.upgradeArgs, ",")
end)

awakenSwitch.button.MouseButton1Click:Connect(function()
    state.autoAwaken = not state.autoAwaken
    awakenSwitch.setState(state.autoAwaken)
    pushToast("Auto Awaken", state.autoAwaken and ("Aktif • Stage " .. tostring(state.awakenStage)) or "Nonaktif", state.autoAwaken and C.SUCCESS or C.MUTED)
    refreshLiveStatus()
end)

awakenStageBtn.MouseButton1Click:Connect(function()
    state.awakenStage = (state.awakenStage % 4) + 1
    awakenStageBtn.Text = "  ⟳ Awaken Stage: " .. tostring(AWAKEN_STAGE_INFO[state.awakenStage] or state.awakenStage)
    refreshLiveStatus()
end)

equipGearSwitch.button.MouseButton1Click:Connect(function()
    state.autoEquipGear = not state.autoEquipGear
    equipGearSwitch.setState(state.autoEquipGear)
    if state.autoEquipGear then
        runAutoGearStep()
        pushToast("Auto Equipment Gear", "Aktif (mode aman UI Gear)", C.ACCENT_CYAN)
    else
        pushToast("Auto Equipment Gear", "Nonaktif", C.MUTED)
    end
    refreshLiveStatus()
end)

claimSwitch.button.MouseButton1Click:Connect(function()
    state.autoClaim = not state.autoClaim
    claimSwitch.setState(state.autoClaim)
end)

modeSwitch.button.MouseButton1Click:Connect(function()
    state.autoMode = not state.autoMode
    modeSwitch.setState(state.autoMode)
end)

modeSelectBtn.MouseButton1Click:Connect(function()
    local curIdx = 1
    for i, m in ipairs(ModesCycle) do
        if m == state.selectedMode then curIdx = i break end
    end
    state.selectedMode = ModesCycle[(curIdx % #ModesCycle) + 1]
    modeSelectBtn.Text = "  ⟳ Mode: " .. state.selectedMode
    refreshLiveStatus()
end)

toastSwitch.button.MouseButton1Click:Connect(function()
    state.notifyEnabled = not state.notifyEnabled
    toastSwitch.setState(state.notifyEnabled)
end)

codeBtn.MouseButton1Click:Connect(function()
    if not RF.Code then
        pushToast("Codes", "Remote Code tidak ditemukan", C.MUTED)
        return
    end
    local sampleCodes = { "RELEASE", "UPDATE3", "PIXEL", "WELCOME", "FREEGEMS" }
    for _, cName in ipairs(sampleCodes) do
        invokeSafe(RF.Code, cName)
    end
    pushToast("Codes", "Mencoba redeem kode umum", C.SUCCESS)
end)

refreshLiveStatus()
local attrConn = lp.AttributeChanged:Connect(refreshLiveStatus)

for _, tbl in ipairs({ gEnv, _G }) do
    if type(tbl) == "table" then
        tbl.RamHubPixelShutdown = function()
            state.autoRoll = false
            state.autoBattle = false
            state.autoClaim = false
            state.autoMode = false
            state.autoUpgrade = false
            state.autoAwaken = false
            state.autoEquipGear = false
            if telemetryConn then pcall(function() telemetryConn:Disconnect() end) end
            if attrConn then pcall(function() attrConn:Disconnect() end) end
            pcall(function() if gui then gui:Destroy() end end)
        end
    end
end
