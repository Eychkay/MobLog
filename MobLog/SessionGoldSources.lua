-- SPDX-License-Identifier: GPL-2.0-or-later
-- Copyright (C) 2026 MobLog contributors
local _, ML = ...

local window = 2
local pending
local merchant, closingMerchant, QueueMerchantScan, SettleMerchant
local lootArea = { none = "world", party = "dungeon", raid = "raid" }
local lootSources = { world = true, dungeon = true, raid = true, instance = true }

local function CurrentLocation()
    local name, instanceType, _, _, _, _, _, instanceID = GetInstanceInfo()
    name, instanceType, instanceID = ML.Public(name), ML.Public(instanceType), ML.Public(instanceID)
    if type(instanceType) ~= "string" then return end
    local kind = lootArea[instanceType] or "instance"
    if kind ~= "world" then
        if type(name) ~= "string" or name == "" then return end
        local id = type(instanceID) == "number" and instanceID > 0 and instanceID or name
        return kind .. ":" .. id, name, kind
    end

    local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone
    if zoneType and C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo then
        local map = ML.Public(C_Map.GetBestMapForUnit("player"))
        for _ = 1, 8 do
            if type(map) ~= "number" or map <= 0 then break end
            local info = ML.Public(C_Map.GetMapInfo(map))
            if type(info) ~= "table" then break end
            local mapType = ML.Public(info.mapType)
            if type(mapType) ~= "number" or mapType < zoneType then break end
            if mapType == zoneType then
                local zone = ML.Public(info.name)
                if type(zone) == "string" and zone ~= "" then return "zone:" .. map, zone, kind end
                break
            end
            map = ML.Public(info.parentMapID)
        end
    end
    local zone = GetRealZoneText and ML.Public(GetRealZoneText())
    if type(zone) == "string" and zone ~= "" then
        local continent = type(instanceID) == "number" and instanceID or ""
        return "zone-name:" .. continent .. ":" .. zone, zone, kind
    end
end

function ML.RecordSessionGoldLocation(session, delta)
    if not GetInstanceInfo then return end
    local key, name, kind = CurrentLocation()
    if not key then return end
    local locations = session.goldLocations
    if not locations then
        locations = {}
        session.goldLocations = locations
    end
    local place = locations[key]
    if not place then
        place = { name = name, kind = kind, moneyIn = 0, moneyOut = 0 }
        locations[key] = place
    end
    place.moneyIn = place.moneyIn + math.max(delta, 0)
    place.moneyOut = place.moneyOut + math.max(-delta, 0)
    return place
end

local function CreditSource(totals, place, receipt)
    local source, amount = receipt.source, receipt.amount
    totals[source] = (totals[source] or 0) + amount
    if place and (not lootSources[source] or place.kind == source) then
        local sources = place.sources or {}
        sources[source] = (sources[source] or 0) + amount
        place.sources = sources
        if (source == "dungeon" or source == "raid") and ML.RefreshDungeonCoins then
            ML.RefreshDungeonCoins()
        end
    end
end

local function MatchReceiptBurst(totals, events, first, last, matched, lootOnly)
    local credits, receipts = {}, {}
    local incoming, reported = 0, 0
    for i = first, last do
        local event = events[i]
        if event.source then
            receipts[#receipts + 1] = event
            reported = reported + event.amount
        else
            if event.ambiguous or (lootOnly and event.merchantBatch) then return end
            credits[#credits + 1] = event
            incoming = incoming + event.amount
        end
    end
    if incoming == 0 or incoming ~= reported then return end

    local place, source = credits[1].place, receipts[1].source
    local samePlace, sameSource = true, true
    for _, credit in ipairs(credits) do samePlace = samePlace and credit.place == place end
    for _, receipt in ipairs(receipts) do sameSource = sameSource and receipt.source == source end
    if lootOnly and not (samePlace and sameSource and place and lootSources[source] and place.kind == source) then
        return
    end
    if samePlace then
        for _, receipt in ipairs(receipts) do CreditSource(totals, place, receipt) end
    elseif sameSource then
        for _, credit in ipairs(credits) do
            CreditSource(totals, credit.place, { source = source, amount = credit.amount })
        end
    else
        return
    end
    for i = first, last do matched[events[i]] = true end
end

local function ResolveReceiptBursts(state)
    if #state.credits == 0 or #state.receipts == 0 then return false end
    local events, matched = {}, {}
    for _, credit in ipairs(state.credits) do events[#events + 1] = credit end
    for _, receipt in ipairs(state.receipts) do events[#events + 1] = receipt end
    table.sort(events, function(a, b) return a.at < b.at end)

    local totals = state.session.goldSources
    if #state.credits == 1 then
        MatchReceiptBurst(totals, events, 1, #events, matched)
    else
        -- Group loot can produce several wallet updates before the chat messages arrive.
        MatchReceiptBurst(totals, events, 1, #events, matched, true)
    end
    if not next(matched) then
        -- Nearby group-loot messages can be combined or split in the wallet updates.
        -- Older unmatched receipts do not block a self-contained, balanced burst.
        local first = 1
        for i = 2, #events + 1 do
            if not events[i] or events[i].at - events[i - 1].at > 0.45 then
                MatchReceiptBurst(totals, events, first, i - 1, matched)
                first = i
            end
        end
    end
    if not next(matched) then return false end
    for _, list in ipairs({ state.credits, state.receipts }) do
        for i = #list, 1, -1 do
            if matched[list[i]] then table.remove(list, i) end
        end
    end
    return true
end

local function Resolve(state, now)
    local totals, changed = state.session.goldSources, false
    for _, list in ipairs({ state.credits, state.receipts }) do
        for i = #list, 1, -1 do
            if now - list[i].at > window then table.remove(list, i) end
        end
    end

    for i = #state.credits, 1, -1 do
        local credit = state.credits[i]
        local match, source, receiptCount = nil, nil, 0
        local ambiguous = credit.ambiguous
        for j, receipt in ipairs(state.receipts) do
            if receipt.amount == credit.amount then
                if source and source ~= receipt.source then ambiguous = true end
                match = j
                source = receipt.source
                receiptCount = receiptCount + 1
            end
        end
        if ambiguous and receiptCount > 1 then
            local creditCount = 0
            for _, candidate in ipairs(state.credits) do
                if candidate.amount == credit.amount and not candidate.ambiguous then creditCount = creditCount + 1 end
            end
            if creditCount < receiptCount then
                for _, candidate in ipairs(state.credits) do
                    if candidate.amount == credit.amount then candidate.ambiguous = true end
                end
            else
                ambiguous = false
            end
        end
        if match and not ambiguous then
            local receipt = table.remove(state.receipts, match)
            CreditSource(totals, credit.place, receipt)
            table.remove(state.credits, i)
            changed = true
        end
    end

    return ResolveReceiptBursts(state) or changed
end

local function Queue(session, kind, amount, source, place, merchantBatch)
    if not session or not session.owner or session.ended or type(amount) ~= "number" or amount <= 0 then return end
    if not pending or pending.session ~= session then
        pending = { session = session, credits = {}, receipts = {} }
    end
    local list = pending[kind]
    if #list == 64 then table.remove(list, 1) end
    list[#list + 1] = { at = GetTime(), amount = amount, source = source, place = place, merchantBatch = merchantBatch }
    if pending.queued then return end
    local state = pending
    state.queued = true
    C_Timer.After(0.3, function()
        if pending ~= state or session.ended then return end
        state.queued = nil
        if Resolve(state, GetTime()) then ML.RefreshSessionReport() end
    end)
end

function ML.SessionGoldCredit(session, amount, place)
    local visit = merchant or closingMerchant
    local merchantBatch = visit and QueueMerchantScan(visit)
    Queue(session, "credits", amount, nil, place, merchantBatch)
end

function ML.FlushSessionGoldSources(session)
    if merchant and merchant.batch then SettleMerchant(merchant) end
    if closingMerchant and closingMerchant.batch then SettleMerchant(closingMerchant) end
    if pending and pending.session == session then
        Resolve(pending, GetTime())
        pending = nil
    end
end

local function Receipt(source, amount)
    Queue(ML.sessionReport, "receipts", ML.Public(amount), source)
end

local function Escape(text)
    return (text:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"))
end

local function FormatPattern(template, specifier, capture)
    if type(template) ~= "string" then return end
    local pattern = template:gsub("|4([^:;]+):[^;]*;", "%1")
    local first, last = pattern:find("%%1%$" .. specifier)
    if not first then first, last = pattern:find("%%" .. specifier) end
    if not first then return end
    -- A guild split also reports the guild's portion. Only the player's first amount is ours.
    local tail = pattern:sub(last + 1)
    local other = tail:find("%%2%$s") or tail:find("%%s")
    return Escape(pattern:sub(1, first - 1)) .. capture
        .. (other and (Escape(tail:sub(1, other - 1)) .. ".+") or Escape(tail))
end

local lootPatterns, coins = {}, {
    { scale = 10000, format = GOLD_AMOUNT, coin = "Gold" },
    { scale = 100, format = SILVER_AMOUNT, coin = "Silver" },
    { scale = 1, format = COPPER_AMOUNT, coin = "Copper" },
}
for _, key in ipairs({ "YOU_LOOT_MONEY_GUILD", "LOOT_MONEY_SPLIT_GUILD", "YOU_LOOT_MONEY", "LOOT_MONEY_SPLIT" }) do
    local pattern = FormatPattern(_G[key], "s", "(.+)")
    if pattern then lootPatterns[#lootPatterns + 1] = "^" .. pattern .. "$" end
end
for _, coin in ipairs(coins) do
    coin.pattern = FormatPattern(coin.format, "d", "(%d+)")
    coin.icon = "(%d+)%s*|T[^|]-UI%-" .. coin.coin .. "Icon[^|]*|t"
end

local function ParseLootMoney(message)
    local text
    for _, pattern in ipairs(lootPatterns) do
        text = message:match(pattern)
        if text then break end
    end
    if not text then return end
    local amount = 0
    for _, coin in ipairs(coins) do
        local value = text:match(coin.icon) or (coin.pattern and text:match(coin.pattern))
        amount = amount + (tonumber(value) or 0) * coin.scale
    end
    return amount
end

local function LootMoney(message)
    message = ML.Public(message)
    if type(message) ~= "string" then return end
    local amount = ParseLootMoney(message)
    if not amount or amount <= 0 then return end
    local _, instance = IsInInstance()
    instance = ML.Public(instance)
    if type(instance) == "string" then Receipt(lootArea[instance] or "instance", amount) end
end

local function ReadBuybacks()
    if not GetNumBuybackItems or not GetBuybackItemInfo then return end
    local count = ML.Public(GetNumBuybackItems())
    if type(count) ~= "number" then return end
    local current = {}
    for index = 1, count do
        local name, _, price, quantity = GetBuybackItemInfo(index)
        name, price, quantity = ML.Public(name), ML.Public(price), ML.Public(quantity)
        if type(name) ~= "string" or type(price) ~= "number" then return end
        local link = GetBuybackItemLink and ML.Public(GetBuybackItemLink(index))
        current[index] = { key = (link or name) .. ":" .. price .. ":" .. (quantity or 0), price = price }
    end
    return current
end

local function UpdateBuybacks(visit, batch)
    local current = ReadBuybacks()
    if not current then return end
    local old = visit.buybacks
    visit.buybacks = current
    if not old or #current < #old then return end
    -- New sales append to buyback, which drops the oldest entry when full.
    for overlap = #old, 0, -1 do
        local matches = true
        for i = 1, overlap do
            if old[#old - overlap + i].key ~= current[i].key then matches = false; break end
        end
        if matches then
            if overlap == 0 and #old > 0 then return end
            for i = overlap + 1, #current do batch.buybacks[#batch.buybacks + 1] = current[i].price end
            return
        end
    end
end

local function MerchantStock()
    if not C_Container or not C_Container.GetContainerItemInfo or not C_Container.GetContainerNumSlots
        or not ML.ScanCarriedBags then return end
    local snapshot = ML.ScanCarriedBags()
    if not snapshot then return end
    local stock = {}
    for _, item in ipairs(snapshot.groups[1].items) do
        local key = item.link or item.id
        stock[key] = (stock[key] or 0) + item.count
    end
    return stock
end

local function SalePrice(item)
    local itemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not itemInfo then return 0 end
    local price = ML.Public(select(11, itemInfo(item)))
    return type(price) == "number" and math.max(0, price) or 0
end

local function RemovedStockValue(before, after, clicked)
    if not before or not after then return 0, 0 end
    local total, confirmedClicks = 0, 0
    for item, count in pairs(before) do
        local removed = count - (after[item] or 0)
        if removed > 0 then
            total = total + SalePrice(item) * removed
            confirmedClicks = confirmedClicks + math.min(removed, clicked[item] or 0)
        end
    end
    return total, confirmedClicks
end

local function AttributeMerchantBatch(state, batch, buybackTotal, stockTotal, confirmedClicks)
    local incoming, earliest = 0, math.huge
    local credits = {}
    for _, credit in ipairs(state.credits) do
        if credit.merchantBatch == batch then
            incoming = incoming + credit.amount
            credits[#credits + 1] = credit
            earliest = math.min(earliest, credit.at)
        end
    end
    if incoming == 0 then return false end
    local exact = incoming == buybackTotal or incoming == stockTotal or incoming == batch.clickValue
    if not exact then
        if not batch.saleAt or earliest < batch.saleAt - 0.1 then return false end
        for _, receipt in ipairs(state.receipts) do
            if receipt.at >= batch.saleAt - 0.1 then return false end
        end

        -- A junk payout can exceed the visible buyback entries. When junk and
        -- individual sales overlap, account for the individual credits before it.
        local paymentsByPrice = {}
        for _, amount in ipairs(batch.buybacks) do
            paymentsByPrice[amount] = (paymentsByPrice[amount] or 0) + 1
        end
        for amount, count in pairs(batch.clickPrices) do
            paymentsByPrice[amount] = math.max(paymentsByPrice[amount] or 0, count)
        end
        local usedPrices, priceMatches, combinedClick = {}, 0, 0
        for _, credit in ipairs(credits) do
            local amount = credit.amount
            local used = usedPrices[amount] or 0
            if used < (paymentsByPrice[amount] or 0) then
                usedPrices[amount] = used + 1
                priceMatches = priceMatches + 1
            end
            if amount == batch.clickValue then combinedClick = 1 end
        end
        local covered = batch.bulkSales + math.max(math.min(priceMatches, batch.itemClicks), combinedClick, confirmedClicks)
        if #credits > covered then return false end
    end
    for i = #state.credits, 1, -1 do
        local credit = state.credits[i]
        if credit.merchantBatch == batch then
            CreditSource(state.session.goldSources, credit.place, { source = "vendor", amount = credit.amount })
            table.remove(state.credits, i)
        end
    end
    return true
end

SettleMerchant = function(visit)
    local batch = visit.batch
    if not batch then return end
    visit.batch = nil
    if closingMerchant == visit then closingMerchant = nil end
    if batch.timer then batch.timer:Cancel() end
    local stock = MerchantStock()
    local buybackTotal, stockTotal, confirmedClicks = 0, 0, 0
    for _, amount in ipairs(batch.buybacks) do buybackTotal = buybackTotal + amount end
    if batch.saleAt or buybackTotal > 0 then
        stockTotal, confirmedClicks = RemovedStockValue(visit.stock, stock, batch.clicked)
    end
    visit.stock = stock
    local state = pending and pending.session == ML.sessionReport and pending
    local refresh = state and Resolve(state, GetTime())
    if state and AttributeMerchantBatch(state, batch, buybackTotal, stockTotal, confirmedClicks) then
        refresh = true
    else
        for _, amount in ipairs(batch.buybacks) do Receipt("vendor", amount) end
    end
    if refresh then
        ML.RefreshSessionReport()
    end
end

QueueMerchantScan = function(visit, sale)
    local now = GetTime()
    local batch = visit.batch or {
        buybacks = {}, clicked = {}, clickPrices = {}, clickValue = 0, itemClicks = 0, bulkSales = 0, deadline = now + 1.4,
    }
    visit.batch = batch
    if sale then batch.saleAt = batch.saleAt or now end
    if batch.timer then batch.timer:Cancel() end
    -- Let the bag, buyback, and wallet updates for a rapid sale arrive before matching it.
    local wait = batch.saleAt and 0.6 or 0.35
    batch.timer = C_Timer.NewTimer(math.max(0.01, math.min(wait, batch.deadline - now)), function()
        batch.timer = nil
        if visit.batch == batch then SettleMerchant(visit) end
    end)
    return batch
end

local function MerchantSaleAttempt()
    return merchant and QueueMerchantScan(merchant, true)
end

local function SellAllJunk()
    local batch = MerchantSaleAttempt()
    if batch then batch.bulkSales = batch.bulkSales + 1 end
end

local function SellBagItem(bag, slot)
    local batch = MerchantSaleAttempt()
    if not batch then return end
    bag, slot = ML.Public(bag), ML.Public(slot)
    if type(bag) ~= "number" or type(slot) ~= "number" or not C_Container.GetContainerItemInfo then return end
    batch.itemClicks = batch.itemClicks + 1
    local item = ML.Public(C_Container.GetContainerItemInfo(bag, slot))
    if not item then return end
    local key = ML.Public(item.hyperlink) or ML.Public(item.itemID)
    local count = ML.Public(item.stackCount)
    if not key or type(count) ~= "number" or count <= 0 then return end
    batch.clicked[key] = (batch.clicked[key] or 0) + 1
    local price = SalePrice(key) * count
    if price > 0 then
        batch.clickValue = batch.clickValue + price
        batch.clickPrices[price] = (batch.clickPrices[price] or 0) + 1
    end
end

local mailOpen
local function CollectMail(index)
    if not mailOpen or type(ML.Public(index)) ~= "number" or not GetInboxHeaderInfo then return end
    local _, _, _, _, money = GetInboxHeaderInfo(index)
    local invoice = GetInboxInvoiceInfo and ML.Public(GetInboxInvoiceInfo(index))
    Receipt(invoice == "seller" and "auction" or "mail", money)
end
if hooksecurefunc then
    if C_Container and C_Container.UseContainerItem then hooksecurefunc(C_Container, "UseContainerItem", SellBagItem) end
    if C_MerchantFrame and C_MerchantFrame.SellAllJunkItems then hooksecurefunc(C_MerchantFrame, "SellAllJunkItems", SellAllJunk) end
    if PickupMerchantItem then hooksecurefunc("PickupMerchantItem", MerchantSaleAttempt) end
    if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", CollectMail) end
    if TakeInboxMoney then hooksecurefunc("TakeInboxMoney", CollectMail) end
end

local bankOpen, accountBalance
local function AccountMoney()
    local bankType = Enum and Enum.BankType and Enum.BankType.Account
    if not bankType or not C_Bank or not C_Bank.FetchDepositedMoney then return end
    if not C_Bank.CanViewBank or ML.Public(C_Bank.CanViewBank(bankType)) ~= true then return end
    if C_Bank.FetchBankLockedReason then
        local reason = C_Bank.FetchBankLockedReason(bankType)
        if (issecretvalue and issecretvalue(reason)) or reason ~= nil then return end
    end
    if C_Bank.DoesBankTypeSupportMoneyTransfer and ML.Public(C_Bank.DoesBankTypeSupportMoneyTransfer(bankType)) ~= true then return end
    local money = ML.Public(C_Bank.FetchDepositedMoney(bankType))
    if type(money) == "number" then return money end
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "CHAT_MSG_MONEY", "QUEST_TURNED_IN", "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED",
    "MAIL_SHOW", "MAIL_CLOSED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "ACCOUNT_MONEY", "BANK_TAB_SETTINGS_UPDATED",
    "BAG_UPDATE_DELAYED" }) do
    if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid(event) then events:RegisterEvent(event) end
end
events:SetScript("OnEvent", function(_, event, first, _, third)
    if event == "CHAT_MSG_MONEY" then LootMoney(first)
    elseif event == "QUEST_TURNED_IN" then Receipt("quest", third)
    elseif event == "MERCHANT_SHOW" then
        if merchant then SettleMerchant(merchant) end
        if closingMerchant then SettleMerchant(closingMerchant) end
        merchant = { buybacks = ReadBuybacks(), stock = MerchantStock() }
    elseif event == "MERCHANT_UPDATE" and merchant then
        UpdateBuybacks(merchant, QueueMerchantScan(merchant))
    elseif event == "BAG_UPDATE_DELAYED" and (merchant or closingMerchant) then
        QueueMerchantScan(merchant or closingMerchant)
    elseif event == "MERCHANT_CLOSED" and merchant then
        local visit = merchant
        merchant = nil
        if visit.batch then
            closingMerchant = visit
            QueueMerchantScan(visit)
        end
    elseif event == "MAIL_SHOW" then mailOpen = true
    elseif event == "MAIL_CLOSED" then mailOpen = nil
    elseif event == "BANKFRAME_OPENED" then bankOpen, accountBalance = true, AccountMoney()
    elseif event == "BANKFRAME_CLOSED" then bankOpen, accountBalance = nil, nil
    elseif bankOpen and event == "ACCOUNT_MONEY" then
        local money = AccountMoney()
        if money and accountBalance then Receipt("bank", accountBalance - money) end
        accountBalance = money
    elseif event == "BANK_TAB_SETTINGS_UPDATED" and bankOpen and accountBalance == nil then accountBalance = AccountMoney() end
end)
