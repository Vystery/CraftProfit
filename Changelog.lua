-- CraftProfit :: Changelog
-- Written by tests/harness.lua from CHANGELOG.md: edit that file, then run the harness.

local _, CP = ...
CP.CHANGELOG = [[
# Changelog

## 0.6.6

- New: a Commands tab in the options window lists every CraftProfit command with what it does. Typing /cf or
  /cf help opens it, instead of filling the chat with two dozen lines.

## 0.6.5

- New option: Count Master Chef (Craft cost). Turn it off to see what a cooking recipe is worth without the
  legacy talent's extra result.
- Fixed: Master Chef's extra result was counted for campfire and Iron Oven recipes, which never get it. It is
  now counted only for food and drink.

## 0.6.4

- Fixed: once you had opened a recipe, the recipe list kept showing the old results after you typed a new
  search, until you clicked a recipe. The list now follows the search as you type.
- Fixed: characters that share a first name ("Vystery Priesty", "Vystery Smith") were saved as one character, so
  each of them was treated as knowing the recipes of all of them. Every character now has its own list. The
  mixed lists could not be split, so they are cleared once: open each character's profession window once to
  bring its list back.

## 0.6.3

- CraftProfit's recipe list now works however the profession window was opened: with the profession's own
  spell, with a specialisation's ("Goblin Engineer", "Tribal Leatherworking", "Armorsmith"), or after a new
  rank was learned with the window open. 0.6.2 showed the game's own list in such a window and a line on
  screen that named another spell to open it with. Both are gone. The first click on a recipe in such a window
  makes the window close and open again at once, on the recipe you clicked; every click after that is as usual.
- In combat the game lets no addon open a window, so there the first click in such a window waits: a line on
  screen says recipes can be picked in it again once you are out of combat.
- Fixed: Show unlearned recipes could list another profession's unlearned recipes (Tailoring's in the Engineering
  window and the other way round) after the window went from one profession to the other.
- Only if the window should ever stay closed after a click does CraftProfit leave that kind of window to the
  game's own list, as before (/cf sort retry tries it again).

## 0.6.2

- Fixed: the profession window closing when a recipe is clicked in CraftProfit's recipe list (Sort by profit,
  Profitable only, One list, Show unlearned recipes). The reports have two kinds of window in common. In both
  CraftProfit now leaves the recipe list to the game instead of asking it for the clicked recipe: the game's
  own list is shown there, and clicks work as usual. One: a window opened with another spell than the first one
  the spellbook lists for the profession ("Goblin Engineer" where the book lists "Engineering" first,
  "Blacksmithing" where it lists "Armorsmith" first). Opened with the first spell, or with the profession's tab
  on the window's edge, the window has CraftProfit's list. Two: a new rank or specialisation of the profession
  learned while its window is open. Close the window and open it again.
- New: a line on screen says so each time such a window opens, with the spell to open it with ("For
  CraftProfit's recipe list, open this window with Engineering instead of Goblin Engineer."), and again when
  you change a recipe list option there. Chat has the whole reason once per login.
- Fixed: once the game had closed the profession window on a click (0.6.0 and 0.6.1), that profession kept the
  game's own recipe list on that character in every later window, also when the close was a one-off. What
  those versions remembered is dropped. A close is now remembered only for the spell the window was opened
  with, and forgotten when the profession gets a new rank or specialisation. /cf sort retry forgets it too.
- Fixed: a report of a closed window could name the wrong spell as "cast as it opened" after another
  profession was chosen inside the window.

## 0.6.1

- The options window (/cf options) is built like the game's own Options window: the same frame and tabs, and a
  divider under each section. A new Changelog tab lists what changed in every version. Escape closes the window.
- Unlearned recipes: when your last Auction House scan saw the recipe item listed, the recipe's hover and page
  say "Auction House: can be bought for" its lowest buyout, with how old the scan is.

## 0.6.0

- New option: Show unlearned recipes (Options > Profession window). The recipe list also shows the recipes of
  the open profession you have not learned yet, after the ones you know: grey, with a padlock. Click one for a
  page with its reagents and their prices, the craft cost, what the crafted item is worth and the profit, so
  you can see which recipes are worth learning. Profitable only and Sort by profit work on them too. Where to
  learn shows what was recorded: CraftPath's trainers and recipe vendors when CraftPath is installed, and the
  recipe item once you have seen it on the Auction House. Test spells and second copies of recipes you already
  know are left out.
- Master Chef (legacy talent): cooking recipes count the 10% per point chance of one extra result in their sale
  price and profit (one item extra, also for recipes that make several). The points are read from the
  Professions Legacy Tree, nothing to set (/cf status shows them). The shopping list still plans for the
  guaranteed output. /cf legacy reports what the game tells about the tree.
- Recipe items (patterns, plans, schematics, formulas) show in their tooltip what the recipe costs to craft,
  what the crafted item is worth on the Auction House and the profit. A crafted item that binds when picked up
  shows N/A as its worth. A recipe that binds when picked up (reputation patterns) shows these lines too,
  without a price of its own. Option: Tooltips > Recipe items.
- New option: Recipe list (Options > Profession window). "One list" drops the category headers and lists
  every recipe in one list, by name or by profit with "Sort recipes by profit". Favorites stay on top; recipes
  you have not learned go last, under an "Unlearned" header.
- Fixed: searching while scrolled down the recipe list (most often in One list) showed no results until a
  recipe was clicked. A new search now starts the list at the top, like the default list.

## 0.5.20

- Fixed: with "Craft reagents" on, the shopping list still told you to buy reagents that the profit was worked
  out as crafting yourself (Copper Bar instead of Copper Ore). It now counts what you already have, lists the
  reagents for the rest (several levels down when those are crafted too), and shows the crafted reagent as
  "craft Nx" without searching for it or adding it to the cost.
- Fixed: for some players the profession window closed every time they clicked a recipe in the list sorted by
  profit (all reports so far are Leatherworking). The game ends the profession session when CraftProfit asks
  it to show the recipe; why it does that for some sessions and not for others is still being worked out.
  CraftProfit now notices it the first time, tells you, and from then on leaves that recipe list to the game
  for that profession on that character: not sorted by profit, clicks work as usual, profit tags stay. So the
  window closes once at most. `/cf sort retry` brings the sorted list back.
- Fixed: 0.5.19 said "the profession window closed after CraftProfit asked the game to open a recipe" and sent
  a report when you had closed the window yourself with its close button, or opened another window, within ten
  seconds of clicking a recipe. Only a close the game makes while CraftProfit is asking it for a recipe is
  told and reported now.
- Changed: the report of such a close now carries what is needed to find the cause: the profession's spells,
  which of them the game has in use, and the spell cast as the window opened. When the sorted list then works
  for the same profession opened another way, CraftProfit says so and a short note goes to the author as well
  (`/cf report` turns reports off).
- Changed: the window closes listed by `/cf blocked` are kept when you reload or log out.
- Fixed: with TSM as the price source, the profit panel's header said "no data" even when the recipe had a
  TSM price. It now shows how old TSM's data is, the same time TSM's own tooltip shows ("TradeSkillMaster ·
  2h"). When that time cannot be read, it shows just "TradeSkillMaster"; "no data" only shows when there is
  no sale price.

## 0.5.19

- Fixed: with "Sort by profit" or "Profitable only" on, a recipe's skill-up arrow kept its old colour after a
  skill-up (orange stayed orange when it had turned yellow). The list now checks the game's current skill-up
  state for recipes that still give skill.
- Fixed: with either option on, a recipe learned while the profession window was open did not show up until
  another recipe was clicked. It now appears in its category right away and can be clicked, also when it was
  learned from a trainer, and a recipe learned from the unlearned section moves up into its learned category.
- Fixed: with either option on, a recipe you favorited or unfavorited while the window was open did not
  move into or out of Favorites until another recipe was clicked. It now does right away.
- New: the profession window closing by itself is being tracked down. CraftProfit now notes every time the
  window closes (what closed it and the profession events just before), shown in `/cf blocked`. When it
  closes soon after CraftProfit asked the game to open a recipe, you are told, and a report goes to the author
  like a blocked-action report (`/cf report` turns that off). Using a profession from the action bar counts as
  closing it yourself, and an event the game sends several times at once is one line.
- Changed: a blocked report now keeps both ends of the call stack: the blocked call and what led to it, and
  where that run of code started (a click, an event, a timer). Controller "blocked" errors are still being
  tracked down, and the start is the part that was missing.

## 0.5.18

- Fixed (likely): controller players still got "blocked" errors for `SetPreferredGamepadInteractTarget()`,
  `SpellStopCasting()` and `InteractUnit()` after using the profession window. While the controller UI is on,
  CraftProfit no longer adds its entries to the profession window's Filter menu; Sort by profit and Profitable
  only stay on the profit panel and in the options. With mouse and keyboard the entries are still there.
- Changed: a blocked report now says whether the controller UI was on and when the profession Filter menu was
  last opened.

## 0.5.17

- New: the options have a **Tooltips** section with a switch for every line CraftProfit adds to item
  tooltips: the title, auction price, scan age, depth value, own scan price, normal price, cheap or high now,
  break-even and stack totals. **Show more only while holding** (Shift, Ctrl or Alt) shows only the auction
  price until you hold that key: hold it while you hover an item, or press it with the tooltip open to add
  the other lines (they stay until the tooltip is drawn again).
- Changed: the options page (Options > AddOns > CraftProfit, and `/cf options`) now looks and is laid out
  like the game's own Options pages: the same checkboxes, dropdowns, fonts and section headers. Every option
  sits on one line, its name on the left and its checkbox or dropdown in one column on the right. The
  sections are Prices, Craft cost, Profession window, Auction House, Tooltips and Other. Options that
  belong to another one are indented under it and greyed out while it is off. Hover a line for what it does.
- New: with TradeSkillMaster, pick which TSM price CraftProfit uses. **TSM sale price**, **TSM reagent
  cost** and the new **TSM sold per day** (in the options, under Price source) list every price source TSM
  offers, your own TSM custom sources included. Any other TSM price string: `/cf tsm sale | cost | sold
  <string>`, for example `/cf tsm sale first(DBMinBuyout, DBMarket)`.
- Changed: the options only show the settings of the price source in use: the TSM prices while TSM is the
  source (chosen, or picked by Automatic), "Sale price from own scan" while CraftProfit's own scan is.
  Dropdowns are wider, so long choices such as TSM prices are not cut off.
- Fixed: the options page is built the first time you open it, so options of addons that finish loading late
  (TSM's price sources) are there.
- Changed: every option with choices is now a dropdown (price source, sale price, Auction House cut, which
  profit to show, what the recipe tag shows, where the profit panel goes, TSM prices), instead of a button
  you clicked through.

## 0.5.16

This version fixes the "CraftProfit has been blocked" errors that 0.5.14 and 0.5.15 reported. Thanks to
everyone whose copy sent a report.

- Fixed: using an item from the bags was blocked after a visit to the Auction House, until a `/reload`. The
  shopping list called into the Auction House window itself (switching to the Buy tab, typing into its search
  box, clearing its result list, filling in the buy quantity). The game then counted that window as written by
  CraftProfit; the next time it opened it opened the bags too, and every bag slot kept that mark. Searches now go
  straight to the Auction House, and CraftProfit no longer touches the window.
- Changed: the shopping list no longer fills in the quantity on the buy page. A line under the quantity box
  says how many the list still needs; type it in yourself. Search results land in the Buy tab's list as before;
  if another tab is open, a chat line says so.
- Fixed: controller players got "blocked" errors for `SetPreferredGamepadInteractTarget()` and
  `SpellStopCasting()`. The controller cursor could land on CraftProfit's buttons in the profession window, and
  the game then counted its own controller handling as CraftProfit's. CraftProfit's frames (profit panel,
  sorted recipe list, shopping list, scan button, options) are now skipped by controller navigation, so they
  cannot be reached with a controller.
- Fixed: "blocked" error for `IsUserOAuthed()` on the Social page of the Options window. CraftProfit's options
  were built from the game's shared option rows; a row that had shown a CraftProfit dropdown was later reused for
  the Discord option. The options are now CraftProfit's own page with its own buttons. A choice is a button:
  click for the next value, right-click for the previous one; the tooltip lists them all. `/cf options` opens
  the same page as a small window of its own.
- Added: with TradeSkillMaster installed, the options have **TSM sale price** and **TSM reagent cost**
  to pick which TSM price CraftProfit uses (DBMarket, DBMinBuyout, DBRecent and others). They can be changed
  while TSM is the price source in use. Before, the TSM prices were fixed unless you edited the saved settings
  by hand; a price string set that way stays in the list as Custom.
- Fixed: with **Profitable only** or **Sort by profit** on, the profession window could keep rebuilding
  itself (categories appearing and disappearing, no hover) and then close, mostly with many recipes, and the
  game blocked an action ("UNKNOWN() blocked") right after the window opened. CraftProfit asked the game for
  recipes on its own: the list's first recipe when the window showed one the filter hides, a click again a
  moment later when the window was busy, and the profession's expansion line as soon as the window opened.
  It now asks only when you click a recipe. If the window shows a recipe the filtered list hides, the list
  just shows no selection until you click; a click while the window is still loading does nothing, click
  again. Thanks to Vdd_rs and Sherlock for the reports.
- Fixed: with **Sort by profit** or **Profitable only** on, clicking a recipe in someone else's profession
  (a link from trade chat, a guild member's) opened that recipe in your own profession window. CraftProfit's
  sorted list now steps aside when you view someone else's profession, and the game's own list is shown
  there, unsorted. Profit tags and the profit panel still show.
- Fixed: "saved data loaded but it holds no prices yet" showed at login when the prices come from Auctionator
  or TSM, which do not need a CraftProfit scan. The message now only shows when CraftProfit's own scan is the
  price source.
- Changed: blocked-action reports now check the bag slots (the value a bag click reads), say what an action
  bar button under the mouse does, count tooltip lines instead of listing them, and sum up CraftProfit's own
  fields per window part, so the fields that matter fit in the report. When CraftProfit's own code made the
  blocked call, the report now names that code.

## 0.5.15

- Changed: with **Profitable only** on and no price known yet (no Auction House scan), the recipe list no
  longer looks blank: it says that prices are missing and how to get them (scan at the Auction House, or
  `/cf profit` to turn the filter off). When prices are known but nothing makes a profit, it says that.
- Changed: blocked-action records (`/cf blocked` and the reports to the author) now say what actually points
  at the cause. Fields CraftProfit wrote come first, then those the bag-click reads; another addon's own frames
  are listed once instead of field by field; the count per addon is kept. The record also lists global
  variables CraftProfit wrote, which windows were opened earlier in the session (and when), and whether Sort
  by profit and Profitable only were on. The 0.5.14 reports of blocked item use were filled with Auctionator's
  fields and said nothing about CraftProfit.

## 0.5.14

- New: CraftProfit tells you when a newer version is out. It hears it from guild and group members who
  already updated (addons cannot reach the internet), one chat line per session. Options: "Tell me when a
  newer version is out".
- New: when the game blocks an action and names CraftProfit, a report is made for the author: what
  `/cf blocked` shows (time, function, CraftProfit version, what was on screen, the call stack, and which
  values of the game's windows count as addon-written). It is kept in CraftProfit's saved data and handed
  to the author's character in game when it is online. Other players' copies of CraftProfit carry it too
  (guild and group members), so it can arrive through whoever meets the author first; once it has arrived
  it is deleted everywhere it is offered. Nothing else is stored or sent. A chat line tells you when a
  report is made, and `/cf report` or the option "Send error reports to the author" turns all of it off:
  making, carrying and passing on.

## 0.5.13

- Fixed: "CraftProfit has been blocked" when using an item from your bags (food, for example). It happened
  with **Sort by profit** or **Profitable only** turned on, after the bank had been opened next to the
  profession window, and lasted until a `/reload`. Thanks to Invisible619 and forkus for the reports and logs.
- Changed: with either option on, CraftProfit now shows its own copy of the recipe list in the same place,
  sorted or filtered, and leaves the game's own list untouched (changing that list is what caused the
  error). It looks and works like the normal list: search, filters, profit tags, collapsing categories,
  Shift-click to link a recipe, right-click to set a favourite. With both options off nothing changes.
- Changed: with **Profitable only** on, the recipe shown when the window opens is one from the list (the game
  picks its own first recipe, which could be a hidden one).
- Known limit: the sorted / filtered list cannot be navigated with a controller yet.
- New: `/cf blocked taint` and `/cf blocked watch` show which values of the game's windows the game counts as
  written by an addon (for bug reports).

## 0.5.12

This version does not fix the "CraftProfit has been blocked" error some players get when using an item from
their bags. It makes the error much easier to report, so it can be found.

- New: `/cf blocked` opens a window with the records as text you can copy (Ctrl+C) and paste into a report, so
  nothing has to be typed off the chat.
- New: each record now also says what the game was running when it blocked the action (the call stack).
- If you get the error, please type `/cf blocked` and send what the window shows. A `/reload` clears the error
  until it happens again.

## 0.5.11

- Fixed: prices seemed to be gone (no prices in tooltips, `/cf status` showing "on Unknown") when the game
  did not give CraftProfit a realm name. Your saved prices were still there; CraftProfit was looking in an
  empty set. It now picks your prices from ruleset and faction alone (for example `Normal-Horde`). Anything
  you scanned while it said "Unknown" is merged in the next time you log in.
- Fixed: a Lua error (`VendorPrices.lua:54: attempt to compare number with table`) when a saved vendor price
  was not a plain number. Such an entry is now ignored until you visit a vendor that sells the item.

## 0.5.10

- Changed: holding Shift over a stack (per-item prices / stack totals) now only rewrites CraftProfit's own
  tooltip lines instead of asking the game to rebuild the whole tooltip. The rebuild is the likely cause of
  the "CraftProfit tried to call the protected function SetPreferredGamepadInteractTarget()" error reported
  when opening a gamepad radial. The tooltip looks the same as before.
- If the game still blocks an action and names CraftProfit, please send what `/cf blocked` prints.

## 0.5.9

- Fixed: "Use vendor price when cheaper" ignored the built-in vendor prices whenever an Auction House price
  existed, so a reagent you had not yet seen at a vendor cost its AH price (Weak Flux 2s 15c instead of 1s).
  Built-in prices now win when cheaper, the same as prices learned at a vendor. Learned prices are still per
  unit (bundles divided by their size) and skip limited-stock and token-cost items.

## 0.5.8

- Fixed: Salt showed a vendor price of 5c; it costs 50c. The built-in vendor prices (used until you open a
  vendor that sells the item) no longer beat Auction House prices, so a wrong one can no longer hide the price
  from Auctionator, TSM or your own scan. Prices learned at a vendor still win when they are cheaper.
- Fixed: the built-in Empty Vial price is now per vial (4c; the vendor sells 5 for 20c).
- Fixed: vendor prices for items sold in bundles are no longer rounded to whole copper (7c for 5 is 1.4c each,
  not 1c).

## 0.5.7

- Fixed: on recipes with many reagents (most tailoring recipes: five to eight reagents in two columns) the
  profit panel dropped its Sort by profit / Craft reagents / Vendor net checkboxes, and the CraftProfit window
  next to the profession window never opened. Now the panel stays in the recipe pane only when all of it fits;
  otherwise the whole panel opens in the CraftProfit window (below or right of the profession window, see
  `/cf dock`). The one-line "net profit + Shop" strip is gone.

## 0.5.6

- Fixed: the CraftProfit Scan button in the Auction House sat on top of AuctionMaster's "Full Scan" button and
  its status text. When another addon has a button right of the money display, CraftProfit's button now goes
  to the right of it.

## 0.5.5

- Fixed: prices and price history are now kept per ruleset and per faction. Before, a scan on your Alliance
  character also showed on your Horde character of the same ruleset (and the other way round). Prices you
  already have are kept: each character's old prices go to its ruleset and faction the first time you log in
  with it. Scan once on your other faction to fill its prices.
- Fixed: characters of the same ruleset and faction now always share prices. The game gives some characters a
  different internal server name, and CraftProfit used to keep a separate set of prices for each name.
  `/cf status` shows which set a character uses, for example `Normal-Horde`.

## 0.5.4

- Fixed: a Lua error (`bad argument #1 to 'UnitPlayerControlled'`) when pressing or releasing Shift over a
  player or NPC after hovering a stack in your bags. Shift now re-draws the tooltip only while it shows an
  item, and the remembered stack is dropped as soon as the tooltip changes or hides.
- Recipes that make no item (most enchants) no longer get a "—" tag in the recipe list, so their names are
  not cut short for it.
- New: when the game blocks an action and names CraftProfit (the "blocked from an action only available to the
  Blizzard UI" popup), CraftProfit says so in chat and notes what was on screen. `/cf blocked` prints the
  notes; please include them when you report the popup.

## 0.5.3

- Fixed: **Sold per day** was blank when the price source was Auctionator (for example on "auto" with
  Auctionator installed). Prices still come from Auctionator; sold per day now comes from CraftProfit's own
  scan history, and the profit panel tooltip says so.
- Fixed: on recipes with a long description and many reagents (enchants with an "Enchant" target slot in
  particular) the profit panel could cover Track Recipe and the Create/Enchant button. It now never goes below
  Track Recipe. When space is short it becomes one line (net profit and Shop; the rest is in its tooltip).
  When there is no room at all it opens in its own CraftProfit window next to the profession window, drawn
  with the profession window's own border and background.
- New option **Profit panel when there is no room** (also `/cf dock below | right`): that window goes below the
  profession window or to its right, for small screens. If the chosen side would leave the screen, the other
  one is used.
- The profit panel now looks like the recipe pane's own sections ("Reagents:", "Optional Target:"): a gold
  "Profit (Auction House):" label and plain rows, no box. When space is short, the stat rows stay and the
  checkboxes go first. The header drops the price source's name when it does not fit next to Shop (the
  tooltip still names it).
- Reagent prices now sit to the right of the reagent name, lined up with the profit panel, when the reagents
  are in one column. With a second column of reagents (five or more, or ForeverRecipes' two per row) they stay
  under the name, and a long reagent name is cut at two lines (the full name is in its tooltip) so the price
  never covers the name.
- Fixed: help and usage lines such as `/cf net ah|vendor` or `/cf source auto|craftprofit|...` lost
  characters in chat (a "|" starts a chat color code). They now read `/cf net ah | vendor`.

## 0.5.2

- Shopping list: when you open the Auction House buy page for a reagent the list still needs, the quantity is
  filled in with how many you are missing. Items that are sold one per auction have no quantity box and are
  left as they are.
- Fixed: buying one item from a grouped Auction House row (for example 1 of 860 Copper Rods) counted the whole
  row as bought. CraftProfit now records what you paid for, so the shopping list shows 1 in the mail.
- The shopping list's button on the Auction House is now a small **Shop** button, so it no longer covers the
  AH's own bid and buyout boxes.

## 0.5.1

- **Profitable only**: a Filter menu / options / `/cf profit` toggle that hides recipes whose craft
  profit is negative, zero or unknown (a missing price). Empty categories are removed from the list.
- **Shopping list**: **Shop** in the profit panel adds the selected recipe, times the craft count next to
  Create (right-click takes it off). At the Auction House a panel beside the window lists every reagent you
  still need after what's in your bags and bank, with the cost at the scanned prices. What you buy at the AH
  counts right away as "in the mail" until you collect it. **Search all** puts every missing reagent into the
  Auction House results in one search; click an item to search just that one. Vendor reagents are listed but
  not searched. The list is shared by all your characters. `/cf shop` and `/cf shop clear`.
- Hold **Shift** over a stack in your bags and the tooltip shows every price for the whole stack (20 Light
  Leather: the auction price for all 20). Without Shift it shows the price per item and a "Stack of 20" hint.
- Item tooltips no longer show the CraftProfit block on items that can't go to the Auction House: quest
  items, bind-on-pickup items, and anything already Soulbound or Warbound (for example a BoE you equipped).
- The profit panel no longer overlaps other addons in the recipe details. It now goes below whatever is
  actually under the reagents (ForeverRecipes' Difficulty and Source rows, Auctionator's reagent total) and
  follows ForeverRecipes' two-per-row reagent layout. When space is tight it shrinks to the Net profit row.
- Fixed "shared price cache could not be written (push FAILED ...)" after every scan on some clients. Prices
  reach your other characters through the normal saved data again, so CraftProfit no longer writes its old
  extra copy into the game's console settings (CVars). Nothing is lost when updating: whatever that old copy
  still holds is merged in once at login (only prices newer than your own; nothing of yours is overwritten).
- `/cf share` shows whether that old copy was imported; `/cf share import` merges it again.

## 0.5.0

- **Depth value**: after a full scan, CraftProfit reads the listings of your recipes' reagents and outputs
  and works out a depth value: the average price of the cheapest 20% of what is listed (at most 1,000 units).
  One cheap listing in front of a deep market no longer fakes the price. It shows in item tooltips and is
  the sale price with `/cf basis market`. The first depth scan reads up to 400 items (a few minutes, about
  0.4 s per item); later ones only re-read what is due, usually well under a minute.
- **Good price or not**: depth values are kept as a 14-day price history. Once an item has 3 days of it,
  tooltips show its normal price (median of the last 7 days) and whether today's price is cheap, normal or high.
  Reagent prices in the profession window turn green (cheap) or orange (high), and the profit panel's tooltip
  shows the craft at normal reagent prices.
- With a recipe open, reagents show their break-even price for that recipe (also listed in the profit panel's
  tooltip).
- Item tooltips keep only the value on the right (prices line up); details such as the listed count sit next
  to the label.
- `/cf demo history` invents a week of price history (session only) to preview the verdicts.
- `/cf depth` runs the depth scan on its own (or stops it); `/cf depth on|off` and an option control whether
  it follows every full scan. The scan button shows its progress. Items go stalest first and anything read in
  the last 2 hours (gear: 24 hours) is skipped, so stopping early loses nothing. The end message reports the time per item.
- Per-item Auction House searches for commodities (cloth, herbs, dust...) now get answers on WoW Forever: they
  are sent the way the default Auction House sends them.

## 0.4.1

- Item tooltips: the CraftProfit lines are shorter, so they no longer widen the tooltip (an item with no
  auctions used to push the equipped-item comparison to the other side of the screen).
- On enchanting recipes the profit panel no longer covers the **Enchant** slot where you pick the item
  to enchant; the panel now sits below it.

## 0.4.0

- **Vendor net**: the profit panel shows what a craft makes sold straight to a vendor (no cut, no scan
  needed). The **Vendor net** checkbox under the panel (or the Filter menu, or `/cf net vendor`) switches every
  recipe row and the sort to it. Also in the options ("Profit when selling to").
- **Profit at profession trainers**: every recipe a trainer teaches shows its profit; the tooltip adds the
  breakdown and how many crafts pay back the training cost. `/cf trainer` toggles it.
- The slash command is now `/cf` (`/cf scan`, `/cf status`, ...). The old `/cp` still works.

## 0.3.0 (first public release)

First public release of CraftProfit for WoW Forever.

- Every recipe in the profession window shows its profit after the Auction House cut.
- Sort recipes by profit, see reagent prices, and get a profit breakdown for the selected recipe.
- Reagents you can craft yourself are priced at their own craft cost when that is cheaper.
- Item tooltips show the auction price, its source and how old it is.
- Prices come from CraftProfit's own Auction House scan, or from Auctionator or TradeSkillMaster.
- Scans are shared between your characters.

Fixes since the beta test builds:

- Sort by profit updates the recipe list again, and turning it off restores Blizzard's order.
- `/cf reset confirm` also clears the prices shared between characters.
- A scan that stops early or returns nothing no longer wipes or skews your price data.
- Searching for one "... of the Bear" style variant no longer overwrites the price of the cheapest variant.
- Your settings are kept when saved data loads late on the beta client.

## 0.2.2

- Recipe row tags use the ScrollBox `OnInitializedFrame` event (build 69977 broke the old row hook).

## 0.2.1

- Item tooltip block with the auction price, its source and scan age.
- Price cache shared across characters; saved data kept in the console vault.

## 0.2.0

- Price ladders (Auction House depth), recorded purchases, extension API for other addons.

## 0.1.0

- Profit tags, reagent prices and the profit panel in the profession window; own AH scan, Auctionator and TSM.
]]
