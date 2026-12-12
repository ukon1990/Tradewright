-- Run with: lua5.1 tests/test_table_rows.lua (from Tradewright root)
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
for _, path in ipairs({ root .. "/src/util/Tradewright_FilterLogic.lua", root .. "/src/util/Tradewright_CoreHelpers.lua",
	root .. "/../Tradewright_UI/src/ui/Tradewright_Table.lua", root .. "/../Tradewright_UI/src/ui/Tradewright_TableLayout.lua" }) do
	local chunk, err = loadfile(path)
	assert(chunk, err)
	chunk("Tradewright", pe)
end
local TableMixin = pe.TableMixin

local function newTable(scroll, height)
	local widget = setmetatable({ rowHeight = 20, virtualOverscan = 2 }, { __index = TableMixin })
	widget.scrollFrame = {
		GetVerticalScroll = function() return scroll end,
		GetHeight = function() return height end,
	}
	return widget
end

-- Virtual row window
local first, last = newTable(0, 100):GetVirtualRowRange(50)
check("Window: top rows plus overscan below", first == 1 and last == 7, first .. "-" .. last)
first, last = newTable(200, 100):GetVirtualRowRange(50)
check("Window: overscan on both sides", first == 9 and last == 17, first .. "-" .. last)
first, last = newTable(0, nil):GetVirtualRowRange(50)
check("Window: unlaid-out frame uses default height", first == 1 and last == 18, first .. "-" .. last)
local _, tinyLast = newTable(0, 10):GetVirtualRowRange(50)
check("Window: tiny frame uses default height", tinyLast == 18, tinyLast)
first, last = newTable(2000, 100):GetVirtualRowRange(10)
check("Window: scrolled past the end shows the last rows", first == 6 and last == 10, first .. "-" .. last)
first, last = newTable(0, 100):GetVirtualRowRange(3)
check("Window: fewer rows than fit", first == 1 and last == 3)

-- Paging
local rows = {}
for i = 1, 25 do
	rows[i] = i
end
local paged = setmetatable({ displayRows = rows, maxRows = 10, pager = true, page = 3 }, { __index = TableMixin })
paged:ApplyPage()
check("Page: last page holds the rest", #paged.displayRows == 5 and paged.displayRows[1] == 21 and paged.totalRowCount == 25)
check("Page: bounds", paged.pageCount == 3 and paged.pageFirst == 21 and paged.pageLast == 25)
local noPager = setmetatable({ displayRows = rows, maxRows = 10, page = 3 }, { __index = TableMixin })
noPager:ApplyPage()
check("Page: without a pager only the first page", noPager.displayRows[1] == 1 and #noPager.displayRows == 10)
local single = setmetatable({ displayRows = { 1, 2 }, maxRows = 10 }, { __index = TableMixin })
single:ApplyPage()
check("Page: one page keeps every row", #single.displayRows == 2 and single.pageCount == 1)

-- Selection: a page that records its selection after SetSelectedRow still shows the row clicked
do
	local function fakeRow(rowData)
		local row = { rowData = rowData, IsShown = function() return true end }
		row.selectedFill = { SetShown = function(_, shown) row.lit = shown end }
		return row
	end
	local picked
	local widget = setmetatable({ rowPool = { fakeRow("a"), fakeRow("b") } }, { __index = TableMixin })
	widget.isRowSelected = function(rowData) return rowData == picked end
	picked = "a"
	widget:SetSelectedRow("a")
	widget:SetSelectedRow("b") -- the page's click handler, before it records the new pick
	picked = "b"
	check("Selection: painted from the old pick until repainted", widget.rowPool[1].lit and not widget.rowPool[2].lit)
	widget:RefreshSelection() -- what a row click does after the page's handler
	check("Selection: the row clicked after the repaint", widget.rowPool[2].lit and not widget.rowPool[1].lit)
end

-- Sorting: keys worked out once per row, equal keys in a fixed order, a missing number counts as 0
do
	local column = { id = "price", sortable = true }
	local widget = setmetatable({ sortKey = "price", sortAsc = true, columnsById = { price = column } }, { __index = TableMixin })
	widget.rows = { { _rowIdentity = "b", price = 5 }, { _rowIdentity = "a", price = 5 }, { _rowIdentity = "c", price = 1 },
		{ _rowIdentity = "d" } }
	local function order()
		local out = {}
		for _, row in ipairs(widget:GetSortedRows()) do
			out[#out + 1] = row._rowIdentity
		end
		return table.concat(out, ",")
	end
	check("Sort: smallest first, equal keys by identity, no value as 0", order() == "d,c,a,b", order())
	widget.sortAsc = false
	check("Sort: largest first, equal keys still by identity", order() == "a,b,c,d", order())
	column.sortValue = function(row) return row._rowIdentity == "c" and "Zed" or "apple" end
	widget.sortAsc = true
	widget._sorted = nil
	check("Sort: text ignores case", order() == "a,b,d,c", order())
	column.sortValue, column.compare = nil, function(left, right) return (left.price or 0) - (right.price or 0) end
	widget._sorted = nil
	check("Sort: a column's own compare", order() == "d,c,a,b", order())
end

-- Sorting in background work: the same order, pausing as it goes, and kept for showing the rows.
do
	local column = { id = "price", sortable = true }
	local widget = setmetatable({ sortKey = "price", sortAsc = true, columnsById = { price = column }, columns = { column } },
		{ __index = TableMixin })
	widget.LabelWidth = function() return 0 end
	local many = {}
	for index = 1, 600 do
		many[index] = { _rowIdentity = string.format("%04d", index), price = (index * 37) % 101 }
	end
	local pauses = 0
	widget:PrepareRows(many, function() pauses = pauses + 1 end)
	widget.rows = many
	local sorted = widget:GetSortedRows()
	local inOrder = #sorted == 600
	for index = 2, #sorted do
		local a, b = sorted[index - 1], sorted[index]
		inOrder = inOrder and (a.price < b.price or (a.price == b.price and a._rowIdentity < b._rowIdentity))
	end
	check("Prepare: sorted as the table sorts", inOrder)
	check("Prepare: pauses for every row and while sorting", pauses > 600, pauses)
	check("Prepare: showing the rows takes the prepared order", widget:GetSortedRows() == sorted and widget._sortedFrom == many)
end

if failed > 0 then
	print(failed .. " table row check(s) failed")
	os.exit(1)
end
print("All table row checks passed")
