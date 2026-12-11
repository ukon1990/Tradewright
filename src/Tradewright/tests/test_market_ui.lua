-- Run with: lua5.1 tests/test_market_ui.lua (from Tradewright root)
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

local settings = {}
local pe = { ui = {} }
local NOW = 1000 * 3600
function pe:Now() return NOW end
function pe:GetSetting(key, default) if settings[key] ~= nil then return settings[key] end return default end
local chunk, err = loadfile(root .. "/../Tradewright_UI/src/ui/Tradewright_MarketUI.lua")
assert(chunk, err)
chunk("Tradewright_UI", pe)
local marketLogic = assert(loadfile(root .. "/src/util/Tradewright_MarketLogic.lua"))
marketLogic("Tradewright", pe)

-- Chart series: a listing not seen in 48 hours keeps its newest 48 points, table rows newest first
local points = {}
for i = 1, 50 do
	points[i] = { at = i, last = i * 10, min = (i % 2 == 0) and i or nil, qty = i }
end
points[50].last = nil
points[50].avg = 7
local series, recent = pe:BuildMarketChartSeries(points)
check("keeps the newest 48 hours", #series.primary == 48 and series.primary[1].at == 3 and series.primary[48].at == 50)
check("price falls back to average", series.primary[48].value == 7, series.primary[48].value)
check("minimum series skips hours without one", #series.secondary == 24, #series.secondary)
check("quantity per hour", series.quantity[1].value == 3)
check("table rows newest first with identity", recent[1].at == 50 and recent[1]._rowIdentity == 1 and recent[48].at == 3)
local HOUR = 3600
local spread = { { at = NOW - 150 * HOUR, last = 1 }, { at = NOW - 140 * HOUR, last = 2 } }
for hour = 47, 0, -1 do
	spread[#spread + 1] = { at = NOW - hour * HOUR, last = 3 }
end
series = pe:BuildMarketChartSeries(spread)
check("48h is the last 48 hours: scans days older are left out", #series.primary == 48 and series.primary[1].at == NOW - 47 * HOUR)
series, recent = pe:BuildMarketChartSeries({})
check("no history gives empty series", #series.primary == 0 and #recent == 0)
series = pe:BuildMarketChartSeries({ { at = 1 } })
check("hour without prices charts zero", series.primary[1].value == 0 and series.quantity[1].value == 0)

-- Sort
local key, asc = pe:GetMarketSort()
check("default sort by name ascending", key == "name" and asc == true)
settings["market.sortColumn"], settings["market.sortAsc"] = "price", false
key, asc = pe:GetMarketSort()
check("saved sort before the table exists", key == "price" and asc == false)
pe.ui.marketTable = { sortKey = "qty", sortAsc = true }
key, asc = pe:GetMarketSort()
check("table sort wins", key == "qty" and asc == true)
pe.ui.marketTable = { sortKey = "qty" }
key, asc = pe:GetMarketSort()
check("table without direction uses saved direction", key == "qty" and asc == false)

-- Chart ranges: each longer range shows once the history reaches past the next shorter one.
chunk = assert(loadfile(root .. "/../Tradewright_UI/src/ui/Tradewright_MarketChart.lua"))
chunk("Tradewright_UI", pe)
local logic = assert(loadfile(root .. "/src/util/Tradewright_MarketLogic.lua"))
logic("Tradewright", pe)
local DAY, now = 86400, 1000 * 86400
local function ranges(daysBack)
	local shown = pe.MarketChartRanges(daysBack and now - daysBack * DAY, now)
	local ids = {}
	for _, id in ipairs({ "hours", "d14", "d90", "y1" }) do
		if shown[id] then
			ids[#ids + 1] = id
		end
	end
	return table.concat(ids, ",")
end
check("no history: 48 hours only", ranges(nil) == "hours", ranges(nil))
check("exactly 48 hours: no 14 days yet", ranges(2) == "hours", ranges(2))
check("over 48 hours: 14 days", ranges(3) == "hours,d14", ranges(3))
check("over 14 days: 90 days", ranges(15) == "hours,d14,d90", ranges(15))
check("over 90 days: 1 year", ranges(91) == "hours,d14,d90,y1", ranges(91))

if failed > 0 then
	print(failed .. " market UI check(s) failed")
	os.exit(1)
end
print("All market UI checks passed")
