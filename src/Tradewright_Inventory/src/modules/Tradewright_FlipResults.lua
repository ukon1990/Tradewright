local _, Tradewright = ...

-- What the player's flips really made, read from the ledger (see FlipResultLogic). A purchase becomes a
-- flip in two steps, because the game only tells what a won auction cost in its mail: the buyout is
-- noted here when it is confirmed, and the ledger marks the purchase when the mail is collected.

--- Notes `quantity` units of `itemID` just bought as a flip for `copper` (nil when the game does not
--- tell). Saved, as the mail is often collected in a later session.
function Tradewright:NoteFlipPurchase(itemID, quantity, copper)
	local ledger = self:InitLedger()
	if ledger then
		ledger.flipBought = ledger.flipBought or {}
		self.FlipResultLogic.NoteBought(ledger.flipBought, itemID, quantity, copper, time())
		self:GetState().flipResults = nil
	end
end

--- The result of every flipped item and the totals (`FlipResultLogic.Summarize`), plus
--- `totals.waitingCost`: copper paid for flips whose mail is not collected yet. Cached until the ledger
--- or the waiting purchases change.
function Tradewright:GetFlipResults()
	local state = self:GetState()
	if not state.flipResults then
		local rows, totals = self.FlipResultLogic.Summarize(self:GetLedgerEvents())
		local ledger = self:InitLedger()
		totals.waitingCost = self.FlipResultLogic.WaitingCost(ledger and ledger.flipBought, time())
		for _, row in ipairs(rows) do
			row._rowIdentity = tostring(row.itemID)
		end
		state.flipResults = { rows = rows, totals = totals }
	end
	return state.flipResults.rows, state.flipResults.totals
end

--- Copper spent on flips that are bought and not sold yet, those still in the mailbox included.
function Tradewright:GetUnsoldFlipCost()
	local _, totals = self:GetFlipResults()
	return totals.unsoldCost + totals.waitingCost
end

--- Writes off what is left of an item's flips, so it no longer counts as still to sell: the player
--- used the items or sold them another way.
function Tradewright:CloseUnsoldFlips(itemID)
	self.FlipResultLogic.CloseUnsold(self:GetLedgerEvents(), itemID)
	self:GetState().flipResults = nil
end
