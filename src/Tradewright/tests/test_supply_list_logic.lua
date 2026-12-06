-- Run with: lua5.1 tests/test_supply_list_logic.lua (from Tradewright root)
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

local pe = {}
local chunk = assert(loadfile(root .. "/src/util/Tradewright_SupplyListLogic.lua"))
chunk("Tradewright", pe)
local SL = pe.SupplyListLogic

local THREAD, BOLT = 14341, 4339
local function held(counts)
	return function(itemID) return counts[itemID] or 0 end
end

-- Adding
do
	local list = {}
	local first = SL.Add(list, { itemID = THREAD, quantity = 12, forCharacter = "Brannoc", addedBy = "Maelis", now = 100 })
	local second = SL.Add(list, { itemID = THREAD, quantity = 8, forCharacter = "Brannoc", addedBy = "Brannoc", now = 200 })
	SL.Add(list, { itemID = THREAD, quantity = 5, forCharacter = "Tindra", now = 300 })
	check("Add: the same item for the same character adds to its row", first == second and first.quantity == 20
		and #list.rows == 2)
	check("Add: the row keeps who asked first", first.addedBy == "Maelis")
	check("Add: nothing is added without a count or a character", SL.Add(list, { itemID = THREAD, quantity = 0, forCharacter = "Brannoc" }) == nil
		and SL.Add(list, { itemID = THREAD, quantity = 2 }) == nil and #list.rows == 2)
	SL.MarkDone(first, 400)
	local fresh = SL.Add(list, { itemID = THREAD, quantity = 4, forCharacter = "Brannoc", now = 500 })
	check("Add: a stocked-up row is not added to; a new row starts", fresh ~= first and #list.rows == 3)
	check("Add: counts are whole numbers", SL.Add(list, { itemID = BOLT, quantity = 2.7, forCharacter = "Brannoc" }).quantity == 2)
end

-- Outstanding, sent and stocked up
do
	local list = {}
	local row = SL.Add(list, { itemID = THREAD, quantity = 20, forCharacter = "Brannoc", now = 0 })
	check("Outstanding: all of it at first", SL.Outstanding(row) == 20 and SL.Status(row) == "open")
	local left = SL.NoteSent(list, "Brannoc", THREAD, 8)
	check("Sent: counts on the row", row.sent == 8 and left == 0 and SL.Outstanding(row) == 12 and SL.Status(row) == "partly")
	left = SL.NoteSent(list, "Brannoc", THREAD, 30)
	check("Sent: never more than the row still wants", row.sent == 20 and left == 18 and SL.Status(row) == "sent")
	check("Outstanding: never below 0", SL.Outstanding(row) == 0)
	local stockedNow = SL.NoteHeld(list, "Brannoc", held({ [THREAD] = 10 }), 50)
	check("Stocked: what the character holds counts", row.stocked == 10 and #stockedNow == 0)
	check("Stocked: what came is taken off what is on its way", row.onItsWay == 10 and SL.Status(row) == "sent")
	stockedNow = SL.NoteHeld(list, "Brannoc", held({ [THREAD] = 20 }), 60)
	check("Stocked: the row is stocked up once all of it is held", SL.IsStocked(row) and row.stockedAt == 60 and #stockedNow == 1
		and SL.Status(row) == "stocked")
	SL.NoteHeld(list, "Brannoc", held({ [THREAD] = 0 }), 70)
	check("Stocked: using the items up does not reopen the row", SL.IsStocked(row) and row.stockedAt == 60)
end

-- An open row follows what its character holds, up and down
do
	local list = {}
	local row = SL.Add(list, { itemID = BOLT, quantity = 20, forCharacter = "Brannoc" })
	SL.NoteHeld(list, "Tindra", held({ [BOLT] = 99 }), 10)
	check("Stocked: another character's bags do not count", row.stocked == 0)
	SL.NoteHeld(list, "Brannoc", held({ [BOLT] = 12 }), 10)
	check("Stocked: what it already holds is taken off the need", row.stocked == 12 and SL.Outstanding(row) == 8)
	SL.NoteHeld(list, "Brannoc", held({ [BOLT] = 8 }), 20)
	check("Stocked: using some up before the row is stocked raises the need again", row.stocked == 8
		and SL.Outstanding(row) == 12 and not SL.IsStocked(row))
	SL.NoteSent(list, "Brannoc", BOLT, 5)
	SL.NoteHeld(list, "Brannoc", held({ [BOLT] = 6 }), 30)
	check("Stocked: using some up leaves what is on its way alone", row.onItsWay == 5 and SL.Outstanding(row) == 9)
end

-- Pruning
do
	local list = {}
	local old = SL.Add(list, { itemID = THREAD, quantity = 1, forCharacter = "A" })
	local recent = SL.Add(list, { itemID = BOLT, quantity = 1, forCharacter = "A" })
	SL.Add(list, { itemID = 1, quantity = 1, forCharacter = "A" })
	SL.MarkDone(old, 1000)
	SL.MarkDone(recent, 1000 + SL.KEEP_STOCKED_SECONDS)
	local dropped = SL.PruneStocked(list, 1001 + SL.KEEP_STOCKED_SECONDS)
	check("Prune: stocked-up rows older than a week go, open and recent ones stay", dropped == 1 and #list.rows == 2)
end

-- Sharing the bags among other characters' rows
do
	local list = {}
	local brannoc = SL.Add(list, { itemID = THREAD, quantity = 6, forCharacter = "Brannoc" })
	local tindra = SL.Add(list, { itemID = THREAD, quantity = 6, forCharacter = "Tindra" })
	local own = SL.Add(list, { itemID = THREAD, quantity = 6, forCharacter = "Maelis" })
	SL.ShareBags(list.rows, "Maelis", held({ [THREAD] = 8 }))
	check("Share: older rows take first, own rows take nothing", brannoc.here == 6 and tindra.here == 2 and own.here == 0)
end

-- Cart needs and mail lines
do
	local list = {}
	SL.Add(list, { itemID = THREAD, quantity = 6, forCharacter = "Brannoc" })
	SL.Add(list, { itemID = THREAD, quantity = 4, forCharacter = "Maelis" })
	SL.Add(list, { itemID = BOLT, quantity = 3, forCharacter = "Tindra" })
	SL.NoteSent(list, "Tindra", BOLT, 3)
	local needs = SL.CartNeeds(list.rows, "Maelis", held({ [THREAD] = 10 }))
	check("Cart: another character's row needs its count in these bags; an own row wants that many more",
		needs[THREAD].quantity == 6 + 4 + 10 and #needs[THREAD].forCharacters == 2)
	check("Cart: rows sent in full need nothing", needs[BOLT] == nil)
	local lines = SL.MailLines(list.rows, "Maelis", { [THREAD] = "Rune Thread" })
	check("Mail: one line per item, own rows and sent rows left out", #lines == 1 and lines[1].name == "Rune Thread"
		and #lines[1].allocations == 1 and lines[1].allocations[1].characterKey == "Brannoc" and lines[1].allocations[1].mailQuantity == 6)
end

-- Restock rows: only what the bank character cannot give
do
	local FLASH = 4364
	local byCharacter = {
		Tindra = { [FLASH] = { mail = true, keep = 40, restock = true }, [BOLT] = { mail = true, keep = 5 } },
		Zed = { [FLASH] = { mail = true, keep = 20, restock = true } },
		Bank = { [THREAD] = { mail = true, keep = 10, restock = true } },
	}
	local holdings = { Tindra = { [FLASH] = 10 }, Zed = {}, Bank = { [THREAD] = 4 } }
	local rows = SL.RestockRows({
		byCharacter = byCharacter, bankKey = "Bank",
		heldWithRestocks = function(characterKey, itemID) return holdings[characterKey][itemID] or 0 end,
		bankSpare = function(itemID) return itemID == FLASH and 20 or 0 end,
	})
	local byKey = {}
	for _, row in ipairs(rows) do
		byKey[row.forCharacter .. ":" .. row.itemID] = row
	end
	check("Restock: the bank character's spare is taken off, earlier characters first", byKey["Tindra:" .. FLASH].quantity == 10
		and byKey["Zed:" .. FLASH].quantity == 20)
	check("Restock: the bank character's own shortfall is all needed", byKey["Bank:" .. THREAD].quantity == 6
		and byKey["Bank:" .. THREAD].restock == true)
	check("Restock: a rule without Restock gives no row", byKey["Tindra:" .. BOLT] == nil and #rows == 3)
end

-- A mail after part of a row came some other way still closes it
do
	local list = {}
	local row = SL.Add(list, { itemID = THREAD, quantity = 5, forCharacter = "Brannoc" })
	SL.NoteHeld(list, "Brannoc", held({ [THREAD] = 3 }), 10)
	SL.NoteSent(list, "Brannoc", THREAD, 2)
	check("Sent after part stocked: nothing more is needed", SL.Outstanding(row) == 0 and SL.Status(row) == "sent")
	SL.NoteHeld(list, "Brannoc", held({ [THREAD] = 5 }), 20)
	check("Sent after part stocked: the mail coming in closes the row", SL.IsStocked(row) and row.onItsWay == 0)
end

-- Two rows of one item for this character count what it holds once
do
	local rows = {
		{ itemID = THREAD, quantity = 4, forCharacter = "Maelis", sent = 0, stocked = 0 },
		{ itemID = THREAD, quantity = 3, forCharacter = "Maelis", restock = true, sent = 0, stocked = 0 },
	}
	check("Cart: held is added once per item", SL.CartNeeds(rows, "Maelis", held({ [THREAD] = 10 }))[THREAD].quantity == 17)
end

-- Rows the bank character's restock mail serves take nothing from its bags
do
	local row = { itemID = THREAD, quantity = 3, forCharacter = "Tindra", restock = true, mailedByRestock = true }
	SL.ShareBags({ row }, "Bank", held({ [THREAD] = 9 }))
	check("Restock: the bank character's own restock mail serves its rows", row.here == 0 and #SL.MailLines({ row }, "Bank") == 0)
end

-- Best place to get the rest
do
	local row = { itemID = THREAD, quantity = 5, forCharacter = "Brannoc", here = 0 }
	check("Best place: ready here first", SL.BestPlace({ here = 2, forCharacter = "Brannoc" }, { auctionPrice = 1 }).kind == "here")
	local place = SL.BestPlace(row, { holders = { { characterKey = "Brannoc", quantity = 50 },
		{ characterKey = "Bank", quantity = 3 }, { characterKey = "Tindra", quantity = 9 } } })
	check("Best place: the other character holding the most, never the one who wants it", place.kind == "character"
		and place.characterKey == "Tindra")
	check("Best place: a vendor unless the auction house is cheaper", SL.BestPlace(row, { soldByVendor = true, vendorPrice = 40,
		auctionPrice = 52 }).kind == "vendor" and SL.BestPlace(row, { soldByVendor = true, vendorPrice = 40, auctionPrice = 30 }).kind == "auction")
	check("Best place: a vendor without a known price still counts", SL.BestPlace(row, { soldByVendor = true, auctionPrice = 30 }).kind == "vendor")
	check("Best place: nothing known", SL.BestPlace(row, {}) == nil)
end

-- The /tw supplies add command
do
	local link = "|cffffffff|Hitem:14341::::::::60:::::|h[Rune Thread]|h|r"
	local parsed = SL.ParseAddCommand(link .. " 20 Brannoc")
	check("Command: a link, a count and a character", parsed.itemID == THREAD and parsed.quantity == 20 and parsed.characterName == "Brannoc")
	parsed = SL.ParseAddCommand("4339")
	check("Command: an item ID alone wants one, for nobody named", parsed.itemID == BOLT and parsed.quantity == 1 and parsed.characterName == nil)
	parsed = SL.ParseAddCommand("4339 Tindra")
	check("Command: a character without a count", parsed.quantity == 1 and parsed.characterName == "Tindra")
	check("Command: no item, nothing", SL.ParseAddCommand("Rune Thread 20") == nil)
end

-- Choosing the source
do
	local row = { itemID = BOLT, quantity = 10, forCharacter = "Brannoc", here = 0 }
	local shops = { auctionPrice = 110, craftCost = 88, crafter = "Brannoc" }
	local place = SL.BestPlace(row, shops)
	check("Source: crafting wins when it is cheaper than the auction house", place.kind == "craft"
		and place.characterKey == "Brannoc" and place.price == 88 and not place.chosen)
	check("Source: what crafting saves on one", SL.CraftSaving(place, shops) == 22)
	check("Source: the auction house when crafting costs more", SL.BestPlace(row, { auctionPrice = 80, craftCost = 88,
		crafter = "Brannoc" }).kind == "auction")
	local partial = { auctionPrice = 110, craftCost = 30, crafter = "Brannoc", craftMissingPrice = true }
	check("Source: a craft with a material without a price never wins", SL.BestPlace(row, partial).kind == "auction")
	check("Source: no recipe, no craft", SL.BestPlace(row, { craftCost = 1 }) == nil)

	SL.SetSource(row, "auction")
	place = SL.BestPlace(row, shops)
	check("Source: a picked source wins over a cheaper one", place.kind == "auction" and place.chosen == true)
	check("Source: no saving when not crafted", SL.CraftSaving(place, shops) == nil)
	SL.SetSource(row, "vendor")
	check("Source: a picked source nobody offers falls back to the cheapest", SL.BestPlace(row, shops).kind == "craft")
	SL.SetSource(row, "nonsense")
	check("Source: an unknown kind is the cheapest", row.source == nil)

	local options = SL.SourceOptions(row, { auctionPrice = 110 })
	check("Source: options in order, with why one is missing", options[1].kind == "craft" and options[1].reason == "noRecipe"
		and options[2].available and options[3].reason == "noVendor" and options[4].reason == "noneHeld")
end

-- Crafted rows are not bought
do
	local crafted = { itemID = BOLT, quantity = 10, forCharacter = "Maelis", sent = 0, stocked = 0 }
	local bought = { itemID = THREAD, quantity = 5, forCharacter = "Maelis", sent = 0, stocked = 0 }
	check("Bought: a craft is not", not SL.IsBought(crafted, { kind = "craft" }))
	check("Bought: a holder the player picked is not", not SL.IsBought({ source = "character" }, { kind = "character" }))
	check("Bought: a holder found as cheapest still is", SL.IsBought({}, { kind = "character" }))
	local places = { [BOLT] = { kind = "craft" }, [THREAD] = { kind = "vendor" } }
	local needs = SL.CartNeeds({ crafted, bought }, "Maelis", held({}), function(row) return SL.IsBought(row, places[row.itemID]) end)
	check("Bought: the cart leaves crafted rows out", needs[BOLT] == nil and needs[THREAD].quantity == 5)
end

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All checks passed")
