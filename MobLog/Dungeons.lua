-- SPDX-License-Identifier: GPL-2.0-or-later
-- Copyright (C) 2026 MobLog contributors
local _, ML = ...
local Style = ML.JournalStyle
local page, search, gallery, directory, sheet, encounters, details
local pageTitle, pageMeta, listTitle, heading, summary, portrait
local questScroll, questList, routeMap, routePoint
local questStops, questLinks, questSections = {}, {}, {}
local questChainRoot, questFaction
local chainLayout = {width = 247, height = 293, stride = 75, nodeHeight = 56}
local questIcons = {"Interface\\GossipFrame\\AvailableQuestIcon", "Interface\\GossipFrame\\ActiveQuestIcon"}
local questRowHeight = 63
local encounterStride = 77
local finishedQuestColor = {0.50, 0.92, 0.55}
local questStatusNames = {completed = "Completed", accepted = "Accepted", ready = "Ready to turn in"}
local lootTab, questsTab, mapTab, openMob, empty, directoryEmpty
local mapPanel, mapViewport, mapCanvas, mapEmpty, floorName, mapList, mapLegend
local floorButtons, mapQuestPins, mapLinks = {}, {}, {}
local mapView = {zoom = 1, x = 0, y = 0, showQuests = true, followFloor = true, showBossList = true}
local mapPins = {}
local bossPinSize = 26
local selectedInstance, selectedBoss, selectedQuest, selectedFloor
local filter, mode = "all", "loot"
local filterButtons = {}
local instances
local coinInstanceKeys, instanceCards = {}, {}
local questSummaries = {}
local questFactions = {"Horde", "Alliance"}
local loggedCoins, currentCoins = {}, {}
local coinHistory, coinHistoryCount, coinRefreshQueued
local visibleDetails, requestedItems, requestedQuests = {}, {}, {}
local fallbackNPCs = {}
local metadataRefresh
local cardStride = 133
local cardColumns = 3
local paper = {0.14, 0.105, 0.075, 1}
local quiet = {0.80, 0.73, 0.62}
local questInk = {0.17, 0.105, 0.055}
local questMuted = {0.33, 0.23, 0.14}
local questCard = {0.98, 0.91, 0.78, 0.38}

local filtersList = {
    {key = "all", label = "All"},
    {key = "dungeon", label = "Dungeons"},
    {key = "raid", label = "Raids"},
}

-- Blizzard loading screens, keyed by Forever's instance catalog IDs.
local foreverCovers = {
    [63] = 131833, -- The Deadmines
    [64] = 131869, -- Shadowfang Keep
    [226] = 131862, -- Ragefire Chasm
    [227] = 131823, -- Blackfathom Deeps
    [228] = 131824, -- Blackrock Depths
    [229] = 131825, -- Blackrock Spire
    [230] = 131835, -- Dire Maul
    [231] = 131841, -- Gnomeregan
    [232] = 131850, -- Maraudon
    [233] = 131864, -- Razorfen Downs
    [234] = 131865, -- Razorfen Kraul
    [236] = 131871, -- Stratholme
    [237] = 131872, -- Sunken Temple
    [238] = 131870, -- The Stockade
    [239] = 131876, -- Uldaman
    [240] = 131882, -- Wailing Caverns
    [241] = 131885, -- Zul'Farrak
    [246] = 131868, -- Scholomance
    [316] = 131852, -- Scarlet Monastery
    [2959] = 7963775, -- City of Dalaran
    [2970] = 7963741, -- The Drowned City
    [2974] = 7963784, -- Blackmaw Hold
    [2981] = 7963778, -- Hyjal Summit
    [2994] = 7963734, -- Alcaz Prison
    [2998] = 7963777, -- Excavation Site: Wetlands
    [2999] = 7963782, -- Ruins of Lordaeron
    [3001] = 7963783, -- The Shaper's Terrace
    [3039] = 7963780, -- Krol'dok Stronghold
    [3065] = 7963781, -- The Hall of Thanes (Old Ironforge)
    [78790] = 7963774, -- The Barrow Deeps
}

local function ReadValue(read, id, ...)
    if not read or id == 0 then return end
    local ok, value = pcall(read, id, ...)
    if ok then return ML.Public(value) end
end

local function ReadName(read, id)
    local value = ReadValue(read, id)
    if type(value) == "string" and value ~= "" then return value end
end

local function MapName(id)
    local info = ML.Public(C_Map.GetMapInfo(id))
    return type(info) == "table" and ML.Public(info.name)
end

local function RetailDungeonLevels()
    local byMap, byName = {}, {}
    if ML.IsForever or not GetLFDChoiceOrder or not GetLFGDungeonInfo then return byMap, byName end
    local ok, choices = pcall(GetLFDChoiceOrder)
    choices = ok and ML.Public(choices)
    if type(choices) ~= "table" then return byMap, byName end
    local function Remember(index, key, low, high)
        if not index[key] or low < index[key][1] then index[key] = {low, high} end
    end
    for _, choice in ipairs(choices) do
        choice = ML.Public(choice)
        if type(choice) == "number" then
            local loaded, name, _, _, low, high, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, map =
                pcall(GetLFGDungeonInfo, choice)
            if loaded then
                name, low, high, map = ML.Public(name), ML.Public(low), ML.Public(high), ML.Public(map)
                if type(low) == "number" and low > 0 then
                    high = type(high) == "number" and high or 0
                    if type(map) == "number" and map > 0 then Remember(byMap, map, low, high) end
                    if type(name) == "string" and name ~= "" then Remember(byName, name, low, high) end
                end
            end
        end
    end
    return byMap, byName
end

local function IndexCoinName(kind, name, id)
    if not name or name == "" then return end
    local key = kind .. ":name:" .. name:lower()
    local previous = coinInstanceKeys[key]
    coinInstanceKeys[key] = (previous == nil or previous == id) and id or false
end

local function IndexInstances()
    if instances then return end
    instances = {}
    local levelsByMap, levelsByName = RetailDungeonLevels()
    for _, entry in ipairs(ML.DungeonIndex) do
        local id, fallback, raid, map, area, server, level, bossEntries, quests = unpack(entry)
        local name = (not ML.IsForever and ReadName(EJ_GetInstanceInfo, id))
            or ReadName(C_Map and C_Map.GetAreaInfo, area)
            or (fallback ~= "" and fallback)
            or ReadName(C_Map and C_Map.GetMapInfo and MapName, map)
        local levels = not raid and (levelsByMap[server] or levelsByName[name])
        local row = {id = id, name = name or ("Instance #" .. id), raid = raid,
            server = server, level = levels and levels[1] or level, encounters = bossEntries, quests = quests, map = map,
            icon = entry[10], maxLevel = levels and levels[2] or entry[12] or 0, entrances = entry[13] or {}}
        instances[#instances + 1] = row
        local kind = raid and "raid" or "dungeon"
        if server > 0 then coinInstanceKeys[kind .. ":" .. server] = id end
        IndexCoinName(kind, name, id)
        IndexCoinName(kind, fallback, id)
    end
    table.sort(instances, function(a, b)
        local aLevel = a.level > 0 and a.level or math.huge
        local bLevel = b.level > 0 and b.level or math.huge
        if aLevel ~= bLevel then return aLevel < bLevel end
        if a.name == b.name then return a.id < b.id end
        return a.name < b.name
    end)
end

local function CollectInstanceCoins(totals, session)
    for key, place in pairs(session.goldLocations or {}) do
        local kind = place.kind
        if kind == "dungeon" or kind == "raid" then
            local amount = place.sources and place.sources[kind]
            local id = coinInstanceKeys[key]
                or (type(place.name) == "string" and coinInstanceKeys[kind .. ":name:" .. place.name:lower()])
            if id and type(amount) == "number" and amount > 0 then
                totals[id] = (totals[id] or 0) + amount
            end
        end
    end
end

local function ReadInstanceCoins()
    local history = ML.GetSessionHistory()
    if history ~= coinHistory or #history ~= coinHistoryCount then
        loggedCoins = {}
        for _, session in ipairs(history) do CollectInstanceCoins(loggedCoins, session) end
        coinHistory, coinHistoryCount = history, #history
    end
    currentCoins = {}
    local session = ML.sessionReport
    if session and not session.ended then CollectInstanceCoins(currentCoins, session) end
end

local function InstanceCoins(instance)
    return (loggedCoins[instance.id] or 0) + (currentCoins[instance.id] or 0)
end

local function UpdateCoinBadge(card)
    if not card.instance then return end
    local amount = InstanceCoins(card.instance)
    if card.coinAmount == amount then return end
    card.coinAmount = amount
    card.coinText:SetText("Loot  " .. ML.SessionMoneyText(amount, nil, 10))
    card.coinBadge:SetWidth(math.ceil(card.coinText:GetStringWidth()) + 15)
end

function ML.RefreshDungeonCoins()
    if not gallery or not gallery:IsVisible() or coinRefreshQueued then return end
    coinRefreshQueued = true
    C_Timer.After(0, function()
        coinRefreshQueued = nil
        if not gallery:IsVisible() then return end
        ReadInstanceCoins()
        for _, card in ipairs(instanceCards) do
            if card:IsVisible() then UpdateCoinBadge(card) end
        end
    end)
end

local function SetCover(texture, instance, header)
    local loadingScreen = ML.IsForever and foreverCovers[instance.id]
    if loadingScreen and texture:SetTexture(loadingScreen) then
        if header then
            texture:SetTexCoord(0.02, 0.98, 0.46, 0.57)
        else
            texture:SetTexCoord(0.02, 0.98, 0.24, 0.82)
        end
        texture:Show()
        return true
    end

    if instance.id == 760 then
        local art = header and 1396463 or 1396589
        if texture:SetTexture(art) then
            if header then
                texture:SetTexCoord(0.02, 0.98, 0.40, 0.56)
            else
                -- The journal button artwork occupies the upper-left part of the texture.
                texture:SetTexCoord(0.025, 0.655, 0.06, 0.65)
            end
            texture:Show()
            return true
        end
    end

    if instance.journalArt == nil then
        instance.journalArt = false
        if EJ_GetInstanceInfo and (not ML.IsForever or instance.id < 1000) then
            local ok, _, _, background = pcall(EJ_GetInstanceInfo, instance.id)
            background = ok and ML.Public(background)
            if type(background) == "number" and background > 0 then instance.journalArt = background end
        end
    end
    local shown = instance.journalArt and texture:SetTexture(instance.journalArt)
    texture:SetShown(shown == true)
    if shown then
        texture:SetTexCoord(0.055, 0.945, 0.25, 0.75)
    end
    return shown
end

local function InstanceMeta(instance)
    local kind = instance.raid and "Raid" or "Dungeon"
    if instance.maxLevel > instance.level then
        return kind .. (" · Level %d–%d"):format(instance.level, instance.maxLevel)
    end
    return instance.level > 0 and (kind .. " · Level " .. instance.level) or kind
end

local function CatalogNPC(id)
    local data = ML.TrinityData
    return data and data.ready and data.npcs[id]
end

local function NPCName(id, lookup)
    local mob = ML.db.mobs[id]
    if mob and not ML.UnknownName(mob.name, id) then return mob.name end
    local npc = CatalogNPC(id)
    if npc and npc[1] ~= "" then return npc[1] end
    if ML.DungeonNPCNames and ML.DungeonNPCNames[id] then return ML.DungeonNPCNames[id] end
    if lookup and not InCombatLockdown() and not (IsInInstance and ML.Public(IsInInstance()) ~= false)
        and fallbackNPCs[id] == nil then
        fallbackNPCs[id] = ML.LookupNPCName(id) or false
    end
    return fallbackNPCs[id]
end

local function BossName(boss, lookup)
    local id, label, members = unpack(boss)
    if label ~= "" then return label end
    if not ML.IsForever and id > 0 then
        local name = ReadName(EJ_GetEncounterInfo, id)
        if name then return name end
    end
    for _, npc in ipairs(members) do
        local name = NPCName(npc, lookup)
        if name then return name end
    end
    return #members > 0 and ("NPC #" .. members[1]) or ("Encounter #" .. id)
end

local function BestiaryNPC(boss)
    for _, id in ipairs(boss and boss[3] or {}) do
        if ML.db.mobs[id] or CatalogNPC(id) then return id end
    end
end

local function BossDisplay(boss)
    for _, npc in ipairs(boss[3]) do
        local observed = ML.db.mobs[npc]
        local display = observed and ML.SelectedDisplay(observed)
        if not display then
            local catalog = CatalogNPC(npc)
            display = (ML.DungeonPortraits and ML.DungeonPortraits[npc]) or (catalog and catalog[4][1])
        end
        if type(display) == "number" and display > 0 then return display end
    end
    if not ML.IsForever and EJ_GetCreatureInfo and boss[1] > 0 then
        local ok, _, _, _, display = pcall(EJ_GetCreatureInfo, 1, boss[1])
        display = ok and ML.Public(display)
        if type(display) == "number" and display > 0 then return display end
    end
end

local function SetBossIcon(icon, boss)
    local display = BossDisplay(boss)
    if icon.boss == boss and icon.display == display then return end
    icon.boss, icon.display = boss, display
    icon:SetTexture("Interface\\EncounterJournal\\UI-EJ-BOSS-Default")
    if display and SetPortraitTextureFromCreatureDisplayID then
        pcall(SetPortraitTextureFromCreatureDisplayID, icon, display)
    end
end

local function UpdateEncounterPortrait(frame, boss, npc)
    local mob = npc and ML.GetMob(npc)
    if not mob or not ML.SelectedDisplay(mob) then
        local display = BossDisplay(boss)
        if display or not mob then
            mob = {
                id = npc or boss[3][1] or -boss[1], displayID = display, catalogOnly = true,
                classification = mob and mob.classification, boss = boss[1] > 0,
            }
        end
    end
    ML.UpdateMobPortrait(frame, mob)
    if not ML.SelectedDisplay(mob) then
        frame.icon:SetTexture("Interface\\EncounterJournal\\UI-EJ-BOSS-Default")
    end
end

local function RecordedKills(boss)
    local count = 0
    for _, id in ipairs(boss[3]) do
        local mob = ML.db.mobs[id]
        count = count + (mob and mob.count or 0)
    end
    return count
end

local function LootRows(boss)
    local rows, byItem = {}, {}
    for _, id in ipairs(boss and boss[4] or {}) do
        byItem[id] = {id = id, amount = 0}
    end
    for _, npc in ipairs(boss and boss[3] or {}) do
        for _, id in ipairs(ML.CatalogMobDrops(npc)) do
            local row = byItem[id] or {id = id, amount = 0}
            row.npc = row.npc or npc
            byItem[id] = row
        end
        local mob = ML.db.mobs[npc]
        for id, drop in pairs(mob and mob.items or {}) do
            local row = byItem[id] or {id = id, amount = 0}
            row.amount = row.amount + (drop.quantity or 0)
            row.name = row.name or drop.name
            row.icon = row.icon or drop.icon
            row.link = row.link or drop.link
            byItem[id] = row
        end
    end
    for _, row in pairs(byItem) do rows[#rows + 1] = row end
    table.sort(rows, function(a, b)
        if (a.amount > 0) ~= (b.amount > 0) then return a.amount > 0 end
        return a.id < b.id
    end)
    return rows
end

local function RequestQuest(id)
    if C_QuestLog and C_QuestLog.RequestLoadQuestByID and not requestedQuests[id] and not InCombatLockdown() then
        requestedQuests[id] = pcall(C_QuestLog.RequestLoadQuestByID, id)
    end
end

local function QuestName(id)
    local log = C_QuestLog
    local name = ReadName(log and log.GetTitleForQuestID, id)
    if name then return name end
    RequestQuest(id)
    local entry = ML.DungeonQuests[id]
    if entry and entry[18] then
        local item = ML.LocalItemName(entry[18], true)
        if item then return "Create " .. item end
        requestedItems[entry[18]] = true
    end
    return "Quest #" .. id
end

local function QuestItemIcon(id)
    return ReadValue(C_Item and C_Item.GetItemIconByID or GetItemIcon, id)
        or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function ItemName(entry)
    if not entry.name then
        local readable = ML.LocalItemName(entry.id, false)
        if readable then entry.name = readable
        elseif not requestedItems[entry.id] and not InCombatLockdown() then
            requestedItems[entry.id] = true
            entry.name = ML.LocalItemName(entry.id, true)
        end
    end
    return entry.name or ("Item #" .. entry.id)
end

local function QuestReference(reference)
    local kind, id, count = unpack(reference)
    local label
    if kind == "n" then
        label = NPCName(id, true) or ("NPC #" .. id)
    elseif kind == "o" then
        label = "Object #" .. id
    else
        label = ItemName({id = id})
    end
    return count and count > 1 and (count .. " × " .. label) or label
end

local function QuestStatus(id)
    local log = C_QuestLog
    if ReadValue(log and log.ReadyForTurnIn, id) == true then return "ready" end
    if ReadValue(log and log.IsOnQuest, id) == true then return "accepted" end
    local index = ReadValue(log and log.GetLogIndexForQuestID or GetQuestLogIndexByID, id)
    if type(index) == "number" and index > 0 then return "accepted" end
    if ReadValue(log and log.IsQuestFlaggedCompleted, id) == true then return "completed" end
end

local function QuestMeta(id, status)
    local entry = ML.DungeonQuests[id]
    local parts = {}
    if entry and entry[1] > 0 then parts[#parts + 1] = "Available at level " .. entry[1] end
    if entry and entry[2] == 1 then parts[#parts + 1] = "Horde"
    elseif entry and entry[2] == 2 then parts[#parts + 1] = "Alliance" end
    if status then parts[#parts + 1] = questStatusNames[status] end
    return #parts > 0 and table.concat(parts, "  ·  ") or ("Quest #" .. id)
end

local function QuestMatchesFaction(id, faction)
    local entry = ML.DungeonQuests[id]
    if not entry then return false end
    local side = entry[2]
    return not faction or side == 0
        or side == 1 and faction == "Horde" or side == 2 and faction == "Alliance"
end

local function PlayerQuestFaction()
    local faction = UnitFactionGroup and ML.Public(UnitFactionGroup("player"))
    if faction == "Alliance" or faction == "Horde" then return faction end
end

local function SetFactionIcon(icon, faction)
    local atlas = "UI-HUD-UnitFrame-SmallCircle-" .. faction
    if ReadValue(C_Texture and C_Texture.GetAtlasInfo, atlas) then
        icon:SetAtlas(atlas)
    else
        icon:SetTexture("Interface\\Timer\\" .. faction .. "-Logo")
    end
end

local function QuestSummary(instance)
    local home = PlayerQuestFaction()
    local summary = questSummaries[instance.id]
    if summary and summary.home == home then return summary end
    summary = {home = home, shared = 0, Alliance = 0, Horde = 0}
    if home and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
        summary.completed = 0
    end
    for _, id in ipairs(instance.quests) do
        local quest = ML.DungeonQuests[id]
        if quest then
            local faction = questFactions[quest[2]] or "shared"
            summary[faction] = summary[faction] + 1
            if summary.completed and (faction == home or faction == "shared") and QuestStatus(id) == "completed" then
                summary.completed = summary.completed + 1
            end
        end
    end
    questSummaries[instance.id] = summary
    return summary
end

local function QuestCountText(total, completed)
    if completed then return ("%d done  ·  %d open"):format(completed, total - completed) end
    return ("%d %s"):format(total, total == 1 and "quest" or "quests")
end

local function FactionQuestCount(summary, faction)
    return QuestCountText(summary[faction] + summary.shared, faction == summary.home and summary.completed)
end

local function UpdateCardQuests(card)
    local summary = QuestSummary(card.instance)
    local hasQuests = summary.Alliance + summary.Horde + summary.shared > 0
    card.noQuests:SetShown(not hasQuests)
    for faction, badge in pairs(card.questBadges) do
        badge:SetShown(hasQuests)
        badge.text:SetText(FactionQuestCount(summary, faction))
        badge.text:SetTextColor(unpack(faction == summary.home and Style.gold or quiet))
    end
end

local function QuestDetails(id)
    local entry = ML.DungeonQuests[id] or {}
    local log = C_QuestLog
    local description, objectiveText
    local index = ReadValue(log and log.GetLogIndexForQuestID or GetQuestLogIndexByID, id)
    if GetQuestLogQuestText and type(index) == "number" and index > 0 then
        local ok, text, objectives = pcall(GetQuestLogQuestText, index)
        if ok then description, objectiveText = ML.Public(text), ML.Public(objectives) end
    end
    local objectives = ReadValue(log and log.GetQuestObjectives, id)
    local tasks = {}
    if type(objectives) == "table" then
        for _, objective in ipairs(objectives) do
            objective = ML.Public(objective)
            local label = type(objective) == "table" and ML.Public(objective.text)
            if type(label) == "string" and label ~= "" then
                local name, have, need = label:match("^(.-):%s*(%d+)%s*/%s*(%d+)%s*$")
                local fulfilled = ML.Public(objective.numFulfilled)
                local required = ML.Public(objective.numRequired)
                tasks[#tasks + 1] = {
                    text = name and name ~= "" and name or label,
                    have = type(fulfilled) == "number" and fulfilled or tonumber(have),
                    need = type(required) == "number" and required > 0 and required or tonumber(need),
                    kind = ML.Public(objective.type),
                    itemID = tonumber(label:match("|Hitem:(%d+)")),
                    finished = ML.Public(objective.finished) == true,
                }
            end
        end
    end
    local objectivesLabel, goal = "Objectives", nil
    if type(objectiveText) == "string" and objectiveText ~= "" then
        goal = objectiveText
    elseif entry[9] and entry[9] ~= "" then
        goal = entry[9]
    elseif entry[13] and entry[13] ~= "" then
        goal, objectivesLabel = entry[13], "Objectives (Classic reference)"
    end
    if type(description) ~= "string" or description == "" then
        description = entry[8]
    end
    return tasks, goal, objectivesLabel, description
end

local function QuestObjectiveItems(quest, tasks)
    local items, byID, names = {}, {}, {}
    local function Add(id, amount, classic)
        if byID[id] then return byID[id] end
        local item = {id = id, need = amount, classic = classic}
        item.name = ReadName(C_Item and C_Item.GetItemNameByID, id) or ItemName(item)
        items[#items + 1] = item
        byID[id] = item
        return item
    end
    for _, index in ipairs({7, 11}) do
        for _, ref in ipairs(quest[index]) do
            if ref[1] == "i" then Add(ref[2], ref[3], index == 11) end
        end
    end
    for _, item in ipairs(items) do
        if names[item.name] == nil then names[item.name] = item else names[item.name] = false end
    end
    local other = {}
    for _, task in ipairs(tasks) do
        local itemObjective = type(task.kind) == "string" and task.kind:lower() == "item"
        local item = task.itemID and Add(task.itemID) or (itemObjective and names[task.text])
        if item and not item.bound then
            item.bound = true
            item.have, item.need = task.have, task.need or item.need
            item.finished = task.finished
            item.classic = nil
        else
            other[#other + 1] = task
        end
    end
    return items, other
end

local function DungeonMapInfo(id)
    local info = ReadValue(C_Map and C_Map.GetMapInfo, id)
    local mapType = type(info) == "table" and ML.Public(info.mapType)
    if Enum and Enum.UIMapType and mapType == Enum.UIMapType.Dungeon then return info end
end

local function MapLayers(id, zone)
    local info = ReadValue(C_Map and C_Map.GetMapInfo, id)
    if type(info) ~= "table" or not C_Map.GetMapArtLayers or not C_Map.GetMapArtLayerTextures then return end
    if not zone and not DungeonMapInfo(id) then return end
    local layers = ReadValue(C_Map.GetMapArtLayers, id)
    local layer = type(layers) == "table" and ML.Public(layers[1])
    if type(layer) ~= "table" then return end
    local width, height = ML.Public(layer.layerWidth), ML.Public(layer.layerHeight)
    local tileWidth, tileHeight = ML.Public(layer.tileWidth), ML.Public(layer.tileHeight)
    for _, value in ipairs({width or false, height or false, tileWidth or false, tileHeight or false}) do
        if type(value) ~= "number" or value <= 0 then return end
    end
    local textures = ReadValue(C_Map.GetMapArtLayerTextures, id, 1)
    local count = math.ceil(width / tileWidth) * math.ceil(height / tileHeight)
    if type(textures) ~= "table" or count > 128 or #textures ~= count then return end
    local tiles = {}
    for i = 1, count do
        local texture = ML.Public(textures[i])
        if type(texture) ~= "number" or texture <= 0 then return end
        tiles[i] = texture
    end
    return {id = id, name = ML.Public(info.name), width = width, height = height,
        tileWidth = tileWidth, tileHeight = tileHeight, tiles = tiles}
end

local function InstanceFloors(instance)
    if instance.floors then return instance.floors end
    local floors = {}
    local legacy = ML.IsForever and ML.DungeonMapFloors[instance.server]
    local minimap = ML.IsForever and ML.DungeonMinimapFloors[instance.server]
    if minimap then
        for index, entry in ipairs(minimap) do
            local mapID = entry[5]
            local info = mapID and DungeonMapInfo(mapID)
            floors[index] = {
                id = info and mapID, name = (info and ML.Public(info.name)) or entry[1] or instance.name,
                width = 1002, height = 668, minimap = true, tiles = entry[2], passages = entry[3],
                paths = entry[4] and #entry[4] > 0 and entry[4] or nil, rooms = entry[6],
            }
        end
    elseif legacy then
        for _, entry in ipairs(legacy) do
            local info = DungeonMapInfo(entry[1])
            floors[#floors + 1] = {
                id = entry[1], name = info and ML.Public(info.name) or entry[2],
                width = 1002, height = 668, tileWidth = 256, tileHeight = 256, tiles = entry[3],
            }
        end
    elseif instance.map > 0 and C_Map and C_Map.GetMapArtLayers and C_Map.GetMapArtLayerTextures
        and DungeonMapInfo(instance.map) then
        local groupID = ReadValue(C_Map.GetMapGroupID, instance.map)
        local members = type(groupID) == "number" and ReadValue(C_Map.GetMapGroupMembersInfo, groupID)
        if type(members) == "table" then
            local maps = {}
            for _, member in ipairs(members) do
                member = ML.Public(member)
                local mapID = type(member) == "table" and ML.Public(member.mapID)
                if type(mapID) == "number" then
                    maps[#maps + 1] = {id = mapID, order = ML.Public(member.relativeHeightIndex) or 0}
                end
            end
            table.sort(maps, function(a, b)
                return a.order == b.order and a.id < b.id or a.order < b.order
            end)
            for _, map in ipairs(maps) do
                local floor = MapLayers(map.id)
                if floor then floors[#floors + 1] = floor end
            end
        end
        if #floors == 0 then floors[1] = MapLayers(instance.map) end
    end
    instance.positions = {}
    if legacy or minimap then
        for _, boss in ipairs(instance.encounters) do instance.positions[boss[1]] = boss[5] end
    elseif C_EncounterJournal and C_EncounterJournal.GetEncountersOnMap then
        for index, floor in ipairs(floors) do
            local pins = ReadValue(C_EncounterJournal.GetEncountersOnMap, floor.id)
            for _, pin in ipairs(type(pins) == "table" and pins or {}) do
                pin = ML.Public(pin)
                if type(pin) == "table" then
                    local id, x, y = ML.Public(pin.encounterID), ML.Public(pin.mapX), ML.Public(pin.mapY)
                    if type(id) == "number" and type(x) == "number" and type(y) == "number"
                        and x > 0 and x < 1 and y > 0 and y < 1 then
                        instance.positions[id] = {index, x, y}
                    end
                end
            end
        end
    end
    if #floors == 0 then
        local maps = {}
        for _, point in ipairs(instance.entrances) do
            local mapID = point[1]
            local floor = maps[mapID]
            if floor == nil then
                floor = MapLayers(mapID, true)
                maps[mapID] = floor or false
                if floor then
                    floor.entrances = {}
                    floors[#floors + 1] = floor
                end
            end
            if floor then
                floor.entrances[#floor.entrances + 1] = {point[2] / 100, point[3] / 100}
            end
        end
    end
    instance.floors = floors
    return floors
end

local function DrawRoomPlan(canvas, floor, scale)
    if not floor.rooms and not canvas.roomLines then return false end
    local lines = canvas.roomLines or {}
    canvas.roomLines = lines
    local count = 0
    if canvas.CreateLine then
        for _, room in ipairs(floor.rooms or {}) do
            local x, y, width, height, angle = unpack(room)
            local centerX, centerY = x * floor.width * scale, y * floor.height * scale
            local half = width * scale / 2
            local dx, dy = math.cos(angle) * half, math.sin(angle) * half
            local line = lines[count + 1] or canvas:CreateLine(nil, "BACKGROUND")
            count = count + 1
            lines[count] = line
            line:SetStartPoint("TOPLEFT", canvas, centerX - dx, -centerY + dy)
            line:SetEndPoint("TOPLEFT", canvas, centerX + dx, -centerY - dy)
            line:SetThickness(height * scale)
            line:SetColorTexture(0.52, 0.39, 0.28, 1)
            line:Show()
        end
    end
    for i = count + 1, #lines do lines[i]:Hide() end
    return count > 0
end

local function DrawFloorPaths(canvas, paths, width, height, roomPlan)
    if not paths and not canvas.pathLines then return false end
    local lines = canvas.pathLines or {}
    canvas.pathLines = lines
    local count = 0
    if canvas.CreateLine then
        for pathIndex, path in ipairs(paths or {}) do
            for i = 1, #path - 3, 2 do
                count = count + 1
                local line = lines[count] or canvas:CreateLine(nil, "BORDER")
                lines[count] = line
                line:SetColorTexture(0.98, 0.77, 0.39, roomPlan and 0.60 or pathIndex == 1 and 0.95 or 0.60)
                line:SetThickness(roomPlan and 2 or pathIndex == 1 and 3.2 or 2.4)
                line:SetStartPoint("TOPLEFT", canvas, path[i] * width, -path[i + 1] * height)
                line:SetEndPoint("TOPLEFT", canvas, path[i + 2] * width, -path[i + 3] * height)
                line:Show()
            end
        end
    end
    for i = count + 1, #lines do lines[i]:Hide() end
    return count > 0
end

local function DrawTiles(canvas, floor, width, height)
    local scale = math.min(width / floor.width, height / floor.height)
    canvas:SetSize(floor.width * scale, floor.height * scale)
    local columns = not floor.minimap and math.ceil(floor.width / floor.tileWidth)
    local anyTile = false
    for index, file in ipairs(floor.tiles) do
        local tile = canvas.tiles[index] or canvas:CreateTexture(nil, "ARTWORK")
        canvas.tiles[index] = tile
        local x, y, w, h
        local shown = true
        if floor.minimap then
            x, y, w, h = unpack(file, 2, 5)
            shown = tile:SetTexture(file[1], "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR") ~= false
            tile:SetTexCoord(unpack(file, 6, 13))
            tile:SetDrawLayer("ARTWORK", file[14])
        else
            x = ((index - 1) % columns) * floor.tileWidth
            y = math.floor((index - 1) / columns) * floor.tileHeight
            w = math.min(floor.tileWidth, floor.width - x)
            h = math.min(floor.tileHeight, floor.height - y)
            tile:SetTexture(file)
            tile:SetTexCoord(0, w / floor.tileWidth, 0, h / floor.tileHeight)
            tile:SetDrawLayer("ARTWORK", 0)
        end
        tile:SetPoint("TOPLEFT", canvas, "TOPLEFT", x * scale, -y * scale)
        tile:SetSize(w * scale, h * scale)
        tile:SetShown(shown)
        anyTile = anyTile or shown
    end
    for index = #floor.tiles + 1, #canvas.tiles do canvas.tiles[index]:Hide() end
    local roomPlan = DrawRoomPlan(canvas, floor, scale)
    local drawnPaths = DrawFloorPaths(canvas, floor.paths, floor.width * scale, floor.height * scale, roomPlan)
    return anyTile or roomPlan or drawnPaths
end

local function MapVectorXY(position)
    position = ML.Public(position)
    local kind = type(position)
    if (kind == "table" or kind == "userdata") and position.GetXY then
        local ok, x, y = pcall(position.GetXY, position)
        if ok then
            x, y = ML.Public(x), ML.Public(y)
            if type(x) == "number" and type(y) == "number" then
                return x, y
            end
        end
    end
end

local function NormalizedMapXY(position)
    local x, y = MapVectorXY(position)
    if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 and (x ~= 0 or y ~= 0) then return x, y end
end

local function PlayerMapXY(mapID)
    if not mapID then return end
    return NormalizedMapXY(ReadValue(C_Map and C_Map.GetPlayerMapPosition, mapID, "player"))
end

local function ProjectPlayerXY(mapID, playerMap, instance)
    local singleFloor = instance and instance.server > 0 and #instance.floors == 1
    if playerMap ~= mapID and not singleFloor then return end
    if not (UnitPosition and CreateVector2D and C_Map and C_Map.GetMapPosFromWorldPos
        and C_Map.GetWorldPosFromMapPos) then return end
    local ok, x, y, _, world = pcall(UnitPosition, "player")
    if not ok then return end
    x, y, world = ML.Public(x), ML.Public(y), ML.Public(world)
    if type(x) ~= "number" or type(y) ~= "number" or type(world) ~= "number"
        or (playerMap ~= mapID and instance.server ~= world) then return end
    local projected, returnedMap, point = pcall(C_Map.GetMapPosFromWorldPos, world, CreateVector2D(x, y), mapID)
    if not projected or ML.Public(returnedMap) ~= mapID then return end
    local px, py = NormalizedMapXY(point)
    if not px then return end
    local checked, backWorld, backPoint = pcall(C_Map.GetWorldPosFromMapPos, mapID, point)
    if not checked or ML.Public(backWorld) ~= world then return end
    local bx, by = MapVectorXY(backPoint)
    if bx and (bx - x)^2 + (by - y)^2 <= 1 then return px, py end
end

local function NativePlayerDot(canvas, mapID)
    if canvas.nativePlayerDot ~= nil then return canvas.nativePlayerDot end
    if InCombatLockdown() then return end
    canvas.nativePlayerDot = false
    local ok, frame = pcall(CreateFrame, "UnitPositionFrame", nil, canvas)
    if not ok or not frame then return end
    frame:Hide()
    if not frame.SetUiMapID or not frame.AddUnit or not frame.FinalizeUnits then return end
    frame:SetAllPoints(canvas)
    frame:SetFrameLevel(canvas:GetFrameLevel() + 8)
    frame:EnableMouse(false)
    if not pcall(frame.SetUiMapID, frame, mapID) then return end
    local added = pcall(frame.AddUnit, frame, "player", "WhiteCircle-RaidBlips", 15, 15, 0.21, 0.83, 1, 1, 1, false)
    if added and pcall(frame.FinalizeUnits, frame) then
        canvas.nativePlayerDot = frame
        frame.boundMap = mapID
    end
    return canvas.nativePlayerDot
end

local function UpdatePlayerDot(canvas)
    local dot, mapID = canvas.playerDot, canvas.displayedMap
    local nativeDot = canvas.nativePlayerDot
    local otherFloor, instance = false, canvas.instance
    local playerMap = mapID and ReadValue(C_Map and C_Map.GetBestMapForUnit, "player")
    if mapID and instance then
        for _, floor in ipairs(instance.floors) do
            if floor.id == playerMap and playerMap ~= mapID then otherFloor = true; break end
        end
    end
    if not mapID or otherFloor then
        dot:Hide()
        if nativeDot then nativeDot:Hide() end
        return playerMap
    end

    -- C_Map can provide a point for the requested map even when the best map
    -- for the player is a different map or the client does not report one.
    local x, y = PlayerMapXY(mapID)
    if not x then x, y = ProjectPlayerXY(mapID, playerMap, instance) end
    if x then
        dot:SetPoint("CENTER", canvas, "TOPLEFT", x * canvas:GetWidth(), -y * canvas:GetHeight())
        dot:Show()
        if nativeDot then nativeDot:Hide() end
        return playerMap
    end
    dot:Hide()

    -- Use the same native renderer as the world map when Lua has no coordinates.
    nativeDot = NativePlayerDot(canvas, mapID)
    if nativeDot and nativeDot.boundMap ~= mapID then
        if pcall(nativeDot.SetUiMapID, nativeDot, mapID) then nativeDot.boundMap = mapID end
    end
    if nativeDot then nativeDot:SetShown(nativeDot.boundMap == mapID) end
    return playerMap
end

local function MaskCircle(parent, texture)
    local mask = parent:CreateMaskTexture()
    mask:SetAtlas("CircleMask")
    mask:SetAllPoints(texture)
    texture:AddMaskTexture(mask)
end

local function AddPlayerDot(canvas)
    local dot = CreateFrame("Frame", nil, canvas)
    dot:SetSize(14, 14)
    dot:SetFrameLevel(canvas:GetFrameLevel() + 8)
    dot:EnableMouse(false)
    local function Circle(size, layer, r, g, b)
        local texture = dot:CreateTexture(nil, layer)
        texture:SetSize(size, size)
        texture:SetPoint("CENTER")
        texture:SetColorTexture(r, g, b, 1)
        MaskCircle(dot, texture)
    end
    Circle(14, "BACKGROUND", 0.04, 0.10, 0.16)
    Circle(10, "ARTWORK", 0.23, 0.83, 1)
    Circle(4, "OVERLAY", 0.90, 0.99, 1)
    canvas.playerDot = dot
    dot:Hide()
    canvas:SetScript("OnHide", function(self)
        self.playerDot:Hide()
        if self.nativePlayerDot then self.nativePlayerDot:Hide() end
    end)
    canvas:SetScript("OnUpdate", function(self, elapsed)
        self.positionElapsed = (self.positionElapsed or 0) + elapsed
        if self.positionElapsed < 0.15 then return end
        self.positionElapsed = 0
        local mapID = UpdatePlayerDot(self)
        if self.onPlayerMap then self.onPlayerMap(mapID) end
    end)
end

local function SetDisplayedMap(canvas, floor, width, height)
    canvas.displayedMap = floor and floor.id
    local drawn = floor ~= nil and DrawTiles(canvas, floor, width, height)
    canvas:SetShown(drawn)
    if drawn then UpdatePlayerDot(canvas) end
    return drawn
end

local function ShowBossLoot(boss)
    ML.PushView()
    mode, selectedBoss, routePoint = "loot", boss[1], nil
    ML.SetViewScroll(details, 0)
    ML.RefreshDungeons()
    for index, entry in ipairs(sheet.instance.encounters) do
        if entry == boss then ML.SetViewScroll(encounters, (index - 1) * encounterStride); break end
    end
end

local function HighlightBoss(id)
    for _, pin in ipairs(mapPins) do
        if pin:IsShown() then
            local highlighted = pin.entry.boss[1] == id
            if highlighted then pin.rim:SetVertexColor(1, 0.88, 0.41)
            else pin.rim:SetVertexColor(0.65, 0.49, 0.29) end
            pin:SetFrameLevel(mapCanvas:GetFrameLevel() + (highlighted and 4 or 2))
        end
    end
end

-- Keep the pin hit areas separate. A short leader points back to the real position.
local function PlaceMapPin(pin, occupied, u, v)
    local width, height = mapCanvas:GetWidth(), mapCanvas:GetHeight()
    local x, y = u * width, v * height
    local margin = pin:GetWidth() / 2
    local function Available(px, py)
        if px < margin or py < margin or px > width - margin or py > height - margin then return false end
        for _, other in ipairs(occupied) do
            local separation = margin + other:GetWidth() / 2
            if math.abs(other.px - px) < separation and math.abs(other.py - py) < separation then return false end
        end
        return true
    end
    local px, py = x, y
    if not Available(px, py) then
        for radius = 4, 80, 4 do
            for step = 0, 7 do
                local angle = math.pi * step / 4
                local tx, ty = x + radius * math.cos(angle), y + radius * math.sin(angle)
                if Available(tx, ty) then px, py = tx, ty; break end
            end
            if px ~= x or py ~= y then break end
        end
    end
    pin.px, pin.py = px, py
    occupied[#occupied + 1] = pin
    pin:SetPoint("CENTER", mapCanvas, "TOPLEFT", px, -py)
    if (px ~= x or py ~= y) and mapCanvas.CreateLine then
        local leader = pin.leader or mapCanvas:CreateLine(nil, "OVERLAY")
        pin.leader = leader
        leader:SetColorTexture(1, 0.84, 0.32, 1)
        leader:SetThickness(2)
        leader:SetStartPoint("TOPLEFT", mapCanvas, x, -y)
        leader:SetEndPoint("TOPLEFT", mapCanvas, px, -py)
        leader:Show()
    elseif pin.leader then pin.leader:Hide() end
end

local function ResetMapCamera()
    mapView.zoom, mapView.x, mapView.y = 1, 0, 0
    mapView.drag = nil
end

local function PlaceMapCanvas()
    local limitX = math.max(0, (mapCanvas:GetWidth() - mapViewport:GetWidth()) / 2)
    local limitY = math.max(0, (mapCanvas:GetHeight() - mapViewport:GetHeight()) / 2)
    mapView.x = math.max(-limitX, math.min(limitX, mapView.x))
    mapView.y = math.max(-limitY, math.min(limitY, mapView.y))
    mapCanvas:SetPoint("CENTER", mapViewport, "CENTER", mapView.x, mapView.y)
end

local function FloorIndex(floors, mapID)
    if not mapID then return end
    for index, floor in ipairs(floors) do
        if floor.id == mapID then return index end
    end
end

local function MapMarkers(instance, floor)
    local markers, seen = {}, {}
    local function Add(quest, kind, x, y)
        if not (type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1)
            or (x == 0 and y == 0) then return end
        local key = ("%d:%s:%d:%d"):format(quest, kind, math.floor(x * 1000), math.floor(y * 1000))
        if seen[key] then return end
        seen[key] = true
        markers[#markers + 1] = {quest = quest, kind = kind, x = x, y = y}
    end
    if not floor or not mapView.showQuests then return markers end
    local faction = questFaction or PlayerQuestFaction()
    local listed, statuses = {}, {}
    for _, id in ipairs(instance.quests) do
        if QuestMatchesFaction(id, faction) then
            local quest, status = ML.DungeonQuests[id], QuestStatus(id)
            listed[id], statuses[id] = true, status
            local index = (status == "accepted" or status == "ready" or status == "completed") and 15 or 14
            local kind = status == "completed" and "done" or (index == 15 and "turnin" or "start")
            for _, point in ipairs(quest[index]) do
                if point[1] == floor.id then Add(id, kind, point[2] / 100, point[3] / 100) end
            end
        end
    end
    local active = floor.id and ReadValue(C_QuestLog and C_QuestLog.GetQuestsOnMap, floor.id)
    if type(active) == "table" then
        for _, entry in ipairs(active) do
            entry = ML.Public(entry)
            if type(entry) == "table" then
                local id, map = ML.Public(entry.questID), ML.Public(entry.mapID)
                if listed[id] and statuses[id] ~= "completed" and map == floor.id then
                    local kind = ML.Public(entry.isQuestStart) == true and "start"
                        or statuses[id] == "ready" and "turnin" or "objective"
                    Add(id, kind, ML.Public(entry.x), ML.Public(entry.y))
                end
            end
        end
    end
    for _, boss in ipairs(instance.encounters) do
        local position = instance.positions[boss[1]]
        if position and instance.floors[position[1]] == floor then
            for _, id in ipairs(instance.quests) do
                if statuses[id] == "accepted" then
                    local quest = ML.DungeonQuests[id]
                    local targets = #quest[7] > 0 and quest[7] or quest[11]
                    for _, target in ipairs(targets) do
                        local ids = target[1] == "n" and boss[3] or target[1] == "i" and boss[4] or {}
                        for _, candidate in ipairs(ids) do
                            if candidate == target[2] then
                                Add(id, target[1] == "n" and "objective" or "source", position[2], position[3])
                                break
                            end
                        end
                    end
                end
            end
        end
    end
    return markers
end

local function FloorLinks(floors, floor, entrance)
    local links = {}
    if not floor then return links end
    if floor.passages then
        for _, passage in ipairs(floor.passages) do
            local target, x, y = unpack(passage)
            if floors[target] then
                links[#links + 1] = {floor = target, x = x, y = y, label = floors[target].name}
            elseif target == 0 and entrance then
                links[#links + 1] = {
                    map = entrance[1], x = x, y = y, entrance = true, label = "Dungeon entrance",
                    waypoint = {map = entrance[1], x = entrance[2] / 100, y = entrance[3] / 100},
                }
            end
        end
        return links
    end
    if floor.entrances then
        for _, point in ipairs(floor.entrances) do
            local x, y = point[1], point[2]
            links[#links + 1] = {map = floor.id, x = x, y = y, entrance = true,
                label = ("Dungeon entrance  ·  %.1f, %.1f"):format(x * 100, y * 100)}
        end
        return links
    end
    local entries = ReadValue(C_Map and C_Map.GetMapLinksForMap, floor.id)
    for _, link in ipairs(type(entries) == "table" and entries or {}) do
        link = ML.Public(link)
        if type(link) == "table" then
            local id = ML.Public(link.linkedUiMapID)
            local x, y = NormalizedMapXY(link.position)
            if x and type(id) == "number" and id > 0 and id ~= floor.id then
                local target = FloorIndex(floors, id)
                local name = ML.Public(link.name)
                if target or (C_Map and C_Map.OpenWorldMap) then
                    links[#links + 1] = {map = id, floor = target, x = x, y = y, atlas = ML.Public(link.atlasName),
                        label = type(name) == "string" and name ~= "" and name
                            or (target and floors[target].name) or ("Map #" .. id)}
                end
            end
        end
    end
    for _, passage in ipairs(ML.DungeonFloorPassages[floor.id] or {}) do
        local id, x, y = unpack(passage)
        local target = FloorIndex(floors, id)
        if target then
            local duplicate
            for _, link in ipairs(links) do
                if link.floor == target and (link.x - x)^2 + (link.y - y)^2 < 0.0025 then
                    duplicate = true
                    break
                end
            end
            if not duplicate then
                links[#links + 1] = {floor = target, x = x, y = y, label = floors[target].name}
            end
        end
    end
    return links
end

local function DrawMapArtwork()
    local floor = mapView.floor
    local width, height = mapViewport:GetSize()
    local drawn = SetDisplayedMap(mapCanvas, floor, width * mapView.zoom, height * mapView.zoom)
    if not drawn then floor = nil end
    mapEmpty:SetShown(not drawn)
    if floor then PlaceMapCanvas() end
    local count, occupied = 0, {}
    for _, entry in ipairs(mapView.bossRows or {}) do
        if floor and entry.position and entry.position[1] == selectedFloor then
            count = count + 1
            local pin = mapPins[count] or mapPanel.makePin()
            mapPins[count] = pin
            pin.entry = entry
            pin:SetSize(bossPinSize, bossPinSize)
            SetBossIcon(pin.icon, entry.boss)
            PlaceMapPin(pin, occupied, entry.position[2], entry.position[3])
            pin:Show()
        end
    end
    for i = count + 1, #mapPins do
        mapPins[i]:Hide()
        if mapPins[i].leader then mapPins[i].leader:Hide() end
    end
    local function Overlay(pool, entries, createPin)
        local used = 0
        for i, entry in ipairs(entries) do
            local pin = pool[i] or createPin()
            pool[i] = pin
            pin:Bind(entry)
            PlaceMapPin(pin, occupied, entry.x, entry.y)
            pin:Show()
            used = i
        end
        for i = used + 1, #pool do
            pool[i]:Hide()
            if pool[i].leader then pool[i].leader:Hide() end
        end
    end
    Overlay(mapLinks, floor and mapView.links or {}, mapPanel.makeLinkPin)
    Overlay(mapQuestPins, floor and mapView.quests or {}, mapPanel.makeQuestPin)
    mapPanel.zoomLabel:SetText(("%d%%"):format(math.floor(mapView.zoom * 100 + 0.5)))
    mapPanel.fit:SetEnabled(mapView.zoom > 1)
    mapPanel.zoomOut:SetEnabled(mapView.zoom > 1)
    mapPanel.zoomIn:SetEnabled(floor ~= nil and mapView.zoom < 4)
    mapPanel.pinSize:SetEnabled(floor ~= nil)
    mapPanel.questToggle:SetEnabled(floor ~= nil)
    HighlightBoss(selectedBoss)
end

local function DrawMap(instance)
    local floors = InstanceFloors(instance)
    local focus = instance.positions[selectedBoss]
    if not selectedFloor then
        local playerMap = ReadValue(C_Map and C_Map.GetBestMapForUnit, "player")
        selectedFloor = FloorIndex(floors, playerMap)
        if not selectedFloor then
            local match
            for index, floor in ipairs(floors) do
                if PlayerMapXY(floor.id) then
                    if match then match = nil; break end
                    match = index
                end
            end
            selectedFloor = match
        end
    end
    selectedFloor = math.max(1, math.min(selectedFloor or (focus and focus[1]) or 1, #floors))
    local floor = floors[selectedFloor]
    if floor and floor.entrances then
        floorName:SetText("Entrance map  ·  " .. (floor.name or instance.name))
    elseif floor and floor.rooms then
        floorName:SetText(floor.name .. "  ·  Schematic floor plan")
    elseif floor and floor.paths and #floor.tiles == 0 then
        floorName:SetText(floor.name .. "  ·  Route diagram")
    else
        floorName:SetText(floor and (floor.name or instance.name) or instance.name)
    end
    mapPanel.mapTitle:SetText(instance.name)
    local width = mapView.showBossList and 571 or 846
    mapPanel:SetPoint("TOPLEFT", sheet, "TOPLEFT", mapView.showBossList and 301 or 26, -171)
    mapPanel:SetWidth(width)
    sheet.mapSide:SetShown(mapView.showBossList)
    mapPanel.bossList:SetText(mapView.showBossList and "Expand map" or "Boss list")
    mapPanel.questToggle.selectedMark:SetShown(mapView.showQuests)
    local canFollow = #floors > 1 and floor ~= nil and floor.id ~= nil
    mapPanel.follow.selectedMark:SetShown(mapView.followFloor)
    mapPanel.follow:SetShown(canFollow)
    mapPanel.mapTitle:SetWidth(width - (canFollow and 302 or 214))
    floorName:SetWidth(mapPanel.mapTitle:GetWidth())
    local showFloors = #floors > 1
    mapPanel.floorLabel:SetShown(showFloors)
    mapPanel.floorLabel:SetText(floor and floor.entrances and "Entrance maps" or "Floors")
    if showFloors then
        local step = math.min(37, math.floor(309 / #floors))
        for index, entry in ipairs(floors) do
            local button = floorButtons[index] or mapPanel.makeFloorButton(index)
            floorButtons[index] = button
            button.floorName = entry.name
            button.caption:SetText((entry.entrances and "Map %d" or "Floor %d"):format(index))
            button:SetHeight(step - 5)
            button:SetPoint("TOPLEFT", 13, -77 - (index - 1) * step)
            button.note:SetText(entry.name or "")
            button.note:SetShown(step >= 33)
            Style.SelectRow(button, index == selectedFloor)
            button.selectedMark:SetShown(index == selectedFloor)
            button:SetEnabled(index ~= selectedFloor)
            button:Show()
        end
    end
    for index = showFloors and #floors + 1 or 1, #floorButtons do
        floorButtons[index]:Hide()
    end
    local mapLeft = showFloors and 110 or 12
    mapViewport:SetPoint("TOPLEFT", mapPanel, "TOPLEFT", mapLeft, -54)
    mapViewport:SetSize(width - mapLeft - 12, 332)
    mapCanvas.instance = instance
    mapView.floor = floor
    mapView.links = FloorLinks(floors, floor, instance.entrances[1])
    local hasPassage = false
    for _, link in ipairs(mapView.links) do
        if link.floor then hasPassage = true; break end
    end
    for direction, button in pairs(mapPanel.floorNavigation) do
        local index = selectedFloor + direction
        local destination = not hasPassage and floors[index]
        if destination then button:Bind({floor = index, label = destination.name, direction = direction}) end
        button:SetShown(type(destination) == "table")
    end
    mapView.quests = MapMarkers(instance, floor)
    local rows = {}
    for _, boss in ipairs(instance.encounters) do
        rows[#rows + 1] = {boss = boss, position = instance.positions[boss[1]]}
    end
    mapView.bossRows = rows
    mapLegend:SetText(instance.name)
    mapList:Fill(rows)
    DrawMapArtwork()
end

local function QuestSourceBoss(refs)
    for _, reference in ipairs(refs) do
        for _, boss in ipairs(sheet.instance.encounters) do
            local ids = reference[1] == "i" and boss[4] or reference[1] == "n" and boss[3]
            for _, id in ipairs(ids or {}) do
                if id == reference[2] then return boss end
            end
        end
    end
end

local function TurnInWaypoint(id)
    local log = C_QuestLog
    if not log or not log.GetNextWaypoint or not ReadValue(log.ReadyForTurnIn, id) then return end
    local ok, map, x, y = pcall(log.GetNextWaypoint, id)
    if not ok then return end
    map, x, y = ML.Public(map), ML.Public(x), ML.Public(y)
    if type(map) == "number" and map > 0 and type(x) == "number" and x > 0 and x < 1
        and type(y) == "number" and y > 0 and y < 1 then
        return {map, x * 100, y * 100}
    end
end

local function SetQuestStop(button, quest, start)
    local refs = quest[start and 3 or 4]
    local points = quest[start and 14 or 15]
    local boss = QuestSourceBoss(refs)
    local title = start and "Starts at" or "Turn in at"
    local labels = {}
    for _, ref in ipairs(refs) do labels[#labels + 1] = QuestReference(ref) end
    if not start and not boss and #points == 0 then
        local waypoint = TurnInWaypoint(selectedQuest)
        if waypoint then
            points = {waypoint}
            title = "Turn-in route"
        end
    end
    button.names = #labels > 0 and table.concat(labels, ", ")
        or (#points > 0 and (start and "Quest start" or "Quest waypoint") or "Location unknown")
    button.name:SetText(button.names)
    button.boss, button.points = boss, points
    local hint, action
    if boss then
        local floors = InstanceFloors(sheet.instance)
        local position = sheet.instance.positions[boss[1]]
        hint = BossName(boss, true)
        if position and floors[position[1]] then
            action = "Boss on map"
        else
            action = "View loot"
        end
    elseif #points > 0 then
        local point = points[1]
        local zone = ReadName(C_Map and C_Map.GetMapInfo and MapName, point[1])
        hint = string.format("%s  ·  %.1f, %.1f", zone or ("Map #" .. point[1]), point[2], point[3])
        action = "Show on map"
    elseif start and refs[1] and refs[1][1] == "i" then
        action = "View item"
    end
    button.item = action == "View item" and refs[1][2] or nil
    button.actionLabel = action
    button.tag:SetText(title)
    button.note:SetText(not start and quest[10] and "Classic reference" or "")
    button.routeTitle = button.tag:GetText() .. "  ·  " .. button.names
    button.action:SetText(action or "")
    button.action:SetShown(action ~= nil)
    button.hint:SetText(hint or "")
    button.hint:SetShown(hint ~= nil)
    button.name:SetWidth(action and 344 or 465)
    button.hint:SetWidth(button.name:GetWidth())
    local y = 26 + button.name:GetStringHeight() + 3
    if hint then
        button.hint:SetPoint("TOPLEFT", 11, -y)
        y = y + button.hint:GetStringHeight()
    end
    button:SetHeight(math.max(49, y + 8))
end

local function SameQuestStop(start, finish, quest)
    if not start.actionLabel or start.actionLabel ~= finish.actionLabel or #start.points ~= #finish.points then return false end
    local giver, receiver = quest[3][1], quest[4][1]
    if #quest[3] ~= 1 or #quest[4] ~= 1 or giver[1] ~= "n" or receiver[1] ~= "n" or giver[2] ~= receiver[2] then
        return false
    end
    if start.boss ~= finish.boss or (#start.points == 0 and not start.boss) then return false end
    for i, point in ipairs(start.points) do
        local other = finish.points[i]
        if point[1] ~= other[1] or point[2] ~= other[2] or point[3] ~= other[3] then return false end
    end
    return true
end

local function SelectQuestLink(id)
    ML.PushView()
    mode = "quests"
    selectedQuest, routePoint = id, nil
    local chain = sheet.questChainPane
    if questChainRoot and chain.index and not chain.index[id] then questChainRoot = id end
    ML.SetViewScroll(questScroll, 0)
    ML.RefreshDungeons()
    for i, entry in ipairs(questList.entries) do
        if entry.quest == id then ML.SetViewScroll(questList, (i - 1) * questRowHeight); return end
    end
    ML.SetViewScroll(questList, 0)
end

local function PreviousQuests(id)
    local entry = ML.DungeonQuests[id]
    if not entry then return {} end
    return #entry[5] > 0 and entry[5] or (entry[12] > 0 and {entry[12]} or {})
end

local function QuestChainGraph(root)
    local following, queued = {}, {}
    local function VisitFollowups(id)
        if queued[id] then return end
        queued[id] = true
        following[#following + 1] = id
        for _, nextID in ipairs(ML.DungeonQuests[id][16]) do VisitFollowups(nextID) end
    end
    VisitFollowups(root)

    local nodes, index, visited = {}, {}, {}
    local function VisitPrerequisites(id)
        if visited[id] then return end
        visited[id] = true
        for _, previous in ipairs(PreviousQuests(id)) do VisitPrerequisites(previous) end
        nodes[#nodes + 1] = id
        index[id] = #nodes
    end
    for _, id in ipairs(following) do VisitPrerequisites(id) end

    local edges, incoming, outgoing = {}, {}, {}
    for to, id in ipairs(nodes) do
        for _, previous in ipairs(PreviousQuests(id)) do
            local from = index[previous]
            -- Keep cycles in the quest data from drawing a backwards arrow.
            if from and from < to then
                edges[#edges + 1] = {from = from, to = to}
                incoming[to] = (incoming[to] or 0) + 1
                outgoing[from] = (outgoing[from] or 0) + 1
            end
        end
    end

    local lanes = {}
    for _, edge in ipairs(edges) do
        if edge.to ~= edge.from + 1 or incoming[edge.to] > 1 or outgoing[edge.from] > 1 then
            local lane = 1
            while lanes[lane] and lanes[lane] >= edge.from do lane = lane + 1 end
            lanes[lane], edge.lane = edge.to, lane
        end
    end
    return nodes, index, edges, #lanes
end

local function DrawQuestChain()
    local chain = sheet.questChainPane
    local scroll = chain.scroll
    if chain.root == questChainRoot then
        scroll:Fill(chain.nodes)
        return
    end
    local nodes, index, edges, lanes = QuestChainGraph(questChainRoot)
    chain.root, chain.nodes, chain.index = questChainRoot, nodes, index
    chain.gutter = lanes > 0 and math.min(75, 15 + lanes * 5) or 5

    local content = scroll:GetScrollChild()
    local count = 0
    local function Stroke(x1, y1, x2, y2)
        count = count + 1
        local line = chain.lines[count]
        if not line then
            line = content:CreateLine(nil, "ARTWORK")
            line:SetColorTexture(0.39, 0.235, 0.11, 0.9)
            line:SetThickness(1.7)
            chain.lines[count] = line
        end
        line:SetStartPoint("TOPLEFT", content, x1, -y1)
        line:SetEndPoint("TOPLEFT", content, x2, -y2)
        line:Show()
    end
    if content.CreateLine then
        local gutter = chain.gutter
        local center = (gutter + content:GetWidth() - 3) / 2
        for _, edge in ipairs(edges) do
            local fromY = (edge.from - 1) * chainLayout.stride + 3
            local toY = (edge.to - 1) * chainLayout.stride + 3
            if edge.lane then
                local x = gutter - 7 - (edge.lane - 1) * (gutter - 11) / lanes
                local start, finish = fromY + chainLayout.nodeHeight / 2, toY + chainLayout.nodeHeight / 2
                Stroke(gutter, start, x, start)
                Stroke(x, start, x, finish)
                Stroke(x, finish, gutter, finish)
                Stroke(gutter - 4, finish - 3, gutter, finish)
                Stroke(gutter - 4, finish + 3, gutter, finish)
            else
                local tip = toY - 2
                Stroke(center, fromY + chainLayout.nodeHeight, center, tip)
                Stroke(center - 4, tip - 5, center, tip)
                Stroke(center + 4, tip - 5, center, tip)
            end
        end
    end
    for i = count + 1, #chain.lines do chain.lines[i]:Hide() end
    scroll:Fill(nodes)
    ML.SetViewScroll(scroll, 0)
end

local function SetQuestChain(root)
    ML.PushView()
    questChainRoot = root
    ML.RefreshDungeons()
end

local function QuestRewardItems(id, countAPI, infoAPI)
    local rows = {}
    local count = ReadValue(countAPI, id)
    if not infoAPI or type(count) ~= "number" then return rows end
    for index = 1, math.min(20, count) do
        local ok, name, icon, amount, _, _, item = pcall(infoAPI, index, id)
        item = ok and ML.Public(item)
        if type(item) == "number" and item > 0 then
            rows[#rows + 1] = {id = item, name = ML.Public(name), icon = ML.Public(icon), amount = ML.Public(amount)}
        end
    end
    return rows
end

local function DrawQuestRoute()
    local point = routePoint
    local floor = MapLayers(point.map, true)
    routeMap.title:SetText(point.routeTitle)
    routeMap.location:SetText(string.format("%s  ·  %.1f, %.1f", point.zone, point.x * 100, point.y * 100))
    routeMap.missing:SetShown(floor == nil)
    routeMap.next:SetShown(#point.points > 1)
    routeMap.next:SetText(string.format("Next location  %d/%d", point.index, #point.points))
    routeMap.waypoint:SetEnabled(ReadValue(C_Map and C_Map.CanSetUserWaypointOnMap, point.map) == true
        and C_Map.SetUserWaypoint ~= nil and C_Map.OpenWorldMap ~= nil
        and (not C_SuperTrack or C_SuperTrack.SetSuperTrackedUserWaypoint ~= nil)
        and UiMapPoint ~= nil and UiMapPoint.CreateFromCoordinates ~= nil)
    SetDisplayedMap(routeMap.canvas, floor, 502, 248)
    if floor then
        local canvas = routeMap.canvas
        routeMap.marker.label:SetText(point.stop == 1 and "!" or "?")
        routeMap.marker:SetPoint("CENTER", canvas, "TOPLEFT",
            canvas:GetWidth() * point.x, -canvas:GetHeight() * point.y)
    end
end

local function OpenQuestStop(button, index)
    if button.item then ML.OpenItem(button.item); return end
    if button.boss then
        local pos = sheet.instance.positions[button.boss[1]]
        if not pos then ShowBossLoot(button.boss); return end
        ML.PushView()
        mapView.followFloor = false
        ResetMapCamera()
        selectedBoss, selectedFloor, mode, routePoint = button.boss[1], pos[1], "map", nil
        ML.RefreshDungeons()
        return
    end
    local point = button.points[index]
    if not point then return end
    if not routePoint then ML.PushView() end
    routePoint = {
        map = point[1], x = point[2] / 100, y = point[3] / 100, index = index,
        stop = button.stop, points = button.points, routeTitle = button.routeTitle,
        zone = ReadName(C_Map and C_Map.GetMapInfo and MapName, point[1]) or ("Map #" .. point[1]),
    }
    ML.RefreshDungeons()
end

local function CreateQuestItemTile(parent)
    local tile = CreateFrame("Button", nil, parent, "BackdropTemplate")
    tile:SetSize(42, 42)
    Style.Row(tile)
    tile.icon = tile:CreateTexture(nil, "ARTWORK")
    tile.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    tile.icon:SetPoint("TOPLEFT", 3, -3)
    tile.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    tile.quantity = tile:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    tile.quantity:SetPoint("BOTTOMRIGHT", -4, 4)
    tile.quantity:SetShadowColor(0, 0, 0, 1)
    tile.quantity:SetShadowOffset(1, -1)
    tile.check = tile:CreateTexture(nil, "OVERLAY")
    tile.check:SetSize(15, 15)
    tile.check:SetPoint("TOPRIGHT", -3, -3)
    tile.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    tile.check:SetVertexColor(0.35, 1, 0.48)
    function tile:Bind(item)
        if self.item and self.item.id ~= item.id and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        self.item = item
        local icon = item.icon
        if type(icon) ~= "number" and type(icon) ~= "string" then icon = nil end
        self.icon:SetTexture(icon or QuestItemIcon(item.id))
        local quality = ReadValue(C_Item and C_Item.GetItemQualityByID, item.id)
        local color = type(quality) == "number" and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        if color then self:SetBackdropBorderColor(color.r, color.g, color.b)
        else self:SetBackdropBorderColor(unpack(Style.border)) end
        local progress = item.need and (item.have and (item.have .. "/" .. item.need) or tostring(item.need))
            or (type(item.amount) == "number" and item.amount > 1 and tostring(item.amount)) or ""
        self.quantity:SetText(progress)
        self.check:SetShown(item.finished == true)
    end
    tile:SetScript("OnClick", function(self) ML.OpenItem(self.item.id) end)
    tile:SetScript("OnEnter", function(self)
        local item = self.item
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. item.id)
        if not ok or ML.Public(GameTooltip:NumLines()) == 0 then
            GameTooltip:SetText(type(item.name) == "string" and item.name ~= "" and item.name or ItemName(item))
        end
        if item.have and item.need then
            GameTooltip:AddDoubleLine("Quest progress", item.have .. " / " .. item.need, 1, 1, 1, 1, 0.82, 0.45)
        elseif item.need then
            GameTooltip:AddDoubleLine("Required", tostring(item.need), 1, 1, 1, 1, 0.82, 0.45)
        elseif type(item.amount) == "number" and item.amount > 1 then
            GameTooltip:AddDoubleLine("Quantity", tostring(item.amount), 1, 1, 1, 1, 0.82, 0.45)
        end
        if item.classic then GameTooltip:AddLine("Classic reference", 0.8, 0.75, 0.66) end
        GameTooltip:Show()
    end)
    tile:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
    tile:SetScript("OnHide", tile:GetScript("OnLeave"))
    return tile
end

local function DrawQuestItemGrid(parent, items, left, top)
    for i, item in ipairs(items) do
        local tile = parent.tiles[i] or CreateQuestItemTile(parent)
        parent.tiles[i] = tile
        local index = i - 1
        tile:SetPoint("TOPLEFT", left + (index % 10) * 47, -top - math.floor(index / 10) * 47)
        tile:Bind(item)
        tile:Show()
    end
    for i = #items + 1, #parent.tiles do parent.tiles[i]:Hide() end
    return math.ceil(#items / 10) * 47
end

local function DrawQuestObjectives(tasks, items, goal, label)
    local block = sheet.questObjectives
    local visible = #tasks > 0 or #items > 0 or goal ~= nil
    block:SetShown(visible)
    if not visible then return 0 end
    block.title:SetText(label)
    block.prose:SetShown(goal ~= nil)
    local y = 31
    if goal then
        block.prose:SetText(goal)
        y = y + block.prose:GetStringHeight() + 10
    end
    local gridHeight = DrawQuestItemGrid(block, items, 11, y)
    if gridHeight > 0 then y = y + gridHeight + 4 end
    for i, task in ipairs(tasks) do
        local row = block.rows[i] or block.makeRow()
        block.rows[i] = row
        row:SetPoint("TOPLEFT", 10, -y)
        local progress = task.have and task.need and (task.have .. " / " .. task.need)
        row.text:SetWidth(progress and 344 or 416)
        row.text:SetText(task.text)
        row.progress:SetText(progress or "")
        row.progress:SetShown(progress ~= nil and progress ~= false)
        local color = task.finished and {0.15, 0.38, 0.21} or questInk
        row.progress:SetTextColor(unpack(color))
        row.text:SetTextColor(unpack(color))
        row.checked:SetShown(task.finished)
        local height = math.max(24, row.text:GetStringHeight() + 10)
        row:SetHeight(height)
        row:Show()
        y = y + height + 3
    end
    if #tasks > 0 then y = y + 6 end
    for i = #tasks + 1, #block.rows do block.rows[i]:Hide() end
    block:SetHeight(y)
    return y + 12
end

local function DrawQuest(id, status)
    local quest = ML.DungeonQuests[id]
    RequestQuest(id)
    local hasChain = #PreviousQuests(id) > 0 or #quest[16] > 0
    sheet.questChainButton:SetShown(hasChain or questChainRoot ~= nil)
    sheet.questChainButton.selectedMark:SetShown(questChainRoot ~= nil)
    sheet.questHeading:SetText(QuestName(id))
    local titleHeight = math.min(43, math.max(19, sheet.questHeading:GetStringHeight()))
    sheet.questMeta:SetPoint("TOPLEFT", sheet.questHeading, "TOPLEFT", 0, -titleHeight - 4)
    sheet.questMeta:SetText(QuestMeta(id))
    sheet.questCheck:SetShown(status == "completed")
    sheet.questState:SetText(status ~= "completed" and questStatusNames[status] or "")

    local y, linkCount, sectionCount = 0, 0, 0
    local function Section(label)
        sectionCount = sectionCount + 1
        local section = questSections[sectionCount] or sheet.makeQuestSection()
        questSections[sectionCount] = section
        section:SetPoint("TOPLEFT", 0, -y)
        section:SetText(label)
        section:Show()
        y = y + 21
    end
    local function Links(label, rows)
        if #rows == 0 then return end
        Section(label)
        for _, entry in ipairs(rows) do
            linkCount = linkCount + 1
            local button = questLinks[linkCount] or sheet.makeQuestLink()
            questLinks[linkCount] = button
            button:SetPoint("TOPLEFT", 0, -y)
            button:Bind(entry)
            button:Show()
            y = y + 32
        end
        y = y + 7
    end
    local function Paragraph(label, value, text)
        text:SetShown(value ~= nil and value ~= "")
        if not text:IsShown() then return end
        Section(label)
        text:SetPoint("TOPLEFT", 0, -y)
        text:SetText(value)
        y = y + text:GetStringHeight() + 14
    end
    sheet.questRewards:Hide()
    sheet.questFixedRewards:Hide()
    sheet.questChoiceRewards:Hide()
    local tasks, goal, objectivesLabel, description = QuestDetails(id)
    if quest[17] and #tasks == 0 and not goal and (not description or description == "") then
        goal = "Quest details are unavailable. Other steps are listed under Quest chain."
    end
    local items, otherTasks = QuestObjectiveItems(quest, tasks)
    y = DrawQuestObjectives(otherTasks, items, #tasks == 0 and goal or nil, objectivesLabel)
    local function References(refs, refKind)
        local rows = {}
        for _, ref in ipairs(refs) do
            local kind, target, amount = unpack(ref)
            if kind == refKind then
                rows[#rows + 1] = {kind = kind, id = target, amount = amount}
            end
        end
        return rows
    end
    local starts, ends = questStops[1], questStops[2]
    SetQuestStop(starts, quest, true)
    SetQuestStop(ends, quest, false)
    local combined = SameQuestStop(starts, ends, quest)
    if combined then
        starts.tag:SetText("Start and turn in")
        starts.note:SetText(quest[10] and "Classic turn-in" or "")
        starts.routeTitle = starts.tag:GetText() .. "  ·  " .. starts.names
    end
    for index = 1, 2 do
        local stop = questStops[index]
        local shown = (index == 1 or not combined)
            and (not quest[17] and not quest[18] or stop.actionLabel ~= nil)
        stop:SetShown(shown)
        if shown then
            stop:SetPoint("TOPLEFT", 0, -y)
            y = y + stop:GetHeight() + 8
        end
    end
    Links("Quest-starting items", References(quest[3], "i"))
    Links("Target NPCs", References(quest[7], "n"))
    Links("Target NPCs (Classic reference)", References(quest[11], "n"))
    Paragraph("Description", description, sheet.questDescription)
    local xp = ReadValue(GetQuestLogRewardXP, id)
    local coins = ReadValue(GetQuestLogRewardMoney, id)
    local hasXP = type(xp) == "number" and xp > 0
    local hasCoins = type(coins) == "number" and coins > 0
    local rewards = QuestRewardItems(id, GetNumQuestLogRewards, GetQuestLogRewardInfo)
    if hasXP or hasCoins then
        Section("Rewards")
        local bar = sheet.questRewards
        bar:SetPoint("TOPLEFT", 0, -y)
        bar.xp:SetShown(hasXP)
        bar.money:SetShown(hasCoins)
        if hasXP then
            bar.xp:SetText((BreakUpLargeNumbers and BreakUpLargeNumbers(xp) or tostring(xp)) .. " XP")
        end
        if hasCoins then
            bar.money:ClearAllPoints()
            if hasXP then bar.money:SetPoint("LEFT", bar.xp, "RIGHT", 18, 0)
            else bar.money:SetPoint("LEFT") end
            bar.money:SetText(ML.SessionMoneyText(coins))
        end
        bar:Show()
        y = y + bar:GetHeight() + 10
    end
    local function Rewards(label, items, grid)
        if #items == 0 then return end
        Section(label)
        grid:SetPoint("TOPLEFT", 0, -y)
        local height = DrawQuestItemGrid(grid, items, 0, 0)
        grid:SetHeight(height)
        grid:Show()
        y = y + height + 7
    end
    Rewards((hasXP or hasCoins) and "Reward items" or "Rewards", rewards, sheet.questFixedRewards)
    Rewards("Choose a reward", QuestRewardItems(id, GetNumQuestLogChoices, GetQuestLogChoiceInfo),
        sheet.questChoiceRewards)
    for i = linkCount + 1, #questLinks do questLinks[i]:Hide() end
    for i = sectionCount + 1, #questSections do questSections[i]:Hide() end
    questScroll:GetScrollChild():SetHeight(math.max(1, y))
    ML.SetViewScroll(questScroll, questScroll:GetVerticalScroll())
end

local function QuestRows(instance)
    local entries, found, complete = {}, false, 0
    local home = PlayerQuestFaction()
    local faction = questFaction or home
    for factionName, button in pairs(sheet.questFactionButtons) do
        local selected = factionName == faction
        button.icon:SetDesaturated(not selected)
        button.icon:SetAlpha(selected and 1 or 0.65)
        Style.SelectRow(button, selected)
    end
    for _, id in ipairs(instance.quests) do
        if QuestMatchesFaction(id, faction) then
            local status = QuestStatus(id)
            if status == "completed" then complete = complete + 1 end
            entries[#entries + 1] = {quest = id, status = status}
            if selectedQuest == id then found = true end
        end
    end
    sheet.questProgress:SetText(QuestCountText(#entries,
        home and home == faction and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and complete))
    if not found then
        if ML.DungeonQuests[selectedQuest] then
            table.insert(entries, 1, {quest = selectedQuest, status = QuestStatus(selectedQuest)})
        else
            selectedQuest = entries[1] and entries[1].quest
        end
    end
    return entries
end

local function DrawDetail()
    local boss, questMode = sheet.boss, mode == "quests"
    local npc = not questMode and BestiaryNPC(boss)
    openMob.npc = npc
    openMob:SetShown(not questMode)
    openMob:SetEnabled(type(npc) == "number")

    local showPortrait = not questMode and boss ~= nil
    portrait:SetShown(showPortrait)
    if showPortrait then UpdateEncounterPortrait(portrait, boss, npc) end
    questScroll:SetShown(questMode and selectedQuest ~= nil)
    sheet.questHeader:SetShown(questMode and selectedQuest ~= nil)
    if not questMode or not selectedQuest then sheet.questChainButton:Hide() end
    details:SetShown(not questMode)
    heading:SetShown(not questMode)
    summary:SetShown(not questMode)
    heading:ClearAllPoints()
    heading:SetPoint("TOPLEFT", showPortrait and 77 or 16, -16)
    heading:SetWidth(showPortrait and 443 or 491)
    if questMode then
        if selectedQuest then DrawQuest(selectedQuest, QuestStatus(selectedQuest)) end
        visibleDetails = {}
    else
        heading:SetText(boss and BossName(boss, true) or "Encounters")
        summary:SetText(boss and (RecordedKills(boss) .. " kill records in your bestiary") or "")
        visibleDetails = LootRows(boss)
    end
    details:Fill(visibleDetails)
    empty:SetShown(questMode and not selectedQuest or not questMode and #visibleDetails == 0)
    if questMode then empty:SetText("No quests are listed for this instance.")
    elseif not boss then empty:SetText("No encounters are listed for this instance.")
    else empty:SetText(ML.CatalogUnavailableText() or "No loot is listed or recorded for this encounter.") end
end

function ML.RefreshDungeons()
    if not page or not page:IsVisible() then return end
    IndexInstances()
    local query = search:GetText():lower()
    local rows, instance = {}, nil
    local matching = 0
    for _, row in ipairs(instances) do
        if row.id == selectedInstance then instance = row end
        if (filter == "all" or row.raid == (filter == "raid")) and
            (row.name:lower():find(query, 1, true) or tostring(row.id):find(query, 1, true)) then
            local index = math.floor(matching / cardColumns) + 1
            rows[index] = rows[index] or {}
            table.insert(rows[index], row)
            matching = matching + 1
        end
    end

    gallery:SetShown(instance == nil)
    sheet:SetShown(instance ~= nil)
    if not instance then
        ReadInstanceCoins()
        directory:Fill(rows)
        for key, button in pairs(filterButtons) do button.selectedMark:SetShown(key == filter) end
        directoryEmpty:SetShown(matching == 0)
        return
    end

    sheet.instance = instance
    sheet.header:SetShown(mode ~= "map")
    if mode ~= "map" then SetCover(sheet.cover, instance, true) end
    pageTitle:SetText(instance.name)
    pageMeta:SetText(InstanceMeta(instance) .. "  ·  " .. #instance.encounters .. " encounters")
    lootTab.selectedMark:SetShown(mode == "loot")
    questsTab.selectedMark:SetShown(mode == "quests")
    mapTab.selectedMark:SetShown(mode == "map")
    mapPanel:SetShown(mode == "map")
    sheet.mapSide:SetShown(mode == "map" and mapView.showBossList)
    sheet.left:SetShown(mode ~= "map")
    sheet.right:SetShown(mode ~= "map" and not routePoint)
    routeMap:SetShown(mode == "quests" and routePoint ~= nil)
    if mode == "map" then
        DrawMap(instance)
        return
    end

    local boss
    for _, entry in ipairs(instance.encounters) do
        if entry[1] == selectedBoss then boss = entry; break end
    end
    boss = boss or instance.encounters[1]
    selectedBoss = boss and boss[1]
    sheet.boss = boss
    local quests = mode == "quests"
    listTitle:SetShown(not quests)
    encounters:SetShown(not quests)
    if quests then
        questList.entries = QuestRows(instance)
    end
    local showChain = quests and selectedQuest ~= nil and questChainRoot ~= nil
    sheet.questListPane:SetShown(quests and not showChain)
    sheet.questChainPane:SetShown(showChain)
    if quests then
        questList:Fill(questList.entries)
        if showChain then DrawQuestChain() end
    else
        encounters:Fill(instance.encounters)
    end
    if routePoint then DrawQuestRoute() else DrawDetail() end
end

local function SelectInstance(id)
    selectedInstance, selectedBoss, selectedQuest, mode = id, nil, nil, "loot"
    selectedFloor, routePoint, questChainRoot = nil, nil, nil
    mapView.followFloor = true
    ResetMapCamera()
    ML.SetViewScroll(mapList, 0)
    ML.SetViewScroll(encounters, 0)
    ML.SetViewScroll(questList, 0)
    ML.SetViewScroll(details, 0)
    ML.SetViewScroll(questScroll, 0)
    ML.RefreshDungeons()
end

local function BuildQuestList(left, ui, SingleLine)
    local pane = CreateFrame("Frame", nil, left)
    pane:SetAllPoints()
    sheet.questListPane = pane
    sheet.questProgress = Style.Ink(ui.Text(pane, 15))
    sheet.questProgress:SetPoint("TOPLEFT", 13, -12)
    sheet.questFactionButtons = {}
    local home = PlayerQuestFaction() or "Alliance"
    for i, faction in ipairs({home, home == "Alliance" and "Horde" or "Alliance"}) do
        local button = CreateFrame("Button", nil, pane, "BackdropTemplate")
        button:SetSize(28, 27)
        button:SetPoint("TOPRIGHT", -13 - (2 - i) * 32, -5)
        Style.Row(button)
        button.icon = button:CreateTexture(nil, "ARTWORK")
        button.icon:SetPoint("TOPLEFT", 4, -3)
        button.icon:SetPoint("BOTTOMRIGHT", -4, 3)
        SetFactionIcon(button.icon, faction)
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Show " .. faction .. " quests", 1, 0.82, 0)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
        button:SetScript("OnHide", button:GetScript("OnLeave"))
        button:SetScript("OnClick", function()
            if faction == (questFaction or PlayerQuestFaction()) then return end
            ML.PushView()
            questFaction = faction
            selectedQuest, routePoint, questChainRoot = nil, nil, nil
            ML.SetViewScroll(questList, 0)
            ML.SetViewScroll(questScroll, 0)
            ML.RefreshDungeons()
        end)
        sheet.questFactionButtons[faction] = button
    end
    questList = Style.ScrollRows(pane, 247, 293, questRowHeight, function(content, width, height)
        local row = CreateFrame("Button", nil, content, "BackdropTemplate")
        row:SetSize(width, height)
        Style.Row(row)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(20, 20)
        row.icon:SetPoint("TOPLEFT", 7, -8)
        row.icon:SetTexture(questIcons[1])
        row.title = ui.Text(row, 12)
        row.title:SetSize(width - 62, 33)
        row.title:SetJustifyV("TOP")
        row.title:SetMaxLines(2)
        row.title:SetPoint("TOPLEFT", 34, -7)
        row.note = SingleLine(row, 10, quiet, width - 122)
        row.note:SetPoint("BOTTOMLEFT", 34, 8)
        row.state = ui.Text(row, 10, Style.gold)
        row.state:SetPoint("BOTTOMRIGHT", -8, 8)
        row.check = row:CreateTexture(nil, "OVERLAY")
        row.check:SetSize(21, 21)
        row.check:SetPoint("TOPRIGHT", -5, -6)
        row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        row.check:SetVertexColor(0.35, 1, 0.48)
        row:SetScript("OnClick", function(self)
            if self.entry.quest ~= selectedQuest or routePoint then SelectQuestLink(self.entry.quest) end
        end)
        row:SetScript("OnEnter", function(self)
            local entry = self.entry
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(QuestName(entry.quest), 1, 0.84, 0.45, true)
            GameTooltip:AddLine(QuestMeta(entry.quest, entry.status), 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
        row:SetScript("OnHide", row:GetScript("OnLeave"))
        return row
    end, function(row, entry)
        local completed, focused = entry.status == "completed", entry.quest == selectedQuest
        Style.SelectRow(row, focused)
        if completed then
            if not focused then row:SetBackdropColor(0.13, 0.18, 0.10, 1) end
            row:SetBackdropBorderColor(0.35, 0.67, 0.36, 1)
            row.title:SetTextColor(unpack(finishedQuestColor))
        else
            row.title:SetTextColor(0.96, 0.90, 0.78)
        end
        row.check:SetShown(completed)
        row.state:SetText(entry.status == "ready" and "Turn in" or entry.status == "accepted" and "Accepted" or "")
        row.title:SetText(QuestName(entry.quest))
        local level = ML.DungeonQuests[entry.quest][1]
        row.note:SetText(level > 0 and ("Level %d"):format(level) or "")
    end)
    questList:SetPoint("TOPLEFT", 10, -37)
    questList:EnableMouseWheel(true)
end

local function BuildQuestChainPane(left, ui)
    local chain = CreateFrame("Frame", nil, left)
    chain:SetAllPoints()
    chain.lines, chain.gutter = {}, 5
    sheet.questChainPane = chain

    local title = Style.Ink(ui.Text(chain, 15))
    title:SetPoint("TOPLEFT", 13, -12)
    title:SetText("Quest chain")
    local all = ui.Button(chain, "All quests", 87, function() SetQuestChain(nil) end)
    all:SetPoint("TOPRIGHT", -13, -6)
    all:SetHeight(25)

    chain.scroll = Style.ScrollRows(chain, chainLayout.width, chainLayout.height, chainLayout.stride,
        function(content, width, height)
            local slot = CreateFrame("Frame", nil, content)
            slot:SetSize(width, height)
            local card = CreateFrame("Button", nil, slot, "BackdropTemplate")
            card:SetHeight(chainLayout.nodeHeight)
            Style.Row(card)
            slot.card = card

            card.icon = card:CreateTexture(nil, "ARTWORK")
            card.icon:SetSize(18, 18)
            card.icon:SetPoint("TOPLEFT", 8, -8)
            card.title = ui.Text(card, 12)
            card.title:SetPoint("TOPLEFT", 33, -7)
            card.title:SetPoint("TOPRIGHT", -8, -7)
            card.title:SetHeight(28)
            card.title:SetJustifyV("TOP")
            card.title:SetMaxLines(2)
            card.state = ui.Text(card, 10)
            card.state:SetPoint("BOTTOMLEFT", 33, 6)
            card:SetScript("OnClick", function(self)
                if self.id ~= selectedQuest or routePoint then SelectQuestLink(self.id) end
            end)
            card:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(QuestName(self.id), 1, 0.84, 0.45, true)
                GameTooltip:AddLine(QuestMeta(self.id, QuestStatus(self.id)), 1, 1, 1, true)
                local quest = ML.DungeonQuests[self.id]
                if #quest[5] == 0 and quest[12] > 0 then
                    GameTooltip:AddLine("Earlier quest from Classic reference", 0.84, 0.76, 0.63)
                end
                GameTooltip:Show()
            end)
            card:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
            card:SetScript("OnHide", card:GetScript("OnLeave"))
            return slot
        end, function(slot, id)
            local card = slot.card
            if card.id ~= id and GameTooltip:IsOwned(card) then GameTooltip:Hide() end
            card.id = id
            card:SetPoint("TOPLEFT", chain.gutter, -3)
            card:SetPoint("TOPRIGHT", -3, -3)
            local status = QuestStatus(id)
            local selected, completed = id == selectedQuest, status == "completed"
            Style.SelectRow(card, selected)
            if completed and not selected then
                card:SetBackdropColor(0.13, 0.18, 0.10, 1)
                card:SetBackdropBorderColor(0.35, 0.67, 0.36, 1)
            end
            card.icon:SetTexture(completed and "Interface\\Buttons\\UI-CheckBox-Check" or questIcons[1])
            if completed then card.icon:SetVertexColor(unpack(finishedQuestColor))
            else card.icon:SetVertexColor(1, 1, 1) end
            card.title:SetText(QuestName(id))
            card.state:SetTextColor(unpack(completed and finishedQuestColor or Style.gold))
            card.state:SetText(questStatusNames[status] or "")
        end)
    chain.scroll:SetPoint("TOPLEFT", 10, -37)
    chain.scroll:EnableMouseWheel(true)
    chain:Hide()
end

local function BuildQuestPane(right, ui, SingleLine, Panel)
    local header = CreateFrame("Frame", nil, right, "BackdropTemplate")
    Style.Trim(header, 11, {0.19, 0.12, 0.077, 1})
    header:SetPoint("TOPLEFT", 7, -7)
    header:SetPoint("BOTTOMRIGHT", right, "TOPRIGHT", -7, -78)
    sheet.questHeader = header
    sheet.questHeading = ui.Text(header, 18, {1, 0.94, 0.82})
    sheet.questHeading:SetPoint("TOPLEFT", 11, -9)
    sheet.questHeading:SetWidth(388)
    sheet.questHeading:SetJustifyV("TOP")
    sheet.questHeading:SetMaxLines(2)
    sheet.questMeta = SingleLine(header, 11, Style.gold, 373)
    sheet.questState = ui.Text(header, 11, Style.gold)
    sheet.questState:SetPoint("TOPRIGHT", -11, -11)
    sheet.questCheck = header:CreateTexture(nil, "OVERLAY")
    sheet.questCheck:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    sheet.questCheck:SetVertexColor(0.22, 0.74, 0.33)
    sheet.questCheck:SetSize(25, 25)
    sheet.questCheck:SetPoint("TOPRIGHT", -6, -4)
    sheet.questChainButton = ui.Button(header, "Quest chain", 116, function()
        if questChainRoot then SetQuestChain(nil)
        else SetQuestChain(selectedQuest) end
    end)
    sheet.questChainButton:SetPoint("BOTTOMRIGHT", -10, 7)
    sheet.questChainButton:SetHeight(22)
    questScroll = CreateFrame("ScrollFrame", nil, right, "UIPanelScrollFrameTemplate")
    questScroll:SetPoint("TOPLEFT", 15, -85)
    questScroll:SetSize(501, 241)
    local questContent = CreateFrame("Frame", nil, questScroll)
    questContent:SetSize(497, 1)
    questScroll:SetScrollChild(questContent)
    questScroll:EnableMouseWheel(true)
    local function Body(parent, size)
        local label = Style.Ink(ui.Text(parent, size), questInk)
        label:SetWidth(491)
        label:SetJustifyV("TOP")
        label:SetSpacing(2)
        return label
    end
    local objectives = CreateFrame("Frame", nil, questContent, "BackdropTemplate")
    Style.Trim(objectives, 10, questCard)
    objectives:SetWidth(491)
    objectives:SetPoint("TOPLEFT")
    objectives.title = Style.Ink(ui.Text(objectives, 13), questInk)
    objectives.title:SetPoint("TOPLEFT", 11, -9)
    objectives.prose = Body(objectives, 13)
    objectives.prose:SetWidth(469)
    objectives.prose:SetPoint("TOPLEFT", 11, -31)
    objectives.rows, objectives.tiles = {}, {}
    objectives.makeRow = function()
        local row = CreateFrame("Frame", nil, objectives)
        row:SetWidth(471)
        local background = row:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints()
        background:SetColorTexture(0.44, 0.29, 0.14, 0.10)
        row.text = Body(row, 13)
        row.text:SetPoint("TOPLEFT", 22, -5)
        row.checked = row:CreateTexture(nil, "ARTWORK")
        row.checked:SetPoint("TOPLEFT", 3, -4)
        row.checked:SetSize(15, 15)
        row.checked:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        row.checked:SetVertexColor(0.24, 0.70, 0.34)
        row.progress = Style.Ink(SingleLine(row, 12, nil, 81), questInk)
        row.progress:SetJustifyH("RIGHT")
        row.progress:SetPoint("RIGHT", -8, 0)
        return row
    end
    sheet.questObjectives = objectives
    sheet.questDescription = Body(questContent, 13)
    for i = 1, 2 do
        local stop = CreateFrame("Frame", nil, questContent, "BackdropTemplate")
        Style.Trim(stop, 10, questCard)
        stop.stop = i
        stop:SetWidth(491)
        local mark = stop:CreateTexture(nil, "ARTWORK")
        mark:SetSize(15, 15)
        mark:SetPoint("TOPLEFT", 10, -8)
        mark:SetTexture(questIcons[i])
        stop.tag = Style.Ink(ui.Text(stop, 11), questMuted)
        stop.tag:SetPoint("TOPLEFT", 30, -10)
        stop.note = Style.Ink(SingleLine(stop, 10, nil, 155), questMuted)
        stop.note:SetPoint("LEFT", stop.tag, "RIGHT", 9, 0)
        stop.name = Body(stop, 13)
        stop.name:SetPoint("TOPLEFT", 11, -26)
        stop.hint = Body(stop, 11)
        stop.hint:SetTextColor(unpack(questMuted))
        stop.action = ui.Button(stop, "", 116, function() OpenQuestStop(stop, 1) end)
        stop.action:SetPoint("RIGHT", -10, 0)
        stop.action:SetHeight(24)
        questStops[i] = stop
    end
    local rewards = CreateFrame("Frame", nil, questContent)
    rewards:SetSize(491, 19)
    rewards.xp = Style.Ink(ui.Text(rewards, 13), questInk)
    rewards.xp:SetPoint("LEFT")
    rewards.money = Style.Ink(ui.Text(rewards, 13), questInk)
    sheet.questRewards = rewards
    local function RewardGrid()
        local grid = CreateFrame("Frame", nil, questContent)
        grid:SetWidth(491)
        grid.tiles = {}
        return grid
    end
    sheet.questFixedRewards = RewardGrid()
    sheet.questChoiceRewards = RewardGrid()
    sheet.makeQuestSection = function()
        return Style.Ink(ui.Text(questContent, 13), questInk)
    end
    sheet.makeQuestLink = function()
        local button = CreateFrame("Button", nil, questContent, "BackdropTemplate")
        Style.Row(button)
        button:SetSize(491, 29)
        button.icon = button:CreateTexture(nil, "ARTWORK")
        button.icon:SetSize(19, 19)
        button.icon:SetPoint("LEFT", 6, 0)
        button.label = SingleLine(button, 12, nil, 325)
        button.label:SetPoint("LEFT", 32, 0)
        button.state = ui.Text(button, 11, Style.gold)
        button.state:SetPoint("RIGHT", -10, 0)
        function button:Bind(entry)
            if self.entry and (self.entry.kind ~= entry.kind or self.entry.id ~= entry.id)
                and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
            self.entry, self.boss = entry, nil
            local kind, id = entry.kind, entry.id
            local label, action, enabled
            if kind == "i" then
                label = type(entry.name) == "string" and entry.name ~= "" and entry.name or ItemName({id = id})
                if type(entry.amount) == "number" and entry.amount > 1 then
                    label = entry.amount .. " × " .. label
                end
                self.icon:SetTexture(entry.icon or QuestItemIcon(id))
                enabled, action = true, "View item  >"
            else
                label = QuestReference({kind, id, entry.amount})
                self.boss = kind == "n" and QuestSourceBoss({{"n", id}})
                if self.boss then
                    SetBossIcon(self.icon, self.boss)
                    local floors = InstanceFloors(sheet.instance)
                    local position = sheet.instance.positions[self.boss[1]]
                    enabled, action = true, position and floors[position[1]] and "Boss on map  >" or "View loot  >"
                else
                    self.icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
                    enabled = kind == "n" and type(ML.db.mobs[id] or CatalogNPC(id)) == "table"
                    action = enabled and "Open bestiary  >"
                end
            end
            if not self.boss then self.icon.boss, self.icon.display = nil, nil end
            self.label:SetText(label)
            self.state:SetText(action or "")
            self:SetEnabled(enabled == true)
        end
        button:SetScript("OnClick", function(self)
            local entry = self.entry
            if entry.kind == "i" then ML.OpenItem(entry.id)
            elseif self.boss then OpenQuestStop(self, 1)
            elseif entry.kind == "n" then ML.OpenMob(entry.id) end
        end)
        button:SetScript("OnEnter", function(self)
            local entry = self.entry
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if entry.kind == "i" then
                local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. entry.id)
                if ok and GameTooltip:NumLines() > 0 then GameTooltip:Show(); return end
            end
            GameTooltip:AddLine(self.label:GetText(), 1, 0.84, 0.45, true)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
        button:SetScript("OnHide", button:GetScript("OnLeave"))
        return button
    end

    routeMap = Panel(sheet, 324, -252, 548, 341)
    Style.Parchment(routeMap, 4)
    routeMap.title = Style.Ink(SingleLine(routeMap, 15, nil, 510))
    routeMap.title:SetPoint("TOPLEFT", 15, -10)
    routeMap.location = Style.Ink(SingleLine(routeMap, 11, nil, 510), Style.muted)
    routeMap.location:SetPoint("TOPLEFT", 15, -30)
    routeMap.canvas = CreateFrame("Frame", nil, routeMap)
    routeMap.canvas.tiles = {}
    routeMap.canvas:SetPoint("TOP", 0, -48)
    AddPlayerDot(routeMap.canvas)
    routeMap.marker = CreateFrame("Frame", nil, routeMap.canvas, "BackdropTemplate")
    Style.Trim(routeMap.marker, 10)
    routeMap.marker:SetSize(21, 24)
    routeMap.marker.label = ui.Text(routeMap.marker, 16, {1, 0.85, 0.1})
    routeMap.marker.label:SetPoint("CENTER")
    routeMap.missing = Style.Ink(ui.Text(routeMap, 13))
    routeMap.missing:SetPoint("CENTER")
    routeMap.missing:SetText("Map artwork is unavailable for this location.")
    local closeRoute = ui.Button(routeMap, "< Quest", 90, ML.GoBack)
    closeRoute:SetPoint("BOTTOMLEFT", 13, 10)
    routeMap.next = ui.Button(routeMap, "", 160, function()
        if routePoint then OpenQuestStop(routePoint, routePoint.index % #routePoint.points + 1) end
    end)
    routeMap.next:SetPoint("BOTTOM", 0, 10)
    routeMap.waypoint = ui.Button(routeMap, "Set waypoint", 119, function()
        if routePoint then ML.PinLocation(routePoint) end
    end)
    routeMap.waypoint:SetPoint("BOTTOMRIGHT", -13, 10)
end

local function BuildDungeonMap(ui, SingleLine, Panel)
    mapPanel = Panel(sheet, 301, -171, 571, 422)
    Style.Parchment(mapPanel, 4)
    mapViewport = CreateFrame("Frame", nil, mapPanel, "BackdropTemplate")
    Style.Trim(mapViewport, 10, {0.10, 0.075, 0.05, 1})
    mapViewport:SetClipsChildren(true)
    mapViewport:EnableMouse(true)
    mapViewport:EnableMouseWheel(true)
    mapCanvas = CreateFrame("Frame", nil, mapViewport)
    mapCanvas.tiles = {}
    AddPlayerDot(mapCanvas)
    mapEmpty = ui.Text(mapViewport, 14)
    mapEmpty:SetPoint("CENTER")
    mapEmpty:SetText("No dungeon map is available for this instance.")
    mapPanel.mapTitle = Style.Ink(SingleLine(mapPanel, 17, nil, 282))
    mapPanel.mapTitle:SetPoint("TOPLEFT", 14, -10)
    floorName = Style.Ink(SingleLine(mapPanel, 11, nil, 275), Style.muted)
    floorName:SetPoint("TOPLEFT", 14, -31)
    mapPanel.bossList = ui.Button(mapPanel, "Expand map", 91, function()
        mapView.showBossList = not mapView.showBossList
        DrawMap(sheet.instance)
    end)
    mapPanel.bossList:SetPoint("TOPRIGHT", -12, -14)
    mapPanel.bossList:SetHeight(22)
    mapPanel.questToggle = ui.Button(mapPanel, "Quest pins", 81, function()
        mapView.showQuests = not mapView.showQuests
        mapView.quests = MapMarkers(sheet.instance, mapView.floor)
        DrawMapArtwork()
        mapPanel.questToggle.selectedMark:SetShown(mapView.showQuests)
    end)
    mapPanel.questToggle:SetPoint("RIGHT", mapPanel.bossList, "LEFT", -5, 0)
    mapPanel.questToggle:SetHeight(22)
    mapPanel.follow = ui.Button(mapPanel, "Follow floor", 85, function()
        mapView.followFloor = not mapView.followFloor
        if mapView.followFloor then selectedFloor = nil; ResetMapCamera() end
        DrawMap(sheet.instance)
    end)
    mapPanel.follow:SetPoint("RIGHT", mapPanel.questToggle, "LEFT", -5, 0)
    mapPanel.follow:SetHeight(22)
    local function ChooseFloor(index, follow)
        if selectedFloor == index then return end
        if not follow then ML.PushView() end
        selectedFloor, mapView.followFloor = index, follow == true
        ResetMapCamera()
        DrawMap(sheet.instance)
    end
    mapCanvas.onPlayerMap = function(playerMap)
        if not mapView.followFloor or not mapCanvas.instance or not playerMap then return end
        local index = FloorIndex(mapCanvas.instance.floors, playerMap)
        if index then ChooseFloor(index, true) end
    end

    local function Zoom(amount, cx, cy)
        if not mapView.floor then return end
        local previous = mapView.zoom
        local zoom = math.max(1, math.min(4, previous * amount))
        if zoom == previous then return end
        local ratio = zoom / previous
        mapView.zoom = zoom
        mapView.x = cx - (cx - mapView.x) * ratio
        mapView.y = cy - (cy - mapView.y) * ratio
        DrawMapArtwork()
    end
    local function Cursor()
        local x, y = GetCursorPosition()
        local scale = mapViewport:GetEffectiveScale()
        return x / scale, y / scale
    end
    mapViewport:SetScript("OnMouseWheel", function(self, delta)
        local x, y = Cursor()
        local centerX, centerY = self:GetCenter()
        if centerX and centerY then Zoom(delta > 0 and 1.25 or 0.8, x - centerX, y - centerY) end
    end)
    local function StopDrag(self)
        mapView.drag = nil
        self:SetScript("OnUpdate", nil)
    end
    mapViewport:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" or mapView.zoom <= 1 then return end
        local x, y = Cursor()
        mapView.drag = {x = x, y = y, left = mapView.x, bottom = mapView.y}
        self:SetScript("OnUpdate", function(frame)
            local drag = mapView.drag
            if not drag or not IsMouseButtonDown("LeftButton") then StopDrag(frame); return end
            local nowX, nowY = Cursor()
            mapView.x, mapView.y = drag.left + nowX - drag.x, drag.bottom + nowY - drag.y
            PlaceMapCanvas()
        end)
    end)
    mapViewport:SetScript("OnMouseUp", StopDrag)
    mapViewport:SetScript("OnHide", StopDrag)

    mapPanel.zoomIn = ui.Button(mapPanel, "+", 25, function() Zoom(1.25, 0, 0) end)
    mapPanel.zoomIn:SetPoint("BOTTOMRIGHT", -12, 8)
    mapPanel.zoomOut = ui.Button(mapPanel, "−", 25, function() Zoom(0.8, 0, 0) end)
    mapPanel.zoomOut:SetPoint("RIGHT", mapPanel.zoomIn, "LEFT", -3, 0)
    mapPanel.fit = ui.Button(mapPanel, "Fit", 42, function() ResetMapCamera(); DrawMapArtwork() end)
    mapPanel.fit:SetPoint("RIGHT", mapPanel.zoomOut, "LEFT", -6, 0)
    for _, button in ipairs({mapPanel.zoomIn, mapPanel.zoomOut, mapPanel.fit}) do button:SetHeight(21) end
    mapPanel.zoomLabel = Style.Ink(SingleLine(mapPanel, 11, nil, 50), Style.muted)
    mapPanel.zoomLabel:SetJustifyH("RIGHT")
    mapPanel.zoomLabel:SetPoint("RIGHT", mapPanel.fit, "LEFT", -7, 0)
    mapPanel.pinSize = ui.Button(mapPanel, "Portraits", 80, function(self)
        bossPinSize = bossPinSize == 26 and 32 or bossPinSize == 32 and 38 or 26
        self:SetText(("Pins %d"):format(bossPinSize))
        DrawMapArtwork()
    end)
    mapPanel.pinSize:SetHeight(21)
    mapPanel.pinSize:SetPoint("RIGHT", mapPanel.zoomLabel, "LEFT", -5, 0)
    local mapHelp = Style.Ink(ui.Text(mapPanel, 10), Style.muted)
    mapHelp:SetPoint("BOTTOMLEFT", 13, 14)
    mapHelp:SetText("Scroll to zoom · Drag to pan")

    mapPanel.floorLabel = Style.Ink(ui.Text(mapPanel, 12), Style.muted)
    mapPanel.floorLabel:SetPoint("TOPLEFT", 14, -57)
    mapPanel.floorLabel:SetText("Floors")
    mapPanel.makeFloorButton = function(index)
        local button = CreateFrame("Button", nil, mapPanel, "BackdropTemplate")
        Style.Row(button)
        button:SetWidth(85)
        button.selectedMark = Style.TabMark(button)
        button.caption = SingleLine(button, 10, nil, 73)
        button.caption:SetPoint("TOPLEFT", 6, -5)
        button.caption:SetText(("Floor %d"):format(index))
        button.note = SingleLine(button, 9, quiet, 73)
        button.note:SetPoint("TOPLEFT", 6, -17)
        button:SetScript("OnClick", function() ChooseFloor(index) end)
        button:SetScript("OnEnter", function(self)
            if not self.floorName then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self.floorName, 1, 0.84, 0.45, true)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
        button:SetScript("OnHide", button:GetScript("OnLeave"))
        return button
    end

    local function OverlayPin(click, parent)
        parent = parent or mapCanvas
        local pin = CreateFrame("Button", nil, parent, "BackdropTemplate")
        Style.Row(pin)
        pin:SetSize(20, 20)
        pin:SetFrameLevel(parent:GetFrameLevel() + 6)
        pin.icon = pin:CreateTexture(nil, "ARTWORK")
        pin.icon:SetPoint("TOPLEFT", 3, -3)
        pin.icon:SetPoint("BOTTOMRIGHT", -3, 3)
        pin.label = ui.Text(pin, 12, Style.gold)
        pin.label:SetPoint("CENTER")
        pin:SetScript("OnClick", click)
        pin:SetScript("OnEnter", function(self)
            local entry = self.entry
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(entry.quest and QuestName(entry.quest) or entry.label, 1, 0.84, 0.45, true)
            GameTooltip:AddLine(self.actionText, 1, 1, 1)
            GameTooltip:Show()
        end)
        pin:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
        pin:SetScript("OnHide", pin:GetScript("OnLeave"))
        return pin
    end
    mapPanel.makeLinkPin = function(parent)
        local function CanSetEntranceWaypoint(entry)
            return entry.entrance and C_Map and C_Map.OpenWorldMap and C_Map.SetUserWaypoint
                and UiMapPoint and UiMapPoint.CreateFromCoordinates
                and (not C_SuperTrack or C_SuperTrack.SetSuperTrackedUserWaypoint)
                and ReadValue(C_Map.CanSetUserWaypointOnMap, entry.map) == true
        end
        local pin = OverlayPin(function(self)
            if self.entry.floor then
                ChooseFloor(self.entry.floor)
            elseif C_Map and C_Map.OpenWorldMap and not InCombatLockdown() then
                if CanSetEntranceWaypoint(self.entry) and ML.PinLocation(self.entry.waypoint or self.entry) then return end
                pcall(C_Map.OpenWorldMap, self.entry.map)
            end
        end, parent)
        pin:SetFrameLevel(pin:GetFrameLevel() + 1)
        pin.stairs = {}
        for step = 1, 3 do
            local tread = pin:CreateTexture(nil, "ARTWORK")
            tread:SetColorTexture(1, 0.84, 0.47)
            tread:SetSize(3, 3 * step)
            tread:SetPoint("BOTTOMLEFT", 5 + 3 * (step - 1), 5)
            pin.stairs[step] = tread
        end
        function pin:Bind(entry)
            if self.entry ~= entry and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
            self.entry = entry
            if entry.floor then
                self:SetSize(entry.floor > 9 and 34 or 28, 21)
                self.icon:Hide()
                for _, tread in ipairs(self.stairs) do tread:SetShown(not entry.direction) end
                self.label:ClearAllPoints()
                if entry.direction then
                    self.label:SetPoint("CENTER")
                    self.label:SetText(entry.direction < 0 and ("< %d"):format(entry.floor)
                        or ("%d >"):format(entry.floor))
                else
                    self.label:SetPoint("RIGHT", -4, 0)
                    self.label:SetText(entry.floor)
                end
                self.label:Show()
                self.actionText = ("Go to floor %d"):format(entry.floor)
                return
            end
            self:SetSize(20, 20)
            for _, tread in ipairs(self.stairs) do tread:Hide() end
            self.label:ClearAllPoints()
            self.label:SetPoint("CENTER")
            local atlas = entry.atlas
            local hasIcon = type(atlas) == "string" and atlas ~= "" and C_Texture and C_Texture.GetAtlasInfo
                and ReadValue(C_Texture.GetAtlasInfo, atlas)
            if hasIcon then
                self.icon:SetAtlas(atlas)
            elseif entry.entrance then
                self.icon:SetTexture("Interface\\Icons\\Spell_Arcane_PortalStormwind")
                hasIcon = true
            end
            self.icon:SetShown(hasIcon and true or false)
            self.label:SetShown(not hasIcon)
            self.label:SetText(">")
            self.actionText = CanSetEntranceWaypoint(entry) and "Set waypoint" or "Open world map"
        end
        return pin
    end
    mapPanel.floorNavigation = {}
    for _, direction in ipairs({-1, 1}) do
        local button = mapPanel.makeLinkPin(mapViewport)
        button:SetPoint("TOP" .. (direction < 0 and "LEFT" or "RIGHT"), direction < 0 and 8 or -8, -8)
        button:Hide()
        mapPanel.floorNavigation[direction] = button
    end
    mapPanel.makeQuestPin = function()
        local pin = OverlayPin(function(self) SelectQuestLink(self.entry.quest) end)
        function pin:Bind(entry)
            self.entry = entry
            self.icon:SetTexture(questIcons[entry.kind == "start" and 1 or 2])
            self.icon:SetVertexColor(entry.kind == "done" and 0.45 or 1, 1, entry.kind == "done" and 0.55 or 1)
            self.actionText = (entry.kind == "start" and "Quest start") or (entry.kind == "turnin" and "Turn in")
                or (entry.kind == "done" and "Completed quest") or (entry.kind == "source" and "Possible item source")
                or "Quest objective"
        end
        return pin
    end
    sheet.mapSide = Panel(sheet, 26, -171, 266, 422)
    Style.Parchment(sheet.mapSide, 4)
    mapLegend = Style.Ink(SingleLine(sheet.mapSide, 14, nil, 240))
    mapLegend:SetPoint("TOPLEFT", 12, -14)
    mapPanel.makePin = function()
        local pin = CreateFrame("Button", nil, mapCanvas)
        pin:SetSize(bossPinSize, bossPinSize)
        local backing = pin:CreateTexture(nil, "BACKGROUND")
        backing:SetAllPoints()
        backing:SetColorTexture(0.06, 0.04, 0.025, 1)
        MaskCircle(pin, backing)
        pin.rim = pin:CreateTexture(nil, "BORDER")
        pin.rim:SetPoint("TOPLEFT", 1, -1)
        pin.rim:SetPoint("BOTTOMRIGHT", -1, 1)
        pin.rim:SetColorTexture(1, 1, 1, 1)
        MaskCircle(pin, pin.rim)
        pin.icon = pin:CreateTexture(nil, "ARTWORK")
        pin.icon:SetPoint("TOPLEFT", 3, -3)
        pin.icon:SetPoint("BOTTOMRIGHT", -3, 3)
        MaskCircle(pin, pin.icon)
        pin:SetScript("OnClick", function(self) ShowBossLoot(self.entry.boss) end)
        pin:SetScript("OnEnter", function(self)
            HighlightBoss(self.entry.boss[1])
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(BossName(self.entry.boss, true), 1, 0.82, 0)
            if mapView.floor and mapView.floor.minimap then GameTooltip:AddLine("Approximate location", 1, 1, 1) end
            GameTooltip:AddLine("Click to view loot.", 1, 1, 1)
            GameTooltip:Show()
        end)
        pin:SetScript("OnLeave", function(self)
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
            HighlightBoss(selectedBoss)
        end)
        pin:SetScript("OnHide", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
        return pin
    end
    mapList = Style.ScrollRows(sheet.mapSide, 229, 365, 41, function(content, width, height)
        local row = CreateFrame("Button", nil, content, "BackdropTemplate")
        Style.Row(row)
        row:SetSize(width, height)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(26, 26)
        row.icon:SetPoint("LEFT", 6, 0)
        row.name = SingleLine(row, 11, nil, width - 46)
        row.name:SetPoint("TOPLEFT", 39, -6)
        row.floor = SingleLine(row, 10, quiet, width - 46)
        row.floor:SetPoint("TOPLEFT", 39, -21)
        row:SetScript("OnEnter", function(self) HighlightBoss(self.entry.boss[1]) end)
        row:SetScript("OnLeave", function() HighlightBoss(selectedBoss) end)
        row:SetScript("OnClick", function(self)
            local entry = self.entry
            if not entry.position or (selectedBoss == entry.boss[1] and selectedFloor == entry.position[1]) then
                ShowBossLoot(entry.boss)
                return
            end
            ML.PushView()
            local keepZoom = selectedFloor == entry.position[1] and mapView.zoom > 1
            selectedBoss, selectedFloor = entry.boss[1], entry.position[1]
            mapView.followFloor = false
            if keepZoom then
                mapView.x = (0.5 - entry.position[2]) * mapCanvas:GetWidth()
                mapView.y = (entry.position[3] - 0.5) * mapCanvas:GetHeight()
            else
                ResetMapCamera()
            end
            DrawMap(sheet.instance)
        end)
        return row
    end, function(row, entry)
        SetBossIcon(row.icon, entry.boss)
        row.name:SetText(BossName(entry.boss, true))
        local floor = entry.position and sheet.instance.floors[entry.position[1]]
        row.floor:SetText(floor and (floor.name or sheet.instance.name) or "View loot")
        Style.SelectRow(row, selectedBoss == entry.boss[1] and floor == sheet.instance.floors[selectedFloor])
    end)
    mapList:SetPoint("TOPLEFT", 10, -41)
    mapList:EnableMouseWheel(true)
end

local function OnDungeonEvent(_, event, id, success)
    local questStatusChanged = event == "QUEST_LOG_UPDATE" or event == "QUEST_ACCEPTED"
        or event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" or event == "PLAYER_ENTERING_WORLD"
    if questStatusChanged then wipe(questSummaries) end
    if not page:IsVisible() or metadataRefresh then return end
    id = ML.Public(id)
    success = ML.Public(success)
    local relevant = mode == "quests" and (questStatusChanged
        or event == "QUEST_DATA_LOAD_RESULT" and success and requestedQuests[id]
        or event == "GET_ITEM_INFO_RECEIVED" and success and requestedItems[id])
        or mode == "map" and mapView.showQuests and questStatusChanged
        or mode == "loot" and event == "GET_ITEM_INFO_RECEIVED" and success and requestedItems[id]
    if gallery:IsVisible() then
        if not questStatusChanged then return end
    elseif not relevant then
        return
    end
    metadataRefresh = true
    C_Timer.After(0.1, function()
        metadataRefresh = nil
        if gallery:IsVisible() then
            for _, card in ipairs(instanceCards) do
                if card:IsVisible() then
                    UpdateCardQuests(card)
                    if GameTooltip:IsOwned(card) then card:GetScript("OnEnter")(card) end
                end
            end
        elseif sheet:IsVisible() then
            if mode == "quests" then ML.RefreshDungeons()
            elseif mode == "map" then
                mapView.quests = MapMarkers(sheet.instance, mapView.floor)
                DrawMapArtwork()
            elseif mode == "loot" then details:Fill(visibleDetails) end
        end
    end)
end

function ML.BuildDungeons(parent, ui)
    page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints()
    gallery = CreateFrame("Frame", nil, page)
    gallery:SetAllPoints()
    sheet = CreateFrame("Frame", nil, page)
    sheet:SetAllPoints()

    local function Panel(parentFrame, x, y, width, height)
        local panel = ui.Panel(parentFrame)
        panel:SetPoint("TOPLEFT", x, y)
        panel:SetSize(width, height)
        Style.Trim(panel, 13, paper)
        return panel
    end
    local function SingleLine(parentFrame, size, color, width)
        local label = ui.Text(parentFrame, size, color)
        label:SetWidth(width)
        label:SetWordWrap(false)
        return label
    end
    local function Row(content, width, height)
        local row = CreateFrame("Button", nil, content, "BackdropTemplate")
        row:SetSize(width, height)
        Style.Row(row)
        row.title = SingleLine(row, 12, nil, width - 58)
        row.title:SetPoint("TOPLEFT", 48, -7)
        row.note = SingleLine(row, 10, quiet, width - 58)
        row.note:SetPoint("TOPLEFT", 48, -25)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(30, 30)
        row.icon:SetPoint("LEFT", 8, 0)
        row:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
        return row
    end
    local function Backing(parentFrame, alpha)
        local backing = parentFrame:CreateTexture(nil, "ARTWORK")
        backing:SetColorTexture(0.04, 0.025, 0.017, alpha)
        return backing
    end
    local function Cover(parentFrame, opacity, height)
        Style.Parchment(parentFrame, 4)
        local art = parentFrame:CreateTexture(nil, "BACKGROUND", nil, 2)
        art:SetPoint("TOPLEFT", 4, -4)
        art:SetPoint("BOTTOMRIGHT", -4, 4)
        local shadow = Backing(parentFrame, opacity)
        shadow:SetPoint("BOTTOMLEFT", 4, 4)
        shadow:SetPoint("BOTTOMRIGHT", -4, 4)
        if height then shadow:SetHeight(height) else shadow:SetPoint("TOPLEFT", 4, -4) end
        return art
    end

    search = CreateFrame("EditBox", nil, gallery, "InputBoxTemplate")
    search:SetSize(274, 27)
    search:SetPoint("TOPLEFT", 32, -130)
    search:SetAutoFocus(false)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local hint = ui.Text(search, 11, quiet)
    hint:SetPoint("LEFT", 7, 0)
    hint:SetText("Search instances")
    search:SetScript("OnTextChanged", function(self)
        hint:SetShown(self:GetText() == "")
        if directory and self:IsVisible() then
            ML.SetViewScroll(directory, 0)
            ML.RefreshDungeons()
        end
    end)
    page:SetScript("OnHide", function() search:ClearFocus() end)
    for index, option in ipairs(filtersList) do
        local key = option.key
        local button = ui.Button(gallery, option.label, 103, function()
            if filter == key then return end
            ML.PushView()
            filter = key
            ML.SetViewScroll(directory, 0)
            ML.RefreshDungeons()
        end)
        button:SetPoint("TOPRIGHT", -28 - (#filtersList - index) * 109, -130)
        filterButtons[key] = button
    end

    local frame = Panel(gallery, 26, -171, 846, 422)
    Style.Parchment(frame, 4)
    directory = Style.ScrollRows(frame, 807, 397, cardStride, function(content, width, height)
        local line = CreateFrame("Frame", nil, content)
        line:SetSize(width, height)
        line.cards = {}
        local gap = 9
        local cardWidth = (width - (cardColumns - 1) * gap) / cardColumns
        for index = 1, cardColumns do
            local card = CreateFrame("Button", nil, line, "BackdropTemplate")
            card:SetSize(cardWidth, height - 6)
            card:SetPoint("TOPLEFT", (index - 1) * (cardWidth + gap), 0)
            Style.Trim(card, 11)
            card.art = Cover(card, 0.78, 64)
            card.icon = card:CreateTexture(nil, "ARTWORK")
            card.icon:SetSize(42, 42)
            card.icon:SetPoint("TOP", 0, -18)
            local glow = card:CreateTexture(nil, "HIGHLIGHT")
            glow:SetAllPoints()
            glow:SetColorTexture(0.95, 0.68, 0.28, 0.12)
            card.title = SingleLine(card, 14, Style.gold, cardWidth - 26)
            card.title:SetPoint("BOTTOMLEFT", 13, 44)
            card.note = SingleLine(card, 11, quiet, cardWidth - 26)
            card.note:SetPoint("BOTTOMLEFT", 13, 28)
            card.noQuests = ui.Text(card, 10, quiet)
            card.noQuests:SetPoint("BOTTOMLEFT", 13, 11)
            card.noQuests:SetText("No listed quests")
            card.questBadges = {}
            local badgeWidth = (cardWidth - 26) / 2
            for position, faction in ipairs({"Alliance", "Horde"}) do
                local badge = CreateFrame("Frame", nil, card)
                badge:SetSize(badgeWidth, 14)
                badge:SetPoint("BOTTOMLEFT", 13 + (position - 1) * badgeWidth, 9)
                local icon = badge:CreateTexture(nil, "ARTWORK")
                icon:SetSize(14, 14)
                icon:SetPoint("LEFT")
                SetFactionIcon(icon, faction)
                badge.text = SingleLine(badge, 10, quiet, badgeWidth - 21)
                badge.text:SetPoint("LEFT", icon, "RIGHT", 3, 0)
                card.questBadges[faction] = badge
            end
            card.coinBadge = CreateFrame("Frame", nil, card, "BackdropTemplate")
            Style.Trim(card.coinBadge, 8, {0.10, 0.075, 0.048, 0.94})
            card.coinBadge:SetHeight(22)
            card.coinBadge:SetPoint("TOPRIGHT", -8, -8)
            card.coinText = ui.Text(card.coinBadge, 11, Style.gold)
            card.coinText:SetPoint("CENTER")
            instanceCards[#instanceCards + 1] = card
            card:SetScript("OnClick", function(self)
                if not self.instance then return end
                ML.PushView()
                search:ClearFocus()
                SelectInstance(self.instance.id)
            end)
            card:SetScript("OnEnter", function(self)
                if not self.instance then return end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(self.instance.name, 1, 0.82, 0)
                GameTooltip:AddLine(InstanceMeta(self.instance))
                local summary = QuestSummary(self.instance)
                if summary.Alliance + summary.Horde + summary.shared > 0 then
                    for _, faction in ipairs({"Alliance", "Horde"}) do
                        local label = faction
                        if faction == summary.home and summary.completed then
                            label = label .. " (current character)"
                        end
                        GameTooltip:AddDoubleLine(label, FactionQuestCount(summary, faction), 1, 1, 1, 1, 0.84, 0.51)
                    end
                    if summary.shared > 0 then
                        GameTooltip:AddDoubleLine("Shared by both factions", QuestCountText(summary.shared),
                            0.8, 0.73, 0.62, 0.8, 0.73, 0.62)
                    end
                else
                    GameTooltip:AddLine("No listed quests", unpack(quiet))
                end
                GameTooltip:AddDoubleLine("Coin loot across recorded sessions", ML.SessionMoneyText(InstanceCoins(self.instance)),
                    1, 1, 1, 1, 0.84, 0.51)
                GameTooltip:Show()
            end)
            card:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
            card:SetScript("OnHide", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
            line.cards[index] = card
        end
        return line
    end, function(line, entries)
        for index, card in ipairs(line.cards) do
            local instance = entries[index]
            if card.instance ~= instance and GameTooltip:IsOwned(card) then GameTooltip:Hide() end
            card.instance = instance
            card:SetShown(instance ~= nil)
            if instance then
                local hasCover = SetCover(card.art, instance)
                local onyxia = instance.id == 760 and instance.encounters[1]
                local hasIcon = not hasCover and (type(onyxia) == "table"
                    or instance.icon > 0 and instance.icon ~= 409547)
                if hasIcon then
                    if onyxia then SetBossIcon(card.icon, onyxia)
                    else
                        card.icon.boss, card.icon.display = nil, nil
                        card.icon:SetTexture(instance.icon)
                    end
                end
                card.icon:SetShown(hasIcon)
                card.title:SetText(instance.name)
                card.note:SetText(InstanceMeta(instance))
                UpdateCardQuests(card)
                UpdateCoinBadge(card)
            end
        end
    end)
    directory:SetPoint("TOPLEFT", 10, -12)
    directory:EnableMouseWheel(true)
    directoryEmpty = Style.Ink(ui.Text(frame, 14))
    directoryEmpty:SetPoint("CENTER")
    directoryEmpty:SetText("No instances match your search.")

    local back = ui.Button(sheet, "< Instances", 113, function()
        ML.PushView()
        SelectInstance(nil)
    end)
    back:SetPoint("TOPLEFT", 26, -130)
    local function SetMode(value)
        if mode == value and not routePoint then return end
        ML.PushView()
        mode, routePoint = value, nil
        if mode == "map" then
            selectedFloor = nil
            mapView.followFloor = true
            ResetMapCamera()
            ML.SetViewScroll(mapList, 0)
        end
        ML.SetViewScroll(encounters, 0)
        ML.SetViewScroll(details, 0)
        ML.SetViewScroll(questScroll, 0)
        ML.RefreshDungeons()
    end
    questsTab = ui.Button(sheet, "Quests", 105, function() SetMode("quests") end)
    questsTab:SetPoint("TOPRIGHT", -28, -130)
    lootTab = ui.Button(sheet, "Bosses & loot", 128, function() SetMode("loot") end)
    lootTab:SetPoint("RIGHT", questsTab, "LEFT", -7, 0)
    mapTab = ui.Button(sheet, "Map", 96, function() SetMode("map") end)
    mapTab:SetPoint("RIGHT", lootTab, "LEFT", -7, 0)

    local header = Panel(sheet, 26, -171, 846, 71)
    sheet.header = header
    sheet.cover = Cover(header, 0.68)
    pageTitle = SingleLine(header, 22, Style.gold, 797)
    pageTitle:SetPoint("TOPLEFT", 16, -11)
    pageMeta = SingleLine(header, 11, quiet, 797)
    pageMeta:SetPoint("TOPLEFT", 17, -40)

    local left = Panel(sheet, 26, -252, 288, 341)
    sheet.left = left
    Style.Parchment(left, 4)
    listTitle = Style.Ink(ui.Text(left, 15))
    listTitle:SetPoint("TOPLEFT", 14, -12)
    listTitle:SetText("Encounters")
    encounters = Style.ScrollRows(left, 247, 293, encounterStride, function(content, width, height)
        local row = CreateFrame("Button", nil, content, "BackdropTemplate")
        row:SetSize(width, height)
        Style.Row(row)
        row.portrait = ML.CreateMobPortrait(row, 38)
        row.portrait:SetPoint("LEFT", 12, 0)
        row.title = SingleLine(row, 13, nil, width - 84)
        row.title:SetPoint("TOPLEFT", 74, -12)
        row.note = SingleLine(row, 11, quiet, width - 123)
        row.note:SetPoint("TOPLEFT", 74, -35)
        row.count = ui.Text(row, 18, Style.gold)
        row.count:SetPoint("RIGHT", -10, -5)
        row:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
        row:SetScript("OnHide", row:GetScript("OnLeave"))
        row:SetScript("OnClick", function(self)
            local entry = self.entry
            if entry[1] == selectedBoss then return end
            ML.PushView()
            selectedBoss, selectedFloor = entry[1], nil
            ML.SetViewScroll(details, 0)
            ML.RefreshDungeons()
        end)
        row:SetScript("OnEnter", function(self)
            local entry = self.entry
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(BossName(entry, true), 1, 0.82, 0)
            for _, npc in ipairs(entry[3] or {}) do
                GameTooltip:AddDoubleLine(NPCName(npc, false) or "NPC", tostring(npc), 1, 1, 1, 0.9, 0.82, 0.62)
            end
            GameTooltip:Show()
        end)
        return row
    end, function(row, entry)
        UpdateEncounterPortrait(row.portrait, entry, BestiaryNPC(entry))
        row.title:SetText(BossName(entry, true))
        local kills = RecordedKills(entry)
        row.note:SetText(kills > 0 and "Recorded kills" or "Catalog encounter")
        row.count:SetText(kills > 0 and tostring(kills) or "")
        Style.SelectRow(row, entry[1] == selectedBoss)
    end)
    encounters:SetPoint("TOPLEFT", 10, -37)
    encounters:EnableMouseWheel(true)
    BuildQuestList(left, ui, SingleLine)
    BuildQuestChainPane(left, ui)

    local right = Panel(sheet, 324, -252, 548, 341)
    sheet.right = right
    Style.Parchment(right, 4)
    portrait = ML.CreateMobPortrait(right, 46)
    portrait:SetPoint("TOPLEFT", 15, -13)
    portrait.maxFrameWidth, portrait.maxFrameHeight = 62, 60
    heading = Style.Ink(SingleLine(right, 17, nil, 443))
    summary = Style.Ink(SingleLine(right, 11, nil, 347), Style.muted)
    summary:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -6)
    openMob = ui.Button(right, "Open bestiary", 110, function(self) if self.npc then ML.OpenMob(self.npc) end end)
    openMob:SetPoint("TOPRIGHT", -15, -42)
    openMob:SetHeight(23)
    local line = Backing(right, 0.70)
    line:SetPoint("TOPLEFT", 13, -74)
    line:SetPoint("TOPRIGHT", -13, -74)
    line:SetHeight(1)
    BuildQuestPane(right, ui, SingleLine, Panel)
    empty = Style.Ink(ui.Text(right, 12))
    empty:SetPoint("TOPLEFT", 16, -89)
    empty:SetWidth(512)

    details = Style.ScrollRows(right, 505, 246, 48, function(content, width, height)
        local row = Row(content, width, height)
        row:SetScript("OnClick", function(self) ML.OpenItem(self.entry.id) end)
        row:SetScript("OnEnter", function(self)
            local entry = self.entry
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, entry.link or ("item:" .. entry.id))
            if not ok or ML.Public(GameTooltip:NumLines()) == 0 then GameTooltip:AddLine(ItemName(entry), 1, 0.82, 0) end
            local source = entry.npc and ML.CatalogDropNote(entry.npc, entry.id)
            if source then GameTooltip:AddLine(source, 0.9, 0.82, 0.62, true) end
            GameTooltip:Show()
        end)
        return row
    end, function(row, entry)
        local icon = C_Item and C_Item.GetItemIconByID
        row.icon:SetTexture(entry.icon or (icon and ML.Public(icon(entry.id))) or 134400)
        row.title:SetText(ItemName(entry))
        local quality = C_Item and C_Item.GetItemQualityByID and ML.Public(C_Item.GetItemQualityByID(entry.id))
        local color = type(quality) == "number" and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        if color then row.title:SetTextColor(color.r, color.g, color.b)
        else row.title:SetTextColor(0.92, 0.87, 0.76) end
        row.note:SetText(entry.amount > 0 and (entry.amount .. " observed") or "Possible drop")
    end)
    details:SetPoint("TOPLEFT", 10, -84)
    details:EnableMouseWheel(true)

    BuildDungeonMap(ui, SingleLine, Panel)

    for _, event in ipairs({"GET_ITEM_INFO_RECEIVED", "QUEST_DATA_LOAD_RESULT", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED",
        "QUEST_REMOVED", "QUEST_TURNED_IN", "PLAYER_ENTERING_WORLD"}) do
        if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid(event) then page:RegisterEvent(event) end
    end
    page:SetScript("OnEvent", OnDungeonEvent)
    ML.BuildFooterNote(page, ui.Text, "Possible drops and your recorded finds.",
        "Catalog coverage, difficulty and faction can affect the loot and quests shown.")
    page:Hide()
    return page
end

function ML.GetDungeonsView()
    return {instance = selectedInstance, boss = selectedBoss, quest = selectedQuest, filter = filter, mode = mode,
        query = search:GetText(), left = directory:GetVerticalScroll(), middle = encounters:GetVerticalScroll(),
        right = details:GetVerticalScroll(), objectiveOffset = questScroll:GetVerticalScroll(), floor = selectedFloor,
        route = routePoint, questChainRoot = questChainRoot, mapOffset = mapList:GetVerticalScroll(),
        questChainOffset = sheet.questChainPane.scroll:GetVerticalScroll(),
        mapZoom = mapView.zoom, mapX = mapView.x, mapY = mapView.y, followFloor = mapView.followFloor,
        showBossList = mapView.showBossList, showMapQuests = mapView.showQuests,
        questOffset = questList:GetVerticalScroll(), questFaction = questFaction}
end

function ML.RestoreDungeonsView(state)
    selectedInstance, selectedBoss, selectedQuest = state.instance, state.boss, state.quest
    selectedFloor, routePoint = state.floor, state.route
    mapView.zoom, mapView.x, mapView.y = state.mapZoom or 1, state.mapX or 0, state.mapY or 0
    mapView.followFloor, mapView.drag = state.followFloor ~= false, nil
    if state.showBossList ~= nil then mapView.showBossList = state.showBossList end
    if state.showMapQuests ~= nil then mapView.showQuests = state.showMapQuests end
    questChainRoot = state.questChainRoot
    questFaction = state.questFaction
    filter, mode = state.filter or "all", state.mode or "loot"
    search:SetText(state.query or "")
    ML.RefreshDungeons()
    ML.SetViewScroll(directory, state.left)
    ML.SetViewScroll(encounters, state.middle)
    ML.SetViewScroll(details, state.right)
    ML.SetViewScroll(questScroll, state.objectiveOffset)
    ML.SetViewScroll(questList, state.questOffset)
    ML.SetViewScroll(sheet.questChainPane.scroll, state.questChainOffset)
    ML.SetViewScroll(mapList, state.mapOffset)
end

function ML.UseCurrentDungeon()
    if not GetInstanceInfo then return end
    local name, kind, _, _, _, _, _, id = GetInstanceInfo()
    name, kind, id = ML.Public(name), ML.Public(kind), ML.Public(id)
    if kind ~= "party" and kind ~= "raid" then return end
    IndexInstances()
    for position, instance in ipairs(instances) do
        if (instance.server > 0 and instance.server == id) or instance.name == name then
            ML.PushView()
            ML.RestoreDungeonsView({instance = instance.id, left = math.floor((position - 1) / cardColumns) * cardStride})
            return true
        end
    end
end
