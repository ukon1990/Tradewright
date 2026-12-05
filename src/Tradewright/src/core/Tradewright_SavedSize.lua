local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- How full each saved file is against what the game can load (SavedFormatLogic.CountConstants).
-- Counting a big file takes a moment, so it runs in a coroutine spread over frames.
local SFL = Tradewright.SavedFormatLogic

-- Time a background count may take each frame, in milliseconds.
local FRAME_BUDGET_MS = 8
-- The saved globals of each saved file, as `/tw storage` lists them. One file's globals share one
-- chunk when the game loads it, so they are counted together.
local SAVED_FILES = {
	{ file = "Tradewright", globals = { "TradewrightDB", "TradewrightLastExport", "TradewrightSourcesDB", "TradewrightCartDB" } },
	{ file = "Tradewright_AuctionData", globals = { "TradewrightAuctionDB" } },
	{ file = "Tradewright_Professions", globals = { "TradewrightProfessionsDB" } },
	{ file = "Tradewright_Inventory", globals = { "TradewrightInventoryDB" } },
}

local function now()
	return debugprofilestop and debugprofilestop() or 0
end

--- Runs `work` as a coroutine a few milliseconds each frame; `done(result)` gets what it returns,
--- or nil when it raised an error. `work` gives way by calling coroutine.yield (CountConstants does
--- when handed it). Saved tables can change between frames; a count then is a little off, which
--- the margins of the size guard allow for.
function Tradewright:RunInBackground(work, done)
	local routine = coroutine.create(work)
	local function step()
		local started = now()
		repeat
			local ok, result = coroutine.resume(routine)
			if not ok then
				self:DebugLog("Saved", "background work failed", { tostring(result) })
				if done then
					done(nil)
				end
				return
			end
			if coroutine.status(routine) == "dead" then
				if done then
					done(result)
				end
				return
			end
		until now() - started > FRAME_BUDGET_MS
		C_Timer.After(0, step)
	end
	step()
end

--- Constants the saved file holding `globalNames` costs. Call inside RunInBackground: it gives way
--- every few thousand values. Tables the addon keeps only in memory (`UnsavedTables`) are left out.
function Tradewright:CountSavedGlobals(globalNames)
	local globals = {}
	for _, name in ipairs(globalNames) do
		globals[name] = _G[name]
	end
	return SFL.CountConstants(globals, nil, coroutine.yield, self:UnsavedTables())
end

--- Tables inside saved globals that are left out of the file at logout, as a set.
function Tradewright:UnsavedTables()
	local unsaved = {}
	local auction = self.db and self.db.auction
	local index = type(auction) == "table" and type(auction.indexes) == "table" and auction.indexes.byItemID
	if index then
		unsaved[index] = true
	end
	return unsaved
end

--- The last counted share of the limit for a module's saved file (see SAVED_FILES), or nil.
function Tradewright:GetSavedFileShare(file)
	local shares = self:GetState().savedFileShares
	return shares and shares[file]
end

function Tradewright:SetSavedFileShare(file, share)
	local state = self:GetState()
	state.savedFileShares = state.savedFileShares or {}
	state.savedFileShares[file] = share
end

local function printShares(pe, counts)
	for _, entry in ipairs(SAVED_FILES) do
		local count = counts[entry.file]
		if count then
			pe:PrintMessage(string.format(L["%s: %d%% of what the game can load (%s different values)."], entry.file,
				math.floor(SFL.ShareOfLimit(count) * 100 + 0.5), pe:FormatNumberGrouped(count)))
		end
	end
end

--- `/tw storage`: one chat line per saved file with how full it is.
function Tradewright:PrintSavedFileShares()
	self:PrintMessage(L["Counting the saved data…"])
	self:RunInBackground(function()
		local counts = {}
		for _, entry in ipairs(SAVED_FILES) do
			if _G[entry.globals[1]] ~= nil then
				counts[entry.file] = self:CountSavedGlobals(entry.globals)
				self:SetSavedFileShare(entry.file, SFL.ShareOfLimit(counts[entry.file]))
			end
		end
		return counts
	end, function(counts)
		if counts then
			printShares(self, counts)
		end
	end)
end
