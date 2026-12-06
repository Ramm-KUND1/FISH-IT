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

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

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
    if type(getgenv) == "function" then
        gEnv = getgenv()
    end
end)

local GUI_NAME = "ShootForPetsSidebarHubUI"

-- ======================================================
--  CLEANUP & SAFE PARENTING
-- ======================================================
for _, tbl in ipairs({ gEnv, _G }) do
    if type(tbl) == "table" and type(tbl.ShootForPetsShutdown) == "function" then
        pcall(tbl.ShootForPetsShutdown)
        tbl.ShootForPetsShutdown = nil
    end
end

for _, name in ipairs({ GUI_NAME, "ShootForPetsHubUI", "UniversalMapProbeUI" }) do
    if CoreGui then
        pcall(function()
            local old = CoreGui:FindFirstChild(name)
            if old then old:Destroy() end
        end)
    end
    pcall(function()
        local old = pgui:FindFirstChild(name)
        if old then old:Destroy() end
    end)
end

local function putGui(screenGui)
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

local function fireGuiButton(btn)
    if not btn or not btn:IsA("GuiButton") then return false end
    local fs = nil
    pcall(function()
        if type(firesignal) == "function" then
            fs = firesignal
        end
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
    if ok and type(res) == "table" then
        return res
    end
    return nil
end

-- ======================================================
--  CREATURE, PETS & GUNSHOP DATABASES
-- ======================================================
local TIER_RANK = {
    ["common"] = 1,
    ["uncommon"] = 2,
    ["rare"] = 3,
    ["epic"] = 4,
    ["legendary"] = 5,
    ["mythic"] = 6,
    ["mythical"] = 6,
    ["godly"] = 7,
    ["secret"] = 8,
    ["mystery"] = 9,
    ["event"] = 10,
}

local CreatureDB = {}
local CreatureEntries = {}
local AvailableTiers = {}
local ScopeReachMod = nil
local GunShopMod = nil
local PetsMod = nil
local GunCatalog = {}

local sharedFolder = ReplicatedStorage and ReplicatedStorage:FindFirstChild("Shared")
if sharedFolder then
    ScopeReachMod = safeRequire(sharedFolder:FindFirstChild("ScopeReach"))
    GunShopMod = safeRequire(sharedFolder:FindFirstChild("GunShop"))
    PetsMod = safeRequire(sharedFolder:FindFirstChild("Pets"))
end

local function buildGunCatalog()
    GunCatalog = {}
    if GunShopMod and type(GunShopMod.ById) == "table" then
        for id, item in pairs(GunShopMod.ById) do
            if type(item) == "table" then
                local numId = tonumber(item.Id or id)
                if numId then
                    table.insert(GunCatalog, {
                        id = numId,
                        name = tostring(item.Name or ("Gun_" .. numId)),
                        order = tonumber(item.Order or numId) or numId,
                        price = tonumber(item.Price or 0) or 0,
                    })
                end
            end
        end
    end

    if #GunCatalog == 0 then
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
            table.insert(GunCatalog, { id = idx, name = gName, order = idx, price = 0 })
        end
    else
        table.sort(GunCatalog, function(a, b)
            if a.order ~= b.order then return a.order < b.order end
            return a.id < b.id
        end)
    end
end

buildGunCatalog()

local function extractCreatureIncome(entry, idxNum, rank)
    local candidateKeys = {
        "income", "rate", "cps", "cashPerSec", "coinsPerSec", "moneyPerSec",
        "earnings", "earn", "cash", "coins", "money", "reward", "value", "mult", "multiplier", "power"
    }
    for _, k in ipairs(candidateKeys) do
        local v = tonumber(entry[k])
        if v and v > 0 then
            return v, true
        end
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
                        name = rawName,
                        shown = shownName,
                        tier = tierName,
                        rank = rank,
                        stage = tostring(entry.stage or ""),
                        income = incomeVal,
                        hasRealIncome = hasRealIncome,
                        indexOrder = idxNum,
                    }
                    CreatureDB[rawName:lower()] = info
                    CreatureDB[shownName:lower()] = info
                    table.insert(CreatureEntries, info)
                    if not seenTier[tierName] then
                        seenTier[tierName] = true
                        table.insert(AvailableTiers, tierName)
                    end
                end
            end
        end
    end

    if #AvailableTiers == 0 then
        AvailableTiers = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic", "Secret" }
    else
        table.sort(AvailableTiers, function(a, b)
            local ra = TIER_RANK[a:lower()] or 50
            local rb = TIER_RANK[b:lower()] or 50
            if ra ~= rb then return ra < rb end
            return a < b
        end)
    end
end

buildCreatureDatabase()

local function getCreatureMeta(modelName, modelInstance)
    local key = tostring(modelName or ""):lower()
    local info = CreatureDB[key]

    local attrIncome = nil
    if modelInstance then
        for _, attrName in ipairs({ "Income", "Rate", "Cash", "Coins", "Value", "Earnings", "Multiplier" }) do
            local okA, av = pcall(function() return tonumber(modelInstance:GetAttribute(attrName)) end)
            if okA and av and av > 0 then
                attrIncome = av
                break
            end
        end
    end

    if info then
        local finalIncome = attrIncome or info.income
        local isReal = (attrIncome ~= nil) or info.hasRealIncome
        return info.shown, info.tier, info.rank, info.stage, finalIncome, isReal
    end

    return tostring(modelName), "Unknown", 0, "", attrIncome or 0, (attrIncome ~= nil)
end

local function isStageUnlocked(stageName, targetPos)
    if stageName and stageName ~= "" and ScopeReachMod and type(ScopeReachMod.isOpen) == "function" then
        local ok, opened = pcall(function()
            return ScopeReachMod.isOpen(stageName)
        end)
        if ok and type(opened) == "boolean" then
            return opened
        end
    end

    local reachWall = Workspace:FindFirstChild("ReachWall")
    if reachWall and reachWall:IsA("BasePart") and targetPos then
        if targetPos.Z > (reachWall.Position.Z + 2) then
            return false
        end
    end

    return true
end

local function getUnlockedTiersMap()
    local unlockedTiers = {}
    local hasDbStage = false

    for _, info in ipairs(CreatureEntries) do
        if info.stage ~= "" then
            hasDbStage = true
            if isStageUnlocked(info.stage, nil) then
                unlockedTiers[info.tier:lower()] = true
            end
        end
    end

    local hv = Workspace:FindFirstChild("HerdView")
    if hv then
        for _, model in ipairs(hv:GetChildren()) do
            local hasId = false
            pcall(function() hasId = (model:GetAttribute("HerdId") ~= nil) end)
            if hasId then
                local _, tierName, _, stageName = getCreatureMeta(model.Name, model)
                local pp = model:IsA("Model") and (model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")) or model
                local pos = (pp and pp:IsA("BasePart")) and pp.Position or nil
                if isStageUnlocked(stageName, pos) then
                    unlockedTiers[tierName:lower()] = true
                end
            end
        end
    end

    if not hasDbStage and next(unlockedTiers) == nil then
        for _, t in ipairs(AvailableTiers) do
            unlockedTiers[t:lower()] = true
        end
    end

    return unlockedTiers
end

-- ======================================================
--  REMOTES & BACKGROUND STATES
-- ======================================================
local Remotes = ReplicatedStorage and ReplicatedStorage:FindFirstChild("Remotes")
local HerdShootRE = Remotes and Remotes:FindFirstChild("HerdShoot")
local ShotFxRE = Remotes and Remotes:FindFirstChild("ShotFx")
local ScopeUseRE = Remotes and Remotes:FindFirstChild("ScopeUse")
local AfkBoostRE = Remotes and Remotes:FindFirstChild("AfkBoost")
local AfkLeaveRE = Remotes and Remotes:FindFirstChild("AfkLeave")
local AfkUpgradeRE = Remotes and Remotes:FindFirstChild("AfkUpgrade")
local FarmUpgradeRE = Remotes and Remotes:FindFirstChild("FarmUpgrade")
local GunShopBuyRE = Remotes and Remotes:FindFirstChild("GunShopBuy")
local GunShopEquipRE = Remotes and Remotes:FindFirstChild("GunShopEquip")
local EggActionRE = Remotes and Remotes:FindFirstChild("EggAction")
local FreeChestRE = Remotes and Remotes:FindFirstChild("FreeChestClaim")
local OfflineEarnRE = Remotes and Remotes:FindFirstChild("OfflineEarnings")

local selectedTiers = {}
local selectedSpecies = {}
local sellRarities = {}
local autoSellRunning = false

local shootRunning = false
local autoShotBestEnabled = true

local autoPowerRunning = false
local autoPowerSessionId = 0
local lastPowerToggleClock = 0

local autoBuyGunEnabled = false
local autoEquipGunEnabled = false
local autoUpgradeTikiEnabled = false

local smoothAimEnabled = true
local notifyEnabled = true

local currentLockedTarget = nil
local totalShots = 0
local totalKills = 0
local trackedAliveMap = {}
local shotTargetIds = {}

local function getTargetAimPosition(model)
    if not model or not model.Parent then return nil end
    if model:IsA("Model") then
        local head = model:FindFirstChild("Head", true)
        if head and head:IsA("BasePart") then
            return head.Position
        end
        local pp = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart")
        if pp then
            return pp.Position + Vector3.new(0, 0.4, 0)
        end
        local ok, cf = pcall(function() return model:GetPivot() end)
        if ok and cf then return cf.Position end
    elseif model:IsA("BasePart") then
        return model.Position
    end
    return nil
end

local aimRenderConn = RunService.RenderStepped:Connect(function(dt)
    if not shootRunning or not smoothAimEnabled or not currentLockedTarget then return end
    local model = currentLockedTarget.instance
    if not model or not model.Parent then return end

    local aimPos = getTargetAimPosition(model)
    if not aimPos then return end

    local char = lp.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    local alpha = math.clamp(dt * 14, 0.08, 0.45)

    if hrp then
        local lookFlat = Vector3.new(aimPos.X, hrp.Position.Y, aimPos.Z)
        if (lookFlat - hrp.Position).Magnitude > 0.5 then
            local goalCFrame = CFrame.lookAt(hrp.Position, lookFlat)
            pcall(function() hrp.CFrame = hrp.CFrame:Lerp(goalCFrame, alpha) end)
        end
    end

    local cam = Workspace.CurrentCamera
    if cam then
        local camPos = cam.CFrame.Position
        if (aimPos - camPos).Magnitude > 1 then
            local targetCam = CFrame.lookAt(camPos, aimPos)
            pcall(function() cam.CFrame = cam.CFrame:Lerp(targetCam, alpha) end)
        end
    end

    pcall(function()
        local spawnFolder = Workspace:FindFirstChild("Spawn")
        local scopeLine = spawnFolder and spawnFolder:FindFirstChild("ScopeLine")
        if scopeLine and scopeLine:IsA("Model") and hrp then
            local dashes = {}
            for _, d in ipairs(scopeLine:GetChildren()) do
                if d:IsA("BasePart") then table.insert(dashes, d) end
            end
            if #dashes > 0 then
                local startPos = hrp.Position + Vector3.new(0, 1.5, 0)
                local dir = aimPos - startPos
                local count = #dashes
                for i, dash in ipairs(dashes) do
                    local t = i / (count + 1)
                    local pt = startPos + (dir * t)
                    dash.CFrame = CFrame.lookAt(pt, aimPos)
                end
            end
        end
    end)
end)

local function getMyAfkStation()
    local afkFolder = Workspace:FindFirstChild("AfkStations")
    if not afkFolder then return nil end
    local mine = afkFolder:FindFirstChild(tostring(lp.UserId))
    if mine then return mine end
    return afkFolder:GetChildren()[1]
end

local function getStationZoneCenter(station)
    if not station then return nil end
    local zone = station:FindFirstChild("Zone")
    if zone then
        local sum = Vector3.zero
        local cnt = 0
        for _, p in ipairs(zone:GetChildren()) do
            if p:IsA("BasePart") then
                sum += p.Position
                cnt += 1
            end
        end
        if cnt > 0 then
            return (sum / cnt) + Vector3.new(0, 2.5, 0)
        end
    end
    local tbl = station:FindFirstChild("Table")
    local anchor = tbl and tbl:FindFirstChild("Anchor")
    if anchor and anchor:IsA("BasePart") then
        return anchor.Position + Vector3.new(0, 3.5, 0)
    end
    return nil
end

local function teleportToPowerStation(forceTp, sessionId)
    if not autoPowerRunning or sessionId ~= autoPowerSessionId then return false end
    local char = lp.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return false end

    local station = getMyAfkStation()
    local targetPos = getStationZoneCenter(station)
    if not targetPos then return false end

    local dist = (hrp.Position - targetPos).Magnitude
    if forceTp or dist > 6 then
        pcall(function() hrp.CFrame = CFrame.new(targetPos) end)
        task.wait(0.08)
        if not autoPowerRunning or sessionId ~= autoPowerSessionId then return false end
    end

    local afkGui = pgui:FindFirstChild("AfkStation")
    if not (afkGui and afkGui.Enabled) then
        local sign = station and station:FindFirstChild("Sign")
        local screen = sign and sign:FindFirstChild("Screen")
        local prompt = screen and screen:FindFirstChildOfClass("ProximityPrompt")
        if prompt then
            pcall(function()
                if type(fireproximityprompt) == "function" then
                    fireproximityprompt(prompt)
                end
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
                if d:IsA("TextLabel") and d.Text:lower():find("x2") and d.Visible then
                    active = true
                    break
                end
            end
        end
    end)
    return active
end

local function triggerPowerX2Click(sessionId)
    if not autoPowerRunning or sessionId ~= autoPowerSessionId then return end
    if AfkBoostRE and AfkBoostRE:IsA("RemoteEvent") then
        pcall(function() AfkBoostRE:FireServer() end)
    end
    pcall(function()
        local afkGui = pgui:FindFirstChild("AfkStation")
        if afkGui and afkGui.Enabled then
            for _, d in ipairs(afkGui:GetDescendants()) do
                if d:IsA("GuiButton") and d.Name ~= "Leave" and d.Visible then
                    fireGuiButton(d)
                end
            end
        end
    end)
end

local function leavePowerStation()
    if AfkLeaveRE and AfkLeaveRE:IsA("RemoteEvent") then
        pcall(function() AfkLeaveRE:FireServer() end)
    end
    pcall(function()
        local afkGui = pgui:FindFirstChild("AfkStation")
        local bottom = afkGui and afkGui:FindFirstChild("Bottom")
        local leaveBtn = bottom and bottom:FindFirstChild("Leave")
        if leaveBtn then fireGuiButton(leaveBtn) end
    end)
end

-- ======================================================
--  AUTO BUY & AUTO EQUIP BEST GUN
-- ======================================================
local function getGunCaptionState(gunName)
    local state = ""
    pcall(function()
        local gs = pgui:FindFirstChild("GunShop")
        local body = gs and gs:FindFirstChild("Body")
        local container = body and body:FindFirstChild("Container")
        local content = container and container:FindFirstChild("Content")
        local gunsFolder = content and content:FindFirstChild("Guns")
        local card = gunsFolder and gunsFolder:FindFirstChild(gunName)
        local buyBtn = card and card:FindFirstChild("Buy")
        local face = buyBtn and buyBtn:FindFirstChild("Face")
        local caption = face and face:FindFirstChild("Caption")
        if caption and caption:IsA("TextLabel") then
            state = caption.Text:upper()
        end
    end)
    return state
end

local function runAutoBuyBestGun()
    pcall(function()
        if not GunShopBuyRE then return end
        local bp = lp:FindFirstChild("Backpack")
        for i = #GunCatalog, 1, -1 do
            local gun = GunCatalog[i]
            local cap = getGunCaptionState(gun.name)
            local owned = (cap == "EQUIP" or cap == "EQUIPPED")
                or (bp and bp:FindFirstChild(gun.name) ~= nil)
                or (lp.Character and lp.Character:FindFirstChild(gun.name) ~= nil)

            if owned then
                return
            end

            pcall(function() GunShopBuyRE:FireServer(gun.id) end)
        end
    end)
end

local function runAutoEquipBestGun()
    pcall(function()
        local bp = lp:FindFirstChild("Backpack")
        for i = #GunCatalog, 1, -1 do
            local gun = GunCatalog[i]
            local cap = getGunCaptionState(gun.name)

            if cap == "EQUIPPED" or (lp.Character and lp.Character:FindFirstChild(gun.name)) then
                return
            end

            local bpTool = bp and bp:FindFirstChild(gun.name)
            if bpTool and bpTool:IsA("Tool") and lp.Character then
                local hum = lp.Character:FindFirstChildOfClass("Humanoid")
                if hum then
                    pcall(function() hum:EquipTool(bpTool) end)
                end
                if GunShopEquipRE then
                    pcall(function() GunShopEquipRE:FireServer(gun.id) end)
                end
                return
            end

            if cap == "EQUIP" and GunShopEquipRE then
                pcall(function() GunShopEquipRE:FireServer(gun.id) end)
                return
            end
        end
    end)
end

-- ======================================================
--  AUTO UPGRADE TIKI / DUMMY STATION
-- ======================================================
local function runAutoUpgradeTiki()
    pcall(function()
        if AfkUpgradeRE and AfkUpgradeRE:IsA("RemoteEvent") then
            pcall(function() AfkUpgradeRE:FireServer() end)
        end
        if FarmUpgradeRE and FarmUpgradeRE:IsA("RemoteEvent") then
            pcall(function() FarmUpgradeRE:FireServer() end)
        end

        local upPopup = pgui:FindFirstChild("UpgradePopup")
        if upPopup and upPopup:IsA("ScreenGui") and upPopup.Enabled then
            local buyBtn = upPopup:FindFirstChild("Buy", true)
            if buyBtn and buyBtn:IsA("GuiButton") then
                fireGuiButton(buyBtn)
            end
        end
    end)
end

-- ======================================================
--  AUTO SELL INVENTORY BY RARITY
-- ======================================================
local function getSellRarityCount()
    local c = 0
    for _ in pairs(sellRarities) do c += 1 end
    return c
end

local function resolveItemRarity(itemName, frameInstance)
    local cleanName = tostring(itemName or "")
    local dbInfo = CreatureDB[cleanName:lower()]
    if dbInfo and dbInfo.tier and dbInfo.tier ~= "" then
        return dbInfo.tier:lower()
    end

    if PetsMod and type(PetsMod.kind) == "function" then
        local okK, kVal = pcall(function() return PetsMod.kind(cleanName) end)
        if okK and type(kVal) == "string" and TIER_RANK[kVal:lower()] then
            return kVal:lower()
        end
    end

    if frameInstance then
        local attrTier = nil
        pcall(function()
            attrTier = frameInstance:GetAttribute("Rarity") or frameInstance:GetAttribute("Tier")
        end)
        if type(attrTier) == "string" and attrTier ~= "" then
            return attrTier:lower()
        end
        for _, lbl in ipairs(frameInstance:GetDescendants()) do
            if lbl:IsA("TextLabel") then
                local lt = lbl.Text:lower()
                for tKey in pairs(TIER_RANK) do
                    if lt == tKey or lt:find(tKey, 1, true) then
                        return tKey
                    end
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
    if numMatch then
        return tonumber(numMatch)
    end
    for _, valObj in ipairs(frameInstance:GetDescendants()) do
        if valObj:IsA("IntValue") or valObj:IsA("NumberValue") then
            local n = valObj.Name:lower()
            if n:find("id") or n:find("index") or n:find("slot") then
                local num = tonumber(valObj.Value)
                if num and num > 0 then return num end
            end
        end
    end
    return nil
end

local function getCurrentScopePowerText()
    local val = "?"
    pcall(function()
        local afkGui = pgui:FindFirstChild("AfkStation")
        local top = afkGui and afkGui:FindFirstChild("Top")
        local pts = top and top:FindFirstChild("Points")
        local ptsLbl = pts and pts:FindFirstChild("TextLabel")
        if afkGui and afkGui.Enabled and ptsLbl and ptsLbl.Text ~= "" then
            val = ptsLbl.Text
            return
        end

        local stats = pgui:FindFirstChild("Stats")
        local stack = stats and stats:FindFirstChild("Stack")
        local scope = stack and stack:FindFirstChild("Scope")
        local cnt = scope and scope:FindFirstChild("Count")
        if cnt and cnt:IsA("TextLabel") and cnt.Text ~= "" then
            val = cnt.Text
        end
    end)
    return val
end

local function getSelectedTierCount()
    local c = 0
    for _ in pairs(selectedTiers) do c += 1 end
    return c
end

local function getSelectedSpeciesCount()
    local c = 0
    for _ in pairs(selectedSpecies) do c += 1 end
    return c
end

local function isTargetMatched(speciesName, tierName)
    local tierOk = true
    if getSelectedTierCount() > 0 then
        tierOk = (selectedTiers[tierName:lower()] == true)
    end

    local speciesOk = true
    if getSelectedSpeciesCount() > 0 then
        speciesOk = (selectedSpecies[speciesName:lower()] ~= nil)
    end

    return tierOk and speciesOk
end

local function getEquippedTool()
    local char = lp.Character
    if char then
        local t = char:FindFirstChildOfClass("Tool")
        if t then return t end
    end
    local bp = lp:FindFirstChild("Backpack")
    if bp then
        local t = bp:FindFirstChildOfClass("Tool")
        if t and lp.Character and lp.Character:FindFirstChildOfClass("Humanoid") then
            pcall(function() lp.Character.Humanoid:EquipTool(t) end)
            return t
        end
    end
    return nil
end

-- ======================================================
--  UI DESIGN (RAMHUB • SNIPE FOR ANIMALS LAYOUT)
-- ======================================================
local C = {
    BG_DARK = Color3.fromRGB(7, 10, 20),
    BG_SIDEBAR = Color3.fromRGB(11, 16, 31),
    BG_TOPBAR = Color3.fromRGB(10, 15, 29),
    BG_CARD = Color3.fromRGB(18, 25, 45),
    BG_CARD_ALT = Color3.fromRGB(22, 31, 55),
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

-- ======================================================
--  TOAST NOTIFICATION HOST
-- ======================================================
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

local toastSeq = 0
local function pushShotToast(titleText, subText, accentColor)
    if not notifyEnabled or not toastHost or not toastHost.Parent then return end
    toastSeq += 1

    local existing = {}
    for _, ch in ipairs(toastHost:GetChildren()) do
        if ch:IsA("Frame") then table.insert(existing, ch) end
    end
    if #existing >= 3 then
        pcall(function() existing[1]:Destroy() end)
    end

    local card = Instance.new("Frame")
    card.LayoutOrder = toastSeq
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
            local tw = TweenService:Create(card, TweenInfo.new(0.25), { BackgroundTransparency = 1 })
            TweenService:Create(t1, TweenInfo.new(0.25), { TextTransparency = 1 }):Play()
            TweenService:Create(t2, TweenInfo.new(0.25), { TextTransparency = 1 }):Play()
            TweenService:Create(bar, TweenInfo.new(0.25), { BackgroundTransparency = 1 }):Play()
            TweenService:Create(st, TweenInfo.new(0.25), { Transparency = 1 }):Play()
            tw:Play()
            tw.Completed:Wait()
            if card and card.Parent then card:Destroy() end
        end
    end)
end

-- ======================================================
--  FLOATING ROUND ICON TOGGLE (SAAT WINDOW DITUTUP)
-- ======================================================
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
fb.Visible = true
fb.ZIndex = 10000
fb.Parent = icon

task.spawn(function()
    for _ = 1, 24 do
        if not gui or not gui.Parent then return end
        task.wait(0.25)
        local okL, loaded = pcall(function() return icon.IsLoaded end)
        if okL and loaded and icon.Image ~= "" then
            fb.Visible = false
            return
        end
    end
end)

clampToScreen(icon, ICON_W, ICON_H)

-- ======================================================
--  MAIN WINDOW (DARK NAVY + SIDEBAR + TOP ONLINE BAR)
-- ======================================================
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

-- LEFT SIDEBAR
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

-- Brand Header di kiri atas sidebar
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

local brandDot = Instance.new("Frame")
brandDot.Size = UDim2.fromOffset(5, 5)
brandDot.Position = UDim2.fromOffset(96, 14)
brandDot.BackgroundColor3 = C.ACCENT_PURPLE
brandDot.BorderSizePixel = 0
brandDot.ZIndex = 105
brandDot.Parent = brandArea
Instance.new("UICorner", brandDot).CornerRadius = UDim.new(1, 0)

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

local accentVerticalBar = Instance.new("Frame")
accentVerticalBar.Size = UDim2.new(0, 2, 0, 30)
accentVerticalBar.Position = UDim2.new(1, -4, 0, 9)
accentVerticalBar.BackgroundColor3 = C.ACCENT_PURPLE
accentVerticalBar.BorderSizePixel = 0
accentVerticalBar.ZIndex = 105
accentVerticalBar.Parent = brandArea
Instance.new("UICorner", accentVerticalBar).CornerRadius = UDim.new(1, 0)

-- Tab List di Sidebar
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

-- ======================================================
--  PING & FPS DENGAN GAYA DATA NAIK TURUN
-- ======================================================
local perfBox = Instance.new("Frame")
perfBox.Name = "PerfTelemetryBox"
perfBox.Size = UDim2.new(1, -16, 0, 86)
perfBox.Position = UDim2.fromOffset(8, 199)
perfBox.BackgroundTransparency = 1
perfBox.ZIndex = 103
perfBox.Parent = sidebar

local perfLeftBar = Instance.new("Frame")
perfLeftBar.Size = UDim2.new(0, 2, 1, -8)
perfLeftBar.Position = UDim2.fromOffset(0, 4)
perfLeftBar.BackgroundColor3 = C.ACCENT_PURPLE
perfLeftBar.BorderSizePixel = 0
perfLeftBar.ZIndex = 104
perfLeftBar.Parent = perfBox
Instance.new("UICorner", perfLeftBar).CornerRadius = UDim.new(1, 0)

local pingHeaderRow = Instance.new("Frame")
pingHeaderRow.Size = UDim2.new(1, -8, 0, 14)
pingHeaderRow.Position = UDim2.fromOffset(8, 2)
pingHeaderRow.BackgroundTransparency = 1
pingHeaderRow.ZIndex = 104
pingHeaderRow.Parent = perfBox

local pingTitleLbl = Instance.new("TextLabel")
pingTitleLbl.Size = UDim2.new(0.45, 0, 1, 0)
pingTitleLbl.BackgroundTransparency = 1
pingTitleLbl.Text = "PING :"
pingTitleLbl.TextColor3 = C.MUTED
pingTitleLbl.Font = Enum.Font.GothamBold
pingTitleLbl.TextSize = 9
pingTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
pingTitleLbl.ZIndex = 105
pingTitleLbl.Parent = pingHeaderRow

local pingValLbl = Instance.new("TextLabel")
pingValLbl.Size = UDim2.new(0.55, 0, 1, 0)
pingValLbl.Position = UDim2.fromScale(0.45, 0)
pingValLbl.BackgroundTransparency = 1
pingValLbl.Text = "-- ms"
pingValLbl.TextColor3 = C.ACCENT_CYAN
pingValLbl.Font = Enum.Font.GothamBold
pingValLbl.TextSize = 9
pingValLbl.TextXAlignment = Enum.TextXAlignment.Right
pingValLbl.ZIndex = 105
pingValLbl.Parent = pingHeaderRow

local pingWaveTrack = Instance.new("Frame")
pingWaveTrack.Size = UDim2.new(1, -8, 0, 20)
pingWaveTrack.Position = UDim2.fromOffset(8, 17)
pingWaveTrack.BackgroundColor3 = C.BG_INPUT
pingWaveTrack.BorderSizePixel = 0
pingWaveTrack.ZIndex = 104
pingWaveTrack.Parent = perfBox
Instance.new("UICorner", pingWaveTrack).CornerRadius = UDim.new(0, 4)
local pws = Instance.new("UIStroke", pingWaveTrack)
pws.Color = C.BORDER
pws.Thickness = 0.8

local PING_BARS = 14
local pingBars = {}
for idx = 1, PING_BARS do
    local b = Instance.new("Frame")
    b.Size = UDim2.new(1 / PING_BARS, -2, 0.3, 0)
    b.Position = UDim2.new((idx - 1) / PING_BARS, 1, 0.7, 0)
    b.BackgroundColor3 = C.ACCENT_CYAN
    b.BackgroundTransparency = 0.25
    b.BorderSizePixel = 0
    b.ZIndex = 105
    b.Parent = pingWaveTrack
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 2)
    pingBars[idx] = b
end

local fpsHeaderRow = Instance.new("Frame")
fpsHeaderRow.Size = UDim2.new(1, -8, 0, 14)
fpsHeaderRow.Position = UDim2.fromOffset(8, 42)
fpsHeaderRow.BackgroundTransparency = 1
fpsHeaderRow.ZIndex = 104
fpsHeaderRow.Parent = perfBox

local fpsTitleLbl = Instance.new("TextLabel")
fpsTitleLbl.Size = UDim2.new(0.45, 0, 1, 0)
fpsTitleLbl.BackgroundTransparency = 1
fpsTitleLbl.Text = "FPS :"
fpsTitleLbl.TextColor3 = C.MUTED
fpsTitleLbl.Font = Enum.Font.GothamBold
fpsTitleLbl.TextSize = 9
fpsTitleLbl.TextXAlignment = Enum.TextXAlignment.Left
fpsTitleLbl.ZIndex = 105
fpsTitleLbl.Parent = fpsHeaderRow

local fpsValLbl = Instance.new("TextLabel")
fpsValLbl.Size = UDim2.new(0.55, 0, 1, 0)
fpsValLbl.Position = UDim2.fromScale(0.45, 0)
fpsValLbl.BackgroundTransparency = 1
fpsValLbl.Text = "--"
fpsValLbl.TextColor3 = C.SUCCESS
fpsValLbl.Font = Enum.Font.GothamBold
fpsValLbl.TextSize = 9
fpsValLbl.TextXAlignment = Enum.TextXAlignment.Right
fpsValLbl.ZIndex = 105
fpsValLbl.Parent = fpsHeaderRow

local fpsWaveTrack = Instance.new("Frame")
fpsWaveTrack.Size = UDim2.new(1, -8, 0, 20)
fpsWaveTrack.Position = UDim2.fromOffset(8, 57)
fpsWaveTrack.BackgroundColor3 = C.BG_INPUT
fpsWaveTrack.BorderSizePixel = 0
fpsWaveTrack.ZIndex = 104
fpsWaveTrack.Parent = perfBox
Instance.new("UICorner", fpsWaveTrack).CornerRadius = UDim.new(0, 4)
local fws = Instance.new("UIStroke", fpsWaveTrack)
fws.Color = C.BORDER
fws.Thickness = 0.8

local FPS_BARS = 14
local fpsBars = {}
for idx = 1, FPS_BARS do
    local b = Instance.new("Frame")
    b.Size = UDim2.new(1 / FPS_BARS, -2, 0.5, 0)
    b.Position = UDim2.new((idx - 1) / FPS_BARS, 1, 0.5, 0)
    b.BackgroundColor3 = C.SUCCESS
    b.BackgroundTransparency = 0.25
    b.BorderSizePixel = 0
    b.ZIndex = 105
    b.Parent = fpsWaveTrack
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 2)
    fpsBars[idx] = b
end

-- ======================================================
--  RIGHT AREA: TOP BAR (ONLINE + TOMBOL "-") & CONTENT
-- ======================================================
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

local onlineDot = Instance.new("Frame")
onlineDot.Size = UDim2.fromOffset(6, 6)
onlineDot.Position = UDim2.new(1, -124, 0.5, -3)
onlineDot.BackgroundColor3 = C.GREEN_ONLINE
onlineDot.BorderSizePixel = 0
onlineDot.ZIndex = 104
onlineDot.Parent = topBar
Instance.new("UICorner", onlineDot).CornerRadius = UDim.new(1, 0)

local onlineLbl = Instance.new("TextLabel")
onlineLbl.Size = UDim2.fromOffset(44, 16)
onlineLbl.Position = UDim2.new(1, -114, 0.5, -8)
onlineLbl.BackgroundTransparency = 1
onlineLbl.Text = "Online"
onlineLbl.TextColor3 = C.TEXT
onlineLbl.Font = Enum.Font.GothamMedium
onlineLbl.TextSize = 10
onlineLbl.TextXAlignment = Enum.TextXAlignment.Left
onlineLbl.ZIndex = 104
onlineLbl.Parent = topBar

local avatarBadge = Instance.new("Frame")
avatarBadge.Size = UDim2.fromOffset(24, 24)
avatarBadge.Position = UDim2.new(1, -64, 0.5, -12)
avatarBadge.BackgroundColor3 = Color3.fromRGB(36, 48, 76)
avatarBadge.BorderSizePixel = 0
avatarBadge.ZIndex = 104
avatarBadge.Parent = topBar
Instance.new("UICorner", avatarBadge).CornerRadius = UDim.new(1, 0)
local abs = Instance.new("UIStroke", avatarBadge)
abs.Color = C.BORDER
abs.Thickness = 1

local avatarIcon = Instance.new("TextLabel")
avatarIcon.Size = UDim2.fromScale(1, 1)
avatarIcon.BackgroundTransparency = 1
avatarIcon.Text = "👤"
avatarIcon.TextColor3 = C.TEXT
avatarIcon.Font = Enum.Font.GothamBold
avatarIcon.TextSize = 11
avatarIcon.ZIndex = 105
avatarIcon.Parent = avatarBadge

-- Tombol "-" untuk buka tutup window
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
local mbs = Instance.new("UIStroke", minBtn)
mbs.Color = C.BORDER
mbs.Thickness = 1

local contentHost = Instance.new("Frame")
contentHost.Name = "ContentHost"
contentHost.Size = UDim2.new(1, -18, 1, -54)
contentHost.Position = UDim2.fromOffset(9, 49)
contentHost.BackgroundTransparency = 1
contentHost.ZIndex = 102
contentHost.Parent = rightArea

-- ======================================================
--  SIDEBAR TABS: MAIN, AUTOMATION, LIVE STATUS, MISC
-- ======================================================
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

    local pagePad = Instance.new("UIPadding")
    pagePad.PaddingRight = UDim.new(0, 3)
    pagePad.PaddingBottom = UDim.new(0, 4)
    pagePad.Parent = page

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
local pageLiveStatus = createSidebarTab("livestatus", "Live Status", "〰", 3) -- Dikosongkan dulu untuk sementara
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
    local s = Instance.new("UIStroke", b)
    s.Color = C.BORDER
    s.Thickness = 1
    return b
end

-- ======================================================
--  TAB 1: MAIN (AUTO SHOOT + BEST INCOME + TARGET & RARITY)
-- ======================================================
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
local bibStroke = Instance.new("UIStroke", bestIncomeBtn)
bibStroke.Color = C.BORDER
bibStroke.Thickness = 1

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
local rps = Instance.new("UIStroke", rarityPanel)
rps.Color = C.BORDER
rps.Thickness = 1

local rarityGrid = Instance.new("UIGridLayout")
rarityGrid.CellSize = UDim2.new(0.48, 0, 0, 21)
rarityGrid.CellPadding = UDim2.fromOffset(5, 4)
rarityGrid.Parent = rarityPanel

local rarityGridPad = Instance.new("UIPadding")
rarityGridPad.PaddingTop = UDim.new(0, 5)
rarityGridPad.PaddingLeft = UDim.new(0, 5)
rarityGridPad.PaddingRight = UDim.new(0, 5)
rarityGridPad.Parent = rarityPanel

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
local sis = Instance.new("UIStroke", searchInput)
sis.Color = C.BORDER
sis.Thickness = 1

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
local csbs = Instance.new("UIStroke", clearSelBtn)
csbs.Color = C.BORDER
csbs.Thickness = 1

local speciesListBox = Instance.new("Frame")
speciesListBox.LayoutOrder = 5
speciesListBox.Size = UDim2.new(1, 0, 0, 96)
speciesListBox.BackgroundColor3 = C.BG_INPUT
speciesListBox.ZIndex = 104
speciesListBox.Parent = pageMain
Instance.new("UICorner", speciesListBox).CornerRadius = UDim.new(0, 7)
local slbs = Instance.new("UIStroke", speciesListBox)
slbs.Color = C.BORDER
slbs.Thickness = 1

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

local speciesPad = Instance.new("UIPadding")
speciesPad.PaddingTop = UDim.new(0, 4)
speciesPad.PaddingBottom = UDim.new(0, 4)
speciesPad.PaddingLeft = UDim.new(0, 4)
speciesPad.PaddingRight = UDim.new(0, 5)
speciesPad.Parent = speciesScroll

-- ======================================================
--  TAB 2: AUTOMATION
-- ======================================================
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
local srps = Instance.new("UIStroke", sellRarityPanel)
srps.Color = C.BORDER
srps.Thickness = 1

local sellRarityGrid = Instance.new("UIGridLayout")
sellRarityGrid.CellSize = UDim2.new(0.48, 0, 0, 21)
sellRarityGrid.CellPadding = UDim2.fromOffset(5, 4)
sellRarityGrid.Parent = sellRarityPanel

local sellRarityPad = Instance.new("UIPadding")
sellRarityPad.PaddingTop = UDim.new(0, 5)
sellRarityPad.PaddingLeft = UDim.new(0, 5)
sellRarityPad.PaddingRight = UDim.new(0, 5)
sellRarityPad.Parent = sellRarityPanel

-- ======================================================
--  TAB 3: LIVE STATUS (DIKOSONGKAN DULU UNTUK SEMENTARA)
-- ======================================================
-- (Sengaja dikosongkan sesuai permintaan)

-- ======================================================
--  TAB 4: MISC
-- ======================================================
local claimBonusBtn = createActionCardButton(pageMisc, 1, "Claim Free Chest & Offline Bonus", Color3.fromRGB(79, 70, 229), Color3.fromRGB(255, 255, 255))
local fxToggleBtn = createActionCardButton(pageMisc, 2, "Visual Peluru (Shot FX): ON", C.BG_CARD, C.SUCCESS)
local infoCard = createActionCardButton(pageMisc, 3, "Scope Range Saat Ini: " .. getCurrentScopePowerText(), C.BG_CARD, C.GOLD)
infoCard.Active = false

-- Aktifkan Tab "main" pertama kali
tabButtons["main"].grad.Enabled = true
tabButtons["main"].btn.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
tabButtons["main"].lbl.TextColor3 = Color3.fromRGB(255, 255, 255)
tabButtons["main"].lbl.Font = Enum.Font.GothamBold
tabButtons["main"].glyph.TextColor3 = Color3.fromRGB(255, 255, 255)
tabPages["main"].Visible = true

-- ======================================================
--  WINDOW OPEN/CLOSE ("-") & DRAG INTERACTIONS
-- ======================================================
local isOpen = true
local iconDragging = false
local iconMoved, iconStart, iconPos = false, nil, nil
local iconPressClock = 0
local winDrag, winMoved, winStart, winPos = false, false, nil, nil
local openFromClickLock = false

local function forceIconVisible()
    pcall(function()
        if gui.Parent ~= CoreGui and gui.Parent ~= pgui then
            putGui(gui)
        end
        gui.Enabled = true
        icon.Parent = gui
        icon.Visible = true
        icon.Active = true
        clampToScreen(icon, ICON_W, ICON_H)
    end)
end

local function setWindowOpen(open)
    isOpen = (open == true)
    pcall(function()
        if gui then gui.Enabled = true end
        if mainFrame then
            mainFrame.Visible = isOpen
            if isOpen then clampToScreen(mainFrame, WIN_W, WIN_H) end
        end
    end)
    if isOpen then
        pcall(function() icon.Visible = false end)
    else
        forceIconVisible()
    end
end

local function openFromIcon()
    if openFromClickLock then return end
    openFromClickLock = true
    setWindowOpen(true)
    task.delay(0.15, function() openFromClickLock = false end)
end

setWindowOpen(true)

minBtn.MouseButton1Click:Connect(function() setWindowOpen(false) end)
icon.MouseButton1Click:Connect(function() if not iconMoved then openFromIcon() end end)
if icon.Activated then
    icon.Activated:Connect(function() if not iconMoved then openFromIcon() end end)
end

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
        iconPressClock = os.clock()
    end
end)

local function beginWinDrag(i)
    if isPointer(i) and mainFrame then
        winDrag = true
        winMoved = false
        winStart = i.Position
        winPos = mainFrame.Position
    end
end

topBar.InputBegan:Connect(beginWinDrag)
topSubLbl.InputBegan:Connect(beginWinDrag)
brandArea.InputBegan:Connect(beginWinDrag)
brandTitle.InputBegan:Connect(beginWinDrag)
brandSub.InputBegan:Connect(beginWinDrag)

UserInputService.InputChanged:Connect(function(i)
    if not isMove(i) then return end
    if iconDragging and iconStart and iconPos then
        local d = i.Position - iconStart
        if d.Magnitude >= 6 then iconMoved = true end
        if iconMoved then
            icon.Position = UDim2.fromOffset(iconPos.X.Offset + d.X, iconPos.Y.Offset + d.Y)
        end
    elseif winDrag and winStart and winPos and mainFrame then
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
        local moved = iconMoved
        iconDragging = false
        iconStart, iconPos = nil, nil
        if moved then
            clampToScreen(icon, ICON_W, ICON_H)
            if not isOpen then forceIconVisible() end
        else
            openFromIcon()
        end
    end
    if winDrag then
        winDrag, winStart, winPos = false, nil, nil
        if winMoved then clampToScreen(mainFrame, WIN_W, WIN_H) end
    end
end)

task.spawn(function()
    while gui and gui.Parent do
        task.wait(0.35)
        pcall(function()
            gui.Enabled = true
            if mainFrame and mainFrame.Visible ~= isOpen then mainFrame.Visible = isOpen end
            if iconDragging and iconPressClock > 0 and (os.clock() - iconPressClock) > 1.2 then
                iconDragging = false
                iconStart, iconPos = nil, nil
            end
            if not isOpen then forceIconVisible() end
        end)
    end
end)

-- ======================================================
--  PING & FPS DATA TELEMETRY LOOP
-- ======================================================
local function readNetworkPingMs()
    local pingMs = nil
    if StatsService then
        pcall(function()
            local net = StatsService:FindFirstChild("Network")
            local item = net and net:FindFirstChild("ServerPing")
            if item and type(item.GetValue) == "function" then
                pingMs = tonumber(item:GetValue())
            end
        end)
    end
    if not pingMs or pingMs <= 0 then
        pcall(function()
            if type(lp.GetNetworkPing) == "function" then
                pingMs = tonumber(lp:GetNetworkPing() * 1000)
            end
        end)
    end
    return math.clamp(math.floor((pingMs or 42) + 0.5), 1, 999)
end

local pingHistory = {}
local fpsHistory = {}
for i = 1, PING_BARS do pingHistory[i] = 0.25 end
for i = 1, FPS_BARS do fpsHistory[i] = 0.65 end

local frameAccum = 0
local frameCounter = 0
local lastTelemetryTick = os.clock()

local telemetryConn = RunService.RenderStepped:Connect(function(dt)
    if not gui or not gui.Parent then return end
    frameAccum += dt
    frameCounter += 1

    local now = os.clock()
    if (now - lastTelemetryTick) >= 0.28 then
        local measuredFps = frameCounter / math.max(0.05, frameAccum)
        frameAccum = 0
        frameCounter = 0
        lastTelemetryTick = now

        local fpsInt = math.clamp(math.floor(measuredFps + 0.5), 1, 240)
        local pingInt = readNetworkPingMs()

        local pingNorm = math.clamp(pingInt / 220, 0.12, 1.0)
        local fpsNorm = math.clamp(fpsInt / 120, 0.12, 1.0)

        table.remove(pingHistory, 1)
        table.insert(pingHistory, pingNorm)

        table.remove(fpsHistory, 1)
        table.insert(fpsHistory, fpsNorm)

        pingValLbl.Text = tostring(pingInt) .. " ms"
        if pingInt <= 90 then
            pingValLbl.TextColor3 = C.ACCENT_CYAN
        elseif pingInt <= 170 then
            pingValLbl.TextColor3 = C.GOLD
        else
            pingValLbl.TextColor3 = Color3.fromRGB(248, 113, 113)
        end

        fpsValLbl.Text = tostring(fpsInt)
        if fpsInt >= 50 then
            fpsValLbl.TextColor3 = C.SUCCESS
        elseif fpsInt >= 28 then
            fpsValLbl.TextColor3 = C.GOLD
        else
            fpsValLbl.TextColor3 = Color3.fromRGB(248, 113, 113)
        end

        for i = 1, PING_BARS do
            local hScale = math.clamp(pingHistory[i] or 0.2, 0.12, 1.0)
            local bar = pingBars[i]
            if bar then
                bar.Size = UDim2.new(1 / PING_BARS, -2, hScale, 0)
                bar.Position = UDim2.new((i - 1) / PING_BARS, 1, 1 - hScale, 0)
                bar.BackgroundColor3 = (i == PING_BARS) and Color3.fromRGB(168, 85, 247) or C.ACCENT_CYAN
            end
        end

        for i = 1, FPS_BARS do
            local hScale = math.clamp(fpsHistory[i] or 0.5, 0.12, 1.0)
            local bar = fpsBars[i]
            if bar then
                bar.Size = UDim2.new(1 / FPS_BARS, -2, hScale, 0)
                bar.Position = UDim2.new((i - 1) / FPS_BARS, 1, 1 - hScale, 0)
                bar.BackgroundColor3 = (i == FPS_BARS) and C.ACCENT_CYAN or C.SUCCESS
            end
        end
    end
end)

-- ======================================================
--  SCANNER & AUTO SELL IMPLEMENTATION
-- ======================================================
local function updateHeaderStatus(statusTxt, color)
    local rangeTxt = getCurrentScopePowerText()
    topSubLbl.TextColor3 = color or C.MUTED
    topSubLbl.Text = string.format("%s • Kills: %d • %s", statusTxt, totalKills, rangeTxt)
    infoCard.Text = "Scope Range Saat Ini: " .. rangeTxt
end

local function runAutoSellByRarity()
    if getSellRarityCount() == 0 then return end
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

                    if tierKey and sellRarities[tierKey] then
                        local itemId = extractNumericIdFromFrame(child)
                        if itemId and EggActionRE and EggActionRE:IsA("RemoteEvent") then
                            pcall(function()
                                EggActionRE:FireServer("Sell", itemId)
                            end)
                        end

                        local sellBtn = child:FindFirstChild("Button2") or child:FindFirstChild("Button") or child:FindFirstChild("SELL", true)
                        if sellBtn and sellBtn:IsA("GuiButton") and sellBtn.Visible then
                            fireGuiButton(sellBtn)
                        end

                        local yesBtn = child:FindFirstChild("YES", true)
                        if yesBtn and yesBtn:IsA("GuiButton") and yesBtn.Visible then
                            fireGuiButton(yesBtn)
                        end

                        soldCount += 1
                    end
                end
            end
        end

        for _, popName in ipairs({ "SellAnimalsLimitedSell", "PetsLimitedSell" }) do
            local popGui = pgui:FindFirstChild(popName)
            if popGui and popGui:IsA("ScreenGui") and popGui.Enabled then
                local txtInfo = ""
                for _, d in ipairs(popGui:GetDescendants()) do
                    if d:IsA("TextLabel") then txtInfo = txtInfo .. " " .. d.Text:lower() end
                end
                local matchedPop = false
                for rKey in pairs(sellRarities) do
                    if txtInfo:find(rKey, 1, true) then
                        matchedPop = true
                        break
                    end
                end
                if matchedPop then
                    local confirmBtn = popGui:FindFirstChild("SELL", true)
                    if confirmBtn and confirmBtn:IsA("GuiButton") then
                        fireGuiButton(confirmBtn)
                    end
                end
            end
        end

        if soldCount > 0 then
            pushShotToast("Auto Sell Rarity", "Menjual " .. tostring(soldCount) .. " item sesuai filter", C.SUCCESS)
        end
    end)
end

local function scanLiveHerdView()
    local targets = {}
    local currentMap = {}
    local hv = Workspace:FindFirstChild("HerdView")
    if not hv then return targets end

    for _, model in ipairs(hv:GetChildren()) do
        local herdId = nil
        pcall(function() herdId = tonumber(model:GetAttribute("HerdId")) end)
        if herdId then
            local shownName, tierName, rank, stageName, incomeVal, isRealIncome = getCreatureMeta(model.Name, model)
            currentMap[herdId] = {
                name = shownName,
                tier = tierName,
                income = incomeVal,
                isRealIncome = isRealIncome,
            }
            local pos = getTargetAimPosition(model)
            local unlocked = isStageUnlocked(stageName, pos)

            table.insert(targets, {
                herdId = herdId,
                rawName = model.Name,
                name = shownName,
                tier = tierName,
                rank = rank,
                stage = stageName,
                income = incomeVal,
                isRealIncome = isRealIncome,
                unlocked = unlocked,
                pos = pos,
                instance = model,
            })
        end
    end

    local now = os.clock()
    for prevId, meta in pairs(trackedAliveMap) do
        if not currentMap[prevId] then
            local shotInfo = shotTargetIds[prevId]
            if shotInfo and (now - shotInfo.time) <= 5 then
                shotTargetIds[prevId] = nil
                totalKills += 1
                local tColor = TIER_COLORS[meta.tier:lower()] or C.SUCCESS
                local rateTag = (meta.isRealIncome and meta.income > 0) and (" • $" .. formatShortNumber(meta.income) .. "/s") or ""
                pushShotToast(
                    "Shot Berhasil! (+1 Kill)",
                    string.format("[%s] %s%s", meta.tier, meta.name, rateTag),
                    tColor
                )
            end
        end
    end

    for id, info in pairs(shotTargetIds) do
        if (now - info.time) > 6 then
            shotTargetIds[id] = nil
        end
    end

    trackedAliveMap = currentMap

    table.sort(targets, function(a, b)
        if a.unlocked ~= b.unlocked then
            return a.unlocked == true
        end
        if autoShotBestEnabled then
            if a.income ~= b.income then
                return a.income > b.income
            end
        end
        if a.rank ~= b.rank then
            return a.rank > b.rank
        end
        return a.herdId < b.herdId
    end)

    return targets
end

-- ======================================================
--  RARITY DROPDOWN, SELL RARITY & SPECIES LIST RENDERERS
-- ======================================================
local renderRarityChips
local renderSellRarityChips
local renderAnimalList

renderRarityChips = function()
    for _, c in ipairs(rarityPanel:GetChildren()) do
        if c:IsA("TextButton") then c:Destroy() end
    end

    local unlockedTiersMap = getUnlockedTiersMap()

    for tierKey in pairs(selectedTiers) do
        if not unlockedTiersMap[tierKey] then
            selectedTiers[tierKey] = nil
        end
    end

    local allSelected = (getSelectedTierCount() == 0)
    local arrow = rarityPanel.Visible and "▲" or "▼"

    if allSelected then
        rarityDropBtn.Text = "  " .. arrow .. " Rarity: All Unlocked Rarity"
    else
        local names = {}
        for _, t in ipairs(AvailableTiers) do
            if selectedTiers[t:lower()] then table.insert(names, t) end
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
        selectedTiers = {}
        renderRarityChips()
        renderAnimalList()
    end)

    for _, tierName in ipairs(AvailableTiers) do
        local key = tierName:lower()
        local isTierUnlocked = (unlockedTiersMap[key] == true)
        local isSel = isTierUnlocked and (selectedTiers[key] == true)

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
            chip.AutoButtonColor = true

            chip.MouseButton1Click:Connect(function()
                if selectedTiers[key] then
                    selectedTiers[key] = nil
                else
                    selectedTiers[key] = true
                end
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
            local lockStroke = Instance.new("UIStroke", chip)
            lockStroke.Color = C.BORDER
            lockStroke.Thickness = 0.8

            chip.MouseButton1Click:Connect(function()
                pushShotToast(
                    "Rarity Terkunci",
                    "Naikkan Power untuk membuka " .. tierName,
                    C.GOLD
                )
            end)
        end
    end

    local totalItems = #AvailableTiers + 1
    local rows = math.ceil(totalItems / 2)
    rarityPanel.Size = UDim2.new(1, 0, 0, rows * 25 + 9)
end

renderSellRarityChips = function()
    for _, c in ipairs(sellRarityPanel:GetChildren()) do
        if c:IsA("TextButton") then c:Destroy() end
    end

    local arrow = sellRarityPanel.Visible and "▲" or "▼"
    if getSellRarityCount() == 0 then
        sellRarityDropBtn.Text = "  " .. arrow .. " Sell Rarity: None Selected"
    else
        local names = {}
        for _, t in ipairs(AvailableTiers) do
            if sellRarities[t:lower()] then table.insert(names, t) end
        end
        sellRarityDropBtn.Text = "  " .. arrow .. " Sell Rarity: " .. table.concat(names, ", ")
    end

    for _, tierName in ipairs(AvailableTiers) do
        local key = tierName:lower()
        local isSel = (sellRarities[key] == true)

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
            if sellRarities[key] then
                sellRarities[key] = nil
            else
                sellRarities[key] = true
            end
            renderSellRarityChips()
        end)
    end

    local rows = math.ceil(#AvailableTiers / 2)
    sellRarityPanel.Size = UDim2.new(1, 0, 0, rows * 25 + 9)
end

renderAnimalList = function()
    for _, child in ipairs(speciesScroll:GetChildren()) do
        if child:IsA("TextButton") or child:IsA("TextLabel") then
            child:Destroy()
        end
    end

    local targets = scanLiveHerdView()
    local grouped = {}
    local uniqueList = {}

    for _, item in ipairs(targets) do
        local key = item.name:lower()
        if not grouped[key] then
            grouped[key] = {
                name = item.name,
                key = key,
                tier = item.tier,
                rank = item.rank,
                income = item.income,
                isRealIncome = item.isRealIncome,
                unlocked = item.unlocked,
                count = 0,
            }
            table.insert(uniqueList, grouped[key])
        end
        if item.unlocked then
            grouped[key].unlocked = true
        end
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
        local tierMatchesFilter = (getSelectedTierCount() == 0) or (selectedTiers[entry.tier:lower()] == true)
        local queryMatches = (query == "") or entry.key:find(query, 1, true) or entry.tier:lower():find(query, 1, true)

        if tierMatchesFilter and queryMatches then
            shown += 1
            local isSel = selectedSpecies[entry.key] ~= nil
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
                if selectedSpecies[entry.key] then
                    selectedSpecies[entry.key] = nil
                else
                    selectedSpecies[entry.key] = entry.name
                end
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

-- ======================================================
--  AUTOMATION LOOPS
-- ======================================================
local function syncAutoPowerUiState()
    if autoPowerRunning then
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
    autoPowerRunning = false
    autoPowerSessionId += 1
    syncAutoPowerUiState()
    leavePowerStation()
    renderRarityChips()
    renderAnimalList()
    if not shootRunning then
        updateHeaderStatus("Auto Power OFF", C.MUTED)
    end
end

local function runAutoPowerLoop(sessionId)
    task.spawn(function()
        if not autoPowerRunning or sessionId ~= autoPowerSessionId then return end
        teleportToPowerStation(true, sessionId)

        while autoPowerRunning and sessionId == autoPowerSessionId do
            teleportToPowerStation(false, sessionId)
            if not autoPowerRunning or sessionId ~= autoPowerSessionId then break end

            triggerPowerX2Click(sessionId)
            if not shootRunning and autoPowerRunning and sessionId == autoPowerSessionId then
                local x2State = isX2Active() and "x2 AKTIF" or "Mengisi x2..."
                updateHeaderStatus("Auto Power (" .. x2State .. ")", C.GOLD)
            end
            task.wait(CONFIG.BOOST_CLICK_DELAY)
        end
    end)
end

task.spawn(function()
    while gui and gui.Parent do
        if autoBuyGunEnabled then
            runAutoBuyBestGun()
        end
        if autoEquipGunEnabled then
            runAutoEquipBestGun()
        end
        task.wait(CONFIG.GUN_CHECK_INTERVAL)
    end
end)

task.spawn(function()
    while gui and gui.Parent do
        if autoUpgradeTikiEnabled then
            runAutoUpgradeTiki()
        end
        task.wait(CONFIG.TIKI_CHECK_INTERVAL)
    end
end)

task.spawn(function()
    while gui and gui.Parent do
        if autoSellRunning then
            runAutoSellByRarity()
        end
        task.wait(CONFIG.SELL_CHECK_INTERVAL)
    end
end)

local function pickBestUnlockedTarget()
    local targets = scanLiveHerdView()
    local lockedFound = false
    for _, item in ipairs(targets) do
        if isTargetMatched(item.name, item.tier) and item.instance and item.instance.Parent then
            if item.unlocked then
                return item, false
            else
                lockedFound = true
            end
        end
    end
    return nil, lockedFound
end

local function runAutoShootLoop()
    task.spawn(function()
        local lastUiRefresh = 0
        while shootRunning do
            if os.clock() - lastUiRefresh >= 1.2 then
                lastUiRefresh = os.clock()
                renderRarityChips()
                renderAnimalList()
            end

            getEquippedTool()

            local target, hasLockedOnly = pickBestUnlockedTarget()
            if target then
                local isNewTarget = (not currentLockedTarget) or (currentLockedTarget.herdId ~= target.herdId)
                currentLockedTarget = target

                if isNewTarget and smoothAimEnabled then
                    updateHeaderStatus(string.format("Aim [%s] %s", target.tier, target.name), C.TEXT)
                    task.wait(CONFIG.AIM_TIME)
                end

                if shootRunning and target.instance and target.instance.Parent then
                    local livePos = getTargetAimPosition(target.instance)
                    if isStageUnlocked(target.stage, livePos) then
                        if ScopeUseRE and ScopeUseRE:IsA("RemoteEvent") then
                            pcall(function() ScopeUseRE:FireServer(true) end)
                        end
                        if HerdShootRE then
                            shotTargetIds[target.herdId] = {
                                name = target.name,
                                tier = target.tier,
                                time = os.clock(),
                            }
                            pcall(function()
                                HerdShootRE:FireServer(target.herdId, true)
                            end)
                            totalShots += 1
                        end
                        if CONFIG.SEND_SHOT_FX and ShotFxRE and livePos then
                            pcall(function()
                                ShotFxRE:FireServer(livePos)
                            end)
                        end
                        local bestPrefix = autoShotBestEnabled and "Best " or ""
                        updateHeaderStatus(string.format("%sShot [%s] %s", bestPrefix, target.tier, target.name), C.SUCCESS)
                        scanLiveHerdView()
                    end
                end
                task.wait(CONFIG.SHOT_DELAY)
            else
                currentLockedTarget = nil
                if hasLockedOnly then
                    updateHeaderStatus("Lokasi Terkunci (Skip)", C.GOLD)
                else
                    updateHeaderStatus("Menunggu Spawn", C.GOLD)
                end
                task.wait(0.45)
            end
        end
        currentLockedTarget = nil
    end)
end

-- ======================================================
--  BUTTON HANDLERS
-- ======================================================
startShootBtn.MouseButton1Click:Connect(function()
    shootRunning = not shootRunning
    if shootRunning then
        totalKills = 0
        totalShots = 0
        shotTargetIds = {}
        startShootBtn.Text = "Stop Auto Shoot"
        startShootBtn.BackgroundColor3 = C.RED_BTN
        renderRarityChips()
        renderAnimalList()
        updateHeaderStatus("Running", C.SUCCESS)
        runAutoShootLoop()
    else
        currentLockedTarget = nil
        totalKills = 0
        totalShots = 0
        shotTargetIds = {}
        startShootBtn.Text = "Start Auto Shoot"
        startShootBtn.BackgroundColor3 = Color3.fromRGB(79, 70, 229)
        updateHeaderStatus("Stopped", C.MUTED)
    end
end)

bestIncomeBtn.MouseButton1Click:Connect(function()
    autoShotBestEnabled = not autoShotBestEnabled
    bestIncomeBtn.Text = "Top Income: " .. (autoShotBestEnabled and "ON" or "OFF")
    bestIncomeBtn.TextColor3 = autoShotBestEnabled and C.GOLD or C.MUTED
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
    if (now - lastPowerToggleClock) < 0.25 then
        return
    end
    lastPowerToggleClock = now

    if autoPowerRunning then
        stopAutoPowerNow()
    else
        autoPowerRunning = true
        autoPowerSessionId += 1
        syncAutoPowerUiState()
        updateHeaderStatus("Auto Power ON", C.GOLD)
        runAutoPowerLoop(autoPowerSessionId)
    end
end)

autoBuyGunBtn.MouseButton1Click:Connect(function()
    autoBuyGunEnabled = not autoBuyGunEnabled
    autoBuyGunBtn.Text = "Auto Buy Best Gun: " .. (autoBuyGunEnabled and "ON" or "OFF")
    autoBuyGunBtn.TextColor3 = autoBuyGunEnabled and C.SUCCESS or C.TEXT
    if autoBuyGunEnabled then runAutoBuyBestGun() end
end)

autoEquipGunBtn.MouseButton1Click:Connect(function()
    autoEquipGunEnabled = not autoEquipGunEnabled
    autoEquipGunBtn.Text = "Auto Equip Best Gun: " .. (autoEquipGunEnabled and "ON" or "OFF")
    autoEquipGunBtn.TextColor3 = autoEquipGunEnabled and C.SUCCESS or C.TEXT
    if autoEquipGunEnabled then runAutoEquipBestGun() end
end)

autoTikiBtn.MouseButton1Click:Connect(function()
    autoUpgradeTikiEnabled = not autoUpgradeTikiEnabled
    autoTikiBtn.Text = "Auto Upgrade Tiki: " .. (autoUpgradeTikiEnabled and "ON" or "OFF")
    autoTikiBtn.TextColor3 = autoUpgradeTikiEnabled and C.SUCCESS or C.TEXT
    if autoUpgradeTikiEnabled then runAutoUpgradeTiki() end
end)

autoSellBtn.MouseButton1Click:Connect(function()
    if not autoSellRunning and getSellRarityCount() == 0 then
        sellRarityPanel.Visible = true
        renderSellRarityChips()
        pushShotToast("Pilih Sell Rarity", "Pilih minimal 1 rarity terlebih dahulu", C.GOLD)
        return
    end
    autoSellRunning = not autoSellRunning
    autoSellBtn.Text = "Auto Sell by Rarity: " .. (autoSellRunning and "ON" or "OFF")
    autoSellBtn.TextColor3 = autoSellRunning and C.SUCCESS or C.GOLD
    if autoSellRunning then runAutoSellByRarity() end
end)

claimBonusBtn.MouseButton1Click:Connect(function()
    if FreeChestRE then pcall(function() FreeChestRE:FireServer() end) end
    if OfflineEarnRE then pcall(function() OfflineEarnRE:FireServer() end) end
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
    selectedSpecies = {}
    selectedTiers = {}
    renderRarityChips()
    renderAnimalList()
end)

renderRarityChips()
renderSellRarityChips()
renderAnimalList()

for _, tbl in ipairs({ gEnv, _G }) do
    if type(tbl) == "table" then
        tbl.ShootForPetsShutdown = function()
            shootRunning = false
            autoPowerRunning = false
            autoPowerSessionId += 1
            autoBuyGunEnabled = false
            autoEquipGunEnabled = false
            autoUpgradeTikiEnabled = false
            autoSellRunning = false
            currentLockedTarget = nil
            if aimRenderConn then pcall(function() aimRenderConn:Disconnect() end) end
            if telemetryConn then pcall(function() telemetryConn:Disconnect() end) end
            pcall(function() if gui then gui:Destroy() end end)
        end
    end
end
