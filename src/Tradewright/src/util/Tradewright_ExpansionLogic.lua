local _, Tradewright = ...

--- Which expansion an item or a recipe belongs to, as the filter tags the Crafts, Inventory, Market
--- and auction tabs share. Expansions are numbered like LE_EXPANSION_* (0 Classic ... 11 Midnight).
--- No WoW API.
local ExpansionLogic = {}
Tradewright.ExpansionLogic = ExpansionLogic

-- Filter tag of each expansion; TAGS[expansion + 1]. Saved filter selections hold these strings.
ExpansionLogic.TAGS = { "classic", "tbc", "wrath", "cata", "mop", "wod", "legion", "bfa", "sl", "df", "tww", "midnight" }

-- How the data file packs an item run's expansion: one character per run (see Tradewright_ExpansionData.lua).
local EXPANSION_CHARS = "0123456789ab"

--- Filter tag of an expansion number, nil when it is not one (Classic clients report 254).
function ExpansionLogic.TagOf(expansionID)
	local expansion = tonumber(expansionID)
	return expansion and ExpansionLogic.TAGS[expansion + 1] or nil
end

-- Index of the last run starting at or before itemID, or nil when itemID comes before the first.
local function runIndex(starts, itemID)
	local low, high, found = 1, #starts, nil
	while low <= high do
		local middle = math.floor((low + high) / 2)
		if starts[middle] <= itemID then
			found, low = middle, middle + 1
		else
			high = middle - 1
		end
	end
	return found
end

--- Expansion number of an item from the shipped runs (`data` = Tradewright.EXPANSION_DATA), nil
--- when the game files it under none or the ID lies past the last run (an item newer than the data).
function ExpansionLogic.ItemExpansion(data, itemID)
	itemID = tonumber(itemID)
	local starts = data and data.itemRunStart
	if not (itemID and starts) or itemID >= starts[#starts] then
		return nil
	end
	local index = runIndex(starts, itemID)
	local char = index and data.itemRunExpansion:sub(index, index)
	local position = char and EXPANSION_CHARS:find(char, 1, true)
	return position and position - 1 or nil
end

local function listsCategoryID(node, categoryID)
	for _, childID in ipairs(node.subCategoryIDs or {}) do
		if tonumber(childID) == categoryID then
			return true
		end
	end
	return false
end

-- The tier line of the category `categoryID` inside `node`, `line` being the nearest tier line above it.
local function findTierLine(node, categoryID, baseLine, line)
	local own = tonumber((node.info or {}).skillLineID)
	if own and own ~= baseLine then
		line = own
	end
	if tonumber(node.categoryID) == categoryID or listsCategoryID(node, categoryID) then
		return line
	end
	for _, child in ipairs(node.subCategories or {}) do
		local found = findTierLine(child, categoryID, baseLine, line)
		if found then
			return found
		end
	end
	return nil
end

--- Skill line of the profession tier holding a recipe's category ("Khaz Algar Designs"), from the
--- category tree a scan stores. One scan keeps every tier of a profession, so the tier comes from
--- the recipe's own category. Categories below a tier header carry the profession's base line, which
--- is skipped. nil when the category is not in the tree or sits under no tier.
function ExpansionLogic.RecipeTierLine(professionData, categoryID)
	categoryID = tonumber(categoryID)
	if type(professionData) ~= "table" or not categoryID then
		return nil
	end
	local baseLine = tonumber(professionData.skillLineID)
	for _, entry in ipairs(professionData.categories or {}) do
		local line = findTierLine(entry, categoryID, baseLine, nil)
		if line then
			return line
		end
	end
	return nil
end
