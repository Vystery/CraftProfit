-- CraftProfit :: Options
-- Options > AddOns > CraftProfit, and /cf options as a window of its own.
--
-- The page is CraftProfit's own frame (a canvas category) with its own checkboxes and dropdowns. It used
-- to be built from Blizzard's standard setting rows (a vertical layout category). Those rows are shared by
-- every page of the Options window: after a row had shown a CraftProfit dropdown, the game counted it as
-- written by CraftProfit, and when the same row later showed the Social page's Discord option the game
-- blocked IsUserOAuthed() (0.5.15 report). Nothing here calls into Blizzard's own option rows, and
-- /cf options opens CraftProfit's own window instead of steering the Options window from addon code.
--
-- Layout and look: those of the game's own Options pages. Gold names in one column (an option of an option
-- one step further in), checkboxes and dropdowns in one column right of the middle, white section headers.
-- A setting with choices is always a dropdown, never a button that cycles through values.

local _, CP = ...
local Options = {}
CP.Options = Options

-- TSM price strings offered in the options; { price string, label }
Options.TSM_SALE = {
	{ "DBMarket", "Market value (DBMarket)" },
	{ "DBMinBuyout", "Lowest buyout (DBMinBuyout)" },
	{ "DBRecent", "Recent value (DBRecent)" },
	{ "DBHistorical", "Historical value (DBHistorical)" },
	{ "DBRegionMarketAvg", "Region market (DBRegionMarketAvg)" },
	{ "DBRegionSaleAvg", "Region sale (DBRegionSaleAvg)" },
}
Options.TSM_COST = {
	{ "min(DBMarket, VendorBuy)", "Market value, or vendor if cheaper" },
	{ "min(DBMinBuyout, VendorBuy)", "Lowest buyout, or vendor if cheaper" },
	{ "DBMarket", "Market value (DBMarket)" },
	{ "DBMinBuyout", "Lowest buyout (DBMinBuyout)" },
	{ "DBRecent", "Recent value (DBRecent)" },
	{ "DBHistorical", "Historical value (DBHistorical)" },
	{ "DBRegionMarketAvg", "Region market (DBRegionMarketAvg)" },
}

Options.TSM_SOLD = {
	{ "DBRegionSoldPerDay", "Region sold per day (DBRegionSoldPerDay)" },
	{ "", "Own scans only" },
}

-- Every price source TSM offers (its own, other addons' it reads, the player's custom sources), as
-- { key, description }, sorted. Empty when this TSM has no such function.
function Options:TSMSources()
	local api = _G.TSM_API
	if not (api and type(api.GetPriceSourceKeys) == "function") then return {} end
	local keys = {}
	local ok = pcall(api.GetPriceSourceKeys, keys)
	if not ok then return {} end
	local out = {}
	for k, v in pairs(keys) do
		-- filled as a list of keys or as a key -> true set, depending on the TSM version
		local key = type(k) == "string" and k or v
		if type(key) == "string" and key ~= "" then
			local desc
			if type(api.GetPriceSourceDescription) == "function" then
				local okd, d = pcall(api.GetPriceSourceDescription, key)
				if okd and type(d) == "string" and d ~= "" then desc = d end
			end
			out[#out + 1] = { key, desc }
		end
	end
	table.sort(out, function(a, b) return a[1] < b[1] end)
	return out
end

-- The choices of a TSM price setting: the common ones first, then every other source TSM offers (only those
-- whose key contains `filter`, when given), then a price string set with /cf tsm that is none of these.
function Options:TSMChoices(fixed, key, filter)
	return function()
		local list, seen = {}, {}
		for _, c in ipairs(fixed) do
			list[#list + 1] = c
			seen[c[1]] = true
		end
		for _, s in ipairs(Options:TSMSources()) do
			if not seen[s[1]] and (not filter or s[1]:find(filter, 1, true)) then
				list[#list + 1] = { s[1], s[2] and (s[1] .. " - " .. s[2]) or s[1] }
				seen[s[1]] = true
			end
		end
		local current = CP.settings[key]
		if type(current) == "string" and current ~= "" and not seen[current] then
			list[#list + 1] = { current, "Custom: " .. current }
		end
		return list
	end
end

-- calls a frame method only when the client has it
local function Call(obj, method, ...)
	if obj and type(obj[method]) == "function" then return pcall(obj[method], obj, ...) end
end

function Options:Set(key, value, onSet)
	CP.settings[key] = value
	CP.touched[key] = true
	if onSet then onSet(value) end
	CP:Fire("SETTINGS_CHANGED", key, value)
end


-- The page, top to bottom. Kinds: header, check (on/off), choice (a dropdown; choices is a { value, label }
-- list, or a function when it depends on the client), percent (a dropdown of whole percents, stored as a
-- fraction). sub: an option of the line above it, indented. parent: greyed out while that setting is off.
-- enabled: greyed out while it returns false. shown: the row is left out (the rows below move up) while it
-- returns false.
function Options:Spec()
	local spec = {}
	local function Add(t) spec[#spec + 1] = t end

	Add({ kind = "header", label = "Prices" })
	Add({ kind = "choice", key = "source", label = "Price source",
		tooltip = "Where CraftProfit reads auction prices from. Automatic uses the first installed source that has data: Auctionator, then TradeSkillMaster, then CraftProfit's own scan.",
		choices = function()
			local list = { { "auto", "Automatic" } }
			for _, def in ipairs(CP.Sources.list) do
				list[#list + 1] = { def.key, def.name .. (def:IsAvailable() and "" or " (not installed)") }
			end
			return list
		end })
	-- the settings of one price source only show while that source is the one in use (Automatic included)
	local function Using(key) return function() local def = CP.Sources:Resolve() return def ~= nil and def.key == key end end
	local tsm = CP.Sources:Get("tsm")
	if tsm and tsm:IsAvailable() then
		local note = " Any other TSM price string: /cf tsm."
		Add({ kind = "choice", key = "tsmSale", label = "TSM sale price", sub = true, shown = Using("tsm"), choices = Options:TSMChoices(Options.TSM_SALE, "tsmSale"),
			tooltip = "Which TSM price counts as the expected sale price of what you craft. The list has every price source TSM offers, your own TSM custom sources included." .. note })
		Add({ kind = "choice", key = "tsmCost", label = "TSM reagent cost", sub = true, shown = Using("tsm"), choices = Options:TSMChoices(Options.TSM_COST, "tsmCost"),
			tooltip = "Which TSM price counts as the cost of each reagent. The list has every price source TSM offers, your own TSM custom sources included." .. note })
		Add({ kind = "choice", key = "tsmSoldPerDay", label = "TSM sold per day", sub = true, shown = Using("tsm"), choices = Options:TSMChoices(Options.TSM_SOLD, "tsmSoldPerDay", "SoldPerDay"),
			tooltip = "Which TSM figure the profit panel shows as sold per day. Own scans only: CraftProfit's estimate from its own scans." .. note })
	end
	Add({ kind = "choice", key = "saleBasis", label = "Sale price from own scan", sub = true, shown = Using("craftprofit"),
		tooltip = "Which price from CraftProfit's own scans counts as the expected sale price. Market value uses the listing depth when it has been read, else the median of recent scans.",
		choices = { { "min", "Lowest buyout" }, { "market", "Market value" } } })
	Add({ kind = "percent", key = "ahCut", label = "Auction House cut", min = 0, max = 15,
		tooltip = "Percentage the Auction House keeps from a sale. Retail uses 5%." })

	Add({ kind = "header", label = "Craft cost" })
	Add({ kind = "check", key = "useVendorWhenCheaper", label = "Use vendor price when cheaper",
		tooltip = "Reagents sold by vendors (thread, vials, dye) cost the vendor price if it is lower than the auction price." })
	Add({ kind = "check", key = "craftIntermediates", label = "Craft reagents I can make",
		tooltip = "Price reagents you have a learned recipe for (e.g. Bolt of Woolen Cloth) at their own craft cost instead of the auction price. Open each profession once per session so its recipes are known." })
	Add({ kind = "check", key = "craftOnlyWhenCheaper", label = "Only when crafting is cheaper", sub = true, parent = "craftIntermediates",
		tooltip = "Keep the buy price when buying the reagent is cheaper than crafting it. Turn off to always assume you craft it (skill-ups)." })
	Add({ kind = "check", key = "masterChef", label = "Count Master Chef",
		tooltip = "Cooking: count the Master Chef legacy talent's chance of one extra food or drink (10% per point, read from your legacy tree) in the sale and profit. Turn off to see what a recipe is worth without it. Campfires and ovens never get the extra result." })


	Add({ kind = "header", label = "Profession window" })
	Add({ kind = "choice", key = "netBasis", label = "Show profit for selling to",
		tooltip = "Which profit the recipe tags, the sort and the profit panel lead with. The panel always shows the other one too. Vendor needs no scan.",
		choices = { { "ah", "Auction House" }, { "vendor", "Vendor" } } })
	Add({ kind = "check", key = "showRowTags", label = "Profit tags in the recipe list", tooltip = "Show a profit tag on every recipe row." })
	Add({ kind = "choice", key = "rowTag", label = "Tag shows", sub = true, parent = "showRowTags",
		tooltip = "Rows are narrow; the profit alone leaves the most room for recipe names. Full numbers are always in the profit panel.",
		choices = { { "profit", "Net profit (+12.4g)" }, { "margin", "Margin (+27%)" }, { "both", "Profit and margin" } } })
	Add({ kind = "choice", key = "recipeList", label = "Recipe list", onSet = function() CP.UI:RefreshProfitList(nil, true) end,
		tooltip = "How the profession window lists recipes. One list: every recipe in one list sorted by name (or by profit with Sort recipes by profit on), without the category headers. Favorites stay on top, recipes you have not learned go last under Unlearned.",
		choices = { { "groups", "By category" }, { "flat", "One list" } } })
	Add({ kind = "check", key = "showUnlearned", label = "Show unlearned recipes", onSet = function() CP.UI:RefreshProfitList(nil, true) end,
		tooltip = "Also list the recipes of the open profession you have not learned yet, below the divider: grey, with a padlock. Click one to see its reagents, cost and profit, and where to learn it (trainers and vendors CraftPath recorded, when CraftPath is installed)." })
	Add({ kind = "check", key = "sortByProfit", label = "Sort recipes by profit", onSet = function(v) CP.UI:SetSortByProfit(v) end,
		tooltip = "Within each category, list the most profitable recipes first." })
	Add({ kind = "check", key = "profitableOnly", label = "Only show profitable recipes", onSet = function(v) CP.UI:SetProfitableOnly(v) end,
		tooltip = "Show only recipes that make a profit: hides losses, break-even and unknown profit (missing prices)." })
	Add({ kind = "check", key = "showPanel", label = "Profit panel in recipe details",
		tooltip = "Show the profit breakdown (Auction House and vendor) for the selected recipe." })
	Add({ kind = "choice", key = "panelDock", label = "When it does not fit", sub = true, parent = "showPanel",
		tooltip = "Recipes with a long description and many reagents leave no room for the profit panel inside the recipe details. It then opens in its own small window here. Right suits small screens. If the chosen side would leave the screen, the other one is used.",
		choices = { { "below", "Below the window" }, { "right", "Right of the window" } } })
	Add({ kind = "check", key = "showReagentPrices", label = "Reagent prices in recipe details", tooltip = "Show unit price and line total under each reagent." })
	Add({ kind = "check", key = "trainerTags", label = "Profit tags at trainers",
		tooltip = "Show each recipe's profit in the trainer window, so you can see which recipes are worth learning first. The tooltip adds the breakdown and how many crafts pay back the training cost." })

	Add({ kind = "header", label = "Auction House" })
	Add({ kind = "check", key = "scanButton", label = "Scan button in the Auction House", tooltip = "Show the CraftProfit Scan button next to the money display in the Auction House." })
	Add({ kind = "check", key = "depthScan", label = "Depth scan after a full scan",
		tooltip = "After a full scan, read the listings of every reagent and output of your learned recipes, so one cheap listing cannot fake the market price. /cf depth runs it on its own." })

	-- every line of the tooltip block has its own switch (Tooltip.lua KINDS)
	Add({ kind = "header", label = "Tooltips" })
	Add({ kind = "check", key = "tooltip", label = "CraftProfit lines in item tooltips", tooltip = "Add CraftProfit's price lines to item tooltips. Off: none of the lines below." })
	local function Line(key, label, tip)
		Add({ kind = "check", key = key, label = label, sub = true, parent = "tooltip", tooltip = tip })
	end
	Line("tooltipTitle", "Title line", "The \"CraftProfit\" title above the lines, with an empty line before it.")
	Line("tooltipPrice", "Auction price", "The price CraftProfit uses for the item, from the price source in use (or why there is none: not listed, no scan yet).")
	Line("tooltipAge", "Scan age", "How old that price is: Scanned / Updated / Last scan.")
	Line("tooltipDepth", "Depth value", "Own scan: the price of the cheapest part of the supply, so one cheap listing does not fake the price.")
	Line("tooltipOwnScan", "Own scan price", "With Auctionator or TSM as the price source: CraftProfit's own scan price as a second opinion.")
	Line("tooltipNormal", "Normal price", "The median of the last 7 days (or how many days it has learned so far).")
	Line("tooltipNow", "Cheap or high now", "Today's price against the normal price.")
	Line("tooltipBreakEven", "Break-even", "For a reagent of the recipe open in the profession window: the most it may cost before the craft stops paying.")
	Line("tooltipRecipe", "Recipe items", "On a pattern, plans, schematic or formula: what the recipe it teaches costs to craft, what the crafted item is worth on the Auction House (N/A when it is BoP) and the profit. Found by the recipe's name, so the first recipe item you hover in a session can take a moment.")
	Line("tooltipStack", "Stack totals", "For a stack in your bags: a line saying Shift shows the prices for the whole stack, and Shift doing that.")
	Add({ kind = "choice", key = "tooltipModifier", label = "Show more only while holding", sub = true, parent = "tooltip",
		tooltip = "Show only the auction price, and the other lines while this key is held. Press it with the tooltip open to add them, or hold it while you hover the item.",
		choices = { { "none", "Always show all" }, { "shift", "Shift" }, { "ctrl", "Ctrl" }, { "alt", "Alt" } } })

	Add({ kind = "header", label = "Other" })
	Add({ kind = "check", key = "versionNotice", label = "Tell me when a newer version is out", tooltip = "One chat line per session when a guild or group member runs a newer CraftProfit release." })
	Add({ kind = "check", key = "sendReports", label = "Send error reports to the author",
		tooltip = "When the game blocks an action and names CraftProfit, the record (what /cf blocked shows: time, function, version, what was on screen, the call stack) is kept and handed to the author in game when they are online. Copies of CraftProfit also carry each other's reports to the author. Nothing else is stored or sent. Off: no reports are made, carried or passed on." })
	Add({ kind = "check", key = "debug", label = "Debug output", tooltip = "Print diagnostic messages to chat." })
	return spec
end

-- The choices of a dropdown: { value, label } pairs. A percent is offered in whole steps and stored as a fraction.
function Options:Choices(item)
	if item.kind == "percent" then
		local list = {}
		for p = item.min, item.max do list[#list + 1] = { p / 100, p .. "%" } end
		return list
	end
	local c = item.choices
	if type(c) == "function" then c = c() end
	return c or {}
end

local function Same(item, a, b)
	if item.kind == "percent" then return type(a) == "number" and type(b) == "number" and math.abs(a - b) < 0.0001 end
	return a == b
end

-- the label of the current choice; a percent no choice has (/cf cut 4.5) as itself; "" otherwise
function Options:Current(item)
	local value = CP.settings[item.key]
	for _, c in ipairs(self:Choices(item)) do
		if Same(item, c[1], value) then return c[2], true end
	end
	if item.kind == "percent" and type(value) == "number" then return string.format("%g%%", value * 100), false end
	return "", false
end

function Options:IsShown(item)
	return not item.shown or item.shown() and true or false
end

-- greyed out: its own condition says so, or the setting it belongs to is off
function Options:IsEnabled(item)
	if item.parent and not CP.settings[item.parent] then return false end
	if item.enabled and not item.enabled() then return false end
	return true
end

local function ShowTip(owner, item)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(item.label, 1, 1, 1)
	if item.tooltip then GameTooltip:AddLine(item.tooltip, 1, 0.82, 0, true) end
	GameTooltip:Show()
end

-- The look of the game's own Options rows (Blizzard_SettingControls): gold label 37 in (15 more per sub
-- level), dropdowns 260 wide (220 in the game's), white section headers. Rows are taller (34) and the controls start a little
-- further right (CONTROL_X) than the game's, so rows do not touch and the longer names fit. Same pieces,
-- built as CraftProfit's own frames (the shared rows themselves are not used, see the top).
local MENU_ROWS = 20
local PAD, SUB, ROW_H, ROW_W, LABEL_X, DROPDOWN_W, CONTROL_X = 8, 15, 34, 600, 37, 260, 285
Options.PAGE_W = ROW_W + 2 * PAD

-- A dropdown: the game's Options dropdown (WowStyle2DropdownTemplate) as a frame of CraftProfit's, without
-- the < > buttons next to it (those step through the values); the profession window's (WowStyle1) when a client
-- lacks it. Its menu is built by the menu system inside securecallfunction, so it marks nothing of the game's
-- as ours. Without either (the test harness): a button that opens a plain list of the choices under it.
local DROPDOWN_TEMPLATES = { "WowStyle2DropdownTemplate", "WowStyle1DropdownTemplate" }
local function Dropdown(parent, item)
	local ok, dd
	for _, template in ipairs(DROPDOWN_TEMPLATES) do
		ok, dd = pcall(CreateFrame, "DropdownButton", nil, parent, template)
		if ok and dd and type(dd.SetupMenu) == "function" then break end
		if ok and dd then dd:Hide() end
		ok, dd = false, nil
	end
	if ok and dd and type(dd.SetupMenu) == "function" then
		dd:SetWidth(DROPDOWN_W)
		dd:SetupMenu(function(_, root)
			local choices = Options:Choices(item)
			-- a long list (every TSM price source) scrolls instead of running off the screen
			if #choices > MENU_ROWS then Call(root, "SetScrollMode", MENU_ROWS * 20) end
			for _, c in ipairs(choices) do
				root:CreateRadio(c[2], function() return Same(item, CP.settings[item.key], c[1]) end,
					function() Options:Set(item.key, c[1], item.onSet) end, c[1])
			end
		end)
		dd.cpUpdate = function(self)
			-- shown only while no choice matches the stored value (a percent typed with /cf cut 4.5)
			Call(self, "SetDefaultText", (Options:Current(item)))
			Call(self, "GenerateMenu")
		end
		return dd
	end

	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(DROPDOWN_W, 24)
	local list = CreateFrame("Frame", nil, b, "BackdropTemplate")
	list:Hide()
	Call(list, "SetFrameStrata", "FULLSCREEN_DIALOG")
	Call(list, "SetBackdrop", { bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
	Call(list, "SetBackdropColor", 0.05, 0.05, 0.05, 0.95)
	list:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -2)
	list.rows = {}
	b.cpList = list
	b:SetScript("OnClick", function()
		if list:IsShown() then list:Hide() return end
		local choices = Options:Choices(item)
		for i, c in ipairs(choices) do
			local r = list.rows[i]
			if not r then
				r = CreateFrame("Button", nil, list)
				r:SetSize(DROPDOWN_W - 8, 20)
				r:SetPoint("TOPLEFT", list, "TOPLEFT", 4, -4 - (i - 1) * 20)
				r.Text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				r.Text:SetPoint("LEFT", r, "LEFT", 6, 0)
				local hl = r:CreateTexture(nil, "HIGHLIGHT")
				hl:SetColorTexture(1, 1, 1, 0.1)
				Call(hl, "SetAllPoints", r)
				list.rows[i] = r
			end
			r.Text:SetText((Same(item, CP.settings[item.key], c[1]) and "|cffffd100" or "") .. c[2])
			r:SetScript("OnClick", function()
				list:Hide()
				Options:Set(item.key, c[1], item.onSet)
			end)
			r:Show()
		end
		for i = #choices + 1, #list.rows do list.rows[i]:Hide() end
		list:SetSize(DROPDOWN_W, #choices * 20 + 8)
		list:Show()
	end)
	b.cpUpdate = function(self) self:SetText((Options:Current(item))) end
	return b
end

-- A checkbox with the game's Options art (SettingsCheckboxTemplate's textures on a plain CheckButton: that
-- template's own code expects a Settings row around it).
local function Checkbox(parent)
	local cb = CreateFrame("CheckButton", nil, parent)
	cb:SetSize(30, 29)
	Call(cb, "SetNormalAtlas", "checkbox-minimal", true)
	Call(cb, "SetPushedAtlas", "checkbox-minimal", true)
	Call(cb, "SetCheckedTexture", "checkmark-minimal")
	Call(cb, "SetDisabledCheckedTexture", "checkmark-minimal-disabled")
	for _, get in ipairs({ "GetCheckedTexture", "GetDisabledCheckedTexture" }) do
		local ok, tex = Call(cb, get)
		if ok and tex then Call(tex, "SetAtlas", get == "GetCheckedTexture" and "checkmark-minimal" or "checkmark-minimal-disabled", true) end
	end
	return cb
end

-- Builds the rows into parent (a scroll child). Returns a function that brings them up to date and lays them
-- out again (rows whose `shown` says no are left out and the rest move up).
function Options:Build(parent)
	local controls, elements = {}, {}
	for _, item in ipairs(self:Spec()) do
		if item.kind == "header" then
			-- like the Options window's section headers: white, large, 45 high
			local h = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
			h:SetJustifyH("LEFT")
			h:SetText(item.label)
			-- the gold divider the default UI draws under its section titles (the recipe list's "Unlearned")
			local line = parent:CreateTexture(nil, "ARTWORK")
			if not (line.SetAtlas and pcall(line.SetAtlas, line, "Options_HorizontalDivider", false)) then line:SetColorTexture(1, 0.82, 0, 0.3) end
			Call(line, "SetVertexColor", 1, 0.82, 0, 0.6)
			line:SetHeight(2)
			elements[#elements + 1] = { header = h, line = line }
		else
			-- the row: hover the name for the explanation, like the game's rows
			local row = CreateFrame("Frame", nil, parent)
			row:SetSize(ROW_W, ROW_H)
			row:EnableMouse(true)
			local function Enter(owner) ShowTip(owner, item) end
			row:SetScript("OnEnter", function(self) Enter(self) end)
			row:SetScript("OnLeave", GameTooltip_Hide)

			local indent = item.sub and SUB or 0
			local label = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			label:SetPoint("LEFT", row, "LEFT", LABEL_X + indent, 0)
			label:SetPoint("RIGHT", row, "LEFT", CONTROL_X - 8, 0)
			label:SetJustifyH("LEFT")
			Call(label, "SetWordWrap", false)
			label:SetText(item.label)

			local control
			if item.kind == "check" then
				control = Checkbox(row)
				control:SetPoint("LEFT", row, "LEFT", CONTROL_X, 0)
				control:SetScript("OnClick", function(self) Options:Set(item.key, self:GetChecked() and true or false, item.onSet) end)
				control.cpUpdate = function(self) self:SetChecked(CP.settings[item.key] and true or false) end
			else
				control = Dropdown(row, item)
				-- left edge in line with the checkboxes
				control:SetPoint("LEFT", row, "LEFT", CONTROL_X + 4, 0)
			end
			Call(control, "HookScript", "OnEnter", function(self) Enter(self) end)
			Call(control, "HookScript", "OnLeave", GameTooltip_Hide)
			local c = { item = item, frame = control, label = label, row = row }
			controls[#controls + 1] = c
			elements[#elements + 1] = { control = c }
		end
	end
	self.controls = controls

	local function Layout()
		local y, first = 0, true
		for _, e in ipairs(elements) do
			if e.header then
				local top = y - (first and 4 or 18)
				e.header:ClearAllPoints()
				e.header:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD + 7, top)
				e.line:ClearAllPoints()
				e.line:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD + 2, top - 22)
				e.line:SetPoint("TOPRIGHT", parent, "TOPLEFT", PAD + ROW_W - 10, top - 22)
				y = top - 32
				first = false
			else
				local c = e.control
				local shown = Options:IsShown(c.item)
				c.row:SetShown(shown)
				if shown then
					c.row:ClearAllPoints()
					c.row:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, y)
					y = y - ROW_H
				end
			end
		end
		parent:SetHeight(-y + 8)
	end

	return function()
		Layout()
		for _, c in ipairs(controls) do
			if c.row:IsShown() then
				c.frame:cpUpdate()
				local on = Options:IsEnabled(c.item)
				c.frame:SetEnabled(on)
				c.label:SetFontObject(on and "GameFontNormal" or "GameFontDisable")
			end
		end
	end
end

-- A frame holding a scrollable copy of the controls. Refreshed whenever it is shown or a setting changes.
-- The scroll bar: the default UI's thin one (ScrollFrameTemplate, as in the profession window) when the client
-- has it, the old panel one otherwise.
local function ScrollFrame(parent)
	local ok, scroll = pcall(CreateFrame, "ScrollFrame", nil, parent, "ScrollFrameTemplate")
	if ok and scroll and scroll.ScrollBar then return scroll end
	if ok and scroll then scroll:Hide() end
	return CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
end

-- area: where the scrolled rows go (default: frame itself), e.g. an inset of the window
function Options:MakePage(frame, top, area)
	area = area or frame
	local scroll = ScrollFrame(area)
	scroll:SetPoint("TOPLEFT", area, "TOPLEFT", 4, top or -4)
	scroll:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -24, 6)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(self.PAGE_W, 400)
	Call(scroll, "SetScrollChild", content)
	-- built the first time it is shown, not at login: by then every addon is set up (TSM's price sources
	-- among them), so what the page offers is what is installed
	local refresh
	local function Ready()
		if not refresh then refresh = self:Build(content) end
		refresh()
	end
	frame:HookScript("OnShow", Ready)
	self.refreshers = self.refreshers or {}
	self.refreshers[#self.refreshers + 1] = function() if refresh and frame:IsShown() then refresh() end end
	if frame:IsShown() then Ready() end
	frame.cpReady = Ready
	return frame
end

function Options:Refresh()
	for _, r in ipairs(self.refreshers or {}) do r() end
end

function Options:Setup()
	if self.category then return end
	if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then
		CP:Debug("Settings API not available; use /cf options")
		return
	end
	local ok, err = pcall(function()
		local page = CP:HideFromGamepad(CreateFrame("Frame", "CraftProfitOptionsPage"))
		page:Hide()
		-- the header of the game's own Options pages: huge white title, the divider line under it
		local title = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightHuge")
		title:SetPoint("TOPLEFT", page, "TOPLEFT", 7, -22)
		title:SetJustifyH("LEFT")
		title:SetText("CraftProfit")
		local version = page:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		version:SetPoint("BOTTOMLEFT", title, "BOTTOMRIGHT", 8, 2)
		version:SetText(CP.version and ("v" .. CP.version) or "")
		local divider = page:CreateTexture(nil, "ARTWORK")
		Call(divider, "SetAtlas", "Options_HorizontalDivider", true)
		divider:SetPoint("TOP", page, "TOP", 0, -50)
		self:MakePage(page, -56)
		page.name = "CraftProfit"
		local category = Settings.RegisterCanvasLayoutCategory(page, "CraftProfit")
		Settings.RegisterAddOnCategory(category)
		self.page, self.category = page, category
	end)
	if not ok then
		self.category = nil
		CP:Debug("options panel failed: %s", tostring(err))
	end
end

---------------------------------------------------------------------------
-- Changelog tab
---------------------------------------------------------------------------
-- CP.CHANGELOG (Changelog.lua) is CHANGELOG.md as text: the test harness writes it from the file, so the
-- tab shows what the CurseForge page shows. "## x.y.z" lines are versions, "- " lines start an entry.

-- { { version, { entry, ... } }, ... } from the markdown
function Options:ChangelogEntries(text)
	local out, cur, entry = {}, nil, nil
	for line in ((text or CP.CHANGELOG or "") .. "\n"):gmatch("([^\n]*)\n") do
		line = line:gsub("\r$", "")
		local version = line:match("^##%s+(.+)$")
		if version then
			cur = { version, {} }
			out[#out + 1] = cur
			entry = nil
		elseif cur then
			local first = line:match("^%-%s+(.+)$")
			local more = line:match("^%s+(%S.*)$")
			if first then
				entry = first
				cur[2][#cur[2] + 1] = entry
			elseif more and entry then
				entry = entry .. " " .. more
				cur[2][#cur[2]] = entry
			else
				entry = nil
			end
		end
	end
	-- markdown marks read as plain text: `code`, **bold**
	for _, v in ipairs(out) do
		for i, e in ipairs(v[2]) do v[2][i] = e:gsub("`", ""):gsub("%*%*", "") end
	end
	return out
end

local function TextHeight(fs, fallbackLines)
	local ok, h = Call(fs, "GetStringHeight")
	if ok and type(h) == "number" and h > 0 then return h end
	return 14 * (fallbackLines or 1)
end

function Options:BuildChangelog(content)
	local width = self.PAGE_W - 2 * PAD - 20
	local y = -4
	for i, v in ipairs(self:ChangelogEntries()) do
		local h = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
		h:SetPoint("TOPLEFT", content, "TOPLEFT", PAD + 7, y - (i == 1 and 0 or 14))
		h:SetJustifyH("LEFT")
		h:SetText(v[1])
		y = y - (i == 1 and 0 or 14) - 22
		local line = content:CreateTexture(nil, "ARTWORK")
		if not (line.SetAtlas and pcall(line.SetAtlas, line, "Options_HorizontalDivider", false)) then line:SetColorTexture(1, 0.82, 0, 0.3) end
		Call(line, "SetVertexColor", 1, 0.82, 0, 0.6)
		line:SetHeight(2)
		line:SetPoint("TOPLEFT", content, "TOPLEFT", PAD + 2, y)
		line:SetPoint("TOPRIGHT", content, "TOPLEFT", PAD + 2 + width + 10, y)
		y = y - 10
		for _, e in ipairs(v[2]) do
			local dot = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			dot:SetPoint("TOPLEFT", content, "TOPLEFT", PAD + 12, y)
			dot:SetText("-")
			local fs = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
			fs:SetPoint("TOPLEFT", content, "TOPLEFT", PAD + 24, y)
			fs:SetWidth(width - 14)
			fs:SetJustifyH("LEFT")
			Call(fs, "SetWordWrap", true)
			fs:SetText(e)
			y = y - TextHeight(fs, math.ceil(#e / 90)) - 8
		end
	end
	content:SetHeight(-y + 8)
end

-- a tab whose page is a scrolling text list, built the first time it is shown
function Options:MakeScrollTab(area, build)
	local scroll = ScrollFrame(area)
	scroll:SetPoint("TOPLEFT", area, "TOPLEFT", 4, -4)
	scroll:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -24, 6)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(self.PAGE_W, 400)
	Call(scroll, "SetScrollChild", content)
	local built = false
	local function Ready()
		if built then return end
		built = true
		build(self, content)
	end
	area:HookScript("OnShow", Ready)
	if area:IsShown() then Ready() end
	area.cpReady = Ready
	return area
end

function Options:MakeChangelog(area)
	return self:MakeScrollTab(area, self.BuildChangelog)
end

---------------------------------------------------------------------------
-- Commands tab: every slash command (CP.COMMANDS in Core.lua); /cf and /cf help open it
---------------------------------------------------------------------------

function Options:BuildCommands(content)
	local width = self.PAGE_W - 2 * PAD - 20
	local y = -4
	local intro = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	intro:SetPoint("TOPLEFT", content, "TOPLEFT", PAD + 7, y)
	intro:SetWidth(width)
	intro:SetJustifyH("LEFT")
	Call(intro, "SetWordWrap", true)
	intro:SetText("Type these in chat. /cp works for every command too.")
	y = y - TextHeight(intro) - 14
	for _, c in ipairs(CP.COMMANDS or {}) do
		local cmd = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		cmd:SetPoint("TOPLEFT", content, "TOPLEFT", PAD + 7, y)
		cmd:SetWidth(width)
		cmd:SetJustifyH("LEFT")
		cmd:SetText(c[1])
		y = y - TextHeight(cmd) - 3
		local fs = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		fs:SetPoint("TOPLEFT", content, "TOPLEFT", PAD + 19, y)
		fs:SetWidth(width - 12)
		fs:SetJustifyH("LEFT")
		Call(fs, "SetWordWrap", true)
		fs:SetText(c[2])
		y = y - TextHeight(fs, math.ceil(#c[2] / 90)) - 12
	end
	content:SetHeight(-y + 8)
end

-- A tab of the default Options window (MinimalTabTemplate: "Game", "AddOns"); a panel button without it.
local function Tab(parent, text)
	local ok, b = pcall(CreateFrame, "Button", nil, parent, "MinimalTabTemplate")
	if ok and b and b.Text and type(b.SetSelected) == "function" then
		b.Text:SetText(text)
		b:SetWidth((b.Text:GetStringWidth() or 60) + 40)
		b.cpSelect = function(self, on) pcall(self.SetSelected, self, on) end
		return b
	end
	if ok and b then b:Hide() end
	b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(100, 22)
	b:SetText(text)
	b.cpSelect = function(self, on) self:SetEnabled(not on) end
	return b
end

function Options:ShowTab(name)
	local f = self.window
	if not f then return end
	self.tab = name
	f.OptionsArea:SetShown(name == "options")
	f.CommandsArea:SetShown(name == "commands")
	f.ChangelogArea:SetShown(name == "changelog")
	if name == "commands" and f.CommandsArea.cpReady then f.CommandsArea.cpReady() end
	if name == "changelog" and f.ChangelogArea.cpReady then f.ChangelogArea.cpReady() end
	f.OptionsTab:cpSelect(name == "options")
	f.CommandsTab:cpSelect(name == "commands")
	f.ChangelogTab:cpSelect(name == "changelog")
end

-- /cf options: CraftProfit's own window (the same controls as the page in Options > AddOns), built like the
-- game's Options window: its frame (SettingsFrameTemplate: flat background, no portrait) and tabs, "Options",
-- "Commands" and "Changelog". The older frames stand in on a client without it.
function Options:Open()
	if not self.window then
		local f
		for _, template in ipairs({ "SettingsFrameTemplate", "PortraitFrameTemplate", "ButtonFrameTemplate", "BasicFrameTemplateWithInset" }) do
			local ok, frame = pcall(CreateFrame, "Frame", "CraftProfitOptionsWindow", UIParent, template)
			if ok and frame then f = frame break end
		end
		f = f or CreateFrame("Frame", "CraftProfitOptionsWindow", UIParent)
		f:Hide() -- a new frame starts shown; the toggle below opens it
		CP:HideFromGamepad(f)
		f:SetSize(self.PAGE_W + 44, 640)
		f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
		Call(f, "SetFrameStrata", "DIALOG")
		Call(f, "SetMovable", true)
		Call(f, "SetClampedToScreen", true)
		f:EnableMouse(true)
		Call(f, "RegisterForDrag", "LeftButton")
		f:SetScript("OnDragStart", function(self) Call(self, "StartMoving") end)
		f:SetScript("OnDragStop", function(self) Call(self, "StopMovingOrSizing") end)
		if f.Inset then Call(f.Inset, "Hide") end
		local titleText = "CraftProfit" .. (CP.version and CP.version ~= "dev" and (" " .. CP.version) or "")
		local title = (f.NineSlice and f.NineSlice.Text) or f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText)
		if type(f.SetTitle) == "function" then
			pcall(f.SetTitle, f, titleText)
		elseif title then
			title:SetText(titleText)
		end
		local portrait = (f.PortraitContainer and f.PortraitContainer.portrait) or f.portrait
		if portrait then
			if type(f.SetPortraitToAsset) == "function" then
				pcall(f.SetPortraitToAsset, f, "Interface\\Icons\\INV_Misc_Coin_01")
			elseif SetPortraitToTexture then
				pcall(SetPortraitToTexture, portrait, "Interface\\Icons\\INV_Misc_Coin_01")
			end
		end
		f.CloseButton = f.CloseButton or f.ClosePanelButton
		if not f.CloseButton then
			f.CloseButton = CreateFrame("Button", nil, f, "UIPanelCloseButton")
			f.CloseButton:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
		end
		if UISpecialFrames then table.insert(UISpecialFrames, "CraftProfitOptionsWindow") end -- Escape closes it

		-- tabs where the game's Options window has Game / AddOns
		local tabX = portrait and 66 or 32
		f.OptionsTab = Tab(f, "Options")
		f.OptionsTab:SetPoint("TOPLEFT", f, "TOPLEFT", tabX, -27)
		f.CommandsTab = Tab(f, "Commands")
		f.CommandsTab:SetPoint("TOPLEFT", f.OptionsTab, "TOPRIGHT", 5, 0)
		f.ChangelogTab = Tab(f, "Changelog")
		f.ChangelogTab:SetPoint("TOPLEFT", f.CommandsTab, "TOPRIGHT", 5, 0)
		f.OptionsTab:SetScript("OnClick", function() Options:ShowTab("options") end)
		f.CommandsTab:SetScript("OnClick", function() Options:ShowTab("commands") end)
		f.ChangelogTab:SetScript("OnClick", function() Options:ShowTab("changelog") end)
		local rule = f:CreateTexture(nil, "ARTWORK")
		if not (rule.SetAtlas and pcall(rule.SetAtlas, rule, "Options_HorizontalDivider", false)) then rule:SetColorTexture(1, 0.82, 0, 0.3) end
		rule:SetHeight(2)
		rule:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -64)
		rule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -64)

		for _, key in ipairs({ "OptionsArea", "CommandsArea", "ChangelogArea" }) do
			local area = CreateFrame("Frame", nil, f)
			area:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -70)
			area:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 8)
			f[key] = area
		end
		self.window = f
		self:MakePage(f, -4, f.OptionsArea)
		f.CommandsArea:Hide()
		self:MakeScrollTab(f.CommandsArea, self.BuildCommands)
		f.ChangelogArea:Hide()
		self:MakeChangelog(f.ChangelogArea)
		self:ShowTab("options")
		-- an open plain-list dropdown goes with the window
		f:HookScript("OnHide", function()
			for _, c in ipairs(Options.controls or {}) do
				if c.frame.cpList then c.frame.cpList:Hide() end
			end
		end)
	end
	self.window:SetShown(not self.window:IsShown())
end

-- open the window on one tab (/cf help: "commands"); true when it is shown
function Options:OpenTab(name)
	if not (self.window and self.window:IsShown()) then self:Open() end
	if not self.window then return false end
	self.window:Show()
	self:ShowTab(name)
	return self.window:IsShown() and true or false
end

-- after the click that changed it has finished: a dropdown rebuilds its menu in Refresh
CP:On("SETTINGS_CHANGED", function()
	if C_Timer and C_Timer.After then C_Timer.After(0, function() Options:Refresh() end) else Options:Refresh() end
end)
CP:RegisterEvent("PLAYER_LOGIN", function() Options:Setup() end)
