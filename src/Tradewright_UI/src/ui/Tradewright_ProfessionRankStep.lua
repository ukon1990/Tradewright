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

local UNKNOWN_TRAINING = { kind = "trainer", trainers = {} }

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

local function detailText(pe, route, training)
	if not training.name then
		return string.format(L["at a %s trainer"], route.professionName or "profession")
	end
	local parts = { training.kind == "trainer" and trainingName(pe, training) or next(training.trainers) }
	parts[#parts + 1] = training.skillRequired and string.format(L["skill %d"], training.skillRequired) or nil
	parts[#parts + 1] = training.level and string.format(L["level %d"], training.level) or nil
	return table.concat(parts, " · ")
end

--- One table row for a step that lifts a skill cap.
function Tradewright:RankStepRow(route, step, index, isNextStep)
	local training = step.training or UNKNOWN_TRAINING
	return {
		_rowIdentity = index, kind = "rankCap", route = route, training = training, skillText = tostring(step.skill),
		name = string.format(ROW_NAME[training.kind], trainingName(self, training) or ""),
		detailText = detailText(self, route, training) .. (isNextStep and L[" · next step"] or ""),
		cost = (training.cost or 0) > 0 and training.cost or nil,
		action = "trainer", actionLabel = BUTTON_LABEL[training.kind], learnBlockedBy = blockedBy(route, training),
	}
end

--- Points the way to whoever gives the rank.
function Tradewright:ShowRankStepWaypoint(row)
	self:ShowRecipeTrainerWaypoint(trainingName(self, row.training), row.training.trainers, row.training.kind)
end

local function addFact(pe, label, value)
	local muted = pe:GetTooltipTheme().textMuted
	GameTooltip:AddDoubleLine(label, value, muted.r, muted.g, muted.b, 1, 1, 1)
end

-- "Done" or "In your quest log"; nil for a quest not taken, or a client without the calls.
local function questState(questID)
	if not (questID and C_QuestLog) then
		return nil
	elseif C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(questID) then
		return L["Done"]
	end
	return C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(questID) and L["In your quest log"] or nil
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
	for _, item in ipairs(training.items or {}) do
		addFact(pe, L["Bring"], string.format("%d %s", item.quantity, pe:GetItemDisplayName(item.itemID)))
	end
	local state = questState(training.questID)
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
	addNpcs(self, training)
	GameTooltip:AddLine(HINT[row.learnBlockedBy] or WAY_HINT[training.kind], muted.r, muted.g, muted.b, true)
	GameTooltip:Show()
end
