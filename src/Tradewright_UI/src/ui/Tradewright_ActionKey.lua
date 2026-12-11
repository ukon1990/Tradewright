local _, Tradewright = ...

-- The one key: a single key binding that posts, buys or disenchants, whichever fits where the
-- player is. A key binding runs one thing, so this is a secure button the binding clicks
-- (Bindings.xml: CLICK TradewrightActionButton:LeftButton). Buying needs only the key press, so it
-- runs from the button's PreClick. Disenchanting is a macro the button runs, and posting a click
-- it makes on the game's Post button: clicked from addon code, the game's post code and its
-- confirmation popup would run as addon code and later get the game's controller actions blocked.
--
-- PreClick picks the action and aims the button (Disenchant window's macro, or the Post button);
-- PostClick clears it again, so a later press never reuses an old aim. Attributes can't change in
-- combat, so in combat the button stays cleared and a press does nothing.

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
		button:SetAttribute("clickbutton", nil)
	end
end

local function onPostClick(button)
	clearAim(button)
	if button.posting then
		button.posting = nil
		Tradewright:FinishAuctionPost()
	end
end

-- Aims the button at the game's Post button, or at nothing when there is nothing to post now.
local function aimPost(pe, button)
	local postButton = pe:BeginAuctionPost()
	button:SetAttribute("type", postButton and "click" or nil)
	button:SetAttribute("clickbutton", postButton)
	button.posting = postButton ~= nil
end

local function aimDisenchant(pe, button)
	local macro = pe:GetSalvageMacroText()
	button:SetAttribute("type", macro and "macro" or nil)
	button:SetAttribute("macrotext", macro)
end

local function onPreClick(button)
	if InCombatLockdown() then
		return
	end
	local pe = Tradewright
	local action = pickAction(pe)
	if action == "post" and pe.BeginAuctionPost then
		aimPost(pe, button)
	elseif action == "buy" and pe.PressAuctionBuyKey then
		pe:PressAuctionBuyKey()
	elseif action == "disenchant" and pe.GetSalvageMacroText then
		aimDisenchant(pe, button)
	end
end

-- Never shown: only the key binding clicks it. Made at load so the key works from the start.
local button = CreateFrame("Button", BUTTON_NAME, UIParent, "SecureActionButtonTemplate")
button:Hide()
-- One click direction only, the one key bindings use, so a press is one action.
button:RegisterForClicks(GetCVarBool("ActionButtonUseKeyDown") and "AnyDown" or "AnyUp")
button:SetScript("PreClick", onPreClick)
button:SetScript("PostClick", onPostClick)
