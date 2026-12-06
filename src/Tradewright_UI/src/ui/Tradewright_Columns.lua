local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Column definitions shared by the tables (the column fields are described in Tradewright_Table.lua),
-- and the percent texts they show.

--- "12%" for 0.12, "-" when there is no value.
function Tradewright:FormatPercent(fraction)
	if not fraction then
		return "-"
	end
	return string.format("%d%%", math.floor(fraction * 100 + 0.5))
end

--- A drop chance from `loots` loots: "12%", "~12%" while there are few, "-" when too few to say.
function Tradewright:FormatDropChance(share, loots)
	local confidence = self.SourceLogic.ChanceConfidence(loots)
	if confidence == "none" then
		return "-"
	end
	return (confidence == "rough" and "~" or "") .. self:FormatPercent(share)
end

--- FormatDropChance for a line with room to say why there is none: "Too few loots (4)".
function Tradewright:DescribeDropChance(share, loots)
	if self.SourceLogic.ChanceConfidence(loots) == "none" then
		return string.format(L["Too few loots (%d)"], loots)
	end
	return self:FormatDropChance(share, loots)
end

--- "+12%" or "-12%" for a change of 0.12 or -0.12, "-" when there is no value.
function Tradewright:FormatSignedPercent(fraction)
	if not fraction then
		return "-"
	end
	return string.format("%+d%%", math.floor(fraction * 100 + 0.5))
end

--- FormatSignedPercent in green when the change is good and red when it is bad; a change that
--- rounds to 0% stays uncoloured. A rise is good unless `lowerIsGood` (a lower price when buying).
function Tradewright:FormatPercentChange(fraction, lowerIsGood)
	local text = self:FormatSignedPercent(fraction)
	if not fraction or math.abs(fraction) < 0.005 then
		return text
	end
	local good = fraction > 0
	if lowerIsGood then
		good = not good
	end
	return self:Colorize(text, good and "success" or "danger")
end

--- CreateItemColumn for rows with `itemID` and an optional `name` (the item's own name when missing).
--- `spec` takes every CreateItemColumn field; getItemID and getName are only needed to read other fields.
function Tradewright:ItemColumn(spec)
	spec.getItemID = spec.getItemID or function(row) return row.itemID end
	spec.getName = spec.getName or function(row) return row.name or self:GetItemDisplayName(row.itemID) end
	return self:CreateItemColumn(spec)
end

--- A right-aligned number column showing `spec.format(value)`, or "-" when the row has no value.
--- `spec`: id, label, width, minWidth (shrinks to it in a narrow table), format, optional. The number is `row[spec.field or spec.id]`, or `spec.value(row)`.
--- Grows past `width` to fit its widest value, or as wide as the column `spec.fitWidthOf` grows.
--- Sortable unless `sortable = false`: highest first, rows without a value last; `sortValue` overrides the sort.
function Tradewright:NumberColumn(spec)
	local value = spec.value or function(row) return row[spec.field or spec.id] end
	local sortable = spec.sortable ~= false
	return {
		id = spec.id, label = spec.label, width = spec.width, minWidth = spec.minWidth, justifyH = "RIGHT", optional = spec.optional,
		fitContent = spec.fitWidthOf == nil, fitWidthOf = spec.fitWidthOf,
		sortable = sortable, defaultSort = sortable and "desc" or nil,
		sortValue = spec.sortValue or function(row) return tonumber(value(row)) or -1 end,
		getText = function(row)
			local number = value(row)
			return number and spec.format(number) or "-"
		end,
	}
end

--- NumberColumn for copper, shown short ("12g 40s").
function Tradewright:MoneyColumn(spec)
	spec.format = function(copper) return self:FormatCopperShort(copper) end
	return self:NumberColumn(spec)
end

--- Column for a drop chance: `row.share` of `lootsOf(row)` loots. Rows with too few loots sort last.
function Tradewright:DropChanceColumn(spec, lootsOf)
	spec.value = function(row)
		return self.SourceLogic.ChanceConfidence(lootsOf(row)) ~= "none" and row.share or nil
	end
	local column = self:NumberColumn(spec)
	column.getText = function(row) return self:FormatDropChance(row.share, lootsOf(row)) end
	return column
end

--- NumberColumn for a fraction, shown as a percent.
function Tradewright:PercentColumn(spec)
	spec.format = function(fraction) return self:FormatPercent(fraction) end
	return self:NumberColumn(spec)
end
