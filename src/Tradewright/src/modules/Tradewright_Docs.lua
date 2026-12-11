local _, Tradewright = ...

-- The website, where the desktop app comes from. The game cannot open links: it is shown to copy.
Tradewright.WEBSITE_URL = "https://tw.jonaskf.net"

--- Plain-text sections for the in-game Documentation tab.
Tradewright.DOCUMENTATION_SECTIONS = {
	{
		id = "start",
		title = "Getting started",
		body = [=[FIRST STEPS
• Open the window with /tw or /tradewright, or the minimap button.
• Open the auction house and run a full scan. Prices on every tab come from your scans or the desktop app.
• Open each of your professions once. Tradewright saves the recipes, so Crafts and Inventory know them.
• Scan the auction house again on later days. Usual prices, sales estimates and Opportunities need several days of scans.

PROFESSION PANEL
• Below the recipe Tradewright shows the reagents, what they cost and the profit.
• Add to queue puts the craft in the craft queue, shown here and on the Crafts tab.
• Recipes are saved again when you close the window, if they changed. /tw rescan reads the open profession anew.

CONTROLLER
With the Tradewright window, the bags or the bank open and out of combat (PlayStation buttons in brackets):
• D-pad moves the gold marker, also from one window to the next. Y (Triangle) jumps to the next open window.
• A (Cross) clicks, X (Square) right-clicks, B (Circle) goes back or closes.
• In the bags, A picks up or puts down an item and X uses it, as the mouse buttons do. Pick Lock works too.
• Y on a bag item opens its actions menu (move, sell, details and more).
• The bar under the window shows what each button does where the marker is.
• LB and RB (L1, R1) change tab. LT and RT (L2, R2) scroll. Buttons you use as Shift, Ctrl or Alt keep doing that.
• Settings, Keybinds sets a button that opens the window. Settings, General switches the controller off here.]=],
	},
	{
		id = "inventory_tab",
		title = "Inventory",
		body = [=[INVENTORY TAB
One row per item saved for your characters: what your recipes make or use, and other tracked items.

• Always shown: Item and Qty. Shown by default: Characters, Current AH, Avg craft and Profit each.
• Columns in the toolbar shows the others: Sales a day, Bags / bank, Last AH, Avg AH, Last craft, Profit, all and Seen.
• Drag a column header to move it; click it to sort. Hover a header to see what the column holds.

FILTERS
• Search matches item name, item ID, role and type.
• The dropdowns filter by character, role (Crafted, Crafting reagent, Crafted + reagent, Other) and item type.
• The time range sets how far back averages and charts look.
• Refresh reads bags and bank again on this character.

ITEM DETAILS
• Click a row for its auction price, averages, craft cost and where you hold it.
• The chart shows Price, Craft cost or Quantity; below it are the scanned recipes that make or use the item.
• Shift-click a row to link the item in chat.

PRICES
• Current AH comes from your auction house scans; an item never scanned has no price.
• The footer adds up quantity times price for the rows shown. These are estimates.]=],
	},
	{
		id = "crafts",
		title = "Crafts and the queue",
		body = [=[CRAFTS TAB
Every scanned recipe with its sale after the auction cut, reagent cost, profit and return (profit divided by reagent cost).
• Reagents: Use what I own counts reagents you hold as already paid for. Buy everything prices all of them at the auction house.
• Prices from: the auction house, or what you yourself sold and bought for.
• Make: how many to craft for the chosen days of sales, less what you already own.
• Click a row to see its reagents, then Add to queue.

QUEUE AND CART
• The queue is the list of crafts to make. To craft shows them; the profession window has the same list.
• The cart is what the queue still needs on this character. Buy it from the Cart tab of the auction house panel.
• Reagents held by another character are mailed by your bank character. See the Mail topic.

LEVELING ROUTE
The Leveling tab beside the profession window shows the cheapest recipes to craft for each stretch of skill.
• Choose what the crafted items are worth: sold to a vendor, sold at auction, disenchanted, or nothing.
• Sold at auction counts about a week of an item's sales; the other crafts count at vendor price.
• An item whose sales a day are not known yet counts for 7 sold. Hover a step to see how many of its crafts count.
• A craft that sells for more than its reagents cost counts as free when the route is chosen, so a recipe is not picked for needing many crafts.
• A recipe that makes a reagent for a later step counts for what that reagent would cost, for as many as later steps use.]=],
	},
	{
		id = "auction_panel",
		title = "Auction house panel",
		body = [=[The panel opens beside the auction house. It has three tabs.

SELL
• Lists what you can sell from your bags. Click a row to put the item in the sell slot.
• Check prices looks up the prices picked in the list beside it: your crafts, your items or both.
• Full scan reads every auction once. The server allows it only now and then; the button shows when it is ready.
• A lit Full scan button means many prices are older than an hour: one full scan updates them all, faster than checking them one by one.
• Post profitable queues the shown items that earn more after the auction house cut than a vendor pays, what you paid or their craft cost.
• Post all queues every shown item. Click Post next once per auction: the game does not let an addon post by itself. Skip leaves one out.
• Each item comes up with all you have of it. Instead of clicking Post next, press the post key (Settings, Keybinds) or a macro with /tw post.
• To buy many of an item, open its auctions and press the buy key (Settings, Keybinds) or a macro with /tw buy.
• Each press buys one auction, without the confirm popup, at the row you clicked: the first until you click another.
• The buy key pays at most the max shown under the auction house window per item: yours if you typed one,
  else the disenchant value less your margin. A row above it is passed over for the nearest one under it.
• An item listed far under its market price warns before it is posted: someone may be baiting a low post.
• The market price is read a quarter up the listings above the cheapest one. Settings, Auction house sets that mark and how far under warns.
• Keep holds back a number of an item. Protect leaves it out when posting many, on every character.
  Both are protected item rules: Settings, Protected items lists them all.

CART
• The reagents your queued crafts still need. Find selected searches for one, Check all looks up every price,
  Buy cheapest gets the price of the selected row and a second click buys it.

AUCTIONS
• Your own auctions. Check prices shows which are undercut.
• Cancel undercut cancels one per click, most undercut first. The deposit is lost and the item comes back by mail.]=],
	},
	{
		id = "mail",
		title = "Mail",
		body = [=[BANK CHARACTER
Pick one in Settings, Mail: the character that sells at the auction house and holds your reagents.

AT THE MAILBOX
• On the bank character: reagents your queued crafts need go to the crafters.
• Attach fills one mail, Attach all fills them one after another. Press Send in the mailbox for each.
• On other characters: crafted items and surplus go to the bank character.
• Review lists every item, what goes and what stays. Keep sets how many stay on this character and is remembered.

PROTECTED ITEMS
• Right-click an item in your bags or in Review and pick Protect… to keep it out of mail, the auction house or both.
• A rule is for all characters or one. Keep empty protects every one; a number lets only what is above it go.
• Protected items stay out of every mail: reagents for crafters, crafts, items to destroy and surplus.
• Restock: on a character's rule with a keep amount, the bank character mails that character back up to it.
  It counts what the character had when last played, and a restock on its way until it arrives.
• Settings, Protected items lists every rule. Add an item there by name, item ID or link, or drop one on +.]=],
	},
	{
		id = "supplies",
		title = "Supplies",
		body = [=[ASK FOR AN ITEM ON ANY CHARACTER
• Shift-Ctrl-click an item anywhere, pick Add to supplies… in the bag menu, use Add item in the Supplies tab,
  or type /tw supplies add <item link or ID> [count] [character].
• Say how many the character should have in all and which character needs them. What it already holds
  counts, so Got is what it has now and only the rest is bought or mailed.
• The same item for the same character adds to its row.

GET IT ON ANOTHER CHARACTER
• Supplies join the auction house cart and the vendor window, marked with the character they are for.
• The Supplies tab shows the best place for each: your bags, another character, a vendor or the auction house.
• Items in a mailbox (on Forever, what you buy at the auction house comes by mail) get a Take row in the mail panel.

MAIL IT BACK
• At a mailbox, the mail panel has a "Supplies for" row for each character. Attach sends only what is still needed.
• Protected items stay out of these mails. Keep amounts and reagents for your own crafts do not hold them back.
• When that character logs in holding the items, the row is Stocked up. Stocked-up rows go after 7 days.

RESTOCK
• A Restock rule the bank character cannot fill shows in the Supplies tab as a restock row, so you know to buy the rest.]=],
	},
	{
		id = "cart",
		title = "Cart",
		body = [=[YOUR CART FROM THE WEBSITE
• The Cart tab (or /tw cart) shows the cart of this auction house: what you put in it on the website, and what you add here.
• With the Tradewright desktop app, the website's cart arrives at each login. Without it, copy the cart on the website
  (Copy for addon) and use Paste from website.
• Lines are grouped by character: this character first, then your other characters, then any character.

ADD, TICK OFF, REMOVE
• Add: pick an item (type its name or ID, drop it on +, or Shift-click a link), say how many, for whom and an optional max price each.
• Tick a line off when you are done with it. Remove and Clear done remove lines; the website removes them too at the next sync.
• A group's budget (in gold) can be changed in its row. Press Enter to keep it.

BUYING
• At the auction house, the Cart in the side panel lists the open lines of this character and of any character.
• It buys up to each line's max price, and stops buying a group's lines once its budget is spent.
• Buy cheapest first asks the game for the price; the button then shows what you pay. Click it again (or press the buy key)
  within a minute to buy, or press Escape to cancel. When the price went up since the search, the purchase is cancelled.
• The buy key uses a line's max price too. What you buy counts on the line, and a line is done once all of it is bought.]=],
	},
	{
		id = "app",
		title = "Website and desktop app",
		body = [=[WHAT THEY GIVE
• The website shows the prices and price history of your auction house, and keeps your cart.
• The desktop app brings them into the game: prices stay up to date on days you don't scan, and your cart arrives at each login.
• Everything in Tradewright works without them.

WHERE TO GET THEM
• ]=] .. Tradewright.WEBSITE_URL .. [=[

• /tw app, or a click on the server data note at the bottom of the window, shows the address to copy.]=],
	},
	{
		id = "destroying",
		title = "Destroying",
		body = [=[DISENCHANT WINDOW
• Open it with /tw destroy, the Disenchant window button in the Destroying tab, or Add to the disenchant list in the bag menu.
• In the Destroying tab, Owned: right-click an item in this character's bags to put it on the list, or to take it off.
• An empty list is filled with every item in your bags that is worth more disenchanted than sold.
• Each press of the big button disenchants the next item: the game does not let an addon disenchant by itself.
  Bind a key to it in Settings, Keybinds. The one key there also posts and buys at the auction house.
• The button waits while a disenchant is under way, while loot is open and in combat.
• Protected items and items the game refuses (skill too low) stay on the list and are passed over. Click a refused one to try it again.
• The list lasts until you log out. What each disenchant gave shows in the History view, and the window adds up this session.]=],
	},
	{
		id = "bags",
		title = "Bags",
		body = [=[Tradewright Bags is optional. Switch it in Settings, Bags, or with /tw bags on and /tw bags off.
• Items are grouped by category. Bags, Bank, Both and Log switch the view; Log lists what entered and left the bags.
• Other characters show as tabs. Their items can be looked at, not moved.
• Select several stacks, then Actions: move, sell or destroy. Destroying needs one click per stack.
• Destroy cheapest destroys the junk stack a vendor pays least for when the bags are full. It cannot be undone.
• Reagents deposits crafting reagents in the bank, or takes out what the craft queue needs.]=],
	},
	{
		id = "farming",
		title = "Farming",
		body = [=[A FARM
• Press Start farm on the Farming tab, or type /twfarm start. Loot for a while, then press Stop and save.
• The farm window shows the gold an hour so far. It pauses when you stand still; Settings, Farming sets after how long.
• A farm records what you looted and, outdoors, where: its route. In a dungeon it keeps time and loot, no spots.
• Start this farm adds a new run to a saved farm; Start and follow route also points the way along its spots.

MY FARMS
• Then is the gold an hour at the prices of that day, Now at today's prices.
• Worth is the usual price after the auction cut for items known to sell, and the vendor price for the rest.
• Route shows the spots your runs kept, Instance for dungeon runs, None for runs saved before routes were kept.

WHAT TO FARM
• Trade goods ranked by Traded a day: usual price times estimated sales. It is a ranking, not income.
• An item needs full scans on 5 different days. Early estimates lists the rest from fewer scans.

ROUTES
• Type an item you have looted, or Ctrl-click it in the game's bags or a chat link: one route per zone through its mobs and nodes.
• In the Tradewright bag window Ctrl-click selects items, so type the name there.
• Worth a loot counts every drop that sells and the coin. Skinning, mining and herbs count only if this character has the profession.
• Only loots you opened count, never kills: a group member's loot is not seen. With few loots seen a route reads Few loots.
• Mobs on the way adds the mobs of a zone to a node route, and the nodes to a mob route.
• Follow route points the waypoint arrow at the nearest spot, then the next one each time you loot there or come close. Nothing is drawn on the map.
• Gold an hour shows once a saved farm ran through the same mobs and nodes in that zone.
• Not sure what to farm? Items lists everything you looted, by what its best mob or node is worth a loot.
• Mobs and nodes lists everything you looted from, by worth a loot, with what each gives most.
• Search finds items by name; in Mobs and nodes it also finds a mob or node by the name of something it drops.
• Both start in the zone you are in; Zone: all zones shows everything. Counts for me hides what this character cannot gather.
• The side pane maps where the picked mob or node was looted, in any zone. Hover a spot for its coordinates, click it for the waypoint.
• The map bar says how far you are from the nearest spot; Me fits you into the map too, to see the way there.
• Density is the most of a mob you have seen together, and the most different ones seen within 10 minutes (nameplates on). It is not a spawn count.
• Mobs you only passed show as Seen only.
• On the map, filled dots are where you looted, rings where a mob came into view: about there, within your nameplate range.
• Dungeons you run show in the zone filter: mobs seen and looted a run, and what a run of them is worth.]=],
	},
	{
		id = "prices",
		title = "Usual price and sales a day",
		body = [=[USUAL PRICE
• Each day you scan, Tradewright keeps one price per item: the middle of the lowest prices it saw that day.
• The usual price is the middle of those daily prices over the last 14 days. Settings can change the window.
• One odd listing does not move it. The usual range is where the middle half of those days fell.
• An item needs scans on 5 different days first. Until then deals and movers use its 7-day average.
• A day is added the first time you log in after it ended.
• Hourly prices are kept 7 days and daily prices 180 days; Settings changes both, up to 2 years. Days older than 90 days are kept as one price a week.
• When saved prices come close to what the game can load, the oldest go first and chat says so.
• Settings shows how full the saved prices are; /tw storage lists every saved file.

SALES A DAY, ESTIMATED
• The auction house shows what is listed, never what was sold.
• Tradewright compares an item's listed quantity between two of your scans at most 26 hours apart.
• What is gone counts as sold. Cancelled and expired auctions also disappear, so the figure runs high.
• New listings between two scans hide sales. Read it as "at most about this many".
• Your own sales of an item are the lowest the figure can be.
• It needs two scans of the item within 26 hours and shows the day after.
• "Few sales seen" means it rests on fewer than five pairs of scans.

PRICE STEPS
• A full scan also keeps the cheapest prices of each item and how many are listed at each. Price gaps and "Cheapest steps" use them.

LISTED SUPPLY LASTS
• Listed quantity divided by sales a day. It counts every listing, also overpriced ones that will not sell.]=],
	},
	{
		id = "opportunities",
		title = "Opportunities",
		body = [=[WHAT TO BUY OR SELL RIGHT NOW
The Opportunities tab has four lists. Each shows the sums behind a row and what could go wrong when you click it.
• Flips: listed well below the usual price and known to sell. Buy, then list at the usual price.
• Sure things: listed below what a vendor pays. Buy, then sell to any vendor.
• Price gaps (risky): a few cheap listings below a much higher next price. Buy them, relist below the next price.
• Sell now: things you own priced 10% or more above usual that sell.

WHAT THE LISTS NEED
• One full scan fills Sure things.
• Flips, Price gaps and Sell now need a usual price: scans on 5 different days, today included.
• They also need a sales estimate: two scans of an item within a day, so scan twice on some days.
• The "Usual price known for" card shows how far along your scans are.

WHEN A LIST IS EMPTY
The list counts how many items are left after each rule, for example:
• 7,071 items in the last scan
• 312 have a usual price
• 40 are 25% or more below it
• 3 sell 1 or more a day
• 0 make 1g or more
The first step that leaves nothing is marked, with the setting or the scan that gets past it.

HOW SURE A ROW IS
• Early: its usual price rests on only 2 to 4 days. Shown only when you turn it on in Settings, and left out of the totals.
• A "?" after Sales a day: the estimate rests on few pairs of scans or only on your own sales.
• Settings, Opportunities sets how cheap, how busy and how profitable a row must be.]=],
	},
}

--- The Help topics in the client's language, where a translation has been added.
function Tradewright:GetDocumentationSections()
	local topics = {}
	for index, topic in ipairs(self.DOCUMENTATION_SECTIONS) do
		topics[index] = self.LocalizeHelpTopic and self:LocalizeHelpTopic(topic) or topic
	end
	return topics
end
