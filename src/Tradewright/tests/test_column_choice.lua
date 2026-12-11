-- Run with: lua5.1 tests/test_column_choice.lua (from Tradewright root)
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local failed = 0
local function check(name, cond)
	print((cond and "OK  " or "FAIL ") .. name)
	failed = failed + (cond and 0 or 1)
end

local settings = {}
local pe = {}
function pe:GetSetting(key, default) if settings[key] ~= nil then return settings[key] end return default end
assert(loadfile(root .. "/../Tradewright_UI/src/ui/Tradewright_ColumnChoice.lua"))("Tradewright_UI", pe)

local function ids(columns)
	local out = {}
	for index, column in ipairs(columns) do
		out[index] = column.id
	end
	return table.concat(out, ",")
end

local columns = { { id = "name" }, { id = "price" }, { id = "marketHigh" }, { id = "own", hiddenByDefault = true } }
check("Defaults: rarely needed columns start off", ids(pe:ShownColumns("market", columns)) == "name,price")
settings["columns.market.marketHigh"], settings["columns.market.price"] = true, false
check("The player's choice wins, in the table's order", ids(pe:ShownColumns("market", columns)) == "name,marketHigh")
settings["columns.market.name"] = false
check("The first column always shows", ids(pe:ShownColumns("market", columns)):sub(1, 4) == "name")
local section = pe:ColumnSettingsSection("market", "Market", columns, "note")
check("Settings: a note and a switch per column after the first", #section.items == 4 and section.items[1].kind == "note"
	and section.items[2].path == "columns.market.price" and section.items[4].default == false)

if failed > 0 then
	print(failed .. " column choice check(s) failed")
	os.exit(1)
end
print("All column choice checks passed")
