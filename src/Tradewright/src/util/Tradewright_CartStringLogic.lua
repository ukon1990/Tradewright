local _, Tradewright = ...

--- The copy strings of the website's cart ("TW2", older "TW1") and pasting one into a saved cart.
--- Part of CartLogic (Tradewright_CartLogic.lua, loaded first); no WoW API.
-- TW2:<gameVersion>:<regionNumber>:<marketKey>:<groups>|<lines>
--   group: <uid>,<budgetCopper>,<name>    line: <uid>,<groupUid>,<i|c>,<itemId>,<recipeId>,<petSpeciesId>,
--   <quantity>,<characterName>,<maxPriceCopper>
-- TW1:<gameVersion>:<regionNumber>:<realmSlug>:<lines>
--   line: <i|c>,<itemId>,<recipeId>,<petSpeciesId>,<quantity>,<characterName>,<maxPriceCopper>,<lineId>
-- Lists are joined by ";", fields by ","; "%", ",", ";", ":" and "|" inside a field are "%XX".
local CartLogic = Tradewright.CartLogic

-- TW1 line ids are not the website's uids: a pasted TW1 line always gets a new uid in MergePaste.
local TW1_UID = "tw1"

local function unescape(text)
	return (text:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end))
end

local function splitFields(text)
	local fields = {}
	for field in (text .. ","):gmatch("([^,]*),") do
		fields[#fields + 1] = unescape(field)
	end
	return fields
end

local function lineFromFields(fields, version)
	if version == 1 then
		if #fields ~= 8 then
			return nil
		end
		return CartLogic.NormalizedLine({ uid = TW1_UID, kind = fields[1], itemId = fields[2], recipeId = fields[3],
			petSpeciesId = fields[4], quantity = fields[5], characterName = fields[6], maxPriceCopper = fields[7] })
	end
	if #fields ~= 9 then
		return nil
	end
	return CartLogic.NormalizedLine({ uid = fields[1], groupUid = fields[2], kind = fields[3], itemId = fields[4],
		recipeId = fields[5], petSpeciesId = fields[6], quantity = fields[7], characterName = fields[8],
		maxPriceCopper = fields[9] })
end

local function parseLines(parsed, text)
	for lineText in text:gmatch("[^;]+") do
		local line = lineFromFields(splitFields(lineText), parsed.version)
		if line then
			parsed.lines[#parsed.lines + 1] = line
		else
			parsed.skipped = parsed.skipped + 1
		end
	end
end

local function parseGroups(parsed, text)
	for groupText in text:gmatch("[^;]+") do
		local fields = splitFields(groupText)
		local uid = CartLogic.ValidUid(fields[1])
		if uid and #fields == 3 then
			parsed.groups[#parsed.groups + 1] = { uid = uid, budgetCopper = CartLogic.PositiveNumber(fields[2]),
				name = fields[3] ~= "" and fields[3] or nil }
		end
	end
end

--- Reads a copy string of the website. Returns `{ version = 1 | 2, gameVersion, region (number),
--- marketKey (TW2) | realmSlug (TW1), groups, lines, skipped }` (lines in the saved shape, without
--- names; `skipped` counts lines that could not be read), or nil when the text is no cart string.
function CartLogic.ParseCartString(text)
	-- An EditBox returns a pasted "|" as "||" (WoW's escape character); the string escapes it in names.
	text = tostring(text or ""):gsub("||", "|"):gsub("^%s+", ""):gsub("%s+$", "")
	local version, gameVersion, region, place, rest = text:match("^TW([12]):([^:]*):(%d*):([^:]*):(.*)$")
	if not version then
		return nil
	end
	local parsed = { version = tonumber(version), gameVersion = gameVersion, region = tonumber(region),
		groups = {}, lines = {}, skipped = 0 }
	if parsed.version == 1 then
		parsed.realmSlug = unescape(place)
		parseLines(parsed, rest)
		return parsed
	end
	parsed.marketKey = unescape(place)
	local groupsText, linesText = rest:match("^([^|]*)|(.*)$")
	if not groupsText then
		return nil
	end
	parseGroups(parsed, groupsText)
	parseLines(parsed, linesText)
	return parsed
end

--- The characters a parsed string names that `known` (a set of lower-case "Name-Realm") lacks.
function CartLogic.UnknownCharacters(parsed, known)
	local unknown, seen = {}, {}
	for _, line in ipairs(parsed.lines) do
		local name = line.characterName
		if name and not known[name:lower()] and not seen[name:lower()] then
			seen[name:lower()] = true
			unknown[#unknown + 1] = name
		end
	end
	return unknown
end

local function mergePastedGroup(cart, pasted, now)
	local group = cart.groups[pasted.uid] or { uid = pasted.uid }
	cart.groups[pasted.uid] = group
	group.name, group.removedAt = pasted.name or group.name, nil
	if group.budgetCopper ~= pasted.budgetCopper then
		CartLogic.SetBudget(group, pasted.budgetCopper, now)
	end
end

local PASTED_FIELDS = { "groupUid", "kind", "itemId", "recipeId", "petSpeciesId", "quantity", "characterName", "maxPriceCopper" }

-- A known line takes the pasted fields; `updatedAt` moves only when something changed, and a line
-- bought in full is done.
local function updateLine(line, pasted, now)
	local changed = line.removedAt ~= nil
	for _, field in ipairs(PASTED_FIELDS) do
		changed = changed or line[field] ~= pasted[field]
		line[field] = pasted[field]
	end
	if changed then
		line.removedAt, line.updatedAt = nil, now
		line.doneAt = line.doneAt or (tonumber(line.bought) or 0) >= line.quantity and now or nil
	end
	return changed
end

-- A pasted line ready to merge: a character not on this account becomes any character, and a TW1
-- line gets a new uid.
local function prepared(cart, parsed, pasted, opts)
	if pasted.characterName and opts.known and not opts.known[pasted.characterName:lower()] then
		pasted.characterName = nil
	end
	if parsed.version == 1 then
		pasted.uid = CartLogic.NewUid(cart.lines, opts.now, opts.randomNumber or 0)
	end
	return pasted
end

--- Merges a parsed copy string into `cart` by uid. A line the cart has takes the string's fields
--- (and is no longer removed); a new one is added with origin "game"; lines the string does not
--- name stay. TW1 lines always come in as new lines. `opts`: `{ now, randomNumber, nameOf(itemId),
--- known }`: a character missing from `known` (see UnknownCharacters) becomes any character.
--- Returns how many lines were added and updated.
function CartLogic.MergePaste(cart, parsed, opts)
	for _, group in ipairs(parsed.groups) do
		mergePastedGroup(cart, group, opts.now)
	end
	local added, updated = 0, 0
	for _, pasted in ipairs(parsed.lines) do
		pasted = prepared(cart, parsed, pasted, opts)
		local line = cart.lines[pasted.uid]
		if not line then
			pasted.origin, pasted.updatedAt = "game", opts.now
			pasted.name = pasted.name or (opts.nameOf and opts.nameOf(pasted.itemId))
			cart.lines[pasted.uid] = pasted
			added = added + 1
		elseif updateLine(line, pasted, opts.now) then
			updated = updated + 1
		end
	end
	return added, updated
end
