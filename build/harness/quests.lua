-- A fake quest log and quest tracker for the drivers that hover quests: retail's, which announces a hovered quest
-- through EventRegistry and reads rewards by quest ID, and the Classic clients', a frame of text lines whose rewards are
-- read by selecting a quest log entry. See README.md.
local quests = {}

-- Retail quests by ID. FULL has every kind of reward; BARE has only the quest log header it's filed under; SLOW's item
-- (item 555) has no name until quests.LoadSlowItem; HIDDEN is one the client says not to show the rewards of, and a raid quest.
quests.FULL = 101
quests.BARE = 102
quests.SLOW = 103
quests.HIDDEN = 104
-- One that takes place on the first floor of a dungeon.
quests.DUNGEON = 105
-- One with nothing to show until quests.LoadLateRewards.
quests.LATE = 106

local FACTIONS = { [72] = "Stormwind", [68] = "Undercity", [2600] = "The Severed Threads", [2601] = "Council of Dornogal" }
-- Currency 3000 turns into reputation with faction 2601; 3001 is an ordinary currency.
local CURRENCY_FACTIONS = { [3000] = 2601 }

local RETAIL = {
	[quests.FULL] = {
		title = "The Fallen Outpost", mapId = 37, xp = { 1500, 1250 }, money = 123456,
		items = { { "Sturdy Belt", 132500, 1, 2 } },
		choices = { { "Fine Sword", 135274, 1, 3 }, { "Healing Potion", 134830, 5, 1 } },
		majorFactions = { { factionID = 2600, rewardAmount = 250 } },
		currencies = { { currencyID = 3000, totalRewardAmount = 75 }, { currencyID = 3001, totalRewardAmount = 10 } },
		-- Ordinary factions, in hundredths: a gain, a loss, and a renown faction already listed above.
		factions = { { 72, 25000 }, { 68, -12550 }, { 2600, 99900 } },
	},
	[quests.BARE] = { title = "A Quiet Word" },
	[quests.DUNGEON] = { title = "Quell the Uprising", mapId = 39 },
	[quests.SLOW] = { title = "Lost in Transit", money = 100, items = { { nil, 134400, 1, nil, nil, 555 } }, noRewardData = true },
	[quests.LATE] = { title = "Sealed Orders", noRewardData = true },
	[quests.HIDDEN] = { title = "What's in the Box?", mapId = 37, xp = { 900, 900 }, hidden = true, tag = { 62, "Raid" } },
}
-- Retail's quest log: a header, then its quests.
local RETAIL_LOG = { { isHeader = true, title = "Dun Morogh" }, { questID = quests.BARE }, { questID = quests.SLOW } }

-- The Classic quest log by index: headers are zones. WOLVES has every kind of reward the old log has; SCOUT has no
-- objectives, so the tracker skips it; MILITIA has nothing but its zone and money, and is a dungeon quest.
quests.WOLVES = 2
quests.SCOUT = 3
quests.MILITIA = 5
local CLASSIC_LOG = {
	{ title = "Elwynn Forest", isHeader = true },
	{
		title = "Wolves at the Door", questId = 201, objectives = 2, xp = 450, money = 1250,
		items = { { "Wolf Pelt Cloak", 133762, 1, 1 } }, choices = { { "Sharp Dagger", 135641, 1, 2 } },
	},
	{ title = "Report to the Scout", questId = 202, objectives = 0, money = 50 },
	{ title = "Westfall", isHeader = true },
	{ title = "The People's Militia", questId = 203, objectives = 1, money = 300, tag = { 81, "Dungeon" } },
}
local CLASSIC_WATCHES = { quests.WOLVES, quests.SCOUT, quests.MILITIA }

-- What GameTooltip holds: the frame it was last set to, whether it's showing, and its lines since.
local tooltipOwner
local tooltipShown = false
local tooltipLines = {}
-- The color of each two-column line's right side, by its left side's text.
local tooltipColors = {}
local callbacks = {}
local selection = 0
-- Every quest log entry selected, in order.
quests.selections = {}
-- Where the player is: the map (retail) and the zone's name.
quests.playerMapId = 1
quests.playerZone = "Stormwind City"

---Records what's put on GameTooltip, on top of whatever recorded it before (the fake flight master does too).
---@param tooltip table
local function InstallTooltip(tooltip)
	local setOwner, addLine = tooltip.SetOwner, tooltip.AddLine
	tooltip.SetOwner = function(self, owner, ...)
		setOwner(self, owner, ...)
		tooltipOwner = owner
		tooltipLines = {}
	end
	tooltip.GetOwner = function() return tooltipOwner end
	tooltip.AddLine = function(self, text, ...)
		addLine(self, text, ...)
		tooltipLines[#tooltipLines + 1] = text
	end
	tooltip.AddDoubleLine = function(_, left, right, _, _, _, r, g, b)
		tooltipLines[#tooltipLines + 1] = left .. ": " .. right
		tooltipColors[left] = { r, g, b }
	end
	tooltip.Show = function() tooltipShown = true end
	tooltip.Hide = function() tooltipShown = false end
	tooltip.IsShown = function() return tooltipShown end
	tooltip.SetQuestPartyProgress = function(self) self:AddLine("Party progress") end
end

---What both clients share: the tooltip, faction names, money text, and item quality colors.
---@param G table<string, any>
local function InstallShared(G)
	InstallTooltip(G.GameTooltip)
	G.GetMoneyString = function(money) return money .. "c" end
	G.ITEM_QUALITY_COLORS = {}
	for quality = 0, 5 do
		G.ITEM_QUALITY_COLORS[quality] = { r = quality / 5, g = 1, b = 1 }
	end
end

---Installs retail's quest APIs and the EventRegistry its tracker announces hovered quests through.
function quests.InstallRetail()
	local G = _G --[[@as table<string, any>]]
	InstallShared(G)
	G.EventRegistry = {
		RegisterCallback = function(_, event, fn, owner)
			callbacks[event] = callbacks[event] or {}
			table.insert(callbacks[event], { fn = fn, owner = owner })
		end,
		TriggerEvent = function(_, event, ...)
			for _, callback in ipairs(callbacks[event] or {}) do
				callback.fn(callback.owner, ...)
			end
		end,
	}
	-- The stubs hand out a throwaway stand-in for a namespace they don't define, which wouldn't keep these.
	for _, namespace in ipairs({ "C_CurrencyInfo", "C_TaskQuest" }) do
		if rawget(G, namespace) == nil then
			G[namespace] = {}
		end
	end
	G.C_Reputation.GetFactionDataByID = function(factionId)
		return FACTIONS[factionId] and { name = FACTIONS[factionId] } or nil
	end
	G.C_CurrencyInfo.GetFactionGrantedByCurrency = function(currencyId) return CURRENCY_FACTIONS[currencyId] end
	-- Map 38 is a cave of Elwynn Forest and 39 a dungeon entered from it, whose second floor is 40; 1 is somewhere else.
	G.C_Map.GetMapInfo = function(mapId)
		if mapId == 37 then return { name = "Elwynn Forest", parentMapID = 0, mapType = 3 } end
		if mapId == 38 then return { name = "Fargodeep Mine", parentMapID = 37, mapType = 5 } end
		if mapId == 39 then return { name = "The Stockade", parentMapID = 37, mapType = 4 } end
		if mapId == 40 then return { name = "The Stockade", parentMapID = 37, mapType = 4 } end
		return nil
	end
	G.C_Map.GetMapGroupID = function(mapId) return (mapId == 39 or mapId == 40) and 7 or nil end
	G.C_Map.GetBestMapForUnit = function() return quests.playerMapId end
	G.GetRealZoneText = function() return quests.playerZone end
	G.GetQuestUiMapID = function(questId) return RETAIL[questId].mapId or 0 end
	G.HaveQuestRewardData = function(questId) return not RETAIL[questId].noRewardData end
	G.C_TaskQuest.RequestPreloadRewardData = function(questId) quests.requested = questId end

	G.C_QuestLog.GetTitleForQuestID = function(questId) return RETAIL[questId].title end
	G.C_QuestLog.GetQuestTagInfo = function(questId)
		local tag = RETAIL[questId].tag
		return tag and { tagID = tag[1], tagName = tag[2] } or nil
	end
	-- Retail has the quest log's icons.
	G.C_Texture.GetAtlasInfo = function(atlas) return atlas:find("^questlog%-questtypeicon%-") and {} or nil end
	G.C_QuestLog.ShouldShowQuestRewards = function(questId) return not RETAIL[questId].hidden end
	G.C_QuestLog.GetLogIndexForQuestID = function(questId)
		for index, entry in ipairs(RETAIL_LOG) do
			if entry.questID == questId then return index end
		end
		return nil
	end
	G.C_QuestLog.GetInfo = function(index) return RETAIL_LOG[index] end
	G.C_QuestLog.GetQuestLogMajorFactionReputationRewards = function(questId) return RETAIL[questId].majorFactions end
	G.C_QuestLog.GetQuestRewardCurrencies = function(questId) return RETAIL[questId].currencies or {} end

	-- Reputation with ordinary factions is read for the quest selected in the quest log.
	G.C_QuestLog.GetSelectedQuest = function() return selection end
	G.C_QuestLog.SetSelectedQuest = function(questId)
		selection = questId
		quests.selections[#quests.selections + 1] = questId
	end
	G.ProcessQuestLogRewardFactions = function() end
	G.GetNumQuestLogRewardFactions = function() return #((RETAIL[selection] or {}).factions or {}) end
	G.GetQuestLogRewardFactionInfo = function(index) return unpack(RETAIL[selection].factions[index]) end

	G.GetQuestLogRewardXP = function(questId) return unpack(RETAIL[questId].xp or { 0, 0 }) end
	G.GetQuestLogRewardMoney = function(questId) return RETAIL[questId].money or 0 end
	G.GetNumQuestLogRewards = function(questId) return #(RETAIL[questId].items or {}) end
	G.GetQuestLogRewardInfo = function(index, questId) return unpack(RETAIL[questId].items[index], 1, 6) end
	G.GetNumQuestLogChoices = function(questId) return #(RETAIL[questId].choices or {}) end
	G.GetQuestLogChoiceInfo = function(index, questId) return unpack(RETAIL[questId].choices[index], 1, 4) end
end

---Hovers a quest's title in retail's tracker, as QuestObjectiveTrackerMixin:OnBlockHeaderEnter does: in a group, it
---puts the party's progress on GameTooltip first.
---@param questId number
---@param inGroup boolean?
---@return string? text The tooltip's lines, joined by " | ", or nil when no tooltip is showing.
---@return table block The quest's block.
function quests.HoverBlock(questId, inGroup)
	local G = _G --[[@as table<string, any>]]
	local block = CreateFrame("Frame") --[[@as table]]
	-- The title is the part of a block that's hovered.
	block.HeaderButton = CreateFrame("Button", nil, block)
	block.HeaderButton.IsMouseOver = function() return true end
	tooltipShown = false
	tooltipLines = {}
	if inGroup then
		G.GameTooltip:SetOwner(block, "ANCHOR_PRESERVE")
		G.GameTooltip:SetQuestPartyProgress(questId)
	end
	G.EventRegistry:TriggerEvent("OnQuestBlockHeader.OnEnter", block, questId, inGroup == true)
	return quests.GetTooltip(), block
end

---@return string? text The tooltip's lines, joined by " | ", or nil when no tooltip is showing.
function quests.GetTooltip()
	return tooltipShown and table.concat(tooltipLines, " | ") or nil
end

---Whether the tooltip's zone is in the color saved for a zone the player is in.
---@return boolean
function quests.IsZoneHighlighted()
	local G = _G --[[@as table<string, any>]]
	local color, saved = tooltipColors["Zone"], G.TwintopQOLSaved.questTooltip.inZoneColor
	return color ~= nil and color[1] == saved.r and color[2] == saved.g and color[3] == saved.b
end

---@return string color The tooltip's zone's color, as "r,g,b".
function quests.GetZoneColor()
	return table.concat(tooltipColors["Zone"], ",")
end

---Gives SLOW's item its name, as the server sending the item does.
function quests.LoadSlowItem()
	RETAIL[quests.SLOW].items[1] = { "Misplaced Parcel", 134400, 1, 1, true, 555 }
	RETAIL[quests.SLOW].noRewardData = nil
end

---Takes SLOW's item's name away again.
function quests.UnloadSlowItem()
	RETAIL[quests.SLOW].items[1] = { nil, 134400, 1, nil, nil, 555 }
	RETAIL[quests.SLOW].noRewardData = true
end

---Gives LATE its rewards, as the server sending its reward data does.
function quests.LoadLateRewards()
	RETAIL[quests.LATE].money = 250
	RETAIL[quests.LATE].noRewardData = nil
end

---Installs the Classic clients' quest log, its tracker frame and lines, and the reward functions, which read the
---selected quest and fail when handed a quest. There are none for reputation, as on the real clients.
function quests.InstallClassic()
	local G = _G --[[@as table<string, any>]]
	InstallShared(G)
	G.C_QuestLog.ShouldShowQuestRewards = function() return true end
	G.GetRealZoneText = function() return quests.playerZone end
	-- These clients name a quest's tag through a global, and here have none of the quest log's icons.
	G.GetQuestTagInfo = function(questId)
		for _, entry in ipairs(CLASSIC_LOG) do
			if entry.questId == questId and entry.tag then return unpack(entry.tag) end
		end
		return nil
	end

	G.QuestWatchFrame = CreateFrame("Frame", "QuestWatchFrame")
	for line = 1, 30 do
		CreateFrame("Frame", "QuestWatchLine" .. line, G.QuestWatchFrame)
	end
	G.QuestWatch_Update = function() end
	G.GetNumQuestWatches = function() return #CLASSIC_WATCHES end
	G.GetQuestIndexForWatch = function(watch) return CLASSIC_WATCHES[watch] end
	G.GetNumQuestLeaderBoards = function(logIndex) return CLASSIC_LOG[logIndex].objectives end
	G.GetQuestLogTitle = function(logIndex)
		local entry = CLASSIC_LOG[logIndex]
		if not entry then return nil end
		return entry.title, 10, nil, entry.isHeader == true, false, false, 1, entry.questId
	end
	G.GetQuestLogSelection = function() return selection end
	G.SelectQuestLogEntry = function(logIndex)
		selection = logIndex
		quests.selections[#quests.selections + 1] = logIndex
	end

	---The selected quest, for a reward function called with nothing past its own arguments.
	local function Selected(extraArgs)
		assert(extraArgs == 0, "a reward function was handed a quest; this client's read the selected one")
		return assert(CLASSIC_LOG[selection], "no quest is selected")
	end
	G.GetQuestLogRewardXP = function(...) return Selected(select("#", ...)).xp or 0 end
	G.GetQuestLogRewardMoney = function(...) return Selected(select("#", ...)).money or 0 end
	G.GetNumQuestLogRewards = function(...) return #(Selected(select("#", ...)).items or {}) end
	G.GetQuestLogRewardInfo = function(index, ...) return unpack(Selected(select("#", ...)).items[index], 1, 4) end
	G.GetNumQuestLogChoices = function(...) return #(Selected(select("#", ...)).choices or {}) end
	G.GetQuestLogChoiceInfo = function(index, ...) return unpack(Selected(select("#", ...)).choices[index], 1, 4) end
	-- These clients have no functions for a quest's reputation.
end

---Selects a quest: a quest log entry on the Classic clients or a quest ID on retail, as clicking it in the quest log does.
---@param logIndex number
function quests.Select(logIndex)
	selection = logIndex
end

---@return number selection The selected quest log entry, or on retail the selected quest's ID.
function quests.GetSelection()
	return selection
end

---The frames the addon has laid over the Classic tracker's quests and left showing, in the tracker's order.
---@return table[]
function quests.GetOverlays()
	local G = _G --[[@as table<string, any>]]
	local overlays = {}
	for _, frame in ipairs(G.__harness.frames) do
		if frame.__parent == G.QuestWatchFrame and frame.__scripts.OnEnter and frame:IsShown() then
			overlays[#overlays + 1] = frame
		end
	end
	return overlays
end

---Redraws the Classic tracker and reads which of its lines the frame over one of its quests runs between.
---@param position number The quest's place among the quests the tracker shows.
---@return number? first The line its top is on.
---@return number? last The line its bottom is on.
function quests.GetOverlayLines(position)
	local G = _G --[[@as table<string, any>]]
	local overlay = assert(quests.GetOverlays()[position], "no frame over quest " .. position .. " of the tracker")
	local anchors = {}
	overlay.SetPoint = function(_, point, relativeTo) anchors[point] = relativeTo end
	G.QuestWatch_Update()
	overlay.SetPoint = nil
	local first, last
	for line = 1, 30 do
		if G["QuestWatchLine" .. line] == anchors.TOPLEFT then first = line end
		if G["QuestWatchLine" .. line] == anchors.BOTTOMLEFT then last = line end
	end
	return first, last
end

---Redraws the Classic tracker and hovers the frame over one of its quests.
---@param position number The quest's place among the quests the tracker shows.
---@return string? text The tooltip's lines, joined by " | ", or nil when no tooltip is showing.
function quests.HoverWatch(position)
	local G = _G --[[@as table<string, any>]]
	G.QuestWatch_Update()
	local overlay = assert(quests.GetOverlays()[position], "no frame over quest " .. position .. " of the tracker")
	tooltipShown = false
	tooltipLines = {}
	overlay.__scripts.OnEnter(overlay)
	return quests.GetTooltip()
end

return quests
