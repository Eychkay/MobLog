-- SPDX-License-Identifier: GPL-2.0-or-later
-- Copyright (C) 2026 MobLog contributors
local _, ML = ...

local function ForeverName(name, surname)
    if type(surname) == "string" and surname ~= "" and not name:find(" ", 1, true) then
        return name .. " " .. surname
    end
    return name
end

function ML.UpdateCharacter()
    local guid = ML.Public(UnitGUID("player"))
    local getName = ML.IsForever and UnitNameUnmodified or UnitFullName
    local name, realm = getName("player")
    local _, class = UnitClass("player")
    name, realm, class = ML.Public(name), ML.Public(realm), ML.Public(class)
    if type(guid) ~= "string" or type(name) ~= "string" then return end
    if ML.IsForever then
        name, realm = ForeverName(name, realm), nil
    elseif type(realm) ~= "string" or realm == "" then
        realm = ML.Public(GetRealmName())
    end
    local character = ML.db.characters[guid] or {}
    character.name, character.realm, character.class = name, realm, class
    local faction = UnitFactionGroup and ML.Public(UnitFactionGroup("player"))
    if faction == "Alliance" or faction == "Horde" or faction == "Neutral" then
        character.faction = faction
    end
    ML.db.characters[guid] = character
    return guid
end

function ML.CharacterDisplayName(guid, separator)
    local character = ML.db.characters[guid]
    if not character then return end
    if ML.IsForever then
        -- Earlier Forever records stored the surname in the realm field.
        local fallbackRealm = ML.Public(GetRealmName())
        local surname = character.realm ~= fallbackRealm and character.realm or nil
        return ForeverName(character.name, surname)
    end
    local label = character.name
    if character.realm and character.realm ~= "" then label = label .. (separator or "-") .. character.realm end
    return label
end

function ML.CharacterName(guid)
    local character = ML.db.characters[guid]
    if not character then return "|cff9099a5Unknown|r" end
    local color
    if character.class then
        color = C_ClassColor and C_ClassColor.GetClassColor(character.class)
        color = color or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[character.class])
    end
    local hex = color and string.format("ff%02x%02x%02x", math.floor(color.r * 255 + 0.5), math.floor(color.g * 255 + 0.5), math.floor(color.b * 255 + 0.5)) or "ff9099a5"
    return "|c" .. hex .. ML.CharacterDisplayName(guid) .. "|r"
end

function ML.RecordCharacter(mob, source, now)
    local guid = ML.UpdateCharacter()
    if not guid then return end
    mob.characters = mob.characters or {}
    local stats = mob.characters[guid]
    if not stats then
        stats = { count = 0, loot = 0, manual = 0, first = now }
        mob.characters[guid] = stats
    end
    stats.count = stats.count + 1
    stats[source] = (stats[source] or 0) + 1
    stats.last = now
end

function ML.CharacterBreakdown(mob)
    local entries, known = {}, 0
    for guid, stats in pairs(mob.characters or {}) do
        entries[#entries + 1] = { guid = guid, stats = stats }
        known = known + stats.count
    end
    table.sort(entries, function(a, b)
        if a.stats.count == b.stats.count then return a.guid < b.guid end
        return a.stats.count > b.stats.count
    end)
    return entries, math.max(0, mob.count - known)
end
