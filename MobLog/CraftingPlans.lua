-- SPDX-License-Identifier: GPL-2.0-or-later
-- Copyright (C) 2026 MobLog contributors
local _, ML = ...
local Style = ML.JournalStyle
local view
local outputLookup = setmetatable({}, { __mode = "k" })

local function Plan(player)
    if type(player) ~= "string" then return end
    local client = ML.IsForever and "forever" or "retail"
    local db = ML.db
    db.craftingPlans = db.craftingPlans or {}
    db.craftingPlans[client] = db.craftingPlans[client] or {}
    local plans = db.craftingPlans[client]
    plans[player] = plans[player] or { recipes = {}, tracked = {} }
    return plans[player]
end

local function Read(method, ...)
    if type(method) ~= "function" then return end
    local ok, value = pcall(method, ...)
    if ok then return ML.Public(value) end
end

local function ResolveOutputItem(recipe, schematic)
    if recipe.outputItemID then return recipe.outputItemID end
    local api = C_TradeSkillUI
    if not api then return end
    local now = GetTime()
    if outputLookup[recipe] and now - outputLookup[recipe] < 2 then return end
    outputLookup[recipe] = now

    schematic = schematic or Read(api.GetRecipeSchematic, recipe.id, false)
    local id = type(schematic) == "table" and ML.Public(schematic.outputItemID)
    if type(id) ~= "number" or id <= 0 then
        local output = Read(api.GetRecipeOutputItemData, recipe.id)
        id = type(output) == "table" and ML.Public(output.itemID)
    end
    if type(id) == "number" and id > 0 then
        recipe.outputItemID = id
        return id
    end
end

local function ReadRecipe(id)
    local api = C_TradeSkillUI
    local info, schematic
    if id then
        info = Read(api and api.GetRecipeInfo, id)
    else
        local crafting = ProfessionsFrame and ProfessionsFrame.CraftingPage
        local form = crafting and crafting.SchematicForm
        if form and form:IsVisible() then
            info = Read(form.GetRecipeInfo, form)
            id = type(info) == "table" and ML.Public(info.recipeID)
            local transaction = Read(form.GetTransaction, form)
            if transaction then schematic = Read(transaction.GetRecipeSchematic, transaction) end
        end
        if type(id) ~= "number" then return nil, "Select a recipe in your profession window first." end
    end
    if type(info) == "table" and (ML.Public(info.isRecraft) or ML.Public(info.isGatheringRecipe)
        or ML.Public(info.isSalvageRecipe) or ML.Public(info.isDummyRecipe)) then
        return nil, "Choose a regular crafting recipe."
    end
    schematic = schematic or Read(api and api.GetRecipeSchematic, id, false)
    local slots = type(schematic) == "table" and ML.Public(schematic.reagentSlotSchematics)
    if type(slots) ~= "table" or ML.Public(schematic.recipeID) ~= id or ML.Public(schematic.isRecraft) then
        return nil, "This client did not provide the materials for that recipe."
    end
    local recipeType = Enum and Enum.TradeskillRecipeType
    local kind = ML.Public(schematic.recipeType)
    if kind and recipeType and kind ~= recipeType.Item and kind ~= recipeType.Enchant then
        return nil, "Choose a regular crafting recipe."
    end
    local name = ML.Public(schematic.name)
    local icon = ML.Public(schematic.icon)
    local recipe = { id = id, name = type(name) == "string" and name or ("Recipe #" .. id),
        icon = type(icon) == "number" and icon or 134400, crafts = 1, slots = {} }
    local signature = { tostring(id) }
    for _, raw in ipairs(slots) do
        local slot = ML.Public(raw)
        if type(slot) ~= "table" then return nil, "The recipe has unreadable materials." end
        if ML.Public(slot.required) == true then
            local choices = ML.Public(slot.reagents)
            if type(choices) ~= "table" then return nil, "The recipe has an unreadable required material." end
            local baseQuantity = ML.Public(slot.quantityRequired)
            local variable = ML.Public(slot.variableQuantities)
            local quantities, seen, options = {}, {}, {}
            for _, value in ipairs(type(variable) == "table" and variable or {}) do
                local variant = ML.Public(value)
                local reagent = type(variant) == "table" and ML.Public(variant.reagent)
                local item = type(reagent) == "table" and ML.Public(reagent.itemID)
                if type(item) == "number" then quantities[item] = ML.Public(variant.quantity) end
            end
            signature[#signature + 1] = "/"
            for _, value in ipairs(choices) do
                local reagent = ML.Public(value)
                local item = type(reagent) == "table" and ML.Public(reagent.itemID)
                local quantity = type(item) == "number" and (quantities[item] or baseQuantity)
                if type(quantity) ~= "number" or quantity <= 0 or item <= 0 then
                    return nil, "The recipe needs a material this planner cannot count."
                end
                if not seen[item] then
                    options[#options + 1] = { id = item, quantity = quantity }
                    seen[item] = true
                    signature[#signature + 1] = item .. ":" .. quantity
                end
            end
            if #options == 0 then return nil, "The recipe has an unreadable required material." end
            recipe.slots[#recipe.slots + 1] = { options = options, choice = #options == 1 and 1 or nil }
        end
    end
    if #recipe.slots == 0 then return nil, "The recipe has no required item materials." end
    recipe.key = table.concat(signature, ",")
    ResolveOutputItem(recipe, schematic)
    return recipe
end

local function LoadedItemName(id, request)
    return ML.LocalItemName(id)
        or Read(C_Item and C_Item.GetItemNameByID, id)
        or (request and ML.LocalItemName(id, true))
end

local function ItemName(id, request)
    return LoadedItemName(id, request) or ("Item #" .. id)
end

local function RankedReagentName(id, name)
    local quality = Read(C_TradeSkillUI and C_TradeSkillUI.GetItemReagentQualityByItemInfo, id)
    return type(quality) == "number" and quality > 0 and (name .. " · Rank " .. quality) or name
end

local function ReagentName(id, request)
    return RankedReagentName(id, ItemName(id, request))
end

function ML.CraftingAuctionItem(id)
    local name = LoadedItemName(id, true)
    return name, RankedReagentName(id, name or ("Item #" .. id)),
        Read(C_Item and C_Item.GetItemIconByID, id)
end

local function MaterialNeeds(recipes)
    local needs, waiting = {}, 0
    for _, recipe in ipairs(recipes) do
        for _, slot in ipairs(recipe.slots) do
            local reagent = slot.options[slot.choice]
            if reagent then
                needs[reagent.id] = (needs[reagent.id] or 0) + reagent.quantity * recipe.crafts
            else
                waiting = waiting + 1
            end
        end
    end
    return needs, waiting
end

local function HasNoBinding(id)
    local getItemInfo = C_Item and C_Item.GetItemInfo
    local bindType = Enum and Enum.ItemBind
    if not getItemInfo or not bindType or bindType.None == nil then return false end
    local ok, binding = pcall(function() return select(14, getItemInfo(id)) end)
    return ok and ML.Public(binding) == bindType.None
end

local function RealmKey(character)
    local realm = character and character.realm
    if type(realm) == "string" and realm ~= "" then return realm:lower():gsub("%s+", "") end
end

local function Stock(entry, locations, player)
    entry.bags, entry.fetch, entry.sources = 0, 0, {}
    local getItemCount = C_Item and C_Item.GetItemCount or GetItemCount
    local liveBags = Read(getItemCount, entry.id, false, false, false, false)
    if type(liveBags) == "number" and liveBags >= 0 then
        -- Item counts include equipped copies. Only inventory materials can cover a plan.
        local inventoryType = Read(C_Item and C_Item.GetItemInventoryTypeByID, entry.id)
        if liveBags > 0 and type(inventoryType) == "number" and inventoryType > 0 then
            for slot = INVSLOT_FIRST_EQUIPPED or 1, INVSLOT_LAST_EQUIPPED or 19 do
                if Read(GetInventoryItemID, "player", slot) == entry.id then
                    liveBags = math.max(0, liveBags - 1)
                end
            end
        end
        entry.bags = liveBags
        if liveBags > 0 then
            entry.sources[1] = {
                location = { owner = player, kind = "bags", count = liveBags },
                usable = liveBags, live = true,
            }
        end
    else
        liveBags = nil
    end
    local characters = ML.db.characters
    local realm = not ML.IsForever and RealmKey(characters[player])
    local unbound
    for _, location in ipairs(locations or {}) do
        local owner, kind = location.owner, location.kind
        local count, note = 0, nil
        if owner == player and kind == "bags" then
            if liveBags == nil then
                entry.bags = entry.bags + location.count
                count = location.count
            else
                count = nil
            end
        elseif kind == "shared" or (owner == player and kind == "bank") then
            count = location.count
            entry.fetch = entry.fetch + count
        elseif kind ~= "equipment" then
            local sameFaction, faction = ML.InventoryOwnerFaction(owner)
            local altRealm = not ML.IsForever and RealmKey(characters[owner])
            if not sameFaction then note = faction or "Faction unknown"
            elseif not ML.IsForever and (not realm or not altRealm) then note = "Realm not recorded"
            elseif not ML.IsForever and altRealm ~= realm then note = "Other realm"
            else
                local bound, unchecked = 0, 0
                for _, copy in ipairs(location.copies or {}) do
                    if copy.bound == false then count = count + copy.count
                    elseif copy.bound == true then bound = bound + copy.count
                    else unchecked = unchecked + copy.count end
                end
                if unchecked > 0 then
                    if unbound == nil then unbound = HasNoBinding(entry.id) end
                    if unbound then count = count + unchecked; unchecked = 0 end
                end
                if bound > 0 then note = bound .. " bound" end
                if unchecked > 0 then
                    note = (note and (note .. " · ") or "") .. unchecked .. " need a fresh scan"
                end
                entry.fetch = entry.fetch + count
            end
        else
            note = "Equipped"
        end
        if count ~= nil then
            entry.sources[#entry.sources + 1] = { location = location, usable = count, note = note }
        end
    end
    entry.missing = math.max(0, entry.need - entry.bags - entry.fetch)
end

function ML.GetCraftingAuctionSections()
    local sections = {}
    if not ML.db then return sections end
    local player = ML.InventoryPlayer()
    local plan = Plan(player)
    local recipes = plan and plan.recipes
    if not recipes or #recipes == 0 then return sections end

    local selected = math.max(1, math.min(view and view.selected or 1, #recipes))
    local index = ML.InventoryIndex()
    local available = {}

    local function AddSection(recipe, isSelected)
        local needs, waiting = MaterialNeeds({ recipe })
        local section = { recipe = recipe, selected = isSelected, waiting = waiting, materials = {}, missing = 0 }
        for id, quantity in pairs(needs) do
            local stock = index[id]
            if available[id] == nil then
                local entry = { id = id, need = quantity }
                Stock(entry, stock and stock.locations, player)
                available[id] = entry.bags + entry.fetch
            end
            local covered = math.min(available[id], quantity)
            available[id] = available[id] - covered
            local missing = quantity - covered
            if missing > 0 then section.missing = section.missing + 1 end
            section.materials[#section.materials + 1] = {
                id = id, name = ItemName(id), icon = stock and stock.icon,
                need = quantity, covered = covered, missing = missing,
            }
        end
        table.sort(section.materials, function(a, b)
            if a.name == b.name then return a.id < b.id end
            return a.name < b.name
        end)
        sections[#sections + 1] = section
    end

    AddSection(recipes[selected], true)
    for i, recipe in ipairs(recipes) do
        if i ~= selected then AddSection(recipe, false) end
    end
    return sections
end

local function AddRecipe(id, open)
    local recipe, errorText = ReadRecipe(id)
    if not recipe then return ML.Print(errorText) end
    local plan = Plan(ML.InventoryPlayer())
    if not plan then return ML.Print("Your character is not available yet.") end
    if open then ML.OpenCraftingPlans() end
    view.scope = "recipe"
    view.filter:Update()
    view.materials:SetVerticalScroll(0)
    for i, existing in ipairs(plan.recipes) do
        if existing.key == recipe.key then
            view.selected = i
            existing.crafts = math.min(existing.crafts + 1, 9999)
            existing.outputItemID = recipe.outputItemID or existing.outputItemID
            view.crafts:ClearFocus()
            ML.RefreshCraftingPlans()
            return
        end
    end
    plan.recipes[#plan.recipes + 1] = recipe
    view.selected = #plan.recipes
    view.crafts:ClearFocus()
    ML.RefreshCraftingPlans()
end

function ML.RefreshCraftingPlans()
    if ML.RefreshCraftingAuction then ML.RefreshCraftingAuction() end
    if not view or not view.frame:IsVisible() then return end
    local player = ML.InventoryPlayer()
    local plan = Plan(player)
    if not plan then return end
    view.plan = plan
    view.selected = math.max(1, math.min(view.selected, #plan.recipes))
    local recipe = plan.recipes[view.selected]
    if not view.crafts:HasFocus() then view.crafts:SetText(recipe and tostring(recipe.crafts) or "") end
    view.crafts:SetEnabled(recipe ~= nil)
    view.remove:SetEnabled(recipe ~= nil)
    local variants = 0
    for _, slot in ipairs(recipe and recipe.slots or {}) do
        if #slot.options > 1 then variants = variants + 1 end
    end
    view.variants:SetEnabled(variants > 0)
    view.variants:OverrideText(variants > 0 and "Reagent choices" or "Fixed reagents")
    view.recipes:Fill(plan.recipes)
    view.empty:SetShown(#plan.recipes == 0)

    local combined, planWaiting = MaterialNeeds(plan.recipes)
    local needs, waiting = combined, planWaiting
    if view.scope == "recipe" and recipe and #plan.recipes > 1 then
        needs, waiting = MaterialNeeds({ recipe })
    end
    view.materialTitle:SetText(view.scope == "recipe" and recipe and recipe.name
        or view.scope == "goals" and "Plan farm goals" or "Materials for the plan")
    local index = ML.InventoryIndex()
    local entries, missing, tracked = {}, 0, 0
    view.materialsByID = {}
    for id, quantity in pairs(needs) do
        local stock = index[id]
        local entry = { id = id, name = ItemName(id), need = quantity, stock = stock, tracked = plan.tracked[id] }
        Stock(entry, stock and stock.locations, player)
        view.materialsByID[id] = entry
        if view.scope ~= "goals" or entry.tracked then
            entries[#entries + 1] = entry
            if entry.missing > 0 then missing = missing + 1 end
            if entry.tracked then tracked = tracked + 1 end
        end
    end
    for id in pairs(plan.tracked) do
        if not combined[id] and planWaiting == 0 then plan.tracked[id] = nil end
    end
    table.sort(entries, function(a, b)
        if a.name == b.name then return a.id < b.id end
        return a.name < b.name
    end)
    view.materials:Fill(entries)
    view.materialHint:SetText(waiting > 0 and (waiting .. " slots need a reagent choice")
        or ("%d material types missing · %d tracked"):format(missing, tracked))
    view.track:SetEnabled(view.scope ~= "goals" and missing > 0 and waiting == 0)
    view.clear:SetEnabled(next(plan.tracked) ~= nil)
end

function ML.BuildCraftingPlans(parent, ui)
    local page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints()
    view = { frame = page, selected = 1, scope = "recipe" }
    local function Label(frame, text, x, y, width, size, ink)
        local label = ui.Text(frame, size or 12)
        label:SetPoint("TOPLEFT", x, y)
        if width then label:SetWidth(width) end
        label:SetText(text)
        if ink then Style.Ink(label) end
        return label
    end
    local function Panel(title, x, width)
        local panel = ui.Panel(page)
        panel:SetPoint("TOPLEFT", x, -201); panel:SetSize(width, 372)
        Style.Parchment(panel, 5)
        local heading = Label(panel, title, 14, -12, width - 28, 17, true)
        heading:SetWordWrap(false)
        return panel, heading
    end
    local function Row(content, w, h)
        local row = CreateFrame("Button", nil, content, "BackdropTemplate")
        row:SetSize(w, h)
        Style.Row(row)
        row:SetScript("OnLeave", function(self) if GameTooltip:IsOwned(self) then GameTooltip:Hide() end end)
        row:SetScript("OnHide", row:GetScript("OnLeave"))
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetPoint("LEFT", 6, 0); row.icon:SetSize(22, 22)
        return row
    end
    local function Edit(frame, width, x, y, digits)
        local edit = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
        edit:SetSize(width, 26); edit:SetPoint("TOPLEFT", x, y)
        edit:SetAutoFocus(false); edit:SetNumeric(true); edit:SetMaxLetters(digits)
        edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        return edit
    end

    ui.Button(page, "Add selected recipe", 174, function() AddRecipe() end):SetPoint("TOPLEFT", 26, -159)
    Label(page, "Select a recipe in Professions", 209, -167, 274, 11)
    Label(page, "Recipe ID", 549, -167)
    local idBox = Edit(page, 105, 616, -159, 9)
    local function AddByID()
        local id = tonumber(idBox:GetText()) or 0
        if id > 0 then AddRecipe(id) else ML.Print("Enter a recipe spell ID.") end
        idBox:ClearFocus()
    end
    idBox:SetScript("OnEnterPressed", AddByID)
    ui.Button(page, "Add by ID", 132, AddByID):SetPoint("TOPRIGHT", -26, -159)

    local recipes = Panel("Planned crafts", 26, 278)
    local materials
    materials, view.materialTitle = Panel("Materials for the plan", 316, 556)
    view.empty = Label(recipes, "Open a profession and add a recipe to start.", 14, -62, 222, 12, true)
    view.recipes = Style.ScrollRows(recipes, 224, 225, 35, function(content, w, h)
        local row = Row(content, w, h)
        row.icon:SetSize(24, 24)
        row.title = Label(row, "", 34, -9, 144)
        row.title:SetWordWrap(false)
        row.count = Label(row, "", 180, -9, 32, 11)
        row.count:SetJustifyH("RIGHT")
        row:SetScript("OnEnter", function(self)
            local recipe = self.entry
            local id = ResolveOutputItem(recipe)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if id then
                pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. id)
            elseif GameTooltip.SetRecipeResultItem then
                pcall(GameTooltip.SetRecipeResultItem, GameTooltip, recipe.id)
            end
            if GameTooltip:NumLines() == 0 then GameTooltip:SetText(recipe.name) end
            GameTooltip:Show()
        end)
        row:SetScript("OnClick", function(self)
            for i, recipe in ipairs(view.plan.recipes) do if recipe == self.entry then view.selected = i; break end end
            view.crafts:ClearFocus()
            view.variants:CloseMenu()
            view.scope = "recipe"
            view.filter:Update()
            view.materials:SetVerticalScroll(0)
            ML.RefreshCraftingPlans()
        end)
        return row
    end, function(row, recipe)
        local id = ResolveOutputItem(recipe)
        local getInfo = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
        local icon
        if id and getInfo then
            local ok, _, _, _, _, result = pcall(getInfo, id)
            if ok then icon = ML.Public(result) end
        end
        row.icon:SetTexture(icon or (recipe.icon and recipe.icon > 0 and recipe.icon) or 134400)
        row.title:SetText(recipe.name)
        row.count:SetText("×" .. recipe.crafts)
        Style.SelectRow(row, view.plan.recipes[view.selected] == recipe)
    end)
    view.recipes:SetPoint("TOPLEFT", 12, -43)
    Label(recipes, "Crafts", 14, -287, 46, 12, true)
    view.crafts = Edit(recipes, 52, 65, -280, 4)
    local function ApplyCrafts()
        local recipe = view.plan and view.plan.recipes[view.selected]
        local crafts = tonumber(view.crafts:GetText())
        if recipe and crafts then recipe.crafts = math.max(1, math.min(9999, crafts)) end
        view.crafts:ClearFocus()
        ML.RefreshCraftingPlans()
    end
    view.crafts:SetScript("OnEnterPressed", ApplyCrafts)
    ui.Button(recipes, "Set", 51, ApplyCrafts):SetPoint("TOPLEFT", 123, -280)
    view.remove = ui.Button(recipes, "Remove", 82, function()
        view.crafts:ClearFocus()
        table.remove(view.plan.recipes, view.selected)
        ML.RefreshCraftingPlans()
    end)
    view.remove:SetPoint("TOPLEFT", 182, -280)
    view.variants = CreateFrame("DropdownButton", nil, recipes, "WowStyle1DropdownTemplate")
    view.variants:SetPoint("TOPLEFT", 12, -321); view.variants:SetWidth(251)
    view.variants:SetupMenu(function(_, root)
        local recipe = view.plan and view.plan.recipes[view.selected]
        if not recipe then return end
        local length = 0
        for i, slot in ipairs(recipe.slots) do
            if #slot.options > 1 then
                root:CreateTitle("Reagent " .. i)
                for j, option in ipairs(slot.options) do
                    local title = ReagentName(option.id, true)
                    root:CreateRadio(("%s ×%d (#%d)"):format(title, option.quantity, option.id),
                        function(choice) return slot.choice == choice end,
                        function(choice) slot.choice = choice; ML.RefreshCraftingPlans() end, j)
                    length = length + 1
                end
            end
        end
        if length > 10 then root:SetScrollMode(285) end
    end)

    view.materialHint = Label(materials, "", 14, -39, 523, 11, true)
    local columns = {187, 252, 319, 401}
    for i, name in ipairs({ "Need", "Bags", "Collect", "Missing" }) do
        local label = Label(materials, name, 12 + columns[i], -60, 59, 11, true)
        label:SetJustifyH("RIGHT")
    end
    view.materials = Style.ScrollRows(materials, 502, 240, 32, function(content, w, h)
        local row = Row(content, w, h)
        row.title = Label(row, "", 34, -8, 177)
        row.title:SetWordWrap(false)
        row.cells = {}
        for i, x in ipairs(columns) do
            row.cells[i] = Label(row, "", x, -8, 59, 12)
            row.cells[i]:SetJustifyH("RIGHT")
        end
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnClick", function(self, button)
            if button == "RightButton" then ML.OpenItem(self.entry.id)
            else ML.OpenInventoryItem(self.entry.id) end
        end)
        row:SetScript("OnEnter", function(self)
            local entry = self.entry
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(ReagentName(entry.id), 1, 0.82, 0.4)
            for i, source in ipairs(entry.sources) do
                if i > 18 then GameTooltip:AddLine("Open the inventory to see more locations."); break end
                local loc = source.location
                GameTooltip:AddDoubleLine(ML.InventoryOwnerLabel(loc.owner), loc.count .. (source.live and " now" or " recorded"))
                local detail = ML.InventoryLocationName(loc)
                if source.usable < loc.count then
                    local availability = source.usable > 0 and (source.usable .. " available") or "Unavailable for this craft"
                    detail = detail .. " · " .. availability
                end
                if source.note then detail = detail .. " · " .. source.note end
                if loc.stamp then detail = detail .. " · " .. date("%Y-%m-%d %H:%M", loc.stamp) end
                GameTooltip:AddLine(detail, 0.88, 0.82, 0.70, true)
            end
            GameTooltip:AddLine("Left-click for inventory · Right-click for sources", 1, 0.82, 0.4)
            GameTooltip:Show()
        end)
        return row
    end, function(row, entry)
        local stock = entry.stock
        row.icon:SetTexture(stock and stock.icon or Read(C_Item and C_Item.GetItemIconByID, entry.id) or 134400)
        row.title:SetText((entry.tracked and "• " or "") .. ReagentName(entry.id, true))
        row.cells[1]:SetText(entry.need); row.cells[2]:SetText(entry.bags)
        row.cells[3]:SetText(entry.fetch); row.cells[4]:SetText(entry.missing)
        if entry.missing > 0 then row.cells[4]:SetTextColor(1, 0.59, 0.39)
        else row.cells[4]:SetTextColor(0.61, 0.84, 0.48) end
    end)
    view.materials:SetPoint("TOPLEFT", 12, -77)
    view.filter = ML.CreateDropdown(materials, 156, {
        { key = "recipe", label = "Selected recipe" }, { key = "plan", label = "Entire plan" },
        { key = "goals", label = "Farm goals" },
    }, function() return view.scope end, function(key)
        view.scope = key
        view.materials:SetVerticalScroll(0)
        ML.RefreshCraftingPlans()
    end)
    view.filter:SetPoint("BOTTOMLEFT", 13, 13)
    view.track = ui.Button(materials, "Track missing", 128, function()
        for id, entry in pairs(view.materialsByID) do
            if entry.missing > 0 then view.plan.tracked[id] = true end
        end
        view.scope = "goals"; view.filter:Update()
        view.materials:SetVerticalScroll(0)
        ML.RefreshCraftingPlans()
    end)
    view.track:SetPoint("BOTTOMRIGHT", -129, 13)
    view.clear = ui.Button(materials, "Clear goals", 106, function()
        wipe(view.plan.tracked); view.scope = "recipe"; view.filter:Update()
        ML.RefreshCraftingPlans()
    end)
    view.clear:SetPoint("BOTTOMRIGHT", -12, 13)
    ML.BuildFooterNote(page, ui.Text, "Required reagents for your planned crafts. Hover a material to see its locations.",
        "Bags uses your current bag count when available. Collect includes recorded bank stock and eligible alts. Recheck old storage scans and transferability before crafting. Choose one variant for each variable reagent slot.")
    page:SetScript("OnShow", ML.RefreshCraftingPlans)
    page:SetScript("OnHide", function()
        view.variants:CloseMenu(); view.filter:CloseMenu()
        view.crafts:ClearFocus(); idBox:ClearFocus()
    end)
    page:RegisterEvent("ITEM_DATA_LOAD_RESULT")
    local pending
    page:SetScript("OnEvent", function(_, _, rawID, success)
        local id = ML.Public(rawID)
        if not page:IsVisible() or not id or not ML.Public(success) or pending
            or not view.materialsByID or not view.materialsByID[id] then return end
        pending = true
        C_Timer.After(0.12, function() pending = nil; ML.RefreshCraftingPlans() end)
    end)
    page:Hide()
    return page
end

function ML.GetCraftingPlansView()
    return { selected = view.selected, scope = view.scope,
        recipes = view.recipes:GetVerticalScroll(), materials = view.materials:GetVerticalScroll() }
end

function ML.RestoreCraftingPlansView(state)
    view.selected, view.scope = state.selected or 1, state.scope or "recipe"
    view.filter:Update()
    ML.RefreshCraftingPlans()
    ML.SetViewScroll(view.recipes, state.recipes)
    ML.SetViewScroll(view.materials, state.materials)
end

local function AttachProfessionButton()
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    local form = page and page.SchematicForm
    if not form then return end
    local button = CreateFrame("Button", nil, form, "UIPanelButtonTemplate")
    button:SetSize(106, 22)
    button:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 10, 12)
    button:SetText("Plan materials")
    button:SetScript("OnClick", function() AddRecipe(nil, true) end)
end

if ProfessionsFrame then
    AttachProfessionButton()
else
    local loader = CreateFrame("Frame")
    loader:RegisterEvent("ADDON_LOADED")
    loader:SetScript("OnEvent", function(self, _, name)
        if name == "Blizzard_Professions" then
            self:UnregisterEvent("ADDON_LOADED")
            AttachProfessionButton()
        end
    end)
end
