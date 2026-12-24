-- Run with: lua5.1 tests/test_market_rows.lua (from Tradewright root)
-- The Market tab's rows are built in background work and kept: one build at a time, the last rows on
-- screen until a newer build ends, and a new build only once the listings or the known names change.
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

local pe = { ForeverLogic = {} }
for _, path in ipairs({ "/src/util/Tradewright_ForeverLogic.lua", "/src/util/Tradewright_MarketLogic.lua",
	"/../Tradewright_UI/src/ui/Tradewright_MarketRows.lua" }) do
	local chunk, err = loadfile(root .. path)
	assert(chunk, err)
	chunk("Tradewright", pe)
end

-- Background work runs to its end when the test says so; GiveWay never pauses it here.
local jobs, revision, nameRevision, redraws, classOptionsFor = {}, 1, 1, {}, nil
local items = { ["3:1084:2589"] = { p = 15, q = 7, n = 2, t = 50 }, ["3:1084:2592"] = { p = 40, q = 1, n = 1, t = 60 } }
function pe:RunInBackground(work, done)
	local routine = coroutine.create(work)
	jobs[#jobs + 1] = function()
		local ok, result
		repeat
			ok, result = coroutine.resume(routine)
			assert(ok, result)
		until coroutine.status(routine) == "dead"
		done(result)
	end
end
function pe.GiveWay() end
function pe:BuildItemClassOptions(rows) classOptionsFor = rows end
function pe:InitAuctionDB() return {} end
function pe:GetMarketListingsKey() return revision, "3:1084", "index" end
function pe:GetMarketListings() return {}, items end
function pe:GetItemNameRevision() return nameRevision end
local loaded = { [2589] = "Linen Cloth", [2592] = "Wool Cloth", [4306] = "Silk Cloth" }
function pe:ItemNamePlaceholder(itemID) return "#" .. itemID end
function pe:GetItemDisplayName(itemID) return loaded[itemID] or self:ItemNamePlaceholder(itemID) end
local namesAsked, timers, windowShown = {}, {}, true
function pe:LoadItemNames(itemIDs) namesAsked = itemIDs end
rawset(_G, "C_Timer", { After = function(_, callback) timers[#timers + 1] = callback end })
local function runTimer() table.remove(timers, 1)() end
function pe:Trim(text) return text end
function pe:RefreshMarketTab(noRebuild) redraws[#redraws + 1] = noRebuild or false end
local function finishJobs()
	local waiting = jobs
	jobs = {}
	for _, job in ipairs(waiting) do
		job()
	end
end

-- Rows before sorting: one per item, named, with the lower-case name searches and sorts read.
local unsorted = pe.MarketLogic.MarketRows({}, items, { resolveName = function(id) return "Item " .. id end })
local byID = {}
for _, row in ipairs(unsorted) do
	byID[row.itemID] = row
end
check("MarketRows: one named row per item", #unsorted == 2 and byID[2589].name == "Item 2589" and byID[2589].sortName == "item 2589")
local pauses = 0
pe.MarketLogic.MarketRows({}, items, { yield = function() pauses = pauses + 1 end })
check("MarketRows: gives way after every listing and every row", pauses == 4, pauses)

local rows, building = pe:CollectMarketBrowserRows()
check("First open: no rows yet, a build runs", #rows == 0 and building == true and #jobs == 1)
pe:CollectMarketBrowserRows()
check("First open: asking again starts no second build", #jobs == 1)
finishJobs()
check("Build done: the tab redraws without starting another", #redraws == 1 and redraws[1] == true)
rows, building = pe:CollectMarketBrowserRows()
check("Build done: every row, nothing building", #rows == 2 and building == false and #jobs == 0)
check("Build done: the filter's class choices were worked out in it", classOptionsFor == rows)
check("Kept: the same rows again", pe:CollectMarketBrowserRows() == rows and #jobs == 0)

pe.ui = { marketSearchBox = { GetText = function() return "wool" end } }
check("Search: narrows the kept rows", #pe:CollectMarketBrowserRows() == 1 and #jobs == 0)
pe.ui = { marketSearchBox = { GetText = function() return "nothing like it" end } }
local matches, _, total = pe:CollectMarketBrowserRows()
check("Search without a match: the priced items are still counted", #matches == 0 and total == 2)
pe.ui = nil

revision = 2
check("Redraw without rebuild: outdated rows stay, nothing starts", #pe:CollectMarketBrowserRows(true) == 2 and #jobs == 0)
rows, building = pe:CollectMarketBrowserRows()
check("New scan: the last rows stay on screen while the build runs", #rows == 2 and building == true and #jobs == 1)
items["3:1084:4306"] = { p = 99, q = 1, n = 1, t = 70 }
finishJobs()
check("New scan: the new rows once built", #pe:CollectMarketBrowserRows() == 3)

nameRevision = 2
pe:CollectMarketBrowserRows()
check("A newly known item name builds the rows again", #jobs == 1)
finishJobs()

-- Unnamed rows are handed to the background loading; loaded items redraw the open tab, once a while.
loaded[4306] = nil
revision, redraws = 3, {}
pe:CollectMarketBrowserRows()
pe:RedrawMarketForLoadedItems()
pe:RedrawMarketForLoadedItems()
check("Loaded items: one redraw waits for all of them", #timers == 1)
pe.ui = { mainFrame = { IsShown = function() return windowShown end } }
runTimer()
check("Loaded items: the redraw waits while rows are built", #redraws == 0 and #timers == 1)
finishJobs()
check("Unnamed rows: only they are loaded in the background", #namesAsked == 1 and namesAsked[1] == 4306)
redraws = {}
runTimer()
check("Loaded items: the open tab redraws and may build again", redraws[1] == false)
windowShown, redraws = false, {}
pe:RedrawMarketForLoadedItems()
runTimer()
check("Loaded items: a closed window is left alone", #redraws == 0)

nameRevision = 3
pe:CollectMarketBrowserRows()
nameRevision = 4
finishJobs()
pe:CollectMarketBrowserRows()
check("A name learned while rows are built calls for another build", #jobs == 1)

if failed > 0 then
	print(failed .. " market rows check(s) failed")
	os.exit(1)
end
print("All market rows checks passed")
