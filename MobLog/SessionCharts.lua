-- SPDX-License-Identifier: GPL-2.0-or-later
-- Copyright (C) 2026 MobLog contributors
local _, ML = ...
local Style = ML.JournalStyle
local pageSize = 12
local gain, spend, gold = {0.52, 0.86, 0.65}, {1, 0.62, 0.53}, {1, 0.79, 0.33}
local neutral = {0.92, 0.89, 0.84}
local goldSources = {
    { key = "world", label = "Open-world loot", color = {0.85, 0.69, 0.35} },
    { key = "dungeon", label = "Dungeon loot", color = {0.33, 0.67, 0.87} },
    { key = "raid", label = "Raid loot", color = {0.68, 0.53, 0.87} },
    { key = "instance", label = "Other instance loot", color = {0.29, 0.64, 0.66} },
    { key = "quest", label = "Quest rewards", color = gain },
    { key = "vendor", label = "Vendor sales", color = {0.91, 0.48, 0.30} },
    { key = "auction", label = "Auction sales", color = {0.87, 0.54, 0.70} },
    { key = "mail", label = "Other mail receipts", color = {0.60, 0.69, 0.40} },
    { key = "bank", label = "Account bank withdrawals", color = {0.46, 0.59, 0.79} },
    { key = "unknown", label = "Other", color = {0.56, 0.55, 0.53} },
}
local lootGroups = {
    world = {
        unknown = "Unknown zone", unknownColor = {0.64, 0.54, 0.35},
        colors = {
            {0.98, 0.87, 0.54}, {0.57, 0.76, 0.42}, {0.36, 0.76, 0.68}, {0.87, 0.55, 0.47},
            {0.74, 0.62, 0.85}, {0.82, 0.79, 0.52}, {0.48, 0.68, 0.88}, {0.84, 0.57, 0.72},
        },
    },
    dungeon = {
        unknown = "Unknown dungeon", unknownColor = {0.46, 0.55, 0.67},
        colors = {
            {0.55, 0.82, 0.98}, {0.68, 0.55, 0.88}, {0.44, 0.79, 0.79},
            {0.60, 0.67, 0.91}, {0.76, 0.60, 0.74}, {0.50, 0.68, 0.60},
        },
    },
}
local pieSlices = 120
local pieTexture = "Interface\\AddOns\\MobLog\\Media\\GoldPieSlice"
local metrics = {
    { key = "money", label = "Net gold" },
    { key = "killCount", label = "Recorded kills" },
    { key = "itemCount", label = "Observed loot quantity" },
    { key = "discoveryCount", label = "New discoveries" },
    { key = "ranks", label = "Ranks unlocked" },
}

local function Amount(amount)
    return ML.SessionMoneyText(amount, false, 10)
end

local function Clock(seconds)
    if seconds >= 3600 then return ("%dh %02dm"):format(math.floor(seconds / 3600), math.floor(seconds / 60) % 60) end
    return ("%dm %02ds"):format(math.floor(seconds / 60), seconds % 60)
end

local function Character(session)
    return ML.CharacterDisplayName(session.owner) or "Unknown character"
end

local function HideTip(owner)
    if GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
end

local function NetColor(amount)
    if amount > 0 then return gain end
    if amount < 0 then return spend end
    return neutral
end

local function TipValue(tooltip, label, value, color)
    tooltip:AddDoubleLine(label, value, neutral[1], neutral[2], neutral[3], unpack(color or neutral))
end

local function BalanceTip(tooltip, session)
    local moneyIn, moneyOut, _, adjusted = ML.SessionGold(session)
    local net = moneyIn - moneyOut
    TipValue(tooltip, adjusted and "Estimated in" or "Money in", ML.SessionMoneyText(moneyIn), gain)
    TipValue(tooltip, adjusted and "Estimated out" or "Money out", ML.SessionMoneyText(moneyOut), spend)
    TipValue(tooltip, "Net", ML.SessionMoneyText(net, true), NetColor(net))
    if adjusted then
        tooltip:AddLine(("%d unconfirmed zero balances excluded."):format(adjusted), 0.85, 0.78, 0.65)
    end
end

local function SessionTip(bar)
    local session = bar.session
    if not session then return end
    GameTooltip:SetOwner(bar, "ANCHOR_TOP")
    GameTooltip:AddLine(Character(session), 1, 0.82, 0.45)
    GameTooltip:AddLine((session.ended and date("%Y-%m-%d %H:%M", session.started) or "Current session")
        .. " · " .. Clock(ML.SessionDuration(session)))
    BalanceTip(GameTooltip, session)
    GameTooltip:AddDoubleLine("Kills / observed items", session.killCount .. " / " .. session.itemCount, 1, 1, 1, 1, 1, 1)
    GameTooltip:AddDoubleLine("Discoveries / ranks", session.discoveryCount .. " / " .. #session.ranks, 1, 1, 1, 1, 1, 1)
    GameTooltip:Show()
end

local function Box(parent, ui, top, height, title)
    local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    box:SetPoint("TOPLEFT", 0, top)
    box:SetSize(parent:GetWidth(), height)
    Style.Trim(box, 12, {0.13, 0.093, 0.066})
    box.title = ui.Text(box, 15, Style.gold)
    box.title:SetPoint("TOPLEFT", 15, -12)
    box.title:SetText(title)
    return box
end

local function CreatePlot(box, ui, top, height)
    local plot = CreateFrame("Frame", nil, box)
    plot.topOffset = top
    plot:SetPoint("TOPLEFT", box, "TOPLEFT", 70, top)
    plot:SetPoint("TOPRIGHT", box, "TOPRIGHT", -16, top)
    plot:SetHeight(height)
    local tint = plot:CreateTexture(nil, "BACKGROUND")
    tint:SetAllPoints()
    tint:SetColorTexture(0.055, 0.044, 0.033, 1)
    plot.grid, plot.axis = {}, {}
    for i = 1, 3 do
        local rule = plot:CreateTexture(nil, "BORDER")
        rule:SetColorTexture(0.70, 0.53, 0.33, 0.32)
        plot.grid[i] = rule
        plot.axis[i] = ui.Text(plot, 10)
        plot.axis[i]:SetJustifyH("RIGHT")
    end
    plot.left = ui.Text(plot, 10)
    plot.left:SetPoint("TOPLEFT", plot, "BOTTOMLEFT", 0, -6)
    plot.right = ui.Text(plot, 10)
    plot.right:SetPoint("TOPRIGHT", plot, "BOTTOMRIGHT", 0, -6)
    plot.right:SetJustifyH("RIGHT")
    plot.empty = ui.Text(plot, 13)
    plot.empty:SetPoint("CENTER")
    return plot
end

local function RoundRange(low, high)
    if low == high then return low, high + 1 end
    local span = high - low
    local magnitude = 10 ^ math.floor(math.log(span) / math.log(10))
    local step = math.max(1, magnitude / (span < 2 * magnitude and 5 or 2))
    return math.floor(low / step) * step, math.ceil(high / step) * step
end

local function Scale(plot, low, high, format, reference)
    if low == high then high = low + 1 end
    reference = reference or 0
    plot:SetPoint("TOPLEFT", plot:GetParent(), "TOPLEFT", format == Amount and 112 or 70, plot.topOffset)
    local height = plot:GetHeight()
    local function Y(value)
        return (value - low) / (high - low) * (height - 12) + 6
    end
    for i, value in ipairs({ low, reference, high }) do
        local y, rule, label = Y(value), plot.grid[i], plot.axis[i]
        rule:SetPoint("LEFT", plot, "BOTTOMLEFT", 0, y)
        rule:SetPoint("RIGHT", plot, "BOTTOMRIGHT", 0, y)
        rule:SetHeight(i == 2 and 1.5 or 1)
        label:SetPoint("RIGHT", plot, "BOTTOMLEFT", -6, y)
        label:SetText(format(value))
        local visible = i == 2 or math.abs(y - Y(reference)) >= 15
        rule:SetShown(visible)
        label:SetShown(visible)
    end
    return Y
end

local function MetricValue(session, metric)
    if metric == "money" then return session.moneyIn - session.moneyOut end
    return metric == "ranks" and #session.ranks or session[metric]
end

local function PeriodAt(periods, stamp)
    local low, high = 1, #periods
    while low < high do
        local mid = math.floor((low + high) / 2)
        if stamp < periods[mid].after then high = mid else low = mid + 1 end
    end
    return periods[low]
end

local function BuildOverview(sessions, metric)
    local trend = { periods = {}, moneyIn = 0, moneyOut = 0, total = 0, adjusted = false }
    if #sessions == 0 then return trend end

    local first, last = sessions[1].started, sessions[1].started
    for _, session in ipairs(sessions) do
        first = math.min(first, session.started)
        last = math.max(last, session.started)
    end

    local days = (last - first) / 86400
    local dayStep = days < 55 and 1 or 7
    local monthStep = days >= 365 and math.ceil(days / (28 * 54)) or 0
    trend.grouping = monthStep > 1 and ("Every %d months"):format(monthStep)
        or (monthStep == 1 and "By month" or (dayStep == 1 and "By day" or "By week"))
    local calendar = date("*t", first)
    local day = monthStep > 0 and 1 or calendar.day
    if monthStep == 0 and dayStep == 7 then day = day - (calendar.wday + 5) % 7 end
    local boundary = time({ year = calendar.year, month = calendar.month, day = day, hour = 0 })
    local periods = trend.periods
    while boundary <= last do
        calendar = date("*t", boundary)
        local after = time({ year = calendar.year, month = calendar.month + monthStep,
            day = calendar.day + (monthStep == 0 and dayStep or 0), hour = 0 })
        periods[#periods + 1] = { start = boundary, after = after, count = 0, value = 0, moneyIn = 0, moneyOut = 0 }
        boundary = after
    end

    for _, session in ipairs(sessions) do
        local period = PeriodAt(periods, session.started)
        period.count = period.count + 1
        period.value = period.value + MetricValue(session, metric)
        period.moneyIn = period.moneyIn + session.moneyIn
        period.moneyOut = period.moneyOut + session.moneyOut
        trend.moneyIn = trend.moneyIn + session.moneyIn
        trend.moneyOut = trend.moneyOut + session.moneyOut
        trend.adjusted = trend.adjusted or session.originalGold ~= nil
        if session.goldSources then
            trend.goldSources = trend.goldSources or {}
            for key, amount in pairs(session.goldSources) do
                trend.goldSources[key] = (trend.goldSources[key] or 0) + amount
            end
        end
    end
    trend.start, trend.after = periods[1].start, periods[#periods].after
    trend.points = { { elapsed = 0, net = 0 } }
    trend.low, trend.high = 0, 0
    for i, period in ipairs(periods) do
        trend.total = trend.total + period.value
        period.running = trend.total
        trend.low, trend.high = math.min(trend.low, trend.total), math.max(trend.high, trend.total)
        trend.points[i + 1] = { elapsed = (period.after - trend.start), net = trend.total }
    end
    return trend
end

local function DrawSessionBars(plot, bars, entries, selected, metric)
    local money = metric == "money"
    local low, high = 0, 0
    for _, session in ipairs(entries) do
        local value = MetricValue(session, metric)
        low, high = math.min(low, value), math.max(high, value)
    end
    if money then low, high = RoundRange(low, high) end
    local Y = Scale(plot, low, high, money and Amount or tostring)
    local zero = Y(0)
    local stride = plot:GetWidth() / math.max(1, #entries)
    for i, bar in ipairs(bars) do
        local session = entries[i]
        bar.session = session
        if session then
            bar:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", (i - 1) * stride, 0)
            bar:SetSize(stride, plot:GetHeight())
            bar.selected:SetShown(session == selected)
            local value = MetricValue(session, metric)
            local y = Y(value)
            bar.primary:SetPoint("BOTTOM", bar, "BOTTOM", 0, math.min(zero, y))
            bar.primary:SetSize(math.min(34, stride - 12), math.max(2, math.abs(y - zero)))
            bar.primary:SetColorTexture(unpack(money and NetColor(value) or gold))
            if GameTooltip:IsOwned(bar) then SessionTip(bar) end
        end
        bar:SetShown(session ~= nil)
    end
    plot.empty:SetShown(#entries == 0)
    plot.empty:SetText("No recorded sessions for this character.")
    plot.left:SetText(entries[1] and date("%d %b", entries[1].started) or "")
    local last = entries[#entries]
    plot.right:SetText(last and (last.ended and date("%d %b", last.started) or "Current session") or "")
end

local function DrawStepLine(plot, points, duration, opening, Y)
    local width = plot:GetWidth()
    local segments, used = plot.segments, 0
    local function DrawSegment(x, y, w, h)
        if w <= 0 or h <= 0 then return end
        used = used + 1
        local segment = segments[used]
        if not segment then
            segment = plot:CreateTexture(nil, "ARTWORK")
            segment:SetColorTexture(unpack(gold))
            segments[used] = segment
        end
        segment:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", x, y)
        segment:SetSize(w, h)
        segment:Show()
    end
    local endTime = math.max(1, duration)
    if #points > 1 then
        local previousX, previousY = 0, Y(opening)
        for _, point in ipairs(points) do
            local x, y = math.min(width - 2, point.elapsed / endTime * width), Y(opening + point.net)
            DrawSegment(previousX, previousY, x - previousX, 2)
            DrawSegment(x, math.min(previousY, y), 2, math.abs(y - previousY))
            previousX, previousY = x, y
        end
        DrawSegment(previousX, previousY, width - previousX, 2)
    end
    for i = used + 1, #segments do segments[i]:Hide() end
end

local function DrawTimeline(plot, session, points)
    plot.session = session
    plot.points = points
    local duration = session and ML.SessionDuration(session) or 0
    plot.duration = duration
    local opening = session and session.openingMoney or 0
    local low, high = opening, opening
    for _, point in ipairs(points) do
        local balance = opening + point.net
        low, high = math.min(low, balance), math.max(high, balance)
    end

    plot.hasBalanceChanges = #points > 1 and low ~= high
    plot.empty:SetShown(not plot.hasBalanceChanges)
    if not plot.hasBalanceChanges then
        for i, rule in ipairs(plot.grid) do
            rule:Hide()
            plot.axis[i]:Hide()
        end
        for _, segment in ipairs(plot.segments) do segment:Hide() end
        plot.left:SetText("")
        plot.right:SetText("")
        local message = "Select a session above."
        if session then
            message = session.moneyIn + session.moneyOut > 0 and "No balance changes in the recorded samples."
                or "No money changes recorded in this session."
        end
        plot.empty:SetText(message)
        HideTip(plot)
        return
    end

    low, high = RoundRange(low, high)
    local Y = Scale(plot, low, high, Amount, math.floor((low + high) / 2))
    DrawStepLine(plot, points, duration, opening, Y)
    plot.left:SetText(Clock(0))
    plot.right:SetText(Clock(duration))
end

local function DrawOverview(box, trend, metric, label)
    local plot = box.plot
    plot.trend, plot.metric, plot.metricLabel = trend, metric, label
    local hasSessions = trend.start ~= nil
    local money = metric == "money"
    local low, high = RoundRange(trend.low or 0, trend.high or 0)
    local Y = Scale(plot, low, high, money and Amount or tostring)
    DrawStepLine(plot, trend.points or {}, hasSessions and trend.after - trend.start or 0, 0, Y)
    box.title:SetText(money and "Cumulative net gold" or (label .. " over time"))
    box.grouping:SetText(trend.grouping or "")
    box.totals:SetShown(hasSessions)
    box.inflow:SetShown(hasSessions and money)
    box.outflow:SetShown(hasSessions and money)
    box.totals:SetTextColor(unpack(money and NetColor(trend.total) or gold))
    box.totals:SetText(money and ("Net  " .. ML.SessionMoneyText(trend.total, true)) or ("Total  " .. trend.total))
    box.inflow:SetText((trend.adjusted and "Estimated in  " or "Money in  ") .. ML.SessionMoneyText(trend.moneyIn))
    box.outflow:SetText((trend.adjusted and "Estimated out  " or "Money out  ") .. ML.SessionMoneyText(trend.moneyOut))
    plot.empty:SetShown(not hasSessions)
    plot.empty:SetText("No recorded sessions for this character.")
    plot.left:SetText(hasSessions and date("%d %b %Y", trend.start) or "")
    plot.right:SetText(hasSessions and date("%d %b %Y", trend.after - 1) or "")
    for i, tick in ipairs(plot.dateTicks) do
        tick:SetShown(#trend.periods >= 5)
        if #trend.periods >= 5 then
            tick:SetPoint("TOP", plot, "BOTTOMLEFT", i * plot:GetWidth() / 4, -6)
            tick:SetText(date("%d %b", trend.start + i * (trend.after - trend.start) / 4))
        end
    end
end

local function SetOverviewTooltip(plot, scroll)
    local hover = plot:CreateTexture(nil, "BORDER", nil, 1)
    hover:SetColorTexture(0.94, 0.77, 0.45, 0.12)
    hover:Hide()
    plot:EnableMouse(true)
    local previous
    local function Clear(self)
        previous = nil
        hover:Hide()
        HideTip(self)
    end
    plot:SetScript("OnLeave", Clear)
    plot:SetScript("OnHide", Clear)
    plot:SetScript("OnUpdate", function(self)
        local trend = self.trend
        if not trend or not trend.start or not self:IsMouseOver() or not scroll:IsMouseOver() then
            if previous then Clear(self) end
            return
        end
        local x = GetCursorPosition() / self:GetEffectiveScale() - self:GetLeft()
        local width, span = self:GetWidth(), trend.after - trend.start
        local stamp = trend.start + math.min(span - 1, math.max(0, x / width * span))
        local period = PeriodAt(trend.periods, stamp)
        if period == previous and GameTooltip:IsOwned(self) then return end
        previous = period
        hover:SetPoint("TOPLEFT", self, "TOPLEFT", width * (period.start - trend.start) / span, 0)
        hover:SetPoint("BOTTOMRIGHT", self, "BOTTOMLEFT", width * (period.after - trend.start) / span, 0)
        hover:Show()
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        local startDate, endDate = date("%d %b %Y", period.start), date("%d %b %Y", period.after - 1)
        GameTooltip:AddLine(startDate == endDate and startDate or (startDate .. " – " .. endDate), unpack(gold))
        TipValue(GameTooltip, "Sessions started", tostring(period.count))
        if self.metric == "money" then
            TipValue(GameTooltip, "Money in", ML.SessionMoneyText(period.moneyIn), gain)
            TipValue(GameTooltip, "Money out", ML.SessionMoneyText(period.moneyOut), spend)
            TipValue(GameTooltip, "Net this period", ML.SessionMoneyText(period.value, true), NetColor(period.value))
            TipValue(GameTooltip, "Cumulative net", ML.SessionMoneyText(period.running, true), NetColor(period.running))
        else
            TipValue(GameTooltip, self.metricLabel, tostring(period.value))
            TipValue(GameTooltip, "Cumulative total", tostring(period.running), gold)
        end
        GameTooltip:Show()
    end)
end

local function CollectLocations(sessions)
    local byKey, rows = {}, {}
    local knownIn, knownOut = 0, 0
    for _, session in ipairs(sessions) do
        for key, place in pairs(session.goldLocations or {}) do
            local row = byKey[key]
            if not row then
                row = { key = key, name = place.name, kind = place.kind, moneyIn = 0, moneyOut = 0, sources = {} }
                byKey[key] = row
                rows[#rows + 1] = row
            end
            row.moneyIn = row.moneyIn + place.moneyIn
            row.moneyOut = row.moneyOut + place.moneyOut
            knownIn = knownIn + place.moneyIn
            knownOut = knownOut + place.moneyOut
            for source, amount in pairs(place.sources or {}) do
                row.sources[source] = (row.sources[source] or 0) + amount
            end
        end
    end
    return rows, knownIn, knownOut
end

local function SourceLocations(locations, source, total, group)
    local entries, assigned = {}, 0
    for _, place in ipairs(locations) do
        local amount = place.sources[source] or 0
        if place.kind == source and amount > 0 then
            entries[#entries + 1] = { key = place.key, label = place.name, amount = amount, child = true }
            assigned = assigned + amount
        end
    end
    table.sort(entries, function(a, b)
        if a.amount ~= b.amount then return a.amount > b.amount end
        if a.label ~= b.label then return a.label < b.label end
        return a.key < b.key
    end)
    for i, entry in ipairs(entries) do entry.color = group.colors[(i - 1) % #group.colors + 1] end
    if assigned < total then
        entries[#entries + 1] = { label = group.unknown, amount = total - assigned, color = group.unknownColor, child = true }
    end
    return entries
end

local function BuildSourceBreakdown(session, matching, total, expandedSources)
    local legend, wedges, assigned = {}, {}, 0
    if total <= 0 then return legend, wedges end
    local sources = session and session.goldSources
    local locations
    for _, definition in ipairs(goldSources) do
        local amount = definition.key == "unknown" and total - assigned or (sources and sources[definition.key] or 0)
        if amount > 0 then
            local key = definition.key
            local group = lootGroups[key]
            local row = { key = key, label = definition.label, color = definition.color, amount = amount, total = total }
            row.expandable = group ~= nil
            row.expanded = row.expandable and expandedSources[key]
            legend[#legend + 1] = row
            assigned = assigned + amount
            if row.expanded then
                locations = locations or CollectLocations(matching)
                for _, entry in ipairs(SourceLocations(locations, key, amount, group)) do
                    entry.total = total
                    legend[#legend + 1] = entry
                    wedges[#wedges + 1] = entry
                end
            else
                wedges[#wedges + 1] = row
            end
        end
    end
    return legend, wedges
end

local function CreateGoldPie(box, ui, width, toggleSource)
    local pie = CreateFrame("Frame", nil, box)
    pie:SetSize(174, 174)
    pie:SetPoint("TOPLEFT", 50, -49)
    box.pie, box.slices = pie, {}

    box.total = ui.Text(box, 11)
    box.total:SetPoint("TOPLEFT", 15, -33)
    box.empty = ui.Text(box, 13)
    box.empty:SetPoint("CENTER", 0, -6)
    box.note = ui.Text(box, 10)
    box.note:SetPoint("BOTTOMLEFT", 15, 11)
    box.legend = Style.ScrollRows(box, width - 318, 178, 18, function(content, rowWidth, height)
        local row = CreateFrame("Button", nil, content)
        row:SetSize(rowWidth, height)
        row.swatch = row:CreateTexture(nil, "ARTWORK")
        row.swatch:SetSize(8, 8)
        row.toggle = ui.Text(row, 12, Style.gold)
        row.toggle:SetWidth(14)
        row.toggle:SetJustifyH("CENTER")
        row.label = ui.Text(row, 11)
        row.label:SetWidth(rowWidth - 210)
        row.label:SetWordWrap(false)
        row.share = ui.Text(row, 11)
        row.share:SetPoint("RIGHT", -20, 0)
        row.amount = ui.Text(row, 11)
        row.amount:SetPoint("RIGHT", -84, 0)
        row:SetScript("OnClick", function(self)
            if self.entry and self.entry.expandable then toggleSource(self.entry.key) end
        end)
        return row
    end, function(row, entry)
        row:EnableMouse(entry.expandable == true)
        row.toggle:SetShown(entry.expandable == true)
        row.toggle:SetText(entry.expanded and "−" or "+")
        row.swatch:SetShown(not entry.expanded)
        row.swatch:SetPoint("LEFT", entry.child and 15 or 0, 0)
        row.swatch:SetColorTexture(unpack(entry.color))
        local labelInset = entry.child and 31 or 16
        row.label:SetPoint("LEFT", labelInset, 0)
        row.label:SetText(entry.label)
        if entry.expandable then
            local labelWidth = math.min(row.label:GetStringWidth(), row.label:GetWidth())
            row.toggle:SetPoint("LEFT", row, "LEFT", labelInset + labelWidth + 4, 0)
        end
        row.amount:SetText(ML.SessionMoneyText(entry.amount))
        local percent = 100 * entry.amount / entry.total
        row.share:SetText(percent < 0.1 and "<0.1%" or ("%.1f%%"):format(percent))
    end)
    box.legend:SetPoint("TOPLEFT", 285, -51)
    box.legend:EnableMouseWheel(true)
end

local function DrawGoldPie(box, session, total, emptyMessage, matching, expandedSources, scope)
    local legend, wedges = BuildSourceBreakdown(session, matching, total, expandedSources)
    if box.scope ~= scope then ML.SetViewScroll(box.legend, 0) end
    box.scope = scope
    box.legend:SetShown(#legend > 0)
    box.legend:Fill(legend)
    local used, assigned = 0, 0
    for index, wedge in ipairs(wedges) do
        assigned = assigned + wedge.amount
        local last = math.floor(assigned / total * pieSlices + 0.5)
        if #wedges <= pieSlices then
            -- Keep small sources visible and leave one slice for each remaining source.
            last = math.max(used + 1, math.min(last, pieSlices - (#wedges - index)))
        end
        for i = used + 1, last do
            local slice = box.slices[i]
            if not slice then
                slice = box.pie:CreateTexture(nil, "ARTWORK")
                slice:SetAllPoints()
                slice:SetTexture(pieTexture)
                slice:SetRotation(math.pi * (0.5 - (i - 1) * 2 / pieSlices))
                box.slices[i] = slice
            end
            slice:SetVertexColor(unpack(wedge.color))
            slice:Show()
        end
        used = last
    end
    for i = used + 1, #box.slices do box.slices[i]:Hide() end
    box.total:SetText(total > 0 and ("Recorded inflow  " .. ML.SessionMoneyText(total)) or "")
    box.empty:SetText(emptyMessage or (session and "No gold inflow recorded in this session." or "Select a session above."))
    box.empty:SetShown(total == 0)
    box.note:SetText(session and session.goldSources and "Bank and mail can include transfers. Shares are based on recorded money in."
        or "Source data was unavailable for this recording.")
    box.note:SetShown(total > 0)
end

local locationKinds = { world = "Open world", dungeon = "Dungeon", raid = "Raid", instance = "Other instance" }

local function BuildLocationRows(sessions, moneyIn, moneyOut)
    local rows, knownIn, knownOut = CollectLocations(sessions)
    table.sort(rows, function(a, b)
        local flowA, flowB = a.moneyIn + a.moneyOut, b.moneyIn + b.moneyOut
        if flowA ~= flowB then return flowA > flowB end
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
    local unknownIn = math.max(0, moneyIn - knownIn)
    local unknownOut = math.max(0, moneyOut - knownOut)
    if unknownIn > 0 or unknownOut > 0 then
        rows[#rows + 1] = { name = "Unknown location", moneyIn = unknownIn, moneyOut = unknownOut }
    end
    return rows
end

local function LocationTip(row)
    local place = row.entry
    if not place then return end
    GameTooltip:SetOwner(row, "ANCHOR_TOP")
    GameTooltip:AddLine(place.name, unpack(gold))
    if place.kind then
        GameTooltip:AddLine(locationKinds[place.kind], unpack(neutral))
        local remaining = place.moneyIn
        for _, source in ipairs(goldSources) do
            local amount = place.sources[source.key]
            if amount and amount > 0 then
                TipValue(GameTooltip, source.label, ML.SessionMoneyText(amount), source.color)
                remaining = remaining - amount
            end
        end
        if remaining > 0 then TipValue(GameTooltip, "Other inflow", ML.SessionMoneyText(remaining)) end
    else
        GameTooltip:AddLine("No location was recorded for these money changes.", unpack(neutral))
    end
    if place.moneyOut > 0 then TipValue(GameTooltip, "Money out", ML.SessionMoneyText(place.moneyOut), spend) end
    GameTooltip:Show()
end

local function CreateLocations(parent, ui, width)
    local view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints()

    local function Columns(row, rowWidth, color)
        local name = ui.Text(row, 11, color)
        name:SetPoint("LEFT", 10, 0)
        name:SetWidth(rowWidth * 0.4)
        name:SetWordWrap(false)
        local cells = { name }
        for _, right in ipairs({ 0.62, 0.80, 0.98 }) do
            local field = ui.Text(row, 11, color)
            field:SetPoint("RIGHT", row, "LEFT", rowWidth * right, 0)
            cells[#cells + 1] = field
        end
        return cells
    end

    local header = CreateFrame("Frame", nil, view)
    header:SetPoint("TOPLEFT", 15, -42)
    header:SetSize(width - 3, 18)
    local headings = Columns(header, width - 3, Style.gold)
    for i, label in ipairs({ "Location", "Money in", "Money out", "Net" }) do headings[i]:SetText(label) end

    local list = Style.ScrollRows(view, width, 154, 26, function(content, rowWidth, height)
        local row = CreateFrame("Button", nil, content, "BackdropTemplate")
        row:SetSize(rowWidth, height)
        Style.Trim(row, 7)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row:GetHighlightTexture():SetAlpha(0.18)
        row.cells = Columns(row, rowWidth, neutral)
        row.cells[2]:SetTextColor(unpack(gain))
        row.cells[3]:SetTextColor(unpack(spend))
        row:SetScript("OnEnter", LocationTip)
        row:SetScript("OnLeave", HideTip)
        row:SetScript("OnHide", HideTip)
        return row
    end, function(row, place)
        local cells = row.cells
        local net = place.moneyIn - place.moneyOut
        cells[1]:SetText(place.name)
        cells[2]:SetText(ML.SessionMoneyText(place.moneyIn))
        cells[3]:SetText(ML.SessionMoneyText(place.moneyOut))
        cells[4]:SetText(ML.SessionMoneyText(net, true))
        cells[4]:SetTextColor(unpack(NetColor(net)))
    end)
    list:SetPoint("TOPLEFT", 15, -64)
    local empty = ui.Text(view, 13)
    empty:SetPoint("CENTER", 0, -6)
    empty:SetText("No recorded gold movements.")
    local note = ui.Text(view, 10)
    note:SetPoint("BOTTOMLEFT", 15, 11)
    note:SetText("Location when your money changed. Hover an entry to see its gold sources.")

    local scope
    function view:Fill(rows, selection)
        if selection ~= scope then ML.SetViewScroll(list, 0) end
        scope = selection
        list:Fill(rows)
        header:SetShown(#rows > 0)
        note:SetShown(#rows > 0)
        empty:SetShown(#rows == 0)
    end
    return view
end

function ML.BuildSessionHistory(parent, ui, openDetails)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints()
    local owner, metric, index = "all", "money", 1
    local selected, pageCount
    local showOverview, showLocations = false, false
    local expandedSources = { world = true, dungeon = true }
    local scroll
    local function ShowOverview(enabled)
        if showOverview == enabled then return end
        showOverview = enabled
        frame:Refresh()
        ML.SetViewScroll(scroll, 0)
    end
    local perSessionButton = ui.Button(frame, "Per session", 108, function() ShowOverview(false) end)
    perSessionButton:SetPoint("TOPRIGHT", -142, -127)
    local allSessionsButton = ui.Button(frame, "All sessions", 108, function() ShowOverview(true) end)
    allSessionsButton:SetPoint("TOPRIGHT", -26, -127)

    local function Owners()
        local choices, seen = {}, {}
        local function Add(session)
            if session and session.owner and not seen[session.owner] then
                seen[session.owner] = true
                choices[#choices + 1] = { key = session.owner, label = Character(session) }
            end
        end
        for _, session in ipairs(ML.GetSessionHistory()) do Add(session) end
        Add(ML.sessionReport)
        table.sort(choices, function(a, b) return a.label < b.label end)
        table.insert(choices, 1, { key = "all", label = "All characters" })
        return choices
    end
    local filter = ML.CreateDropdown(frame, 236, Owners, function() return owner end, function(key)
        owner, index, selected = key, 1, nil
        frame:Refresh()
    end)
    filter:SetPoint("TOPLEFT", 26, -165)
    local metricFilter = ML.CreateDropdown(frame, 212, metrics, function() return metric end, function(key)
        metric = key
        frame:Refresh()
    end)
    metricFilter:SetPoint("TOPLEFT", 276, -165)
    local older = ui.Button(frame, "< Older", 84, function()
        index, selected = index + 1, nil
        frame:Refresh()
    end)
    older:SetPoint("TOPRIGHT", -116, -164)
    local newer = ui.Button(frame, "Newer >", 84, function()
        index, selected = index - 1, nil
        frame:Refresh()
    end)
    newer:SetPoint("TOPRIGHT", -26, -164)
    local pageText = ui.Text(frame, 11)
    pageText:SetPoint("RIGHT", older, "LEFT", -12, 0)

    scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 26, -202)
    scroll:SetSize(827, 384)
    scroll:EnableMouseWheel(true)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(825, 627)
    scroll:SetScrollChild(content)
    local summary = Box(content, ui, 0, 180, "Compare sessions")
    local historyPlot = CreatePlot(summary, ui, -39, 114)
    local single = CreateFrame("Frame", nil, summary)
    single:SetAllPoints()
    local singleLabel = ui.Text(single, 12)
    singleLabel:SetPoint("TOPLEFT", 15, -40)
    local cards = {}
    for i, label in ipairs({ "Net gold", "Money in", "Money out" }) do
        local card = CreateFrame("Frame", nil, single, "BackdropTemplate")
        local width = (summary:GetWidth() - 48) / 3
        card:SetPoint("TOPLEFT", 15 + (i - 1) * (width + 9), -69)
        card:SetSize(width, 88)
        Style.Trim(card, 11)
        local heading = ui.Text(card, 12)
        heading:SetPoint("TOPLEFT", 14, -12)
        heading:SetText(label)
        local amount = ui.Text(card, 23)
        amount:SetPoint("TOPLEFT", 14, -36)
        card:EnableMouse(true)
        card:SetScript("OnEnter", function(self)
            if not selected then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(Character(selected), 1, 0.82, 0.45)
            BalanceTip(GameTooltip, selected)
            GameTooltip:Show()
        end)
        card:SetScript("OnLeave", HideTip)
        card:SetScript("OnHide", HideTip)
        cards[i] = { heading = heading, amount = amount }
    end
    cards[2].amount:SetTextColor(unpack(gain))
    cards[3].amount:SetTextColor(unpack(spend))
    local bars = {}
    for i = 1, pageSize do
        local bar = CreateFrame("Button", nil, historyPlot)
        bars[i] = bar
        bar.selected = bar:CreateTexture(nil, "BACKGROUND")
        bar.selected:SetPoint("BOTTOMLEFT", 5, 0)
        bar.selected:SetPoint("BOTTOMRIGHT", -5, 0)
        bar.selected:SetHeight(2)
        bar.selected:SetColorTexture(unpack(gold))
        bar.primary = bar:CreateTexture(nil, "ARTWORK")
        bar:SetScript("OnEnter", SessionTip)
        bar:SetScript("OnLeave", HideTip)
        bar:SetScript("OnHide", HideTip)
        bar:SetScript("OnClick", function(self)
            selected = self.session
            frame:Refresh()
        end)
    end

    local detail = Box(content, ui, -189, 177, "Carried gold over time")
    local detailLabel = ui.Text(detail, 11)
    detailLabel:SetPoint("TOPLEFT", 15, -37)
    local open = ui.Button(detail, "View session", 115, function() if selected then openDetails(selected) end end)
    open:SetPoint("TOPRIGHT", -14, -8)
    local showSources = ui.Button(detail, "Gold breakdown", 115, function()
        ML.SetViewScroll(scroll, scroll:GetVerticalScrollRange())
    end)
    showSources:SetPoint("RIGHT", open, "LEFT", -7, 0)
    local olderRecording = ui.Text(detail, 10, Style.gold)
    olderRecording:SetPoint("TOPRIGHT", -15, -43)
    olderRecording:SetText("Earlier tracking version")
    local timeline = CreatePlot(detail, ui, -58, 92)
    timeline.segments = {}
    timeline:EnableMouse(true)
    timeline:SetScript("OnLeave", HideTip)
    timeline:SetScript("OnHide", HideTip)
    local hoveredTime, hoveredSession
    timeline:SetScript("OnUpdate", function(self)
        local session = self.session
        if not self.hasBalanceChanges or not self:IsMouseOver() or not scroll:IsMouseOver() then
            hoveredTime, hoveredSession = nil, nil
            return
        end
        local x = GetCursorPosition() / self:GetEffectiveScale() - self:GetLeft()
        local elapsed = math.max(0, math.min(self.duration, math.floor(x / self:GetWidth() * self.duration)))
        if hoveredTime == elapsed and hoveredSession == session and GameTooltip:IsOwned(self) then return end
        hoveredTime, hoveredSession = elapsed, session
        local net = 0
        for _, point in ipairs(self.points) do
            if point.elapsed > elapsed then break end
            net = point.net
        end
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:AddLine(Clock(elapsed) .. " into the session", 1, 0.82, 0.45)
        TipValue(GameTooltip, "Carried", ML.SessionMoneyText((session.openingMoney or 0) + net), gold)
        TipValue(GameTooltip, "Net", ML.SessionMoneyText(net, true), NetColor(net))
        GameTooltip:Show()
    end)

    local breakdown = Box(content, ui, -375, 248, "Gold sources")
    local sources = CreateFrame("Frame", nil, breakdown)
    sources:SetAllPoints()
    CreateGoldPie(sources, ui, breakdown:GetWidth(), function(key)
        expandedSources[key] = not expandedSources[key]
        frame:Refresh()
    end)
    local locations = CreateLocations(breakdown, ui, breakdown:GetWidth() - 50)
    locations:Hide()
    local bySource = ui.Button(breakdown, "By source", 89, function()
        showLocations = false
        frame:Refresh()
    end)
    bySource:SetPoint("TOPRIGHT", -123, -9)
    local byLocation = ui.Button(breakdown, "By location", 101, function()
        showLocations = true
        frame:Refresh()
    end)
    byLocation:SetPoint("TOPRIGHT", -15, -9)

    local function RefreshBreakdown(session, matching, moneyIn, moneyOut, scope, emptyMessage)
        breakdown.title:SetText(showLocations and "Gold by location" or "Gold sources")
        bySource.selectedMark:SetShown(not showLocations)
        byLocation.selectedMark:SetShown(showLocations)
        sources:SetShown(not showLocations)
        locations:SetShown(showLocations)
        if showLocations then
            locations:Fill(BuildLocationRows(matching, moneyIn, moneyOut), scope)
        else
            DrawGoldPie(sources, session, moneyIn, emptyMessage, matching, expandedSources, scope)
        end
    end

    local overviewBox = Box(content, ui, 0, 298, "Cumulative net gold")
    overviewBox.grouping = ui.Text(overviewBox, 11)
    overviewBox.grouping:SetPoint("TOPRIGHT", -16, -15)
    overviewBox.totals = ui.Text(overviewBox, 14, Style.gold)
    overviewBox.totals:SetPoint("TOPLEFT", 15, -42)
    overviewBox.outflow = ui.Text(overviewBox, 11, spend)
    overviewBox.outflow:SetPoint("TOPRIGHT", -16, -45)
    overviewBox.inflow = ui.Text(overviewBox, 11, gain)
    overviewBox.inflow:SetPoint("RIGHT", overviewBox.outflow, "LEFT", -20, 0)
    overviewBox.plot = CreatePlot(overviewBox, ui, -78, 184)
    overviewBox.plot.segments = {}
    overviewBox.plot.dateTicks = {}
    for i = 1, 3 do
        local tick = ui.Text(overviewBox.plot, 10)
        overviewBox.plot.dateTicks[i] = tick
    end
    SetOverviewTooltip(overviewBox.plot, scroll)
    overviewBox:Hide()

    function frame:Refresh()
        local sessions = {}
        for _, record in ipairs(ML.GetSessionHistory()) do
            if owner == "all" or record.owner == owner then sessions[#sessions + 1] = record end
        end
        local active = ML.sessionReport
        if active and active.owner and not active.ended and (owner == "all" or active.owner == owner) then
            sessions[#sessions + 1] = active
        end

        filter:OverrideText(owner == "all" and "All characters" or (ML.CharacterDisplayName(owner) or "Unknown character"))
        local label
        for _, choice in ipairs(metrics) do
            if choice.key == metric then label = choice.label; break end
        end
        metricFilter:OverrideText(label)
        perSessionButton.selectedMark:SetShown(not showOverview)
        allSessionsButton.selectedMark:SetShown(showOverview)
        summary:SetShown(not showOverview)
        detail:SetShown(not showOverview)
        overviewBox:SetShown(showOverview)
        content:SetHeight(showOverview and 559 or 627)
        breakdown:SetPoint("TOPLEFT", 0, showOverview and -307 or -375)

        local sessionCount = #sessions == 1 and "1 session" or ("%d sessions"):format(#sessions)
        pageText:ClearAllPoints()
        if showOverview then
            older:Hide()
            newer:Hide()
            pageText:SetPoint("TOPRIGHT", -30, -172)
            pageText:SetText(sessionCount)
            metricFilter:SetEnabled(#sessions > 0)
            local trend = BuildOverview(sessions, metric)
            DrawOverview(overviewBox, trend, metric, label)
            local empty = #sessions == 0 and "No recorded sessions for this character."
                or "No gold inflow recorded in these sessions."
            RefreshBreakdown(trend, sessions, trend.moneyIn, trend.moneyOut, owner, empty)
            return
        end

        pageCount = math.max(1, math.ceil(#sessions / pageSize))
        index = math.max(1, math.min(index, pageCount))
        local last = #sessions - (index - 1) * pageSize
        local entries, selectedOnPage = {}, false
        for i = math.max(1, last - pageSize + 1), last do
            local record = sessions[i]
            entries[#entries + 1] = record
            if record == selected then selectedOnPage = true end
        end
        if not selectedOnPage then selected = entries[#entries] end
        local oneSession = #sessions == 1
        metricFilter:SetEnabled(#sessions > 1)
        older:SetShown(pageCount > 1)
        newer:SetShown(pageCount > 1)
        older:SetEnabled(index < pageCount)
        newer:SetEnabled(index > 1)
        pageText:SetText(pageCount > 1 and ("%d / %d · %s"):format(index, pageCount, sessionCount) or sessionCount)
        if pageCount > 1 then pageText:SetPoint("RIGHT", older, "LEFT", -12, 0)
        else pageText:SetPoint("TOPRIGHT", -30, -172) end
        summary.title:SetText(oneSession and "Session summary" or "Compare sessions")
        historyPlot:SetShown(not oneSession)
        single:SetShown(oneSession)
        local moneyIn, moneyOut, points, adjusted
        if selected then moneyIn, moneyOut, points, adjusted = ML.SessionGold(selected) end
        if oneSession then
            local net = MetricValue(selected, "money")
            cards[1].amount:SetTextColor(unpack(NetColor(net)))
            cards[1].amount:SetText(ML.SessionMoneyText(net, true))
            cards[2].heading:SetText(adjusted and "Estimated in" or "Money in")
            cards[3].heading:SetText(adjusted and "Estimated out" or "Money out")
            cards[2].amount:SetText(ML.SessionMoneyText(moneyIn))
            cards[3].amount:SetText(ML.SessionMoneyText(moneyOut))
            singleLabel:SetText(Character(selected) .. " · " .. (selected.ended and date("%Y-%m-%d %H:%M", selected.started)
                or "Current session"))
        else
            DrawSessionBars(historyPlot, bars, entries, selected, metric)
        end
        DrawTimeline(timeline, selected, points or {})
        RefreshBreakdown(selected, { selected }, moneyIn or 0, moneyOut or 0, selected)
        open:SetEnabled(selected ~= nil)
        olderRecording:SetShown(selected ~= nil and selected.moneyTrackingVersion ~= 2)
        olderRecording:SetText(adjusted and "Estimated · Zero balances excluded" or "Earlier tracking version")
        if selected and selected.openingMoney then
            local net = MetricValue(selected, "money")
            detailLabel:SetText("Start  " .. ML.SessionMoneyText(selected.openingMoney) .. "   ·   "
                .. (selected.ended and "End  " or "Now  ") .. ML.SessionMoneyText(selected.openingMoney + net)
                .. "   ·   Net  " .. ML.SessionMoneyText(net, true))
        else
            detailLabel:SetText("")
        end
    end
    frame:SetScript("OnHide", function()
        filter:CloseMenu()
        metricFilter:CloseMenu()
        HideTip(timeline)
    end)
    frame:Hide()
    return frame
end
