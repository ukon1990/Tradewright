local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The leveling route's rows for what lifts a skill cap: training at a trainer, a book to buy or a
-- quest to do. The steps come from GetRankSteps (see ProfessionStepLogic).

local ROW_NAME = { trainer = L["Train the next rank"], book = L["Buy %s"], quest = L["Quest: %s"] }
local BUTTON_LABEL = { trainer = L["Trainer"], book = L["Vendor"], quest = L["Quest"] }
local NPC_LABEL = { trainer = L["Taught by"], book = L["Sold by"], quest = L["Starts at"] }

local HINT = {
	no_trainer = L["No trainer has been seen offering this rank. Higher ranks are taught by few trainers; "]
		.. L["open one that does and it is remembered."],
	no_place = L["The exact spot is not known, so there is no waypoint."],
	skill = L["Your skill is too low to train this rank yet."],
}
local WAY_HINT = {
	trainer = L["Press Trainer to show the way to the nearest one."],
	book = L["Press Vendor to show the way to the nearest one."],
	quest = L["Press Quest to show the way to where it starts."],
}

local CartLogic = Tradewright.CartLogic

local UNKNOWN_TRAINING = { kind = "trainer", trainers = {} }

-- Shown before the row's name, so a rank step is told apart from a craft at a glance. The game's own
-- quest-giver "!" and trainer icons, which every client has.
local KIND_ICON = {
	trainer = "Interface\\GossipFrame\\TrainerGossipIcon",
	book = "Interface\\Icons\\INV_Misc_Book_08",
	quest = "Interface\\GossipFrame\\AvailableQuestIcon",
}

-- The client's own name where it has one (in the player's language), else the shipped English one.
local function trainingName(pe, training)
	if training.kind == "book" and training.itemID then
		return pe:GetItemDisplayName(training.itemID)
	end
	local title = training.questID and C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(training.questID)
	return title or training.name
end

-- Whether any NPC that gives the rank can be pointed to. A trainer met in an instance has no position.
local function hasPlace(training)
	for _, place in pairs(training.trainers) do
		if place.mapID and place.x then
			return true
		end
	end
	return false
end

-- Why the row's button is off: "no_trainer" (nobody known to go to), "no_place" (where is not known), "skill" (a trainer asks for more
-- skill than the player has), or nil. A book can be bought, and a quest's items gathered, ahead of time.
local function blockedBy(route, training)
	if not next(training.trainers) then
		return "no_trainer"
	elseif not hasPlace(training) then
		return "no_place"
	elseif training.kind == "trainer" and (training.skillRequired or 0) > route.fromSkill then
		return "skill"
	end
	return nil
end

-- "done" or "in_log"; nil for a quest not taken, or a client without the calls.
local function questState(questID)
	if not (questID and C_QuestLog) then
		return nil
	elseif C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(questID) then
		return "done"
	end
	return C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(questID) and "in_log" or nil
end
local QUEST_STATE_TEXT = { done = L["Done"], in_log = L["In your quest log"] }

-- What a quest still asks the character to bring: `{ { itemID, quantity, unitPrice } }`, counting
-- what the bags and bank hold. `unitPrice` is the auction price, nil when there is none.
local function itemsStillNeeded(pe, training)
	local needed = {}
	for _, item in ipairs(training.items or {}) do
		local held = pe.GetAuctionCartEffectiveHave and pe:GetAuctionCartEffectiveHave(item.itemID) or 0
		if held < item.quantity then
			local unitPrice = pe.ResolveReagentUnitPrice and pe:ResolveReagentUnitPrice(item.itemID) or nil
			needed[#needed + 1] = { itemID = item.itemID, quantity = item.quantity - held, unitPrice = unitPrice }
		end
	end
	return needed
end

-- What the items still needed cost at auction, and whether every one of them has a price.
local function auctionCost(needed)
	local total, allPriced = 0, true
	for _, item in ipairs(needed) do
		total = total + (item.unitPrice or 0) * item.quantity
		allPriced = allPriced and item.unitPrice ~= nil
	end
	return total, allPriced
end

local function detailText(pe, route, training)
	if not training.name then
		return string.format(L["at a %s trainer"], route.professionName or "profession")
	end
	local parts = { training.kind == "trainer" and trainingName(pe, training) or next(training.trainers) }
	parts[#parts + 1] = training.skillRequired and string.format(L["skill %d"], training.skillRequired) or nil
	parts[#parts + 1] = training.level and string.format(L["level %d"], training.level) or nil
	parts[#parts + 1] = QUEST_STATE_TEXT[questState(training.questID)]
	return table.concat(parts, " · ")
end

-- A quest's cost is what its items still cost at auction; training and books cost their price.
local function rowCost(training, needed)
	local cost = (training.cost or 0) + auctionCost(needed)
	return cost > 0 and cost or nil
end

-- The row's button: once the quest is in the log, it buys the items the quest still asks for (by then
-- the player knows where it is); otherwise it shows the way. Sets `action`, `actionLabel`, `learnBlockedBy`.
local function setAction(pe, row)
	local training = row.training
	if row.needed[1] and pe.AddCartLine and questState(training.questID) == "in_log" then
		row.action, row.primaryAction = "buy", true
	else
		row.action, row.actionLabel, row.learnBlockedBy = "trainer", BUTTON_LABEL[training.kind], blockedBy(row.route, training)
	end
	return row
end

--- One table row for a step that lifts a skill cap.
function Tradewright:RankStepRow(route, step, index, isNextStep)
	local training = step.training or UNKNOWN_TRAINING
	local needed = itemsStillNeeded(self, training)
	return setAction(self, {
		_rowIdentity = index, kind = "rankCap", route = route, training = training, needed = needed, icon = KIND_ICON[training.kind],
		skillText = tostring(step.skill), name = string.format(ROW_NAME[training.kind], trainingName(self, training) or ""),
		detailText = detailText(self, route, training) .. (isNextStep and L[" · next step"] or ""),
		cost = rowCost(training, needed),
	})
end

-- Units of `itemID` this character's open cart lines still have to buy. A second Buy then adds only
-- what those lines do not already cover.
local function stillInCart(pe, itemID, characterKey)
	local cart = pe:GetCurrentCart(false)
	local units = 0
	for _, line in pairs(cart and cart.lines or {}) do
		if line.itemId == itemID and line.characterName == characterKey and CartLogic.IsOpen(line) then
			units = units + math.max(0, line.quantity - (line.bought or 0))
		end
	end
	return units
end

-- Puts the items a quest still needs in the shopping cart, for this character. Returns how many
-- cart lines were added.
local function addNeededToCart(pe, needed)
	local characterKey, added = pe:GetCharacterKey(), 0
	for _, item in ipairs(needed) do
		local quantity = item.quantity - stillInCart(pe, item.itemID, characterKey)
		if quantity > 0 and pe:AddCartLine({ kind = "item", itemId = item.itemID, quantity = quantity, characterName = characterKey }) then
			added = added + 1
		end
	end
	return added
end

--- Puts the items a quest row still needs in the shopping cart, for this character.
function Tradewright:AddRankStepItemsToCart(row)
	local name = trainingName(self, row.training)
	self:PrintMessage(string.format(addNeededToCart(self, row.needed) > 0 and L["Added what %s still needs to the shopping cart."]
		or L["The shopping cart already holds what %s needs."], name))
end

--- Puts in the shopping cart what the quests the route passes before `toSkill` still need, the ones
--- not done yet: queuing the route that far means doing them too. Returns how many cart lines were added.
function Tradewright:AddRouteQuestItemsToCart(route, toSkill)
	local added = 0
	for _, step in ipairs(route.steps) do
		local training = step.kind == "rankCap" and step.training
		if training and training.items and step.skill < toSkill and questState(training.questID) ~= "done" then
			added = added + addNeededToCart(self, itemsStillNeeded(self, training))
		end
	end
	return added
end

--- Points the way to whoever gives the rank.
function Tradewright:ShowRankStepWaypoint(row)
	self:ShowRecipeTrainerWaypoint(trainingName(self, row.training), row.training.trainers, row.training.kind)
end

local function addFact(pe, label, value)
	local muted = pe:GetTooltipTheme().textMuted
	GameTooltip:AddDoubleLine(label, value, muted.r, muted.g, muted.b, 1, 1, 1)
end

-- Each item the quest asks for, with how many are still missing and what they cost at auction.
local function addItems(pe, row)
	local missing = {}
	for _, item in ipairs(row.needed) do
		missing[item.itemID] = item
	end
	for _, item in ipairs(row.training.items or {}) do
		local label = string.format("%d %s", item.quantity, pe:GetItemDisplayName(item.itemID))
		local short = missing[item.itemID]
		local value = not short and L["have them"]
			or string.format(L["%d to get · %s"], short.quantity, short.unitPrice and pe:FormatCopperShort(short.unitPrice * short.quantity) or L["no auction price"])
		addFact(pe, L["Bring"], label .. ": " .. value)
	end
end

local function addRequirements(pe, training)
	if training.skillRequired then
		addFact(pe, L["Needs skill"], tostring(training.skillRequired))
	end
	if training.level then
		addFact(pe, L["Needs level"], tostring(training.level))
	end
	if (training.cost or 0) > 0 then
		addFact(pe, L["Costs"], pe:FormatCopperShort(training.cost))
	end
	local state = QUEST_STATE_TEXT[questState(training.questID)]
	if state then
		addFact(pe, L["Quest"], state)
	end
end

-- "Karolek in Orgrimmar" for each NPC that gives the rank.
local function addNpcs(pe, training)
	for name, place in pairs(training.trainers) do
		local zone = place.zone and place.zone ~= "" and (" in " .. place.zone) or ""
		addFact(pe, NPC_LABEL[training.kind], name .. zone)
	end
end

--- The tooltip of a step that lifts a skill cap.
function Tradewright:ShowRankStepTooltip(rowFrame, row)
	local training, muted = row.training, self:GetTooltipTheme().textMuted
	GameTooltip:SetOwner(rowFrame, "ANCHOR_LEFT")
	GameTooltip:SetText(trainingName(self, training) or row.name, 1, 0.82, 0)
	GameTooltip:AddLine(string.format(L["Your skill stops at %s until you do this."], row.skillText), muted.r, muted.g, muted.b, true)
	addRequirements(self, training)
	addItems(self, row)
	addNpcs(self, training)
	local hint = row.action == "buy" and L["Press Buy to add the missing items to the shopping list."]
		or HINT[row.learnBlockedBy] or WAY_HINT[training.kind]
	GameTooltip:AddLine(hint, muted.r, muted.g, muted.b, true)
	GameTooltip:Show()
end
