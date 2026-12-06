-- Option lists for the select settings of the Settings tab.
local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
local SettingsChoices = {}
Tradewright.SettingsChoices = SettingsChoices

-- `scale` multiplies the value before formatting (0.25 -> "25%").
function SettingsChoices.Choices(values, format, scale)
	local options = {}
	for _, value in ipairs(values) do
		options[#options + 1] = { value = value, label = string.format(format, value * (scale or 1)) }
	end
	return options
end

-- How long daily prices are kept: up to a year in days, then in years.
function SettingsChoices.DailyRetention()
	local options = SettingsChoices.Choices({ 90, 180 }, L["%d days"])
	options[#options + 1] = { value = 365, label = L["1 year"] }
	options[#options + 1] = { value = 730, label = L["2 years"] }
	return options
end

-- Shares of the market price for the low-price warning, with Off first.
function SettingsChoices.LowPrice()
	local options = SettingsChoices.Choices({ 0.25, 0.35, 0.5, 0.75 }, L["%d%% of the market price"], 100)
	table.insert(options, 1, { value = 0, label = L["Off"] })
	return options
end

-- Copper amounts as plain "25s" / "1g" labels.
function SettingsChoices.Money(values)
	local options = {}
	for _, copper in ipairs(values) do
		local label = copper >= 10000 and string.format("%dg", copper / 10000) or string.format("%ds", copper / 100)
		options[#options + 1] = { value = copper, label = label }
	end
	return options
end
