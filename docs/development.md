# Developing Tradewright

How to set up the tools, run the tests and copy the addons into your game folders. Rules for contributors and agents are in [AGENTS.md](../AGENTS.md).

## Setup

| Tool | Used for | Arch | Other |
| --- | --- | --- | --- |
| Node.js | `npm` scripts, deploy | `sudo pacman -S nodejs npm` | [nodejs.org](https://nodejs.org) |
| Python 3 | test and lint runners | `sudo pacman -S python` | system package |
| Lua 5.1 (`lua5.1`) | offline tests | `sudo pacman -S lua51` | Debian/Ubuntu: `sudo apt install lua5.1` |
| luacheck | lint | `sudo pacman -S luacheck` | Debian/Ubuntu: `sudo apt install lua-check`; anywhere: `luarocks install luacheck` |

On Arch, all at once:

```bash
sudo pacman -S --needed nodejs npm python lua51 luacheck
```

If luacheck lives somewhere off `PATH`, point to it with `LUACHECK=/path/to/luacheck`.

## Test and lint

```bash
npm test
```

This runs the offline Lua tests and then lint. No WoW client is needed.

```bash
npm run lint
```

Lint only: luacheck, plus limits of 700 lines per file, 40 lines per function, complexity 10 and 5 parameters.

Existing debt is frozen in `scripts/lint-baseline.json`, so lint fails only on new or worse code. After a cleanup that lowers debt, lock it in:

```bash
npm run lint:baseline
```

## Deploy to the game

Target AddOns folders are per machine: copy `deploy.config.local.example.json` to `deploy.config.local.json` (untracked) and fill in your paths, e.g. `{"targets": {"forever": "/path/to/_forever_/Interface/AddOns"}}`.

```bash
npm run deploy:dry
```

```bash
npm run deploy:local
```

`deploy:local` copies the addons into every AddOns folder you configured; `deploy:forever` and `deploy:retail` copy to a single one. In game, `/reload` picks up changed files. New `.lua` files or TOC changes need a full client restart. `/tw` (or `/tradewright`) opens the UI.

## Release

```bash
npm run package
```

builds `dist/Tradewright-<version>.zip`: the seven addon folders with the same files a deploy copies (no tests, no docs; licence files included).

The version is kept in `package.json`. `npm run release` writes it into every TOC, and the addon reads it from its TOC when it loads, so it is never typed anywhere else. `npm test` fails when a TOC differs.

The game patch the pack is built for is kept there too, under `interface`: one number for retail and one for Forever (120107 is 12.1.7, 16001 is 1.60.1). After a game patch, change it there and run `npm run interface`, which writes it into the Interface line of every TOC. `npm test` fails when a TOC differs here as well.

To release a version:

1. Add its entry (`## 1.0.1`) at the top of `CHANGELOG.md`. That entry becomes the release notes.
2. `npm run release -- 1.0.1` sets the version, runs `npm test`, commits the version files with the changelog and creates the tag `v1.0.1`. Other uncommitted work is left alone. Without a version it releases the one `package.json` already has. Nothing is pushed.
3. Run `npm run storage:report -- --migrate "<WoW folder>/WTF/Account/<account>/SavedVariables"` on a retail and a Forever account with real data (see [Saved data](#saved-data)): every file must load and nothing may differ.
4. Smoke test in game on Forever and on retail: loads without errors, full scan, profession scan, Crafts tab, one post and one cancel. Repeat the Crafts tab and a mailbox visit with the client set to another language.
5. `git push origin HEAD v1.0.1`. The Release workflow tests, packages and attaches the zip to a GitHub release.
6. Upload the zip on CurseForge, or let the workflow do it (below).

If the smoke test fails before the push: `git tag -d v1.0.1`, fix, and run the release command again.

`npm run package` builds two zips. `Tradewright-<version>.zip` leaves out the app-only addons (`APP_ONLY` in `scripts/addon-files.mjs`: `Tradewright_Data`) and is the one GitHub and CurseForge get; the core addons work without `Tradewright_Data`. `Tradewright-<version>-app.zip` holds every addon and goes only to the desktop app's feed. The workflow also writes `dist/manifest.json` (`node scripts/release-manifest.mjs`: version; `zip`, `sha256` and `zipSize` of the app zip; folders; `plainZip` with `name`, `sha256` and `size` of the plain zip; interface numbers) and uploads both zips and the manifest to `s3://<bucket>/releases/addons/`, where the Tradewright desktop app looks for updates. The release job runs in the GitHub environment `addon-release`: set it up with required reviewers and a deployment rule that allows only tags (`v*`), and keep its secrets there as environment secrets, not repository secrets:

- `ADDON_RELEASE_SIGNING_KEY`: the addon signing key (Ed25519 private key, PEM) made with `desktop/scripts/release-key.sh addons` in the desktop repo. The desktop app trusts this key for addon releases only and carries its public key.
- `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`: of an IAM user that may only write `releases/addons/*` in the bucket. Only the upload step sees them.

It also needs the variables `ADDON_RELEASE_BUCKET` and `AWS_REGION`; without the AWS keys or variables the upload step is skipped with a notice. The app refuses an unsigned manifest, so the workflow signs it with `ADDON_RELEASE_SIGNING_KEY`: it writes `dist/manifest.json.sig`, the base64 of `openssl pkeyutl -sign -rawin` over the manifest's bytes, and uploads it next to the manifest (no-cache, like the manifest). Without that secret nothing is uploaded for the app, with a notice.

One-time CurseForge setup:

- Create the project. Check that a file can be marked for the Forever game version as well as retail.
- Credit and link CraftSim in the description: the Midnight specialization data is derived from it (see `src/Tradewright_Professions/THIRD-PARTY-NOTICES.md`).
- Add `## X-Curse-Project-ID: <id>` to the four `Tradewright*.toc` files of the core addon, so the CurseForge app recognises an installed copy.
- For automatic uploads, set the repository secrets `CF_API_KEY` and `CF_PROJECT_ID`. Until then the workflow skips the upload. The file is marked for the live retail and Forever patch from `package.json` (`scripts/curseforge-versions.mjs`). The repository variable `CF_GAME_VERSION_IDS` (comma-separated ids) replaces the lookup.

## Controller

The Tradewright window, its popups and the bag and bank windows work with a controller, through the game's own gamepad support. Other windows join with `Tradewright:AddGamepadWindow(frame, cycleTab)`; the marker moves between all shown windows by place, and Y jumps to the next one. A control with `gamepadMenu(frame)` (a bag slot: its actions menu) opens that with Y instead. `Tradewright_Gamepad.lua` listens to the buttons and draws the gold marker, `Tradewright_GamepadTargets.lua` finds the controls by walking the window's visible frames, and `GamepadLogic` picks the next one by its place on the screen. A new control needs no registration if it follows these rules:

- **Clickable things** are a `Button`, `CheckButton` or `EditBox`, with the action in `OnClick`. Plain frames with `OnMouseDown` cannot be reached, and protected (secure) buttons are left out: they need a key binding.
- **Right-click**: X only reaches frames with `gamepadRightClick = true` (table rows and key boxes have it), because `Click("RightButton")` runs any `OnClick`. Set it only where the handler reads the mouse button.
- **Handlers** for `OnEnter` and `OnLeave` are also run as `handler(frame)`, and `OnClick` through `frame:Click()`: do not rely on the mouse position.
- **Drag, hover, Shift, Ctrl and Alt** are shortcuts only; offer another way too. Set `gamepadSkip = true` on a button that is only for dragging.
- **Scrolling** lists are a `ScrollFrame`; its bar, if any, is `ScrollBar`.
- **Button hints**: a bar under the window names what each button does at the marker. A control can name its own A and X with `gamepadHints = { PAD1 = ..., PAD3 = ... }` (or a function returning that). In the game's controller mode, `Tradewright:FocusGamepadWindow(frame, preferred)` puts the marker in a window as it opens, so the hints show at once.
- **Popups** opened from the window: add the frame's name to `POPUP_NAMES` in `Tradewright_Gamepad.lua`, else the controller keeps working in the window behind.
- **Dropdowns** use the ones in `Tradewright_Dropdowns.lua`, or a `UIDropDownMenu` whose menu frame is inside the window or named `Tradewright...`.
- **The game's own item buttons** (the live bag slots) are never clicked or hovered from addon code: that runs the game's click code as addon code, and using an item, Pick Lock or a merchant sale is then blocked. Mark them `gamepadSecureClick = true` (and `gamepadTooltip` for the marker's tooltip): while the marker is on one, A and X are bound to the hidden secure button `TradewrightGamepadSecureClick`, which clicks it as the player. The bindings go when the marker leaves, its window hides, a game question opens, or combat starts (dropped by a secure state driver).
- **A new controller button** goes in `ACTIONS`; update the Controller help in `Tradewright_Docs.lua` too.

Buttons go to the game in combat (`SetPropagateKeyboardInput` is not allowed there), behind a game window, while a game question is open, and with Shift, Ctrl or Alt held. The release of a button follows its press, or the game would see a key as still held. The sticks are not used: listening to them might take the camera and movement from the player.

Not covered yet: the auction house, mail and profession panels, the farm and disenchant windows, and selecting several bag stacks (Ctrl or Alt click).

Tests: `test_gamepad_logic.lua` (moving, scrolling), `test_gamepad.lua` (which buttons are taken). Check in game with a controller after changing this.

## Saved data

A SavedVariables file is Lua code, and the game compiles each one as a single chunk. A chunk holds at most 262 143 different constants (every different string and number, the global's name included). Past that the game refuses the whole file with "constant table overflow" and the addon starts empty. The same value used many times costs one constant, a number and a string with the same digits cost two, and a string costs one however long it is. That is why prices are whole copper, daily prices are one packed string per item (`Tradewright_DailyPackLogic.lua`), and the item index is rebuilt at load instead of saved.

### Data from the desktop app

`Tradewright_Data` is a data-only addon. The Tradewright desktop app writes its five files from the website (the release ships them empty; a deploy keeps the ones in the game folder):

- `Data_Market.lua`: one `TradewrightData.Load("market", "<market key>", <updated at>, "<rows>", <next update>)` per auction house, its rows packed into one string so the file stays far below the constant limit (a test loads three houses of 40,000 rows), and `TradewrightData.Alias(...)` lines mapping each realm of a connected realm to its house. Market keys are the prefixes of the addon's listing keys (`<region>:<realm id>`, `<region>` for commodities, `<region>:ah<house>` on Forever, `:c` for its commodities). The pack uses the server's usual price as the deal baseline when it has no usual price of its own, and the server's price where it has no scan of its own; tooltips and panels then say the price is the server's.
- `Data_History.lua`: each house's daily average prices of the last 30 days, `TradewrightData.Load("history", "<market key>", <updated at>, "<itemKey>,<day>:<price>|…;…")` (day = days since 1970-01-01 UTC; a house comes in several calls, the desktop app writing its recent days first and then the days of the server's nightly rollup, which add up per item and day with the later call's price of a day winning). `TradewrightData.GetHistoryUpdatedAt(marketKey)` gives the newest `updated at` of a house's calls. `GetDailyPriceHistory` adds them at read time on days the player has no scan of (own days win, nothing is saved), so the usual price, the price chart and the weekday pattern fill in from the server. Until the player's scans give a sales estimate, the market file's sales a day stands in, marked "(server)".
- The main window's footer shows a chip with the age of the current auction house's server data (`GetServerDataStatus`, `Tradewright_ServerDataChip.lua`): green when fresh, orange after `ServerDataLogic.STALE_AFTER_SECONDS`, grey without data, hidden without the data addon; its tooltip gives the times of the prices and the price history and the next update. The market file's `Load` has a fifth argument, the server's expected next snapshot (`GetMarketNextUpdate`); `ServerDataLogic.NextData` turns it into "next" (in how long) or "due" (`DUE_GRACE_SECONDS`, 30 minutes, after it), and a due chip turns gold and says to /reload. It redraws once a minute while the window is open.
- `Data_Community.lua`: every player's sightings, in the shape of the shipped sightings store, read between the shipped data and the player's own. The community's loot counts include the player's own uploads, and the addon cannot tell which, so they count for a source only while the shipped and own data have fewer than 20 loots of it (`SourceLogic.OWN_TALLY_ENOUGH`): own data wins once it means something, the community fills the gaps. Prospect and mill outcomes follow the same rule per input, with fewer than 20 casts (`SalvageLogic.TRUSTED_CASTS`). After it the same file holds the website's recipe catalogue, `TradewrightData.Load("recipes", "<game version>", <updated at>, { p = "<professions>", r = "<recipes>" })`: `p` rows `<profession id>\t<name>`, `r` rows `<recipe id>\t<profession id>\t<output item id>\t<output quantity>\t<itemId>:<qty>,…\t<name>` joined by `\n` (recipe id = skillLineAbilityID, output 0 = no item, English names). `TradewrightData.GetRecipes(gameVersion)` unpacks it once, when the first item detail is opened (about 11,000 retail recipes, a short one-time cost), into `professions`, `byOutput` and `byReagent`; `Tradewright:GetServerRecipes()` reads it for the client. The item details' Made by and Used in add every catalogue recipe no scanned row has, as a muted "Not learned" row after the player's own (a scanned recipe saved under its spell id, on a client without skillLineAbilityID, is matched by its output item instead; `ServerDataLogic.AddCatalogueRecipes`, `GetItemRecipesWithCatalogue`), names in the game's language where the client has them; tooltips keep counting only the scanned recipes. Made by shows each recipe's reagents priced like the crafts tab (`ResolveReagentUnitPrice`, else `GetMarketEstimateCopper`) and its cost per item (`MaterialLogic.RecipeCost`); without the characters' own craft cost history the craft cost graph uses the cheapest fully priced recipe's cost from its reagents' price history (`MaterialLogic.CostSeries`).
- `Data_Personal.lua`: a restore of the player's own saved data. At login the pack adds what the saved files lack (characters, holdings, ledger events and income days, salvage log entries; nothing saved here is replaced), says so in chat and notes it in `TradewrightDataDB`, so a restore is merged once. When syncing between computers the website marks a restore `mode = "replace"` if its data was chosen as the newer one (only the server changed, or the player picked the server in a conflict): then each character it holds gets the restore's holdings and details and keeps the professions (with their recipes) saved here, and the warband bank is the restore's when it has one; characters it lacks stay untouched. Ledger events, income days and the salvage log are a union in both modes. The file is shared by every WoW account of the install while `TradewrightDataDB` is per account, so only an account with a character (`Name-Realm`) among the restore's characters or holdings merges it and marks it applied: the logged-in character or any character this account has saved professions or holdings for, so a new alt of the account merges it too. Ledger and salvage times are compared to the millisecond (the website keeps milliseconds of fractional mail times). Profession and recipe keys are saved as text, item, income-day and salvage keys as numbers.

- `Data_Cart.lua`: the player's carts on the website, `TradewrightData.Load("cart", "<game version>", <updated at>, { carts = { { marketKey, realmName, updatedAt, groups, lines, removed } } })` (`TradewrightData.GetCart(gameVersion)`), read again at every login and merged into `TradewrightCartDB` (see [Cart](#cart)). A realm's own market key resolves to the connected realm's through the market file's aliases (`TradewrightData.ResolveMarketKey`), which is the key the website files carts under.

How the pack weighs these against the player's own data (`ServerDataLogic`, `SourceLogic.Strongest`, `tests/test_server_data_rules.lua`):

1. **Sightings: the strongest dataset, never merged.** Per entity the pack reads exactly one of the shipped data (`Tradewright.SOURCE_DATA`), the community's and the player's own (`TradewrightSourcesDB`), whole; it never adds, unions or averages across them (the community holds the player's own uploads, so adding would count them twice). The strongest wins, a tie goes to the own data, then the community's, then the shipped. Strength per kind: loot per source key, the loots opened over all epochs (`SourceLogic.Tallies`, which tags each tally with its `dataset`); an NPC's name, faction, places, seen places, seen-at-once and seen-in-window counts and details, 1 + looted places + seen places (`SourceLogic.StrongestNpc`, used by `Npc`, `DensityLogic` and `NpcInfoLogic.Details`); a node or chest, 1 + its places; a vendor's price of an item, the most recent sighting (`seenAt`; stores keep no count of how often a vendor was seen); a trainer's offers in a skill line, its latest `seenAt`; a dungeon, its runs; salvage outcomes, the casts per yield group (`SalvageLogic.Yield`, `basis` "own", "community" or "shipped"; researched tables only while the strongest has fewer than 20 casts, `TRUSTED_CASTS`) and per input for `SourcesOf`. Which store is which lives in a weak table (`SourceLogic.SetDataset`), never in a saved table. Tooltips name the dataset ("Your data", "Community", "Shipped").
2. **Auction values: the fresher scan wins, whole.** For an item on a market, the player's own scan (snapshot time) and the server's row (`updatedAt`) are compared; the newer one gives price and quantity together, a tie goes to the own scan, one side alone wins (`ServerDataLogic.Fresher`, `GetMarketEstimateCopper`, the item tooltip, which says "Your scan, 2 h ago" or "Server, 14 min ago"). The usual price a deal is measured against is the player's own once it rests on 7 days (the server's usual price is a 7-day median), else the server's, else the player's from fewer days (`ServerDataLogic.PickUsualPrice`). Sale rates stay the server's.
3. **Price history: own days win, never saved.** `GetDailyPriceHistory` adds the server's daily price on days the player has no scan of (`ServerDataLogic.AddServerDays`, filled days marked `server = true`; `GetMergedDailyPriceHistory` also counts them for the chart legend). Nothing from `TradewrightData` is written into `TradewrightAuctionDB` or any other saved table, and the player's own history is never changed or trimmed because of it.

The player's own sightings keep growing where other datasets have them: recording compares with the own data only (seen counts, seen places, NPC readings through `GetOwnNpcDetails`). `SourceLogic.Prune`, which drops from a saved store what the shipped data already holds, runs only for the collector the shipped data was built from (`shipped.collected[collectorID]`); every other player's sightings are left alone.

### Cart

The shopping cart is shared with the website through the desktop app (contract: `docs/cart.md` and `docs/desktop-app.md` in the website repository). It is saved in the core addon's file as `TradewrightCartDB` (`formatVersion = 2`): `carts[marketKey] = { lines = { [uid] = line }, groups = { [uid] = group } }`, keys always strings. A line has `uid`, `groupUid`, `kind` (`item` or `craft`), `itemId`, `recipeId`, `petSpeciesId`, `name`, `quantity`, `bought`, `characterName` (`Name-Realm`, nil for any character), `maxPriceCopper` (each), `origin` (`web` or `game`), `doneAt`, `removedAt` (tombstone, kept 30 days), `updatedAt` (epoch seconds) and the server's `reagents`, plus the addon's own `onServer` (the server listed the line once). A group has `uid`, `name`, `budgetCopper` (nil: no limit), `budgetUpdatedAt` and the server's `dashboardId`, `maxPriceRule`, `characterName`, plus the addon's own `spentCopper`: what purchases in game for its lines cost. The spend stays on the group when its lines leave (done or deleted on the website, tombstones pruned), so the budget left never grows back; the desktop app does not send it. Format 1 never shipped; its step changes nothing.

Rules (`Tradewright_CartLogic.lua`, copy strings and paste in `Tradewright_CartStringLogic.lua`, `tests/test_cart_logic.lua`; game side in `Tradewright_Cart.lua`):

- At login the carts of `Data_Cart.lua` are merged per market key: a server line replaces the saved one when its `updatedAt` is newer (but `bought` never goes down, and a line already bought in full stays done), new server lines are added, uids in `removed` are dropped (a removed group once no line names it), lines only the game has stay, and a line the server listed before but no longer lists leaves unless the game changed it after the server wrote its cart. A group's name follows the server; its budget follows the newer `budgetUpdatedAt`.
- The cart of this house is the one under its resolved market key. On retail, when the website's carts name this realm (`realmName`) under a key of this region, that cart's key is used instead: lines added in game go there, and a cart saved under the realm's own key before moves its lines and groups into it once (`CartLogic.MoveCart`).
- Changes in game set `updatedAt` (and `budgetUpdatedAt`): a line added in game gets a new uid and `origin = "game"` (an open line of the same item, recipe, pet and character takes the quantity, as on the website), a removed line becomes a tombstone, Clear done removes the ticked lines.
- Paste from website reads `TW2` (groups and lines with uids) and the older `TW1` and merges by uid: known lines take the string's fields (`updatedAt` moves only when one changed), new ones are `origin = "game"`, lines the string does not name stay; a character that is not on this account becomes any character. `TW1` lines always come in as new lines with new uids (its line ids are not the website's uids), and the paste window says so.
- At the auction house the side panel's Cart takes the current house's open lines for this character and for any character as one more source: item lines whose group has budget left are bought on top of what the bags hold, craft lines add their reagents. Commodity buys from it (retail) buy the craft queue's units first from the cheapest tiers, then cut the cart line units to what is at or under the lowest max price of the open lines and fits their budget (`CartLogic.TiersAfter`, `AffordableUnits` over the live price tiers); the start stores the expected total (the craft queue's units at their tier prices plus the cost of the fitted line units). Buying takes two clicks, so every purchase call runs in a click or key press (no protected API automation): the first click on Buy cheapest searches the item when it has no live results yet (the player clicks again once they show), else calls `StartCommoditiesPurchase` and keeps `auctionCartBuy`; the game's quote (`COMMODITY_PRICE_UPDATED`) only checks: a quote later than 3 seconds, `COMMODITY_PRICE_UNAVAILABLE` or a total over the expected total (prices rose) cancels with a chat line, else it is kept as `auctionCartConfirm` and the button reads "Confirm: item × n for total" (at most half the row wide); a new quote while the confirm waits replaces it, or cancels when it costs more than the shown one; the tiers leave out the player's own listed units (`numOwnerItems`); the second click (or the buy key) calls `ConfirmCommoditiesPurchase` while the quote is younger than `QUOTE_VALID_SEC` (55 s, the game holds it about 60), else it cancels and asks for Buy again. Escape (a hidden frame in `UISpecialFrames`; the same press may also close the auction house), closing the auction house or a buy of another row cancels a waiting quote, and a buy while one waits for its quote is refused; the buy key (classic list and Forever) uses the line's max (else the budget left) as its max each, after a typed max, and passes over an auction that costs more than the budget left; once a group's budget is spent the buy key refuses its items until the player types a max. Every purchase (`NoteAuctionCartPurchase`) credits `bought` to this character's lines first, then to any character's, and a line is done once `bought` reaches `quantity` (also when a merge or paste brings it there); what was paid (commodities: the game's quote; single auctions: the buy key's buyout, else the AH price) goes to the group's `spentCopper`. A purchase the cart started credits at most its fitted line units and charges their own cost (`lineUnits`, `lineCost`), so craft queue units and units cut by the max price never count on the lines.
- The Opportunities spending limit stays `settings.opportunities.budgetGold` in `TradewrightDB`; `settings.opportunities.budgetUpdatedAt` (epoch seconds) records when it was last changed, for the website.

The Cart tab of the Tradewright window (`Tradewright_CartTab.lua`, `Tradewright_CartRows.lua`, `Tradewright_CartPasteWindow.lua`, `/tw cart`) shows the current house's cart grouped by character and group, with the group budget editable in place.

### Format versions

Each saved global (`TradewrightDB`, `TradewrightSourcesDB`, `TradewrightCartDB`, `TradewrightAuctionDB`, `TradewrightProfessionsDB`, `TradewrightInventoryDB`) has a `formatVersion` and a list of steps in `SavedFormatLogic.STEPS[name]`, filled by the Logic file that owns the shape (`SavedFormatLogic`, `CartLogic`, `AuctionFormatLogic`, `InventoryFormatLogic`, `RecipeFormatLogic`). When an addon loads, `Tradewright_SavedFormat.lua` runs every step after the saved version, in order, before anything reads the data. A file without a version is version 0 and goes through all of them; a new file is marked as the newest version.

To change a saved shape:

1. Add a step at the end of the file's list. Never change, remove or reorder a released step: a player who skipped versions goes through every step in between.
2. Keep the step pure (no WoW API) and safe to run twice. Readers then read only the new shape.
3. Add a test that runs the step on a saved table from before it (see `tests/test_saved_format.lua`).
4. If the step changes what a view shows, add the comparison to `scripts/storage-report/migrate.lua`.

### Storage report

```bash
npm run storage:report -- "<SavedVariables folder>"
npm run storage:report -- --migrate "<SavedVariables folder>"
npm run storage:report -- --project 365 "<SavedVariables folder>"
```

The report reads the folder (never writes it) and prints, per file, its size, how many constants it holds against the limit, the format version of each global, the sections that cost the most and whether `luac5.1` compiles it (it fails exactly where the game does). `--migrate` runs the steps on a copy, compares prices, usual prices, price steps, recipes and inventory history before and after, writes the copy to a temporary folder (or `--out <folder>`) and compiles it. The report reads numbers the way the Windows client does (`tonumber` with a base stops at 2^32 − 1 there), so the check fails where the game would. `--project <days>` adds generated scan days to the auction file with the addon's own store, rollup and trim code, and reports how full it gets; how often a scan brings a new price is measured from the file itself.

In game, `/tw storage` prints how full each file is, and the auction module trims the oldest prices when its file passes 80 % (`Tradewright_AuctionStorageGuard.lua`).

### Profiling

```bash
npm run profile -- "<SavedVariables folder>" "<Interface/AddOns/Tradewright_Data folder>"
npm run profile -- --hot "<SavedVariables folder>"
npm run profile -- --garbage "<SavedVariables folder>"
npm run profile -- --debug "<SavedVariables folder>"
```

`scripts/profile.lua` loads the whole pack in TOC order with a stubbed WoW API (`scripts/profile/stubs.lua`), the saved files from the folder (never written back) and, when given, the desktop app's `Data_*.lua`. It then fires login and opens the window and each tab, and builds the market insights, the Opportunities lists, the craft evaluation and the next day's price rollup. For each action it prints the time spent at once, how many frames of background work followed, the busiest frame and the total, plus the widget calls made (thousands) and the frames and regions created. A frame over about 16 ms shows in game as a stutter; the times are a fast desktop's, so expect two to three times as much on a slow PC. `--hot` adds the functions that took the most time (a sampling profiler: the times it prints are inflated, the shares are not), `--garbage` the memory each action throws away, `--retail` loads the files as the retail client, `--debug` prints the debug lines described below. Use it before and after a change to anything that walks every listing or every item.

In game, `/tw debug on` prints the same two kinds of line: `[UI] tab market: 12 ms` for each tab shown, and `[Background] Market rows: 58 frames, longest 4 ms, 270 ms in all` for each finished background job. Ask a player with freezes for these lines.

Work that walks the whole auction house runs through `Tradewright:RunInBackground` (`Tradewright_CoreHelpers.lua`): a coroutine that runs a few milliseconds each frame. It gives way with `coroutine.yield`, or `Tradewright.GiveWay()` in a loop that also runs outside background work (where it does nothing), as often as it likes. `table.sort` cannot give way (it runs in C): sort big lists there with `Tradewright.SortInSteps`. A table shown from such work gets its rows ready with `table:PrepareRows(rows, Tradewright.GiveWay)` (fitted widths and sort order), so the frame that shows them only draws the visible rows. `Tradewright_MarketRows.lua` does all three.

## Coming from AuctionHelper

The pack used to be called AuctionHelper, and the game keeps saved data per addon folder name. With the game closed, move the data over once, then deploy (which also removes the old `AuctionHelper*` folders):

```bash
npm run migrate:saved-data -- --dry-run
```

```bash
npm run migrate:saved-data
```

```bash
npm run deploy:local
```

The old `AuctionHelper*.lua` saved-data files are left in place as a backup.

## Shipped sightings

The addon records vendors, trainers and loot sources as you play. To build what you have collected into the data file that ships with the addon, run `/tradewright sources seal` in game, log out, and then:

```bash
npm run sources:build
```

## Enchant scrolls

An enchant makes no item of its own; the addon values it as the scroll it makes on an Enchanting Vellum. Which scroll that is comes from a shipped list, built from the game's own `SpellEffect` table (downloaded from wago.tools). Rebuild it when a patch adds enchants:

```bash
npm run enchants:build
```

Enchants with crafting quality (Dragonflight and later) are not in the list; the game reports their scrolls as recipe outputs.

## Expansions of items and recipes

The expansion filter (Crafts, Inventory, Market, auction sell tab) reads a shipped file built from the retail client's own tables on wago.tools: `ItemSparse.ExpansionID` for items, so an item has its expansion before the game has cached it, and `SkillLine.ParentTierIndex` for profession tiers ("Khaz Algar Alchemy"). A craft takes the tier its recipe's category sits under in the scanned category tree, as one scan keeps every tier of a profession; recipes outside a tier take the expansion of the item they make. Rebuild it when a patch adds items:

```bash
npm run expansions:build
```

## Gear that cannot be disenchanted

Some gear of uncommon quality or better cannot be disenchanted (the wands an enchanter makes, many PvP rank rewards). The tooltip does not say so, and no API tells; the game marks these items with a flag in its `ItemSparse` table. The Destroying tab, salvage buys and tooltips leave them out using a shipped list built from that flag (downloaded from wago.tools: Forever's tables, and Classic Era's for the items Forever's export lacks). Rebuild it when a patch adds items:

```bash
npm run nodisenchant:build
```
