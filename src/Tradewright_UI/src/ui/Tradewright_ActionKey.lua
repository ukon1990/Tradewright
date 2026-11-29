local _, Tradewright = ...

-- The one key: a single key binding that posts, buys or disenchants, whichever fits where the
-- player is. A key binding runs one thing, so this is a secure button the binding clicks
-- (Bindings.xml: CLICK TradewrightActionButton:LeftButton). Disenchanting needs a secure button;
-- posting and buying need only the key press, so they run from the button's PreClick.
--
-- PreClick picks the action and, for a disenchant, aims the button with the Disenchant window's
-- macro; PostClick clears it again, so a later press never reuses an old aim. Attributes can't
-- change in combat, so in combat the button stays cleared and a press does nothing.

local BUTTON_NAME = "TradewrightActionButton"

-- "post" while the sell frame or a post list is up, "buy" elsewhere at the auction house,
-- "disenchant" away from it.
local function pickAction(pe)
	if not (pe.IsAuctionHouseFrameOpen and pe:IsAuctionHouseFrameOpen()) then
		return "disenchant"
	end
	local bulk = pe:GetState().auctionBulk
	if (bulk and bulk.running == true) or (pe.GetAuctionPostButton and pe:GetAuctionPostButton()) then
		return "post"
	end
	return "buy"
end

local function clearAim(button)
	if not InCombatLockdown() then
		button:SetAttribute("type", nil)
		button:SetAttribute("macrotext", nil)
	end
end

local function onPreClick(button)
	if InCombatLockdown() then
		return
	end
	local pe = Tradewright
	local action = pickAction(pe)
	if action == "post" and pe.PressAuctionPostKey then
		pe:PressAuctionPostKey()
	elseif action == "buy" and pe.PressAuctionBuyKey then
		pe:PressAuctionBuyKey()
	elseif action == "disenchant" and pe.GetSalvageMacroText then
		local macro = pe:GetSalvageMacroText()
		button:SetAttribute("type", macro and "macro" or nil)
		button:SetAttribute("macrotext", macro)
	end
end

-- Never shown: only the key binding clicks it. Made at load so the key works from the start.
local button = CreateFrame("Button", BUTTON_NAME, UIParent, "SecureActionButtonTemplate")
button:Hide()
-- One click direction only, the one key bindings use, so a press is one action.
button:RegisterForClicks(GetCVarBool("ActionButtonUseKeyDown") and "AnyDown" or "AnyUp")
button:SetScript("PreClick", onPreClick)
button:SetScript("PostClick", clearAim)
