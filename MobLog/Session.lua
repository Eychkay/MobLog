-- SPDX-License-Identifier: GPL-2.0-or-later
-- Copyright (C) 2026 MobLog contributors
local _, ML = ...
local Style = ML.JournalStyle
local report, currentPage, historyPage, overview, historyButton, reportTitle, scroll, content, totals
local moneyLabels = {}
local viewingHistory, savedSession
local sections = {}
local sectionGap = 9
local sequence=0
local moneyRefreshQueued
local reviewedHistory
local function Stamp() sequence=sequence+1; return time(),sequence end

function ML.StartSessionReport()
    ML.sessionReport = {
        started = time(), kills = {}, discoveries = {}, items = {}, ranks = {},
        killCount = 0, discoveryCount = 0, itemCount = 0, killTimes = {}, discoveryTimes = {},
        moneyIn = 0, moneyOut = 0, moneyPoints = {}, moneyTrackingVersion = 2,
        goldSources = {},
    }
    ML.GetSessionHistory()
end

local function ClientHistory()
    local client = ML.IsForever and "forever" or "retail"
    local archives = ML.db.sessionHistory
    return archives and archives[client], client
end

function ML.SessionDuration(session)
    return math.max(0, (session.ended or time()) - session.started)
end

local coinUnits = { { value = 10000, name = "Gold" }, { value = 100, name = "Silver" }, { value = 1, name = "Copper" } }

local function CoinIcon(coin, size)
    return ("|TInterface\\MoneyFrame\\UI-%sIcon:%d:%d:2:0|t"):format(coin.name, size, size)
end

function ML.SessionMoneyText(amount, signed, iconSize)
    local prefix = amount < 0 and "−" or (signed and amount > 0 and "+" or "")
    amount = math.abs(amount)
    iconSize = iconSize or 11
    local formatter = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
    local coins = formatter and formatter(amount, iconSize)
    if coins and coins ~= "" then return prefix .. coins end
    local parts = {}
    for _, coin in ipairs(coinUnits) do
        local count = math.floor(amount / coin.value)
        if count > 0 or (coin.value == 1 and #parts == 0) then
            parts[#parts + 1] = count .. CoinIcon(coin, iconSize)
        end
        amount = amount % coin.value
    end
    return prefix .. table.concat(parts, " ")
end

local function EstimateLegacyGold(session)
    local opening, samples = session.openingMoney, session.moneyPoints
    if not opening or opening <= 0 or type(samples) ~= "table" then return end
    local skipped, correction, count = {}, 0, 0
    for i = 2, #samples - 1 do
        local before, point, after = samples[i - 1], samples[i], samples[i + 1]
        if opening + point.net == 0 then
            local previous, recovered = opening + before.net, opening + after.net
            -- A short drop to zero followed by nearly the same balance is ambiguous in old logs.
            if previous > 0 and recovered > 0 and after.elapsed - point.elapsed <= 180
                and math.abs(previous - recovered) <= math.min(200, previous * 0.01) then
                skipped[i] = true
                correction = correction + math.min(previous, recovered)
                count = count + 1
            end
        end
    end
    if count == 0 or correction > math.min(session.moneyIn, session.moneyOut) then return end

    local points = {}
    for i, point in ipairs(samples) do
        if not skipped[i] then points[#points + 1] = point end
    end
    return { moneyIn = session.moneyIn - correction, moneyOut = session.moneyOut - correction, points = points, count = count }
end

function ML.GetSessionHistory()
    local history = ClientHistory()
    if not history then return {} end
    if reviewedHistory ~= history then
        reviewedHistory = history
        for _, session in ipairs(history) do
            if session.ended and not session.moneyTrackingVersion and not session.originalGold then
                local estimate = EstimateLegacyGold(session)
                if estimate then
                    session.originalGold = {
                        moneyIn = session.moneyIn, moneyOut = session.moneyOut,
                        points = session.moneyPoints, count = estimate.count,
                    }
                    session.moneyIn, session.moneyOut, session.moneyPoints = estimate.moneyIn, estimate.moneyOut, estimate.points
                end
            end
        end
    end
    return history
end

function ML.SessionGold(session)
    return session.moneyIn, session.moneyOut, session.moneyPoints, session.originalGold and session.originalGold.count
end

local function RecordMoney(session, money, locationReady)
    local first = session.lastMoney == nil
    local delta = money - (session.lastMoney or money)
    session.lastMoney = money
    if first then session.openingMoney = money end
    if not first and delta == 0 then return end
    session.moneyIn = session.moneyIn + math.max(delta, 0)
    session.moneyOut = session.moneyOut + math.max(-delta, 0)
    local place = delta ~= 0 and locationReady and ML.RecordSessionGoldLocation(session, delta)
    if delta > 0 then ML.SessionGoldCredit(session, delta, place) end
    local points = session.moneyPoints
    local last = points[#points]
    local elapsed = math.max(last and last.elapsed or 0, ML.SessionDuration(session))
    local net = session.moneyIn - session.moneyOut
    if #points > 1 and last.elapsed == elapsed then
        last.net = net
    else
        -- Keep the first point and newest samples. Totals retain every observed change.
        if #points == 120 then
            for i = 2, 60 do points[i] = points[i * 2 - 1] end
            points[61] = points[120]
            for i = 62, 120 do points[i] = nil end
        end
        points[#points + 1] = { elapsed = elapsed, net = net }
    end
    return true
end

local events = CreateFrame("Frame")
local worldReady, worldGeneration, pendingZero = false, 0
-- The first wallet sample after loading can include a change from the previous location.
local locationReady = false

local function CaptureMoney(session, confirmedZero)
    if not worldReady or not session.owner or not GetMoney then return end
    local money = ML.Public(GetMoney())
    if type(money) ~= "number" or money < 0 then locationReady = false; return end
    if money == 0 and session.lastMoney ~= 0 and not confirmedZero then
        if pendingZero then return end
        local token = {}
        pendingZero = token
        C_Timer.After(0.65, function()
            if pendingZero ~= token then return end
            pendingZero = nil
            if ML.sessionReport == session and not session.ended then CaptureMoney(session, true) end
        end)
        return
    end
    pendingZero = nil
    local changed = RecordMoney(session, money, locationReady)
    locationReady = true
    if changed and report and report:IsVisible() and not moneyRefreshQueued then
        moneyRefreshQueued = true
        C_Timer.After(0.25, function()
            moneyRefreshQueued = nil
            ML.RefreshSessionReport()
        end)
    end
end

for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD", "PLAYER_MONEY", "PLAYER_REGEN_ENABLED", "PLAYER_LOGOUT" }) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event)
    local session = ML.sessionReport
    if not session or session.ended then return end
    if event == "PLAYER_LEAVING_WORLD" or event == "PLAYER_ENTERING_WORLD" then
        worldReady, worldGeneration, pendingZero, locationReady = false, worldGeneration + 1, nil, false
    end
    if event == "PLAYER_LEAVING_WORLD" then return end
    if not session.owner and event ~= "PLAYER_LOGOUT" then
        local guid = ML.Public(UnitGUID("player"))
        if type(guid) == "string" then session.owner = guid end
    end
    if event == "PLAYER_ENTERING_WORLD" then
        local generation = worldGeneration
        C_Timer.After(0.35, function()
            if generation ~= worldGeneration or ML.sessionReport ~= session or session.ended then return end
            worldReady = true
            CaptureMoney(session)
        end)
        return
    end
    CaptureMoney(session)
    if event == "PLAYER_LOGOUT" then
        if not session.owner or (session.killCount == 0 and session.itemCount == 0 and session.discoveryCount == 0
            and #session.ranks == 0 and session.moneyIn == 0 and session.moneyOut == 0) then return end
        ML.FlushSessionGoldSources(session)
        session.ended = session.started + ML.SessionDuration(session)
        session.lastMoney = nil
        local history, client = ClientHistory()
        if not history then
            ML.db.sessionHistory = ML.db.sessionHistory or {}
            history = {}
            ML.db.sessionHistory[client] = history
        end
        history[#history + 1] = session
    end
end)

function ML.SessionDiscovery(id)
    local session = ML.sessionReport
    if session then
        if not session.discoveries[id] then session.discoveryCount = session.discoveryCount + 1 end
        session.discoveries[id] = true
        local stamp,order=Stamp(); session.discoveryTimes[id]={last=stamp,lastOrder=order}
    end
end

function ML.SessionKill(id)
    local session = ML.sessionReport
    if not session then return end
    session.kills[id] = (session.kills[id] or 0) + 1
    session.killCount = session.killCount + 1
    local stamp,order=Stamp(); session.killTimes[id]={last=stamp,lastOrder=order}
end

function ML.SessionLoot(id, item, quantity)
    local session = ML.sessionReport
    if not session then return end
    local entry = session.items[id] or {quantity = 0}
    entry.quantity = entry.quantity + quantity
    entry.last,entry.lastOrder=Stamp()
    entry.link, entry.name = item.link or entry.link, item.name or entry.name
    session.items[id] = entry
    session.itemCount = session.itemCount + quantity
end

function ML.SessionRank(mob, rank)
    local session = ML.sessionReport
    if session then
        local stamp,order=Stamp()
        session.ranks[#session.ranks+1]={id=mob.representativeID or mob.id,name=mob.name,rank=rank,last=stamp,lastOrder=order,count=rank.kills}
    end
end

local function MobName(id)
    local mob = ML.db.mobs[id]
    return mob and mob.name or ("NPC #" .. id)
end

local function FillSection(section, lines, empty)
    section.body:SetText(#lines > 0 and table.concat(lines, "\n") or empty)
    local height = section.body:GetStringHeight() + 52
    section:SetHeight(height)
    return height
end

function ML.RefreshSessionReport()
    if not report or not report:IsVisible() then return end
    if viewingHistory then
        historyPage:Refresh()
        return
    end
    local session = savedSession or ML.sessionReport
    if not session then return end
    local minutes = math.floor(ML.SessionDuration(session) / 60)
    local moneyIn, moneyOut, _, adjusted = ML.SessionGold(session)
    local net = moneyIn - moneyOut
    local start = date(savedSession and "%Y-%m-%d %H:%M" or "%H:%M", session.started)
    if savedSession then start = (ML.CharacterDisplayName(session.owner) or "Unknown character") .. " · " .. start end
    totals:SetText(string.format("%d recorded kills  ·  %d new NPC types  ·  %d observed items  ·  %d rank-ups\n%s  ·  %dh %02dm elapsed",
        session.killCount, session.discoveryCount, session.itemCount, #session.ranks, start, math.floor(minutes / 60), minutes % 60))
    moneyLabels[1]:SetText((adjusted and "Estimated in  " or "Money in  ") .. ML.SessionMoneyText(moneyIn))
    moneyLabels[2]:SetText((adjusted and "Estimated out  " or "Money out  ") .. ML.SessionMoneyText(moneyOut))
    moneyLabels[3]:SetText("Net  " .. ML.SessionMoneyText(net, true))
    moneyLabels[4]:SetText(session.openingMoney and ("Carried  " .. ML.SessionMoneyText(
        session.openingMoney + net)) or "")
    local mobSort,itemSort=ML.GetSortMode("sessionMobs"),ML.GetSortMode("sessionItems")
    local lines = {}
    local kills = {}
    for id,count in pairs(session.kills) do
        local stamp=session.killTimes[id] or {}
        kills[#kills+1]={id=id,name=MobName(id),count=count,last=stamp.last,lastOrder=stamp.lastOrder}
    end
    table.sort(kills,function(a,b) return ML.SortBefore(a,b,mobSort) end)
    for _, entry in ipairs(kills) do lines[#lines + 1] = MobName(entry.id) .. "  ×" .. entry.count end
    local killsHeight = FillSection(sections.kills, lines, "No kill records yet.")
    lines = {}
    local discoveries = {}
    for id in pairs(session.discoveries) do
        local stamp=session.discoveryTimes[id] or {}
        discoveries[#discoveries+1]={id=id,name=MobName(id),count=session.kills[id] or 0,last=stamp.last,lastOrder=stamp.lastOrder}
    end
    table.sort(discoveries,function(a,b) return ML.SortBefore(a,b,mobSort) end)
    for _,entry in ipairs(discoveries) do lines[#lines+1]=entry.name.."  \194\183  NPC #"..entry.id end
    local discoveriesHeight = FillSection(sections.discoveries, lines, "No new NPC types recorded yet.")
    lines = {}
    local items = {}
    for id,item in pairs(session.items) do items[#items+1]={id=id,item=item,name=item.name or ("Item #"..id),quantity=item.quantity,last=item.last,lastOrder=item.lastOrder} end
    table.sort(items,function(a,b) return ML.SortBefore(a,b,itemSort) end)
    for _, entry in ipairs(items) do
        local item = entry.item
        lines[#lines + 1] = (item.link or item.name or ("Item #" .. entry.id)) .. "  ×" .. item.quantity
    end
    local itemsHeight = FillSection(sections.items, lines, "No item drops observed yet.")
    lines = {}
    local ranks={}
    for _,entry in ipairs(session.ranks) do ranks[#ranks+1]=entry end
    table.sort(ranks,function(a,b) return ML.SortBefore(a,b,mobSort) end)
    for _, entry in ipairs(ranks) do lines[#lines + 1] = "|c" .. entry.rank.hex .. entry.rank.label .. "|r  ·  " .. MobName(entry.id) end
    local ranksHeight = FillSection(sections.ranks, lines, "No new ranks unlocked yet.")
    content:SetHeight(math.max(killsHeight + discoveriesHeight, itemsHeight + ranksHeight) + sectionGap)
    ML.SetViewScroll(scroll, scroll:GetVerticalScroll())
end

local function ShowSession(history, session)
    history = history == true
    viewingHistory, savedSession = history, session
    reportTitle:SetText(history and "Session history" or (session and "Recorded session" or "Your session"))
    overview.selectedMark:SetShown(not history and not session)
    historyButton.selectedMark:SetShown(history or session ~= nil)
    currentPage:SetShown(not history)
    historyPage:SetShown(history)
    ML.RefreshSessionReport()
end

function ML.BuildSessionReport(parent, ui)
    report = CreateFrame("Frame", nil, parent); report:SetAllPoints()
    currentPage = CreateFrame("Frame", nil, report); currentPage:SetAllPoints()
    reportTitle = ui.Text(report, 18, Style.gold)
    reportTitle:SetPoint("TOPLEFT", 28, -131)
    overview = ui.Button(report, "Current session", 116, function()
        ShowSession(false)
        ML.SetViewScroll(scroll, 0)
    end)
    overview:SetPoint("TOPLEFT", 195, -127)
    historyButton = ui.Button(report, "History", 102, function() ShowSession(true) end)
    historyButton:SetPoint("TOPLEFT", 319, -127)
    local function RefreshSort() scroll:SetVerticalScroll(0); ML.RefreshSessionReport() end
    local mobs=ML.BuildSortDropdown(currentPage,ui,"sessionMobs","mobs",430,-128,202,RefreshSort)
    mobs.prefix="Mobs: "; mobs:UpdateLabel()
    local items=ML.BuildSortDropdown(currentPage,ui,"sessionItems","items",648,-128,202,RefreshSort)
    items.prefix="Items: "; items:UpdateLabel()
    totals = ui.Text(currentPage, 13); totals:SetPoint("TOPLEFT", 28, -163); totals:SetSize(830, 40)
    for i, color in ipairs({ {0.57, 0.86, 0.66}, {1, 0.63, 0.51}, Style.gold, {0.92, 0.87, 0.76} }) do
        moneyLabels[i] = ui.Text(currentPage, 13, color)
        moneyLabels[i]:SetPoint("TOPLEFT", 28 + (i - 1) * 212, -210)
    end
    local panel = ui.Panel(currentPage); panel:SetPoint("TOPLEFT", 26, -235); panel:SetSize(846, 333)
    Style.Parchment(panel, 5)
    scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -14); scroll:SetSize(800, 303)
    content = CreateFrame("Frame", nil, scroll); content:SetSize(796, 1); scroll:SetScrollChild(content)
    local function Section(label)
        local card = ui.Panel(content)
        card:SetSize(392, 64)
        Style.Trim(card, 12)
        local strip = CreateFrame("Frame", nil, card)
        strip:SetPoint("TOPLEFT", 5, -5); strip:SetPoint("TOPRIGHT", -5, -5); strip:SetHeight(25)
        Style.Parchment(strip)
        local heading = Style.Ink(ui.Text(strip, 14))
        heading:SetPoint("LEFT", 7, 0); heading:SetText(label)
        card.body = ui.Text(card, 12)
        card.body:SetPoint("TOPLEFT", 12, -38); card.body:SetWidth(368); card.body:SetSpacing(3)
        return card
    end
    sections.kills = Section("Kills this session")
    sections.kills:SetPoint("TOPLEFT")
    sections.discoveries = Section("New discoveries")
    sections.discoveries:SetPoint("TOPLEFT", sections.kills, "BOTTOMLEFT", 0, -sectionGap)
    sections.items = Section("Observed loot")
    sections.items:SetPoint("TOPRIGHT")
    sections.ranks = Section("Ranks unlocked")
    sections.ranks:SetPoint("TOPLEFT", sections.items, "BOTTOMLEFT", 0, -sectionGap)
    historyPage = ML.BuildSessionHistory(report, ui, function(session)
        ShowSession(false, session.ended and session or nil)
        ML.SetViewScroll(scroll, 0)
    end)
    ML.BuildFooterNote(report,ui.Text,"Sessions are saved when you log out or reload.\nGold includes all recorded changes to carried money.",
        "A new session starts at login or UI reload. Money in and out can include transfers between characters and banks.\nLoot totals are observed quantities. Instances record creatures through loot.")
    report:SetScript("OnShow", ML.RefreshSessionReport)
    report:Hide()
    ShowSession(false)
    return report
end

function ML.GetSessionView()
    return {scroll=scroll:GetVerticalScroll(),mobSort=ML.GetSortMode("sessionMobs"),itemSort=ML.GetSortMode("sessionItems"),
        history=viewingHistory, session=savedSession}
end
function ML.RestoreSessionView(state)
    ML.db.sortModes=ML.db.sortModes or {}; ML.db.sortModes.sessionMobs=state.mobSort; ML.db.sortModes.sessionItems=state.itemSort
    ShowSession(state.history, state.session)
    ML.SetViewScroll(scroll,state.scroll)
end
