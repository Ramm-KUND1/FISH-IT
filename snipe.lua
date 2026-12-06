local CONFIG = {
    SHOT_DELAY = 0.3,
    AIM_TIME = 0.16,
    BOOST_CLICK_DELAY = 0.1,
    GUN_CHECK_INTERVAL = 2.0,
    TIKI_CHECK_INTERVAL = 2.5,
    SELL_CHECK_INTERVAL = 1.8,
    SEND_SHOT_FX = true,
    ICON_ASSET_ID = 82229065321568,
}

local Services = {
    Players = game:GetService("Players"),
    ReplicatedStorage = game:GetService("ReplicatedStorage"),
    Workspace = game:GetService("Workspace"),
    UserInputService = game:GetService("UserInputService"),
    RunService = game:GetService("RunService"),
    TweenService = game:GetService("TweenService"),
    CoreGui = nil,
    Stats = nil,
}
pcall(function() Services.CoreGui = game:GetService("CoreGui") end)
pcall(function() Services.Stats = game:GetService("Stats") end)

local lp = Services.Players and Services.Players.LocalPlayer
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

local GUI_NAME = "ShootForPetsSidebarHubUI"

for _, tbl in ipairs({ gEnv, _G }) do
    if type(tbl) == "table" and type(tbl.ShootForPetsShutdown) == "function" then
        pcall(tbl.ShootForPetsShutdown)
        tbl.ShootForPetsShutdown = nil
    end
end

for _, name in ipairs({ GUI_NAME, "ShootForPetsHubUI", "UniversalMapProbeUI" }) do
    if Services.CoreGui then
        pcall(function()
            local old = Services.CoreGui:FindFirstChild(name)
            if old then old:Destroy() end
        end)
    end
    pcall(function()
        local old = pgui:FindFirstChild(name)
        if old then old:Destroy() end
    end)
end

local function putGui(screenGui)
    if Services.CoreGui then
        local ok1 = pcall(function() screenGui.Parent = Services.CoreGui end)
        if ok1 and screenGui.Parent == Services.CoreGui then return true end
    end
    local ok2 = pcall(function() screenGui.Parent = pgui end)
    return ok2 and screenGui.Parent == pgui
end

local function clampToScreen(obj, w, h)
    if not obj then return end
    pcall(function()
        local cam = Services.Workspace.CurrentCamera
        local vp = (cam and cam.ViewportSize) or Vector2.new(800, 600)
        local p = obj.Position
        obj.Position = UDim2.fromOffset(
            math.clamp(p.X.Offset, 0, math.max(0, vp.X - w)),
            math.clamp(p.Y.Offset, 0, math.max(0, vp.Y - h))
        )
    end)
end

local function fireGuiButton(btn)
    if not btn or not btn:IsA("GuiButton") then return false end
    local fs = nil
    pcall(function()
        if type(firesignal) == "function" then fs = firesignal end
    end)
    if fs then
        pcall(fs, btn.Activated)
        pcall(fs, btn.MouseButton1Click)
        return true
    end
    return false
end

local function formatShortNumber(n)
    n = tonumber(n) or 0
    if n >= 1e12 then return string.format("%.2fT", n / 1e12) end
    if n >= 1e9 then return string.format("%.2fB", n / 1e9) end
    if n >= 1e6 then return string.format("%.2fM", n / 1e6) end
    if n >= 1e3 then return string.format("%.1fK", n / 1e3) end
    if n > 0 then return tostring(math.floor(n)) end
    return ""
end

local function safeRequire(mod)
    if not mod or not mod:IsA("ModuleScript") then return nil end
    local ok, res = pcall(require, mod)
    return (ok and type(res) == "table") and res or nil
end

local TIER_RANK = {
    ["common"] = 1, ["uncommon"] = 2, ["rare"] = 3, ["epic"] = 4,
    ["legendary"] = 5, ["mythic"] = 6, ["mythical"] = 6, ["godly"] = 7,
    ["secret"] = 8, ["mystery"] = 9, ["event"] = 10,
}

local DB = {
    CreatureDB = {},
    CreatureEntries = {},
    AvailableTiers = {},
    ScopeReachMod = nil,
    GunShopMod = nil,
    PetsMod = nil,
    GunCatalog = {},
}

local sharedFolder = Services.ReplicatedStorage and Services.ReplicatedStorage:FindFirstChild("Shared")
if sharedFolder then
    DB.ScopeReachMod = safeRequire(sharedFolder:FindFirstChild("ScopeReach"))
    DB.GunShopMod = safeRequire(sharedFolder:FindFirstChild("GunShop"))
    DB.PetsMod = safeRequire(sharedFolder:FindFirstChild("Pets"))
end

local function buildGunCatalog()
    DB.GunCatalog = {}
    if DB.GunShopMod and type(DB.GunShopMod.ById) == "table" then
        for id, item in pairs(DB.GunShopMod.ById) do
            if type(item) == "table" then
                local numId = tonumber(item.Id or id)
                if numId then
                    table.insert(DB.GunCatalog, {
                        id = numId,
                        name = tostring(item.Name or ("Gun_" .. numId)),
                        order = tonumber(item.Order or numId) or numId,
                        price = tonumber(item.Price or 0) or 0,
                    })
                end
            end
        end
    end
    if #DB.GunCatalog == 0 then
        local fallbackNames = {
            "Sidekick", "Bandit Six", "Thumper", "Prairie Lever",
            "Talon", "Bushwhacker", "Ridgeback", "Longhorn",
            "Riptide", "Glacier", "Stormcaller",
            "Venomfang", "Hexblade", "Overdrive",
            "Magma Core", "Sunspear", "Phoenix",
            "Dragonbone", "Void Reaper", "Celestial Eclipse",
            "Abductor"
        }
        for idx, gName in ipairs(fallbackNames) do
            table.insert(DB.GunCatalog, { id = idx, name = gName, order = idx, price = 0 })
        end
    else
        table.sort(DB.GunCatalog, function(a, b)
            if a.order ~= b.order then return a.order < b.order end
            return a.id < b.id
        end)
    end
end
buildGunCatalog()

local function extractCreatureIncome(entry, idxNum, rank)
    local keys = {
        "income", "rate", "cps", "cashPerSec", "coinsPerSec", "moneyPerSec",
        "earnings", "earn", "cash", "coins", "money", "reward", "value", "mult", "multiplier", "power"
    }
    for _, k in ipairs(keys) do
        local v = tonumber(entry[k])
        if v and v > 0 then return v, true end
    end
    for k, v in pairs(entry) do
        local lk = tostring(k):lower()
        if type(v) == "number" and v > 0 and not lk:find("hp") and not lk:find("health") and not lk:find("speed") and not lk:find("walk") and not lk:find("id") and not lk:find("index") then
            return v, true
        end
    end
    return (rank * 1000) + (idxNum or 0), false
end

local function buildCreatureDatabase()
    local seenTier = {}
    if sharedFolder then
        local creatures = sharedFolder:FindFirstChild("Creatures")
        local dataFolder = creatures and creatures:FindFirstChild("Data")
        local list = safeRequire(dataFolder and dataFolder:FindFirstChild("Index"))
        if type(list) == "table" then
            for idx, entry in pairs(list) do
                if type(entry) == "table" and entry.name then
                    local idxNum = tonumber(idx) or 0
                    local rawName = tostring(entry.name)
                    local shownName = tostring(entry.shown or rawName)
                    local tierName = tostring(entry.tier or "Common")
                    local rank = TIER_RANK[tierName:lower()] or (idxNum > 0 and math.floor(idxNum / 5) + 1 or 1)
                    local incomeVal, hasRealIncome = extractCreatureIncome(entry, idxNum, rank)
                    local info = {
                        name = rawName, shown = shownName, tier = tierName, rank = rank,
                        stage = tostring(entry.stage or ""), income = incomeVal,
                        hasRealIncome = hasRealIncome, indexOrder = idxNum,
                    }
                    DB.CreatureDB[rawName:lower()] = info
                    DB.CreatureDB[shownName:lower()] = info
                    table.insert(DB.CreatureEntries, info)
                    if not seenTier[tierName] then
                        seenTier[tierName] = true
                        table.insert(DB.AvailableTiers, tierName)
                    end
                end
            end
        end
    end
    if #DB.AvailableTiers == 0 then
        DB.AvailableTiers = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Secret" }
    else
        table.sort(DB.AvailableTiers, function(a, b)
            local ra = TIER_RANK[a:lower()] or 50
            local rb = TIER_RANK[b:lower()] or 50
            if ra ~= rb then return ra < rb end
            return a < b
        end)
    end
end
buildCreatureDatabase()

local function getCreatureMeta(modelName, modelInstance)
    local info = DB.CreatureDB[tostring(modelName or ""):lower()]
    local attrIncome = nil
    if modelInstance then
        for _, attrName in ipairs({ "Income", "Rate", "Cash", "Coins", "Value", "Earnings", "Multiplier" }) do
            local okA, av = pcall(function() return tonumber(modelInstance:GetAttribute(attrName)) end)
            if okA and av and av > 0 then attrIncome = av break end
        end
    end
    if info then
        return info.shown, info.tier, info.rank, info.stage, (attrIncome or info.income), ((attrIncome ~= nil) or info.hasRealIncome)
    end
    return tostring(modelName), "Unknown", 0, "", (attrIncome or 0), (attrIncome ~= nil)
end

local function isStageUnlocked(stageName, targetPos)
    if stageName and stageName ~= "" and DB.ScopeReachMod and type(DB.ScopeReachMod.isOpen) == "function" then
        local ok, opened = pcall(function() return DB.ScopeReachMod.isOpen(stageName) end)
        if ok and type(opened) == "boolean" then return opened end
    end
    local reachWall = Services.Workspace:FindFirstChild("ReachWall")
    if reachWall and reachWall:IsA("BasePart") and targetPos then
        if targetPos.Z > (reachWall.Position.Z + 2) then return false end
    end
    return true
end

local function getUnlockedTiersMap()
    local unlockedTiers = {}
    local hasDbStage = false
    for _, info in ipairs(DB.CreatureEntries) do
        if info.stage ~= "" then
            hasDbStage = true
            if isStageUnlocked(info.stage, nil) then unlockedTiers[info.tier:lower()] = true end
        end
    end
    local hv = Services.Workspace:FindFirstChild("HerdView")
    if hv then
        for _, model in ipairs(hv:GetChildren()) do
            local hasId = false
            pcall(function() hasId = (model:GetAttribute("HerdId") ~= nil) end)
            if hasId then
                local _, tierName, _, stageName = getCreatureMeta(model.Name, model)
                local pp = model:IsA("Model") and (model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")) or model
                local pos = (pp and pp:IsA("BasePart")) and pp.Position or nil
                if isStageUnlocked(stageName, pos) then unlockedTiers[tierName:lower()] = true end
            end
        end
    end
    if not hasDbStage and next(unlockedTiers) == nil then
        for _, t in ipairs(DB.AvailableTiers) do unlockedTiers[t:lower()] = true end
    end
    return unlockedTiers
end

local RemotesFolder = Services.ReplicatedStorage and Services.ReplicatedStorage:FindFirstChild("Remotes")
local Remotes = {
    HerdShoot = RemotesFolder and RemotesFolder:FindFirstChild("HerdShoot"),
    ShotFx = RemotesFolder and RemotesFolder:FindFirstChild("ShotFx"),
    ScopeUse = RemotesFolder and RemotesFolder:FindFirstChild("ScopeUse"),
    AfkBoost = RemotesFolder and RemotesFolder:FindFirstChild("AfkBoost"),
    AfkLeave = RemotesFolder and RemotesFolder:FindFirstChild("AfkLeave"),
    AfkUpgrade = RemotesFolder and RemotesFolder:FindFirstChild("AfkUpgrade"),
    FarmUpgrade = RemotesFolder and RemotesFolder:FindFirstChild("FarmUpgrade"),
    GunShopBuy = RemotesFolder and RemotesFolder:FindFirstChild("GunShopBuy"),
    GunShopEquip = RemotesFolder and RemotesFolder:FindFirstChild("GunShopEquip"),
    EggAction = RemotesFolder and RemotesFolder:FindFirstChild("EggAction"),
    FreeChestClaim = RemotesFolder and RemotesFolder:FindFirstChild("FreeChestClaim"),
    OfflineEarnings = RemotesFolder and RemotesFolder:FindFirstChild("OfflineEarnings"),
}

local State = {
    selectedTiers = {},
    selectedSpecies = {},
    sellRarities = {},
    autoSellRunning = false,
    shootRunning = false,
    autoShotBestEnabled = true,
    autoPowerRunning = false,
    autoPowerSessionId = 0,
    lastPowerToggleClock = 0,
    autoBuyGunEnabled = false,
    autoEquipGunEnabled = false,
    autoUpgradeTikiEnabled = false,
    smoothAimEnabled = true,
    notifyEnabled = true,
    currentLockedTarget = nil,
    totalShots = 0,
    totalKills = 0,
    trackedAliveMap = {},
    shotTargetIds = {},
    isOpen = true,
    toastSeq = 0,
}

local function getTargetAimPosition(model)
    if not model or not model.Parent then return nil end
    if model:IsA("Model") then
        local head = model:FindFirstChild("Head", true)
        if head and head:IsA("BasePart") then return head.Position end
        local pp = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
        if pp then return pp.Position + Vector3.new(0, 0.4, 0) end
        local ok, cf = pcall(function() return model:GetPivot() end)
        if ok and cf then return cf.Position end
    elseif model:IsA("BasePart") then
        return model.Position
    end
    return nil
end

local aimRenderConn = Services.RunService.RenderStepped:Connect(function(dt)
    if not State.shootRunning or not State.smoothAimEnabled or not State.currentLockedTarget then return end
    local model = State.currentLockedTarget.instance
    if not model or not model.Parent then return end
    local aimPos = getTargetAimPosition(model)
    if not aimPos then return end
    local char = lp.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    local alpha = math.clamp(dt * 14, 0.08, 0.45)
    if hrp then
        local lookFlat = Vector3.new(aimPos.X, hrp.Position.Y, aimPos.Z)
        if (lookFlat - hrp.Position).Magnitude > 0.5 then
            pcall(function() hrp.CFrame = hrp.CFrame:Lerp(CFrame.lookAt(hrp.Position, lookFlat), alpha) end)
        end
    end
    local cam = Services.Workspace.CurrentCamera
    if cam and (aimPos - cam.CFrame.Position).Magnitude > 1 then
        pcall(function() cam.CFrame = cam.CFrame:Lerp(CFrame.lookAt(cam.CFrame.Position, aimPos), alpha) end)
    end
end)

local function getMyAfkStation()
    local afkFolder = Services.Workspace:FindFirstChild("AfkStations")
    if not afkFolder then return nil end
    return afkFolder:FindFirstChild(tostring(lp.UserId)) or afkFolder:GetChildren()[1]
end

local function getStationZoneCenter(station)
    if not station then return nil end
    local zone = station:FindFirstChild("Zone")
    if zone then
        local sum, cnt = Vector3.zero, 0
        for _, p in ipairs(zone:GetChildren()) do
            if p:IsA("BasePart") then sum += p.Position cnt += 1 end
        end
        if cnt > 0 then return (sum / cnt) + Vector3.new(0, 2.5, 0) end
    end
    local tbl = station:FindFirstChild("Table")
    local anchor = tbl and tbl:FindFirstChild("Anchor")
    return (anchor and anchor:IsA("BasePart")) and (anchor.Position + Vector3.new(0, 3.5, 0)) or nil
end

local function teleportToPowerStation(forceTp, sessionId)
    if not State.autoPowerRunning or sessionId ~= State.autoPowerSessionId then return false end
    local hrp = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
    if not hrp then return false end
    local station = getMyAfkStation()
    local targetPos = getStationZoneCenter(station)
    if not targetPos then return false end
    if forceTp or (hrp.Position - targetPos).Magnitude > 6 then
        pcall(function() hrp.CFrame = CFrame.new(targetPos) end)
        task.wait(0.08)
        if not State.autoPowerRunning or sessionId ~= State.autoPowerSessionId then return false end
    end
    local afkGui = pgui:FindFirstChild("AfkStation")
    if not (afkGui and afkGui.Enabled) then
        local sign = station and station:FindFirstChild("Sign")
        local screen = sign and sign:FindFirstChild("Screen")
        local prompt = screen and screen:FindFirstChildOfClass("ProximityPrompt")
        if prompt then
            pcall(function()
                if type(fireproximityprompt) == "function" then fireproximityprompt(prompt) end
            end)
        end
    end
    return true
end

local function isX2Active()
    local active = false
    pcall(function()
        local afkGui = pgui:FindFirstChild("AfkStation")
        local top = afkGui and afkGui:FindFirstChild("Top")
        if top then
            for _, d in ipairs(top:GetDescendants()) do
                if d:IsA("TextLabel") and d.Text:lower():find("x2") and d.Visible then active = true break end
            end
        end
    end)
    return active
end

local function triggerPowerX2Click(sessionId)
    if not State.autoPowerRunning or sessionId ~= State.autoPowerSessionId then return end
    if Remotes.AfkBoost and Remotes.AfkBoost:IsA("RemoteEvent") then
        pcall(function() Remotes.AfkBoost:FireServer() end)
    end
    pcall(function()
        local afkGui = pgui:FindFirstChild("AfkStation")
        if afkGui and afkGui.Enabled then
            for _, d in ipairs(afkGui:GetDescendants()) do
                if d:IsA("GuiButton") and d.Name ~= "Leave" and d.Visible then fireGuiButton(d) end
            end
        end
    end)
end

local function leavePowerStation()
    if Remotes.AfkLeave and Remotes.AfkLeave:IsA("RemoteEvent") then
        pcall(function() Remotes.AfkLeave:FireServer() end)
    end
    pcall(function()
        local afkGui = pgui:FindFirstChild("AfkStation")
        local bottom = afkGui and afkGui:FindFirstChild("Bottom")
        local leaveBtn = bottom and bottom:FindFirstChild("Leave")
        if leaveBtn then fireGuiButton(leaveBtn) end
    end)
end

local function getGunCaptionState(gunName)
    local state = ""
    pcall(function()
        local gs = pgui:FindFirstChild("GunShop")
        local gunsFolder = gs and gs:FindFirstChild("Guns", true)
        local card = gunsFolder and gunsFolder:FindFirstChild(gunName)
        local caption = card and card:FindFirstChild("Caption", true)
        if caption and caption:IsA("TextLabel") then state = caption.Text:upper() end
    end)
    return state
end

local function runAutoBuyBestGun()
    pcall(function()
        if not Remotes.GunShopBuy then return end
        local bp = lp:FindFirstChild("Backpack")
        for i = #DB.GunCatalog, 1, -1 do
            local gun = DB.GunCatalog[i]
            local cap = getGunCaptionState(gun.name)
            local owned = (cap == "EQUIP" or cap == "EQUIPPED")
                or (bp and bp:FindFirstChild(gun.name) ~= nil)
                or (lp.Character and lp.Character:FindFirstChild(gun.name) ~= nil)
            if owned then return end
            pcall(function() Remotes.GunShopBuy:FireServer(gun.id) end)
        end
    end)
end

local function runAutoEquipBestGun()
    pcall(function()
        local bp = lp:FindFirstChild("Backpack")
        for i = #DB.GunCatalog, 1, -1 do
            local gun = DB.GunCatalog[i]
            local cap = getGunCaptionState(gun.name)
            if cap == "EQUIPPED" or (lp.Character and lp.Character:FindFirstChild(gun.name)) then return end
            local bpTool = bp and bp:FindFirstChild(gun.name)
            if bpTool and bpTool:IsA("Tool") and lp.Character then
                local hum = lp.Character:FindFirstChildOfClass("Humanoid")
                if hum then pcall(function() hum:EquipTool(bpTool) end) end
                if Remotes.GunShopEquip then pcall(function() Remotes.GunShopEquip:FireServer(gun.id) end) end
                return
            end
            if cap == "EQUIP" and Remotes.GunShopEquip then
                pcall(function() Remotes.GunShopEquip:FireServer(gun.id) end)
                return
            end
        end
    end)
end

local function runAutoUpgradeTiki()
    pcall(function()
        if Remotes.AfkUpgrade and Remotes.AfkUpgrade:IsA("RemoteEvent") then pcall(function() Remotes.AfkUpgrade:FireServer() end) end
        if Remotes.FarmUpgrade and Remotes.FarmUpgrade:IsA("RemoteEvent") then pcall(function() Remotes.FarmUpgrade:FireServer() end) end
        local upPopup = pgui:FindFirstChild("UpgradePopup")
        if upPopup and upPopup:IsA("ScreenGui") and upPopup.Enabled then
            local buyBtn = upPopup:FindFirstChild("Buy", true)
            if buyBtn and buyBtn:IsA("GuiButton") then fireGuiButton(buyBtn) end
        end
    end)
end

local function countMap(t)
    local c = 0
    for _ in pairs(t) do c += 1 end
    return c
end

local function resolveItemRarity(itemName, frameInstance)
    local dbInfo = DB.CreatureDB[tostring(itemName or ""):lower()]
    if dbInfo and dbInfo.tier and dbInfo.tier ~= "" then return dbInfo.tier:lower() end
    if DB.PetsMod and type(DB.PetsMod.kind) == "function" then
        local okK, kVal = pcall(function() return DB.PetsMod.kind(tostring(itemName or "")) end)
        if okK and type(kVal) == "string" and TIER_RANK[kVal:lower()] then return kVal:lower() end
    end
    if frameInstance then
        local attrTier = nil
        pcall(function() attrTier = frameInstance:GetAttribute("Rarity") or frameInstance:GetAttribute("Tier") end)
        if type(attrTier) == "string" and attrTier ~= "" then return attrTier:lower() end
        for _, lbl in ipairs(frameInstance:GetDescendants()) do
            if lbl:IsA("TextLabel") then
                local lt = lbl.Text:lower()
                for tKey in pairs(TIER_RANK) do
                    if lt == tKey or lt:find(tKey, 1, true) then return tKey end
                end
            end
        end
    end
    return nil
end

local function extractNumericIdFromFrame(frameInstance)
    if not frameInstance then return nil end
    for _, attrName in ipairs({ "Id", "PetId", "AnimalId", "Index", "Slot" }) do
        local v = nil
        pcall(function() v = tonumber(frameInstance:GetAttribute(attrName)) end)
        if v and v > 0 then return v end
    end
    local numMatch = tostring(frameInstance.Name):match("(%d+)")
    if numMatch then return tonumber(numMatch) end
    for _, valObj in ipairs(frameInstance:GetDescendants()) do
        if valObj:IsA("IntValue") or valObj:IsA("NumberValue") then
            local n = valObj.Name:lower()
            if (n:find("id") or n:find("index") or n:find("slot")) and tonumber(valObj.Value) and tonumber(valObj.Value) > 0 then
                return tonumber(valObj.Value)
            end
        end
    end
    return nil
end

local function getCurrentScopePowerText()
    local val = "?"
    pcall(function()
        local afkGui = pgui:FindFirstChild("AfkStation")
        local ptsLbl = afkGui and afkGui:FindFirstChild("Points", true)
        if afkGui and afkGui.Enabled and ptsLbl and ptsLbl:IsA("TextLabel") and ptsLbl.Text ~= "" then
            val = ptsLbl.Text
            return
        end
        local stats = pgui:FindFirstChild("Stats")
        local scope = stats and stats:FindFirstChild("Scope", true)
        local cnt = scope and scope:FindFirstChild("Count", true)
        if cnt and cnt:IsA("TextLabel") and cnt.Text ~= "" then val = cnt.Text end
    end)
    return val
end

local function isTargetMatched(speciesName, tierName)
    local tierOk = (countMap(State.selectedTiers) == 0) or (State.selectedTiers[tierName:lower()] == true)
    local speciesOk = (countMap(State.selectedSpecies) == 0) or (State.selectedSpecies[speciesName:lower()] ~= nil)
    return tierOk and speciesOk
end

local function getEquippedTool()
    local t = lp.Character and lp.Character:FindFirstChildOfClass("Tool")
    if t then return t end
    local bp = lp:FindFirstChild("Backpack")
    t = bp and bp:FindFirstChildOfClass("Tool")
    if t and lp.Character and lp.Character:FindFirstChildOfClass("Humanoid") then
        pcall(function() lp.Character.Humanoid:EquipTool(t) end)
        return t
    end
    return nil
end

local C = {
    BG_DARK = Color3.fromRGB(7, 10, 20),
    BG_SIDEBAR = Color3.fromRGB(11, 16, 31),
    BG_TOPBAR = Color3.fromRGB(10, 15, 29),
    BG_CARD = Color3.fromRGB(18, 25, 45),
    BG_LOCKED = Color3.fromRGB(14, 19, 34),
    BG_INPUT = Color3.fromRGB(14, 20, 36),
    ACCENT_PURPLE = Color3.fromRGB(139, 92, 246),
    ACCENT_CYAN = Color3.fromRGB(56, 189, 248),
    GREEN_ONLINE = Color3.fromRGB(16, 185, 129),
    RED_BTN = Color3.fromRGB(210, 58, 48),
    TEXT = Color3.fromRGB(238, 242, 248),
    MUTED = Color3.fromRGB(148, 163, 184),
    LOCKED_TXT = Color3.fromRGB(92, 104, 126),
    BORDER = Color3.fromRGB(30, 41, 68),
    GOLD = Color3.fromRGB(250, 204, 21),
    SUCCESS = Color3.fromRGB(74, 222, 128),
}

local TIER_COLORS = {
    ["common"] = Color3.fromRGB(185, 195, 210),
    ["uncommon"] = Color3.fromRGB(74, 222, 128),
    ["rare"] = Color3.fromRGB(56, 189, 248),
    ["epic"] = Color3.fromRGB(192, 132, 252),
    ["legendary"] = Color3.fromRGB(250, 204, 21),
    ["mythic"] = Color3.fromRGB(248, 113, 113),
    ["secret"] = Color3.fromRGB(244, 114, 182),
    ["mystery"] = Color3.fromRGB(251, 146, 60),
}

local ICON_W, ICON_H = 48, 48
local WIN_W, WIN_H = 548, 292

local gui = Instance.new("ScreenGui")
gui.Name = GUI_NAME
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999999
gui.Enabled = true
putGui(gui)

local toastHost = Instance.new("Frame")
toastHost.Name = "ToastHost"
toastHost.Size = UDim2.fromOffset(215, 160)
toastHost.Position = UDim2.new(1, -227, 0, 56)
toastHost.BackgroundTransparency = 1
toastHost.ZIndex = 9500
toastHost.Parent = gui
local toastLayout = Instance.new("UIListLayout")
toastLayout.Padding = UDim.new(0, 5)
toastLayout.SortOrder = Enum.SortOrder.LayoutOrder
toastLayout.VerticalAlignment = Enum.VerticalAlignment.Top
toastLayout.Parent = toastHost

local function pushShotToast(titleText, subText, accentColor)
    if not State.notifyEnabled or not toastHost or not toastHost.Parent then return end
    State.toastSeq += 1
    local existing = {}
    for _, ch in ipairs(toastHost:GetChildren()) do
        if ch:IsA("Frame") then table.insert(existing, ch) end
    end
    if #existing >= 3 then pcall(function() existing[1]:Destroy() end) end

    local card = Instance.new("Frame")
    card.LayoutOrder = State.toastSeq
    card.Size = UDim2.new(1, 0, 0, 36)
    card.BackgroundColor3 = C.BG_SIDEBAR
    card.BackgroundTransparency = 0.08
    card.BorderSizePixel = 0
    card.ZIndex = 9501
    card.Parent = toastHost
    Instance.new("UICorner", card).CornerRadius = UDim.new(0, 7)
    local st = Instance.new("UIStroke", card)
    st.Color = accentColor or C.GREEN_ONLINE
    st.Thickness = 1

    local bar = Instance.new("Frame")
    bar.Size = UDim2.new(0, 3, 1, -10)
    bar.Position = UDim2.fromOffset(5, 5)
    bar.BackgroundColor3 = accentColor or C.GREEN_ONLINE
    bar.BorderSizePixel = 0
    bar.ZIndex = 9502
    bar.Parent = card
    Instance.new("UICorner", bar).CornerRadius = UDim.new(1, 0)

    local t1 = Instance.new("TextLabel")
    t1.Size = UDim2.new(1, -16, 0, 14)
    t1.Position = UDim2.fromOffset(12, 4)
    t1.BackgroundTransparency = 1
    t1.Text = titleText
    t1.TextColor3 = accentColor or C.SUCCESS
    t1.Font = Enum.Font.GothamBold
    t1.TextSize = 10
    t1.TextXAlignment = Enum.TextXAlignment.Left
    t1.ZIndex = 9502
    t1.Parent = card

    local t2 = Instance.new("TextLabel")
    t2.Size = UDim2.new(1, -16, 0, 13)
    t2.Position = UDim2.fromOffset(12, 18)
    t2.BackgroundTransparency = 1
    t2.Text = subText
    t2.TextColor3 = C.TEXT
    t2.Font = Enum.Font.GothamMedium
    t2.TextSize = 9
    t2.TextXAlignment = Enum.TextXAlignment.Left
    t2.ZIndex = 9502
    t2.Parent = card

    task.delay(2.1, function()
        if card and card.Parent then
            local tw = Services.TweenService:Create(card, TweenInfo.new(0.25), { BackgroundTransparency = 1 })
            Services.TweenService:Create(t1, TweenInfo.new(0.25), { TextTransparency = 1 }):Play()
            Services.TweenService:Create(t2, TweenInfo.new(0.25), { TextTransparency = 1 }):Play()
            Services.TweenService:Create(bar, TweenInfo.new(0.25), { BackgroundTransparency = 1 }):Play()
            Services.TweenService:Create(st, TweenInfo.new(0.25), { Transparency = 1 }):Play()
            tw:Play()
            tw.Completed:Wait()
            if card and card.Parent then card:Destroy() end
        end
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
Instance.new("UICorner", icon).CornerRadius = UDim.new(1, 0)
local iconStroke = Instance.new("UIStroke", icon)
iconStroke.Color = C.ACCENT_PURPLE
iconStroke.Thickness = 2

local fb = Instance.new("TextLabel")
fb.Size = UDim2.fromScale(1, 1)
fb.BackgroundTransparency = 1
fb.Text = "RAM\nHUB"
fb.TextColor3 = C.TEXT
fb.Font = Enum.Font.GothamBold
fb.TextSize = 9
fb.ZIndex = 10000
fb.Parent = icon

task.spawn(function()
    for _ = 1, 24 do
        if not gui or not gui.Parent then return end
        task.wait(0.25)
        local okL, loaded = pcall(function() return icon.IsLoaded end)
        if okL and loaded and icon.Image ~= "" then fb.Visible = false return end
    end
end)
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
Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 12)
local winStroke = Instance.new("UIStroke", mainFrame)
winStroke.Color = C.BORDER
winStroke.Thickness = 1.2

local SIDE_W = 166
local sidebar = Instance.new("Frame")
sidebar.Name = "Sidebar"
sidebar.Size = UDim2.new(0, SIDE_W, 1, 0)
sidebar.BackgroundColor3 = C.BG_SIDEBAR
sidebar.BorderSizePixel = 0
sidebar.Active = true
sidebar.ZIndex = 102
sidebar.Parent = mainFrame
Instance.new("UICorner", sidebar).CornerRadius = UDim.new(0, 12)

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
logoBox.BackgroundColor3 = Color3.fromRGB(22, 26, 52)
logoBox.BorderSizePixel = 0
logoBox.ZIndex = 104
logoBox.Parent = brandArea
Instance.new("UICorner", logoBox).CornerRadius = UDim.new(0, 7)
local logoGrad = Instance.new("UIGradient", logoBox)
logoGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, Color3.fromRGB(168, 85, 247)),
    ColorSequenceKeypoint.new(1, Color3.fromRGB(56, 189, 248)),
})
logoGrad.Rotation = 135

local logoLetter = Instance.new("TextLabel")
logoLetter.Size = UDim2.fromScale(1, 1)
logoLetter.BackgroundTransparency = 1
logoLetter.Text = "R"
logoLetter.TextColor3 = Color3.fromRGB(255, 255, 255)
logoLetter.Font = Enum.Font.GothamBlack
logoLetter.TextSize = 15
logoLetter.ZIndex = 105
logoLetter.Parent = logoBox

local brandTitle = Instance.new("TextLabel")
brandTitle.Size = UDim2.new(1, -50, 0, 15)
brandTitle.Position = UDim2.fromOffset(43, 9)
brandTitle.BackgroundTransparency = 1
brandTitle.Text = "RAMHUB"
brandTitle.TextColor3 = C.TEXT
brandTitle.Font = Enum.Font.GothamBlack
brandTitle.TextSize = 12
brandTitle.TextXAlignment = Enum.TextXAlignment.Left
brandTitle.ZIndex = 104
brandTitle.Parent = brandArea

local brandSub = Instance.new("TextLabel")
brandSub.Size = UDim2.new(1, -50, 0, 12)
brandSub.Position = UDim2.fromOffset(43, 24)
brandSub.BackgroundTransparency = 1
brandSub.Text = "SNIPE FOR ANIMALS"
brandSub.TextColor3 = C.MUTED
brandSub.Font = Enum.Font.GothamBold
brandSub.TextSize = 7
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

local perfBox = Instance.new("Frame")
perfBox.Name = "PerfTelemetryBox"
perfBox.Size = UDim2.new(1, -16, 0, 86)
perfBox.Position = UDim2.fromOffset(8, 199)
perfBox.BackgroundTransparency = 1
perfBox.ZIndex = 103
perfBox.Parent = sidebar

local function makeMetricRow(yPos, titleTxt, defaultVal, valColor)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -8, 0, 14)
    row.Position = UDim2.fromOffset(8, yPos)
    row.BackgroundTransparency = 1
    row.ZIndex = 104
    row.Parent = perfBox

    local tLbl = Instance.new("TextLabel")
    tLbl.Size = UDim2.new(0.45, 0, 1, 0)
    tLbl.BackgroundTransparency = 1
    tLbl.Text = titleTxt
    tLbl.TextColor3 = C.MUTED
    tLbl.Font = Enum.Font.GothamBold
    tLbl.TextSize = 9
    tLbl.TextXAlignment = Enum.TextXAlignment.Left
    tLbl.ZIndex = 105
    tLbl.Parent = row

    local vLbl = Instance.new("TextLabel")
    vLbl.Size = UDim2.new(0.55, 0, 1, 0)
    vLbl.Position = UDim2.fromScale(0.45, 0)
    vLbl.BackgroundTransparency = 1
    vLbl.Text = defaultVal
    vLbl.TextColor3 = valColor
    vLbl.Font = Enum.Font.GothamBold
    vLbl.TextSize = 9
    vLbl.TextXAlignment = Enum.TextXAlignment.Right
    vLbl.ZIndex = 105
    vLbl.Parent = row
    return vLbl
end

local pingValLbl = makeMetricRow(2, "PING :", "-- ms", C.ACCENT_CYAN)
local fpsValLbl = makeMetricRow(42, "FPS :", "--", C.SUCCESS)

local function makeWaveBars(yPos, count, initScale, barColor)
    local track = Instance.new("Frame")
    track.Size = UDim2.new(1, -8, 0, 20)
    track.Position = UDim2.fromOffset(8, yPos)
    track.BackgroundColor3 = C.BG_INPUT
    track.BorderSizePixel = 0
    track.ZIndex = 104
    track.Parent = perfBox
    Instance.new("UICorner", track).CornerRadius = UDim.new(0, 4)
    local bars = {}
    for idx = 1, count do
        local b = Instance.new("Frame")
        b.Size = UDim2.new(1 / count, -2, initScale, 0)
        b.Position = UDim2.new((idx - 1) / count, 1, 1 - initScale, 0)
        b.BackgroundColor3 = barColor
        b.BackgroundTransparency = 0.25
        b.BorderSizePixel = 0
        b.ZIndex = 105
        b.Parent = track
        Instance.new("UICorner", b).CornerRadius = UDim.new(0, 2)
        bars[idx] = b
    end
    return bars
end

local PING_BARS, FPS_BARS = 14, 14
local pingBars = makeWaveBars(17, PING_BARS, 0.3, C.ACCENT_CYAN)
local fpsBars = makeWaveBars(57, FPS_BARS, 0.5, C.SUCCESS)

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

local topSubLbl = Instance.new("TextLabel")
topSubLbl.Size = UDim2.new(1, -145, 1, 0)
topSubLbl.Position = UDim2.fromOffset(12, 0)
topSubLbl.BackgroundTransparency = 1
topSubLbl.Active = true
topSubLbl.Text = "Ready • Kills: 0"
topSubLbl.TextColor3 = C.MUTED
topSubLbl.Font = Enum.Font.GothamMedium
topSubLbl.TextSize = 9
topSubLbl.TextXAlignment = Enum.TextXAlignment.Left
topSubLbl.TextTruncate = Enum.TextTruncate.AtEnd
topSubLbl.ZIndex = 103
topSubLbl.Parent = topBar

local onlineLbl = Instance.new("TextLabel")
onlineLbl.Size = UDim2.fromOffset(44, 16)
onlineLbl.Position = UDim2.new(1, -114, 0.5, -8)
onlineLbl.BackgroundTransparency = 1
onlineLbl.Text = "● Online"
onlineLbl.TextColor3 = C.GREEN_ONLINE
onlineLbl.Font = Enum.Font.GothamBold
onlineLbl.TextSize = 10
onlineLbl.TextXAlignment = Enum.TextXAlignment.Left
onlineLbl.ZIndex = 104
onlineLbl.Parent = topBar

local minBtn = Instance.new("TextButton")
minBtn.Name = "MinimizeButton"
minBtn.Size = UDim2.fromOffset(24, 24)
minBtn.Position = UDim2.new(1, -34, 0.5, -12)
minBtn.BackgroundColor3 = C.BG_CARD
minBtn.Text = "-"
minBtn.TextColor3 = C.TEXT
minBtn.Font = Enum.Font.GothamBold
minBtn.TextSize = 14
minBtn.ZIndex = 105
minBtn.Parent = topBar
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 6)

local contentHost = Instance.new("Frame")
contentHost.Name = "ContentHost"
contentHost.Size = UDim2.new(1, -18, 1, -54)
contentHost.Position = UDim2.fromOffset(9, 49)
contentHost.BackgroundTransparency = 1
contentHost.ZIndex = 102
contentHost.Parent = rightArea

local tabButtons, tabPages = {}, {}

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
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 7)

    local grad = Instance.new("UIGradient")
    grad.Enabled = false
    grad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(109, 68, 248)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(45, 178, 255)),
    })
    grad.Rotation = 15
    grad.Parent = btn

    local glyphLbl = Instance.new("TextLabel")
    glyphLbl.Size = UDim2.new(0, 22, 1, 0)
    glyphLbl.Position = UDim2.fromOffset(7, 0)
    glyphLbl.BackgroundTransparency = 1
    glyphLbl.Text = iconGlyph
    glyphLbl.TextColor3 = C.MUTED
    glyphLbl.Font = Enum.Font.GothamBold
    glyphLbl.TextSize = 11
    glyphLbl.ZIndex = 105
    glyphLbl.Parent = btn

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -34, 1, 0)
    lbl.Position = UDim2.fromOffset(30, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = labelText
    lbl.TextColor3 = C.MUTED
    lbl.Font = Enum.Font.GothamMedium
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
    page.ScrollBarImageColor3 = C.ACCENT_PURPLE
    page.CanvasSize = UDim2.new(0, 0, 0, 0)
    page.AutomaticCanvasSize = Enum.AutomaticSize.Y
    page.Visible = false
    page.ZIndex = 103
    page.Parent = contentHost

    local pageLayout = Instance.new("UIListLayout")
    pageLayout.Padding = UDim.new(0, 6)
    pageLayout.SortOrder = Enum.SortOrder.LayoutOrder
    pageLayout.Parent = page

    tabButtons[key] = { btn = btn, lbl = lbl, glyph = glyphLbl, grad = grad }
    tabPages[key] = page

    btn.MouseButton1Click:Connect(function()
        for k, info in pairs(tabButtons) do
            local isAct = (k == key)
            info.grad.Enabled = isAct
            info.btn.BackgroundColor3 = isAct and Color3.fromRGB(255, 255, 255) or C.BG_SIDEBAR
            info.lbl.TextColor3 = isAct and Color3.fromRGB(255, 255, 255) or C.MUTED
            info.lbl.Font = isAct and Enum.Font.GothamBold or Enum.Font.GothamMedium
            info.glyph.TextColor3 = isAct and Color3.fromRGB(255, 255, 255) or C.MUTED
            tabPages[k].Visible = isAct
        end
    end)
    return page
end

local pageMain = createSidebarTab("main", "Main", "⌂", 1)
local pageAuto = createSidebarTab("automation", "Automation", "⚙", 2)
createSidebarTab("livestatus", "Live Status", "〰", 3)
local pageMisc = createSidebarTab("misc", "Misc", "❖", 4)

local function createActionCardButton(parent, order, text, bgColor, textColor)
    local b = Instance.new("TextButton")
    b.LayoutOrder = order
    b.Size = UDim2.new(1, 0, 0, 29)
    b.BackgroundColor3 = bgColor or C.BG_CARD
    b.Text = text
    b.TextColor3 = textColor or C.TEXT
    b.Font = Enum.Font.GothamBold
    b.TextSize = 10
    b.AutoButtonColor = true
    b.ZIndex = 104
    b.Parent = parent
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 7)
    return b
end

local mainTopRow = Instance.new("Frame")
mainTopRow.LayoutOrder = 1
mainTopRow.Size = UDim2.new(1, 0, 0, 29)
mainTopRow.BackgroundTransparency = 1
mainTopRow.ZIndex = 104
mainTopRow.Parent = pageMain

local startShootBtn = Instance.new("TextButton")
startShootBtn.Size = UDim2.new(0.5, -3, 1, 0)
startShootBtn.BackgroundColor3 = Color3.fromRGB(79, 70, 229)
startShootBtn.Text = "Start Auto Shoot"
startShootBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
startShootBtn.Font = Enum.Font.GothamBold
startShootBtn.TextSize = 10
startShootBtn.ZIndex = 105
startShootBtn.Parent = mainTopRow
Instance.new("UICorner", startShootBtn).CornerRadius = UDim.new(0, 7)

local bestIncomeBtn = Instance.new("TextButton")
bestIncomeBtn.Size = UDim2.new(0.5, -3, 1, 0)
bestIncomeBtn.Position = UDim2.new(0.5, 3, 0, 0)
bestIncomeBtn.BackgroundColor3 = C.BG_CARD
bestIncomeBtn.Text = "Top Income: ON"
bestIncomeBtn.TextColor3 = C.GOLD
bestIncomeBtn.Font = Enum.Font.GothamBold
bestIncomeBtn.TextSize = 10
bestIncomeBtn.ZIndex = 105
bestIncomeBtn.Parent = mainTopRow
Instance.new("UICorner", bestIncomeBtn).CornerRadius = UDim.new(0, 7)

local rarityDropBtn = createActionCardButton(pageMain, 2, "  ▼ Rarity: All Unlocked Rarity", C.BG_CARD, C.TEXT)
rarityDropBtn.TextXAlignment = Enum.TextXAlignment.Left

local rarityPanel = Instance.new("Frame")
rarityPanel.LayoutOrder = 3
rarityPanel.Size = UDim2.new(1, 0, 0, 56)
rarityPanel.BackgroundColor3 = C.BG_INPUT
rarityPanel.Visible = false
rarityPanel.ZIndex = 104
rarityPanel.Parent = pageMain
Instance.new("UICorner", rarityPanel).CornerRadius = UDim.new(0, 7)
local rarityGrid = Instance.new("UIGridLayout")
rarityGrid.CellSize = UDim2.new(0.48, 0, 0, 21)
rarityGrid.CellPadding = UDim2.fromOffset(5, 4)
rarityGrid.Parent = rarityPanel

local searchRow = Instance.new("Frame")
searchRow.LayoutOrder = 4
searchRow.Size = UDim2.new(1, 0, 0, 26)
searchRow.BackgroundTransparency = 1
searchRow.ZIndex = 104
searchRow.Parent = pageMain

local searchInput = Instance.new("TextBox")
searchInput.Size = UDim2.new(0.58, -3, 1, 0)
searchInput.BackgroundColor3 = C.BG_CARD
searchInput.Text = ""
searchInput.PlaceholderText = "Cari hewan..."
searchInput.TextColor3 = C.TEXT
searchInput.PlaceholderColor3 = C.MUTED
searchInput.Font = Enum.Font.Gotham
searchInput.TextSize = 10
searchInput.ClearTextOnFocus = false
searchInput.ZIndex = 104
searchInput.Parent = searchRow
Instance.new("UICorner", searchInput).CornerRadius = UDim.new(0, 6)

local syncBtn = Instance.new("TextButton")
syncBtn.Size = UDim2.new(0.21, -2, 1, 0)
syncBtn.Position = UDim2.new(0.58, 2, 0, 0)
syncBtn.BackgroundColor3 = Color3.fromRGB(79, 70, 229)
syncBtn.Text = "Sync"
syncBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
syncBtn.Font = Enum.Font.GothamBold
syncBtn.TextSize = 10
syncBtn.ZIndex = 104
syncBtn.Parent = searchRow
Instance.new("UICorner", syncBtn).CornerRadius = UDim.new(0, 6)

local clearSelBtn = Instance.new("TextButton")
clearSelBtn.Size = UDim2.new(0.21, 0, 1, 0)
clearSelBtn.Position = UDim2.new(0.79, 0, 0, 0)
clearSelBtn.BackgroundColor3 = C.BG_CARD
clearSelBtn.Text = "Reset"
clearSelBtn.TextColor3 = C.TEXT
clearSelBtn.Font = Enum.Font.GothamBold
clearSelBtn.TextSize = 10
clearSelBtn.ZIndex = 104
clearSelBtn.Parent = searchRow
Instance.new("UICorner", clearSelBtn).CornerRadius = UDim.new(0, 6)

local speciesListBox = Instance.new("Frame")
speciesListBox.LayoutOrder = 5
speciesListBox.Size = UDim2.new(1, 0, 0, 96)
speciesListBox.BackgroundColor3 = C.BG_INPUT
speciesListBox.ZIndex = 104
speciesListBox.Parent = pageMain
Instance.new("UICorner", speciesListBox).CornerRadius = UDim.new(0, 7)

local speciesScroll = Instance.new("ScrollingFrame")
speciesScroll.Size = UDim2.fromScale(1, 1)
speciesScroll.BackgroundTransparency = 1
speciesScroll.BorderSizePixel = 0
speciesScroll.ScrollBarThickness = 2
speciesScroll.ScrollBarImageColor3 = C.ACCENT_PURPLE
speciesScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
speciesScroll.ZIndex = 105
speciesScroll.Parent = speciesListBox
local speciesLayout = Instance.new("UIListLayout")
speciesLayout.Padding = UDim.new(0, 3)
speciesLayout.SortOrder = Enum.SortOrder.LayoutOrder
speciesLayout.Parent = speciesScroll

local autoPowerBtn = createActionCardButton(pageAuto, 1, "Auto Power: OFF", C.BG_CARD, C.GOLD)
local autoBuyGunBtn = createActionCardButton(pageAuto, 2, "Auto Buy Best Gun: OFF", C.BG_CARD, C.TEXT)
local autoEquipGunBtn = createActionCardButton(pageAuto, 3, "Auto Equip Best Gun: OFF", C.BG_CARD, C.TEXT)
local autoTikiBtn = createActionCardButton(pageAuto, 4, "Auto Upgrade Tiki: OFF", C.BG_CARD, C.TEXT)
local autoSellBtn = createActionCardButton(pageAuto, 5, "Auto Sell by Rarity: OFF", C.BG_CARD, C.GOLD)
local sellRarityDropBtn = createActionCardButton(pageAuto, 6, "  ▼ Sell Rarity: None Selected", C.BG_CARD, C.TEXT)
sellRarityDropBtn.TextXAlignment = Enum.TextXAlignment.Left

local sellRarityPanel = Instance.new("Frame")
sellRarityPanel.LayoutOrder = 7
sellRarityPanel.Size = UDim2.new(1, 0, 0, 56)
sellRarityPanel.BackgroundColor3 = C.BG_INPUT
sellRarityPanel.Visible = false
sellRarityPanel.ZIndex = 104
sellRarityPanel.Parent = pageAuto
Instance.new("UICorner", sellRarityPanel).CornerRadius = UDim.new(0, 7)
local sellRarityGrid = Instance.new("UIGridLayout")
sellRarityGrid.CellSize = UDim2.new(0.48, 0, 0, 21)
sellRarityGrid.CellPadding = UDim2.fromOffset(5, 4)
sellRarityGrid.Parent = sellRarityPanel

local claimBonusBtn = createActionCardButton(pageMisc, 1, "Claim Free Chest & Offline Bonus", Color3.fromRGB(79, 70, 229), Color3.fromRGB(255, 255, 255))
local fxToggleBtn = createActionCardButton(pageMisc, 2, "Visual Peluru (Shot FX): ON", C.BG_CARD, C.SUCCESS)
local infoCard = createActionCardButton(pageMisc, 3, "Scope Range Saat Ini: " .. getCurrentScopePowerText(), C.BG_CARD, C.GOLD)
infoCard.Active = false

tabButtons["main"].grad.Enabled = true
tabButtons["main"].btn.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
tabButtons["main"].lbl.TextColor3 = Color3.fromRGB(255, 255, 255)
tabButtons["main"].lbl.Font = Enum.Font.GothamBold
tabButtons["main"].glyph.TextColor3 = Color3.fromRGB(255, 255, 255)
tabPages["main"].Visible = true

local function updateHeaderStatus(statusTxt, color)
    local rangeTxt = getCurrentScopePowerText()
    topSubLbl.TextColor3 = color or C.MUTED
    topSubLbl.Text = string.format("%s • Kills: %d • %s", statusTxt, State.totalKills, rangeTxt)
    infoCard.Text = "Scope Range Saat Ini: " .. rangeTxt
end

local function scanLiveHerdView()
    local targets, currentMap = {}, {}
    local hv = Services.Workspace:FindFirstChild("HerdView")
    if not hv then return targets end
    for _, model in ipairs(hv:GetChildren()) do
        local herdId = nil
        pcall(function() herdId = tonumber(model:GetAttribute("HerdId")) end)
        if herdId then
            local shownName, tierName, rank, stageName, incomeVal, isRealIncome = getCreatureMeta(model.Name, model)
            currentMap[herdId] = { name = shownName, tier = tierName, income = incomeVal, isRealIncome = isRealIncome }
            local pos = getTargetAimPosition(model)
            table.insert(targets, {
                herdId = herdId, rawName = model.Name, name = shownName, tier = tierName,
                rank = rank, stage = stageName, income = incomeVal, isRealIncome = isRealIncome,
                unlocked = isStageUnlocked(stageName, pos), pos = pos, instance = model,
            })
        end
    end
    local now = os.clock()
    for prevId, meta in pairs(State.trackedAliveMap) do
        if not currentMap[prevId] then
            local shotInfo = State.shotTargetIds[prevId]
            if shotInfo and (now - shotInfo.time) <= 5 then
                State.shotTargetIds[prevId] = nil
                State.totalKills += 1
                local rateTag = (meta.isRealIncome and meta.income > 0) and (" • $" .. formatShortNumber(meta.income) .. "/s") or ""
                pushShotToast("Shot Berhasil! (+1 Kill)", string.format("[%s] %s%s", meta.tier, meta.name, rateTag), TIER_COLORS[meta.tier:lower()] or C.SUCCESS)
            end
        end
    end
    for id, info in pairs(State.shotTargetIds) do
        if (now - info.time) > 6 then State.shotTargetIds[id] = nil end
    end
    State.trackedAliveMap = currentMap
    table.sort(targets, function(a, b)
        if a.unlocked ~= b.unlocked then return a.unlocked == true end
        if State.autoShotBestEnabled and a.income ~= b.income then return a.income > b.income end
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.herdId < b.herdId
    end)
    return targets
end

local renderRarityChips, renderSellRarityChips, renderAnimalList

renderRarityChips = function()
    for _, c in ipairs(rarityPanel:GetChildren()) do
        if c:IsA("TextButton") then c:Destroy() end
    end
    local unlockedTiersMap = getUnlockedTiersMap()
    for tierKey in pairs(State.selectedTiers) do
        if not unlockedTiersMap[tierKey] then State.selectedTiers[tierKey] = nil end
    end
    local allSelected = (countMap(State.selectedTiers) == 0)
    local arrow = rarityPanel.Visible and "▲" or "▼"
    if allSelected then
        rarityDropBtn.Text = "  " .. arrow .. " Rarity: All Unlocked Rarity"
    else
        local names = {}
        for _, t in ipairs(DB.AvailableTiers) do
            if State.selectedTiers[t:lower()] then table.insert(names, t) end
        end
        rarityDropBtn.Text = "  " .. arrow .. " Rarity: " .. table.concat(names, ", ")
    end

    local allBtn = Instance.new("TextButton")
    allBtn.BackgroundColor3 = allSelected and Color3.fromRGB(79, 70, 229) or C.BG_CARD
    allBtn.Text = "All Unlocked"
    allBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    allBtn.Font = Enum.Font.GothamBold
    allBtn.TextSize = 9
    allBtn.ZIndex = 105
    allBtn.Parent = rarityPanel
    Instance.new("UICorner", allBtn).CornerRadius = UDim.new(0, 5)
    allBtn.MouseButton1Click:Connect(function()
        State.selectedTiers = {}
        renderRarityChips()
        renderAnimalList()
    end)

    for _, tierName in ipairs(DB.AvailableTiers) do
        local key = tierName:lower()
        local isTierUnlocked = (unlockedTiersMap[key] == true)
        local isSel = isTierUnlocked and (State.selectedTiers[key] == true)
        local chip = Instance.new("TextButton")
        chip.ZIndex = 105
        chip.Parent = rarityPanel
        Instance.new("UICorner", chip).CornerRadius = UDim.new(0, 5)
        if isTierUnlocked then
            chip.BackgroundColor3 = isSel and Color3.fromRGB(22, 101, 52) or C.BG_CARD
            chip.Text = isSel and ("✓ " .. tierName) or tierName
            chip.TextColor3 = isSel and Color3.fromRGB(187, 247, 208) or (TIER_COLORS[key] or C.TEXT)
            chip.Font = Enum.Font.GothamBold
            chip.TextSize = 9
            chip.MouseButton1Click:Connect(function()
                State.selectedTiers[key] = not State.selectedTiers[key] or nil
                renderRarityChips()
                renderAnimalList()
            end)
        else
            chip.BackgroundColor3 = C.BG_LOCKED
            chip.Text = "[LOCKED] " .. tierName
            chip.TextColor3 = C.LOCKED_TXT
            chip.Font = Enum.Font.GothamMedium
            chip.TextSize = 8
            chip.AutoButtonColor = false
            chip.MouseButton1Click:Connect(function()
                pushShotToast("Rarity Terkunci", "Naikkan Power untuk membuka " .. tierName, C.GOLD)
            end)
        end
    end
    rarityPanel.Size = UDim2.new(1, 0, 0, math.ceil((#DB.AvailableTiers + 1) / 2) * 25 + 9)
end

renderSellRarityChips = function()
    for _, c in ipairs(sellRarityPanel:GetChildren()) do
        if c:IsA("TextButton") then c:Destroy() end
    end
    local arrow = sellRarityPanel.Visible and "▲" or "▼"
    if countMap(State.sellRarities) == 0 then
        sellRarityDropBtn.Text = "  " .. arrow .. " Sell Rarity: None Selected"
    else
        local names = {}
        for _, t in ipairs(DB.AvailableTiers) do
            if State.sellRarities[t:lower()] then table.insert(names, t) end
        end
        sellRarityDropBtn.Text = "  " .. arrow .. " Sell Rarity: " .. table.concat(names, ", ")
    end
    for _, tierName in ipairs(DB.AvailableTiers) do
        local key = tierName:lower()
        local isSel = (State.sellRarities[key] == true)
        local chip = Instance.new("TextButton")
        chip.BackgroundColor3 = isSel and Color3.fromRGB(153, 27, 27) or C.BG_CARD
        chip.Text = isSel and ("✓ " .. tierName) or tierName
        chip.TextColor3 = isSel and Color3.fromRGB(254, 202, 202) or (TIER_COLORS[key] or C.TEXT)
        chip.Font = Enum.Font.GothamBold
        chip.TextSize = 9
        chip.ZIndex = 105
        chip.Parent = sellRarityPanel
        Instance.new("UICorner", chip).CornerRadius = UDim.new(0, 5)
        chip.MouseButton1Click:Connect(function()
            State.sellRarities[key] = not State.sellRarities[key] or nil
            renderSellRarityChips()
        end)
    end
    sellRarityPanel.Size = UDim2.new(1, 0, 0, math.ceil(#DB.AvailableTiers / 2) * 25 + 9)
end

renderAnimalList = function()
    for _, child in ipairs(speciesScroll:GetChildren()) do
        if child:IsA("TextButton") or child:IsA("TextLabel") then child:Destroy() end
    end
    local targets = scanLiveHerdView()
    local grouped, uniqueList = {}, {}
    for _, item in ipairs(targets) do
        local key = item.name:lower()
        if not grouped[key] then
            grouped[key] = {
                name = item.name, key = key, tier = item.tier, rank = item.rank,
                income = item.income, isRealIncome = item.isRealIncome, unlocked = item.unlocked, count = 0,
            }
            table.insert(uniqueList, grouped[key])
        end
        if item.unlocked then grouped[key].unlocked = true end
        grouped[key].count += 1
    end
    table.sort(uniqueList, function(a, b)
        if a.unlocked ~= b.unlocked then return a.unlocked == true end
        if a.income ~= b.income then return a.income > b.income end
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.name:lower() < b.name:lower()
    end)

    local query = (searchInput.Text or ""):lower():match("^%s*(.-)%s*$")
    local shown = 0
    for idx, entry in ipairs(uniqueList) do
        local tierMatches = (countMap(State.selectedTiers) == 0) or (State.selectedTiers[entry.tier:lower()] == true)
        local queryMatches = (query == "") or entry.key:find(query, 1, true) or entry.tier:lower():find(query, 1, true)
        if tierMatches and queryMatches then
            shown += 1
            local isSel = State.selectedSpecies[entry.key] ~= nil
            local lockTag = entry.unlocked and "" or " [LOCKED]"
            local rateTag = (entry.isRealIncome and entry.income > 0) and (" [$" .. formatShortNumber(entry.income) .. "/s]") or ""
            local bestBadge = (idx == 1 and entry.unlocked) and " ★BEST" or ""
            local row = Instance.new("TextButton")
            row.LayoutOrder = idx
            row.Size = UDim2.new(1, 0, 0, 22)
            row.BackgroundColor3 = isSel and Color3.fromRGB(22, 101, 52) or C.BG_CARD
            row.Text = string.format(" %s [%s] %s%s (x%d)%s%s", isSel and "[✓]" or "[  ]", entry.tier, entry.name, rateTag, entry.count, bestBadge, lockTag)
            row.TextColor3 = not entry.unlocked and C.LOCKED_TXT or (isSel and Color3.fromRGB(187, 247, 208) or (TIER_COLORS[entry.tier:lower()] or C.TEXT))
            row.Font = isSel and Enum.Font.GothamBold or Enum.Font.GothamMedium
            row.TextSize = 9
            row.TextXAlignment = Enum.TextXAlignment.Left
            row.ZIndex = 106
            row.Parent = speciesScroll
            Instance.new("UICorner", row).CornerRadius = UDim.new(0, 5)
            row.MouseButton1Click:Connect(function()
                if not entry.unlocked then
                    pushShotToast("Lokasi Terkunci", "Power belum cukup untuk " .. entry.name, C.GOLD)
                    return
                end
                State.selectedSpecies[entry.key] = (not State.selectedSpecies[entry.key]) and entry.name or nil
                renderAnimalList()
            end)
        end
    end
    if shown == 0 then
        local emptyLbl = Instance.new("TextLabel")
        emptyLbl.Size = UDim2.new(1, 0, 0, 22)
        emptyLbl.BackgroundTransparency = 1
        emptyLbl.Text = "Tidak ada hewan sesuai filter"
        emptyLbl.TextColor3 = C.MUTED
        emptyLbl.Font = Enum.Font.GothamMedium
        emptyLbl.TextSize = 9
        emptyLbl.ZIndex = 106
        emptyLbl.Parent = speciesScroll
        speciesScroll.CanvasSize = UDim2.new(0, 0, 0, 28)
    else
        speciesScroll.CanvasSize = UDim2.new(0, 0, 0, shown * 25 + 8)
    end
end

local function syncAutoPowerUiState()
    if State.autoPowerRunning then
        autoPowerBtn.Text = "Auto Power: ON"
        autoPowerBtn.BackgroundColor3 = Color3.fromRGB(22, 101, 52)
        autoPowerBtn.TextColor3 = Color3.fromRGB(187, 247, 208)
    else
        autoPowerBtn.Text = "Auto Power: OFF"
        autoPowerBtn.BackgroundColor3 = C.BG_CARD
        autoPowerBtn.TextColor3 = C.GOLD
    end
end

local function stopAutoPowerNow()
    State.autoPowerRunning = false
    State.autoPowerSessionId += 1
    syncAutoPowerUiState()
    leavePowerStation()
    renderRarityChips()
    renderAnimalList()
    if not State.shootRunning then updateHeaderStatus("Auto Power OFF", C.MUTED) end
end

local function runAutoPowerLoop(sessionId)
    task.spawn(function()
        if not State.autoPowerRunning or sessionId ~= State.autoPowerSessionId then return end
        teleportToPowerStation(true, sessionId)
        while State.autoPowerRunning and sessionId == State.autoPowerSessionId do
            teleportToPowerStation(false, sessionId)
            if not State.autoPowerRunning or sessionId ~= State.autoPowerSessionId then break end
            triggerPowerX2Click(sessionId)
            if not State.shootRunning and State.autoPowerRunning and sessionId == State.autoPowerSessionId then
                updateHeaderStatus("Auto Power (" .. (isX2Active() and "x2 AKTIF" or "Mengisi x2...") .. ")", C.GOLD)
            end
            task.wait(CONFIG.BOOST_CLICK_DELAY)
        end
    end)
end

local function runAutoSellByRarity()
    if countMap(State.sellRarities) == 0 then return end
    pcall(function()
        local soldCount = 0
        local sellGui = pgui:FindFirstChild("SellAnimals")
        local listFrame = sellGui and sellGui:FindFirstChild("List", true)
        if listFrame then
            for _, child in ipairs(listFrame:GetChildren()) do
                if child:IsA("GuiObject") then
                    local nameLbl = child:FindFirstChild("Name", true)
                    local displayName = (nameLbl and nameLbl:IsA("TextLabel") and nameLbl.Text ~= "") and nameLbl.Text or child.Name
                    local tierKey = resolveItemRarity(displayName, child)
                    if tierKey and State.sellRarities[tierKey] then
                        local itemId = extractNumericIdFromFrame(child)
                        if itemId and Remotes.EggAction and Remotes.EggAction:IsA("RemoteEvent") then
                            pcall(function() Remotes.EggAction:FireServer("Sell", itemId) end)
                        end
                        for _, subName in ipairs({ "Button2", "Button", "SELL", "YES" }) do
                            local b = child:FindFirstChild(subName, true)
                            if b and b:IsA("GuiButton") and b.Visible then fireGuiButton(b) end
                        end
                        soldCount += 1
                    end
                end
            end
        end
        if soldCount > 0 then
            pushShotToast("Auto Sell Rarity", "Menjual " .. tostring(soldCount) .. " item sesuai filter", C.SUCCESS)
        end
    end)
end

task.spawn(function()
    while gui and gui.Parent do
        if State.autoBuyGunEnabled then runAutoBuyBestGun() end
        if State.autoEquipGunEnabled then runAutoEquipBestGun() end
        task.wait(CONFIG.GUN_CHECK_INTERVAL)
    end
end)

task.spawn(function()
    while gui and gui.Parent do
        if State.autoUpgradeTikiEnabled then runAutoUpgradeTiki() end
        task.wait(CONFIG.TIKI_CHECK_INTERVAL)
    end
end)

task.spawn(function()
    while gui and gui.Parent do
        if State.autoSellRunning then runAutoSellByRarity() end
        task.wait(CONFIG.SELL_CHECK_INTERVAL)
    end
end)

local function pickBestUnlockedTarget()
    local targets = scanLiveHerdView()
    local lockedFound = false
    for _, item in ipairs(targets) do
        if isTargetMatched(item.name, item.tier) and item.instance and item.instance.Parent then
            if item.unlocked then return item, false else lockedFound = true end
        end
    end
    return nil, lockedFound
end

local function runAutoShootLoop()
    task.spawn(function()
        local lastUiRefresh = 0
        while State.shootRunning do
            if os.clock() - lastUiRefresh >= 1.2 then
                lastUiRefresh = os.clock()
                renderRarityChips()
                renderAnimalList()
            end
            getEquippedTool()
            local target, hasLockedOnly = pickBestUnlockedTarget()
            if target then
                local isNewTarget = (not State.currentLockedTarget) or (State.currentLockedTarget.herdId ~= target.herdId)
                State.currentLockedTarget = target
                if isNewTarget and State.smoothAimEnabled then
                    updateHeaderStatus(string.format("Aim [%s] %s", target.tier, target.name), C.TEXT)
                    task.wait(CONFIG.AIM_TIME)
                end
                if State.shootRunning and target.instance and target.instance.Parent then
                    local livePos = getTargetAimPosition(target.instance)
                    if isStageUnlocked(target.stage, livePos) then
                        if Remotes.ScopeUse and Remotes.ScopeUse:IsA("RemoteEvent") then
                            pcall(function() Remotes.ScopeUse:FireServer(true) end)
                        end
                        if Remotes.HerdShoot then
                            State.shotTargetIds[target.herdId] = { name = target.name, tier = target.tier, time = os.clock() }
                            pcall(function() Remotes.HerdShoot:FireServer(target.herdId, true) end)
                            State.totalShots += 1
                        end
                        if CONFIG.SEND_SHOT_FX and Remotes.ShotFx and livePos then
                            pcall(function() Remotes.ShotFx:FireServer(livePos) end)
                        end
                        updateHeaderStatus(string.format("%sShot [%s] %s", State.autoShotBestEnabled and "Best " or "", target.tier, target.name), C.SUCCESS)
                        scanLiveHerdView()
                    end
                end
                task.wait(CONFIG.SHOT_DELAY)
            else
                State.currentLockedTarget = nil
                updateHeaderStatus(hasLockedOnly and "Lokasi Terkunci (Skip)" or "Menunggu Spawn", C.GOLD)
                task.wait(0.45)
            end
        end
        State.currentLockedTarget = nil
    end)
end

local function setWindowOpen(open)
    State.isOpen = (open == true)
    pcall(function()
        gui.Enabled = true
        mainFrame.Visible = State.isOpen
        if State.isOpen then
            clampToScreen(mainFrame, WIN_W, WIN_H)
            icon.Visible = false
        else
            icon.Parent = gui
            icon.Visible = true
            icon.Active = true
            clampToScreen(icon, ICON_W, ICON_H)
        end
    end)
end
setWindowOpen(true)

minBtn.MouseButton1Click:Connect(function() setWindowOpen(false) end)
icon.MouseButton1Click:Connect(function() setWindowOpen(true) end)

local drag = { active = false, mode = nil, moved = false, startPos = nil, startUi = nil }
local function onPointerBegin(mode, uiObj, input)
    if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
        drag.active = true
        drag.mode = mode
        drag.moved = false
        drag.startPos = input.Position
        drag.startUi = uiObj.Position
    end
end
icon.InputBegan:Connect(function(i) onPointerBegin("icon", icon, i) end)
topBar.InputBegan:Connect(function(i) onPointerBegin("win", mainFrame, i) end)
topSubLbl.InputBegan:Connect(function(i) onPointerBegin("win", mainFrame, i) end)

Services.UserInputService.InputChanged:Connect(function(i)
    if not drag.active or not drag.startPos or not drag.startUi then return end
    if i.UserInputType ~= Enum.UserInputType.Touch and i.UserInputType ~= Enum.UserInputType.MouseMovement then return end
    local d = i.Position - drag.startPos
    if d.Magnitude >= 4 then drag.moved = true end
    if drag.moved then
        if drag.mode == "icon" then
            icon.Position = UDim2.fromOffset(drag.startUi.X.Offset + d.X, drag.startUi.Y.Offset + d.Y)
        elseif drag.mode == "win" then
            mainFrame.Position = UDim2.new(drag.startUi.X.Scale, drag.startUi.X.Offset + d.X, drag.startUi.Y.Scale, drag.startUi.Y.Offset + d.Y)
        end
    end
end)

Services.UserInputService.InputEnded:Connect(function(i)
    if not drag.active then return end
    if i.UserInputType ~= Enum.UserInputType.Touch and i.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
    if drag.mode == "icon" then
        if drag.moved then clampToScreen(icon, ICON_W, ICON_H) else setWindowOpen(true) end
    elseif drag.mode == "win" and drag.moved then
        clampToScreen(mainFrame, WIN_W, WIN_H)
    end
    drag.active = false
end)

local pingHistory, fpsHistory = {}, {}
for i = 1, PING_BARS do pingHistory[i] = 0.25 end
for i = 1, FPS_BARS do fpsHistory[i] = 0.65 end
local frameAccum, frameCounter, lastTelemetryTick = 0, 0, os.clock()

local telemetryConn = Services.RunService.RenderStepped:Connect(function(dt)
    if not gui or not gui.Parent then return end
    frameAccum += dt
    frameCounter += 1
    local now = os.clock()
    if (now - lastTelemetryTick) >= 0.28 then
        local fpsInt = math.clamp(math.floor((frameCounter / math.max(0.05, frameAccum)) + 0.5), 1, 240)
        frameAccum, frameCounter, lastTelemetryTick = 0, 0, now
        local pingMs = nil
        if Services.Stats then
            pcall(function()
                local item = Services.Stats:FindFirstChild("Network") and Services.Stats.Network:FindFirstChild("ServerPing")
                if item and type(item.GetValue) == "function" then pingMs = tonumber(item:GetValue()) end
            end)
        end
        if not pingMs or pingMs <= 0 then
            pcall(function()
                if type(lp.GetNetworkPing) == "function" then pingMs = tonumber(lp:GetNetworkPing() * 1000) end
            end)
        end
        local pingInt = math.clamp(math.floor((pingMs or 42) + 0.5), 1, 999)
        table.remove(pingHistory, 1)
        table.insert(pingHistory, math.clamp(pingInt / 220, 0.12, 1.0))
        table.remove(fpsHistory, 1)
        table.insert(fpsHistory, math.clamp(fpsInt / 120, 0.12, 1.0))
        pingValLbl.Text = tostring(pingInt) .. " ms"
        fpsValLbl.Text = tostring(fpsInt)
        for i = 1, PING_BARS do
            local hs = pingHistory[i]
            pingBars[i].Size = UDim2.new(1 / PING_BARS, -2, hs, 0)
            pingBars[i].Position = UDim2.new((i - 1) / PING_BARS, 1, 1 - hs, 0)
        end
        for i = 1, FPS_BARS do
            local hs = fpsHistory[i]
            fpsBars[i].Size = UDim2.new(1 / FPS_BARS, -2, hs, 0)
            fpsBars[i].Position = UDim2.new((i - 1) / FPS_BARS, 1, 1 - hs, 0)
        end
    end
end)

startShootBtn.MouseButton1Click:Connect(function()
    State.shootRunning = not State.shootRunning
    if State.shootRunning then
        State.totalKills, State.totalShots, State.shotTargetIds = 0, 0, {}
        startShootBtn.Text = "Stop Auto Shoot"
        startShootBtn.BackgroundColor3 = C.RED_BTN
        renderRarityChips()
        renderAnimalList()
        updateHeaderStatus("Running", C.SUCCESS)
        runAutoShootLoop()
    else
        State.currentLockedTarget, State.totalKills, State.totalShots, State.shotTargetIds = nil, 0, 0, {}
        startShootBtn.Text = "Start Auto Shoot"
        startShootBtn.BackgroundColor3 = Color3.fromRGB(79, 70, 229)
        updateHeaderStatus("Stopped", C.MUTED)
    end
end)

bestIncomeBtn.MouseButton1Click:Connect(function()
    State.autoShotBestEnabled = not State.autoShotBestEnabled
    bestIncomeBtn.Text = "Top Income: " .. (State.autoShotBestEnabled and "ON" or "OFF")
    bestIncomeBtn.TextColor3 = State.autoShotBestEnabled and C.GOLD or C.MUTED
    renderAnimalList()
end)

rarityDropBtn.MouseButton1Click:Connect(function()
    rarityPanel.Visible = not rarityPanel.Visible
    renderRarityChips()
end)

sellRarityDropBtn.MouseButton1Click:Connect(function()
    sellRarityPanel.Visible = not sellRarityPanel.Visible
    renderSellRarityChips()
end)

autoPowerBtn.MouseButton1Click:Connect(function()
    local now = os.clock()
    if (now - State.lastPowerToggleClock) < 0.25 then return end
    State.lastPowerToggleClock = now
    if State.autoPowerRunning then
        stopAutoPowerNow()
    else
        State.autoPowerRunning = true
        State.autoPowerSessionId += 1
        syncAutoPowerUiState()
        updateHeaderStatus("Auto Power ON", C.GOLD)
        runAutoPowerLoop(State.autoPowerSessionId)
    end
end)

autoBuyGunBtn.MouseButton1Click:Connect(function()
    State.autoBuyGunEnabled = not State.autoBuyGunEnabled
    autoBuyGunBtn.Text = "Auto Buy Best Gun: " .. (State.autoBuyGunEnabled and "ON" or "OFF")
    autoBuyGunBtn.TextColor3 = State.autoBuyGunEnabled and C.SUCCESS or C.TEXT
    if State.autoBuyGunEnabled then runAutoBuyBestGun() end
end)

autoEquipGunBtn.MouseButton1Click:Connect(function()
    State.autoEquipGunEnabled = not State.autoEquipGunEnabled
    autoEquipGunBtn.Text = "Auto Equip Best Gun: " .. (State.autoEquipGunEnabled and "ON" or "OFF")
    autoEquipGunBtn.TextColor3 = State.autoEquipGunEnabled and C.SUCCESS or C.TEXT
    if State.autoEquipGunEnabled then runAutoEquipBestGun() end
end)

autoTikiBtn.MouseButton1Click:Connect(function()
    State.autoUpgradeTikiEnabled = not State.autoUpgradeTikiEnabled
    autoTikiBtn.Text = "Auto Upgrade Tiki: " .. (State.autoUpgradeTikiEnabled and "ON" or "OFF")
    autoTikiBtn.TextColor3 = State.autoUpgradeTikiEnabled and C.SUCCESS or C.TEXT
    if State.autoUpgradeTikiEnabled then runAutoUpgradeTiki() end
end)

autoSellBtn.MouseButton1Click:Connect(function()
    if not State.autoSellRunning and countMap(State.sellRarities) == 0 then
        sellRarityPanel.Visible = true
        renderSellRarityChips()
        pushShotToast("Pilih Sell Rarity", "Pilih minimal 1 rarity terlebih dahulu", C.GOLD)
        return
    end
    State.autoSellRunning = not State.autoSellRunning
    autoSellBtn.Text = "Auto Sell by Rarity: " .. (State.autoSellRunning and "ON" or "OFF")
    autoSellBtn.TextColor3 = State.autoSellRunning and C.SUCCESS or C.GOLD
    if State.autoSellRunning then runAutoSellByRarity() end
end)

claimBonusBtn.MouseButton1Click:Connect(function()
    if Remotes.FreeChestClaim then pcall(function() Remotes.FreeChestClaim:FireServer() end) end
    if Remotes.OfflineEarnings then pcall(function() Remotes.OfflineEarnings:FireServer() end) end
    updateHeaderStatus("Bonus Diklaim", C.GOLD)
    pushShotToast("Bonus Diklaim", "Free Chest & Offline Earnings", C.GOLD)
end)

fxToggleBtn.MouseButton1Click:Connect(function()
    CONFIG.SEND_SHOT_FX = not CONFIG.SEND_SHOT_FX
    fxToggleBtn.Text = "Visual Peluru (Shot FX): " .. (CONFIG.SEND_SHOT_FX and "ON" or "OFF")
    fxToggleBtn.TextColor3 = CONFIG.SEND_SHOT_FX and C.SUCCESS or C.MUTED
end)

searchInput:GetPropertyChangedSignal("Text"):Connect(renderAnimalList)
syncBtn.MouseButton1Click:Connect(function()
    renderRarityChips()
    renderSellRarityChips()
    renderAnimalList()
end)
clearSelBtn.MouseButton1Click:Connect(function()
    State.selectedSpecies = {}
    State.selectedTiers = {}
    renderRarityChips()
    renderAnimalList()
end)

renderRarityChips()
renderSellRarityChips()
renderAnimalList()

for _, tbl in ipairs({ gEnv, _G }) do
    if type(tbl) == "table" then
        tbl.ShootForPetsShutdown = function()
            State.shootRunning = false
            State.autoPowerRunning = false
            State.autoPowerSessionId += 1
            State.autoBuyGunEnabled = false
            State.autoEquipGunEnabled = false
            State.autoUpgradeTikiEnabled = false
            State.autoSellRunning = false
            State.currentLockedTarget = nil
            if aimRenderConn then pcall(function() aimRenderConn:Disconnect() end) end
            if telemetryConn then pcall(function() telemetryConn:Disconnect() end) end
            pcall(function() if gui then gui:Destroy() end end)
        end
    end
end
