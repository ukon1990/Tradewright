-- `--project <days>`: adds generated scan days to a migrated copy of the auction file, using the
-- addon's own store, rollup and trim code, and reports how full the file gets. One full scan a day
-- at noon. How often a scan brings a price the file has not seen is measured from the file's own
-- hourly history; such an item's price moves about 5 %, the others keep one of their recent prices.
return function(Report, files, projectDays)
	local DAY, HOUR = 24 * 3600, 3600
	local PRICE_MOVE = 0.05
	local RECENT_PRICES = 3
	local REPORT_EVERY_DAYS = 30

	-- New different prices per scanned item and day, over the days after the first that scanned at
	-- least half as many items as the busiest day (a partial scan says little).
	local function newPriceRate(hourly)
		local byDay = {}
		for storageKey, byHour in pairs(hourly or {}) do
			for hourKey, bucket in pairs(byHour) do
				local day = math.floor((tonumber(hourKey) or 0) / DAY)
				byDay[day] = byDay[day] or { items = {}, prices = {} }
				byDay[day].items[storageKey] = true
				for _, field in ipairs({ "m", "x", "l" }) do
					if bucket[field] then
						byDay[day].prices[bucket[field]] = true
					end
				end
			end
		end
		local days, busiest = {}, 0
		for day, seen in pairs(byDay) do
			seen.count = 0
			for _ in pairs(seen.items) do
				seen.count = seen.count + 1
			end
			busiest = math.max(busiest, seen.count)
			days[#days + 1] = day
		end
		table.sort(days)
		local known, newTotal, itemTotal = {}, 0, 0
		for index, day in ipairs(days) do
			local seen = byDay[day]
			for price in pairs(seen.prices) do
				if index > 1 and seen.count * 2 >= busiest and not known[price] then
					newTotal = newTotal + 1
				end
				known[price] = true
			end
			if index > 1 and seen.count * 2 >= busiest then
				itemTotal = itemTotal + seen.count
			end
		end
		return itemTotal > 0 and newTotal / itemTotal or 0.5
	end

	local auctionPath
	for _, path in ipairs(files) do
		if path:match("Tradewright_AuctionData%.lua$") then
			auctionPath = path
		end
	end
	if not auctionPath then
		print("Projection: no Tradewright_AuctionData.lua in the folder")
		return
	end

	local globals = Report.LoadSavedFile(auctionPath)
	local saved = globals.TradewrightAuctionDB
	local newRate = newPriceRate(saved.auction.history and saved.auction.history.hourly)
	local firstKey = next(saved.auction.snapshot.items or {}) or "3:1:1"
	local region, realm = firstKey:match("^(%w+):(%d+):")
	local clock = { now = 0 }
	local pe = Report.LoadAuctionAddon(region, tonumber(realm), clock)
	Report.SFL.Migrate(saved, Report.SFL.STEPS.TradewrightAuctionDB, pe)
	TradewrightAuctionDB = saved
	pe.db = { auction = saved.auction, settings = { auction = { historyRetentionDays = pe.HOURLY_RETENTION_DEFAULT_DAYS } } }

	-- Items as the last full scan saw them: storage key parts and price.
	local items = {}
	for root, isCommodity in pairs({ items = false, commodities = true }) do
		for storageKey, entry in pairs(saved.auction.snapshot[root] or {}) do
			local itemKey = isCommodity and storageKey:match("^%w+:(%d+)$") or storageKey:match("^%w+:%d+:(.+)$")
			if itemKey and tonumber(entry.p) then
				items[#items + 1] = { itemKey = itemKey, itemID = tonumber(itemKey:match("^%d+")), isCommodity = isCommodity,
					price = tonumber(entry.p), recent = { tonumber(entry.p) }, quantity = math.max(1, tonumber(entry.q) or 1) }
			end
		end
	end
	math.randomseed(25)
	local function nextPrice(item)
		if math.random() >= newRate then
			return item.recent[math.random(#item.recent)]
		end
		local move = math.sqrt(-2 * math.log(math.random())) * math.cos(2 * math.pi * math.random()) * PRICE_MOVE
		local price = math.max(1, math.floor(item.price * math.exp(move) + 0.5))
		table.insert(item.recent, 1, price)
		item.recent[RECENT_PRICES + 1] = nil
		return price
	end

	local startDay = math.floor((tonumber(saved.auction.history.dailyThrough) or os.time()) / DAY) * DAY
	print(string.format("Projection: %d items, one full scan a day, %.2f new prices per item a day (measured from the file)",
		#items, newRate))
	local started = os.clock()
	for day = 1, projectDays do
		clock.now = startDay + day * DAY + 12 * HOUR
		for _, item in ipairs(items) do
			item.price = nextPrice(item)
			pe:RecordAuctionObservation({ itemID = item.itemID, itemKey = item.itemKey, isCommodity = item.isCommodity,
				marketLow = item.price, sampleSize = item.quantity, seenAt = clock.now, source = "replicate_full" })
			-- Price steps: the cheapest listing and the item's recent prices above it.
			local levels = { { item.price, item.quantity } }
			for _, price in ipairs(item.recent) do
				pe.MarketSignals.AddPriceStep(levels, price, 1, 8)
			end
			pe:SavePriceSteps(item.itemID, levels, clock.now)
		end
		clock.now = clock.now + DAY / 2
		pe:RollupDailyAuctionHistory()
		pe:TrimAuctionHistoryNow()
		if day % REPORT_EVERY_DAYS == 0 or day == projectDays then
			-- The item index is rebuilt at load and left out at logout (PrepareAuctionDataForSave).
			local count = Report.SFL.CountConstants(globals, nil, nil, { [saved.auction.indexes.byItemID or {}] = true })
			print(string.format("  day %3d: %d constants (%.0f %% of the limit)  [%.0fs]", day, count,
				count / Report.SFL.CONSTANT_LIMIT * 100, os.clock() - started))
		end
	end
	pe:PrepareAuctionDataForSave()
	print("  what fills it:")
	for index, row in ipairs(Report.SectionCosts(globals, 4)) do
		if index <= 8 then
			print(string.format("    %-60s %8d found only here", row.section:sub(1, 60), row.only))
		end
	end
	local outPath = os.tmpname()
	Report.WriteSavedFile(globals, outPath)
	print(string.format("  after %d days: %.1f MB, luac5.1 %s", projectDays, Report.FileSize(outPath) / 1e6,
		Report.Compiles(outPath) and "loads" or "REFUSED"))
	os.remove(outPath)
end
