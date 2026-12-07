local _, Tradewright = ...

--- Pure helper for the Get started steps a new player goes through. No WoW API.
local StartLogic = {}
Tradewright.StartLogic = StartLogic

-- A usual price needs scans on this many different days; deals and Opportunities build on it.
StartLogic.SCAN_DAYS_NEEDED = 5

--- Where the player stands, from `status = { hasFullScan, hasAppPrices, hasProfessionScan, scanDays }`:
--- The app's prices stand in for the player's own scans.
--- `{ steps = { { id, done } }, doneCount, nextIndex }`. Steps are in the order they are shown;
--- `nextIndex` is the first open one, nil when every step is done.
function StartLogic.Progress(status)
	local steps = {
		{ id = "fullScan", done = status.hasFullScan == true or status.hasAppPrices == true },
		{ id = "professionScan", done = status.hasProfessionScan == true },
		{ id = "scanDays", done = status.hasAppPrices == true
			or (tonumber(status.scanDays) or 0) >= StartLogic.SCAN_DAYS_NEEDED },
	}
	local progress = { steps = steps, doneCount = 0 }
	for index, step in ipairs(steps) do
		if step.done then
			progress.doneCount = progress.doneCount + 1
		elseif not progress.nextIndex then
			progress.nextIndex = index
		end
	end
	return progress
end

--- Whether to print the one chat line about the desktop app, from `status = { hasFullScan,
--- hasAppData, shown }`. Only after a first full scan, so the player already knows what prices are
--- for; never with the app's data loaded, and never twice.
function StartLogic.ShouldHintApp(status)
	return status.hasFullScan == true and status.hasAppData ~= true and status.shown ~= true
end

return StartLogic
