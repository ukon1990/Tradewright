local Tradewright = select(2, ...)

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The two browse modes of the Routes view, for a player who does not know what to farm: every item
-- looted ("items") and every mob and node looted ("targets"), best worth a loot first, filtered by
-- zone, kind and what counts for this character (Tradewright_FarmRouteData.lua). A row's side pane
-- shows where to get it and can follow its spots or open an item's routes.

local GAP = 12
local PAD = 10
local DETAIL_WIDTH = 320
local FILTER_WIDTH = 140
local SEARCH_WIDTH = 170

local WAY_TEXT = {
	kill = L["drop"], pickpocket = L["Pick Pocket"], chest = L["chest"],
	skinning = L["Skinning"], mining = L["Mining"], herbalism = L["Herbalism"],
}
-- The Pick Pocket icon, shown before a mob a rogue can pick the pocket of.
local PICKPOCKET_MARK = "|TInterface\\Icons\\INV_Misc_Bag_11:14:14|t "
local KIND_TEXT = { mob = L["Mob"], node = L["Node"], chest = L["Chest"] }
local TYPE_TEXT = { trade = L["Trade goods"], gear = L["Gear"], junk = L["Junk"], other = L["Other"] }

-- Where you are (named, so a wrong place shows), all zones, each zone something was looted in
-- ("map:<mapID>"), then each dungeon run ("dungeon:<instanceID>").
local function zoneChoices(pe)
	local here = pe:GetMapName(pe:GetPlayerPlace().mapID)
	local choices = {
		{ value = "here", label = here and string.format(L["Zone: where you are (%s)"], here) or L["Zone: where you are"] },
		{ value = "all", label = L["Zone: all zones"] },
	}
	for _, zone in ipairs(pe:GetBrowseZones()) do
		choices[#choices + 1] = { value = "map:" .. zone.mapID, label = string.format(L["Zone: %s"], zone.name) }
	end
	for _, dungeon in ipairs(pe:GetDungeons()) do
		choices[#choices + 1] = { value = "dungeon:" .. dungeon.instanceID, label = string.format(L["Zone: %s (dungeon)"], dungeon.name) }
	end
	return choices
end
local TYPE_CHOICES = {
	{ value = "all", label = L["Type: all"] }, { value = "trade", label = L["Type: trade goods"] },
	{ value = "gear", label = L["Type: gear"] }, { value = "junk", label = L["Type: junk"] },
}
local KIND_CHOICES = {
	{ value = "all", label = L["Kind: mobs and nodes"] }, { value = "mob", label = L["Kind: mobs"] },
	{ value = "node", label = L["Kind: nodes"] }, { value = "chest", label = L["Kind: chests"] },
}

local HELP = L["Everything you looted, ranked by what one loot of it gives you:"]
	.. L[" every drop that sells, at its usual price after the cut, vendor price for the rest, and coin."]
	.. L[" Items ranks each item by its best mob or node, counting all that mob or node gives, not only the item.\n\n"]
	.. L["Counts for me leaves out skinning, mining, herbs and pockets this character cannot take. Only loots you opened count."]

-- The dungeon of the run going on now, as GetDungeon gives it; nil outside one. A run whose leave
-- was missed (logged out inside) must not hold "where you are" once back in the open world.
local function dungeonHere(pe)
	local run = IsInInstance and IsInInstance() and pe:GetDungeonRun()
	return run and not run.leftAt and pe:GetDungeon(run.instanceID) or nil
end

-- The filters chosen, as GetBrowseTargets and GetBrowseItems take them. "Where you are" is the
-- dungeon in a dungeon run; in other instances, where there is no map position, all zones.
local function currentFilters(pe)
	local filters = { countsForMe = pe:GetSetting("farming.browseCountsForMe", true) == true }
	local zone = pe:GetSetting("farming.browseZone", "here")
	local instanceID = tonumber(tostring(zone):match("^dungeon:(%d+)$"))
	if zone == "here" then
		filters.dungeon = dungeonHere(pe)
		filters.mapID = not filters.dungeon and pe:GetPlayerPlace().mapID or nil
	elseif tostring(zone):match("^map:%d+$") then
		filters.mapID = tonumber(zone:sub(5))
	elseif instanceID then
		filters.dungeon = pe:GetDungeon(instanceID)
	end
	local itemType, kind = pe:GetSetting("farming.browseType", "all"), pe:GetSetting("farming.browseKind", "all")
	filters.type = itemType ~= "all" and itemType or nil
	filters.kind = kind ~= "all" and kind or nil
	return filters
end

-- How one counting source of a target gives its loot: "drop", "Pick Pocket", or the gathering
-- profession of a corpse or node ("chest" for a chest).
local function wayText(part, target)
	if part.kind == "kill" or part.kind == "pickpocket" then
		return WAY_TEXT[part.kind]
	end
	return WAY_TEXT[target.gathering or "chest"]
end

-- "Mob · drop, Skinning" or "Node · Mining": what the row is and which of its loot counts.
local function kindDetail(entry)
	if entry.seenOnly then
		return KIND_TEXT.mob .. " · " .. L["seen, not looted"]
	end
	local ways = {}
	for _, part in ipairs(entry.target.parts) do
		ways[#ways + 1] = wayText(part, entry.target)
	end
	return KIND_TEXT[entry.kind] .. " · " .. table.concat(ways, ", ")
end

local function topDropText(pe, entry)
	local names = {}
	for index = 1, math.min(2, #entry.drops) do
		names[index] = pe:GetItemDisplayName(entry.drops[index].itemID, true)
	end
	if entry.seenOnly then
		return "-"
	end
	return names[1] and table.concat(names, L[" and "]) or L["coin only"]
end

local function ratingColumn(pe)
	return {
		id = "rating", label = L["Rating"], width = 64, sortable = true, defaultSort = "asc",
		sortValue = function(row) return pe:RouteRatingRank(row) end,
		getText = function(row) return pe:RouteRatingText(row.rating) end,
	}
end

local function itemColumns(pe)
	return {
		pe:CreateItemColumn({
			label = L["Item"], defaultSort = "asc",
			getItemID = function(row) return row.itemID end,
			getName = function(row) return pe:GetItemDisplayName(row.itemID) end,
			getDetail = function(row)
				return string.format(L["%s · %s · %d mobs and nodes"], TYPE_TEXT[pe:ItemBrowseType(row.itemID)], WAY_TEXT[row.way], #row.entries)
			end,
		}),
		pe:MoneyColumn({ id = "usual", label = L["Usual price"], width = 74 }),
		{
			id = "best", label = L["Best from"], width = 150, minWidth = 100, sortable = true, defaultSort = "asc",
			sortValue = function(row) return row.best.name or "~" end,
			getText = function(row) return string.format(L["%s  |cff99a1ab%d loots|r"], row.best.name or L["an unknown creature"], row.loots) end,
		},
		pe:DropChanceColumn({ id = "share", label = L["Share"], width = 50 }, function(row) return row.shareLoots end),
		pe:MoneyColumn({ id = "worth", label = L["Worth a loot"], field = "perLoot", width = 74 }),
		ratingColumn(pe),
	}
end

-- How many of a mob there are, as far as seen: a dungeon's mobs met a run, else the most seen at once.
local function densityCount(row)
	return row.run and row.run.seenPerRun or row.seenInWindow or row.seenAtOnce
end

-- "14 a run" in a dungeon; outside, "23 seen · 6 at once": the most different ones seen within ten
-- minutes and the most seen together.
local function densityText(row)
	if row.run then
		return row.run.seenPerRun and string.format(L["%.0f a run"], row.run.seenPerRun) or "-"
	end
	local parts = {}
	if row.seenInWindow then
		parts[#parts + 1] = string.format(L["%d seen"], row.seenInWindow)
	end
	if row.seenAtOnce then
		parts[#parts + 1] = string.format(L["%d at once"], row.seenAtOnce)
	end
	return parts[1] and table.concat(parts, " · ") or "-"
end

-- Places looted and places only seen.
local function spotCount(row)
	return #row.places + #(row.seenPlaces or {})
end

local function targetColumns(pe)
	local isRogue = select(2, UnitClass("player")) == "ROGUE"
	return {
		{
			id = "name", label = L["Mob or node"], width = 200, minWidth = 140, flex = 1, sortable = true, defaultSort = "asc",
			sortValue = function(row) return row.name or "~" end,
			getText = function(row)
				local mark = isRogue and row.target.type == "npc" and pe:GetSetting("farm.pickpocketMarks", true) == true
					and pe:IsPickpocketable(row.target.id) and PICKPOCKET_MARK or ""
				return string.format("%s%s  |cff99a1ab%s · %s|r", mark, row.name or L["an unknown creature"], kindDetail(row), row.zone)
			end,
		},
		{
			id = "drops", label = L["Gives most"], width = 170, minWidth = 110, sortable = false,
			getText = function(row) return topDropText(pe, row) end,
		},
		pe:NumberColumn({ id = "loots", label = L["Loots"], width = 50, format = function(count) return pe:FormatNumberGrouped(count) end }),
		{
			id = "density", label = L["Density"], justifyH = "RIGHT", width = 110, sortable = true, defaultSort = "desc",
			sortValue = function(row) return densityCount(row) or -1 end,
			getText = densityText,
		},
		pe:NumberColumn({ id = "spots", label = L["Spots"], width = 44, value = spotCount, format = tostring }),
		pe:MoneyColumn({ id = "worth", label = L["Worth a loot"], field = "perLoot", width = 74 }),
		pe:MoneyColumn({ id = "perRun", label = L["A run"], width = 66, optional = true, value = function(row) return row.run and row.run.worthPerRun end }),
		ratingColumn(pe),
	}
end

-- Side pane facts for an item: what the best place gives of it.
local function itemFacts(pe, item)
	return {
		{ L["At the best place, a loot"], string.format("%.1f", item.wantedPerLoot) },
		{ L["Loots there that held it"], pe:DescribeDropChance(item.share, item.shareLoots) },
	}
end

-- A dungeon mob's run figures: met and looted a run, worth a run, the usual length of a run.
local function runFacts(pe, entry, rows)
	local run = entry.run
	local seconds = pe:DungeonRunSeconds(entry.zone)
	rows[#rows + 1] = { string.format(L["Seen a run, over %d runs"], run.runs), run.seenPerRun and string.format("%.1f", run.seenPerRun) or "-" }
	rows[#rows + 1] = { L["Looted a run"], string.format("%.1f", run.lootedPerRun) }
	rows[#rows + 1] = { L["Worth a run"], pe:FormatCopperShort(run.worthPerRun), "gold" }
	rows[#rows + 1] = { L["Usual length of a run"], seconds and string.format(L["%d min"], math.floor(seconds / 60 + 0.5)) or "-" }
end

-- Outside dungeons: what one loot gives in all and its coin (or that it was only seen), then how
-- many were seen.
local function seenFacts(pe, entry)
	local rows = { { L["Seen, not looted yet"], "" } }
	if not entry.seenOnly then
		local _, coin = pe.RouteLogic.TargetDrops(entry.target)
		rows = { { L["What one loot gives"], pe:FormatCopperShort(entry.perLoot), "gold" }, { L["Coin, a loot"], pe:FormatCopperShort(coin) } }
	end
	if entry.seenInWindow then
		rows[#rows + 1] = { L["Different ones seen within 10 min, most"], tostring(entry.seenInWindow) }
	end
	if entry.seenAtOnce then
		rows[#rows + 1] = { L["Seen at once, most"], tostring(entry.seenAtOnce) }
	end
	return rows
end

-- Side pane facts for a mob or node: what one loot gives in all, its coin, and how many there are.
local function targetFacts(pe, entry)
	if entry.run then
		local _, coin = pe.RouteLogic.TargetDrops(entry.target)
		local rows = { { L["What one loot gives"], pe:FormatCopperShort(entry.perLoot), "gold" }, { L["Coin, a loot"], pe:FormatCopperShort(coin) } }
		runFacts(pe, entry, rows)
		return rows
	end
	return seenFacts(pe, entry)
end

--- Columns for a side pane table of mobs and nodes (rows with `name`, `places`, `perLoot`):
--- name with `noteOf(row)` in grey after it, spots and worth a loot.
function Tradewright:RouteSourceColumns(noteOf)
	local pe = self
	return {
		{
			id = "name", label = L["Mob or node"], width = 140, minWidth = 90, flex = 1, sortable = false,
			getText = function(row) return string.format("%s  |cff99a1ab%s|r", row.name or L["an unknown creature"], noteOf(row) or "") end,
		},
		pe:NumberColumn({ id = "spots", label = L["Spots"], width = 40, sortable = false, value = function(row) return #row.places end, format = tostring }),
		pe:MoneyColumn({ id = "worth", label = L["Worth a loot"], field = "perLoot", width = 64, sortable = false }),
	}
end

--- Columns for a side pane table of what one loot gives (RouteLogic.TargetDrops rows), drop by drop:
--- its chance (the share of loots so far that held it) and its worth a loot. `withRun` adds about
--- how many a dungeon run gives (`perRun`).
function Tradewright:RouteDropColumns(withRun)
	local pe = self
	local columns = {
		pe:ItemColumn({ label = L["Drop"], width = 130, minWidth = 80, flex = 1, sortable = false }),
		pe:DropChanceColumn({ id = "share", label = L["Chance"], width = 52, sortable = false }, function(row) return row.loots end),
	}
	if withRun then
		columns[#columns + 1] = pe:NumberColumn({ id = "perRun", label = L["A run"], width = 50, sortable = false,
			format = function(amount) return string.format("%.1f", amount) end })
	end
	columns[#columns + 1] = pe:MoneyColumn({ id = "value", label = L["Worth"], width = 56, sortable = false })
	return columns
end

--- `drops` (RouteLogic.TargetDrops) as side pane table rows.
function Tradewright:RouteDropRows(drops)
	for _, drop in ipairs(drops) do
		drop._rowIdentity = tostring(drop.itemID)
	end
	return drops
end

local function placeColumns(pe)
	return pe:RouteSourceColumns(function(row) return row.zone end)
end

local function dropColumns(pe)
	return pe:RouteDropColumns()
end

local function dropRows(entry)
	for _, drop in ipairs(entry.drops) do
		drop.perRun = entry.run and drop.amountPerLoot * entry.run.lootedPerRun or nil
	end
	return Tradewright:RouteDropRows(entry.drops)
end

-- Each mode: its filter (item type or kind), columns, side pane and the two buttons (`enabled(row)`
-- when a button needs something the row may lack).
local MODES = {
	items = {
		filter = { setting = "farming.browseType", choices = TYPE_CHOICES },
		searchHint = L["Search items"],
		searchTexts = function(pe, item) return { pe:GetItemDisplayName(item.itemID, true) } end,
		columns = itemColumns, getRows = function(pe, filters) return pe:GetBrowseItems(filters) end,
		title = function(pe, item) return pe:GetItemDisplayName(item.itemID) end,
		subtitle = function(pe, item)
			return item.usual and string.format(L["Usual price %s"], pe:FormatCopperShort(item.usual)) or L["Not known to sell at the auction house"]
		end,
		facts = itemFacts,
		list = { heading = L["Best places for it"], columns = placeColumns, rows = function(item) return item.entries end, picks = true },
		mapZones = function(pe, item)
			local groups = {}
			for _, entry in ipairs(item.entries) do
				local picked = entry == item.picked
				groups[#groups + 1] = { places = entry.places, name = entry.name, highlight = picked }
				groups[#groups + 1] = { places = entry.seenPlaces or {}, name = entry.name, highlight = picked }
			end
			return pe:PlaceMapZones(groups), L["No places kept for it"]
		end,
		first = { label = L["Show its routes"], run = function(pe, item) pe:OpenFarmRoutes(item.itemID) end },
		second = {
			label = L["Follow this place"], enabled = function(item) return spotCount(item.picked) > 0 end,
			run = function(pe, item) pe:FollowRoute(item.picked.name or "", pe:BrowseEntrySpots(item.picked)) end,
		},
		emptyTitle = L["Nothing looted here yet"],
	},
	targets = {
		filter = { setting = "farming.browseKind", choices = KIND_CHOICES },
		searchHint = L["Search mobs, nodes or drops"],
		-- A mob or node is found by its own name and by the names of what it drops.
		searchTexts = function(pe, entry)
			local texts = { entry.name }
			for _, drop in ipairs(entry.drops) do
				texts[#texts + 1] = pe:GetItemDisplayName(drop.itemID, true)
			end
			return texts
		end,
		columns = targetColumns, getRows = function(pe, filters) return pe:GetBrowseTargets(filters) end,
		title = function(_, entry) return entry.name or L["an unknown creature"] end,
		subtitle = function(_, entry) return string.format(L["%s · %d looted · %d spots"], entry.zone, entry.loots, #entry.places) end,
		facts = targetFacts,
		list = {
			heading = L["What one loot gives"], columns = dropColumns, rows = dropRows,
			-- A dungeon mob's drops also show about how many a run gives.
			columnsFor = function(pe, entry) return pe:RouteDropColumns(entry.run ~= nil) end,
		},
		mapZones = function(pe, entry)
			local zones = pe:PlaceMapZones({
				{ places = entry.places, name = entry.name, highlight = true },
				{ places = entry.seenPlaces or {}, name = entry.name, highlight = true, seen = entry.seenOnly },
			})
			return zones, entry.run and L["No map inside dungeons: the game gives no position there."] or L["No places kept"]
		end,
		first = {
			label = L["Follow its spots"], enabled = function(entry) return spotCount(entry) > 0 end,
			run = function(pe, entry) pe:FollowRoute(entry.name or "", pe:BrowseEntrySpots(entry)) end,
		},
		second = {
			label = L["Routes for its best drop"], enabled = function(entry) return entry.drops[1] ~= nil end,
			run = function(pe, entry) pe:OpenFarmRoutes(entry.drops[1].itemID) end,
		},
		emptyTitle = L["Nothing looted here yet"],
	},
}

-- Items: the place picked in Best places for it is the one the map shows in gold and Follow takes.
local function pickPlace(pe, browse, place)
	local card, row = browse.detail, browse.selected
	row.picked = place
	card.list:SetSelectedRow(place)
	card.map:SetZones(browse.mode.mapZones(pe, row))
end

local function showDetail(pe, browse, row)
	local card, mode = browse.detail, browse.mode
	browse.selected = row
	card.empty:SetShown(row == nil)
	card.body:SetShown(row ~= nil)
	if not row then
		return
	end
	card.title:SetText(mode.title(pe, row) .. "  " .. pe:RouteRatingText(row.rating))
	card.subtitle:SetText(mode.subtitle(pe, row))
	card.facts:SetRows(mode.facts(pe, row))
	if mode.list.columnsFor then
		card.list:SetColumns(mode.list.columnsFor(pe, row))
	end
	card.list:SetRows(mode.list.rows(row))
	card.list:Refresh()
	if mode.list.picks then
		row.picked = row.picked or row.entries[1]
		card.list:SetSelectedRow(row.picked)
	end
	card.map:SetZones(mode.mapZones(pe, row))
	for _, key in ipairs({ "first", "second" }) do
		local enabled = mode[key].enabled
		card[key]:SetEnabled(not enabled or enabled(row))
	end
end

--- A small table for a side pane, below `above` with a heading: drop rows show their item
--- tooltip. `options = { heading, columns, onRowClick, isRowSelected }`. Returns the table and its
--- heading; give the table a height or anchor its bottom.
function Tradewright:CreateSidePaneTable(parent, above, options)
	local pe = self
	local heading = pe:CreateHeading(parent, options.heading)
	heading:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -12)
	heading:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -12)
	local list = pe:CreateReusableTable(parent, {
		autoFitToScroll = true, onRowClick = options.onRowClick, isRowSelected = options.isRowSelected,
		-- A drop shows its item tooltip, a mob or node (Best places for it) its browse tooltip.
		onRowEnter = function(rowFrame, row)
			if row and row.itemID then
				pe:ShowItemTooltip(rowFrame, row.itemID)
			elseif row and row.target then
				pe:ShowRouteBrowseTooltip(rowFrame, row)
			end
		end,
		onRowLeave = function() GameTooltip:Hide() end,
	})
	list.frame:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -6)
	list.frame:SetPoint("TOPRIGHT", heading, "BOTTOMRIGHT", 0, -6)
	list:SetColumns(options.columns)
	return list, heading
end

-- The map, then the heading and table, between the facts and the buttons. In Items a click on a
-- place picks it for the map.
local function buildDetailList(pe, browse, card)
	card.map = pe:CreatePlaceMap(card.body)
	card.map:SetPoint("TOPLEFT", card.facts, "BOTTOMLEFT", 0, -10)
	card.map:SetPoint("TOPRIGHT", card.facts, "BOTTOMRIGHT", 0, -10)
	local picks = browse.mode.list.picks
	card.list = pe:CreateSidePaneTable(card.body, card.map, {
		heading = browse.mode.list.heading, columns = browse.mode.list.columns(pe),
		onRowClick = picks and function(_, place) if place then pickPlace(pe, browse, place) end end or nil,
		isRowSelected = picks and function(place)
			return browse.selected ~= nil and place ~= nil and place == browse.selected.picked
		end or nil,
	})
	card.list.frame:SetPoint("BOTTOMRIGHT", card.second, "TOPRIGHT", 0, 10)
end

local function buildDetail(pe, browse)
	local card = pe:CreateInset(browse)
	card:SetWidth(DETAIL_WIDTH)
	card.empty = pe:CreateEmptyState(card)
	card.empty:SetAllPoints()
	card.empty:SetMessage(L["Select a row"], L["Click a row to see where to get it and what one loot is worth."])
	card.body = CreateFrame("Frame", nil, card)
	card.body:SetPoint("TOPLEFT", PAD, -PAD)
	card.body:SetPoint("BOTTOMRIGHT", -PAD, PAD)
	card.title = pe:CreateText(card.body, "GameFontHighlight")
	card.title:SetPoint("TOPLEFT")
	card.title:SetPoint("TOPRIGHT")
	card.subtitle = pe:CreateText(card.body, "GameFontHighlightSmall", "textMuted")
	card.subtitle:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -2)
	card.subtitle:SetPoint("TOPRIGHT", card.title, "BOTTOMRIGHT", 0, -2)
	card.facts = pe:CreateKeyValueList(card.body)
	card.facts:SetPoint("TOPLEFT", card.subtitle, "BOTTOMLEFT", 0, -10)
	card.facts:SetPoint("TOPRIGHT", card.subtitle, "BOTTOMRIGHT", 0, -10)
	for index, key in ipairs({ "first", "second" }) do
		card[key] = pe:CreateButton(card.body, browse.mode[key].label, function()
			if browse.selected then
				browse.mode[key].run(pe, browse.selected)
			end
		end)
		card[key]:SetPoint(index == 1 and "BOTTOMLEFT" or "BOTTOMRIGHT")
	end
	buildDetailList(pe, browse, card)
	return card
end

-- Zone, item type or kind, Counts for me and the help, at the right of the view's top line.
local function buildFilters(pe, browse)
	browse.help = pe:CreateButton(browse, "?", nil, { small = true, width = 22, tooltip = HELP })
	browse.help:SetPoint("RIGHT", browse.view.refreshButton, "LEFT", -6, 0)
	browse.countsForMe = pe:CreateButton(browse, L["Counts for me"], function()
		pe:SetSetting("farming.browseCountsForMe", not pe:GetSetting("farming.browseCountsForMe", true))
		browse:Refresh()
	end, { small = true, tooltip = L["Leaves out skinning, mining, herbs and pockets this character cannot take."] })
	browse.countsForMe:SetPoint("RIGHT", browse.help, "LEFT", -6, 0)
	browse.filter = pe:CreateSettingDropdown(browse, {
		setting = browse.mode.filter.setting, default = "all", width = FILTER_WIDTH, choices = browse.mode.filter.choices,
		onChanged = function() browse:Refresh() end,
	})
	browse.filter:SetPoint("RIGHT", browse.countsForMe, "LEFT", -GAP, 0)
	browse.zone = pe:CreateSettingDropdown(browse, {
		setting = "farming.browseZone", default = "here", width = FILTER_WIDTH, getChoices = function() return zoneChoices(pe) end,
		onChanged = function() browse:Refresh() end,
	})
	browse.zone:SetPoint("RIGHT", browse.filter, "LEFT", -6, 0)
end

-- ---------- Row tooltips ----------

local MAX_TOOLTIP_DROPS = 5

-- An item row: the game's item tooltip, then where it is best got and what a loot there gives.
local function showItemRowTooltip(pe, owner, item)
	local best = item.best
	pe:ShowItemRowTooltip(owner, item.itemID, {
		{ L["Best from"], string.format("%s · %s", best.name or L["an unknown creature"], best.zone or "") },
		{ L["Chance there"], pe:DescribeDropChance(item.share, item.shareLoots) },
		{ L["There, a loot"], string.format("%.1f", item.wantedPerLoot) },
		{ L["Worth a loot there"], pe:FormatCopperShort(item.perLoot) },
		{ L["Given by"], string.format(L["%d mobs and nodes"], #item.entries) },
	}, L["Click: where to get it. Ctrl-click: its routes."])
end

-- A mob or node row: what it is, how often it was looted and seen, and its top drops with chance.
local function showTargetRowTooltip(pe, owner, entry)
	local muted = pe:GetTheme().textMuted
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(entry.name or L["an unknown creature"])
	GameTooltip:AddLine(string.format("%s · %s", kindDetail(entry), entry.zone or ""), muted.r, muted.g, muted.b)
	GameTooltip:AddDoubleLine(L["Loots"], tostring(entry.loots), muted.r, muted.g, muted.b, 1, 1, 1)
	GameTooltip:AddDoubleLine(L["Density"], densityText(entry), muted.r, muted.g, muted.b, 1, 1, 1)
	GameTooltip:AddDoubleLine(L["Spots"], tostring(spotCount(entry)), muted.r, muted.g, muted.b, 1, 1, 1)
	if not entry.seenOnly then
		GameTooltip:AddDoubleLine(L["Worth a loot"], pe:FormatCopperShort(entry.perLoot), muted.r, muted.g, muted.b, 1, 1, 1)
	end
	for index = 1, math.min(MAX_TOOLTIP_DROPS, #entry.drops) do
		local drop = entry.drops[index]
		GameTooltip:AddDoubleLine(pe:GetItemDisplayName(drop.itemID, true), string.format("%s · %s",
			pe:DescribeDropChance(drop.share, drop.loots), pe:FormatCopperShort(drop.value)), 1, 1, 1, 1, 1, 1)
	end
	GameTooltip:AddLine(L["Click: what one loot gives and where it was."], muted.r, muted.g, muted.b, true)
	GameTooltip:Show()
end

--- Shows a browse row's tooltip: an item (`itemID`) or a mob or node.
function Tradewright:ShowRouteBrowseTooltip(owner, row)
	if not row then
		return
	end
	if row.itemID and row.entries then
		showItemRowTooltip(self, owner, row)
	else
		showTargetRowTooltip(self, owner, row)
	end
end

local function buildTable(pe, browse)
	local browseTable = pe:CreateReusableTable(browse, {
		footer = true, rowHeight = browse.modeId == "items" and 36 or 24, autoFitToScroll = true, sortKey = "worth", sortAsc = false,
		isRowSelected = function(row)
			return browse.selected ~= nil and row ~= nil and row._rowIdentity == browse.selected._rowIdentity
		end,
		onRowEnter = function(rowFrame, row) pe:ShowRouteBrowseTooltip(rowFrame, row) end,
		onRowLeave = function() GameTooltip:Hide() end,
		onRowClick = function(_, row, _, tableWidget)
			if row and browse.modeId == "items" and IsControlKeyDown() then
				return pe:OpenFarmRoutes(row.itemID)
			end
			-- The side pane records the selection that the table's highlight reads, so it goes first.
			showDetail(pe, browse, row)
			tableWidget:SetSelectedRow(row)
		end,
	})
	browseTable:SetColumns(browse.mode.columns(pe))
	return browseTable
end

-- The rows whose search texts hold what was typed in the search box.
local function searched(pe, browse, rows)
	local needle = pe.FilterLogic.SearchText(browse.searchText)
	if needle == "" then
		return rows
	end
	local kept = {}
	for _, row in ipairs(rows) do
		if pe.FilterLogic.AnyTextContains(browse.mode.searchTexts(pe, row), needle) then
			kept[#kept + 1] = row
		end
	end
	return kept
end

local function emptyText(browse, filters)
	if browse.searchText and browse.searchText ~= "" then
		return L["Nothing matches the search"], L["Change or clear the search, or try Zone: all zones."]
	end
	return browse.mode.emptyTitle,
		filters.mapID and L["Nothing you looted in this zone counts with these filters. Try Zone: all zones."] or L["Loot mobs and nodes and they show up here."]
end

local function refresh(pe, browse)
	pe:StyleShellButton(browse.countsForMe, pe:GetSetting("farming.browseCountsForMe", true) == true)
	browse.zone:RefreshText()
	browse.filter:RefreshText()
	pe:LoadLootedItemNames()
	local filters = currentFilters(pe)
	local all = browse.mode.getRows(pe, filters)
	local rows = searched(pe, browse, all)
	browse.table:SetEmptyText(emptyText(browse, filters))
	browse.table:SetRows(rows)
	browse.table:SetFooterText(L["Worth a loot = every drop that sells, at its usual price after the cut, plus coin"],
		#rows < #all and string.format(L["%d of %d rows"], #rows, #all) or string.format(L["%d rows"], #rows))
	browse.table:Refresh()
	local keep
	for _, row in ipairs(rows) do
		keep = browse.selected and row._rowIdentity == browse.selected._rowIdentity and row or keep
	end
	showDetail(pe, browse, keep)
end

--- One browse mode of the Routes view, `modeId` "items" or "targets", filling `view` below its top
--- line. Call `:Refresh()` when shown.
function Tradewright:CreateFarmRouteBrowse(view, modeId)
	local pe = self
	local browse = CreateFrame("Frame", nil, view)
	browse:SetAllPoints()
	browse.view, browse.modeId, browse.mode = view, modeId, MODES[modeId]
	buildFilters(pe, browse)
	-- Beside the mode buttons, where For an item has its item field. Kept while switching modes.
	browse.search = pe:CreateSearchBox(browse, browse.mode.searchHint, function(text)
		browse.searchText = text
		browse:Refresh()
	end, 0.3)
	browse.search:SetWidth(SEARCH_WIDTH)
	browse.search:SetPoint("LEFT", view.modeButtons[#view.modeButtons], "RIGHT", GAP, 0)
	browse.detail = buildDetail(pe, browse)
	browse.detail:SetPoint("TOPRIGHT", 0, -(22 + GAP))
	browse.detail:SetPoint("BOTTOMRIGHT")
	browse.table = buildTable(pe, browse)
	browse.table.frame:SetPoint("TOPLEFT", 0, -(22 + GAP))
	browse.table.frame:SetPoint("BOTTOMRIGHT", browse.detail, "BOTTOMLEFT", -GAP, 0)
	showDetail(pe, browse, nil)
	function browse:Refresh()
		refresh(pe, self)
	end
	-- "Where you are" follows the player: refresh when they move to another zone or subzone.
	browse:SetScript("OnEvent", function(self)
		if self:IsVisible() and pe:GetSetting("farming.browseZone", "here") == "here" then
			self:Refresh()
		end
	end)
	browse:RegisterEvent("ZONE_CHANGED_NEW_AREA")
	browse:RegisterEvent("ZONE_CHANGED")
	browse:Hide()
	return browse
end
