local _, TwintopQOL = ...

local L = TwintopQOL.Localization

-- Each part of the tooltip a player can turn off, by its name in TwintopQOL.QuestTooltip.PARTS.
local partLabels = {
    zone = L["QuestTooltipZone"],
    xp = L["QuestTooltipExperience"],
    money = L["QuestTooltipMoney"],
    reputation = L["QuestTooltipReputation"],
    items = L["QuestTooltipShowItems"],
    choices = L["QuestTooltipShowChoices"]
}

---Fills the Quest Tracker Tooltips page of the main window.
---@param panel Frame
local function BuildPage(panel)
    local config = TwintopQOLSaved.questTooltip
    local questTooltip = TwintopQOL.QuestTooltip
    ---@type table<string, TwintopQOL.CheckButton>
    local partCheckboxes = {}

    local titleText = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    titleText:SetPoint("TOPLEFT", 0, 0)
    titleText:SetText(L["QuestTooltipPageTitle"])

    local yCoord = -30
    local enabledCheckbox = TwintopQOL.Window:CreateCheckButton(panel, "TwintopQOLQuestTooltipEnabled", L["Enabled"], 0, yCoord)
    enabledCheckbox.tooltip = L["QuestTooltipEnabledTooltip"]

    yCoord = yCoord - 30
    local description = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    description:SetPoint("TOPLEFT", 0, yCoord)
    description:SetPoint("TOPRIGHT", 0, yCoord)
    description:SetJustifyH("LEFT")
    description:SetText(L["QuestTooltipDescription"])

    -- The parts are grayed out, with a tooltip saying why, while the tooltip itself is off.
    local function RefreshPartCheckboxes()
        for part, checkbox in pairs(partCheckboxes) do
            local text = _G[checkbox:GetName() .. "Text"]
            if config.enabled then
                checkbox:Enable()
                text:SetTextColor(1, 1, 1)
                checkbox.tooltip = L["QuestTooltipShowTooltip"]
            else
                checkbox:Disable()
                text:SetTextColor(0.5, 0.5, 0.5)
                checkbox.tooltip = L["QuestTooltipShowDisabledTooltip"]
            end
            checkbox:SetChecked(config.show[part])
        end
    end

    enabledCheckbox:SetScript("OnClick", function(self)
        questTooltip:SetEnabled(self:GetChecked())
        TwintopQOL.Window:SetCheckboxOnOff(self, config.enabled)
        RefreshPartCheckboxes()
    end)

    yCoord = yCoord - 40
    local partsHeader = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    partsHeader:SetPoint("TOPLEFT", 0, yCoord)
    partsHeader:SetText(L["QuestTooltipShowHeader"])

    yCoord = yCoord - 20
    for _, part in ipairs(questTooltip.PARTS) do
        -- A client that can't tell a quest's reputation has nothing to turn off.
        if part ~= "reputation" or questTooltip.HasReputation then
            local checkbox = TwintopQOL.Window:CreateCheckButton(panel, "TwintopQOLQuestTooltipShow_" .. part, partLabels[part], 20, yCoord)
            checkbox:SetMotionScriptsWhileDisabled(true)
            checkbox:SetScript("OnClick", function(self)
                config.show[part] = self:GetChecked()
            end)
            partCheckboxes[part] = checkbox
            yCoord = yCoord - 20
        end
    end

    yCoord = yCoord - 10
    local inZoneColorSwatch = TwintopQOL.Window:CreateColorSwatch(panel, "TwintopQOLQuestTooltipInZoneColor", L["QuestTooltipInZoneColor"],
        function()
            local color = config.inZoneColor
            return color.r, color.g, color.b
        end,
        function(r, g, b)
            config.inZoneColor = { r = r, g = g, b = b }
        end)
    inZoneColorSwatch:SetPoint("TOPLEFT", 0, yCoord)

    panel:SetScript("OnShow", function()
        inZoneColorSwatch:Refresh()
        enabledCheckbox:SetChecked(config.enabled)
        TwintopQOL.Window:SetCheckboxOnOff(enabledCheckbox, config.enabled)
        RefreshPartCheckboxes()
    end)
end

TwintopQOL.Window:RegisterPage("generalQuestTooltip", L["QuestTooltipPageTitle"], BuildPage, "general")
