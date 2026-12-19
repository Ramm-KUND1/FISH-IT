local CONFIG = {
    SHOT_DELAY = 0.3,
    AIM_TIME = 0.16,
    BOOST_CLICK_DELAY = 0.1,
    GUN_CHECK_INTERVAL = 2.0,
    TIKI_CHECK_INTERVAL = 2.5,
    SELL_CHECK_INTERVAL = 1.8,
    SEND_SHOT_FX = false,
    SHOOT_ANIM_MODE = "No Animation", -- "No Animation" atau "Animation"
    ICON_ASSET_ID = 82229065321568,
    NEXT_SPAWN_FALLBACK_SEC = 60,
    AUTO_RESCHEDULE_NEXT = true,
    AUTO_STAGE_AIM = true,
    STAGE_AIM_MARGIN = 1.05,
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

local GUI_NAME = "ShootForPetsSidebarHubUI"

for _, tbl in ipairs({ gEnv, _G }) do
    if type(tbl) == "table" and type(tbl.ShootForPetsShutdown) == "function" then
        pcall(tbl.ShootForPetsShutdown)
        tbl.ShootForPetsShutdown = nil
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
        for _, name in ipairs({ GUI_NAME, "ShootForPetsHubUI", "UniversalMapProbeUI" }) do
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
    return "0"
end

local function formatCountdownSec(sec)
    local s = math.max(0, tonumber(sec) or 0)
    if s >= 60 then
        local mins = math.floor(s / 60)
        local rem = s - (mins * 60)
        return string.format("%02d:%04.1f", mins, rem)
    end
    return string.format("%.1fs", s)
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

local function normalizeTierKey(tierName)
    if type(tierName) ~= "string" then return "" end
    return (tierName:lower():match("^%s*(.-)%s*$") or "")
end

local TIER_RANK = {
    ["common"] = 1,
    ["uncommon"] = 2,
    ["rare"] = 3,
    ["epic"] = 4,
    ["legendary"] = 5,
    ["mythic"] = 6,
    ["mythical"] = 6,
    ["humanoid"] = 7,
    ["secret"] = 8,
    ["ancient"] = 9,
    ["divine"] = 10,
    ["godly"] = 10,
    ["ethereal"] = 11,
    ["cosmic"] = 12,
    ["eternal"] = 13,
    ["infinite"] = 14,
    ["infinity"] = 14,
    ["mystery"] = 15,
    ["scaled"] = 16,
    ["event"] = 17,
}

local KNOWN_NON_ABOVE_SECRET = {
    ["common"] = true,
    ["uncommon"] = true,
    ["rare"] = true,
    ["epic"] = true,
    ["legendary"] = true,
    ["mythic"] = true,
    ["mythical"] = true,
    ["humanoid"] = true,
    ["secret"] = true,
    ["unknown"] = true,
}

local SECRET_RANK = 8
local nextDynamicAboveRank = 20

local function getTierRank(tierName)
    local low = normalizeTierKey(tierName)
    if low == "" then return 0 end
    if TIER_RANK[low] then
        return TIER_RANK[low]
    end
    if KNOWN_NON_ABOVE_SECRET[low] then
        return 0
    end
    nextDynamicAboveRank += 1
    TIER_RANK[low] = nextDynamicAboveRank
    return nextDynamicAboveRank
end

local function isAboveSecret(tierName, rankNum)
    local r = tonumber(rankNum) or 0
    if r == 0 and tierName and tostring(tierName) ~= "" then
        r = getTierRank(tostring(tierName))
    end
    return r > SECRET_RANK
end

local CreatureDB = {}
local CreatureEntries = {}
local AvailableTiers = {}
local OrderedStages = {}
local StageOrderIndex = {}
local StageRangeMap = {}
local StageCreaturesMap = {}
local AnimalIndexSectionMap = {}
local TotalIndexableAnimals = 0
local ScopeReachMod = nil
local GunShopMod = nil
local PetsMod = nil
local AnimalIndexMod = nil
local IconsMod = nil
local InventoryMod = nil
local EggsMod = nil
local GunCatalog = {}

local sharedFolder = ReplicatedStorage and ReplicatedStorage:FindFirstChild("Shared")
if sharedFolder then
    ScopeReachMod = safeRequire(sharedFolder:FindFirstChild("ScopeReach"))
    GunShopMod = safeRequire(sharedFolder:FindFirstChild("GunShop"))
    PetsMod = safeRequire(sharedFolder:FindFirstChild("Pets"))
    AnimalIndexMod = safeRequire(sharedFolder:FindFirstChild("AnimalIndex"))
    EggsMod = safeRequire(sharedFolder:FindFirstChild("Eggs"))
end

-- Auto-sync TIER_RANK & SECRET_RANK dari Eggs.TierRank resmi game
if EggsMod and type(EggsMod.TierRank) == "table" then
    for tName, rVal in pairs(EggsMod.TierRank) do
        local key = normalizeTierKey(tName)
        local rankNum = tonumber(rVal)
        if key ~= "" and rankNum then
            TIER_RANK[key] = rankNum
        end
    end
    if TIER_RANK["secret"] then
        SECRET_RANK = TIER_RANK["secret"]
    end
end

do
    local ps = lp and lp:FindFirstChild("PlayerScripts")
    local client = ps and ps:FindFirstChild("Client")
    if client then
        IconsMod = safeRequire(client:FindFirstChild("Icons"))
        InventoryMod = safeRequire(client:FindFirstChild("Inventory"))
    end
end

local indexedSet = {}
local indexedCount = 0
local INDEX_ATTR_NAME = "UnlockedAnimals"
if AnimalIndexMod and type(AnimalIndexMod.Attribute) == "string" and AnimalIndexMod.Attribute ~= "" then
    INDEX_ATTR_NAME = AnimalIndexMod.Attribute
end

local function refreshIndexedAnimalsCache()
    local nextSet = {}
    local count = 0

    local rawStr = ""
    pcall(function()
        rawStr = tostring(lp:GetAttribute(INDEX_ATTR_NAME) or lp:GetAttribute("UnlockedAnimals") or "")
    end)

    for token in rawStr:gmatch("[^,;|]+") do
        local clean = token:match("^%s*(.-)%s*$")
        if clean and clean ~= "" then
            local low = clean:lower()
            if not nextSet[low] then
                nextSet[low] = true
                count += 1
            end
            local info = CreatureDB[low]
            if info then
                if info.name and not nextSet[info.name:lower()] then
                    nextSet[info.name:lower()] = true
                end
                if info.shown and not nextSet[info.shown:lower()] then
                    nextSet[info.shown:lower()] = true
                end
            end
        end
    end

    if AnimalIndexMod and type(AnimalIndexMod.unlocked) == "function" then
        local okU, resU = pcall(function() return AnimalIndexMod.unlocked(lp) end)
        if okU and type(resU) == "table" then
            for k, v in pairs(resU) do
                local nameKey = nil
                if type(k) == "string" and v == true then
                    nameKey = k
                elseif type(v) == "string" then
                    nameKey = v
                end
                if nameKey and nameKey ~= "" then
                    local low = nameKey:lower()
                    if not nextSet[low] then
                        nextSet[low] = true
                        count += 1
                    end
                    local info = CreatureDB[low]
                    if info then
                        if info.name then nextSet[info.name:lower()] = true end
                        if info.shown then nextSet[info.shown:lower()] = true end
                    end
                end
            end
        end
    end

    indexedSet = nextSet
    indexedCount = count
    return indexedCount
end

local function isAnimalAlreadyIndexed(rawName, shownName)
    if rawName and rawName ~= "" and indexedSet[tostring(rawName):lower()] then
        return true
    end
    if shownName and shownName ~= "" and indexedSet[tostring(shownName):lower()] then
        return true
    end
    return false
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

local function getCreatureDetailFromModule(rawName)
    if not sharedFolder or not rawName or rawName == "" then return nil end
    local creatures = sharedFolder:FindFirstChild("Creatures")
    local dataFolder = creatures and creatures:FindFirstChild("Data")
    local mod = dataFolder and dataFolder:FindFirstChild(rawName)
    return safeRequire(mod)
end

local function registerStageName(stageRaw, stageRangeVal)
    local clean = tostring(stageRaw or ""):match("^%s*(.-)%s*$")
    if clean == "" then return nil end
    local low = clean:lower()
    if not StageOrderIndex[low] then
        table.insert(OrderedStages, clean)
        StageOrderIndex[low] = #OrderedStages
        StageCreaturesMap[low] = {}
    end
    if stageRangeVal ~= nil and tonumber(stageRangeVal) then
        StageRangeMap[low] = tonumber(stageRangeVal)
    elseif not StageRangeMap[low] then
        StageRangeMap[low] = 0
    end
    return clean
end

local function buildCreatureDatabase()
    OrderedStages = {}
    StageOrderIndex = {}
    StageRangeMap = {}
    StageCreaturesMap = {}
    AnimalIndexSectionMap = {}
    TotalIndexableAnimals = 0

    local canonicalRangeByName = {
        ["farm"] = 0,
        ["forest"] = 25,
        ["savanna"] = 750,
        ["jungle"] = 3000,
        ["desert"] = 15000,
        ["snow"] = 50000,
        ["swamp"] = 200000,
        ["ocean"] = 750000,
        ["deep sea"] = 2500000,
        ["dino"] = 10000000,
        ["circus"] = 40000000,
        ["spooky"] = 200000000,
        ["volcano"] = 750000000,
        ["sakura"] = 3000000000,
        ["robot city"] = 15000000000,
        ["kingdom"] = 75000000000,
        ["myth"] = 300000000000,
        ["alien planet"] = 2000000000000,
        ["subzero"] = 2000000000000,
    }

    local officialStages = nil
    if AnimalIndexMod and type(AnimalIndexMod.stages) == "function" then
        local okS, resS = pcall(function() return AnimalIndexMod.stages() end)
        if okS and type(resS) == "table" and #resS > 0 then
            officialStages = resS
        end
    end

    if officialStages then
        local sortedOfficial = {}
        for _, stObj in ipairs(officialStages) do
            if type(stObj) == "table" and stObj.Name then
                table.insert(sortedOfficial, stObj)
            end
        end
        table.sort(sortedOfficial, function(a, b)
            return (tonumber(a.Order) or 999) < (tonumber(b.Order) or 999)
        end)

        for _, stObj in ipairs(sortedOfficial) do
            local stName = tostring(stObj.Name)
            local stLow = stName:lower()
            local ordNum = tonumber(stObj.Order) or 0
            local rngVal = canonicalRangeByName[stLow]
            if ScopeReachMod and type(ScopeReachMod.StageRange) == "table" and ordNum >= 1 and ordNum <= 18 then
                local rRaw = ScopeReachMod.StageRange[ordNum] or ScopeReachMod.StageRange[tostring(ordNum)]
                if tonumber(rRaw) then rngVal = tonumber(rRaw) end
            end

            if stLow ~= "event" then
                registerStageName(stName, rngVal)
            end

            if type(stObj.Animals) == "table" then
                for _, aItem in ipairs(stObj.Animals) do
                    if type(aItem) == "table" and aItem.name then
                        local rawA = tostring(aItem.name)
                        local shownA = tostring(aItem.shown or rawA)
                        AnimalIndexSectionMap[rawA:lower()] = stName
                        AnimalIndexSectionMap[shownA:lower()] = stName
                        if stLow ~= "event" then
                            TotalIndexableAnimals += 1
                        end
                    end
                end
            end
        end
    else
        local fallbackStageList = {
            "Farm", "Forest", "Savanna", "Jungle", "Desert", "Snow",
            "Swamp", "Ocean", "Deep Sea", "Dino", "Circus", "Spooky",
            "Volcano", "Sakura", "Robot City", "Kingdom", "Myth", "Alien Planet",
            "Subzero"
        }
        for _, stName in ipairs(fallbackStageList) do
            registerStageName(stName, canonicalRangeByName[stName:lower()] or 0)
        end
    end

    local seenTier = {}
    if sharedFolder then
        local creatures = sharedFolder:FindFirstChild("Creatures")
        local dataFolder = creatures and creatures:FindFirstChild("Data")
        local list = safeRequire(dataFolder and dataFolder:FindFirstChild("Index"))
        if type(list) == "table" then
            local indexedEntries = {}
            for idx, entry in pairs(list) do
                if type(entry) == "table" and entry.name then
                    table.insert(indexedEntries, { idxNum = tonumber(idx) or 0, entry = entry })
                end
            end
            table.sort(indexedEntries, function(a, b)
                return a.idxNum < b.idxNum
            end)

            for _, itemObj in ipairs(indexedEntries) do
                local idxNum = itemObj.idxNum
                local entry = itemObj.entry
                local rawName = tostring(entry.name)
                local detail = getCreatureDetailFromModule(rawName)
                local shownName = tostring(entry.shown or (detail and detail.shown) or rawName)
                local tierName = tostring(entry.tier or "Common")
                local physicalStage = tostring(entry.stage or (detail and detail.stage) or "")
                local indexSection = AnimalIndexSectionMap[rawName:lower()] or AnimalIndexSectionMap[shownName:lower()] or physicalStage
                local studVal = tonumber(detail and detail.stud)
                local rank = getTierRank(tierName)
                if rank == 0 then
                    rank = (idxNum > 0 and math.floor(idxNum / 5) + 1 or 1)
                end
                local sortScore = (rank * 1000) + (studVal and (studVal * 100) or 0) + idxNum

                local info = {
                    name = rawName,
                    shown = shownName,
                    tier = tierName,
                    rank = rank,
                    stage = physicalStage,
                    indexSection = indexSection,
                    stud = studVal,
                    income = sortScore,
                    hasRealIncome = false,
                    indexOrder = idxNum,
                }
                CreatureDB[rawName:lower()] = info
                CreatureDB[shownName:lower()] = info
                table.insert(CreatureEntries, info)

                local secKey = tostring(indexSection or ""):lower()
                if secKey ~= "" and StageCreaturesMap[secKey] then
                    local existsInStage = false
                    for _, existing in ipairs(StageCreaturesMap[secKey]) do
                        if existing.name:lower() == rawName:lower() then
                            existsInStage = true
                            break
                        end
                    end
                    if not existsInStage then
                        table.insert(StageCreaturesMap[secKey], info)
                    end
                end

                local tKey = normalizeTierKey(tierName)
                if tKey ~= "" and not seenTier[tKey] then
                    seenTier[tKey] = true
                    table.insert(AvailableTiers, tierName)
                end
            end
        end
    end

    if TotalIndexableAnimals <= 0 then
        TotalIndexableAnimals = #CreatureEntries
    end

    local defaultTiers = {
        "Common", "Uncommon", "Rare", "Epic", "Legendary",
        "Mythic", "Humanoid", "Secret", "Ancient", "Divine", "Ethereal",
        "Cosmic", "Eternal", "Infinite", "Infinity", "Mystery", "Scaled"
    }
    for _, tName in ipairs(defaultTiers) do
        local tKey = normalizeTierKey(tName)
        if tKey ~= "" and not seenTier[tKey] then
            seenTier[tKey] = true
            table.insert(AvailableTiers, tName)
        end
    end

    table.sort(AvailableTiers, function(a, b)
        local ra = getTierRank(a)
        local rb = getTierRank(b)
        if ra == 0 then ra = 50 end
        if rb == 0 then rb = 50 end
        if ra ~= rb then return ra < rb end
        return a < b
    end)
end

buildCreatureDatabase()
refreshIndexedAnimalsCache()

local function getStageProgressStats(stageName)
    local clean = tostring(stageName or ""):match("^%s*(.-)%s*$")
    if clean == "" then return 0, 0, true end
    local sKey = clean:lower()
    local list = StageCreaturesMap[sKey]
    if not list or #list == 0 then
        return 0, 0, true
    end

    local done = 0
    local total = #list
    for _, cInfo in ipairs(list) do
        if isAnimalAlreadyIndexed(cInfo.name, cInfo.shown) then
            done += 1
        end
    end

    local modComplete = false
    if AnimalIndexMod and type(AnimalIndexMod.complete) == "function" then
        local okC, resC = pcall(function() return AnimalIndexMod.complete(lp, clean) end)
        if okC and resC == true then
            modComplete = true
        end
    end

    return done, total, (done >= total or modComplete)
end

local function formatStudSizeLabel(studNum)
    local n = tonumber(studNum)
    if not n then return "Normal" end
    if n >= 0.45 then return "Raksasa" end
    if n >= 0.30 then return "Sangat Besar" end
    if n >= 0.20 then return "Besar" end
    return "Normal"
end

local function getCreatureMeta(modelName, modelInstance)
    local key = tostring(modelName or ""):lower()
    local info = CreatureDB[key]

    local studAttr = nil
    local variantText = "Normal"
    if modelInstance then
        pcall(function()
            studAttr = tonumber(modelInstance:GetAttribute("Stud"))
            for attrK, attrV in pairs(modelInstance:GetAttributes()) do
                local lk = tostring(attrK):lower()
                if (lk:find("mut") or lk:find("var") or lk:find("trait")) and attrV ~= nil and tostring(attrV) ~= "" then
                    variantText = tostring(attrV)
                    break
                end
            end
        end)
    end

    local sizeNum = studAttr or (info and info.stud)
    local sizeText = formatStudSizeLabel(sizeNum)

    if info then
        return info.shown, info.tier, info.rank, info.stage, info.income, info.hasRealIncome, sizeText, variantText
    end

    return tostring(modelName), "Unknown", 0, "", 0, false, sizeText, variantText
end

local function isStageUnlocked(stageName, targetPos)
    if stageName and stageName ~= "" and ScopeReachMod and type(ScopeReachMod.isOpen) == "function" then
        local ok, opened = pcall(function() return ScopeReachMod.isOpen(stageName) end)
        if ok and type(opened) == "boolean" then return opened end
    end

    local reachWall = Workspace:FindFirstChild("ReachWall")
    if reachWall and reachWall:IsA("BasePart") and targetPos then
        if targetPos.Z > (reachWall.Position.Z + 2) then return false end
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
                unlockedTiers[normalizeTierKey(info.tier)] = true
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
                    unlockedTiers[normalizeTierKey(tierName)] = true
                end
            end
        end
    end

    if not hasDbStage and next(unlockedTiers) == nil then
        for _, t in ipairs(AvailableTiers) do unlockedTiers[normalizeTierKey(t)] = true end
    end

    return unlockedTiers
end

local RE = {}
do
    local Remotes = ReplicatedStorage and ReplicatedStorage:FindFirstChild("Remotes")
    for key, remName in pairs({
        HerdShoot = "HerdShoot", ShotFx = "ShotFx", ScopeUse = "ScopeUse",
        AfkBoost = "AfkBoost", AfkLeave = "AfkLeave", AfkUpgrade = "AfkUpgrade",
        FarmUpgrade = "FarmUpgrade", GunShopBuy = "GunShopBuy", GunShopEquip = "GunShopEquip",
        EggAction = "EggAction", HerdSpawn = "HerdSpawn", SpawnAnnounce = "SpawnAnnounce",
    }) do
        local found = Remotes and Remotes:FindFirstChild(remName)
        if not found and ReplicatedStorage then
            pcall(function() found = ReplicatedStorage:FindFirstChild(remName, true) end)
        end
        RE[key] = found
    end
end

local selectedTiers = {}
local selectedSpecies = {}
local sellRarities = {}
local autoSellMode = "Rarity"
local autoSellRunning = false
local sellCycleBusy = false

local shootRunning = false
local shootSessionId = 0
local autoFullIndexRunning = false
local fullIndexSessionId = 0
local currentIndexStageName = OrderedStages[1] or "Farm"
local currentIndexStageNum = 1
local currentIndexStageStatus = "Menunggu"
local currentAppliedAimLabel = "-"
local lastAppliedStageAimKey = ""
local lastAppliedRatio = -1

local autoPowerRunning = false
local autoPowerSessionId = 0
local lastPowerToggleClock = 0

local autoBuyGunEnabled = false
local autoEquipGunEnabled = false
local autoUpgradeTikiEnabled = false

local notifyEnabled = true
local isShuttingDown = false

local currentLockedTarget = nil
local totalShots = 0
local totalKills = 0
local trackedAliveMap = {}
local shotTargetIds = {}
local connections = {}

local function trackConn(conn)
    if conn then table.insert(connections, conn) end
    return conn
end

local function isNoAnimationShoot()
    return tostring(CONFIG.SHOOT_ANIM_MODE or "No Animation") ~= "Animation"
end

-- ======================================================
--  AUTO AIM SESUAI STAGE (SINGLE RATIO VIA SCOPEUSE)
-- ======================================================
local function getPlayerMaxScopePoints()
    local pts = tonumber(lp and lp:GetAttribute("ScopePoints"))
    if pts and pts > 0 then return pts end
    return 10869877194
end

local function computeStageTargetAim(stageIdx, stageName)
    local maxPts = getPlayerMaxScopePoints()
    local sKey = tostring(stageName or ""):lower()

    if sKey == "mystery" or sKey == "scaled" then
        local fullAim = math.max(1, math.floor(maxPts))
        return fullAim, 1
    end

    local curRange = tonumber(StageRangeMap[sKey]) or 0
    local nextRange = nil

    for i = (stageIdx or 1) + 1, #OrderedStages do
        local nxtName = OrderedStages[i]
        local nxtRange = tonumber(StageRangeMap[nxtName:lower()])
        if nxtRange and nxtRange > curRange then
            nextRange = nxtRange
            break
        end
    end

    local targetAim = 0
    if curRange <= 0 then
        targetAim = nextRange and math.max(1, math.floor(nextRange * 0.25)) or 10
    else
        targetAim = math.floor(curRange * (CONFIG.STAGE_AIM_MARGIN or 1.05))
        if nextRange and nextRange > curRange then
            local capBelowNext = math.max(curRange, math.floor(nextRange * 0.85))
            if targetAim > capBelowNext then
                targetAim = capBelowNext
            end
        end
    end

    targetAim = math.clamp(targetAim, 1, math.max(1, math.floor(maxPts)))
    local ratio = math.clamp(targetAim / math.max(1, maxPts), 0, 1)
    return targetAim, ratio
end

local function applyAimForStage(stageIdx, stageName, forceApply)
    if not CONFIG.AUTO_STAGE_AIM then return end
    local targetAim, ratio = computeStageTargetAim(stageIdx, stageName)
    local aimKey = tostring(stageIdx) .. ":" .. tostring(stageName) .. ":" .. tostring(autoFullIndexRunning)
    local ratioChanged = math.abs(ratio - lastAppliedRatio) > 0.0001
    if not forceApply and lastAppliedStageAimKey == aimKey and not ratioChanged then
        return
    end

    lastAppliedStageAimKey = aimKey
    lastAppliedRatio = ratio
    currentAppliedAimLabel = formatShortNumber(targetAim) .. " (" .. string.format("%.2f%%", ratio * 100) .. ")"

    pcall(function()
        if RE.ScopeUse and RE.ScopeUse:IsA("RemoteEvent") then
            RE.ScopeUse:FireServer(ratio)
        end
    end)
end

local hookedFuncs = {}
local function hookMethodSafe(tbl, methodName, bypassWhenShooting)
    if type(tbl) ~= "table" or type(tbl[methodName]) ~= "function" then return end
    local orig = tbl[methodName]
    if hookedFuncs[orig] then return end

    local replacement = function(...)
        if not isShuttingDown and (shootRunning or autoFullIndexRunning) and isNoAnimationShoot() and bypassWhenShooting() then
            return
        end
        return orig(...)
    end

    local hooked = false
    if type(hookfunction) == "function" then
        pcall(function()
            hookfunction(orig, replacement)
            hooked = true
        end)
    end
    if not hooked then
        pcall(function()
            tbl[methodName] = replacement
            hooked = true
        end)
    end

    if hooked then
        hookedFuncs[orig] = true
    end
end

do
    local ps = lp:FindFirstChild("PlayerScripts")
    local clientFolder = ps and ps:FindFirstChild("Client")
    if clientFolder then
        local screenFadeMod = safeRequire(clientFolder:FindFirstChild("ScreenFade"))
        local shotCutsceneMod = safeRequire(clientFolder:FindFirstChild("ShotCutscene"))
        local scopeMod = safeRequire(clientFolder:FindFirstChild("Scope"))

        if screenFadeMod then
            hookMethodSafe(screenFadeMod, "toBlack", function() return true end)
            hookMethodSafe(screenFadeMod, "clear", function() return true end)
        end
        if shotCutsceneMod then
            hookMethodSafe(shotCutsceneMod, "intro", function() return true end)
        end
        if scopeMod then
            hookMethodSafe(scopeMod, "enter", function() return true end)
        end
    end
end

local function emitShotFxIfNeeded(livePos)
    if not livePos then return end
    if not (CONFIG.SEND_SHOT_FX or not isNoAnimationShoot()) then return end
    if RE.ShotFx and RE.ShotFx:IsA("RemoteEvent") then
        pcall(function() RE.ShotFx:FireServer(livePos) end)
    end
end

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
        if cnt > 0 then return (sum / cnt) + Vector3.new(0, 2.5, 0) end
    end
    local tbl = station:FindFirstChild("Table")
    local anchor = tbl and tbl:FindFirstChild("Anchor")
    if anchor and anchor:IsA("BasePart") then
        return anchor.Position + Vector3.new(0, 3.5, 0)
    end
    return nil
end

local function teleportToPowerStation(forceTp, sessionId)
    if isShuttingDown or not autoPowerRunning or sessionId ~= autoPowerSessionId then return false end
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
        if isShuttingDown or not autoPowerRunning or sessionId ~= autoPowerSessionId then return false end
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
    if isShuttingDown or not autoPowerRunning or sessionId ~= autoPowerSessionId then return end
    if RE.AfkBoost and RE.AfkBoost:IsA("RemoteEvent") then
        pcall(function() RE.AfkBoost:FireServer() end)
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
    if RE.AfkLeave and RE.AfkLeave:IsA("RemoteEvent") then
        pcall(function() RE.AfkLeave:FireServer() end)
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
        local body = gs and gs:FindFirstChild("Body")
        local container = body and body:FindFirstChild("Container")
        local content = container and container:FindFirstChild("Content")
        local gunsFolder = content and content:FindFirstChild("Guns")
        local card = gunsFolder and gunsFolder:FindFirstChild(gunName)
        local buyBtn = card and card:FindFirstChild("Buy")
        local face = buyBtn and buyBtn:FindFirstChild("Face")
        local caption = face and face:FindFirstChild("Caption")
        if caption and caption:IsA("TextLabel") then state = caption.Text:upper() end
    end)
    return state
end

local function runAutoBuyBestGun()
    pcall(function()
        if not (RE.GunShopBuy and RE.GunShopBuy:IsA("RemoteEvent")) then return end
        local bp = lp:FindFirstChild("Backpack")
        for i = #GunCatalog, 1, -1 do
            local gun = GunCatalog[i]
            local cap = getGunCaptionState(gun.name)
            local owned = (cap == "EQUIP" or cap == "EQUIPPED")
                or (bp and bp:FindFirstChild(gun.name) ~= nil)
                or (lp.Character and lp.Character:FindFirstChild(gun.name) ~= nil)

            if owned then return end
            pcall(function() RE.GunShopBuy:FireServer(gun.id) end)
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
                if hum then pcall(function() hum:EquipTool(bpTool) end) end
                if RE.GunShopEquip and RE.GunShopEquip:IsA("RemoteEvent") then
                    pcall(function() RE.GunShopEquip:FireServer(gun.id) end)
                end
                return
            end

            if cap == "EQUIP" and RE.GunShopEquip and RE.GunShopEquip:IsA("RemoteEvent") then
                pcall(function() RE.GunShopEquip:FireServer(gun.id) end)
                return
            end
        end
    end)
end

local function runAutoUpgradeTiki()
    pcall(function()
        if RE.AfkUpgrade and RE.AfkUpgrade:IsA("RemoteEvent") then
            pcall(function() RE.AfkUpgrade:FireServer() end)
        end
        if RE.FarmUpgrade and RE.FarmUpgrade:IsA("RemoteEvent") then
            pcall(function() RE.FarmUpgrade:FireServer() end)
        end

        local upPopup = pgui:FindFirstChild("UpgradePopup")
        if upPopup and upPopup:IsA("ScreenGui") and upPopup.Enabled then
            local buyBtn = upPopup:FindFirstChild("Buy", true)
            if buyBtn and buyBtn:IsA("GuiButton") then fireGuiButton(buyBtn) end
        end
    end)
end

local function getSellRarityCount()
    local c = 0
    for _ in pairs(sellRarities) do c += 1 end
    return c
end

local function resolvePetRarity(pet)
    if type(pet) ~= "table" then return nil end
    local cleanName = tostring(pet.Animal or "")
    if cleanName == "" then return nil end

    if EggsMod and type(EggsMod.tierOf) == "function" then
        local okT, tVal = pcall(function() return EggsMod.tierOf(cleanName) end)
        if okT and type(tVal) == "string" and tVal ~= "" then
            return normalizeTierKey(tVal)
        end
    end

    local dbInfo = CreatureDB[cleanName:lower()]
    if dbInfo and dbInfo.tier and dbInfo.tier ~= "" then
        return normalizeTierKey(dbInfo.tier)
    end

    return nil
end

local function isSellPetEquipped(pet)
    if type(pet) ~= "table" then return false end
    if pet.Equipped == true then return true end

    local eqList = InventoryMod and type(InventoryMod.state) == "table" and InventoryMod.state.Equipped
    if type(eqList) == "table" and pet.Id ~= nil then
        for k, v in pairs(eqList) do
            if (k == pet.Id or tostring(k) == tostring(pet.Id)) and v == true then
                return true
            end
            if v == pet.Id or tostring(v) == tostring(pet.Id) then
                return true
            end
        end
    end
    return false
end

local function isSellPetLimited(pet)
    if type(pet) ~= "table" then return false end
    if pet.Limited == true then return true end

    local animalName = tostring(pet.Animal or "")
    if PetsMod and type(PetsMod.limited) == "function" and animalName ~= "" then
        local okL, isLim = pcall(function()
            return PetsMod.limited({ animal = animalName, boost = pet.Boost })
        end)
        if okL and isLim == true then return true end
    end

    local tierKey = resolvePetRarity(pet)
    if tierKey == "scaled" or tierKey == "event" then
        return true
    end
    return false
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
        if cnt and cnt:IsA("TextLabel") and cnt.Text ~= "" then val = cnt.Text end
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
        tierOk = (selectedTiers[normalizeTierKey(tierName)] == true)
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
    BG_LOCKED = Color3.fromRGB(14, 19, 34),
    BG_INPUT = Color3.fromRGB(14, 20, 36),
    ACCENT_CYAN = Color3.fromRGB(56, 189, 248),
    TEXT = Color3.fromRGB(255, 255, 255),
    MUTED = Color3.fromRGB(226, 232, 240),
    LOCKED_TXT = Color3.fromRGB(110, 122, 145),
    BORDER = Color3.fromRGB(30, 41, 68),
    ACTIVE_GREEN = Color3.fromRGB(22, 163, 74),
    SUCCESS = Color3.fromRGB(74, 222, 128),
    TRACK_OFF = Color3.fromRGB(255, 255, 255),
    TRACK_ON = Color3.fromRGB(22, 163, 74),
    KNOB_OFF = Color3.fromRGB(15, 23, 42),
    KNOB_ON = Color3.fromRGB(255, 255, 255),
}

local TIER_COLORS = {
    ["common"] = Color3.fromRGB(226, 232, 240),
    ["uncommon"] = Color3.fromRGB(74, 222, 128),
    ["rare"] = Color3.fromRGB(56, 189, 248),
    ["epic"] = Color3.fromRGB(192, 132, 252),
    ["legendary"] = Color3.fromRGB(250, 204, 21),
    ["mythic"] = Color3.fromRGB(248, 113, 113),
    ["humanoid"] = Color3.fromRGB(244, 162, 97),
    ["ancient"] = Color3.fromRGB(251, 191, 36),
    ["divine"] = Color3.fromRGB(125, 211, 252),
    ["secret"] = Color3.fromRGB(244, 114, 182),
    ["mystery"] = Color3.fromRGB(251, 146, 60),
    ["cosmic"] = Color3.fromRGB(167, 139, 250),
    ["eternal"] = Color3.fromRGB(52, 211, 153),
    ["ethereal"] = Color3.fromRGB(103, 232, 249),
    ["infinity"] = Color3.fromRGB(253, 224, 71),
    ["infinite"] = Color3.fromRGB(125, 211, 252),
    ["scaled"] = Color3.fromRGB(251, 113, 133),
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
    warn("[RAMHub] gagal memasang GUI ke parent mana pun")
end

local toastHost
do
    toastHost = Instance.new("Frame")
    toastHost.Name = "ToastHost"
    toastHost.Size = UDim2.fromOffset(226, 216)
    toastHost.Position = UDim2.new(1, -238, 0, 56)
    toastHost.BackgroundTransparency = 1
    toastHost.ZIndex = 9500
    toastHost.Parent = gui

    local toastLayout = Instance.new("UIListLayout")
    toastLayout.Padding = UDim.new(0, 6)
    toastLayout.SortOrder = Enum.SortOrder.LayoutOrder
    toastLayout.VerticalAlignment = Enum.VerticalAlignment.Top
    toastLayout.Parent = toastHost
end

local function findCreatureIconEntry(animalName)
    if not IconsMod or type(IconsMod.Creatures) ~= "table" then return nil end
    local raw = tostring(animalName or "")
    if raw == "" then return nil end
    if type(IconsMod.Creatures[raw]) == "table" then
        return IconsMod.Creatures[raw]
    end
    local low = raw:lower()
    for k, v in pairs(IconsMod.Creatures) do
        if type(k) == "string" and k:lower() == low and type(v) == "table" then
            return v
        end
    end
    return nil
end

local toastSeq = 0
local function pushShotToast(titleText, subText, accentColor, metaInfo)
    if isShuttingDown or not notifyEnabled or not toastHost or not toastHost.Parent then return end
    toastSeq += 1

    local existing = {}
    for _, ch in ipairs(toastHost:GetChildren()) do
        if ch:IsA("Frame") then table.insert(existing, ch) end
    end
    while #existing >= 2 do
        local oldest = table.remove(existing, 1)
        pcall(function() oldest:Destroy() end)
    end

    metaInfo = metaInfo or {}
    local hasAnimal = (metaInfo.animalName ~= nil and tostring(metaInfo.animalName) ~= "")
    local cardH = hasAnimal and 68 or 40
    local borderCol = accentColor or C.SUCCESS

    local card = Instance.new("Frame")
    card.Name = "ShotToast_" .. tostring(toastSeq)
    card.LayoutOrder = toastSeq
    card.Size = UDim2.new(1, 0, 0, cardH)
    card.BackgroundColor3 = Color3.fromRGB(24, 28, 38)
    card.BackgroundTransparency = 0.04
    card.BorderSizePixel = 0
    card.ZIndex = 9501
    card.Parent = toastHost
    addCorner(card, 9)
    addStroke(card, Color3.fromRGB(245, 196, 48), 1.4)

    if hasAnimal then
        local leftBox = Instance.new("Frame")
        leftBox.Size = UDim2.fromOffset(50, 52)
        leftBox.Position = UDim2.fromOffset(8, 8)
        leftBox.BackgroundColor3 = Color3.fromRGB(48, 52, 62)
        leftBox.BorderSizePixel = 0
        leftBox.ZIndex = 9502
        leftBox.Parent = card
        addCorner(leftBox, 7)
        addStroke(leftBox, Color3.fromRGB(15, 18, 26), 1.4)

        local animalKey = tostring(metaInfo.rawName or metaInfo.animalName or "")
        local iconEntry = findCreatureIconEntry(animalKey)
        if iconEntry and IconsMod and type(IconsMod.Sheets) == "table" then
            local sheetIdx = tonumber(iconEntry[1]) or 1
            local colIdx = tonumber(iconEntry[2]) or 0
            local rowIdx = tonumber(iconEntry[3]) or 0
            local tileSize = tonumber(IconsMod.Size) or 128

            local mutStr = tostring(metaInfo.variant or "")
            local hasMut = (mutStr ~= "" and mutStr:lower() ~= "normal")
            local normalSheet = type(IconsMod.Sheets.Normal) == "table" and IconsMod.Sheets.Normal[sheetIdx] or nil
            local finishSheet = type(IconsMod.Sheets.Finish) == "table" and IconsMod.Sheets.Finish[sheetIdx] or nil
            local chosenImg = (hasMut and finishSheet) or normalSheet

            if chosenImg then
                local imgLbl = Instance.new("ImageLabel")
                imgLbl.Name = "CreatureIcon"
                imgLbl.Size = UDim2.fromScale(1, 1)
                imgLbl.BackgroundTransparency = 1
                imgLbl.Image = tostring(chosenImg)
                imgLbl.ImageRectOffset = Vector2.new(colIdx * tileSize, rowIdx * tileSize)
                imgLbl.ImageRectSize = Vector2.new(tileSize, tileSize)
                imgLbl.ScaleType = Enum.ScaleType.Fit
                imgLbl.ZIndex = 9503
                imgLbl.Parent = leftBox
            end
        end

        local varStr = tostring(metaInfo.variant or "Normal")
        local rarStr = tostring(metaInfo.rarity or "Unknown")
        local varLbl = Instance.new("TextLabel")
        varLbl.Size = UDim2.new(1, -66, 0, 10)
        varLbl.Position = UDim2.fromOffset(64, 5)
        varLbl.BackgroundTransparency = 1
        varLbl.Text = string.upper(varStr) .. " • " .. rarStr
        varLbl.TextColor3 = Color3.fromRGB(185, 195, 210)
        varLbl.Font = FONT.BOLD
        varLbl.TextSize = 7
        varLbl.TextXAlignment = Enum.TextXAlignment.Left
        varLbl.TextTruncate = Enum.TextTruncate.AtEnd
        varLbl.ZIndex = 9502
        varLbl.Parent = card

        local nameLbl = Instance.new("TextLabel")
        nameLbl.Size = UDim2.new(1, -66, 0, 15)
        nameLbl.Position = UDim2.fromOffset(64, 15)
        nameLbl.BackgroundTransparency = 1
        nameLbl.Text = tostring(metaInfo.animalName)
        nameLbl.TextColor3 = C.TEXT
        nameLbl.Font = FONT.DISPLAY
        nameLbl.TextSize = 12
        nameLbl.TextXAlignment = Enum.TextXAlignment.Left
        nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
        nameLbl.ZIndex = 9502
        nameLbl.Parent = card

        local sizeStr = tostring(metaInfo.size or "Normal")
        local sizeLbl = Instance.new("TextLabel")
        sizeLbl.Size = UDim2.new(1, -66, 0, 11)
        sizeLbl.Position = UDim2.fromOffset(64, 30)
        sizeLbl.BackgroundTransparency = 1
        sizeLbl.Text = string.upper(sizeStr) .. (subText and (" • " .. tostring(subText)) or "")
        sizeLbl.TextColor3 = Color3.fromRGB(165, 175, 190)
        sizeLbl.Font = FONT.BOLD
        sizeLbl.TextSize = 8
        sizeLbl.TextXAlignment = Enum.TextXAlignment.Left
        sizeLbl.TextTruncate = Enum.TextTruncate.AtEnd
        sizeLbl.ZIndex = 9502
        sizeLbl.Parent = card

        local incStr = tostring(metaInfo.incomeText or "")
        if incStr == "" or incStr == "-" then
            incStr = tostring(titleText or "Shot Berhasil")
        end
        local incLbl = Instance.new("TextLabel")
        incLbl.Size = UDim2.new(1, -66, 0, 13)
        incLbl.Position = UDim2.fromOffset(64, 42)
        incLbl.BackgroundTransparency = 1
        incLbl.Text = incStr
        incLbl.TextColor3 = C.SUCCESS
        incLbl.Font = FONT.DISPLAY
        incLbl.TextSize = 10
        incLbl.TextXAlignment = Enum.TextXAlignment.Left
        incLbl.TextTruncate = Enum.TextTruncate.AtEnd
        incLbl.ZIndex = 9502
        incLbl.Parent = card
    else
        local bar = Instance.new("Frame")
        bar.Size = UDim2.new(0, 3, 1, -10)
        bar.Position = UDim2.fromOffset(5, 5)
        bar.BackgroundColor3 = borderCol
        bar.BorderSizePixel = 0
        bar.ZIndex = 9502
        bar.Parent = card
        addCorner(bar, 0, 1)

        local t1 = Instance.new("TextLabel")
        t1.Size = UDim2.new(1, -16, 0, 14)
        t1.Position = UDim2.fromOffset(12, 5)
        t1.BackgroundTransparency = 1
        t1.Text = tostring(titleText or "Info")
        t1.TextColor3 = borderCol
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
    end

    task.delay(2.5, function()
        pcall(function()
            if card then
                card.Visible = false
                card:Destroy()
            end
        end)
    end)
end

local icon, mainFrame
do
    icon = Instance.new("ImageButton")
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

    mainFrame = Instance.new("Frame")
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
end

local SIDE_W = 166
local sidebar, brandArea, brandTitle, brandSub, tabHolder
do
    sidebar = Instance.new("Frame")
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

    brandArea = Instance.new("Frame")
    brandArea.Size = UDim2.new(1, 0, 0, 48)
    brandArea.BackgroundTransparency = 1
    brandArea.Active = true
    brandArea.ZIndex = 103
    brandArea.Parent = sidebar

    local logoAura = Instance.new("Frame")
    logoAura.Size = UDim2.fromOffset(32, 32)
    logoAura.Position = UDim2.fromOffset(8, 8)
    logoAura.BackgroundColor3 = C.SUCCESS
    logoAura.BackgroundTransparency = 0.72
    logoAura.BorderSizePixel = 0
    logoAura.ZIndex = 103
    logoAura.Parent = brandArea
    addCorner(logoAura, 9)

    local logoBox = Instance.new("Frame")
    logoBox.Size = UDim2.fromOffset(28, 28)
    logoBox.Position = UDim2.fromOffset(10, 10)
    logoBox.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    logoBox.BorderSizePixel = 0
    logoBox.ZIndex = 104
    logoBox.Parent = brandArea
    addCorner(logoBox, 8)
    local logoStroke = addStroke(logoBox, C.SUCCESS, 1.2)

    local logoGrad = Instance.new("UIGradient")
    logoGrad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(22, 163, 74)),
        ColorSequenceKeypoint.new(0.5, Color3.fromRGB(56, 189, 248)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(74, 222, 128)),
    })
    logoGrad.Rotation = 0
    logoGrad.Parent = logoBox

    local logoLetter = Instance.new("TextLabel")
    logoLetter.Size = UDim2.fromScale(1, 1)
    logoLetter.BackgroundTransparency = 1
    logoLetter.Text = "R"
    logoLetter.TextColor3 = Color3.fromRGB(255, 255, 255)
    logoLetter.Font = FONT.DISPLAY
    logoLetter.TextSize = 15
    logoLetter.ZIndex = 105
    logoLetter.Parent = logoBox

    task.spawn(function()
        local t = 0
        while not isShuttingDown and gui and gui.Parent do
            local dt = RunService.RenderStepped:Wait()
            t += dt
            if logoGrad and logoGrad.Parent then
                logoGrad.Rotation = (logoGrad.Rotation + dt * 110) % 360
            end
            if logoLetter and logoLetter.Parent then
                logoLetter.Rotation = math.sin(t * 3.2) * 8
                local sc = 1 + (math.sin(t * 4.0) * 0.08)
                logoLetter.TextSize = math.floor(15 * sc + 0.5)
            end
            if logoAura and logoAura.Parent then
                logoAura.BackgroundTransparency = 0.65 + (math.cos(t * 3.5) * 0.2)
            end
            if logoStroke and logoStroke.Parent then
                logoStroke.Color = (math.sin(t * 2.5) >= 0) and C.SUCCESS or C.TEXT
            end
        end
    end)

    brandTitle = Instance.new("TextLabel")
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

    local brandDot = Instance.new("Frame")
    brandDot.Size = UDim2.fromOffset(5, 5)
    brandDot.Position = UDim2.fromOffset(97, 14)
    brandDot.BackgroundColor3 = C.SUCCESS
    brandDot.BorderSizePixel = 0
    brandDot.ZIndex = 105
    brandDot.Parent = brandArea
    addCorner(brandDot, 0, 1)

    brandSub = Instance.new("TextLabel")
    brandSub.Size = UDim2.new(1, -50, 0, 12)
    brandSub.Position = UDim2.fromOffset(43, 24)
    brandSub.BackgroundTransparency = 1
    brandSub.Text = "SNIPE FOR ANIMALS"
    brandSub.TextColor3 = C.MUTED
    brandSub.Font = FONT.BOLD
    brandSub.TextSize = 8
    brandSub.TextXAlignment = Enum.TextXAlignment.Left
    brandSub.ZIndex = 104
    brandSub.Parent = brandArea

    local accentVerticalBar = Instance.new("Frame")
    accentVerticalBar.Size = UDim2.new(0, 2, 0, 30)
    accentVerticalBar.Position = UDim2.new(1, -4, 0, 9)
    accentVerticalBar.BackgroundColor3 = C.ACTIVE_GREEN
    accentVerticalBar.BorderSizePixel = 0
    accentVerticalBar.ZIndex = 105
    accentVerticalBar.Parent = brandArea
    addCorner(accentVerticalBar, 0, 1)

    tabHolder = Instance.new("Frame")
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
end

local pingValLbl, fpsValLbl
local PING_BARS, FPS_BARS = 14, 14
local pingBars, fpsBars = {}, {}
do
    local perfBox = Instance.new("Frame")
    perfBox.Name = "PerfTelemetryBox"
    perfBox.Size = UDim2.new(1, -16, 0, 86)
    perfBox.Position = UDim2.fromOffset(8, 205)
    perfBox.BackgroundTransparency = 1
    perfBox.ZIndex = 103
    perfBox.Parent = sidebar

    local perfLeftBar = Instance.new("Frame")
    perfLeftBar.Size = UDim2.new(0, 2, 1, -8)
    perfLeftBar.Position = UDim2.fromOffset(0, 4)
    perfLeftBar.BackgroundColor3 = C.ACTIVE_GREEN
    perfLeftBar.BorderSizePixel = 0
    perfLeftBar.ZIndex = 104
    perfLeftBar.Parent = perfBox
    addCorner(perfLeftBar, 0, 1)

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

local topBar, topSubLbl, minBtn, contentHost
do
    local rightArea = Instance.new("Frame")
    rightArea.Name = "RightArea"
    rightArea.Size = UDim2.new(1, -SIDE_W - 1, 1, 0)
    rightArea.Position = UDim2.fromOffset(SIDE_W + 1, 0)
    rightArea.BackgroundTransparency = 1
    rightArea.ZIndex = 101
    rightArea.Parent = mainFrame

    topBar = Instance.new("Frame")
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

    topSubLbl = Instance.new("TextLabel")
    topSubLbl.Size = UDim2.new(1, -145, 1, 0)
    topSubLbl.Position = UDim2.fromOffset(12, 0)
    topSubLbl.BackgroundTransparency = 1
    topSubLbl.Active = true
    topSubLbl.Text = "Ready • Kills: 0"
    topSubLbl.TextColor3 = C.TEXT
    topSubLbl.Font = FONT.SEMI
    topSubLbl.TextSize = 9
    topSubLbl.TextXAlignment = Enum.TextXAlignment.Left
    topSubLbl.TextTruncate = Enum.TextTruncate.AtEnd
    topSubLbl.ZIndex = 103
    topSubLbl.Parent = topBar

    local onlineDot = Instance.new("Frame")
    onlineDot.Size = UDim2.fromOffset(6, 6)
    onlineDot.Position = UDim2.new(1, -124, 0.5, -3)
    onlineDot.BackgroundColor3 = C.SUCCESS
    onlineDot.BorderSizePixel = 0
    onlineDot.ZIndex = 104
    onlineDot.Parent = topBar
    addCorner(onlineDot, 0, 1)

    local onlineLbl = Instance.new("TextLabel")
    onlineLbl.Size = UDim2.fromOffset(44, 16)
    onlineLbl.Position = UDim2.new(1, -114, 0.5, -8)
    onlineLbl.BackgroundTransparency = 1
    onlineLbl.Text = "Online"
    onlineLbl.TextColor3 = C.SUCCESS
    onlineLbl.Font = FONT.BOLD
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
    addCorner(avatarBadge, 0, 1)
    addStroke(avatarBadge, C.BORDER, 1)

    local avatarIcon = Instance.new("TextLabel")
    avatarIcon.Size = UDim2.fromScale(1, 1)
    avatarIcon.BackgroundTransparency = 1
    avatarIcon.Text = "👤"
    avatarIcon.TextColor3 = C.TEXT
    avatarIcon.Font = FONT.BOLD
    avatarIcon.TextSize = 11
    avatarIcon.ZIndex = 105
    avatarIcon.Parent = avatarBadge

    minBtn = Instance.new("TextButton")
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

    contentHost = Instance.new("Frame")
    contentHost.Name = "ContentHost"
    contentHost.Size = UDim2.new(1, -18, 1, -54)
    contentHost.Position = UDim2.fromOffset(9, 49)
    contentHost.BackgroundTransparency = 1
    contentHost.ZIndex = 102
    contentHost.Parent = rightArea
end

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

    local grad = Instance.new("UIGradient")
    grad.Enabled = false
    grad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(22, 163, 74)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(74, 222, 128)),
    })
    grad.Rotation = 15
    grad.Parent = btn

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

    tabButtons[key] = { btn = btn, lbl = lbl, glyph = glyphLbl, grad = grad }
    tabPages[key] = page

    trackConn(btn.MouseButton1Click:Connect(function()
        for k, info in pairs(tabButtons) do
            local isAct = (k == key)
            info.grad.Enabled = isAct
            info.btn.BackgroundColor3 = isAct and Color3.fromRGB(255, 255, 255) or C.BG_SIDEBAR
            info.lbl.TextColor3 = isAct and C.SUCCESS or C.TEXT
            info.lbl.Font = isAct and FONT.BOLD or FONT.SEMI
            info.glyph.TextColor3 = isAct and C.SUCCESS or C.TEXT
            tabPages[k].Visible = isAct
        end
    end))

    return page
end

local pageMain = createSidebarTab("main", "Main", "⌂", 1)
local pageAuto = createSidebarTab("automation", "Automation", "⚙", 2)
local pageLiveStatus = createSidebarTab("livestatus", "Live Status", "〰", 3)
local pageMisc = createSidebarTab("misc", "Misc", "❖", 4)

local function createActionCardButton(parent, order, text, bgColor, textColor)
    local b = Instance.new("TextButton")
    b.LayoutOrder = order
    b.Size = UDim2.new(1, 0, 0, 29)
    b.BackgroundColor3 = bgColor or C.BG_CARD
    b.Text = text
    b.TextColor3 = textColor or C.TEXT
    b.Font = FONT.BOLD
    b.TextSize = 10
    b.AutoButtonColor = true
    b.ZIndex = 104
    b.Parent = parent
    addCorner(b, 7)
    addStroke(b, C.BORDER, 1)
    return b
end

local function createPillToggleRow(parent, order, labelText, opts)
    opts = opts or {}
    local rowH = opts.height or 29
    local titleSize = opts.textSize or 10

    local row = Instance.new("TextButton")
    row.LayoutOrder = order
    row.Size = opts.size or UDim2.new(1, 0, 0, rowH)
    row.Position = opts.position or UDim2.fromOffset(0, 0)
    row.BackgroundColor3 = C.BG_CARD
    row.Text = ""
    row.AutoButtonColor = true
    row.ZIndex = 104
    row.Parent = parent
    addCorner(row, 7)
    local rowStroke = addStroke(row, C.TEXT, 1)

    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, -48, 1, 0)
    lbl.Position = UDim2.fromOffset(10, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = labelText
    lbl.TextColor3 = C.TEXT
    lbl.Font = FONT.BOLD
    lbl.TextSize = titleSize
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
        local targetTrackColor = isOn and C.TRACK_ON or C.TRACK_OFF
        local targetKnobPos = isOn and UDim2.fromOffset(18, 2) or UDim2.fromOffset(2, 2)
        local targetKnobColor = isOn and C.KNOB_ON or C.KNOB_OFF
        local targetColor = isOn and C.SUCCESS or C.TEXT

        TweenService:Create(track, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
            BackgroundColor3 = targetTrackColor,
        }):Play()
        TweenService:Create(knob, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
            Position = targetKnobPos,
            BackgroundColor3 = targetKnobColor,
        }):Play()
        trackStroke.Color = targetColor
        rowStroke.Color = targetColor
        lbl.TextColor3 = targetColor
    end

    setState(false)

    return {
        button = row,
        label = lbl,
        setState = setState,
    }
end

local function makeChipPanel(parent, order)
    local panel = Instance.new("Frame")
    panel.LayoutOrder = order
    panel.Size = UDim2.new(1, 0, 0, 56)
    panel.BackgroundColor3 = C.BG_INPUT
    panel.Visible = false
    panel.ZIndex = 104
    panel.Parent = parent
    addCorner(panel, 7)
    addStroke(panel, C.BORDER, 1)

    local grid = Instance.new("UIGridLayout")
    grid.CellSize = UDim2.new(0.48, 0, 0, 21)
    grid.CellPadding = UDim2.fromOffset(5, 4)
    grid.Parent = panel

    local pad = Instance.new("UIPadding")
    pad.PaddingTop = UDim.new(0, 5)
    pad.PaddingLeft = UDim.new(0, 5)
    pad.PaddingRight = UDim.new(0, 5)
    pad.Parent = panel
    return panel
end

local startShootSwitch, rarityDropBtn, rarityPanel
local searchInput, clearSelBtn, speciesScroll
do
    startShootSwitch = createPillToggleRow(pageMain, 1, "Start Auto Shoot", {
        height = 30,
        textSize = 10,
    })
    startShootSwitch.setState(false)

    rarityDropBtn = createActionCardButton(pageMain, 2, "  ▼ Rarity: All Unlocked Rarity", C.BG_CARD, C.TEXT)
    rarityDropBtn.TextXAlignment = Enum.TextXAlignment.Left

    rarityPanel = makeChipPanel(pageMain, 3)

    local searchRow = Instance.new("Frame")
    searchRow.LayoutOrder = 4
    searchRow.Size = UDim2.new(1, 0, 0, 26)
    searchRow.BackgroundTransparency = 1
    searchRow.ZIndex = 104
    searchRow.Parent = pageMain

    searchInput = Instance.new("TextBox")
    searchInput.Size = UDim2.new(0.74, -4, 1, 0)
    searchInput.BackgroundColor3 = C.BG_CARD
    searchInput.Text = ""
    searchInput.PlaceholderText = "Cari hewan..."
    searchInput.TextColor3 = C.TEXT
    searchInput.PlaceholderColor3 = C.TEXT
    searchInput.Font = FONT.REGULAR
    searchInput.TextSize = 10
    searchInput.ClearTextOnFocus = false
    searchInput.ZIndex = 104
    searchInput.Parent = searchRow
    addCorner(searchInput, 6)
    addStroke(searchInput, C.BORDER, 1)

    clearSelBtn = Instance.new("TextButton")
    clearSelBtn.Size = UDim2.new(0.26, 0, 1, 0)
    clearSelBtn.Position = UDim2.new(0.74, 0, 0, 0)
    clearSelBtn.BackgroundColor3 = C.BG_CARD
    clearSelBtn.Text = "RESET"
    clearSelBtn.TextColor3 = C.TEXT
    clearSelBtn.Font = FONT.BOLD
    clearSelBtn.TextSize = 10
    clearSelBtn.ZIndex = 104
    clearSelBtn.Parent = searchRow
    addCorner(clearSelBtn, 6)
    addStroke(clearSelBtn, C.TEXT, 1)

    local speciesListBox = Instance.new("Frame")
    speciesListBox.LayoutOrder = 5
    speciesListBox.Size = UDim2.new(1, 0, 0, 96)
    speciesListBox.BackgroundColor3 = C.BG_INPUT
    speciesListBox.ZIndex = 104
    speciesListBox.Parent = pageMain
    addCorner(speciesListBox, 7)
    addStroke(speciesListBox, C.BORDER, 1)

    speciesScroll = Instance.new("ScrollingFrame")
    speciesScroll.Size = UDim2.fromScale(1, 1)
    speciesScroll.BackgroundTransparency = 1
    speciesScroll.BorderSizePixel = 0
    speciesScroll.ScrollBarThickness = 2
    speciesScroll.ScrollBarImageColor3 = C.ACTIVE_GREEN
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
end

local autoFullIndexSwitch = createPillToggleRow(pageAuto, 1, "Auto Full Index")

local stageTrackerCard = Instance.new("Frame")
stageTrackerCard.Name = "AutoFullIndexStageCard"
stageTrackerCard.LayoutOrder = 2
stageTrackerCard.Size = UDim2.new(1, 0, 0, 58)
stageTrackerCard.BackgroundColor3 = C.BG_INPUT
stageTrackerCard.BorderSizePixel = 0
stageTrackerCard.ZIndex = 104
stageTrackerCard.Parent = pageAuto
addCorner(stageTrackerCard, 7)
addStroke(stageTrackerCard, C.BORDER, 1)

local stageActiveLbl = Instance.new("TextLabel")
stageActiveLbl.Size = UDim2.new(1, -16, 0, 15)
stageActiveLbl.Position = UDim2.fromOffset(10, 4)
stageActiveLbl.BackgroundTransparency = 1
stageActiveLbl.Text = "Stage Aktif : - (Idle)"
stageActiveLbl.TextColor3 = C.ACCENT_CYAN
stageActiveLbl.Font = FONT.BOLD
stageActiveLbl.TextSize = 9
stageActiveLbl.TextXAlignment = Enum.TextXAlignment.Left
stageActiveLbl.TextTruncate = Enum.TextTruncate.AtEnd
stageActiveLbl.ZIndex = 105
stageActiveLbl.Parent = stageTrackerCard

local stageProgressLbl = Instance.new("TextLabel")
stageProgressLbl.Size = UDim2.new(1, -16, 0, 15)
stageProgressLbl.Position = UDim2.fromOffset(10, 20)
stageProgressLbl.BackgroundTransparency = 1
stageProgressLbl.Text = "Progress     : 0/0 • Bertahap Stage 1 -> N"
stageProgressLbl.TextColor3 = C.MUTED
stageProgressLbl.Font = FONT.SEMI
stageProgressLbl.TextSize = 9
stageProgressLbl.TextXAlignment = Enum.TextXAlignment.Left
stageProgressLbl.TextTruncate = Enum.TextTruncate.AtEnd
stageProgressLbl.ZIndex = 105
stageProgressLbl.Parent = stageTrackerCard

local stageAimLbl = Instance.new("TextLabel")
stageAimLbl.Size = UDim2.new(1, -16, 0, 15)
stageAimLbl.Position = UDim2.fromOffset(10, 36)
stageAimLbl.BackgroundTransparency = 1
stageAimLbl.Text = "Aim Stage   : Auto OFF"
stageAimLbl.TextColor3 = C.SUCCESS
stageAimLbl.Font = FONT.SEMI
stageAimLbl.TextSize = 9
stageAimLbl.TextXAlignment = Enum.TextXAlignment.Left
stageAimLbl.TextTruncate = Enum.TextTruncate.AtEnd
stageAimLbl.ZIndex = 105
stageAimLbl.Parent = stageTrackerCard

local autoStageAimSwitch = createPillToggleRow(pageAuto, 3, "Auto Aim Sesuai Stage")
autoStageAimSwitch.setState(CONFIG.AUTO_STAGE_AIM)

local autoPowerSwitch = createPillToggleRow(pageAuto, 4, "Auto Power")
local autoBuyGunSwitch = createPillToggleRow(pageAuto, 5, "Auto Buy Best Gun")
local autoEquipGunSwitch = createPillToggleRow(pageAuto, 6, "Auto Equip Best Gun")
local autoTikiSwitch = createPillToggleRow(pageAuto, 7, "Auto Upgrade Tiki")
local autoSellSwitch = createPillToggleRow(pageAuto, 8, "Auto Sell (By Rarity)")
local sellModeBtn = createActionCardButton(pageAuto, 9, "  ⟳ Sell Mode: By Rarity", C.BG_CARD, C.ACCENT_CYAN)
sellModeBtn.TextXAlignment = Enum.TextXAlignment.Left
local sellRarityDropBtn = createActionCardButton(pageAuto, 10, "  ▼ Sell Rarity: None Selected", C.BG_CARD, C.TEXT)
sellRarityDropBtn.TextXAlignment = Enum.TextXAlignment.Left
local sellRarityPanel = makeChipPanel(pageAuto, 11)

local function refreshStageTrackerDisplay()
    local totalStages = math.max(1, #OrderedStages)
    local stageNum = math.clamp(tonumber(currentIndexStageNum) or 1, 1, totalStages)
    local stageName = tostring(currentIndexStageName or OrderedStages[stageNum] or ("Stage " .. stageNum))
    local doneCnt, totalCnt, _ = getStageProgressStats(stageName)

    if autoFullIndexRunning then
        stageActiveLbl.Text = string.format("Stage Aktif : Stage %d/%d — %s", stageNum, totalStages, stageName)
        stageActiveLbl.TextColor3 = C.SUCCESS
    else
        stageActiveLbl.Text = string.format("Stage Aktif : Stage %d/%d — %s (OFF)", stageNum, totalStages, stageName)
        stageActiveLbl.TextColor3 = C.ACCENT_CYAN
    end

    if totalCnt > 0 then
        stageProgressLbl.Text = string.format("Progress     : %d/%d Index • %s", doneCnt, totalCnt, currentIndexStageStatus)
    else
        stageProgressLbl.Text = string.format("Progress     : %s", currentIndexStageStatus)
    end

    if CONFIG.AUTO_STAGE_AIM then
        stageAimLbl.Text = string.format("Aim Stage   : %s (Stg %d)", currentAppliedAimLabel, stageNum)
        stageAimLbl.TextColor3 = C.SUCCESS
    else
        stageAimLbl.Text = "Aim Stage   : Manual / Penuh"
        stageAimLbl.TextColor3 = C.MUTED
    end
end

local spawnConn, announceConn
local aboveSecretList = {}
local nextByTier = {}
local lastByTier = {}
local tierCycleCursor = {}

local function pickSampleAnimalForTier(tierKey)
    local matching = {}
    for _, info in ipairs(CreatureEntries) do
        if normalizeTierKey(info.tier) == tierKey then
            table.insert(matching, {
                shown = tostring(info.shown or info.name),
                raw = tostring(info.name or info.shown),
            })
        end
    end
    if #matching > 0 then
        local idx = ((tierCycleCursor[tierKey] or 0) % #matching) + 1
        tierCycleCursor[tierKey] = idx
        return matching[idx].shown, matching[idx].raw
    end
    local cap = tierKey:sub(1, 1):upper() .. tierKey:sub(2)
    return cap .. " Creature", cap
end

local function createFreshNextEntry(tierKey, nowClock, customAnimal, customRaw, customDur)
    local shownName, rawName = customAnimal, customRaw
    if not shownName or shownName == "" or shownName == "-" then
        shownName, rawName = pickSampleAnimalForTier(tierKey)
    end
    local dur = tonumber(customDur)
    if not dur or dur <= 0 then
        dur = CONFIG.NEXT_SPAWN_FALLBACK_SEC
    end
    return {
        animal = tostring(shownName),
        rawName = tostring(rawName or shownName),
        endClock = (nowClock or os.clock()) + dur,
        durationSec = dur,
        active = true,
    }
end

local function rebuildAboveSecretList()
    local seen = {}
    aboveSecretList = {}

    local function tryAddTier(rawTier)
        local low = normalizeTierKey(rawTier)
        if low == "" or low == "unknown" then return end
        local rk = getTierRank(low)
        if rk > SECRET_RANK and not seen[low] then
            seen[low] = true
            local pretty = low:sub(1, 1):upper() .. low:sub(2)
            table.insert(aboveSecretList, {
                key = low,
                label = pretty,
                rank = rk,
            })
        end
    end

    for _, tName in ipairs(AvailableTiers) do
        tryAddTier(tName)
    end
    for tKey, rk in pairs(TIER_RANK) do
        if rk > SECRET_RANK then
            tryAddTier(tKey)
        end
    end

    table.sort(aboveSecretList, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.label < b.label
    end)

    local now = os.clock()
    for i, item in ipairs(aboveSecretList) do
        if not nextByTier[item.key] or not nextByTier[item.key].active then
            nextByTier[item.key] = createFreshNextEntry(
                item.key,
                now,
                nil,
                nil,
                CONFIG.NEXT_SPAWN_FALLBACK_SEC + ((i - 1) * 15)
            )
        end
        if not lastByTier[item.key] then
            lastByTier[item.key] = { animal = "-", rawName = "", arrivalClock = 0 }
        end
    end
end

local function resetAboveSecretSlots()
    local now = os.clock()
    for i, item in ipairs(aboveSecretList) do
        nextByTier[item.key] = createFreshNextEntry(
            item.key,
            now,
            nil,
            nil,
            CONFIG.NEXT_SPAWN_FALLBACK_SEC + ((i - 1) * 15)
        )
        lastByTier[item.key] = { animal = "-", rawName = "", arrivalClock = 0 }
    end
end

do
    rebuildAboveSecretList()

    local refreshBtn = createActionCardButton(pageLiveStatus, 1, "REFRESH", C.BG_CARD, C.ACCENT_CYAN)
    refreshBtn.Font = FONT.DISPLAY

    local PAD_V = 8
    local LINE_H = 16
    local LINE_GAP = 2
    local SLOT_GAP = 8
    local HEADER_H = 18

    local function createSectionCard(name, order, headerText, headerColor)
        local card = Instance.new("Frame")
        card.Name = name
        card.LayoutOrder = order
        card.Size = UDim2.new(1, 0, 0, 60)
        card.BackgroundColor3 = C.BG_CARD
        card.BorderSizePixel = 0
        card.ZIndex = 104
        card.Parent = pageLiveStatus
        addCorner(card, 8)
        addStroke(card, C.BORDER, 1)

        local pad = Instance.new("UIPadding")
        pad.PaddingTop = UDim.new(0, PAD_V)
        pad.PaddingBottom = UDim.new(0, PAD_V)
        pad.PaddingLeft = UDim.new(0, 10)
        pad.PaddingRight = UDim.new(0, 10)
        pad.Parent = card

        local layout = Instance.new("UIListLayout")
        layout.Padding = UDim.new(0, LINE_GAP)
        layout.SortOrder = Enum.SortOrder.LayoutOrder
        layout.Parent = card

        local titleLbl = Instance.new("TextLabel")
        titleLbl.LayoutOrder = 1
        titleLbl.Size = UDim2.new(1, 0, 0, HEADER_H)
        titleLbl.BackgroundTransparency = 1
        titleLbl.Text = headerText
        titleLbl.TextColor3 = headerColor
        titleLbl.Font = FONT.DISPLAY
        titleLbl.TextSize = 10
        titleLbl.TextXAlignment = Enum.TextXAlignment.Left
        titleLbl.ZIndex = 105
        titleLbl.Parent = card

        return card, titleLbl
    end

    local nextCard, nextTitleLbl = createSectionCard("NextSpawnSectionCard", 2, "NEXT SPAWN", C.ACCENT_CYAN)
    local lastCard, lastTitleLbl = createSectionCard("LastSpawnSectionCard", 3, "LAST SPAWN", C.SUCCESS)

    local nextSlotRows = {}
    local lastSlotRows = {}

    local function buildTierSlotBlock(parentCard, tierItem, baseOrder, targetMap)
        local items = {}

        local hewanLbl = Instance.new("TextLabel")
        hewanLbl.LayoutOrder = baseOrder
        hewanLbl.Size = UDim2.new(1, 0, 0, LINE_H)
        hewanLbl.BackgroundTransparency = 1
        hewanLbl.Text = "Hewan : -"
        hewanLbl.TextColor3 = C.TEXT
        hewanLbl.Font = FONT.BOLD
        hewanLbl.TextSize = 9
        hewanLbl.TextXAlignment = Enum.TextXAlignment.Left
        hewanLbl.TextTruncate = Enum.TextTruncate.AtEnd
        hewanLbl.ZIndex = 105
        hewanLbl.Parent = parentCard

        local rarityLbl = Instance.new("TextLabel")
        rarityLbl.LayoutOrder = baseOrder + 1
        rarityLbl.Size = UDim2.new(1, 0, 0, LINE_H)
        rarityLbl.BackgroundTransparency = 1
        rarityLbl.Text = "Rarity   : " .. tierItem.label
        rarityLbl.TextColor3 = TIER_COLORS[tierItem.key] or C.TEXT
        rarityLbl.Font = FONT.SEMI
        rarityLbl.TextSize = 9
        rarityLbl.TextXAlignment = Enum.TextXAlignment.Left
        rarityLbl.TextTruncate = Enum.TextTruncate.AtEnd
        rarityLbl.ZIndex = 105
        rarityLbl.Parent = parentCard

        local waktuLbl = Instance.new("TextLabel")
        waktuLbl.LayoutOrder = baseOrder + 2
        waktuLbl.Size = UDim2.new(1, 0, 0, LINE_H)
        waktuLbl.BackgroundTransparency = 1
        waktuLbl.Text = "Waktu  : -"
        waktuLbl.TextColor3 = C.MUTED
        waktuLbl.Font = FONT.SEMI
        waktuLbl.TextSize = 9
        waktuLbl.TextXAlignment = Enum.TextXAlignment.Left
        waktuLbl.TextTruncate = Enum.TextTruncate.AtEnd
        waktuLbl.ZIndex = 105
        waktuLbl.Parent = parentCard

        local spacer = Instance.new("Frame")
        spacer.LayoutOrder = baseOrder + 3
        spacer.Size = UDim2.new(1, 0, 0, SLOT_GAP)
        spacer.BackgroundTransparency = 1
        spacer.ZIndex = 104
        spacer.Parent = parentCard

        items.hewan = hewanLbl
        items.rarity = rarityLbl
        items.waktu = waktuLbl
        items.spacer = spacer
        targetMap[tierItem.key] = items
    end

    local function computeSectionCardHeight(slotCount)
        if slotCount <= 0 then
            return (PAD_V * 2) + HEADER_H + LINE_GAP + LINE_H
        end
        local singleSlotH = (3 * LINE_H) + (2 * LINE_GAP)
        local betweenSlotsH = (slotCount - 1) * (SLOT_GAP + LINE_GAP)
        return (PAD_V * 2) + HEADER_H + LINE_GAP + (slotCount * singleSlotH) + betweenSlotsH
    end

    local function rebuildSlotCards()
        for _, ch in ipairs(nextCard:GetChildren()) do
            if ch ~= nextTitleLbl and ch:IsA("GuiObject") then ch:Destroy() end
        end
        for _, ch in ipairs(lastCard:GetChildren()) do
            if ch ~= lastTitleLbl and ch:IsA("GuiObject") then ch:Destroy() end
        end
        nextSlotRows = {}
        lastSlotRows = {}

        local count = #aboveSecretList
        if count == 0 then
            local emptyNext = Instance.new("TextLabel")
            emptyNext.LayoutOrder = 2
            emptyNext.Size = UDim2.new(1, 0, 0, LINE_H)
            emptyNext.BackgroundTransparency = 1
            emptyNext.Text = "Tidak ada rarity > Secret"
            emptyNext.TextColor3 = C.MUTED
            emptyNext.Font = FONT.SEMI
            emptyNext.TextSize = 9
            emptyNext.TextXAlignment = Enum.TextXAlignment.Left
            emptyNext.ZIndex = 105
            emptyNext.Parent = nextCard

            local emptyLast = Instance.new("TextLabel")
            emptyLast.LayoutOrder = 2
            emptyLast.Size = UDim2.new(1, 0, 0, LINE_H)
            emptyLast.BackgroundTransparency = 1
            emptyLast.Text = "Tidak ada rarity > Secret"
            emptyLast.TextColor3 = C.MUTED
            emptyLast.Font = FONT.SEMI
            emptyLast.TextSize = 9
            emptyLast.TextXAlignment = Enum.TextXAlignment.Left
            emptyLast.ZIndex = 105
            emptyLast.Parent = lastCard
        else
            local ord = 2
            for idx, item in ipairs(aboveSecretList) do
                buildTierSlotBlock(nextCard, item, ord, nextSlotRows)
                buildTierSlotBlock(lastCard, item, ord, lastSlotRows)
                if idx == count then
                    nextSlotRows[item.key].spacer:Destroy()
                    lastSlotRows[item.key].spacer:Destroy()
                end
                ord += 4
            end
        end

        local cardH = computeSectionCardHeight(count)
        nextCard.Size = UDim2.new(1, 0, 0, cardH)
        lastCard.Size = UDim2.new(1, 0, 0, cardH)
    end

    local function completeNextSpawnToLast(tKey, now)
        local nState = nextByTier[tKey]
        if not nState then return end

        local completedAnimal = tostring(nState.animal or "-")
        local completedRaw = tostring(nState.rawName or "")
        if completedAnimal == "" or completedAnimal == "-" then
            completedAnimal, completedRaw = pickSampleAnimalForTier(tKey)
        end

        lastByTier[tKey] = {
            animal = completedAnimal,
            rawName = completedRaw,
            arrivalClock = now,
        }

        if CONFIG.AUTO_RESCHEDULE_NEXT then
            local dur = tonumber(nState.durationSec) or CONFIG.NEXT_SPAWN_FALLBACK_SEC
            nextByTier[tKey] = createFreshNextEntry(tKey, now, nil, nil, dur)
        else
            nextByTier[tKey] = {
                animal = "-",
                rawName = "",
                endClock = 0,
                durationSec = CONFIG.NEXT_SPAWN_FALLBACK_SEC,
                active = false,
            }
        end
    end

    local function updateLiveStatusRows()
        local now = os.clock()

        for _, item in ipairs(aboveSecretList) do
            local tKey = item.key
            local nState = nextByTier[tKey]
            local lState = lastByTier[tKey]
            local nRow = nextSlotRows[tKey]
            local lRow = lastSlotRows[tKey]

            if nRow then
                if not nState then
                    nState = createFreshNextEntry(tKey, now, nil, nil, CONFIG.NEXT_SPAWN_FALLBACK_SEC)
                    nextByTier[tKey] = nState
                end

                if nState.active and nState.endClock > 0 then
                    local rem = nState.endClock - now
                    if rem <= 0 then
                        completeNextSpawnToLast(tKey, now)
                        nState = nextByTier[tKey]
                        lState = lastByTier[tKey]
                    end
                end

                local timeText = "-"
                if nState and nState.active and nState.endClock > now then
                    timeText = formatCountdownSec(nState.endClock - now)
                end

                nRow.hewan.Text = "Hewan : " .. tostring((nState and nState.animal) or "-")
                nRow.waktu.Text = "Waktu  : " .. timeText
                nRow.waktu.TextColor3 = (nState and nState.active and nState.endClock > now) and C.ACCENT_CYAN or C.MUTED
            end

            if lRow then
                local lastTimeText = "-"
                if lState and lState.animal and lState.animal ~= "-" and (lState.arrivalClock or 0) > 0 then
                    local elapsed = math.max(0, now - lState.arrivalClock)
                    lastTimeText = (elapsed < 0.2) and "Baru saja" or (formatCountdownSec(elapsed) .. " lalu")
                end

                lRow.hewan.Text = "Hewan : " .. tostring((lState and lState.animal) or "-")
                lRow.waktu.Text = "Waktu  : " .. lastTimeText
                lRow.waktu.TextColor3 = (lState and lState.animal and lState.animal ~= "-") and C.SUCCESS or C.MUTED
            end
        end
    end

    local function ensureTierTrackedIfAboveSecret(tierName, rankNum)
        if not isAboveSecret(tierName, rankNum) then return nil end
        local low = normalizeTierKey(tierName)
        if low == "" then return nil end
        if not nextByTier[low] then
            rebuildAboveSecretList()
            if not nextByTier[low] then
                table.insert(aboveSecretList, {
                    key = low,
                    label = low:sub(1, 1):upper() .. low:sub(2),
                    rank = tonumber(rankNum) or getTierRank(low),
                })
                table.sort(aboveSecretList, function(a, b)
                    if a.rank ~= b.rank then return a.rank < b.rank end
                    return a.label < b.label
                end)
                nextByTier[low] = createFreshNextEntry(low, os.clock(), nil, nil, CONFIG.NEXT_SPAWN_FALLBACK_SEC)
                lastByTier[low] = { animal = "-", rawName = "", arrivalClock = 0 }
            end
            rebuildSlotCards()
        end
        return low
    end

    rebuildSlotCards()
    updateLiveStatusRows()

    trackConn(refreshBtn.MouseButton1Click:Connect(function()
        resetAboveSecretSlots()
        updateLiveStatusRows()
        pushShotToast("Live Status", "Next spawn & countdown di-refresh", C.ACCENT_CYAN)
    end))

    if RE.SpawnAnnounce and RE.SpawnAnnounce:IsA("RemoteEvent") then
        announceConn = trackConn(RE.SpawnAnnounce.OnClientEvent:Connect(function(announcedValue, etaSec)
            if isShuttingDown then return end
            local rawA = ""
            if type(announcedValue) == "table" then
                rawA = tostring(announcedValue.Name or announcedValue.Animal or announcedValue.Creature or announcedValue.Pet or "")
                if not etaSec then
                    etaSec = announcedValue.Eta or announcedValue.Countdown or announcedValue.Duration or announcedValue.Time
                end
            else
                rawA = tostring(announcedValue or "")
            end
            if rawA == "" then return end

            local shownA, tierA, rankA = getCreatureMeta(rawA, nil)
            local tKey = ensureTierTrackedIfAboveSecret(tierA, rankA)
            if not tKey then return end

            local now = os.clock()
            local dur = tonumber(etaSec)
            if not dur or dur <= 0 then
                dur = CONFIG.NEXT_SPAWN_FALLBACK_SEC
            end

            nextByTier[tKey] = createFreshNextEntry(tKey, now, shownA, rawA, dur)
            updateLiveStatusRows()
        end))
    end

    if RE.HerdSpawn and RE.HerdSpawn:IsA("RemoteEvent") then
        spawnConn = trackConn(RE.HerdSpawn.OnClientEvent:Connect(function(payload)
            if isShuttingDown then return end
            local rawN = ""
            local t0Num, etaNum, cdNum = nil, nil, nil
            if type(payload) == "table" then
                rawN = tostring(payload.Name or payload.Animal or payload.Creature or payload.Pet or "")
                t0Num = tonumber(payload.T0)
                etaNum = tonumber(payload.Eta)
                cdNum = tonumber(payload.Countdown or payload.Time or payload.Duration)
            elseif type(payload) == "string" then
                rawN = payload
            end
            if rawN == "" then return end

            local shownN, tierN, rankN = getCreatureMeta(rawN, nil)
            local tKey = ensureTierTrackedIfAboveSecret(tierN, rankN)
            if not tKey then return end

            local now = os.clock()
            local serverClock = ReplicatedStorage and tonumber(ReplicatedStorage:GetAttribute("ServerClock"))
            local remSec = nil

            if t0Num and serverClock then
                remSec = t0Num - serverClock
            elseif etaNum then
                remSec = etaNum
            elseif cdNum then
                remSec = cdNum
            end

            if remSec and remSec > 0.2 then
                nextByTier[tKey] = createFreshNextEntry(tKey, now, shownN, rawN, remSec)
            else
                nextByTier[tKey] = {
                    animal = shownN,
                    rawName = rawN,
                    endClock = now,
                    durationSec = CONFIG.NEXT_SPAWN_FALLBACK_SEC,
                    active = true,
                }
                completeNextSpawnToLast(tKey, now)
            end
            updateLiveStatusRows()
        end))
    end

    task.spawn(function()
        while not isShuttingDown and gui and gui.Parent do
            updateLiveStatusRows()
            task.wait(0.1)
        end
    end)
end

local shootAnimModeBtn = createActionCardButton(pageMisc, 1, "  ⟳ Shoot Anim: No Animation", C.BG_CARD, C.ACCENT_CYAN)
shootAnimModeBtn.TextXAlignment = Enum.TextXAlignment.Left
local fxSwitch = createPillToggleRow(pageMisc, 2, "Visual Peluru (Shot FX)")
fxSwitch.setState(CONFIG.SEND_SHOT_FX)
local infoCard = createActionCardButton(pageMisc, 3, "Scope Range Saat Ini: " .. getCurrentScopePowerText(), C.BG_CARD, C.TEXT)
infoCard.Active = false

local function refreshShootAnimModeDisplay()
    if isNoAnimationShoot() then
        CONFIG.SHOOT_ANIM_MODE = "No Animation"
        shootAnimModeBtn.Text = "  ⟳ Shoot Anim: No Animation"
        shootAnimModeBtn.TextColor3 = C.ACCENT_CYAN
    else
        CONFIG.SHOOT_ANIM_MODE = "Animation"
        shootAnimModeBtn.Text = "  ⟳ Shoot Anim: Animation"
        shootAnimModeBtn.TextColor3 = C.SUCCESS
    end
end
refreshShootAnimModeDisplay()

do
    local t = tabButtons["main"]
    t.grad.Enabled = true
    t.btn.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    t.lbl.TextColor3 = C.SUCCESS
    t.lbl.Font = FONT.BOLD
    t.glyph.TextColor3 = C.SUCCESS
    tabPages["main"].Visible = true
end

do
    local isOpen = true
    local iconDragging = false
    local iconMoved, iconStart, iconPos = false, nil, nil
    local iconPressClock = 0
    local winDrag, winMoved, winStart, winPos = false, false, nil, nil
    local openFromClickLock = false

    local function forceIconVisible()
        pcall(function()
            if isShuttingDown or not gui.Parent then return end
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

    trackConn(minBtn.MouseButton1Click:Connect(function() setWindowOpen(false) end))
    trackConn(icon.MouseButton1Click:Connect(function() if not iconMoved then openFromIcon() end end))
    if icon.Activated then
        trackConn(icon.Activated:Connect(function() if not iconMoved then openFromIcon() end end))
    end

    local function isPointer(i)
        return i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1
    end
    local function isMove(i)
        return i.UserInputType == Enum.UserInputType.Touch or i.UserInputType.MouseMovement
    end

    trackConn(icon.InputBegan:Connect(function(i)
        if isPointer(i) then
            iconDragging = true
            iconMoved = false
            iconStart = i.Position
            iconPos = icon.Position
            iconPressClock = os.clock()
        end
    end))

    local function beginWinDrag(i)
        if isPointer(i) and mainFrame then
            winDrag = true
            winMoved = false
            winStart = i.Position
            winPos = mainFrame.Position
        end
    end

    trackConn(topBar.InputBegan:Connect(beginWinDrag))
    trackConn(topSubLbl.InputBegan:Connect(beginWinDrag))
    trackConn(brandArea.InputBegan:Connect(beginWinDrag))
    trackConn(brandTitle.InputBegan:Connect(beginWinDrag))
    trackConn(brandSub.InputBegan:Connect(beginWinDrag))

    trackConn(UserInputService.InputChanged:Connect(function(i)
        if isShuttingDown or not isMove(i) then return end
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
    end))

    trackConn(UserInputService.InputEnded:Connect(function(i)
        if isShuttingDown or not isPointer(i) then return end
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
    end))

    task.spawn(function()
        while not isShuttingDown and gui and gui.Parent do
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
end

local telemetryConn
do
    local function readNetworkPingMs()
        local pingMs = nil
        if StatsService then
            pcall(function()
                local net = StatsService:FindFirstChild("Network")
                local item = net and net:FindFirstChild("ServerPing")
                if item and type(item.GetValue) == "function" then pingMs = tonumber(item:GetValue()) end
            end)
        end
        if not pingMs or pingMs <= 0 then
            pcall(function()
                if type(lp.GetNetworkPing) == "function" then pingMs = tonumber(lp:GetNetworkPing() * 1000) end
            end)
        end
        return math.clamp(math.floor((pingMs or 42) + 0.5), 1, 999)
    end

    local pingHistory, fpsHistory = {}, {}
    for i = 1, PING_BARS do pingHistory[i] = 0.25 end
    for i = 1, FPS_BARS do fpsHistory[i] = 0.65 end

    local frameAccum, frameCounter = 0, 0
    local lastTelemetryTick = os.clock()

    telemetryConn = trackConn(RunService.RenderStepped:Connect(function(dt)
        if isShuttingDown or not gui or not gui.Parent then return end
        frameAccum += dt
        frameCounter += 1

        local now = os.clock()
        if (now - lastTelemetryTick) < 0.28 then return end

        local measuredFps = frameCounter / math.max(0.05, frameAccum)
        frameAccum, frameCounter = 0, 0
        lastTelemetryTick = now

        local fpsInt = math.clamp(math.floor(measuredFps + 0.5), 1, 240)
        local pingInt = readNetworkPingMs()

        table.remove(pingHistory, 1)
        table.insert(pingHistory, math.clamp(pingInt / 220, 0.12, 1.0))
        table.remove(fpsHistory, 1)
        table.insert(fpsHistory, math.clamp(fpsInt / 120, 0.12, 1.0))

        pingValLbl.Text = tostring(pingInt) .. " ms"
        pingValLbl.TextColor3 = (pingInt <= 110) and C.SUCCESS or C.TEXT

        fpsValLbl.Text = tostring(fpsInt)
        fpsValLbl.TextColor3 = (fpsInt >= 35) and C.SUCCESS or C.TEXT

        for i = 1, PING_BARS do
            local h = math.clamp(pingHistory[i] or 0.2, 0.12, 1.0)
            local bar = pingBars[i]
            if bar then
                bar.Size = UDim2.new(1 / PING_BARS, -2, h, 0)
                bar.Position = UDim2.new((i - 1) / PING_BARS, 1, 1 - h, 0)
                bar.BackgroundColor3 = (i == PING_BARS) and C.SUCCESS or C.TEXT
            end
        end
        for i = 1, FPS_BARS do
            local h = math.clamp(fpsHistory[i] or 0.5, 0.12, 1.0)
            local bar = fpsBars[i]
            if bar then
                bar.Size = UDim2.new(1 / FPS_BARS, -2, h, 0)
                bar.Position = UDim2.new((i - 1) / FPS_BARS, 1, 1 - h, 0)
                bar.BackgroundColor3 = C.SUCCESS
            end
        end
    end))
end

local function updateHeaderStatus(statusTxt, color)
    local rangeTxt = getCurrentScopePowerText()
    topSubLbl.TextColor3 = color or C.TEXT
    topSubLbl.Text = string.format("%s • Kills: %d • Idx: %d • %s", statusTxt, totalKills, indexedCount, rangeTxt)
    infoCard.Text = string.format("Scope Range: %s | Ter-Index: %d/%d", rangeTxt, indexedCount, TotalIndexableAnimals)
end

-- ======================================================
--  AUTO SELL PER SIKLUS (AUTO SELL ALL & AUTO SELL BY RARITY)
-- ======================================================
local function runAutoSellCycle()
    if sellCycleBusy or isShuttingDown then return end
    if autoSellMode == "Rarity" and getSellRarityCount() == 0 then
        return
    end
    if not (RE.EggAction and RE.EggAction:IsA("RemoteEvent")) then
        return
    end

    local petsList = InventoryMod and type(InventoryMod.state) == "table" and InventoryMod.state.Pets
    if type(petsList) ~= "table" then
        return
    end

    sellCycleBusy = true
    local okRun, errRun = pcall(function()
        if autoSellMode == "All" then
            local sellableCount = 0
            for _, pet in ipairs(petsList) do
                if type(pet) == "table" and pet.Id ~= nil and pet.Animal ~= nil then
                    if not isSellPetEquipped(pet) and not isSellPetLimited(pet) then
                        sellableCount += 1
                    end
                end
            end
            if sellableCount > 0 then
                pcall(function() RE.EggAction:FireServer("SellAll") end)
                pushShotToast("Auto Sell All", "Siklus SellAll terkirim (" .. tostring(sellableCount) .. " pet)", C.SUCCESS)
            end
            return
        end

        local soldCount = 0
        for _, pet in ipairs(petsList) do
            if not autoSellRunning or isShuttingDown then break end
            if type(pet) == "table" and pet.Id ~= nil and pet.Animal ~= nil then
                if not isSellPetEquipped(pet) and not isSellPetLimited(pet) then
                    local tierKey = resolvePetRarity(pet)
                    if tierKey and sellRarities[tierKey] then
                        pcall(function() RE.EggAction:FireServer("Sell", pet.Id) end)
                        soldCount += 1
                        task.wait(0.2)
                    end
                end
            end
        end

        if soldCount > 0 then
            pushShotToast("Auto Sell Rarity", "Terjual " .. tostring(soldCount) .. " pet (1 siklus)", C.SUCCESS)
        end
    end)
    sellCycleBusy = false
    if not okRun then warn("[RAMHub] AutoSell error:", errRun) end
end

local function refreshSellControlsDisplay()
    if autoSellMode == "All" then
        autoSellSwitch.label.Text = "Auto Sell (Sell All)"
        sellModeBtn.Text = "  ⟳ Sell Mode: All (SellAll)"
        sellRarityDropBtn.Visible = false
        sellRarityPanel.Visible = false
    else
        autoSellSwitch.label.Text = "Auto Sell (By Rarity)"
        sellModeBtn.Text = "  ⟳ Sell Mode: By Rarity"
        sellRarityDropBtn.Visible = true
    end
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
            local shownName, tierName, rank, stageName, incomeVal, isRealIncome, sizeText, variantText = getCreatureMeta(model.Name, model)
            local alreadyIndexed = isAnimalAlreadyIndexed(model.Name, shownName)
            local dbInfo = CreatureDB[model.Name:lower()] or CreatureDB[shownName:lower()]
            local idxSec = (dbInfo and dbInfo.indexSection) or AnimalIndexSectionMap[model.Name:lower()] or stageName
            currentMap[herdId] = {
                rawName = model.Name, name = shownName, tier = tierName, income = incomeVal,
                isRealIncome = isRealIncome, size = sizeText, variant = variantText,
                indexed = alreadyIndexed,
            }
            local pos = getTargetAimPosition(model)
            local unlocked = isStageUnlocked(stageName, pos)

            table.insert(targets, {
                herdId = herdId, rawName = model.Name, name = shownName, tier = tierName, rank = rank,
                stage = stageName, indexSection = idxSec, income = incomeVal, isRealIncome = isRealIncome,
                size = sizeText, variant = variantText,
                unlocked = unlocked, indexed = alreadyIndexed, pos = pos, instance = model,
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
                refreshIndexedAnimalsCache()
                refreshStageTrackerDisplay()
                local incDisplay = (meta.isRealIncome and meta.income > 0) and ("$" .. formatShortNumber(meta.income) .. "/s") or "-"
                local tagSub = (shotInfo.mode == "full_index") and "+1 Kill (Full Index)" or "+1 Kill"
                pushShotToast("Shot Berhasil", tagSub, C.SUCCESS, {
                    rawName = meta.rawName or shotInfo.rawName,
                    animalName = meta.name,
                    rarity = meta.tier,
                    size = meta.size or shotInfo.size or "Normal",
                    incomeText = incDisplay,
                    variant = meta.variant or shotInfo.variant or "Normal",
                })
            end
        end
    end

    for id, info in pairs(shotTargetIds) do
        if (now - info.time) > 6 then shotTargetIds[id] = nil end
    end

    trackedAliveMap = currentMap

    table.sort(targets, function(a, b)
        if a.unlocked ~= b.unlocked then return a.unlocked == true end
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.herdId < b.herdId
    end)

    return targets
end

local renderRarityChips
local renderSellRarityChips
local renderAnimalList

renderRarityChips = function()
    for _, c in ipairs(rarityPanel:GetChildren()) do
        if c:IsA("TextButton") then c:Destroy() end
    end

    local unlockedTiersMap = getUnlockedTiersMap()

    for tierKey in pairs(selectedTiers) do
        if not unlockedTiersMap[tierKey] then selectedTiers[tierKey] = nil end
    end

    local allSelected = (getSelectedTierCount() == 0)
    local arrow = rarityPanel.Visible and "▲" or "▼"

    if allSelected then
        rarityDropBtn.Text = "  " .. arrow .. " Rarity: All Unlocked Rarity"
    else
        local names = {}
        for _, t in ipairs(AvailableTiers) do
            if selectedTiers[normalizeTierKey(t)] then table.insert(names, t) end
        end
        rarityDropBtn.Text = "  " .. arrow .. " Rarity: " .. table.concat(names, ", ")
    end

    local allBtn = Instance.new("TextButton")
    allBtn.BackgroundColor3 = allSelected and C.ACTIVE_GREEN or C.BG_CARD
    allBtn.Text = "All Unlocked"
    allBtn.TextColor3 = C.TEXT
    allBtn.Font = FONT.BOLD
    allBtn.TextSize = 9
    allBtn.ZIndex = 105
    allBtn.Parent = rarityPanel
    addCorner(allBtn, 5)

    allBtn.MouseButton1Click:Connect(function()
        selectedTiers = {}
        renderRarityChips()
        renderAnimalList()
    end)

    for _, tierName in ipairs(AvailableTiers) do
        local key = normalizeTierKey(tierName)
        local isTierUnlocked = (unlockedTiersMap[key] == true)
        local isSel = isTierUnlocked and (selectedTiers[key] == true)

        local chip = Instance.new("TextButton")
        chip.ZIndex = 105
        chip.Parent = rarityPanel
        addCorner(chip, 5)

        if isTierUnlocked then
            chip.BackgroundColor3 = isSel and C.ACTIVE_GREEN or C.BG_CARD
            chip.Text = isSel and ("✓ " .. tierName) or tierName
            chip.TextColor3 = isSel and C.TEXT or (TIER_COLORS[key] or C.TEXT)
            chip.Font = FONT.BOLD
            chip.TextSize = 9
            chip.AutoButtonColor = true

            chip.MouseButton1Click:Connect(function()
                if selectedTiers[key] then selectedTiers[key] = nil else selectedTiers[key] = true end
                renderRarityChips()
                renderAnimalList()
            end)
        else
            chip.BackgroundColor3 = C.BG_LOCKED
            chip.Text = "[LOCKED] " .. tierName
            chip.TextColor3 = C.LOCKED_TXT
            chip.Font = FONT.SEMI
            chip.TextSize = 8
            chip.AutoButtonColor = false
            addStroke(chip, C.BORDER, 0.8)

            chip.MouseButton1Click:Connect(function()
                pushShotToast("Rarity Terkunci", "Naikkan Power untuk membuka " .. tierName, C.TEXT)
            end)
        end
    end

    local rows = math.ceil((#AvailableTiers + 1) / 2)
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
            if sellRarities[normalizeTierKey(t)] then table.insert(names, t) end
        end
        sellRarityDropBtn.Text = "  " .. arrow .. " Sell Rarity: " .. table.concat(names, ", ")
    end

    for _, tierName in ipairs(AvailableTiers) do
        local key = normalizeTierKey(tierName)
        local isSel = (sellRarities[key] == true)

        local chip = Instance.new("TextButton")
        chip.BackgroundColor3 = isSel and C.ACTIVE_GREEN or C.BG_CARD
        chip.Text = isSel and ("✓ " .. tierName) or tierName
        chip.TextColor3 = isSel and C.TEXT or (TIER_COLORS[key] or C.TEXT)
        chip.Font = FONT.BOLD
        chip.TextSize = 9
        chip.ZIndex = 105
        chip.Parent = sellRarityPanel
        addCorner(chip, 5)

        chip.MouseButton1Click:Connect(function()
            if sellRarities[key] then sellRarities[key] = nil else sellRarities[key] = true end
            renderSellRarityChips()
        end)
    end

    local rows = math.ceil(#AvailableTiers / 2)
    sellRarityPanel.Size = UDim2.new(1, 0, 0, rows * 25 + 9)
end

renderAnimalList = function()
    for _, child in ipairs(speciesScroll:GetChildren()) do
        if child:IsA("TextButton") or child:IsA("TextLabel") then child:Destroy() end
    end

    refreshIndexedAnimalsCache()
    local targets = scanLiveHerdView()
    local grouped = {}
    local uniqueList = {}

    for _, item in ipairs(targets) do
        local key = item.name:lower()
        if not grouped[key] then
            grouped[key] = {
                name = item.name, rawName = item.rawName, key = key, tier = item.tier, rank = item.rank,
                income = item.income, isRealIncome = item.isRealIncome, unlocked = item.unlocked,
                indexed = item.indexed, count = 0,
            }
            table.insert(uniqueList, grouped[key])
        end
        if item.unlocked then grouped[key].unlocked = true end
        grouped[key].count += 1
    end

    table.sort(uniqueList, function(a, b)
        if a.unlocked ~= b.unlocked then return a.unlocked == true end
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.name:lower() < b.name:lower()
    end)

    local query = (searchInput.Text or ""):lower():match("^%s*(.-)%s*$")
    local shown = 0

    for idx, entry in ipairs(uniqueList) do
        local tierMatchesFilter = (getSelectedTierCount() == 0) or (selectedTiers[normalizeTierKey(entry.tier)] == true)
        local queryMatches = (query == "") or entry.key:find(query, 1, true) or entry.tier:lower():find(query, 1, true)

        if tierMatchesFilter and queryMatches then
            shown += 1
            local isSel = selectedSpecies[entry.key] ~= nil
            local lockTag = entry.unlocked and "" or " [LOCKED]"
            local idxTag = entry.indexed and " [IDX✓]" or " [KOSONG]"
            local rateTag = (entry.isRealIncome and entry.income > 0) and (" [$" .. formatShortNumber(entry.income) .. "/s]") or ""
            local bestBadge = (idx == 1 and entry.unlocked) and " ★BEST" or ""

            local row = Instance.new("TextButton")
            row.LayoutOrder = idx
            row.Size = UDim2.new(1, 0, 0, 22)
            row.BackgroundColor3 = isSel and C.ACTIVE_GREEN or C.BG_CARD
            row.Text = string.format(" %s [%s] %s%s (x%d)%s%s%s", isSel and "[✓]" or "[  ]", entry.tier, entry.name, rateTag, entry.count, idxTag, bestBadge, lockTag)
            row.TextColor3 = not entry.unlocked and C.LOCKED_TXT or (isSel and C.TEXT or (TIER_COLORS[normalizeTierKey(entry.tier)] or C.TEXT))
            row.Font = isSel and FONT.BOLD or FONT.SEMI
            row.TextSize = 9
            row.TextXAlignment = Enum.TextXAlignment.Left
            row.ZIndex = 106
            row.Parent = speciesScroll
            addCorner(row, 5)

            row.MouseButton1Click:Connect(function()
                if not entry.unlocked then
                    pushShotToast("Lokasi Terkunci", "Power belum cukup untuk " .. entry.name, C.TEXT)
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
        emptyLbl.TextColor3 = C.TEXT
        emptyLbl.Font = FONT.SEMI
        emptyLbl.TextSize = 9
        emptyLbl.ZIndex = 106
        emptyLbl.Parent = speciesScroll
        speciesScroll.CanvasSize = UDim2.new(0, 0, 0, 28)
    else
        speciesScroll.CanvasSize = UDim2.new(0, 0, 0, shown * 25 + 8)
    end
end

local unlockedAttrConn = trackConn(lp:GetAttributeChangedSignal(INDEX_ATTR_NAME):Connect(function()
    if isShuttingDown then return end
    refreshIndexedAnimalsCache()
    if gui and gui.Parent then
        pcall(renderAnimalList)
        pcall(refreshStageTrackerDisplay)
    end
end))
if INDEX_ATTR_NAME ~= "UnlockedAnimals" then
    trackConn(lp:GetAttributeChangedSignal("UnlockedAnimals"):Connect(function()
        if isShuttingDown then return end
        refreshIndexedAnimalsCache()
        if gui and gui.Parent then
            pcall(renderAnimalList)
            pcall(refreshStageTrackerDisplay)
        end
    end))
end

local function stopAutoPowerNow()
    autoPowerRunning = false
    autoPowerSessionId += 1
    autoPowerSwitch.setState(false)
    leavePowerStation()
    renderRarityChips()
    renderAnimalList()
    if not shootRunning and not autoFullIndexRunning then updateHeaderStatus("Auto Power OFF", C.TEXT) end
end

local function runAutoPowerLoop(sessionId)
    task.spawn(function()
        if isShuttingDown or not autoPowerRunning or sessionId ~= autoPowerSessionId then return end
        teleportToPowerStation(true, sessionId)

        while not isShuttingDown and autoPowerRunning and sessionId == autoPowerSessionId do
            teleportToPowerStation(false, sessionId)
            if isShuttingDown or not autoPowerRunning or sessionId ~= autoPowerSessionId then break end

            triggerPowerX2Click(sessionId)
            if not shootRunning and not autoFullIndexRunning and autoPowerRunning and sessionId == autoPowerSessionId then
                local x2State = isX2Active() and "x2 AKTIF" or "Mengisi x2..."
                updateHeaderStatus("Auto Power (" .. x2State .. ")", C.SUCCESS)
            end
            task.wait(CONFIG.BOOST_CLICK_DELAY)
        end
    end)
end

task.spawn(function()
    while not isShuttingDown and gui and gui.Parent do
        if autoBuyGunEnabled then runAutoBuyBestGun() end
        if autoEquipGunEnabled then runAutoEquipBestGun() end
        task.wait(CONFIG.GUN_CHECK_INTERVAL)
    end
end)

task.spawn(function()
    while not isShuttingDown and gui and gui.Parent do
        if autoUpgradeTikiEnabled then runAutoUpgradeTiki() end
        task.wait(CONFIG.TIKI_CHECK_INTERVAL)
    end
end)

task.spawn(function()
    while not isShuttingDown and gui and gui.Parent do
        if autoSellRunning then runAutoSellCycle() end
        task.wait(CONFIG.SELL_CHECK_INTERVAL)
    end
end)

local function pickSequentialFullIndexTarget(targets)
    if #OrderedStages == 0 then
        currentIndexStageNum = 1
        currentIndexStageName = "Farm"
        currentIndexStageStatus = "Mencari hewan kosong"
        for _, item in ipairs(targets) do
            if item.instance and item.instance.Parent and not isAnimalAlreadyIndexed(item.rawName, item.name) and item.unlocked then
                return item, false
            end
        end
        return nil, false
    end

    local curIdx = math.clamp(tonumber(currentIndexStageNum) or 1, 1, #OrderedStages)
    while curIdx < #OrderedStages do
        local curName = OrderedStages[curIdx]
        local dCnt, tCnt, isDone = getStageProgressStats(curName)
        if tCnt > 0 and isDone then
            curIdx += 1
        else
            break
        end
    end

    currentIndexStageNum = curIdx
    local activeStageName = OrderedStages[curIdx]
    currentIndexStageName = activeStageName

    local doneCnt, totalCnt, isStageDone = getStageProgressStats(activeStageName)
    applyAimForStage(curIdx, activeStageName, false)

    if totalCnt > 0 and isStageDone then
        currentIndexStageStatus = string.format("Selesai (%d/%d)", doneCnt, totalCnt)
        return nil, false
    end

    local foundInActiveStage = nil
    local hasLockedInActiveStage = false
    local activeLow = activeStageName:lower()

    for _, item in ipairs(targets) do
        if item.instance and item.instance.Parent then
            local itemSec = tostring(item.indexSection or item.stage or ""):lower()
            local sameSection = (itemSec == activeLow)
            if sameSection and not isAnimalAlreadyIndexed(item.rawName, item.name) then
                if item.unlocked then
                    foundInActiveStage = item
                    break
                else
                    hasLockedInActiveStage = true
                end
            end
        end
    end

    if foundInActiveStage then
        currentIndexStageStatus = string.format("Menembak (%d/%d)", doneCnt, totalCnt)
        return foundInActiveStage, false
    end

    if hasLockedInActiveStage or (activeLow ~= "mystery" and activeLow ~= "scaled" and not isStageUnlocked(activeStageName, nil)) then
        currentIndexStageStatus = string.format("Stage terkunci (%d/%d)", doneCnt, totalCnt)
        return nil, true
    end

    currentIndexStageStatus = string.format("Menunggu spawn (%d/%d)", doneCnt, totalCnt)
    return nil, false
end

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

local function runAutoFullIndexLoop(sessionId)
    task.spawn(function()
        local lastUiRefresh = 0
        while not isShuttingDown and autoFullIndexRunning and sessionId == fullIndexSessionId do
            refreshIndexedAnimalsCache()

            if os.clock() - lastUiRefresh >= 1.0 then
                lastUiRefresh = os.clock()
                renderAnimalList()
                refreshStageTrackerDisplay()
            end

            getEquippedTool()

            local targets = scanLiveHerdView()
            local target, hasLockedOnly = pickSequentialFullIndexTarget(targets)
            refreshStageTrackerDisplay()

            if target then
                currentLockedTarget = target

                if autoFullIndexRunning and sessionId == fullIndexSessionId and target.instance and target.instance.Parent then
                    local livePos = getTargetAimPosition(target.instance)
                    if isStageUnlocked(target.stage, livePos) and not isAnimalAlreadyIndexed(target.rawName, target.name) then
                        if RE.HerdShoot and RE.HerdShoot:IsA("RemoteEvent") then
                            shotTargetIds[target.herdId] = {
                                rawName = target.rawName,
                                name = target.name,
                                tier = target.tier,
                                size = target.size or "Normal",
                                variant = target.variant or "Normal",
                                mode = "full_index",
                                time = os.clock(),
                            }
                            pcall(function() RE.HerdShoot:FireServer(target.herdId, true) end)
                            totalShots += 1
                        end
                        emitShotFxIfNeeded(livePos)
                        updateHeaderStatus(string.format("FullIndex [Stg %d:%s] %s", currentIndexStageNum, currentIndexStageName, target.name), C.SUCCESS)
                        scanLiveHerdView()
                    end
                end
                task.wait(CONFIG.SHOT_DELAY)
            else
                currentLockedTarget = nil
                if hasLockedOnly then
                    updateHeaderStatus(string.format("FullIndex Stg %d Terkunci", currentIndexStageNum), C.TEXT)
                else
                    updateHeaderStatus(string.format("FullIndex Stg %d (%s)", currentIndexStageNum, currentIndexStageStatus), C.ACCENT_CYAN)
                end
                task.wait(0.45)
            end
        end
        if sessionId == fullIndexSessionId then
            currentLockedTarget = nil
            currentIndexStageStatus = "Idle"
            refreshStageTrackerDisplay()
        end
    end)
end

local function runAutoShootLoop(sessionId)
    task.spawn(function()
        local lastUiRefresh = 0
        while not isShuttingDown and shootRunning and sessionId == shootSessionId do
            if os.clock() - lastUiRefresh >= 1.2 then
                lastUiRefresh = os.clock()
                renderRarityChips()
                renderAnimalList()
            end

            getEquippedTool()

            local target, hasLockedOnly = pickBestUnlockedTarget()
            if target then
                currentLockedTarget = target

                if shootRunning and sessionId == shootSessionId and target.instance and target.instance.Parent then
                    local livePos = getTargetAimPosition(target.instance)
                    if isStageUnlocked(target.stage, livePos) then
                        if RE.HerdShoot and RE.HerdShoot:IsA("RemoteEvent") then
                            shotTargetIds[target.herdId] = {
                                rawName = target.rawName,
                                name = target.name,
                                tier = target.tier,
                                size = target.size or "Normal",
                                variant = target.variant or "Normal",
                                mode = "shoot",
                                time = os.clock(),
                            }
                            pcall(function() RE.HerdShoot:FireServer(target.herdId, true) end)
                            totalShots += 1
                        end
                        emitShotFxIfNeeded(livePos)
                        updateHeaderStatus(string.format("Shot [%s] %s", target.tier, target.name), C.SUCCESS)
                        scanLiveHerdView()
                    end
                end
                task.wait(CONFIG.SHOT_DELAY)
            else
                currentLockedTarget = nil
                if hasLockedOnly then
                    updateHeaderStatus("Lokasi Terkunci (Skip)", C.TEXT)
                else
                    updateHeaderStatus("Menunggu Spawn", C.TEXT)
                end
                task.wait(0.45)
            end
        end
        if sessionId == shootSessionId then
            currentLockedTarget = nil
        end
    end)
end

trackConn(startShootSwitch.button.MouseButton1Click:Connect(function()
    shootRunning = not shootRunning
    shootSessionId += 1
    startShootSwitch.setState(shootRunning)
    if shootRunning then
        if autoFullIndexRunning then
            autoFullIndexRunning = false
            fullIndexSessionId += 1
            autoFullIndexSwitch.setState(false)
            currentIndexStageStatus = "Idle"
            refreshStageTrackerDisplay()
        end
        totalKills = 0
        totalShots = 0
        shotTargetIds = {}
        renderRarityChips()
        renderAnimalList()
        updateHeaderStatus("Running", C.SUCCESS)
        runAutoShootLoop(shootSessionId)
    else
        currentLockedTarget = nil
        totalKills = 0
        totalShots = 0
        shotTargetIds = {}
        updateHeaderStatus("Stopped", C.TEXT)
    end
end))

trackConn(autoFullIndexSwitch.button.MouseButton1Click:Connect(function()
    autoFullIndexRunning = not autoFullIndexRunning
    fullIndexSessionId += 1
    autoFullIndexSwitch.setState(autoFullIndexRunning)
    if autoFullIndexRunning then
        if shootRunning then
            shootRunning = false
            shootSessionId += 1
            startShootSwitch.setState(false)
        end
        currentIndexStageNum = 1
        currentIndexStageName = OrderedStages[1] or "Farm"
        currentIndexStageStatus = "Memulai dari Stage 1"
        lastAppliedStageAimKey = ""
        lastAppliedRatio = -1
        applyAimForStage(currentIndexStageNum, currentIndexStageName, true)
        refreshIndexedAnimalsCache()
        shotTargetIds = {}
        renderAnimalList()
        refreshStageTrackerDisplay()
        updateHeaderStatus(string.format("Auto Full Index (Stage 1: %s)", currentIndexStageName), C.SUCCESS)
        pushShotToast("Auto Full Index", "Bertahap Stage 1 -> Selesai & Aim Auto", C.SUCCESS)
        runAutoFullIndexLoop(fullIndexSessionId)
    else
        currentLockedTarget = nil
        shotTargetIds = {}
        currentIndexStageStatus = "Idle"
        refreshStageTrackerDisplay()
        updateHeaderStatus("Auto Full Index OFF", C.TEXT)
    end
end))

trackConn(autoStageAimSwitch.button.MouseButton1Click:Connect(function()
    CONFIG.AUTO_STAGE_AIM = not CONFIG.AUTO_STAGE_AIM
    autoStageAimSwitch.setState(CONFIG.AUTO_STAGE_AIM)
    if CONFIG.AUTO_STAGE_AIM then
        applyAimForStage(currentIndexStageNum, currentIndexStageName, true)
    end
    refreshStageTrackerDisplay()
end))

trackConn(rarityDropBtn.MouseButton1Click:Connect(function()
    rarityPanel.Visible = not rarityPanel.Visible
    renderRarityChips()
end))

trackConn(sellModeBtn.MouseButton1Click:Connect(function()
    autoSellMode = (autoSellMode == "Rarity") and "All" or "Rarity"
    refreshSellControlsDisplay()
    renderSellRarityChips()
end))

trackConn(sellRarityDropBtn.MouseButton1Click:Connect(function()
    sellRarityPanel.Visible = not sellRarityPanel.Visible
    renderSellRarityChips()
end))

trackConn(autoPowerSwitch.button.MouseButton1Click:Connect(function()
    local now = os.clock()
    if (now - lastPowerToggleClock) < 0.25 then return end
    lastPowerToggleClock = now

    if autoPowerRunning then
        stopAutoPowerNow()
    else
        autoPowerRunning = true
        autoPowerSessionId += 1
        autoPowerSwitch.setState(true)
        updateHeaderStatus("Auto Power ON", C.SUCCESS)
        runAutoPowerLoop(autoPowerSessionId)
    end
end))

trackConn(autoBuyGunSwitch.button.MouseButton1Click:Connect(function()
    autoBuyGunEnabled = not autoBuyGunEnabled
    autoBuyGunSwitch.setState(autoBuyGunEnabled)
    if autoBuyGunEnabled then runAutoBuyBestGun() end
end))

trackConn(autoEquipGunSwitch.button.MouseButton1Click:Connect(function()
    autoEquipGunEnabled = not autoEquipGunEnabled
    autoEquipGunSwitch.setState(autoEquipGunEnabled)
    if autoEquipGunEnabled then runAutoEquipBestGun() end
end))

trackConn(autoTikiSwitch.button.MouseButton1Click:Connect(function()
    autoUpgradeTikiEnabled = not autoUpgradeTikiEnabled
    autoTikiSwitch.setState(autoUpgradeTikiEnabled)
    if autoUpgradeTikiEnabled then runAutoUpgradeTiki() end
end))

trackConn(autoSellSwitch.button.MouseButton1Click:Connect(function()
    if not autoSellRunning and autoSellMode == "Rarity" and getSellRarityCount() == 0 then
        sellRarityPanel.Visible = true
        renderSellRarityChips()
        pushShotToast("Pilih Sell Rarity", "Pilih minimal 1 rarity terlebih dahulu", C.TEXT)
        return
    end
    autoSellRunning = not autoSellRunning
    autoSellSwitch.setState(autoSellRunning)
    if autoSellRunning then runAutoSellCycle() end
end))

trackConn(shootAnimModeBtn.MouseButton1Click:Connect(function()
    CONFIG.SHOOT_ANIM_MODE = isNoAnimationShoot() and "Animation" or "No Animation"
    refreshShootAnimModeDisplay()
    pushShotToast("Shoot Anim Mode", "Mode aktif: " .. CONFIG.SHOOT_ANIM_MODE, C.ACCENT_CYAN)
end))

trackConn(fxSwitch.button.MouseButton1Click:Connect(function()
    CONFIG.SEND_SHOT_FX = not CONFIG.SEND_SHOT_FX
    fxSwitch.setState(CONFIG.SEND_SHOT_FX)
end))

trackConn(searchInput:GetPropertyChangedSignal("Text"):Connect(renderAnimalList))
trackConn(clearSelBtn.MouseButton1Click:Connect(function()
    selectedSpecies = {}
    selectedTiers = {}
    renderRarityChips()
    renderAnimalList()
end))

for _, fn in ipairs({ refreshSellControlsDisplay, renderRarityChips, renderSellRarityChips, renderAnimalList, refreshStageTrackerDisplay }) do
    local ok, err = pcall(fn)
    if not ok then warn("[RAMHub] render awal gagal:", err) end
end

for _, tbl in ipairs({ gEnv, _G }) do
    if type(tbl) == "table" then
        tbl.ShootForPetsShutdown = function()
            isShuttingDown = true
            shootRunning = false
            shootSessionId += 1
            autoFullIndexRunning = false
            fullIndexSessionId += 1
            autoPowerRunning = false
            autoPowerSessionId += 1
            autoBuyGunEnabled = false
            autoEquipGunEnabled = false
            autoUpgradeTikiEnabled = false
            autoSellRunning = false
            currentLockedTarget = nil
            for _, c in ipairs(connections) do
                pcall(function() c:Disconnect() end)
            end
            table.clear(connections)
            if telemetryConn then pcall(function() telemetryConn:Disconnect() end) end
            if spawnConn then pcall(function() spawnConn:Disconnect() end) end
            if announceConn then pcall(function() announceConn:Disconnect() end) end
            if unlockedAttrConn then pcall(function() unlockedAttrConn:Disconnect() end) end
            pcall(function() if gui then gui:Destroy() end end)
        end
    end
end
