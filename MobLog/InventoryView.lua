-- SPDX-License-Identifier: GPL-2.0-or-later
-- Copyright (C) 2026 MobLog contributors
local _, ML = ...
local Style = ML.JournalStyle

local view, refresh
local CooldownClock = GetServerTime or time
local metadata = {}
local tooltipRequests = {}
local categories = {
    { key = "all", label = "All", icon = "INV_Misc_Bag_08", width = 100 },
    { key = "gear", label = "Gear", icon = "INV_Sword_04" },
    { key = "consumables", label = "Consumables", icon = "INV_Potion_51", width = 132 },
    { key = "materials", label = "Materials", icon = "INV_Ingot_02" },
    { key = "recipes", label = "Recipes", icon = "INV_Scroll_03" },
    { key = "quest", label = "Quest", icon = "INV_Misc_Note_01" },
    { key = "other", label = "Other", icon = "INV_Misc_Gear_01" },
}
local gearGroups = {
    { key = "all", label = "All gear" }, { key = "weapons", label = "Weapons" },
    { key = "armor", label = "Armor" }, { key = "accessories", label = "Accessories" },
}
local classCategory = {
    [0] = "consumables", [2] = "gear", [3] = "materials", [4] = "gear",
    [5] = "materials", [7] = "materials", [9] = "recipes", [12] = "quest",
}
local accessorySlots = { INVTYPE_NECK = true, INVTYPE_FINGER = true, INVTYPE_TRINKET = true }
local professionSlots = { INVTYPE_PROFESSION_TOOL = true, INVTYPE_PROFESSION_GEAR = true }
local detailLabels = {
    weapons = "All weapon types", armor = "All armor slots", accessories = "All accessory slots",
    consumables = "All consumables", materials = "All materials", recipes = "All professions",
}
local ink, muted = Style.ink, Style.muted
local itemInk = { 1, 1, 1 }
local itemCountInk = { 0.94, 0.85, 0.67 }

local function OwnerName(owner)
    if owner == "shared" then return ML.InventoryBankName() end
    return ML.CharacterDisplayName(owner, " - ") or "Unknown character"
end

local function InventoryText(ui, parent, size, x, y, width, height, color)
    local text = Style.Ink(ui.Text(parent, size), color)
    text:SetPoint("TOPLEFT", x, y)
    text:SetSize(width, height)
    text:SetWordWrap(false)
    return text
end

local function Paper(parent, x, width)
    local leaf = CreateFrame("Frame", nil, parent)
    leaf:SetPoint("TOPLEFT", x, -291)
    leaf:SetSize(width, 284)
    Style.Parchment(leaf)
    return leaf
end

local function ScrollList(parent, top, width, height, stride, createRow, bindRow, columns)
    columns = columns or 1
    local columnWidth = math.floor(width / columns)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 17, top)
    scroll:SetSize(width, height)
    scroll:EnableMouseWheel(true)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(width, 1)
    scroll:SetScrollChild(content)
    local rows, entries = {}, {}
    local poolSize = (math.ceil(height / stride) + 1) * columns
    function scroll:FirstItem()
        return math.floor(self:GetVerticalScroll() / stride) * columns + 1
    end
    function scroll:ScrollToItem(index)
        ML.SetViewScroll(self, math.floor((index - 1) / columns) * stride)
    end
    local function Draw()
        local owner = GameTooltip:GetOwner()
        local owned = owner and owner:GetParent() == content
        local previous = owned and owner.entry
        local first = scroll:FirstItem()
        local last = math.min(#entries, first + poolSize - 1)
        for index = first, last do
            local slot = (index - 1) % poolSize + 1
            local row = rows[slot] or createRow(content, columnWidth)
            rows[slot] = row
            row.index, row.entry = index, entries[index]
            local offset = index - 1
            row:SetPoint("TOPLEFT", (offset % columns) * columnWidth, -math.floor(offset / columns) * stride)
            bindRow(row, row.entry)
            row:Show()
        end
        local hovered
        for _, row in pairs(rows) do
            if row.index < first or row.index > last then
                row.entry = nil
                row:Hide()
            elseif owned and scroll:IsMouseOver() and row:IsMouseOver() then
                hovered = row
            end
        end
        if owned and (not hovered or hovered ~= owner or hovered.entry ~= previous) then
            if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
            if hovered and hovered.ShowEntryTooltip then hovered:ShowEntryTooltip() end
        end
    end
    scroll:HookScript("OnVerticalScroll", Draw)
    function scroll:SetEntries(values)
        entries = values
        local size = math.ceil(#entries / columns) * stride
        content:SetHeight(math.max(1, size))
        self:SetVerticalScroll(math.min(self:GetVerticalScroll(), math.max(0, size - height)))
        Draw()
    end
    function scroll:VisitRows(update, ...)
        for _, row in pairs(rows) do
            if row.entry then update(row, ...) end
        end
    end
    return scroll
end

local function ItemDetails(item)
    local info = metadata[item.id]
    if not info then
        info = {}
        local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
        if getInfo then
            local name, link, quality, _, _, _, subtype, _, slot, icon, _, class, subclass = getInfo(item.id)
            info.name, info.link, info.quality = ML.Public(name), ML.Public(link), ML.Public(quality)
            info.subtype, info.slot, info.icon = ML.Public(subtype), ML.Public(slot), ML.Public(icon)
            info.class, info.subclass = ML.Public(class), ML.Public(subclass)
        end
        local getInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
        if getInstant and (not info.class or not info.subclass or not info.slot or not info.subtype) then
            local _, _, subtype, slot, icon, class, subclass = getInstant(item.id)
            info.subtype = info.subtype or ML.Public(subtype)
            info.slot = info.slot or ML.Public(slot)
            info.icon = info.icon or ML.Public(icon)
            info.class = info.class or ML.Public(class)
            info.subclass = info.subclass or ML.Public(subclass)
        end
        metadata[item.id] = info
    end
    local name = info.name or (item.link and item.link:match("%[(.-)%]")) or ("Item #" .. item.id)
    return name, info
end

local function GearGroup(info)
    if info.class == 2 then return "weapons" end
    if accessorySlots[info.slot] then return "accessories" end
    return "armor"
end

local function ItemDetailChoice(context, info)
    if context == "armor" or context == "accessories" then
        local slot = info.slot == "INVTYPE_ROBE" and "INVTYPE_CHEST" or info.slot
        local label = slot and slot ~= "" and _G[slot]
        if label then return slot, label end
    elseif info.class and info.subclass and info.subtype and info.subtype ~= "" then
        return info.class .. ":" .. info.subclass, info.subtype
    end
end

local function BuildFilterTabs(page, ui, options, top, width, height, select)
    local buttons = {}
    local x = 26
    for _, option in ipairs(options) do
        local key = option.key
        local button = CreateFrame("Button", nil, page, "BackdropTemplate")
        local tabWidth = option.width or width
        button:SetSize(tabWidth, height)
        button:SetPoint("TOPLEFT", x, top)
        x = x + tabWidth + 6
        button:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        button:SetScript("OnClick", function() select(key) end)
        local label = ui.Text(button, option.icon and 12 or 11)
        label:SetText(option.label)
        if option.icon then
            local icon = button:CreateTexture(nil, "ARTWORK")
            icon:SetSize(22, 22)
            icon:SetPoint("LEFT", 7, 0)
            icon:SetTexture("Interface\\Icons\\" .. option.icon)
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            label:SetPoint("LEFT", icon, "RIGHT", 6, 0)
        else label:SetPoint("CENTER") end
        button.label = label
        buttons[key] = button
    end
    return buttons
end

local function MarkFilterTabs(buttons, selected)
    for key, button in pairs(buttons) do
        if key == selected then
            button:SetBackdropColor(0.30, 0.20, 0.09, 1)
            button:SetBackdropBorderColor(0.96, 0.75, 0.31, 1)
            button.label:SetTextColor(1, 0.86, 0.57)
        else
            button:SetBackdropColor(0.12, 0.095, 0.07, 1)
            button:SetBackdropBorderColor(0.47, 0.37, 0.25, 1)
            button.label:SetTextColor(0.91, 0.86, 0.78)
        end
    end
end

local function CooldownEnd(characters, id, locations, now)
    local earliest
    for _, location in ipairs(locations) do
        local expires = ML.InventoryCooldownEnd(characters, location.owner, id)
        if expires and expires > now and (not earliest or expires < earliest) then earliest = expires end
    end
    return earliest
end

local function CooldownText(seconds, compact)
    seconds = math.ceil(seconds)
    if seconds >= 86400 and compact then return math.ceil(seconds / 86400) .. "d" end
    if seconds >= 3600 then
        if compact then return math.ceil(seconds / 3600) .. "h" end
        return ("%dh %02dm"):format(math.floor(seconds / 3600), math.floor(seconds / 60) % 60)
    end
    if seconds >= 60 then return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60) end
    return seconds .. "s"
end

local function UpdateCooldownBadge(row, characters, now)
    local entry = row.entry
    local expires = CooldownEnd(characters, entry.id, entry.locations, now)
    row.cooldown:SetShown(expires ~= nil)
    row.cooldownShade:SetShown(expires ~= nil)
    if expires then row.cooldown:SetText(CooldownText(expires - now, true)) end
    return expires
end

local function ShowItemTooltip(button)
    local entry = button.entry
    if not entry then return end
    local tooltip = GameTooltip
    tooltip:SetOwner(button, "ANCHOR_RIGHT")
    local baseLink = "item:" .. entry.id
    local link = entry.link and entry.link:match("|H(item:[^|]+)|h")
    local ok
    if link and tonumber(link:match("^item:(%d+)")) == entry.id then
        ok = pcall(tooltip.SetHyperlink, tooltip, link)
    end
    if not ok or tooltip:NumLines() == 0 then
        tooltip:ClearLines()
        ok = pcall(tooltip.SetHyperlink, tooltip, baseLink)
    end
    local empty = not ok or tooltip:NumLines() == 0
    if empty then
        tooltip:SetText(entry.name)
        tooltip:AddLine("Item #" .. entry.id, 0.7, 0.7, 0.7)
        ML.AddInventoryItemTooltip(tooltip, entry.id)
    end
    local now, player = CooldownClock(), ML.InventoryPlayer()
    local characters = ML.InventoryCharacters()
    local shown = {}
    button.cooldownTooltip = false
    for _, location in ipairs(entry.locations) do
        local owner = location.owner
        local expires = ML.InventoryCooldownEnd(characters, owner, entry.id)
        if expires and expires > now and not shown[owner] then
            if not button.cooldownTooltip then
                tooltip:AddLine(" ")
                tooltip:AddLine("Item cooldowns", 0.9, 0.77, 0.48)
                button.cooldownTooltip = true
            end
            local label = CooldownText(expires - now)
            if owner ~= player then label = label .. " (estimated)" end
            tooltip:AddDoubleLine(ML.InventoryOwnerLabel(owner), label, 1, 1, 1, 1, 0.82, 0)
            shown[owner] = true
        end
    end
    tooltip:Show()
    if C_Item.RequestLoadItemDataByID and (empty or (C_Item.IsItemDataCachedByID and not C_Item.IsItemDataCachedByID(entry.id))) then
        local now = GetTime()
        if not tooltipRequests[entry.id] or now - tooltipRequests[entry.id] >= 5 then
            tooltipRequests[entry.id] = now
            pcall(C_Item.RequestLoadItemDataByID, entry.id)
        end
    end
end

local function SetupInventoryItem(button, ui)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    button.cooldownShade = button:CreateTexture(nil, "OVERLAY")
    button.cooldownShade:SetAllPoints(button.icon)
    button.cooldownShade:SetColorTexture(0, 0, 0, 0.7)
    button.cooldown = ui.Text(button, 10)
    button.cooldown:SetPoint("CENTER", button.icon)
    button.cooldown:SetTextColor(1, 0.82, 0)
    button:SetScript("OnClick", function(self)
        view.selected = self.entry.id
        view.showGold = false
        view.locations:SetVerticalScroll(0)
        refresh()
    end)
    button.ShowEntryTooltip = ShowItemTooltip
    button:SetScript("OnEnter", ShowItemTooltip)
    local function HideTooltip(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    button:SetScript("OnLeave", HideTooltip)
    button:SetScript("OnHide", HideTooltip)
end

local function BindInventoryItem(button, entry)
    button.icon:SetTexture(entry.icon or 134400)
    button.quantity:SetText(entry.count)
    UpdateCooldownBadge(button, ML.InventoryCharacters(), CooldownClock())
    return entry.id == view.selected and not view.showGold
end

local function ItemNameBefore(a, b)
    if strcmputf8i then
        local order = strcmputf8i(a.name, b.name)
        if order == 0 then return a.id < b.id end
        return order < 0
    end
    return ML.SortBefore(a, b, "az")
end

local function FormatMoney(copper)
    if GetCoinTextureString then return GetCoinTextureString(copper, 13) end
    return string.format("%dg %02ds %02dc", math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

local function CoinDisplay(copper)
    local coins = "Interface\\MoneyFrame\\UI-"
    return string.format("%d |T%sGoldIcon:14:14|t  %02d |T%sSilverIcon:14:14|t  %02d |T%sCopperIcon:14:14|t",
        math.floor(copper / 10000), coins, math.floor(copper / 100) % 100, coins, copper % 100, coins)
end

local function DrawLocations(title, summary, locations)
    view.itemTitle:SetText(title)
    view.itemSummary:SetText(summary)
    if view.showGold then view.gold:SetBackdropBorderColor(0.96, 0.75, 0.31)
    else view.gold:SetBackdropBorderColor(0.62, 0.47, 0.26) end
    view.sources:SetShown(not view.showGold)
    view.locations:SetEntries(locations)
end

local function GoldBalances()
    local balances, total = {}, 0
    local function AddBalance(owner, money)
        if not money then return end
        balances[#balances + 1] = { owner = owner, count = money.amount, stamp = money.stamp }
        total = total + money.amount
    end
    for guid, saved in pairs(ML.InventoryCharacters()) do
        if (not view.owner or view.owner == guid) and (view.allFactions or ML.InventoryOwnerFaction(guid)) then
            AddBalance(guid, saved.money)
        end
    end
    if not view.owner or view.owner == "shared" then AddBalance("shared", ML.InventorySharedMoney()) end
    table.sort(balances, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return OwnerName(a.owner) < OwnerName(b.owner)
    end)
    return balances, total
end

local function ShowGoldTooltip(button, balances, total)
    GameTooltip:SetOwner(button, "ANCHOR_TOP")
    GameTooltip:AddLine("Gold overview", 1, 0.82, 0)
    if #balances == 0 then
        GameTooltip:AddLine("No gold recorded for this selection yet.", 1, 1, 1)
    else
        GameTooltip:AddDoubleLine("Total", CoinDisplay(total), 1, 0.82, 0, 1, 1, 1)
        local limit = 15
        for i = 1, math.min(limit, #balances) do
            local balance = balances[i]
            GameTooltip:AddDoubleLine(ML.InventoryOwnerLabel(balance.owner), CoinDisplay(balance.count), 1, 1, 1, 1, 1, 1)
        end
        if #balances > limit then
            GameTooltip:AddLine(("And %d more"):format(#balances - limit), 0.83, 0.81, 0.75)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(view.showGold and "Click to return to item details" or "Click to view the gold breakdown", 1, 0.82, 0)
    GameTooltip:Show()
end

function ML.RefreshInventoryGold()
    if not view or not view.frame:IsVisible() then return end
    local balances, total = GoldBalances()
    view.gold.amount:SetText(CoinDisplay(total))
    if GameTooltip:IsOwned(view.gold) then ShowGoldTooltip(view.gold, balances, total) end
    if not view.showGold then return end
    local summary = #balances > 0 and ("Recorded total · " .. FormatMoney(total)) or "No gold recorded for this selection yet."
    DrawLocations("Gold overview", summary, balances)
end

function ML.RefreshInventoryView()
    if view and view.frame:IsVisible() then refresh() end
end

local function PaintCooldowns(now)
    local characters = ML.InventoryCharacters()
    local owner = GameTooltip:GetOwner()
    view.items:VisitRows(function(row)
        local expires = UpdateCooldownBadge(row, characters, now)
        if row == owner and (expires or row.cooldownTooltip) then ShowItemTooltip(row) end
    end)
end

function ML.RefreshInventoryCooldowns()
    if not view or not view.frame:IsVisible() then return end
    if view.cooldownOnly then refresh() end
    PaintCooldowns(CooldownClock())
end

function ML.GetInventoryView()
    return { query = view.search:GetText(), owner = view.owner, category = view.category, gear = view.gear,
        detailSelections = ML.CopyViewTable(view.detailSelections), storage = view.storage, allFactions = view.allFactions,
        selected = view.selected, firstItem = view.items:FirstItem(), itemOffset = view.items:GetVerticalScroll(),
        layout = view.layout,
        locationOffset = view.locations:GetVerticalScroll(), showGold = view.showGold, cooldownOnly = view.cooldownOnly }
end

function ML.RestoreInventoryView(state)
    view.owner, view.category, view.gear = state.owner, state.category or "all", state.gear or "all"
    view.storage = state.storage or "all"
    view.detailSelections = ML.CopyViewTable(state.detailSelections)
    view.allFactions = state.allFactions == true
    view.search:SetText(state.query or "")
    view.selected = state.selected
    view.showGold = state.showGold
    view.cooldownOnly = state.cooldownOnly == true
    refresh()
    view.factions:GenerateMenu()
    view.owners:GenerateMenu()
    view.storageButton:GenerateMenu()
    view.cooldownFilter:GenerateMenu()
    if state.layout == view.layout then
        ML.SetViewScroll(view.items, state.itemOffset)
    else
        view.items:ScrollToItem(state.firstItem or 1)
    end
    ML.SetViewScroll(view.locations, state.locationOffset)
end

function ML.ResetInventoryFilters()
    ML.RestoreInventoryView({})
end

function ML.FocusInventoryItem(id)
    local allFactions = view.allFactions
    local entry = ML.InventoryIndex()[id]
    if entry and not allFactions then
        allFactions = true
        for _, location in ipairs(entry.locations) do
            if ML.InventoryOwnerFaction(location.owner) then
                allFactions = false
                break
            end
        end
    end
    ML.RestoreInventoryView({ query = tostring(id), selected = id, allFactions = allFactions })
end

function ML.BuildInventoryView(parent, ui)
    local page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints()
    local layout = ML.db.options.inventoryLayout == "grid" and "grid" or "list"
    view = { frame = page, category = "all", gear = "all", storage = "all", allFactions = false, layout = layout,
        detailSelections = {}, detailChoices = {} }
    local function ResetList()
        view.items:SetVerticalScroll(0)
        view.locations:SetVerticalScroll(0)
        refresh()
    end
    local filterTop = -260
    local search = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
    view.search = search
    search:SetPoint("TOPLEFT", 31, filterTop)
    search:SetWidth(194)
    search:SetFont(STANDARD_TEXT_FONT, 13, "")
    search:SetTextColor(1, 1, 1)
    search:SetTextInsets(10, 10, 0, 0)
    search:SetAutoFocus(false)
    local hint = ui.Text(search, 13, { 0.79, 0.74, 0.65 })
    hint:SetPoint("LEFT", 10, 0)
    hint:SetText("Item name or ID")
    search:HookScript("OnTextChanged", function(self, userInput)
        hint:SetShown(self:GetText() == "" and not self:HasFocus())
        if userInput then ResetList() end
    end)
    search:HookScript("OnEditFocusGained", function()
        hint:Hide()
    end)
    search:HookScript("OnEditFocusLost", function(self)
        hint:SetShown(self:GetText() == "")
    end)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    view.factions = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
    view.factions:SetWidth(147)
    view.owners = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
    view.owners:SetWidth(248)
    view.categoryTabs = BuildFilterTabs(page, ui, categories, -170, 116, 35, function(key)
        view.detailButton:CloseMenu()
        view.category = key
        ResetList()
    end)
    view.gearTabs = BuildFilterTabs(page, ui, gearGroups, -214, 80, 25, function(key)
        view.detailButton:CloseMenu()
        view.gear = key
        ResetList()
    end)
    view.detailButton = ML.CreateDropdown(page, 216, function() return view.detailChoices end, function()
        local choice = view.detailSelections[view.detailContext]
        return choice and choice.key or "all"
    end, function(key)
        if key == "all" then
            view.detailSelections[view.detailContext] = nil
        else
            for _, choice in ipairs(view.detailChoices) do
                if choice.key == key then view.detailSelections[view.detailContext] = choice; break end
            end
        end
        ResetList()
    end)
    view.storageButton = ML.CreateDropdown(page, 204, {
        { key = "all", label = "All storage" }, { key = "bags", label = "Bags" },
        { key = "equipment", label = "Equipped" }, { key = "bank", label = "Personal bank" },
        { key = "shared", label = ML.InventoryBankName() },
    }, function() return view.storage end, function(key)
        view.storage = key
        ResetList()
    end)
    view.storageButton:SetPoint("TOPRIGHT", -26, filterTop)
    local searchHeight = math.max(24, view.storageButton:GetHeight())
    search:SetHeight(searchHeight)
    for _, key in ipairs({ "Left", "Middle", "Right" }) do
        local texture = search[key]
        if texture then texture:SetHeight(searchHeight) end
    end
    view.factions:SetPoint("TOPRIGHT", view.storageButton, "TOPLEFT", -10, 0)
    view.owners:SetPoint("TOPRIGHT", view.factions, "TOPLEFT", -10, 0)
    view.gold = CreateFrame("Button", nil, page, "BackdropTemplate")
    view.gold:SetSize(157, 27)
    view.gold:SetPoint("TOPRIGHT", -26, -214)
    view.gold:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    view.gold:SetBackdropColor(0.16, 0.12, 0.07, 1)
    view.gold:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    view.gold:SetScript("OnClick", function()
        view.showGold = not view.showGold
        view.locations:SetVerticalScroll(0)
        refresh()
    end)
    view.gold.amount = ui.Text(view.gold, 12)
    view.gold.amount:SetPoint("LEFT", 5, 0)
    view.gold.amount:SetPoint("RIGHT", -5, 0)
    view.gold.amount:SetJustifyH("CENTER")
    view.gold.amount:SetWordWrap(false)
    view.gold:SetScript("OnEnter", function(self)
        ShowGoldTooltip(self, GoldBalances())
    end)
    local function HideGoldTooltip(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    view.gold:SetScript("OnLeave", HideGoldTooltip)
    view.gold:SetScript("OnHide", HideGoldTooltip)

    local list, detail = Paper(page, 26, 405), Paper(page, 441, 433)
    local label = InventoryText(ui, list, 18, 18, -13, 365, 23)
    label:SetText("Recorded items")
    view.layoutButton = ML.CreateDropdown(list, 101, {
        { key = "list", label = "List" }, { key = "grid", label = "Grid" },
    }, function() return view.layout end, function(key)
        if view.layout == key then return end
        local first = view.items:FirstItem()
        view.items:Hide()
        view.layout = key
        ML.db.options.inventoryLayout = key
        view.items = key == "grid" and view.itemGrid or view.itemList
        view.items:Show()
        refresh()
        view.items:ScrollToItem(first)
    end)
    view.layoutButton:SetPoint("TOPLEFT", 17, -40)
    view.cooldownFilter = ML.CreateDropdown(list, 145, {
        { key = "all", label = "All items" }, { key = "active", label = "On cooldown" },
    }, function() return view.cooldownOnly and "active" or "all" end, function(key)
        view.cooldownOnly = key == "active"
        ResetList()
    end)
    view.cooldownFilter:SetPoint("TOPLEFT", view.layoutButton, "TOPRIGHT", 8, 0)
    view.itemTitle = InventoryText(ui, detail, 19, 18, -13, 394, 24)
    view.itemSummary = InventoryText(ui, detail, 11, 18, -39, 394, 16, muted)
    view.empty = InventoryText(ui, list, 13, 18, -83, 365, 56)
    view.empty:SetWordWrap(true)
    view.coverage = ui.Text(page, 11)
    view.coverage:SetPoint("TOPLEFT", 29, -583)
    view.coverage:SetSize(840, 17)
    view.sources = ui.Button(detail, "View sources", 143, function() ML.OpenItem(view.selected) end)
    view.sources:SetPoint("BOTTOMRIGHT", -18, 10)
    view.sources:SetHeight(24)
    local tooltip = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    tooltip:SetPoint("BOTTOMLEFT", 24, 11)
    tooltip:SetSize(24, 24)
    tooltip:SetScript("OnClick", function(self) ML.db.options.inventoryTooltip = not not self:GetChecked() end)
    local tooltipLabel = ui.Text(page, 11)
    tooltipLabel:SetPoint("LEFT", tooltip, "RIGHT", 4, 0)
    tooltipLabel:SetText("Show inventory counts on item tooltips")

    local itemListTop, itemListHeight = -74, 195
    view.itemList = ScrollList(list, itemListTop, 350, itemListHeight, 37, function(content, width)
        local row = CreateFrame("Button", nil, content)
        row:SetSize(width, 36)
        local background = row:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints()
        background:SetColorTexture(0.14, 0.10, 0.075, 1)
        local hover = row:CreateTexture(nil, "HIGHLIGHT")
        hover:SetAllPoints()
        hover:SetColorTexture(0.58, 0.42, 0.21, 0.23)
        row.shade = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        row.shade:SetAllPoints()
        row.shade:SetColorTexture(0.38, 0.26, 0.12, 1)
        row.selectionMark = row:CreateTexture(nil, "OVERLAY")
        row.selectionMark:SetPoint("TOPLEFT", 0, -1)
        row.selectionMark:SetPoint("BOTTOMLEFT", 0, 1)
        row.selectionMark:SetWidth(2)
        row.selectionMark:SetColorTexture(1, 0.82, 0.30)
        SetupInventoryItem(row, ui)
        row.icon:SetSize(27, 27)
        row.icon:SetPoint("LEFT", 6, 0)
        row.title = InventoryText(ui, row, 13, 42, -7, width - 110, 22, itemInk)
        row.quantity = InventoryText(ui, row, 13, width - 55, -7, 47, 22, itemCountInk)
        row.quantity:SetJustifyH("RIGHT")
        return row
    end, function(row, entry)
        local selected = BindInventoryItem(row, entry)
        row.shade:SetShown(selected)
        row.selectionMark:SetShown(selected)
        row.title:SetText(entry.name)
        local color = entry.rarity and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[entry.rarity]
        if color then row.title:SetTextColor(color.r, color.g, color.b)
        else row.title:SetTextColor(unpack(itemInk)) end
    end)
    view.itemGrid = ScrollList(list, itemListTop, 350, itemListHeight, 43, function(content, width)
        local tile = CreateFrame("Button", nil, content, "BackdropTemplate")
        tile:SetSize(width - 5, 38)
        Style.Row(tile)
        SetupInventoryItem(tile, ui)
        tile.icon:SetPoint("TOPLEFT", 3, -3)
        tile.icon:SetPoint("BOTTOMRIGHT", -3, 3)
        tile.quantity = tile:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        tile.quantity:SetPoint("BOTTOMRIGHT", -4, 3)
        tile.selectionBorder = CreateFrame("Frame", nil, tile, "BackdropTemplate")
        tile.selectionBorder:SetAllPoints()
        tile.selectionBorder:EnableMouse(false)
        tile.selectionBorder:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
        tile.selectionBorder:SetBackdropBorderColor(1, 0.82, 0.30)
        return tile
    end, function(tile, entry)
        local selected = BindInventoryItem(tile, entry)
        tile.selectionBorder:SetShown(selected)
        local quality = entry.rarity and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[entry.rarity]
        if selected then tile:SetBackdropBorderColor(1, 0.82, 0.30)
        elseif quality then tile:SetBackdropBorderColor(quality.r, quality.g, quality.b)
        else tile:SetBackdropBorderColor(unpack(Style.border)) end
    end, 8)
    view.items = layout == "grid" and view.itemGrid or view.itemList
    view.itemGrid:SetShown(layout == "grid")
    view.itemList:SetShown(layout == "list")
    view.locations = ScrollList(detail, -62, 379, 181, 45, function(content, width)
        local row = CreateFrame("Button", nil, content)
        row:SetSize(width, 42)
        local rule = row:CreateTexture(nil, "BORDER")
        rule:SetPoint("BOTTOMLEFT"); rule:SetPoint("BOTTOMRIGHT"); rule:SetHeight(1)
        rule:SetColorTexture(0.35, 0.20, 0.09, 0.28)
        row.nameBackground = row:CreateTexture(nil, "BACKGROUND")
        row.nameBackground:SetPoint("TOPLEFT", 0, -2)
        row.nameBackground:SetColorTexture(0.14, 0.10, 0.075, 1)
        row.nameBackground:SetHeight(16)
        row.title = InventoryText(ui, row, 13, 6, -2, width - 169, 16)
        row.subtitle = InventoryText(ui, row, 11, 0, -20, width, 16, muted)
        row.quantity = InventoryText(ui, row, 13, width - 151, -2, 151, 16)
        row.quantity:SetJustifyH("RIGHT")
        function row:ShowEntryTooltip()
            if not self.entry or not self.entry.copies then return end
            local copies, seen = self.entry.copies, {}
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(ML.InventoryLocationName(self.entry), 1, 0.82, 0)
            for _, copy in ipairs(copies) do
                if copy.link and not seen[copy.link] then
                    local level = C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(copy.link)
                    GameTooltip:AddLine(copy.link .. (level and (" · Item level " .. level) or ""), 1, 1, 1, true)
                    seen[copy.link] = true
                end
            end
            GameTooltip:Show()
        end
        row:SetScript("OnEnter", row.ShowEntryTooltip)
        row:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
        return row
    end, function(row, location)
        local character = location.owner ~= "shared"
        row.title:SetText(character and ML.CharacterName(location.owner) or ML.InventoryBankName())
        row.nameBackground:SetWidth(math.min(row.title:GetStringWidth(), row.title:GetWidth()) + 12)
        row.nameBackground:SetShown(character)
        local balance = not location.kind
        row.quantity:SetText(balance and FormatMoney(location.count) or location.count)
        local place = balance and (location.owner == "shared" and "Shared balance" or "Carried gold") or ML.InventoryLocationName(location)
        local _, faction = ML.InventoryOwnerFaction(location.owner)
        local prefix = faction and ("|cff822a24" .. faction .. "|r · ") or ""
        row.subtitle:SetText(prefix .. place .. " · " .. date("%Y-%m-%d %H:%M", location.stamp))
    end)

    local function SelectOwner(owner)
        view.owner = owner
        ResetList()
    end
    local function SelectFaction(allFactions)
        view.allFactions = allFactions
        ResetList()
        view.owners:GenerateMenu()
    end
    view.factions:SetupMenu(function(_, root)
        root:CreateRadio("Own faction", function() return not view.allFactions end, function() SelectFaction(false) end)
        root:CreateRadio("All factions", function() return view.allFactions end, function() SelectFaction(true) end)
    end)
    view.owners:SetupMenu(function(_, root)
        root:CreateRadio("All characters and storage", function() return not view.owner end, function() SelectOwner(nil) end)
        local characters, shared = ML.InventoryCharacters()
        local owners = {}
        for guid in pairs(characters) do
            if view.allFactions or ML.InventoryOwnerFaction(guid) then owners[#owners + 1] = guid end
        end
        table.sort(owners, function(a, b) return OwnerName(a) < OwnerName(b) end)
        for _, guid in ipairs(owners) do
            root:CreateRadio(ML.InventoryOwnerLabel(guid), function(key) return view.owner == key end, SelectOwner, guid)
        end
        if shared or ML.InventorySharedMoney() then
            root:CreateRadio(ML.InventoryBankName(), function(key) return view.owner == key end, SelectOwner, "shared")
        end
        if #owners > 12 then root:SetScrollMode(300) end
    end)
    refresh = function()
        local characters, shared = ML.InventoryCharacters()
        local available, count, banks, unknown = { shared = true }, 0, 0, false
        for guid, saved in pairs(characters) do
            local own, faction = ML.InventoryOwnerFaction(guid)
            if view.allFactions or own then
                available[guid] = true
                if saved.bags or saved.equipment then count = count + 1 end
                if saved.bank then banks = banks + 1 end
            elseif faction == "Faction unknown" then
                unknown = true
            end
        end
        if view.owner and not available[view.owner] then
            view.owner = nil
            view.owners:GenerateMenu()
        end
        local query = view.search:GetText():match("^%s*(.-)%s*$"):lower()
        local numeric = tonumber(query:match("^#?(%d+)$"))
        local gearActive = view.category == "gear"
        local context = gearActive and view.gear or view.category
        local detailLabel = detailLabels[context]
        local activeDetail = view.detailSelections[context]
        local detailOptions = {}
        local entries, selected = {}, nil
        local now = CooldownClock()
        view.nextCooldownExpiry = nil
        for id, item in pairs(ML.InventoryIndex()) do
            if detailLabel or not numeric or id == numeric then
                local name, info = ItemDetails(item)
                local category = professionSlots[info.slot] and "gear" or classCategory[info.class] or "other"
                if view.category == "all" or (view.category == category and
                    (not gearActive or view.gear == "all" or view.gear == GearGroup(info))) then
                    local detailKey, label
                    if detailLabel then detailKey, label = ItemDetailChoice(context, info) end
                    if detailKey then detailOptions[detailKey] = label end
                    if (not activeDetail or detailKey == activeDetail.key) and
                        (numeric and id == numeric or not numeric and name:lower():find(query, 1, true)) then
                        local locations, count = {}, 0
                        for _, location in ipairs(item.locations) do
                            if available[location.owner] and (not view.owner or view.owner == location.owner)
                                and (view.storage == "all" or view.storage == location.kind) then
                                locations[#locations + 1] = location
                                count = count + location.count
                            end
                        end
                        local expires = view.cooldownOnly and CooldownEnd(characters, id, locations, now)
                        if count > 0 and (not view.cooldownOnly or expires) then
                            if expires and (not view.nextCooldownExpiry or expires < view.nextCooldownExpiry) then
                                view.nextCooldownExpiry = expires
                            end
                            local entry = { id = id, name = name, link = item.link or info.link, icon = item.icon or info.icon,
                                rarity = info.quality or item.quality, count = count, locations = locations }
                            entries[#entries + 1] = entry
                            if id == view.selected then selected = entry end
                        end
                    end
                end
            end
        end
        MarkFilterTabs(view.categoryTabs, view.category)
        MarkFilterTabs(view.gearTabs, view.gear)
        for _, tab in pairs(view.gearTabs) do tab:SetShown(gearActive) end
        view.detailButton:SetShown(detailLabel ~= nil)
        if detailLabel then
            if activeDetail and not detailOptions[activeDetail.key] then detailOptions[activeDetail.key] = activeDetail.label end
            local choices = {}
            for key, label in pairs(detailOptions) do choices[#choices + 1] = { key = key, label = label } end
            table.sort(choices, function(a, b)
                if a.label == b.label then return a.key < b.key end
                return a.label < b.label
            end)
            table.insert(choices, 1, { key = "all", label = detailLabel })
            view.detailChoices = choices
            view.detailButton:SetEnabled(#choices > 1)
            view.detailButton:OverrideText(activeDetail and activeDetail.label or detailLabel)
            if context ~= view.detailContext then
                view.detailButton:ClearAllPoints()
                if gearActive then
                    view.detailButton:SetPoint("TOPLEFT", view.gearTabs.accessories, "TOPRIGHT", 10, 0)
                else
                    view.detailButton:SetPoint("TOPLEFT", 26, -214)
                end
            end
        end
        view.detailContext = context
        table.sort(entries, ItemNameBefore)
        if not selected then
            selected = entries[1]
            view.selected = selected and selected.id
            view.locations:SetVerticalScroll(0)
        end
        view.items:SetEntries(entries)
        view.empty:SetShown(#entries == 0)
        local scoped = query ~= "" or view.owner or view.category ~= "all" or view.storage ~= "all" or view.cooldownOnly
        view.empty:SetText((scoped or view.allFactions) and "No recorded items match these filters." or
            "No matching items for your faction and shared storage. Choose All factions to check other characters.")
        local locations = selected and selected.locations or {}
        table.sort(locations, function(a, b)
            if a.owner ~= b.owner then return OwnerName(a.owner) < OwnerName(b.owner) end
            if a.kind ~= b.kind then return a.kind < b.kind end
            return (a.label or "") < (b.label or "")
        end)
        ML.RefreshInventoryGold()
        if not view.showGold then
            local title = selected and selected.name or "Select an item"
            local summary = selected and (selected.count .. " recorded · " .. #locations .. " locations") or ""
            local gathered = selected and ML.db.gatheredItems and ML.db.gatheredItems[selected.id]
            if gathered then summary = summary .. " · Gathering sources recorded" end
            DrawLocations(title, summary, locations)
            view.sources:SetEnabled(selected ~= nil)
        end
        if view.owner == "shared" then
            view.coverage:SetText(shared and (ML.InventoryBankName() .. " checked " .. date("%Y-%m-%d %H:%M", shared.stamp)) or "Shared bank not yet recorded.")
        elseif view.owner then
            local bank = characters[view.owner] and characters[view.owner].bank
            view.coverage:SetText(bank and ("Personal bank checked " .. date("%Y-%m-%d %H:%M", bank.stamp)) or "Personal bank not yet recorded. Open it on this character.")
        else
            local hint = unknown and "Log in on older characters to record their faction." or
                "Log in on each character and open their bank to add its contents."
            view.coverage:SetText(string.format("%d characters in view · %d personal banks checked · %s", count, banks, hint))
        end
        view.cooldownFilter:OverrideText(view.cooldownOnly and "On cooldown" or "All items")
        view.layoutButton:OverrideText(view.layout == "grid" and "Grid" or "List")
    end
    page:SetScript("OnShow", function()
        tooltip:SetChecked(ML.db.options.inventoryTooltip ~= false)
        refresh()
        view.owners:GenerateMenu()
    end)
    page:SetScript("OnHide", function()
        view.search:ClearFocus()
        view.factions:CloseMenu()
        view.owners:CloseMenu()
        view.detailButton:CloseMenu()
        view.storageButton:CloseMenu()
        view.cooldownFilter:CloseMenu()
        view.layoutButton:CloseMenu()
    end)
    local elapsedSinceCooldownUpdate = 0
    page:SetScript("OnUpdate", function(_, elapsed)
        elapsedSinceCooldownUpdate = elapsedSinceCooldownUpdate + elapsed
        if elapsedSinceCooldownUpdate < 1 then return end
        elapsedSinceCooldownUpdate = 0
        local now = CooldownClock()
        if view.nextCooldownExpiry and now >= view.nextCooldownExpiry then refresh() end
        PaintCooldowns(now)
    end)
    page:RegisterEvent("ITEM_DATA_LOAD_RESULT")
    page:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    local queued
    page:SetScript("OnEvent", function(_, _, id, success)
        id, success = ML.Public(id), ML.Public(success)
        if not success or not id or not metadata[id] then return end
        metadata[id] = nil
        if page:IsVisible() and not queued then
            queued = true
            C_Timer.After(0, function()
                queued = false
                ML.RefreshInventoryView()
            end)
        end
    end)
    page:Hide()
    return page
end
