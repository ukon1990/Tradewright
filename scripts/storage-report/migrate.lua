-- `--migrate`: runs the addon's migration steps on a copy of each saved file, checks that what the
-- addon shows comes out the same, writes the result to a scratch folder and compiles it there.
return function(Report, files, outDir)
	local addon = Report.addon
	local SFL, DP, MS, ML = Report.SFL, addon.DailyPackLogic, addon.MarketSignals, addon.MarketLogic
	local DAY = 24 * 3600

	if not outDir then
		local probe = io.popen("mktemp -d")
		outDir = probe:read("*l")
		probe:close()
	end

	-- Steps get the addon object; a storage key is rebuilt from the region and realm already in the file.
	local function stepContext(globals)
		local prefix = "0:0"
		local auction = globals.TradewrightAuctionDB and globals.TradewrightAuctionDB.auction
		for key in pairs(auction and auction.snapshot and auction.snapshot.items or {}) do
			prefix = key:match("^(%w+:%d+):") or prefix
			break
		end
		addon.BuildAuctionStorageKey = function(_, itemID) return prefix .. ":" .. itemID end
		return addon
	end

	local function timedSteps(name, steps, timings)
		local wrapped = {}
		for version, step in ipairs(steps) do
			wrapped[version] = function(saved, context)
				local started = os.clock()
				step(saved, context)
				timings[#timings + 1] = string.format("%s step %d %.1fs", name, version, os.clock() - started)
			end
		end
		return wrapped
	end

	-- What 1.1.0 showed for an hour: its weighted sum over its quantity, else its last price.
	local function oldHourAverage(bucket)
		local quantity = tonumber(bucket.q or bucket.weightedQty) or 0
		local sum = tonumber(bucket.w or bucket.weightedSum) or 0
		if bucket.a then
			return tonumber(bucket.a)
		end
		return (sum > 0 and quantity > 0) and sum / quantity or tonumber(bucket.l or bucket.last)
	end

	local function compareHours(oldHistory, newHistory, problems)
		for storageKey, byHour in pairs(oldHistory.hourly or {}) do
			local newHours = newHistory.hourly and newHistory.hourly[storageKey] or {}
			for hourKey, bucket in pairs(byHour) do
				local old, new = oldHourAverage(bucket), newHours[hourKey] and ML.HourAverage(newHours[hourKey])
				if old and not (new and math.abs(new - old) < 1) then
					problems[#problems + 1] = string.format("%s hour %s: average %s became %s", storageKey, hourKey, tostring(old), tostring(new))
				end
			end
		end
	end

	local function oldDaysOf(oldHistory, storageKey)
		if oldHistory.daily then
			return oldHistory.daily[storageKey]
		end
		return DP.Unpack(oldHistory.dailyPacked and oldHistory.dailyPacked[storageKey])
	end

	-- Day by day, and the usual price and sales a day the addon works out from them.
	local function compareDays(oldHistory, newHistory, problems, now)
		for storageKey in pairs(oldHistory.daily or oldHistory.dailyPacked or {}) do
			local oldDays = MS.ItemDays(oldDaysOf(oldHistory, storageKey), nil, oldHistory.dailyThrough, now)
			local newDays = MS.ItemDays(DP.Unpack(newHistory.dailyPacked and newHistory.dailyPacked[storageKey]), nil,
				newHistory.dailyThrough, now)
			for day, entry in pairs(oldDays) do
				for field, value in pairs(entry) do
					if not (newDays[day] and newDays[day][field] == value) then
						problems[#problems + 1] = string.format("%s day %d field %s: %s became %s", storageKey, day / DAY, field,
							tostring(value), tostring(newDays[day] and newDays[day][field]))
					end
				end
			end
			local oldUsual, newUsual = MS.UsualPrice(oldDays, now, 14), MS.UsualPrice(newDays, now, 14)
			if (oldUsual and oldUsual.usual) ~= (newUsual and newUsual.usual) then
				problems[#problems + 1] = storageKey .. ": the usual price changed"
			end
		end
	end

	-- Price steps moved from the item ID to the item's listing key; an item without a listing has none.
	local function comparePriceSteps(before, after, problems)
		local byItemID = {}
		for listing, steps in pairs(after.auction.priceSteps or {}) do
			byItemID[tostring(addon.ForeverLogic.ParseItemIDFromStorageKey(listing))] = steps
		end
		local listed = addon.AuctionFormatLogic.BuildItemIndex(after.auction, addon.ForeverLogic.ParseItemIDFromStorageKey)
		for itemID, steps in pairs(before.auction and before.auction.priceSteps or {}) do
			local kept = byItemID[tostring(itemID)]
			if listed[tostring(itemID)] and not (kept and kept.t >= steps.t) then
				problems[#problems + 1] = "price steps of " .. tostring(itemID) .. " are missing or older than before"
			end
		end
	end

	local function compareProfessions(before, after, problems)
		for _, difference in ipairs(addon.RecipeFormatLogic.CompareForReaders(before, after)) do
			problems[#problems + 1] = string.format("%s %s recipe %s %s: %s became %s", tostring(difference.characterKey),
				tostring(difference.skillLineKey), tostring(difference.recipeKey), difference.path, tostring(difference.before),
				tostring(difference.after))
		end
	end

	local function compareAuction(before, after, problems)
		local oldHistory = before.auction and before.auction.history or {}
		local newHistory = after.auction and after.auction.history or {}
		local now = (tonumber(oldHistory.dailyThrough) or 0) + DAY / 2
		compareHours(oldHistory, newHistory, problems)
		compareDays(oldHistory, newHistory, problems, now)
		comparePriceSteps(before, after, problems)
	end

	-- Comparisons per saved global, for the globals whose shape a step changes.
	local COMPARE = {
		TradewrightAuctionDB = compareAuction,
		TradewrightProfessionsDB = compareProfessions,
		TradewrightInventoryDB = addon.InventoryFormatLogic.CompareForReaders,
	}

	local function migrateFile(path)
		local before, after = Report.LoadSavedFile(path), Report.LoadSavedFile(path)
		local problems, timings = {}, {}
		for name, saved in pairs(after) do
			local steps = SFL.STEPS[name]
			if steps and type(saved) == "table" then
				local result = SFL.Migrate(saved, timedSteps(name, steps, timings), stepContext(after))
				if result.failed then
					problems[#problems + 1] = string.format("%s step %d failed: %s", name, result.failed, tostring(result.err))
				elseif COMPARE[name] then
					COMPARE[name](before[name], saved, problems)
				end
			end
		end
		local outPath = outDir .. "/" .. path:match("[^/\\]+$")
		Report.WriteSavedFile(after, outPath)
		local compiles, compileError = Report.Compiles(outPath)
		local count = Report.CountFile(after)
		print(string.format("  %s migrated: %s, %d constants (%.0f %%), %.1f MB, luac5.1 %s%s", path:match("[^/\\]+$"),
			#timings > 0 and table.concat(timings, ", ") or "no steps", count, count / SFL.CONSTANT_LIMIT * 100,
			Report.FileSize(outPath) / 1e6, compiles and "loads" or ("REFUSED: " .. tostring(compileError)),
			#problems > 0 and string.format(", %d differences", #problems) or ", nothing differs"))
		for index = 1, math.min(10, #problems) do
			print("    " .. problems[index])
		end
		return compiles and #problems == 0
	end

	print("Migration check (copies in " .. outDir .. "):")
	local ok = true
	for _, path in ipairs(files) do
		ok = migrateFile(path) and ok
	end
	return ok
end
