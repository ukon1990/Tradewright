-- Run with: lua5.1 tests/test_creature_names.lua (from Tradewright root)
-- Creature names looked up by id (Tradewright_Sources.lua) with the client's tooltip lookup faked:
-- the lookup may be missing, fail, come back empty, waiting or secret; none of that may raise, and a
-- failed look is tried again only after a while.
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

local SECRET = {}
local now, lookups = 1000, 0
-- What the fake lookup answers for an npc id: a name, or a function that does the answering.
local answers = {}
local function tooltipOf(npcID)
	local answer = answers[npcID]
	if type(answer) == "function" then
		return answer()
	end
	return answer and { lines = { { leftText = answer } } } or { lines = {} }
end

_G.time = function() return now end
_G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
_G.issecretvalue = function(value) return value == SECRET end
_G.RETRIEVING_DATA = "Retrieving data"
_G.C_TooltipInfo = {
	GetHyperlink = function(link)
		lookups = lookups + 1
		return tooltipOf(tonumber(link:match("^unit:Creature%-0%-0%-0%-0%-(%d+)%-")))
	end,
}

local pe = { L = setmetatable({}, { __index = function(_, text) return text end }), IS_RETAIL = false }
pe.SOURCE_DATA, pe.SALVAGE_DATA = nil, { forever = {} }
function pe:Now() return now end
function pe:IsSecret(value) return issecretvalue(value) end
for _, file in ipairs({
	"/src/util/Tradewright_SourceLogic.lua", "/src/util/Tradewright_SalvageLogic.lua",
	"/src/util/Tradewright_DensityLogic.lua", "/src/modules/Tradewright_Sources.lua",
}) do
	local chunk, err = loadfile(root .. file)
	assert(chunk, err)
	chunk("Tradewright", pe)
end

local MONK, ZEALOT, WAITING, SECRET_ONE, BROKEN, HIDDEN_LINES = 4540, 4301, 1, 2, 3, 4
answers[MONK] = "Scarlet Monk"
answers[WAITING] = "Retrieving data"
answers[SECRET_ONE] = SECRET
answers[BROKEN] = function() error("lookup failed") end
answers[HIDDEN_LINES] = function() return { lines = SECRET } end

check("Name: the client's name for the id", pe:GetCreatureName(MONK) == "Scarlet Monk")
local before = lookups
pe:GetCreatureName(MONK)
check("Name: a found name is asked for once", lookups == before)

for _, case in ipairs({
	{ "no tooltip line", ZEALOT }, { "still waiting on the server", WAITING }, { "secret text", SECRET_ONE },
	{ "a lookup that raises", BROKEN }, { "secret lines", HIDDEN_LINES },
}) do
	local ok, name = pcall(pe.GetCreatureName, pe, case[2])
	check("No name, no error: " .. case[1], ok and name == nil, name)
end
check("No name for an id that is not a number", pe:GetCreatureName(nil) == nil and pe:GetCreatureName("4540") == nil)

answers[ZEALOT] = "Scarlet Zealot"
before = lookups
check("Retry: a failed look is not repeated right away", pe:GetCreatureName(ZEALOT) == nil and lookups == before)
now = now + 30
check("Retry: tried again after a while", pe:GetCreatureName(ZEALOT) == "Scarlet Zealot")

local CRYPT_FIEND = 8558
_G.TradewrightSourcesDB = { npcs = { [CRYPT_FIEND] = { places = {} } } }
answers[CRYPT_FIEND] = "Crypt Fiend"
pe:GetCreatureName(CRYPT_FIEND)
check("Saved: a found name is kept on the saved NPC", TradewrightSourcesDB.npcs[CRYPT_FIEND].name == "Crypt Fiend")

local SKELETAL, UNKNOWN_ONE = 7341, 7342
TradewrightSourcesDB.npcs[SKELETAL] = { places = {} }
TradewrightSourcesDB.npcs[UNKNOWN_ONE] = { places = {} }
TradewrightSourcesDB.npcs["name:Old Vendor"] = { places = {} }
answers[SKELETAL] = "Skeletal Summoner"
check("Pass: names every unnamed NPC it can, counts the rest", pe:NameUnnamedNpcs() == 1
	and TradewrightSourcesDB.npcs[SKELETAL].name == "Skeletal Summoner")

_G.C_TooltipInfo = nil
check("No lookup in the client: no name, no error", pe:GetCreatureName(9999) == nil)

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All creature name checks passed")
