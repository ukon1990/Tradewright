-- Run with: lua5.1 tests/test_forever_tocs.lua (from Tradewright root)
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."
local addonsRoot = root .. "/.."
local repoRoot = addonsRoot .. "/.."

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

local modules = {
	{ "Tradewright", "Tradewright.toc" },
	{ "Tradewright_AuctionData", "Tradewright_AuctionData.toc" },
	{ "Tradewright_Professions", "Tradewright_Professions.toc" },
	{ "Tradewright_Inventory", "Tradewright_Inventory.toc" },
	{ "Tradewright_UI", "Tradewright_UI.toc" },
	{ "Tradewright_Bags", "Tradewright_Bags.toc" },
	{ "Tradewright_Data", "Tradewright_Data.toc" },
}

for _, m in ipairs(modules) do
	local path = addonsRoot .. "/" .. m[1] .. "/" .. m[2]
	local f = io.open(path, "r")
	check(m[1] .. " toc opens", f ~= nil, path)
	if f then
		local toc = f:read("*a")
		f:close()
		check(m[1] .. " camelot", toc:find("AllowLoadGameType: camelot", 1, true) ~= nil)
		check(m[1] .. " not standard-only", toc:find("AllowLoadGameType: standard", 1, true) == nil)
		check(m[1] .. " Blizzard_Professions not hard Dep", not toc:match("## Dependencies:[^\n]*Blizzard_Professions"))
		if m[1] == "Tradewright_UI" then
			check("UI TOC lists MarketUI", toc:find("Tradewright_MarketUI.lua", 1, true) ~= nil)
			check("UI TOC lists TabOrder", toc:find("Tradewright_TabOrder.lua", 1, true) ~= nil)
		end
	end
end

-- Flavor TOCs: the client picks <Addon>_<Flavor>.toc over <Addon>.toc.
-- Only Interface / AllowLoadGameType may differ; file lists and other headers must match.
local function readFile(path)
	local f = io.open(path, "r")
	if not f then return nil end
	local s = f:read("*a")
	f:close()
	return s
end

local function stripFlavorHeaders(toc)
	return (toc:gsub("## Interface:[^\n]*\n", ""):gsub("## AllowLoadGameType:[^\n]*\n", ""))
end

-- package.json holds the interface numbers per flavor; `npm run interface` writes them into the TOCs.
local packageJson = readFile(repoRoot .. "/package.json")
local function packageInterface(flavor)
	local list = packageJson and packageJson:match('"' .. flavor .. '"%s*:%s*%[([^%]]*)%]')
	return list and "## Interface: " .. list:gsub("%s", ""):gsub(",", ", ")
end
local forever, retail = packageInterface("forever"), packageInterface("retail")
check("package.json has the interface numbers", forever ~= nil and retail ~= nil)

local function interfaceLine(toc)
	return toc:match("## Interface:[^\r\n]*")
end

local flavors = {
	{ suffix = "_Forever", interface = forever, gameType = "camelot" },
	{ suffix = "_Camelot", interface = forever, gameType = "camelot" },
	{ suffix = "_Mainline", interface = retail, gameType = "standard" },
}

for _, m in ipairs(modules) do
	local base = readFile(addonsRoot .. "/" .. m[1] .. "/" .. m[2])
	check(m[2] .. " Interface as package.json", base and interfaceLine(base) == forever, base and interfaceLine(base))
	for _, fl in ipairs(flavors) do
		local name = m[1] .. fl.suffix .. ".toc"
		local toc = readFile(addonsRoot .. "/" .. m[1] .. "/" .. name)
		check(name .. " exists", toc ~= nil)
		if toc and base then
			check(name .. " Interface as package.json", interfaceLine(toc) == fl.interface, interfaceLine(toc))
			check(name .. " " .. fl.gameType, toc:find("## AllowLoadGameType: " .. fl.gameType, 1, true) ~= nil)
			check(name .. " in sync with " .. m[2], stripFlavorHeaders(toc) == stripFlavorHeaders(base))
		end
	end
end

-- AGENTS + skills present
-- One version everywhere: the release zip is named after package.json, the game shows the TOC's.
local version = packageJson and packageJson:match('"version"%s*:%s*"([^"]+)"')
check("package.json has a version", version ~= nil)
for _, m in ipairs(modules) do
	local base = readFile(addonsRoot .. "/" .. m[1] .. "/" .. m[2])
	local tocVersion = base and base:match("## Version:%s*([^\r\n]+)")
	check(m[2] .. " version " .. tostring(version), tocVersion == version, tocVersion)
end

local agents = io.open(repoRoot .. "/AGENTS.md", "r")
check("AGENTS.md exists", agents ~= nil)
if agents then agents:close() end

local skill = io.open(repoRoot .. "/.agents/skills/wow-addon-issue-work/focus/auction-forever.md", "r")
check("auction-forever focus exists", skill ~= nil)
if skill then skill:close() end

if failed > 0 then
	print(string.format("%d failure(s)", failed))
	os.exit(1)
end
print("All forever TOC checks passed")
