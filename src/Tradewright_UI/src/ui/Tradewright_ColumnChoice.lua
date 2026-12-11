local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Which columns a table shows. A table created with `columnsKey` shows only the columns the player
-- left on in the settings (`columns.<key>.<column id>`); a column marked `hiddenByDefault`, or listed in
-- HIDDEN_BY_DEFAULT, starts off.
-- The first column (the item or recipe) is always shown. The Columns settings page lists them.

-- Columns that start off: the rarely needed ones, so a new player sees a table that fits.
local HIDDEN_BY_DEFAULT = {
	market = { marketHigh = true, listedTrend = true, listingCount = true },
	crafts = {},
}

local function defaultShown(key, column)
	return not (column.hiddenByDefault or (HIDDEN_BY_DEFAULT[key] or {})[column.id])
end

local function settingPath(key, column)
	return "columns." .. key .. "." .. tostring(column.id)
end

local function isShown(pe, key, column, index)
	return index == 1 or column.id == nil or pe:GetSetting(settingPath(key, column), defaultShown(key, column)) ~= false
end

--- The columns of table `key` the player chose to see, in their order.
function Tradewright:ShownColumns(key, columns)
	local shown = {}
	for index, column in ipairs(columns or {}) do
		if isShown(self, key, column, index) then
			shown[#shown + 1] = column
		end
	end
	return shown
end

--- Applies a changed column choice to the open tables of `key`.
function Tradewright:RefreshTableColumns(key)
	for widget in pairs(self.ReusableTables or {}) do
		if widget.columnsKey == key and widget.allColumns then
			widget:SetColumns(widget.allColumns)
		end
	end
end

--- A settings section with a switch per column of table `key` (`columns` as the table gets them).
function Tradewright:ColumnSettingsSection(key, title, columns, note)
	local items = { note and { kind = "note", text = note } or nil }
	for index, column in ipairs(columns) do
		if index > 1 and column.id then
			items[#items + 1] = { kind = "check", label = column.tooltipTitle or column.label or column.id, path = settingPath(key, column),
				default = defaultShown(key, column), onChange = function(pe) pe:RefreshTableColumns(key) end }
		end
	end
	return { title = title, items = items }
end

--- The Columns settings category: the Market and Crafts tables.
function Tradewright:ColumnSettingsSections()
	return {
		self:ColumnSettingsSection("market", L["Market"], self:BuildMarketTableColumns(),
			L["Choose the columns each table shows. The item column always shows."]),
		self:ColumnSettingsSection("crafts", L["Crafts"], self:BuildCraftsTableColumns()),
	}
end
