-- CraftProfit :: Advice
-- Lines in CraftProfit's item tooltip block that say what to do with an item (Tooltip.lua calls AddLines):
--   * Sell advice: on the Auction House or to a vendor. The AH only when, after the cut, it brings at least the
--     chosen share more than a vendor pays (default 10%: for a few percent, posting and waiting is not worth
--     it), and only for a market with enough listings (on average at least 1000 in the last 7 days).
--   * Processing: for a material (cloth, leather, ore, meat, ...), what one unit is worth processed, for every
--     learned recipe that uses it and makes a reagent (Linen Cloth -> Bolt of Linen Cloth), and for cooking every
--     recipe; against selling it raw. Then whether to process it (with how much more per hour of crafting than
--     selling raw) or sell it raw.
-- The lines are kept short: a wide line widens the whole item tooltip (see Tooltip.lua).
--   * Make or buy: for an item you can craft, buying it on the AH against crafting it from reagents you have
--     (each worth what it would bring sold raw) and from reagents bought.
-- Each has its own switch under Options > Tooltips.

local _, CP = ...
local Advice = {}
CP.Advice = Advice

local STOCK_DAYS = 7
local MAX_PROCESS_LINES = 5
local MIN_CRAFT_SECONDS = 1.5 -- an instant craft still costs a global cooldown
local ITEM_INFO_IS_REAGENT = 17 -- GetItemInfo's 17th value: the item is a crafting reagent

local GREEN, ORANGE = "4cd137", "ff9933"

local function Money(value)
	return CP:FormatMoneyShort(value)
end

local function Signed(value, suffix)
	local hex = value >= 0 and CP.COLORS.profit or CP.COLORS.loss
	return CP:Color(hex, CP:FormatMoneyShort(value, { sign = true }) .. (suffix or ""))
end

local function Setting(key, default)
	return tonumber(CP.settings and CP.settings[key]) or default
end

---------------------------------------------------------------------------
-- What an item brings
---------------------------------------------------------------------------

-- What one unit brings sold on the AH after the cut (the cut is rounded down, as the game does).
function Advice.AfterCut(price, cutRate)
	return price - math.floor(price * cutRate)
end

-- What one unit brings sold raw: the AH after the cut or a vendor, whichever is more. Second return: "AH" | "vendor".
function Advice:RawValue(itemID)
	local best, where
	local sale = CP:GetSalePrice(itemID)
	if sale and sale > 0 then
		best, where = self.AfterCut(sale, CP.settings.ahCut or 0), "AH"
	end
	local vendor = CP.Vendor and CP.Vendor:GetSellPrice(itemID)
	if vendor and (not best or vendor > best) then
		best, where = vendor, "vendor"
	end
	return best, where
end

---------------------------------------------------------------------------
-- Sell advice
---------------------------------------------------------------------------

-- "ah" | "vendor-small" | "vendor" | "vendor-more", and the AH's extra per unit and in percent.
--   ahGets: per unit after the cut; vendorPays: per unit; threshold: percent; bigMarket: enough listings
function Advice.SellVerdict(ahGets, vendorPays, threshold, bigMarket)
	local more = ahGets - vendorPays
	local percent = more / vendorPays * 100
	if percent >= threshold then
		-- worth it, but a small market may not buy it: then nothing is said
		if bigMarket then return "ah", more, percent end
		return nil, more, percent
	end
	if more > 0 then return "vendor-small", more, percent end
	return "vendor", more, percent
end

local function BigMarket(itemID)
	local minimum = Setting("sellMinListed", 1000)
	if minimum <= 0 then return true end
	local average = CP.Scanner and CP.Scanner:GetAverageListed(itemID, STOCK_DAYS)
	return average ~= nil and average >= minimum
end

function Advice:AddSellLine(lines, itemID)
	local vendorPays = CP.Vendor and CP.Vendor:GetSellPrice(itemID)
	local sale = CP:GetSalePrice(itemID)
	if not (vendorPays and vendorPays > 0 and sale and sale > 0) then return end

	local ahGets = self.AfterCut(sale, CP.settings.ahCut or 0)
	local verdict, more, percent = self.SellVerdict(ahGets, vendorPays, Setting("sellThreshold", 10), BigMarket(itemID))
	local rounded = math.floor(percent + 0.5)
	local text
	if verdict == "ah" then
		text = CP:Color(GREEN, string.format("Sell on the AH (+%d%%, %s each)", rounded, CP:FormatMoneyShort(more, { sign = true })))
	elseif verdict == "vendor-small" then
		text = CP:Color(ORANGE, string.format("Sell to a vendor (AH +%d%%)", rounded))
	elseif verdict == "vendor" then
		text = CP:Color(ORANGE, "Sell to a vendor (AH pays no more)")
	end
	if text then lines[#lines + 1] = { text, "", kind = "sell" } end
end

---------------------------------------------------------------------------
-- Processing
---------------------------------------------------------------------------
-- Which recipes use an item, from CraftProfit's saved schematics (db.recipeCache), limited to this character's
-- learned recipes when it knows them. Built on first use and kept until recipes change; the rows (profits)
-- until prices or settings change.

local index -- { [itemID] = { { recipeID, qty }, ... } }
local rowsCache = {}
local reagentCache = {}

local function ForgetRows() wipe(rowsCache) end
local function ForgetIndex()
	index = nil
	wipe(rowsCache)
end
CP:On("PRICES_UPDATED", ForgetRows)
CP:On("SETTINGS_CHANGED", ForgetRows)
CP:On("VENDOR_UPDATED", ForgetRows)
CP:RegisterEvent("NEW_RECIPE_LEARNED", ForgetIndex)
CP:RegisterEvent("TRADE_SKILL_SHOW", ForgetIndex)

local function BuildIndex()
	local usedIn = {}
	local learned = CP:GetLearnedRecipes()
	local onlyLearned = next(learned) ~= nil
	for recipeID, recipe in pairs(CP.db and CP.db.recipeCache or {}) do
		if not onlyLearned or learned[recipeID] then
			for _, slot in ipairs(recipe.r or {}) do
				local qty = slot[1] or 1
				for i = 2, #slot do
					local itemID = slot[i]
					usedIn[itemID] = usedIn[itemID] or {}
					table.insert(usedIn[itemID], { recipeID = recipeID, qty = qty, output = recipe.o })
				end
			end
		end
	end
	return usedIn
end

-- Is the item itself a reagent (the item info's flag, or a known recipe uses it)? nil while the client has not
-- loaded the item yet (its data is asked for; the rows are not kept then, so the next tooltip asks again).
local function IsReagent(itemID)
	local known = reagentCache[itemID]
	if known ~= nil then return known end
	if not (C_Item and C_Item.GetItemInfo) then return false end
	local info = { pcall(C_Item.GetItemInfo, itemID) }
	if not (info[1] and info[2]) then
		if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
		return nil
	end
	index = index or BuildIndex()
	local answer = (info[ITEM_INFO_IS_REAGENT + 1] and true) or (index[itemID] ~= nil)
	reagentCache[itemID] = answer
	return answer
end

local function CastSeconds(recipeID)
	local castMs
	if C_Spell and type(C_Spell.GetSpellInfo) == "function" then
		local ok, info = pcall(C_Spell.GetSpellInfo, recipeID)
		if ok and type(info) == "table" then castMs = info.castTime end
	elseif type(GetSpellInfo) == "function" then
		local ok, name, _, _, castTime = pcall(GetSpellInfo, recipeID)
		if ok and name then castMs = castTime end
	end
	if type(castMs) ~= "number" then return nil end
	return math.max(castMs / 1000, MIN_CRAFT_SECONDS)
end

-- What this reagent was charged in the craft (its line in the economics table).
local function ChargedInCraft(eco, itemID, qty)
	for _, reagent in ipairs(eco.reagents or {}) do
		if reagent.itemID == itemID and reagent.total then return reagent.total end
	end
	local unit = CP:GetReagentCost(itemID)
	return unit and unit * qty or nil
end

local function ItemName(itemID)
	return C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID) or nil
end

-- One unit of the material worth in this craft: what the craft pays for it, i.e. its net plus what the material
-- was charged, per unit of the material.
function Advice.WorthPerUnit(net, charged, qty)
	if not net or not charged or qty <= 0 then return nil end
	return (net + charged) / qty
end

-- What processing brings more than selling raw, per hour of crafting.
function Advice.GainPerHour(perUnit, raw, qty, seconds)
	if not (perUnit and raw and seconds and seconds > 0) then return nil end
	return (perUnit - raw) * qty * 3600 / seconds
end

-- The rows, and whether they are complete (false while an output's item data is still loading).
local function BuildRows(itemID)
	index = index or BuildIndex()
	local rows, complete = {}, true
	for _, use in ipairs(index[itemID] or {}) do
		local output = use.output
		local cooking = CP.Calc:IsCooking(use.recipeID)
		local reagent = output and not cooking and IsReagent(output)
		if reagent == nil and not cooking then complete = false end
		-- intermediate products (the output is itself a reagent), and every cooking recipe
		if output and output ~= itemID and (reagent or cooking) then
			local eco = CP.Calc:Get(use.recipeID)
			local net = eco and CP.Calc:PickNet(eco)
			rows[#rows + 1] = {
				name = ItemName(output),
				qty = use.qty,
				perUnit = net and Advice.WorthPerUnit(net, ChargedInCraft(eco, itemID, use.qty), use.qty),
				seconds = CastSeconds(use.recipeID),
			}
		end
	end
	table.sort(rows, function(a, b)
		return (a.perUnit or -math.huge) > (b.perUnit or -math.huge)
	end)
	return rows, complete
end

function Advice:ProcessRows(itemID)
	local rows = rowsCache[itemID]
	if rows then return rows end
	local complete
	rows, complete = BuildRows(itemID)
	-- item data or names still loading: build again next time
	for _, row in ipairs(rows) do
		if not row.name then
			complete = false
			row.name = "item"
		end
	end
	if complete then rowsCache[itemID] = rows end
	return rows
end

-- The recipe to process the material into, and whether it is worth it:
--   "process" (by the share, or by the gain per hour), "raw-small" (only a little more), "raw" (does not pay).
-- Returns verdict, the row, the percent, the gain per hour.
function Advice.ProcessVerdict(rows, raw, threshold, goldPerHour)
	local best
	for _, row in ipairs(rows) do
		if row.perUnit and (not best or row.perUnit > best.perUnit) then best = row end
	end
	if not best then return nil end
	-- a recipe that earns at least the chosen gold per hour more than selling raw wins, the most per hour first
	local byHour, byHourGain
	if goldPerHour > 0 then
		for _, row in ipairs(rows) do
			local gain = Advice.GainPerHour(row.perUnit, raw, row.qty, row.seconds)
			if gain and gain >= goldPerHour * 10000 and (not byHourGain or gain > byHourGain) then
				byHour, byHourGain = row, gain
			end
		end
	end
	local row = byHour or best
	local percent = (row.perUnit - raw) / raw * 100
	local gain = byHourGain or Advice.GainPerHour(row.perUnit, raw, row.qty, row.seconds)
	if byHour or percent >= threshold then return "process", row, percent, gain end
	if percent > 0 then return "raw-small", row, percent, gain end
	return "raw", row, percent, gain
end

function Advice:AddProcessLines(lines, itemID)
	if not (CP.db and CP.db.recipeCache) then return end
	local rows = self:ProcessRows(itemID)
	if #rows == 0 then return end
	local raw, where = self:RawValue(itemID)

	-- one unit of the material: what each recipe makes of it, and how much more than selling it raw
	lines[#lines + 1] = { "Processed, one unit is worth", "", true, kind = "process" }
	if raw then
		lines[#lines + 1] = { "  Sold raw (" .. where .. ")", Money(raw), kind = "process" }
	end
	for i = 1, math.min(#rows, MAX_PROCESS_LINES) do
		local row = rows[i]
		local right
		if row.perUnit then
			right = Money(row.perUnit)
			if raw then right = right .. " (" .. Signed(row.perUnit - raw) .. ")" end
		else
			right = CP:Color(CP.COLORS.gray, "no price")
		end
		lines[#lines + 1] = { "  " .. row.name, right, kind = "process" }
	end

	if not raw or raw <= 0 then return end
	local verdict, row, percent, gain = self.ProcessVerdict(rows, raw, Setting("sellThreshold", 10), Setting("processGoldPerHour", 3))
	if not verdict then return end
	local rounded = math.floor(percent + 0.5)
	-- the only per-hour figure: how much more than selling raw processing earns per hour of crafting
	local hourly = gain and gain > 0 and (", " .. CP:FormatMoneyShort(gain, { sign = true }) .. "/h over raw") or ""
	local text
	if verdict == "process" then
		text = CP:Color(GREEN, string.format("  Process: %s (+%d%%%s)", row.name, rounded, hourly))
	elseif verdict == "raw-small" then
		text = CP:Color(ORANGE, string.format("  Sell raw (processing +%d%%)", rounded))
	else
		text = CP:Color(ORANGE, "  Sell raw (processing does not pay)")
	end
	lines[#lines + 1] = { text, "", kind = "process" }
end

---------------------------------------------------------------------------
-- Make or buy
---------------------------------------------------------------------------

-- { buy, craftOwn, craftBought } per item, nil for items this character cannot craft.
function Advice:MakeOrBuy(itemID)
	local recipeID = CP.Calc:GetCraftRecipe(itemID)
	if not recipeID then return nil end
	local eco = CP.Calc:Get(recipeID)
	local made = eco and (eco.baseQuantity or eco.quantity) or 0
	if not eco or made <= 0 or #(eco.reagents or {}) == 0 then return nil end

	-- from your own reagents: each worth what it would bring sold raw (a vendor reagent: its price)
	local own, complete = 0, true
	for _, reagent in ipairs(eco.reagents) do
		local value
		if reagent.kind == "vendor" then
			value = reagent.unit
		elseif reagent.itemID then
			value = self:RawValue(reagent.itemID)
		end
		if value then
			own = own + value * (reagent.qty or 1)
		else
			complete = false
		end
	end
	local buy, buyKind = CP:GetReagentCost(itemID)
	return {
		buy = buy,
		buyAtVendor = buyKind == "vendor", -- CraftProfit's buy price is the vendor's when that is cheaper
		craftOwn = complete and own / made or nil,
		craftBought = eco.costComplete and eco.cost / made or nil,
	}
end

function Advice:AddMakeOrBuyLines(lines, itemID)
	local answer = self:MakeOrBuy(itemID)
	if not answer or not answer.buy then return end
	lines[#lines + 1] = { "Make or buy (per item)", "", true, kind = "makebuy" }
	-- "*" marks a vendor price, as in the profession window
	local buyText = Money(answer.buy) .. (answer.buyAtVendor and " *" or "")
	lines[#lines + 1] = { "  Buy", buyText, kind = "makebuy" }
	if answer.craftOwn then
		lines[#lines + 1] = { "  Craft from your reagents", Money(answer.craftOwn), kind = "makebuy" }
	end
	if answer.craftBought then
		lines[#lines + 1] = { "  Craft from bought reagents", Money(answer.craftBought), kind = "makebuy" }
	end
	-- the verdict against the cheaper way of crafting
	local craft = answer.craftOwn or answer.craftBought
	if answer.craftOwn and answer.craftBought then craft = math.min(answer.craftOwn, answer.craftBought) end
	if not craft then return end
	local difference = craft - answer.buy
	local text
	if math.abs(difference) < 1 then
		text = "  Crafting costs the same"
	elseif difference > 0 then
		text = "  Buying is " .. Money(difference) .. " cheaper"
	else
		text = "  Crafting is " .. Money(-difference) .. " cheaper"
	end
	lines[#lines + 1] = { CP:Color(GREEN, text), "", kind = "makebuy" }
end

---------------------------------------------------------------------------
-- Into the tooltip block
---------------------------------------------------------------------------

local function Safely(fn, lines, itemID)
	local ok, err = pcall(fn, Advice, lines, itemID)
	if not ok then CP:Debug("tooltip advice: %s", tostring(err)) end
end

-- Lines turned off in the options are dropped by the block (Tooltip.KINDS); skip the work for them here too.
function Advice:AddLines(lines, itemID)
	local tooltip = CP.Tooltip
	if tooltip:On("sell") then Safely(self.AddSellLine, lines, itemID) end
	if tooltip:On("makebuy") then Safely(self.AddMakeOrBuyLines, lines, itemID) end
	if tooltip:On("process") then Safely(self.AddProcessLines, lines, itemID) end
end
