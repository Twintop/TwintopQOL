local _, TwintopQOL = ...
TwintopQOL.QuestTooltip = TwintopQOL.QuestTooltip or {}

local L = TwintopQOL.Localization

-- The old quest tracker (Classic Era and The Burning Crusade Classic): a frame of plain text lines with no mouse
-- scripts. Retail's tracker announces a hovered quest through EventRegistry instead.
local hasWatchFrame = type(QuestWatch_Update) == "function" and QuestWatchFrame ~= nil

-- The parts of the tooltip a player can turn off, in the order the Quest Tracker Tooltips page lists them.
TwintopQOL.QuestTooltip.PARTS = { "zone", "xp", "money", "reputation", "items", "choices" }
-- Whether this client can tell a quest's reputation at all. Classic Era and The Burning Crusade Classic can't.
TwintopQOL.QuestTooltip.HasReputation = GetNumQuestLogRewardFactions ~= nil
    or (C_QuestLog ~= nil and C_QuestLog.GetQuestLogMajorFactionReputationRewards ~= nil)

---Which parts of the tooltip to show, by the names in PARTS.
---@alias TwintopQOL.QuestTooltipParts table<string, boolean>

---@class TwintopQOL.QuestRewardItem
---@field name string?
---@field texture string|number?
---@field count number
---@field quality number?

---@class TwintopQOL.QuestReputation
---@field name string
---@field amount number

---@class TwintopQOL.QuestDetails
---@field zone string?
---@field inZone boolean? The player is in that zone now.
---@field zoneAtlas string? The icon for a quest that takes place in a dungeon, a raid, or the like.
---@field zoneTag string? That kind of quest by name, for a client without the icon.
---@field xp number
---@field money number
---@field reputations TwintopQOL.QuestReputation[]
---@field items TwintopQOL.QuestRewardItem[]
---@field choices TwintopQOL.QuestRewardItem[]
---@field pending boolean? Some of it hasn't arrived from the server yet.
---@field pendingItems table<number, boolean> The items whose names haven't arrived, by item ID.
---@field pendingAnyItem boolean? An item whose name hasn't arrived didn't say which item it is.

-- A tooltip still waiting on reward data: the frame it's on, the function that builds it again, and how many times it
-- has been built again.
---@class TwintopQOL.QuestTooltipHover
---@field owner Frame The frame the tooltip is on.
---@field over Frame The frame the mouse is over while the quest is hovered.
---@field shown boolean Whether the tooltip is up; with nothing to show yet, it isn't.
---@field refresh fun(refreshes: number) Builds the tooltip again, given how many times that makes.
---@field refreshes number
---@field items table<number, boolean> The items it's waiting on, by item ID.
---@field anyItem boolean? It's waiting on an item it can't tell from others.

---@type TwintopQOL.QuestTooltipHover?
local hover
-- The zone's color when the player is in it, until they pick another: the game's green.
local DEFAULT_IN_ZONE_COLOR = { r = 0.1, g = 1, b = 0.1 }
-- A tooltip whose data never arrives stops being built again after this many tries.
local MAX_REFRESHES = 10

---@return boolean
local function IsEnabled()
    return TwintopQOLSaved ~= nil and TwintopQOLSaved.questTooltip ~= nil and TwintopQOLSaved.questTooltip.enabled == true
end

---@return TwintopQOL.QuestTooltipParts
local function GetParts()
    return TwintopQOLSaved.questTooltip.show
end

---Whether any of a quest's rewards are to be shown, and so read.
---@param show TwintopQOL.QuestTooltipParts
---@return boolean
local function ShowsRewards(show)
    return show.xp or show.money or show.items or show.choices or false
end

---@return TwintopQOL.QuestDetails
local function NewDetails()
    return { xp = 0, money = 0, reputations = {}, items = {}, choices = {}, pendingItems = {} }
end

---The quest ID to pass a reward function, or nothing at all for the quest selected in the quest log. The older clients'
---reward functions read the selected quest and aren't known to take an ID.
---@param questId number?
---@return number? ...
local function QuestArg(questId)
    if questId then
        return questId
    end
end

---@param details TwintopQOL.QuestDetails
---@param count number?
---@param getInfo fun(index: number, questId: number?): string?, (string|number)?, number?, number?, boolean?, number?
---@param questId number?
---@return TwintopQOL.QuestRewardItem[]
local function ReadItems(details, count, getInfo, questId)
    local items = {}
    for i = 1, count or 0 do
        local name, texture, quantity, quality, _, itemId = getInfo(i, QuestArg(questId))
        if name == nil or name == "" then
            name = nil
            details.pending = true
            if itemId then
                details.pendingItems[itemId] = true
            else
                details.pendingAnyItem = true
            end
        end
        items[#items + 1] = { name = name, texture = texture, count = quantity or 1, quality = quality }
    end
    return items
end

---Reads those of experience, money, items, and item choices that are to be shown: the given quest's, or with no quest
---ID the selected quest's.
---@param details TwintopQOL.QuestDetails
---@param show TwintopQOL.QuestTooltipParts
---@param questId number?
local function ReadRewards(details, show, questId)
    if show.xp and GetQuestLogRewardXP then
        -- Retail gives the total and then the base amount, which is the one Blizzard's own tooltips show.
        local xp, baseXp = GetQuestLogRewardXP(QuestArg(questId))
        details.xp = baseXp or xp or 0
    end
    if show.money then
        details.money = GetQuestLogRewardMoney(QuestArg(questId)) or 0
    end
    if show.items then
        details.items = ReadItems(details, GetNumQuestLogRewards(QuestArg(questId)), GetQuestLogRewardInfo, questId)
    end
    if show.choices then
        details.choices = ReadItems(details, GetNumQuestLogChoices(QuestArg(questId)), GetQuestLogChoiceInfo, questId)
    end
end

-- The icons Blizzard's quest log gives a quest that takes place somewhere other than the open world, by quest tag ID.
-- Retail names the IDs in Enum.QuestTag, but the older clients don't have every name.
local TAG_ATLASES = {
    [41] = "questlog-questtypeicon-pvp",
    [62] = "questlog-questtypeicon-raid",
    [81] = "questlog-questtypeicon-dungeon",
    [85] = "questlog-questtypeicon-heroic",
    [88] = "questlog-questtypeicon-raid", -- 10 players
    [89] = "questlog-questtypeicon-raid", -- 25 players
    [98] = "questlog-questtypeicon-scenario",
    [288] = "questlog-questtypeicon-delves",
}

---Reads whether a quest takes place in a dungeon, a raid, or the like: the icon for it, or its name on a client that
---doesn't have the icon.
---@param details TwintopQOL.QuestDetails
---@param questId number?
local function ReadZoneTag(details, questId)
    if not questId then return end
    local tagId, tagName
    if C_QuestLog and C_QuestLog.GetQuestTagInfo then
        local info = C_QuestLog.GetQuestTagInfo(questId)
        if type(info) == "table" then
            tagId, tagName = info.tagID, info.tagName
        end
    end
    -- The older clients' own function for it.
    if not tagId and GetQuestTagInfo then
        tagId, tagName = GetQuestTagInfo(questId)
    end

    local atlas = tagId and TAG_ATLASES[tagId]
    if not atlas then return end
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) then
        details.zoneAtlas = atlas
    elseif tagName and tagName ~= "" then
        details.zoneTag = tagName
    end
end

---@param factionId number
---@return string?
local function GetFactionName(factionId)
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local data = C_Reputation.GetFactionDataByID(factionId)
        return data and data.name
    elseif GetFactionInfoByID then
        return (GetFactionInfoByID(factionId))
    end
    return nil
end

---@param details TwintopQOL.QuestDetails
---@param factionId number?
---@param amount number?
local function AddReputation(details, factionId, amount)
    if not factionId or not amount or amount == 0 then return end
    local name = GetFactionName(factionId)
    if name and name ~= "" then
        details.reputations[#details.reputations + 1] = { name = name, amount = amount }
    end
end

---Reads a retail quest's reputation: what its renown factions give, and currencies that turn into reputation.
---@param details TwintopQOL.QuestDetails
---@param questId number
---@return table<number, boolean> seen The factions read, by ID.
local function ReadQuestReputation(details, questId)
    local seen = {}
    if C_QuestLog.GetQuestLogMajorFactionReputationRewards then
        for _, reward in ipairs(C_QuestLog.GetQuestLogMajorFactionReputationRewards(questId) or {}) do
            seen[reward.factionID] = true
            AddReputation(details, reward.factionID, reward.rewardAmount)
        end
    end
    if C_QuestLog.GetQuestRewardCurrencies and C_CurrencyInfo and C_CurrencyInfo.GetFactionGrantedByCurrency then
        for _, currency in ipairs(C_QuestLog.GetQuestRewardCurrencies(questId) or {}) do
            local factionId = C_CurrencyInfo.GetFactionGrantedByCurrency(currency.currencyID)
            if factionId and not seen[factionId] then
                seen[factionId] = true
                AddReputation(details, factionId, currency.totalRewardAmount)
            end
        end
    end
    return seen
end

---Reads the selected quest's reputation with ordinary factions, gains and losses, on clients that have these
---functions: retail and WoW Forever. Classic Era and The Burning Crusade Classic have no way to ask.
---@param details TwintopQOL.QuestDetails
---@param seen table<number, boolean>? Factions already read, to leave out.
local function ReadSelectedReputation(details, seen)
    if not GetNumQuestLogRewardFactions or not GetQuestLogRewardFactionInfo then return end
    -- Blizzard's quest details call this before showing a quest's rewards; it takes and gives nothing.
    if ProcessQuestLogRewardFactions then
        ProcessQuestLogRewardFactions()
    end
    for i = 1, GetNumQuestLogRewardFactions() or 0 do
        local factionId, amount = GetQuestLogRewardFactionInfo(i)
        if amount then
            -- The amount comes in hundredths, and a loss is negative. Round toward zero either way.
            amount = amount / 100
            amount = amount < 0 and math.ceil(amount) or math.floor(amount)
        end
        if not (seen and factionId and seen[factionId]) then
            AddReputation(details, factionId, amount)
        end
    end
end

---Whether the player is in a zone, going by its name, under either of the names the client has for where they are.
---@param zone string
---@return boolean
local function IsPlayerInZone(zone)
    return zone == GetRealZoneText() or zone == GetZoneText()
end

-- Enum.UIMapType.Micro: a cave or the like inside a zone, drawn as a map of its own.
local MAP_TYPE_MICRO = 5

---Whether the player is on a map: on that very map, on another floor of the same dungeon or raid, or in a cave of that
---zone. A dungeon or raid doesn't count as part of the zone its entrance is in, nor a zone as part of its continent.
---@param mapId number
---@return boolean? onMap Nil when the client can't say which map the player is on.
local function IsPlayerOnMap(mapId)
    local playerMapId = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not playerMapId or playerMapId <= 0 then
        return nil
    elseif playerMapId == mapId then
        return true
    end

    if C_Map.GetMapGroupID then
        local group = C_Map.GetMapGroupID(mapId)
        if group and group == C_Map.GetMapGroupID(playerMapId) then
            return true
        end
    end

    -- Out of caves, which can sit inside one another; the count only guards against a loop.
    for _ = 1, 5 do
        local mapInfo = C_Map.GetMapInfo(playerMapId)
        if not mapInfo or mapInfo.mapType ~= MAP_TYPE_MICRO then
            return false
        end
        playerMapId = mapInfo.parentMapID
        if playerMapId == mapId then
            return true
        end
    end
    return false
end

---The zone a retail quest takes place in: its map's name, or else the quest log header it's filed under.
---@param questId number
---@return string? zone
---@return boolean inZone Whether the player is in it now.
local function GetQuestZone(questId)
    local mapId = GetQuestUiMapID and GetQuestUiMapID(questId)
    if mapId and mapId > 0 then
        local mapInfo = C_Map.GetMapInfo(mapId)
        if mapInfo and mapInfo.name and mapInfo.name ~= "" then
            -- Zones share names (there are two Nagrands), so the name only decides it when the map can't.
            local onMap = IsPlayerOnMap(mapId)
            if onMap == nil then
                onMap = IsPlayerInZone(mapInfo.name)
            end
            return mapInfo.name, onMap
        end
    end

    local logIndex = C_QuestLog.GetLogIndexForQuestID(questId)
    for i = (logIndex or 0) - 1, 1, -1 do
        local info = C_QuestLog.GetInfo(i)
        if info and info.isHeader then
            return info.title, info.title ~= nil and IsPlayerInZone(info.title)
        end
    end
    return nil, false
end

---Reads a quest by its ID, as retail does.
---@param questId number
---@return TwintopQOL.QuestDetails
local function ReadQuest(questId)
    local details = NewDetails()
    local show = GetParts()
    if show.zone then
        details.zone, details.inZone = GetQuestZone(questId)
        if details.zone then
            ReadZoneTag(details, questId)
        end
    end
    if C_QuestLog.ShouldShowQuestRewards and not C_QuestLog.ShouldShowQuestRewards(questId) then
        return details
    end

    if ShowsRewards(show) then
        if HaveQuestRewardData and not HaveQuestRewardData(questId) then
            details.pending = true
            if C_TaskQuest and C_TaskQuest.RequestPreloadRewardData then
                C_TaskQuest.RequestPreloadRewardData(questId)
            end
        end
        ReadRewards(details, show, questId)
    end
    if not show.reputation then
        return details
    end

    local seen = ReadQuestReputation(details, questId)
    -- Reputation with ordinary factions can only be read for the quest selected in the quest log, so this selects the
    -- quest, then whatever was selected before.
    if GetNumQuestLogRewardFactions and C_QuestLog.GetSelectedQuest and C_QuestLog.SetSelectedQuest then
        local selected = C_QuestLog.GetSelectedQuest()
        C_QuestLog.SetSelectedQuest(questId)
        ReadSelectedReputation(details, seen)
        C_QuestLog.SetSelectedQuest(selected or 0)
    end
    return details
end

---Reads a quest by its place in the quest log, as the older clients do: the zone is the header above it, and the
---rewards are read by selecting it, then selecting whatever was selected before.
---@param logIndex number
---@return string? title
---@return TwintopQOL.QuestDetails
local function ReadLogEntry(logIndex)
    local details = NewDetails()
    local show = GetParts()
    local title, _, _, _, _, _, _, questId = GetQuestLogTitle(logIndex)
    for i = show.zone and logIndex - 1 or 0, 1, -1 do
        local headerTitle, _, _, isHeader = GetQuestLogTitle(i)
        if isHeader then
            details.zone = headerTitle
            details.inZone = headerTitle ~= nil and IsPlayerInZone(headerTitle)
            ReadZoneTag(details, questId)
            break
        end
    end
    if questId and C_QuestLog and C_QuestLog.ShouldShowQuestRewards and not C_QuestLog.ShouldShowQuestRewards(questId) then
        return title, details
    end
    -- Reputation only counts on a client that can be asked for it.
    local readsReputation = show.reputation and GetNumQuestLogRewardFactions ~= nil
    if not ShowsRewards(show) and not readsReputation then
        return title, details
    end

    local selected = GetQuestLogSelection()
    SelectQuestLogEntry(logIndex)
    ReadRewards(details, show)
    if readsReputation then
        ReadSelectedReputation(details)
    end
    SelectQuestLogEntry(selected or 0)
    return title, details
end

---@param details TwintopQOL.QuestDetails
---@return boolean
local function HasDetails(details)
    return details.zone ~= nil or details.xp > 0 or details.money > 0 or #details.reputations > 0
        or #details.items > 0 or #details.choices > 0
end

---@param header string
---@param items TwintopQOL.QuestRewardItem[]
local function AddItems(header, items)
    if #items == 0 then return end
    GameTooltip:AddLine(header, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b)
    for _, item in ipairs(items) do
        local text = item.name or L["RetrievingItemInfo"]
        if item.count > 1 then
            text = string.format(L["QuestTooltipItemCount"], text, item.count)
        end
        if item.texture then
            text = "|T" .. item.texture .. ":0|t " .. text
        end
        local color = item.name and item.quality and ITEM_QUALITY_COLORS[item.quality] or HIGHLIGHT_FONT_COLOR
        GameTooltip:AddLine(text, color.r, color.g, color.b)
    end
end

---Adds a quest's zone and rewards to GameTooltip.
---@param details TwintopQOL.QuestDetails
local function AddDetails(details)
    local label, value = NORMAL_FONT_COLOR, HIGHLIGHT_FONT_COLOR

    ---@param left string
    ---@param right string
    local function AddPair(left, right)
        GameTooltip:AddDoubleLine(left, right, label.r, label.g, label.b, value.r, value.g, value.b)
    end

    if details.zone then
        local zone = details.zone
        if details.zoneAtlas then
            zone = "|A:" .. details.zoneAtlas .. ":16:16|a " .. zone
        elseif details.zoneTag then
            zone = string.format(L["QuestTooltipZoneTag"], zone, details.zoneTag)
        end
        -- In a color of its own when the player is already there.
        local color = details.inZone and TwintopQOLSaved.questTooltip.inZoneColor or value
        GameTooltip:AddDoubleLine(L["QuestTooltipZone"], zone, label.r, label.g, label.b, color.r, color.g, color.b)
    end
    if details.xp > 0 then
        AddPair(L["QuestTooltipExperience"], BreakUpLargeNumbers(details.xp))
    end
    if details.money > 0 then
        AddPair(L["QuestTooltipMoney"], GetMoneyString(details.money, true))
    end

    if #details.reputations > 0 then
        GameTooltip:AddLine(L["QuestTooltipReputation"], label.r, label.g, label.b)
        for _, reputation in ipairs(details.reputations) do
            local amount = BreakUpLargeNumbers(math.abs(reputation.amount))
            if reputation.amount > 0 then
                GameTooltip:AddDoubleLine(reputation.name, string.format(L["QuestTooltipReputationGain"], amount),
                    value.r, value.g, value.b, GREEN_FONT_COLOR.r, GREEN_FONT_COLOR.g, GREEN_FONT_COLOR.b)
            else
                GameTooltip:AddDoubleLine(reputation.name, string.format(L["QuestTooltipReputationLoss"], amount),
                    value.r, value.g, value.b, RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b)
            end
        end
    end

    AddItems(L["QuestTooltipItems"], details.items)
    AddItems(L["QuestTooltipChoices"], details.choices)
end

---Puts an empty GameTooltip beside a frame of the quest tracker: on its left, or on its right when the tracker has
---been moved to the left half of the screen.
---@param owner Frame
local function OwnTooltip(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    local x = owner:GetCenter()
    local screenCenter = UIParent:GetWidth() * UIParent:GetEffectiveScale() / 2
    if x and x * owner:GetEffectiveScale() < screenCenter then
        GameTooltip:SetPoint("TOPLEFT", owner, "TOPRIGHT", 0, 0)
    else
        GameTooltip:SetPoint("TOPRIGHT", owner, "TOPLEFT", 0, 0)
    end
end

---Keeps a tooltip that's missing reward data, so it's built again when the data arrives.
---@param owner Frame
---@param over Frame The frame the mouse is over while the quest is hovered.
---@param shown boolean Whether the tooltip is up; with nothing to show yet, it isn't.
---@param details TwintopQOL.QuestDetails
---@param refresh fun(refreshes: number) Builds it again, given how many times that makes.
---@param refreshes number? How many times it has been built again so far.
local function TrackHover(owner, over, shown, details, refresh, refreshes)
    refreshes = refreshes or 0
    if details.pending and refreshes < MAX_REFRESHES then
        hover = {
            owner = owner, over = over, shown = shown, refresh = refresh, refreshes = refreshes,
            items = details.pendingItems, anyItem = details.pendingAnyItem
        }
    else
        hover = nil
    end
end

---Shows the tooltip for a quest of retail's tracker. In a group, Blizzard has already put the party's progress on
---GameTooltip, and the details go under it; solo, there's no tooltip yet.
---@param block Frame The quest's block in the tracker.
---@param questId number
---@param isGroup boolean Whether Blizzard is showing its own tooltip on the block.
---@param refreshes number? How many times a tooltip that was already showing has been built again, this time included.
local function ShowBlockTooltip(block, questId, isGroup, refreshes)
    hover = nil
    if not IsEnabled() or type(questId) ~= "number" then return end

    local details = ReadQuest(questId)
    local function Refresh(count)
        ShowBlockTooltip(block, questId, isGroup, count)
    end
    if isGroup then
        if refreshes then
            -- Blizzard's part again, as QuestObjectiveTrackerMixin:OnBlockHeaderEnter does it.
            GameTooltip:ClearAllPoints()
            GameTooltip:SetPoint("TOPRIGHT", block, "TOPLEFT", 0, 0)
            GameTooltip:SetOwner(block, "ANCHOR_PRESERVE")
            GameTooltip:SetQuestPartyProgress(questId)
        elseif GameTooltip:GetOwner() ~= block then
            return
        end
        if HasDetails(details) then
            GameTooltip:AddLine(" ")
            AddDetails(details)
        end
    else
        if not HasDetails(details) then
            -- Nothing to show yet, but its rewards may still be on their way. Only the title is hovered.
            local header = (block --[[@as table]]).HeaderButton
            TrackHover(block, header or block, false, details, Refresh, refreshes)
            return
        end
        OwnTooltip(block)
        GameTooltip:AddLine(C_QuestLog.GetTitleForQuestID(questId) or "")
        AddDetails(details)
    end
    GameTooltip:Show()

    TrackHover(block, block, true, details, Refresh, refreshes)
end

---A frame over one quest's lines in the old tracker.
---@class TwintopQOL.QuestWatchOverlay : Frame
---@field logIndex number? The quest's place in the quest log.

---Shows the tooltip for a quest of the old tracker.
---@param overlay TwintopQOL.QuestWatchOverlay
---@param refreshes number? How many times a tooltip that was already showing has been built again, this time included.
local function ShowWatchTooltip(overlay, refreshes)
    hover = nil
    local logIndex = overlay.logIndex
    if not IsEnabled() or not logIndex then return end

    local title, details = ReadLogEntry(logIndex)
    if not title then return end
    local function Refresh(count)
        ShowWatchTooltip(overlay, count)
    end
    if not HasDetails(details) then
        TrackHover(overlay, overlay, false, details, Refresh, refreshes)
        return
    end
    OwnTooltip(overlay)
    GameTooltip:AddLine(title)
    AddDetails(details)
    GameTooltip:Show()

    TrackHover(overlay, overlay, true, details, Refresh, refreshes)
end

-- The frames over the old tracker's quests, in the order it lists them.
---@type TwintopQOL.QuestWatchOverlay[]
local overlays = {}

---@return TwintopQOL.QuestWatchOverlay
local function CreateOverlay()
    local overlay = CreateFrame("Frame", nil, QuestWatchFrame) --[[@as TwintopQOL.QuestWatchOverlay]]
    overlay:EnableMouse(true)
    -- Hover only: clicks still reach whatever is behind the tracker.
    if overlay.SetMouseClickEnabled then
        overlay:SetMouseClickEnabled(false)
    end
    overlay:SetScript("OnEnter", function(self)
        ShowWatchTooltip(self)
    end)
    overlay:SetScript("OnLeave", function(self)
        hover = nil
        if GameTooltip:GetOwner() == self then
            GameTooltip:Hide()
        end
    end)
    return overlay
end

---Lays a frame over each quest of the old tracker, which has nothing to hover. The tracker's lines don't say which
---quest they belong to, so this walks the watched quests the way QuestWatch_Update fills the lines: a title line and
---then a line per objective, skipping a quest with no objectives.
local function UpdateWatchOverlays()
    if not hasWatchFrame then return end

    local used = 0
    if IsEnabled() then
        local line = 1
        for watch = 1, GetNumQuestWatches() do
            local logIndex = GetQuestIndexForWatch(watch)
            local objectives = logIndex and GetNumQuestLeaderBoards(logIndex) or 0
            if objectives > 0 then
                local first = _G["QuestWatchLine" .. line]
                local last = _G["QuestWatchLine" .. (line + objectives)]
                if not first or not last then break end

                used = used + 1
                local overlay = overlays[used]
                if not overlay then
                    overlay = CreateOverlay()
                    overlays[used] = overlay
                end
                overlay.logIndex = logIndex
                overlay:ClearAllPoints()
                overlay:SetPoint("TOPLEFT", first, "TOPLEFT", 0, 0)
                overlay:SetPoint("BOTTOMLEFT", last, "BOTTOMLEFT", 0, 0)
                overlay:SetWidth(math.max(QuestWatchFrame:GetWidth(), 1))
                overlay:Show()
                line = line + objectives + 1
            end
        end
    end

    for i = used + 1, #overlays do
        overlays[i].logIndex = nil
        overlays[i]:Hide()
    end
end

if hasWatchFrame then
    hooksecurefunc("QuestWatch_Update", UpdateWatchOverlays)
end

if EventRegistry and EventRegistry.RegisterCallback then
    -- Fired by retail's quest and campaign trackers when a quest's title is hovered. Blizzard hides GameTooltip itself
    -- when the mouse leaves.
    EventRegistry:RegisterCallback("OnQuestBlockHeader.OnEnter", function(_, block, questId, isGroup)
        ShowBlockTooltip(block, questId, isGroup == true)
    end, TwintopQOL.QuestTooltip)
end

-- Reward data and item names can arrive after the tooltip is up.
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("QUEST_LOG_UPDATE")
eventFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
eventFrame:SetScript("OnEvent", function(_, event, itemId)
    if not hover then return end
    -- Items arrive for the whole interface; only this tooltip's are a reason to build it again.
    if event == "GET_ITEM_INFO_RECEIVED" and not hover.anyItem and not hover.items[itemId] then return end

    local waiting = hover
    hover = nil
    local hovered
    if waiting.shown then
        hovered = GameTooltip:IsShown() and GameTooltip:GetOwner() == waiting.owner
    else
        hovered = waiting.over:IsMouseOver()
    end
    if hovered then
        waiting.refresh(waiting.refreshes + 1)
    end
end)

---Fills in missing quest tooltip settings. Called once saved variables are loaded.
function TwintopQOL.QuestTooltip:Init()
    if TwintopQOLSaved.questTooltip == nil then
        TwintopQOLSaved.questTooltip = {}
    end
    local config = TwintopQOLSaved.questTooltip
    if config.enabled == nil then
        config.enabled = TwintopQOL:GetNewFeatureDefault()
    end
    -- With the tooltip on, every part of it shows until it's turned off.
    if config.show == nil then
        config.show = {}
    end
    for _, part in ipairs(self.PARTS) do
        if config.show[part] == nil then
            config.show[part] = true
        end
    end
    if config.inZoneColor == nil then
        config.inZoneColor = { r = DEFAULT_IN_ZONE_COLOR.r, g = DEFAULT_IN_ZONE_COLOR.g, b = DEFAULT_IN_ZONE_COLOR.b }
    end
    UpdateWatchOverlays()
end

---Turns the quest tracker's tooltips on or off.
---@param enabled boolean
function TwintopQOL.QuestTooltip:SetEnabled(enabled)
    TwintopQOLSaved.questTooltip.enabled = enabled
    UpdateWatchOverlays()
end
