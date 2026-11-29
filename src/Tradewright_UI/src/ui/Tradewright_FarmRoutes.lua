local Tradewright = select(2, ...)

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The Routes view of the Farming tab: pick an item, get one route per zone through the mobs and
-- nodes the player looted it from (Tradewright_FarmRouteData.lua), and follow one with the waypoint
-- arrow (Tradewright_RouteFollow.lua). Nothing is drawn on the map. Its other two modes browse every
-- item and every mob and node looted (Tradewright_FarmRouteBrowse.lua).

local GAP = 12
local PAD = 10
local DETAIL_WIDTH = 300
local ITEM_BOX_WIDTH = 180
-- Header and four rows of the In this route table; the drops table takes the rest of the pane.
local SOURCES_TABLE_HEIGHT = 22 + 4 * 24

-- "seen": a mob seen but never looted, which has no worth to rate (Mobs and nodes only).
local RATING_TEXT = { good = L["Good"], ok = L["Ok"], few = L["Few loots"], seen = L["Seen only"] }
local RATING_RANK = { good = 1, ok = 2, few = 3, seen = 4 }
-- Above any worth a loot in copper, so the rating sorts first and worth within it.
local RATING_STEP = 1e12
local RATING_TONE = { good = "success", few = "warning" }

local HELP = L["A route is the mobs and nodes of one zone that gave you the item, ranked by what one loot of them is worth."]
	.. L[" Worth counts every drop that sells, at its usual price after the cut, vendor price for the rest, and coin."]
	.. L[" Skinning, mining and herbs count only for a character with that profession, Pick Pocket only for a rogue.\n\n"]
	.. string.format(L["Only loots you opened count. Under %d loots seen a route reads Few loots: its worth can still move a lot."],
		Tradewright.RouteLogic.FEW_LOOTS)
	.. L[" Gold an hour shows once a saved farm ran through the same mobs and nodes in that zone."]

local function entryNames(entries)
	local names = {}
	for _, entry in ipairs(entries) do
		names[#names + 1] = entry.name or L["an unknown creature"]
	end
	return table.concat(names, ", ")
end

local function routeDetail(route)
	local names = entryNames(route.entries)
	if route.onTheWay[1] then
		names = names .. string.format(L[" · and %s"], entryNames(route.onTheWay))
	end
	return names
end

--- "Good", "Ok" or "Few loots", coloured, for a route or browse row's `rating`.
function Tradewright:RouteRatingText(rating)
	local text = RATING_TEXT[rating]
	return RATING_TONE[rating] and self:Colorize(text, RATING_TONE[rating]) or text
end

--- Sort value of a `rating`: Good first, then Ok, then Few loots; worth a loot within each.
function Tradewright:RouteRatingRank(row)
	return RATING_RANK[row.rating] * RATING_STEP - row.perLoot
end

local function ratingText(pe, rating)
	return pe:RouteRatingText(rating)
end

local function routeColumns(pe)
	return {
		{
			id = "route", label = L["Route"], width = 220, minWidth = 140, flex = 1, sortable = true, defaultSort = "asc",
			sortValue = function(row) return row.zone end,
			getText = function(row) return string.format("%s  |cff99a1ab%s|r", row.zone, routeDetail(row)) end,
		},
		pe:NumberColumn({ id = "wanted", label = L["Item a loot"], field = "wantedPerLoot", width = 70,
			format = function(amount) return string.format("%.1f", amount) end }),
		pe:MoneyColumn({ id = "worth", label = L["Worth a loot"], field = "perLoot", width = 74 }),
		pe:NumberColumn({ id = "spots", label = L["Spots"], width = 44, format = tostring }),
		pe:NumberColumn({ id = "loots", label = L["Loots seen"], width = 64, format = function(count) return pe:FormatNumberGrouped(count) end }),
		{
			id = "farm", label = L["Gold an hour"], justifyH = "RIGHT", width = 90, sortable = true, defaultSort = "desc",
			sortValue = function(row) return row.farmPerHour or -1 end,
			getText = function(row) return row.farmPerHour and pe:FormatCopperShort(row.farmPerHour) or L["No farm here yet"] end,
		},
		{
			id = "rating", label = L["Rating"], width = 64, sortable = true, defaultSort = "asc",
			sortValue = function(row) return pe:RouteRatingRank(row) end,
			getText = function(row) return ratingText(pe, row.rating) end,
		},
	}
end

local function routeFacts(pe, view, route)
	local rows = {
		{ string.format(L["%s a loot"], pe:GetItemDisplayName(view.itemID)), string.format("%.1f", route.wantedPerLoot) },
		{ L["Loots that held it"], string.format("%d%%", math.floor(route.share * 100 + 0.5)) },
		{ L["Gold an hour"], route.farm and pe:FormatCopperShort(route.farmPerHour) or L["No farm here yet"] },
	}
	if route.farm then
		rows[#rows + 1] = { string.format(L["From farm %s"], route.farm.name), string.format(L["%.1f h farmed"], route.farm.activeSeconds / 3600) }
	end
	return rows
end

-- The mobs and nodes in the route as side pane rows; Mobs on the way say so. They carry what the
-- browse tooltip reads (kind, zone, loots, drops), so hovering one shows it.
local function sourceRows(route)
	local rows = {}
	for _, list in ipairs({ route.entries, route.onTheWay }) do
		for _, entry in ipairs(list) do
			local target = entry.target
			rows[#rows + 1] = {
				name = entry.name, places = entry.places, perLoot = target.perLoot, target = target, loots = target.loots,
				kind = Tradewright.RouteLogic.TargetKind(target), zone = route.zone, drops = (Tradewright.RouteLogic.TargetDrops(target)),
				onTheWay = list == route.onTheWay, _rowIdentity = target.key,
			}
		end
	end
	return rows
end

-- The drops table shows one loot of the mob or node picked in the route table.
local function showSource(pe, card, source)
	card.source = source
	card.sources:SetSelectedRow(source)
	local drops, coin = pe.RouteLogic.TargetDrops(source.target)
	-- The loots seen say how far the chances can be trusted.
	card.dropsHeading:SetText(string.format(L["One loot of %s · %d loots · coin %s"], source.name or L["an unknown creature"],
		source.target.loots, pe:FormatCopperShort(coin)))
	card.drops:SetRows(pe:RouteDropRows(drops))
	card.drops:Refresh()
end

local function followSelected(pe, view, startFarm)
	local route = view.selected
	if not route then
		return
	end
	if startFarm and not pe:GetCurrentFarmRun() then
		pe:StartFarmRun(route.zone .. " " .. (pe:GetItemDisplayName(view.itemID) or ""))
	end
	pe:FollowRoute(route.zone, pe:RouteSpots(route))
	view:Refresh()
end

-- In this route (click a row to see its drops), then what one loot of that row gives.
local function buildDetailTables(pe, card)
	card.sources = pe:CreateSidePaneTable(card.body, card.facts, {
		heading = L["In this route"],
		columns = pe:RouteSourceColumns(function(row) return row.onTheWay and L["on the way"] or "" end),
		isRowSelected = function(row) return card.source ~= nil and row ~= nil and row._rowIdentity == card.source._rowIdentity end,
		onRowClick = function(_, row) if row then showSource(pe, card, row) end end,
	})
	card.sources.frame:SetHeight(SOURCES_TABLE_HEIGHT)
	card.drops, card.dropsHeading = pe:CreateSidePaneTable(card.body, card.sources.frame, { heading = "", columns = pe:RouteDropColumns() })
	card.drops.frame:SetPoint("BOTTOMRIGHT", card.startFollow, "TOPRIGHT", 0, 10)
end

local function buildDetail(pe, view)
	local card = pe:CreateInset(view.itemMode)
	card:SetWidth(DETAIL_WIDTH)
	card.empty = pe:CreateEmptyState(card)
	card.empty:SetAllPoints()
	card.empty:SetMessage(L["Select a route"], L["Click a route to see what its mobs and nodes are worth and to follow it."])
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
	card.follow = pe:CreateButton(card.body, L["Follow route"], function() followSelected(pe, view, false) end,
		{ tooltip = L["Points the waypoint arrow at the nearest spot, then at the next one each time you loot there or come close."] })
	card.follow:SetPoint("BOTTOMLEFT")
	card.startFollow = pe:CreateButton(card.body, L["Start farm and follow"], function() followSelected(pe, view, true) end)
	card.startFollow:SetPoint("BOTTOMRIGHT")
	buildDetailTables(pe, card)
	return card
end

local function showDetail(pe, view, route)
	local card = view.detail
	view.selected = route
	card.empty:SetShown(route == nil)
	card.body:SetShown(route ~= nil)
	if not route then
		return
	end
	card.title:SetText(route.zone .. "  " .. ratingText(pe, route.rating))
	card.subtitle:SetText(string.format(L["%d mobs and nodes · %d spots"], #route.entries + #route.onTheWay, route.spots))
	card.facts:SetRows(routeFacts(pe, view, route))
	local sources = sourceRows(route)
	card.sources:SetRows(sources)
	card.sources:Refresh()
	showSource(pe, card, sources[1])
	card.startFollow:SetEnabled(pe:GetCurrentFarmRun() == nil)
end

local function buildToolbar(pe, view)
	local mode = view.itemMode
	view.itemLabel = pe:CreateText(mode, "GameFontHighlightSmall", "textMuted")
	view.itemLabel:SetPoint("LEFT", view.modeButtons[#view.modeButtons], "RIGHT", GAP, 0)
	view.itemLabel:SetText(L["Item"])
	view.itemBox = pe:CreateSearchBox(mode, L["Name, or part of it"], function(text)
		view.itemID = pe:ItemIDFromText(text)
		view.itemText = text
		view:Refresh()
	end, 0.4)
	view.itemBox:SetWidth(ITEM_BOX_WIDTH)
	view.itemBox:SetPoint("LEFT", view.itemLabel, "RIGHT", 10, 0)
	view.onTheWay = pe:CreateButton(mode, L["Mobs on the way"], function()
		pe:SetSetting("farming.routesOnTheWay", not pe:GetSetting("farming.routesOnTheWay", true))
		view:Refresh()
	end, { small = true, tooltip = L["A route of nodes also counts the mobs you looted in that zone, and a route of mobs the nodes."] })
	view.onTheWay:SetPoint("LEFT", view.itemBox, "RIGHT", GAP, 0)
	view.help = pe:CreateButton(mode, "?", nil, { small = true, width = 22, tooltip = HELP })
	view.help:SetPoint("RIGHT", view.refreshButton, "LEFT", -6, 0)
	view.counts = pe:CreateText(mode, "GameFontHighlightSmall", "textMuted", "RIGHT")
	view.counts:SetPoint("RIGHT", view.help, "LEFT", -8, 0)
	view.counts:SetPoint("LEFT", view.onTheWay, "RIGHT", GAP, 0)
end

-- A route row: its mobs and nodes with what one loot of each is worth, and how much of the item.
local function showRouteTooltip(pe, owner, route)
	local muted = pe:GetTheme().textMuted
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(route.zone .. "  " .. ratingText(pe, route.rating))
	GameTooltip:AddLine(string.format(L["%d mobs and nodes · %d spots · %d loots seen"], #route.entries + #route.onTheWay, route.spots, route.loots),
		muted.r, muted.g, muted.b)
	for _, list in ipairs({ route.entries, route.onTheWay }) do
		for _, entry in ipairs(list) do
			local note = list == route.onTheWay and L[" (on the way)"] or ""
			GameTooltip:AddDoubleLine((entry.name or L["an unknown creature"]) .. note, pe:FormatCopperShort(entry.target.perLoot), 1, 1, 1, 1, 1, 1)
		end
	end
	GameTooltip:AddLine(L["Click: what its mobs and nodes are worth, and follow it."], muted.r, muted.g, muted.b, true)
	GameTooltip:Show()
end

local function buildTable(pe, view)
	local routesTable = pe:CreateReusableTable(view.itemMode, {
		footer = true, rowHeight = 24, autoFitToScroll = true, sortKey = "rating", sortAsc = true,
		onRowEnter = function(rowFrame, row) if row then showRouteTooltip(pe, rowFrame, row) end end,
		onRowLeave = function() GameTooltip:Hide() end,
		isRowSelected = function(row) return view.selected ~= nil and row ~= nil and row.mapID == view.selected.mapID end,
		onRowClick = function(_, row, _, tableWidget)
			-- The side pane records the selection that the table's highlight reads, so it goes first.
			showDetail(pe, view, row)
			tableWidget:SetSelectedRow(row)
		end,
	})
	routesTable:SetColumns(routeColumns(pe))
	return routesTable
end

-- Empty-list title and hint: no item typed, an item not known, or one never looted where it counts.
local function emptyText(pe, view)
	if not view.itemText or pe:Trim(view.itemText) == "" then
		return L["Pick an item"], L["Type the name of an item you have looted, or Ctrl-click it in the game's bags or a chat link."]
	end
	if not view.itemID then
		return L["Item not found"], L["No item you looted has that in its name. Ctrl-click it in the game's bags or a chat link instead."]
	end
	return string.format(L["No routes for %s"], pe:GetItemDisplayName(view.itemID)),
		L["You have not looted it from a mob or node that counts for this character. Only loots you opened count."]
end

-- The three modes at the top left: one item's routes, or browsing every item or every mob and node.
local MODES = { { id = "item", label = L["For an item"] }, { id = "items", label = L["Items"] }, { id = "targets", label = L["Mobs and nodes"] } }

-- At the right end of the top line, in every mode: the lists read the loot record when shown, so
-- with the window open while farming this reads it again.
local function buildRefreshButton(pe, view)
	view.refreshButton = pe:CreateButton(view, L["Refresh"], function() view:Refresh() end,
		{ small = true, tooltip = L["Read your loot record again, with what you looted or saw since the list was shown."] })
	view.refreshButton:SetPoint("TOPRIGHT")
end

local function buildModeButtons(pe, view)
	view.modeButtons = {}
	local previous
	for _, mode in ipairs(MODES) do
		local button = pe:CreateButton(view, mode.label, function()
			pe:SetSetting("farming.routesMode", mode.id)
			view:Refresh()
		end, { small = true })
		button.modeId = mode.id
		button:SetPoint("TOPLEFT", previous or view, previous and "TOPRIGHT" or "TOPLEFT", previous and -1 or 0, 0)
		previous = button
		view.modeButtons[#view.modeButtons + 1] = button
	end
end

-- Shows the chosen mode and hides the others. Returns its id.
local function applyMode(pe, view)
	local current = pe:GetSetting("farming.routesMode", "item")
	for _, button in ipairs(view.modeButtons) do
		pe:StyleShellButton(button, button.modeId == current)
	end
	view.itemMode:SetShown(current == "item")
	view.browseItems:SetShown(current == "items")
	view.browseTargets:SetShown(current == "targets")
	return current
end

local function refreshItemMode(pe, view)
	local onTheWay = pe:GetSetting("farming.routesOnTheWay", true) == true
	pe:StyleShellButton(view.onTheWay, onTheWay)
	view.counts:SetText(string.format(L["Counts for %s: %s"], UnitName("player") or "", pe:GetRouteCharacter().label))
	pe:LoadLootedItemNames()
	local routes = view.itemID and pe:GetItemRoutes(view.itemID, onTheWay) or {}
	view.table:SetEmptyText(emptyText(pe, view))
	view.table:SetRows(routes)
	-- Part of a name picks the item it fits best, so the footer says which one that is.
	local about = view.itemID and string.format(L["Routes for %s."], pe:GetItemDisplayName(view.itemID)) .. " " or ""
	view.table:SetFooterText(about .. L["Worth a loot = every drop that sells, at its usual price after the cut, plus coin"],
		string.format(L["%d routes"], #routes))
	view.table:Refresh()
	local keep
	for _, route in ipairs(routes) do
		keep = view.selected and route.mapID == view.selected.mapID and route or keep
	end
	showDetail(pe, view, keep)
end

--- The Routes view: item field, Mobs on the way, the routes table and its side pane. Call
--- `:Refresh()` when shown, `:ShowItem(itemID)` to pick an item.
function Tradewright:CreateFarmRoutesView(panel)
	local pe = self
	local view = CreateFrame("Frame", nil, panel)
	buildModeButtons(pe, view)
	buildRefreshButton(pe, view)
	view.itemMode = CreateFrame("Frame", nil, view)
	view.itemMode:SetAllPoints()
	view.browseItems = pe:CreateFarmRouteBrowse(view, "items")
	view.browseTargets = pe:CreateFarmRouteBrowse(view, "targets")
	buildToolbar(pe, view)
	view.detail = buildDetail(pe, view)
	view.detail:SetPoint("TOPRIGHT", 0, -(22 + GAP))
	view.detail:SetPoint("BOTTOMRIGHT")
	view.table = buildTable(pe, view)
	view.table.frame:SetPoint("TOPLEFT", 0, -(22 + GAP))
	view.table.frame:SetPoint("BOTTOMRIGHT", view.detail, "BOTTOMLEFT", -GAP, 0)
	showDetail(pe, view, nil)
	function view:Refresh()
		local mode = applyMode(pe, self)
		if mode == "items" then
			self.browseItems:Refresh()
		elseif mode == "targets" then
			self.browseTargets:Refresh()
		else
			refreshItemMode(pe, self)
		end
	end
	function view:ShowItem(itemID)
		self.itemID, self.selected = itemID, nil
		self.itemText = pe:GetItemDisplayName(itemID) or tostring(itemID)
		self.itemBox:SetText(self.itemText)
	end
	return view
end

--- Opens Farming › Routes for `itemID`.
function Tradewright:OpenFarmRoutes(itemID)
	self:InitDB()
	if not self.ui.mainFrame then
		self:CreateDashboardFrame()
	end
	self.ui.mainFrame:Show()
	self:SetSetting("farming.view", "routes")
	self:SetSetting("farming.routesMode", "item")
	self:ShowDashboardTab("farming")
	local panel = self.ui.farmingPanel
	if panel then
		panel.routes:ShowItem(itemID)
		self.FarmingTab:Refresh()
	end
end

-- Ctrl-click on an item that was looted from somewhere opens its routes. Gear is left to the
-- game's own Ctrl-click, which tries it on. The Tradewright bag window uses Ctrl-click to select, so
-- the click only reaches here from the game's bags and from links.
local function isGear(itemID)
	return Tradewright:IsGearItem(itemID)
end

local function onModifiedItemClick(link)
	local itemID = type(link) == "string" and tonumber(link:match("item:(%d+)"))
	if not (itemID and Tradewright.db and IsControlKeyDown() and not IsShiftKeyDown()) or isGear(itemID) then
		return
	end
	if Tradewright:WasLooted(itemID) then
		Tradewright:OpenFarmRoutes(itemID)
	end
end

if hooksecurefunc and HandleModifiedItemClick then
	hooksecurefunc("HandleModifiedItemClick", onModifiedItemClick)
end
