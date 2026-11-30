-- SPDX-License-Identifier: GPL-2.0-or-later
-- Copyright (C) 2026 MobLog contributors
local _, ML = ...

local Style = {
    ink = {0.24, 0.14, 0.07},
    muted = {0.34, 0.21, 0.10},
    gold = {0.92, 0.76, 0.45},
    border = {0.64, 0.49, 0.28, 1},
    inset = {0.14, 0.10, 0.075, 1},
    heading = {0.25, 0.17, 0.09, 1},
}
ML.JournalStyle = Style

function Style.Parchment(frame, inset)
    local paper = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    if inset then
        paper:SetPoint("TOPLEFT", inset, -inset)
        paper:SetPoint("BOTTOMRIGHT", -inset, inset)
    else
        paper:SetAllPoints()
    end
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("QuestBG-Parchment") then
        paper:SetAtlas("QuestBG-Parchment")
    else
        paper:SetTexture("Interface\\QuestFrame\\QuestBG")
        paper:SetTexCoord(0.05, 0.45, 0.05, 0.45)
    end
    paper:SetVertexColor(0.97, 0.93, 0.84)
    return paper
end

function Style.Ink(label, color)
    label:SetTextColor(unpack(color or Style.ink))
    label:SetShadowColor(0, 0, 0, 0)
    return label
end

function Style.Trim(frame, edgeSize, color)
    frame:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",
        edgeFile="Interface\\Tooltips\\UI-Tooltip-Border", edgeSize=edgeSize,
        insets={left=3,right=3,top=3,bottom=3}})
    frame:SetBackdropColor(unpack(color or Style.inset))
    frame:SetBackdropBorderColor(unpack(Style.border))
end

function Style.Row(button, heading)
    Style.Trim(button, 10, heading and Style.heading or Style.inset)
    local hover = button:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(0.69, 0.49, 0.23, 0.20)
end

function Style.SelectRow(button, selected)
    if selected then
        button:SetBackdropColor(0.28, 0.20, 0.10, 1)
        button:SetBackdropBorderColor(0.95, 0.75, 0.35, 1)
    else
        button:SetBackdropColor(unpack(Style.inset))
        button:SetBackdropBorderColor(unpack(Style.border))
    end
end

function Style.TabMark(button)
    local mark = button:CreateTexture(nil, "OVERLAY")
    mark:SetColorTexture(0.95, 0.77, 0.35, 1)
    mark:SetPoint("BOTTOMLEFT", 8, 3)
    mark:SetPoint("BOTTOMRIGHT", -8, 3)
    mark:SetHeight(2)
    mark:Hide()
    return mark
end
