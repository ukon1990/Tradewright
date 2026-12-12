local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Builds the Crafts tab rows: evaluates every learned recipe in chunks and caches the result until inputs change.

local schematicMaxQuality = Tradewright.CraftQuality.schematicMaxQuality

local function boolToken(value)
	return value and "1" or "0"
end

local function getCraftEvaluationSettings(self)
	return {
		scenario = tostring(self:GetSetting("crafts.scenario", "default")),
		sourceMode = tostring(self:GetSetting("crafts.reagentSourceMode", "owned_first")),
		costBasis = tostring(self:GetSetting("crafts.costBasis", "auto")),
		saleBasis = tostring(self:GetSetting("crafts.saleBasis", "auto")),
		auctionCut = self:GetAuctionCut(),
		metricRange = tostring(self:GetSetting("inventory.metricRange", "30d")),
		economyShowColumns = self:GetSetting("inventory.economyShowColumns", true) ~= false,
		currentCharacterKey = self:GetCharacterKey(),
	}
end

local function getCraftEvaluationCacheKey(self, settings)
	local state = self:GetState()
	return table.concat({
		tostring(state.dataRevision or 0),
		settings.scenario,
		settings.sourceMode,
		settings.costBasis,
		settings.saleBasis,
		tostring(settings.auctionCut),
		settings.metricRange,
		boolToken(settings.economyShowColumns),
	}, "|")
end

local function buildCraftCostEstimateIndex(rows)
	local index = {}
	for _, row in ipairs(rows or {}) do
		local outputItemID = tonumber(row.outputItemID)
		local matCost = tonumber(row.matCost)
		if outputItemID and matCost then
			local current = index[outputItemID]
			if not current or matCost < (tonumber(current.estimatedMaterialCost) or math.huge) then
				index[outputItemID] = {
					itemID = outputItemID,
					estimatedMaterialCost = matCost,
					confidence = row.confidence or "medium",
					source = "crafts_engine",
					rowKey = row.rowKey,
				}
			end
		end
	end
	return index
end

-- While recipes are worked out, the Crafts tab redraws its progress note this many times.
local PROGRESS_REDRAWS = 10

-- A recipe the player knows and the profession window still lists.
-- A learned recipe that makes something to sell. An enchant cast on gear (Forever) makes nothing.
local function recipeCanBeCrafted(self, professionData, recipeData)
	local info = self:RecipeDataInfo(recipeData)
	return info ~= nil and info.learned ~= false and not self:IsReplacedRecipeRank(professionData, recipeData)
		and not Tradewright.CraftReagentPlan.enchantCastOnGear(recipeData)
end

local function collectCraftEvalWorkList(self)
	local list = {}
	for characterKey, characterData in pairs(self.db.characters or {}) do
		for _, professionData in pairs(characterData.professions or {}) do
			for rid, recipeData in pairs(self:GetProfessionRecipes(professionData)) do
				local recipeID = tonumber(rid) or rid
				if recipeCanBeCrafted(self, professionData, recipeData) then
					list[#list + 1] = { characterKey, professionData, recipeID, recipeData }
				end
			end
		end
	end
	return list
end

local function applyCraftEvalWorkItem(self, settings, workItem, byKey, roiIndex)
	local characterKey, professionData, recipeID, recipeData = workItem[1], workItem[2], workItem[3], workItem[4]
	local maxQ = schematicMaxQuality(recipeData)
	for targetQ = 1, maxQ do
		local eval = self:EvaluateCraftScenario(characterKey, professionData, recipeID, recipeData, {
			scenario = settings.scenario,
			sourceMode = settings.sourceMode,
			costBasis = settings.costBasis,
			saleBasis = settings.saleBasis,
			targetQualityIndex = targetQ,
		})
		if eval and eval.outputItemID then
			local outItem = eval.outputItemID
			local rowKey = tostring(recipeID) .. ":" .. tostring(outItem) .. ":Q" .. tostring(eval.qualityIndex or targetQ)
			local bucket = byKey[rowKey]
			if not bucket then
				bucket = {
					rowKey = rowKey,
					recipeID = eval.recipeID,
					recipeSpellID = eval.recipeSpellID,
					outputItemID = outItem,
					recipeName = eval.recipeName,
					outputName = self:GetItemDisplayName(outItem),
					displayName = self:GetItemDisplayName(outItem),
					sourceRecipeName = eval.recipeName,
					outputIcon = eval.outputIcon,
					skillLineID = professionData.skillLineID,
					professionName = professionData.professionName,
					expansionTag = eval.expansionTag,
					categoryID = eval.categoryID,
					categoryName = eval.categoryName,
					qualityIndex = eval.qualityIndex,
					perChar = {},
				}
				byKey[rowKey] = bucket
			end
			bucket.perChar[characterKey] = eval
			bucket.outputIcon = bucket.outputIcon or eval.outputIcon
			bucket.categoryName = bucket.categoryName or eval.categoryName
			bucket.qualityIndex = eval.qualityIndex or bucket.qualityIndex

			if characterKey == settings.currentCharacterKey then
				local matCost = tonumber(eval.matCost)
				local saleUnit = tonumber(eval.saleNet or eval.saleGross)
				local profit = tonumber(eval.profit)
				local roi = tonumber(eval.roi)
				if matCost and matCost > 0 and saleUnit and saleUnit > 0 and profit and roi then
					local candidate = {
						itemID = outItem,
						recipeID = eval.recipeID,
						recipeSpellID = eval.recipeSpellID,
						recipeName = eval.recipeName,
						qualityIndex = tonumber(eval.qualityIndex),
						materialCost = matCost,
						saleUnit = saleUnit,
						outputQty = math.max(1, tonumber(eval.outputQty) or 1),
						profit = profit,
						potentialROI = roi,
					}
					local current = roiIndex[outItem]
					if not current or candidate.potentialROI > (tonumber(current.potentialROI) or -math.huge) then
						roiIndex[outItem] = candidate
					end
				end
			end
		end
	end
end

-- Profitable and priced, but the character cannot craft it yet (missing reagents).
local function isGoldLocked(evaluation)
	return (evaluation.profit or 0) > 0 and not evaluation.canCraftNow and not evaluation.matMissingPrice
		and evaluation.qualityReachable ~= false
end

-- The character whose evaluation makes the most profit (any one when none is priced), and that evaluation.
local function bestEvaluation(perChar)
	local bestChar, bestProfit
	for characterKey, evaluation in pairs(perChar) do
		local profit = evaluation.profit
		if profit ~= nil and (bestProfit == nil or profit > bestProfit) then
			bestChar, bestProfit = characterKey, profit
		end
	end
	bestChar = bestChar or next(perChar)
	return bestChar, bestChar and perChar[bestChar]
end

-- Most profit first, rows without a price last; then by output and recipe name.
local function compareCraftRows(a, b)
	local pa, pb = a.profit, b.profit
	if pa == nil and pb == nil then
		return tostring(a.outputName) < tostring(b.outputName)
	end
	if pa == nil or pb == nil then
		return pb == nil
	end
	if pa ~= pb then
		return pa > pb
	end
	if tostring(a.outputName) ~= tostring(b.outputName) then
		return tostring(a.outputName) < tostring(b.outputName)
	end
	return tostring(a.recipeName) < tostring(b.recipeName)
end

-- `yield`, when given, is called after each row (RunInBackground's coroutine.yield): each reads its
-- output's price history.
local function finalizeCraftOpportunityRowsFromBuckets(self, settings, byKey, roiIndex, yield)
	local rows = {}
	local histMemo = {}
	for _, bucket in pairs(byKey) do
		if yield then
			yield()
		end
		local bestChar, best = bestEvaluation(bucket.perChar)
		if best then
			local hist = self:GetItemHistoryStatsMemo(bucket.outputItemID, "market", settings.metricRange, histMemo)
			local stale = not best.saleGross
			local thin = (hist.count or 0) < 2
			local badges = {}
			if stale then badges[#badges + 1] = "no_price" end
			if thin and not stale then badges[#badges + 1] = "thin_history" end
			if best.matMissingPrice then badges[#badges + 1] = "missing_mats_price" end
			if best.qualityReachable == false then
				badges[#badges + 1] = best.concentrationNeeded and "needs_concentration" or "rank_unreachable"
			end
			if best.canCraftNow then badges[#badges + 1] = "craftable" end
			if isGoldLocked(best) then badges[#badges + 1] = "gold_locked" end
			if best.requiredTargetReagent then
				badges[#badges + 1] = best.requiredTargetReagentAuto and "target_auto" or "target_selected"
			end
			if settings.scenario == "concentration" and (tonumber(best.concentrationCost) or 0) > 0 then badges[#badges + 1] = "concentration" end

			bucket.bestCharacterKey = bestChar
			bucket.profit = best.profit
			bucket.roi = best.roi
			bucket.matCost = best.matCost
			bucket.outOfPocketMatCost = best.outOfPocketMatCost
			bucket.fullMatCost = best.fullMatCost
			bucket.saleNet = best.saleNet
			bucket.saleSource = best.saleSource
			bucket.qualityIndex = best.qualityIndex
			bucket.coverage = best.coverage
			bucket.canCraftNow = best.canCraftNow
			bucket.qualityReachable = best.qualityReachable
			bucket.matMissingPrice = best.matMissingPrice
			bucket.profitPerConcentration = best.profitPerConcentration
			bucket.concentrationCost = best.concentrationCost
			bucket.concentrationNeeded = best.concentrationNeeded
			bucket.concentrationSkillShortfall = best.concentrationSkillShortfall
			bucket.outputQty = best.outputQty
			bucket.badges = badges
			bucket.enchantUsesVellum = best.enchantUsesVellum
			bucket.requiredTargetReagent = best.requiredTargetReagent
			bucket.requiredTargetReagentItemID = best.requiredTargetReagentItemID
			bucket.requiredTargetReagentAuto = best.requiredTargetReagentAuto
			bucket.sourceRecipeName = bucket.recipeName
			bucket.freshnessNote = best.concentrationNeeded and L["Needs concentration"]
				or (best.qualityReachable == false and L["Target rank unreachable"] or (stale and L["No auction price"] or (thin and L["Thin AH history"] or "OK")))
			bucket.confidence = self:ResolveCraftConfidenceState(best, "scan_row")
			rows[#rows + 1] = bucket
		end
	end

	table.sort(rows, compareCraftRows)
	return rows, buildCraftCostEstimateIndex(rows), roiIndex
end

local function commitCraftOpportunityCache(self, settings, cacheKey, rows, costIndex, roiIndex)
	local state = self:GetState()
	if state.craftsEvaluationCacheKey ~= cacheKey then
		state.craftsEvaluationRevision = (state.craftsEvaluationRevision or 0) + 1
	end
	state.craftsEvaluationCacheKey = cacheKey
	state.craftOpportunityRowsCacheKey = cacheKey
	state.craftOpportunityRows = rows
	state.craftOpportunityCostIndexCacheKey = cacheKey
	state.craftOpportunityCostIndex = costIndex
	state.craftOpportunityRoiIndexCacheKey = cacheKey
	state.craftOpportunityRoiIndex = roiIndex
	state.craftOpportunityRoiIndexCharacterKey = settings.currentCharacterKey
end

local function runCraftOpportunityFullSync(self, settings, cacheKey, workList)
	local byKey, roiIndex = {}, {}
	for i = 1, #workList do
		applyCraftEvalWorkItem(self, settings, workList[i], byKey, roiIndex)
	end
	local rows, costIndex, roiFinal = finalizeCraftOpportunityRowsFromBuckets(self, settings, byKey, roiIndex)
	commitCraftOpportunityCache(self, settings, cacheKey, rows, costIndex, roiFinal)
	return rows
end

-- Who called, for the debug log. debugstack is the game's own; the Lua debug library is not there.
local function callerChain()
	local stack = debugstack and debugstack(3, 3, 0) or ""
	return (stack:gsub("\n", " < "))
end

-- Names why a running evaluation was thrown away, so repeated recalculation can be traced from the debug log.
local function logCraftEvalDropped(self, reason, detail)
	self:DebugLog("CRAFTS", "craft evaluation thrown away: " .. reason, { detail })
end

-- The running evaluation's progress, which the Crafts tab shows: its recipes and the next one's index.
local function clearCraftEvalProgress(state)
	state.craftEvalInProgress = false
	state.craftEvalWorkList = nil
	state.craftEvalIdx = nil
end

-- Stops a running evaluation: a new generation makes it stop at its next recipe.
local function abortCraftEvalAsyncBuild(state, self, reason, detail)
	if not state.craftEvalInProgress then
		return
	end
	if reason then
		logCraftEvalDropped(self, reason, detail)
	end
	state.craftEvalAsyncGen = (state.craftEvalAsyncGen or 0) + 1
	clearCraftEvalProgress(state)
end

-- The rows shown while they are worked out again, so the table does not empty out on every price refresh.
local function rememberStaleCraftRows(state)
	state.craftOpportunityRowsStale = state.craftOpportunityRows or state.craftOpportunityRowsStale
end

function Tradewright:InvalidateCraftOpportunityCaches()
	local state = self:GetState()
	if self:IsDebugEnabled() then -- the caller chain is only worth reading the stack for when it is shown
		self:DebugLog("CRAFTS", "craft caches invalidated", { callerChain() })
	end
	abortCraftEvalAsyncBuild(state)
	self:InvalidateLevelingRoute()
	state.craftsEvaluationCacheKey = nil
	state.craftOpportunityRowsCacheKey = nil
	state.craftOpportunityCostIndexCacheKey = nil
	state.craftOpportunityRoiIndexCacheKey = nil
	rememberStaleCraftRows(state)
	state.craftOpportunityRows = nil
	state.craftOpportunityCostIndex = nil
	state.craftOpportunityRoiIndex = nil
end

local function refreshCraftsTab(self)
	if self.RefreshCraftsTabIfVisible then
		self:RefreshCraftsTabIfVisible()
	end
end

-- Stores the rows of a finished evaluation, or starts again when its inputs changed meanwhile.
local function finishCraftEval(self, settings, targetKey, result)
	local state = self:GetState()
	local currentKey = getCraftEvaluationCacheKey(self, getCraftEvaluationSettings(self))
	if currentKey ~= targetKey then
		abortCraftEvalAsyncBuild(state, self, "inputs changed before it finished", targetKey .. " -> " .. currentKey)
		C_Timer.After(0, function()
			Tradewright:BuildCraftOpportunityRows()
		end)
		return
	end
	commitCraftOpportunityCache(self, settings, targetKey, result.rows, result.costIndex, result.roiIndex)
	self:DebugLog("CRAFTS", "craft evaluation done", { string.format("%d rows, key %s", #result.rows, targetKey) })
	clearCraftEvalProgress(state)
	refreshCraftsTab(self)
end

-- Works out every recipe of `workList` in the background (RunInBackground), one recipe at a time. It
-- stops when a newer evaluation or InvalidateCraftOpportunityCaches raised the generation.
local function evaluateCraftsInBackground(self, settings, cacheKey, workList)
	local state = self:GetState()
	local gen = state.craftEvalAsyncGen
	local redrawEvery = math.max(1, math.ceil(#workList / PROGRESS_REDRAWS))
	self:RunInBackground(function()
		local byKey, roiIndex = {}, {}
		for index, workItem in ipairs(workList) do
			coroutine.yield()
			if gen ~= state.craftEvalAsyncGen then
				return nil
			end
			applyCraftEvalWorkItem(self, settings, workItem, byKey, roiIndex)
			state.craftEvalIdx = index + 1
			if index % redrawEvery == 0 then
				refreshCraftsTab(self)
			end
		end
		local rows, costIndex, roiFinal = finalizeCraftOpportunityRowsFromBuckets(self, settings, byKey, roiIndex, coroutine.yield)
		return { rows = rows, costIndex = costIndex, roiIndex = roiFinal }
	end, function(result)
		if gen ~= state.craftEvalAsyncGen then
			return
		end
		if result then
			finishCraftEval(self, settings, cacheKey, result)
		else
			clearCraftEvalProgress(state) -- it failed, and the game shows the error
		end
	end, "Craft evaluation")
end

function Tradewright:BuildCraftOpportunityRows(opts)
	opts = type(opts) == "table" and opts or {}
	self:InitDB()
	local state = self:GetState()
	local settings = getCraftEvaluationSettings(self)
	local cacheKey = getCraftEvaluationCacheKey(self, settings)
	if state.craftOpportunityRowsCacheKey == cacheKey and type(state.craftOpportunityRows) == "table" then
		return state.craftOpportunityRows
	end
	if state.craftEvalInProgress and state.craftEvalTargetCacheKey == cacheKey and not opts.forceSync then
		return state.craftOpportunityRowsStale or state.craftOpportunityRows or {}
	end
	abortCraftEvalAsyncBuild(state, self, "a newer evaluation started", tostring(state.craftEvalTargetCacheKey) .. " -> " .. cacheKey)
	local workList = collectCraftEvalWorkList(self)
	if opts.forceSync or #workList == 0 then
		return runCraftOpportunityFullSync(self, settings, cacheKey, workList)
	end
	state.craftEvalAsyncGen = (state.craftEvalAsyncGen or 0) + 1
	state.craftEvalInProgress, state.craftEvalTargetCacheKey = true, cacheKey
	state.craftEvalWorkList, state.craftEvalIdx = workList, 1
	rememberStaleCraftRows(state)
	self:DebugLog("CRAFTS", "craft evaluation starts", { string.format("%d recipes, key %s", #workList, cacheKey) })
	evaluateCraftsInBackground(self, settings, cacheKey, workList)
	return state.craftOpportunityRowsStale or {}
end

local function rowOfRecipe(rows, recipeID, outputItemID)
	for _, row in ipairs(rows) do
		if tonumber(row.outputItemID) == outputItemID
			and (tonumber(row.recipeID) == recipeID or tonumber(row.recipeSpellID) == recipeID) then
			return row
		end
	end
	return nil
end

-- One work item per character that can craft the recipe.
local function collectRecipeWorkList(self, recipeID)
	local list = {}
	for characterKey, characterData in pairs(self.db.characters or {}) do
		for _, professionData in pairs(characterData.professions or {}) do
			local storageKey, recipeData = self:FindStoredRecipe(professionData, recipeID)
			if recipeData and recipeCanBeCrafted(self, professionData, recipeData) then
				list[#list + 1] = { characterKey, professionData, tonumber(storageKey) or storageKey, recipeData }
			end
		end
	end
	return list
end

--- The craft row of one recipe's output, as the Crafts tab would show it (best crafter, each
--- character's evaluation), or nil. Taken from the Crafts rows while those are up to date. Otherwise
--- only this recipe is evaluated: the profession window asks on every redraw, and evaluating every
--- recipe of every character there froze the game after each bag change.
function Tradewright:FindCraftOpportunityRowForRecipe(recipeID, outputItemID)
	recipeID, outputItemID = tonumber(recipeID), tonumber(outputItemID)
	if not recipeID or not outputItemID then
		return nil
	end
	self:InitDB()
	local state = self:GetState()
	local settings = getCraftEvaluationSettings(self)
	if state.craftOpportunityRowsCacheKey == getCraftEvaluationCacheKey(self, settings) and type(state.craftOpportunityRows) == "table" then
		return rowOfRecipe(state.craftOpportunityRows, recipeID, outputItemID)
	end
	local byKey, roiIndex = {}, {}
	for _, workItem in ipairs(collectRecipeWorkList(self, recipeID)) do
		applyCraftEvalWorkItem(self, settings, workItem, byKey, roiIndex)
	end
	return rowOfRecipe(finalizeCraftOpportunityRowsFromBuckets(self, settings, byKey, roiIndex), recipeID, outputItemID)
end
