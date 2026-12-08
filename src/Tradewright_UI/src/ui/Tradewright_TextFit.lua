local _, Tradewright = ...

-- Heights that follow the text: the game's text size setting makes fonts taller than the layout's own sizes.

local measureText

local function lineHeight(font)
	measureText = measureText or UIParent:CreateFontString(nil, "OVERLAY")
	measureText:Hide()
	measureText:SetFontObject(font)
	measureText:SetText("Ag")
	return measureText:GetStringHeight()
end

--- The height of one line in each of `fonts` under each other plus `padding`, at least `least`.
function Tradewright:StackedTextHeight(fonts, padding, least)
	local height = padding
	for _, font in ipairs(fonts) do
		height = height + lineHeight(font)
	end
	return math.max(least, math.ceil(height))
end
