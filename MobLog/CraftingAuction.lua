-- SPDX-License-Identifier: GPL-2.0-or-later
-- Copyright (C) 2026 MobLog contributors
local _, ML = ...
local Style = ML.JournalStyle
local AH = C_AuctionHouse
local panel
local tabID = "MobLogCraftingPlans"
local title = ML.DisplayName .. " · Crafting plans"
local tileSize, tileStep = 34, 37
local panelTop, panelBottom, listTop = 31, 32, 90
local maxListings = 100
local resultColumns = {
    { title = "Buyout", key = "buyout", width = 0.30 },
    { title = "Bid", key = "bid", width = 0.30 },
    { title = "Available", key = "quantity", width = 0.24 },
    { title = "Own", key = "owned", width = 0.16 },
}

local function Label(parent, font, align)
    local label = parent:CreateFontString(nil, "OVERLAY", font)
    label:SetJustifyH(align or "LEFT")
    label:SetWordWrap(false)
    return label
end

local function HideTooltip(owner)
    if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
end

local function ShowMaterialTooltip(owner, material)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. material.id)
    if GameTooltip:NumLines() == 0 then GameTooltip:SetText(material.name) end
    GameTooltip:AddLine(("Needed %d · Covered %d · Missing %d"):format(
        material.need, material.covered, material.missing), 1, 0.82, 0.4)
    GameTooltip:Show()
end

local function UpdateBuyControls()
    local query = panel.query
    local material = panel.selection and panel.selection.material
    local commodity = query and query.commodity == true and query.available > 0
    local enabled = material ~= nil and material.missing > 0
    panel.quantity:SetShown(commodity == true)
    if not commodity then panel.quantity:ClearFocus() end
    panel.quantity.text:SetShown(commodity == true)
    panel.buy:SetEnabled(enabled and (commodity or panel.selectedListing ~= nil) or false)
end

local function ResetResults(message)
    panel.query = nil
    panel.selectedListing = nil
    panel.resultStatus:SetText(message or "")
    panel.resultHeaders[1]:SetText("Buyout")
    panel.resultRows:Fill({})
    panel.resultRows:SetVerticalScroll(0)
    UpdateBuyControls()
end

local function SendListingSearch(query)
    local deadline = GetTime() + 5
    local function SendWhenReady()
        if panel.query ~= query or not query.waiting or not panel:IsVisible() then return end
        local info = ML.Public(AH.GetItemKeyInfo(query.key))
        if type(info) ~= "table" or not AH.IsThrottledMessageSystemReady() then
            if GetTime() < deadline then
                C_Timer.After(0.25, SendWhenReady)
            else
                ResetResults("The Auction House is not ready. Click the material to retry.")
            end
            return
        end

        query.isCommodity = ML.Public(info.isCommodity) == true
        query.attempt = query.attempt + 1
        local attempt = query.attempt
        local ok
        if query.isCommodity then
            -- Match Blizzard's commodity buy request.
            ok = pcall(AH.SendSearchQuery, query.key, {}, false)
        else
            -- The cleared key lets the item-ID query include the available item levels and suffixes.
            local sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Buyout, reverseSort = false } }
            ok = pcall(AH.SendSellSearchQuery, query.key, sorts, true)
        end
        if not ok then
            ResetResults("Could not request the listings. Click the material to retry.")
            return
        end
        C_Timer.After(6, function()
            if panel.query ~= query or not query.waiting or query.attempt ~= attempt then return end
            if attempt == 1 then
                panel.resultStatus:SetText("Waiting for auction listings…")
                SendListingSearch(query)
            else
                ResetResults("No confirmed response from the Auction House. Click the material to retry.")
            end
        end)
    end
    SendWhenReady()
end

local function BeginSearch()
    local entry = panel.selection
    if not entry or entry.material.missing == 0 or not panel.canPreview then return end
    if panel.query and panel.query.waiting then return end
    local id = entry.material.id
    ResetResults("Searching the Auction House…")
    panel.query = { id = id, key = AH.MakeItemKey(id), attempt = 0, waiting = true }
    SendListingSearch(panel.query)
end

local function SameKey(left, right)
    return type(left) == "table" and ML.Public(left.itemID) == right.itemID
        and ML.Public(left.itemLevel) == right.itemLevel
        and ML.Public(left.itemSuffix) == right.itemSuffix
        and ML.Public(left.battlePetSpeciesID) == right.battlePetSpeciesID
end

local function Money(amount)
    return type(amount) == "number" and amount > 0 and C_CurrencyInfo.GetCoinTextureString(amount, 12) or "—"
end

local function UpdateResults(payload)
    local query = panel.query
    if not query or query.attempt == 0 then return end
    local key = query.key
    local commodity = type(payload) == "number"
    if commodity then
        if payload ~= key.itemID then return end
    elseif not SameKey(payload, key) then
        return
    end

    local target = commodity and key.itemID or key
    local countResults = commodity and AH.GetNumCommoditySearchResults or AH.GetNumItemSearchResults
    local readResult = commodity and AH.GetCommoditySearchResultInfo or AH.GetItemSearchResultInfo
    local hasFullResults = commodity and AH.HasFullCommoditySearchResults or AH.HasFullItemSearchResults
    local count = ML.Public(countResults(target))
    local full = ML.Public(hasFullResults(target))
    if type(count) ~= "number" or (count == 0 and (not full or not AH.HasSearchResults(key))) then return end

    local rows, available, selected = {}, 0, nil
    for i = 1, math.min(count, maxListings) do
        local result = ML.Public(readResult(target, i))
        if type(result) == "table" then
            local buyout = commodity and ML.Public(result.unitPrice) or ML.Public(result.buyoutAmount)
            local bid = ML.Public(result.bidAmount) or ML.Public(result.minBid)
            local owned = ML.Public(result.containsOwnerItem)
            local quantity = ML.Public(result.quantity)
            local auctionID = ML.Public(result.auctionID)
            local ownQuantity = commodity and ML.Public(result.numOwnerItems)
            if commodity and type(quantity) == "number" then
                available = available + math.max(0, quantity - (type(ownQuantity) == "number" and ownQuantity or (owned and quantity or 0)))
            end
            local row = {
                buyout = Money(buyout), bid = Money(bid), price = buyout, auctionID = auctionID,
                quantity = quantity, owned = owned and "Yes" or "—",
                canBuy = not commodity and owned == false and type(auctionID) == "number"
                    and type(quantity) == "number" and quantity > 0 and type(buyout) == "number" and buyout > 0,
            }
            if row.canBuy and panel.selectedListing and auctionID == panel.selectedListing.auctionID then selected = row end
            rows[#rows + 1] = row
        end
    end
    if count > 0 and #rows == 0 then return end
    if commodity and query.waiting and available > 0 then
        panel.quantity:SetText(tostring(math.min(panel.selection.material.missing, available)))
    end
    query.waiting = false
    query.commodity, query.available, query.rows = commodity, available, rows
    panel.selectedListing = selected
    local status
    if #rows == 0 then
        status = "No auctions found for this material."
    elseif not full or count > maxListings then
        status = ("Showing %d loaded results"):format(#rows)
    else
        status = ("%d %s"):format(#rows, commodity and "price tiers" or "auctions")
    end
    panel.resultStatus:SetText(status)
    panel.resultHeaders[1]:SetText(commodity and "Unit price" or "Buyout")
    panel.resultRows:Fill(rows)
    UpdateBuyControls()
end

local function CurrentListing(key, selected)
    local count = ML.Public(AH.GetNumItemSearchResults(key))
    for i = 1, math.min(type(count) == "number" and count or 0, maxListings) do
        local row = ML.Public(AH.GetItemSearchResultInfo(key, i))
        if type(row) == "table" and ML.Public(row.auctionID) == selected.auctionID then
            if ML.Public(row.containsOwnerItem) == false and ML.Public(row.buyoutAmount) == selected.price
                and ML.Public(row.quantity) == selected.quantity then return row end
            return
        end
    end
end

local function OpenNativeBuy(auction)
    local query, selected = panel.query, panel.selectedListing
    local material = panel.selection and panel.selection.material
    if not query or query.waiting or not material or material.missing == 0 then return end
    local key, price = query.key, nil
    local quantity
    if query.commodity then
        quantity = tonumber(panel.quantity:GetText())
        if not quantity or quantity < 1 or quantity ~= math.floor(quantity) or quantity > query.available then
            panel.resultStatus:SetText(("Enter a quantity from 1 to %d."):format(query.available))
            return
        end
        local first = ML.Public(AH.GetCommoditySearchResultInfo(query.id, 1))
        price = type(first) == "table" and ML.Public(first.unitPrice)
        panel.quantity:ClearFocus()
    else
        if not selected or not selected.canBuy then return end
        local listing = CurrentListing(key, selected)
        if not listing then
            panel.resultStatus:SetText("The listing changed. Click the material to refresh the listings.")
            return
        end
        key, price = ML.Public(listing.itemKey) or key, selected.price
    end
    if type(price) ~= "number" or price <= 0 or type(ML.Public(AH.GetItemKeyInfo(key))) ~= "table" then
        panel.resultStatus:SetText("The auction details are unavailable. Click the material to refresh.")
        return
    end

    -- Open Blizzard's checkout. The player starts and confirms the purchase on its own controls.
    auction:SelectBrowseResult({ itemKey = key, minPrice = price })
    local deadline = GetTime() + 4
    local refreshed
    local function FillCheckout()
        if query.commodity then
            local frame = auction.CommoditiesBuyFrame
            local buy = frame and frame.BuyDisplay
            if not buy or not buy:IsVisible() or not buy.GetItemID or buy:GetItemID() ~= query.id
                or not buy.GetQuantitySelected then return end
            local current = buy:GetQuantitySelected()
            if current ~= 0 and current ~= 1 then return end
            local events = AuctionHouseFrameMixin and AuctionHouseFrameMixin.Event
            local quantityChanged = events and events.CommoditiesQuantitySelectionChanged
            if not quantityChanged or not auction.TriggerEvent then return end
            if buy.resultsLoaded and frame.ItemList and frame.ItemList.resultsLoaded then
                -- Update both native controls so refreshing the list keeps the selected quantity.
                auction:TriggerEvent(quantityChanged, quantity)
                return
            end
            local context = AuctionHouseSearchContext and AuctionHouseSearchContext.BuyCommodities
            if not refreshed and context and auction.RefreshSearchResults and AH.IsThrottledMessageSystemReady() then
                -- Opening a cached result can show prices without notifying the newly visible buy controls.
                refreshed = true
                auction:RefreshSearchResults(context, key)
            end
        else
            local buy = auction.ItemBuyFrame
            local list = buy and buy.ItemList
            if not list or not buy:IsVisible() or not SameKey(buy.itemKey, key)
                or not list.GetSelectedEntry or not list.SetSelectedEntryByCondition or list:GetSelectedEntry() then return end
            if CurrentListing(key, selected) then
                list:SetSelectedEntryByCondition(function(row)
                    return ML.Public(row.auctionID) == selected.auctionID
                end, true)
                return
            end
        end
        if GetTime() < deadline then
            C_Timer.After(0.1, FillCheckout)
        else
            ML.Print(query.commodity and ("Enter %d in WoW's quantity field."):format(quantity)
                or "Select the auction in WoW's buying view.")
        end
    end
    C_Timer.After(0, FillCheckout)
end

local function UpdateSelection()
    local entry = panel.selection
    local material = entry and entry.material
    panel.materialIcon:SetShown(material ~= nil)
    UpdateBuyControls()
    if not material then
        panel.materialName:SetText("Select a material")
        panel.recipeName:SetText("")
        panel.materialCounts:SetText("")
        return
    end
    local _, name, icon = ML.CraftingAuctionItem(material.id)
    panel.materialIcon.texture:SetTexture(icon or material.icon or 134400)
    panel.materialIcon.texture:SetDesaturated(material.missing == 0)
    panel.materialName:SetText(name)
    panel.recipeName:SetText(entry.recipe.name)
    panel.materialCounts:SetText(("Needed  %d     Covered  %d     Missing  %d"):format(
        material.need, material.covered, material.missing))
end

local function SelectionMessage(material)
    if material.missing == 0 then return "This material is covered." end
    return panel.canPreview and "Click the material to see its auctions." or "Auction search is unavailable on this client."
end

local function SelectMaterial(entry)
    if panel.selectedKey ~= entry.key then
        panel.selectedKey = entry.key
        panel.selection = entry
        ResetResults(SelectionMessage(entry.material))
        UpdateSelection()
        panel.recipeRows:Fill(panel.grid)
    end
    BeginSearch()
end

local function CreateGridRow(parent, width, height)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(width, height)
    local heading = CreateFrame("Button", nil, row, "BackdropTemplate")
    heading:SetPoint("TOPLEFT", 0, -3)
    heading:SetPoint("BOTTOMRIGHT", 0, 3)
    Style.Row(heading, true)
    heading.count = Label(heading, "GameFontHighlightSmall", "RIGHT")
    heading.count:SetPoint("RIGHT", -7, 0)
    heading.count:SetWidth(32)
    heading.label = Label(heading, "GameFontNormal")
    heading.label:SetPoint("LEFT", 8, 0)
    heading.label:SetPoint("RIGHT", heading.count, "LEFT", -3, 0)
    heading:SetScript("OnClick", function(self)
        local key = self.recipe.key
        panel.collapsed[key] = not panel.collapsed[key]
        ML.RefreshCraftingAuction()
    end)
    heading:SetScript("OnEnter", function(self)
        local recipe = self.recipe
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if recipe.outputItemID then pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. recipe.outputItemID) end
        if GameTooltip:NumLines() == 0 then GameTooltip:SetText(recipe.name) end
        if self.waiting > 0 then GameTooltip:AddLine("Choose the remaining reagents in Crafting plans.", 1, 0.82, 0.4, true) end
        GameTooltip:Show()
    end)
    heading:SetScript("OnLeave", HideTooltip)
    heading:SetScript("OnHide", HideTooltip)
    row.heading, row.tiles = heading, {}

    for i = 1, panel.gridColumns do
        local tile = CreateFrame("Button", nil, row, "BackdropTemplate")
        tile:SetPoint("LEFT", 2 + (i - 1) * tileStep, 0)
        tile:SetSize(tileSize, tileSize)
        Style.Row(tile)
        tile.icon = tile:CreateTexture(nil, "ARTWORK")
        tile.icon:SetPoint("TOPLEFT", 4, -4)
        tile.icon:SetPoint("BOTTOMRIGHT", -4, 4)
        tile.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        tile.count = Label(tile, "NumberFontNormalSmall", "RIGHT")
        tile.count:SetPoint("BOTTOMRIGHT", -3, 4)
        tile.check = tile:CreateTexture(nil, "OVERLAY")
        tile.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        tile.check:SetSize(17, 17)
        tile.check:SetPoint("BOTTOMRIGHT", -2, 2)
        tile:SetScript("OnClick", function(self) SelectMaterial(self.entry) end)
        tile:SetScript("OnEnter", function(self) ShowMaterialTooltip(self, self.entry.material) end)
        tile:SetScript("OnLeave", HideTooltip)
        tile:SetScript("OnHide", HideTooltip)
        row.tiles[i] = tile
    end
    return row
end

local function BindGridRow(row, entry)
    local heading = row.heading
    local section = entry.section
    if section then
        local recipe = section.recipe
        if heading.recipe ~= recipe then HideTooltip(heading) end
        heading.recipe, heading.waiting = recipe, section.waiting
        local mark = panel.collapsed[recipe.key] and "+" or "−"
        heading.label:SetText(mark .. "  " .. recipe.name .. (section.waiting > 0 and " *" or ""))
        heading.count:SetText("×" .. recipe.crafts)
        Style.SelectRow(heading, section.selected)
    end
    heading:SetShown(section ~= nil)
    for i, tile in ipairs(row.tiles) do
        local bound = entry.tiles and entry.tiles[i]
        if tile.entry ~= bound then HideTooltip(tile) end
        tile.entry = bound
        if bound then
            local material = bound.material
            local _, _, icon = ML.CraftingAuctionItem(material.id)
            local complete = material.missing == 0
            tile.icon:SetTexture(icon or material.icon or 134400)
            tile.icon:SetDesaturated(complete)
            tile.icon:SetAlpha(complete and 0.5 or 1)
            tile.count:SetText(material.missing)
            tile.count:SetShown(not complete)
            tile.check:SetShown(complete)
            Style.SelectRow(tile, bound.key == panel.selectedKey)
        end
        tile:SetShown(bound ~= nil)
    end
end

function ML.RefreshCraftingAuction()
    if not panel or not panel:IsVisible() then return end
    local sections = ML.GetCraftingAuctionSections()
    local grid, itemIDs, selection = {}, {}, nil
    for _, section in ipairs(sections) do
        local recipe = section.recipe
        grid[#grid + 1] = { section = section }
        local tiles
        local expanded = not panel.collapsed[recipe.key]
        for _, material in ipairs(section.materials) do
            local key = recipe.key .. ":" .. material.id
            local entry = { key = key, recipe = recipe, material = material }
            if key == panel.selectedKey then selection = entry end
            if expanded then
                if not tiles or #tiles == panel.gridColumns then
                    tiles = {}
                    grid[#grid + 1] = { tiles = tiles }
                end
                tiles[#tiles + 1] = entry
                itemIDs[material.id] = true
            end
        end
    end
    local previous = panel.selection and panel.selection.material
    panel.grid, panel.itemIDs = grid, itemIDs
    panel.selection = selection
    if not selection then
        panel.selectedKey = nil
        ResetResults(#sections == 0 and "Add a recipe with Plan materials in your profession window."
            or "Select a missing material to see its auctions here.")
    elseif previous and (previous.missing == 0) ~= (selection.material.missing == 0) then
        ResetResults(SelectionMessage(selection.material))
    elseif previous and previous.missing ~= selection.material.missing then
        local query = panel.query
        if query and query.commodity and query.available > 0 and not panel.quantity:HasFocus()
            and tonumber(panel.quantity:GetText()) == math.min(previous.missing, query.available) then
            panel.quantity:SetText(tostring(math.min(selection.material.missing, query.available)))
        end
    end
    panel.recipeRows:Fill(grid)
    UpdateSelection()
end

local function CreateIcon(parent)
    local icon = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    icon:SetSize(56, 56)
    icon:SetPoint("TOPLEFT", 12, -12)
    Style.Trim(icon, 11)
    icon.texture = icon:CreateTexture(nil, "ARTWORK")
    icon.texture:SetPoint("TOPLEFT", 4, -4)
    icon.texture:SetPoint("BOTTOMRIGHT", -4, 4)
    icon:EnableMouse(true)
    icon:SetScript("OnEnter", function(self)
        if panel.selection then ShowMaterialTooltip(self, panel.selection.material) end
    end)
    icon:SetScript("OnLeave", HideTooltip)
    icon:SetScript("OnHide", HideTooltip)
    return icon
end

local function CreateTopStrip(auction)
    local strip = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    strip:SetPoint("TOPLEFT", 8, -8)
    strip:SetPoint("TOPRIGHT", -8, -8)
    strip:SetHeight(76)
    Style.Trim(strip, 12, Style.heading)
    panel.materialIcon = CreateIcon(strip)
    panel.materialName = Label(strip, "GameFontNormalLarge")
    panel.materialName:SetPoint("TOPLEFT", 80, -12)
    panel.materialName:SetPoint("TOPRIGHT", -202, -12)
    panel.recipeName = Label(strip, "GameFontHighlightSmall")
    panel.recipeName:SetPoint("TOPLEFT", panel.materialName, "BOTTOMLEFT", 0, -4)
    panel.recipeName:SetPoint("TOPRIGHT", panel.materialName, "BOTTOMRIGHT", 0, -4)
    panel.materialCounts = Label(strip, "GameFontHighlight")
    panel.materialCounts:SetPoint("TOPLEFT", 80, -52)

    panel.buy = CreateFrame("Button", nil, strip, "UIPanelButtonTemplate")
    panel.buy:SetSize(104, 24)
    panel.buy:SetPoint("BOTTOMRIGHT", -12, 12)
    panel.buy:SetText("Buy")
    panel.buy:SetScript("OnClick", function() OpenNativeBuy(auction) end)
    panel.quantity = CreateFrame("EditBox", nil, strip, "InputBoxTemplate")
    panel.quantity:SetAutoFocus(false)
    panel.quantity:SetNumeric(true)
    panel.quantity:SetMaxLetters(7)
    panel.quantity:SetSize(54, 24)
    panel.quantity:SetPoint("RIGHT", panel.buy, "LEFT", -8, 0)
    panel.quantity:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    panel.quantity:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    panel.quantity.text = Label(strip, "GameFontHighlightSmall")
    panel.quantity.text:SetPoint("RIGHT", panel.quantity, "LEFT", -8, 0)
    panel.quantity.text:SetText("Quantity")
end

local function ResultLabels(parent, width, font)
    local labels, left = {}, 0
    for i, column in ipairs(resultColumns) do
        local label = Label(parent, font, "CENTER")
        label:SetWidth(width * column.width)
        label:SetPoint("LEFT", left, 0)
        labels[i] = label
        left = left + width * column.width
    end
    return labels
end

local function CreateLists(auction)
    local width = auction:GetWidth() - 32
    local height = auction:GetHeight() - panelTop - panelBottom - listTop - 8
    local recipeWidth = math.floor(width * 0.30)
    local recipes = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    recipes:SetPoint("TOPLEFT", 8, -listTop)
    recipes:SetSize(recipeWidth, height)
    Style.Trim(recipes, 12)
    Style.Parchment(recipes, 4)
    local caption = Style.Ink(Label(recipes, "GameFontNormalLarge"))
    caption:SetPoint("TOPLEFT", 12, -10)
    caption:SetText("Planned crafts")
    local gridWidth = recipeWidth - 37
    panel.gridColumns = math.max(1, math.floor((gridWidth - 3) / tileStep))
    panel.recipeRows = Style.ScrollRows(recipes, gridWidth, height - 46, 39, CreateGridRow, BindGridRow)
    panel.recipeRows:SetPoint("TOPLEFT", 9, -34)

    local results = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    results:SetPoint("TOPLEFT", recipes, "TOPRIGHT", 6, 0)
    results:SetSize(width - recipeWidth - 6, height)
    Style.Trim(results, 12)
    Style.Parchment(results, 4)
    local headings = CreateFrame("Frame", nil, results, "BackdropTemplate")
    local listWidth = width - recipeWidth - 43
    headings:SetPoint("TOPLEFT", 9, -9)
    headings:SetSize(listWidth - 3, 24)
    Style.Trim(headings, 10, Style.heading)
    panel.resultHeaders = ResultLabels(headings, listWidth - 3, "GameFontNormalSmall")
    for i, column in ipairs(resultColumns) do panel.resultHeaders[i]:SetText(column.title) end

    panel.resultRows = Style.ScrollRows(results, listWidth, height - 70, 26, function(parent, w, h)
        local row = CreateFrame("Button", nil, parent, "BackdropTemplate")
        row:SetSize(w, h)
        Style.Row(row)
        row.labels = ResultLabels(row, w, "GameFontHighlightSmall")
        row:SetScript("OnClick", function(self)
            local entry = self.entry
            if not entry.canBuy or not panel.query then return end
            panel.selectedListing = entry
            panel.resultRows:Fill(panel.query.rows)
            panel.resultStatus:SetText(("Selected %d for %s"):format(entry.quantity, entry.buyout))
            UpdateBuyControls()
        end)
        return row
    end, function(row, entry)
        for i, column in ipairs(resultColumns) do row.labels[i]:SetText(entry[column.key] or "—") end
        Style.SelectRow(row, entry == panel.selectedListing)
    end)
    panel.resultRows:SetPoint("TOPLEFT", headings, "BOTTOMLEFT", 0, -4)
    panel.resultStatus = Style.Ink(Label(results, "GameFontHighlightSmall"))
    panel.resultStatus:SetPoint("BOTTOMLEFT", 12, 12)
    panel.resultStatus:SetPoint("BOTTOMRIGHT", -12, 12)
end

local function CreatePanel(auction)
    panel = CreateFrame("Frame", nil, auction, "BackdropTemplate")
    panel:Hide()
    panel:SetPoint("TOPLEFT", 8, -panelTop)
    panel:SetPoint("BOTTOMRIGHT", -8, panelBottom)
    Style.Trim(panel, 12)
    panel.collapsed = {}
    panel.canPreview = AH and AH.MakeItemKey and AH.GetItemKeyInfo and AH.IsThrottledMessageSystemReady
        and AH.SendSearchQuery and AH.SendSellSearchQuery and AH.HasSearchResults
        and AH.GetNumCommoditySearchResults and AH.GetNumItemSearchResults
        and AH.GetCommoditySearchResultInfo and AH.GetItemSearchResultInfo
        and AH.HasFullCommoditySearchResults and AH.HasFullItemSearchResults
        and Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Buyout ~= nil or false
    CreateTopStrip(auction)
    CreateLists(auction)

    panel:SetScript("OnShow", function(self)
        self:RegisterEvent("ITEM_DATA_LOAD_RESULT")
        self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
        if self.canPreview then
            self:RegisterEvent("AUCTION_HOUSE_NEW_RESULTS_RECEIVED")
            self:RegisterEvent("COMMODITY_SEARCH_RESULTS_ADDED")
            self:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
            self:RegisterEvent("ITEM_SEARCH_RESULTS_ADDED")
            self:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
        end
        ML.RefreshCraftingAuction()
        if self.selection then
            ResetResults(SelectionMessage(self.selection.material))
            BeginSearch()
        end
    end)
    panel:SetScript("OnHide", function(self)
        self:UnregisterAllEvents()
        self.query = nil
    end)
    local pending
    panel:SetScript("OnEvent", function(self, event, rawID, success)
        local id = ML.Public(rawID)
        if event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_ADDED"
            or event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
            UpdateResults(id)
            return
        elseif event == "AUCTION_HOUSE_NEW_RESULTS_RECEIVED" then
            local query = self.query
            if query and query.attempt > 0 and SameKey(id, query.key) then
                -- The notification can arrive before the result cache is ready.
                C_Timer.After(0, function()
                    if self.query == query then UpdateResults(query.isCommodity and query.id or id) end
                end)
            end
            return
        end
        if not ML.Public(success) or pending or not self.itemIDs or not self.itemIDs[id] then return end
        pending = true
        C_Timer.After(0.12, function()
            pending = nil
            if self:IsVisible() then
                self.recipeRows:Fill(self.grid)
                UpdateSelection()
            end
        end)
    end)
end

local function AttachTab()
    if panel then return end
    local auction = AuctionHouseFrame
    if not auction or not auction:IsShown() or not auction.Tabs
        or not auction.SetDisplayMode or not auction.SelectBrowseResult then return end

    CreatePanel(auction)
    local sharedTabs = LibStub and LibStub("LibAHTab-1-0", true)
    if sharedTabs then
        sharedTabs:CreateTab(tabID, panel, ML.DisplayName, title)
        return
    end

    local button = CreateFrame("Button", nil, auction, "AuctionHouseFrameDisplayModeTabTemplate")
    button:SetText(ML.DisplayName)
    PanelTemplates_TabResize(button, 20, nil, 70)
    button:SetPoint("TOPLEFT", auction.Tabs[#auction.Tabs], "TOPRIGHT", 3, 0)
    PanelTemplates_DeselectTab(button)
    button:SetScript("OnClick", function()
        if panel:IsShown() then return end
        auction:SetDisplayMode({})
        for _, tab in ipairs(auction.Tabs) do PanelTemplates_DeselectTab(tab) end
        PanelTemplates_SelectTab(button)
        auction:SetTitle(title)
        panel:Show()
    end)
    hooksecurefunc(auction, "SetDisplayMode", function(_, mode)
        if type(mode) == "table" and #mode > 0 then
            panel:Hide()
            PanelTemplates_DeselectTab(button)
        end
    end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:SetScript("OnEvent", function()
    if not panel then C_Timer.After(0, AttachTab) end
end)
