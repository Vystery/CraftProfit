-- CraftProfit :: FoodList
-- "Cheapest XP food first" (Filter menu, Cooking only): the recipe list becomes one list of the dishes you can
-- cook that give the experience bonus (WoW Forever: more experience from kills while Well Fed), cheapest first by
-- what one portion costs at today's prices. The row tag shows that cost instead of the profit.
--
-- Which dish gives the bonus is read from the item's tooltip. When no tooltip speaks of experience, the Well Fed
-- dishes are listed instead and the header says so.
--
-- While it shows, Sort by profit and Profitable only do not apply (a dish is eaten, not sold): the Filter menu, the
-- profit panel's Sort checkbox and /cf show them as off (UI:SortShown, UI:ProfitableShown), and switching one on,
-- wherever (menu, panel, options, /cf), turns the food list off (UI:SetSortByProfit / SetProfitableOnly). In every other profession, and in
-- Cooking with the food list off, they are as the player set them: nothing is changed in the settings.

local _, CP = ...
local FoodList = {}
CP.FoodList = FoodList

local COOKING = 185  -- the Cooking skill line
local HEADER_ID = -10 -- our own header ID, not a real category (like ProfitList's FAVORITES)

local windowClosed = true -- the game can still name the profession just after its window closed

local function InCooking()
	if windowClosed then return false end
	local tradeSkill = C_TradeSkillUI
	if not (tradeSkill and tradeSkill.GetBaseProfessionInfo) then return false end
	local ok, base = pcall(tradeSkill.GetBaseProfessionInfo)
	return ok and type(base) == "table" and base.professionID == COOKING or false
end
FoodList.InCooking = InCooking

-- The food list is what the recipe list shows now: ticked, and Cooking is on screen.
function FoodList:Shown()
	return CP.settings.foodList and InCooking() or false
end

-- Stores the choice without redrawing (the caller draws once).
local function Store(enabled)
	CP.settings.foodList = enabled and true or false
	CP.touched.foodList = true -- keep the choice if a late-loaded database is adopted
end

-- Ticks or unticks the food list and redraws the list once (not through SETTINGS_CHANGED, which would draw it
-- a second time). The profit panel's Sort checkbox follows: it shows unticked while the food list shows.
function FoodList:Set(enabled)
	Store(enabled)
	CP.UI:RefreshProfitList(nil, true)
	CP.UI:SyncSortCheck()
	-- the options page shows Sort by profit and Profitable only as the list does (Options:Checked)
	if CP.Options then CP.Options:Refresh() end
end

-- Sort by profit or Profitable only switched on while the food list shows: the food list goes. No redraw here,
-- the switch that called this draws the list.
function FoodList:Leave()
	if not self:Shown() then return false end
	Store(false)
	return true
end

---------------------------------------------------------------------------
-- What a dish does
---------------------------------------------------------------------------

local kinds = {} -- itemID -> { xp, fed, text }, once the item's data says either

local function TooltipText(itemID)
	local parts = {}
	if C_TooltipInfo and C_TooltipInfo.GetItemByID then
		local ok, data = pcall(C_TooltipInfo.GetItemByID, itemID)
		if ok and type(data) == "table" then
			for _, line in ipairs(data.lines or {}) do
				if line.leftText then parts[#parts + 1] = line.leftText end
			end
		end
	end
	-- the "Use:" text from the item's spell, for clients whose tooltip data leaves it out
	if C_Item and C_Item.GetItemSpell and C_Spell and C_Spell.GetSpellDescription then
		local ok, _, spellID = pcall(C_Item.GetItemSpell, itemID)
		if ok and spellID then
			local ok2, text = pcall(C_Spell.GetSpellDescription, spellID)
			if ok2 and text then parts[#parts + 1] = text end
		end
	end
	return table.concat(parts, " ")
end

-- Whether a dish's text speaks of experience, and of Well Fed (English and German clients).
function FoodList.ReadKind(text)
	local lower = text:lower()
	return {
		xp = (lower:find("experience") or lower:find("erfahrung") or lower:find("%f[%a]xp%f[%A]")) and true or false,
		fed = (lower:find("well fed") or lower:find("%f[%a]satt%f[%A]")) and true or false,
		text = text,
	}
end

-- nil while the client has not loaded the item yet (it is asked for, and the list is built again then).
local function Kind(itemID)
	if kinds[itemID] then return kinds[itemID] end
	if C_Item and C_Item.IsItemDataCachedByID and not C_Item.IsItemDataCachedByID(itemID) then
		FoodList.waiting = true
		if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
		return nil
	end
	local text = TooltipText(itemID)
	local kind = FoodList.ReadKind(text)
	-- the item data is loaded: what it says is final (an empty text may still be on its way: read again)
	if text ~= "" then kinds[itemID] = kind end
	return kind
end

local function TooHighLevel(itemID)
	if not (C_Item and C_Item.GetItemInfo and UnitLevel) then return false end
	local ok, _, _, _, _, minLevel = pcall(C_Item.GetItemInfo, itemID)
	return ok and type(minLevel) == "number" and minLevel > UnitLevel("player")
end

-- What one portion costs to cook, nil while a reagent has no price.
function FoodList.PortionCost(eco)
	if not (eco and eco.costComplete and #(eco.reagents or {}) > 0) then return nil end
	if (eco.quantity or 0) <= 0 then return nil end
	return eco.cost / eco.quantity
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

local shownCost = {} -- recipeID -> cost per portion (false: no price) of the dishes in the list

local function CollectCooking(items, out, seen)
	for _, item in ipairs(items) do
		if item.kind == "category" then
			CollectCooking(item.children, out, seen)
		elseif item.kind == "recipe" and not seen[item.recipeID] and item.info.learned ~= false
			and CP.Calc:IsCooking(item.recipeID) then
			seen[item.recipeID] = true
			out[#out + 1] = item
		end
	end
	return out
end

-- Cheapest first; dishes without a price last, by name.
function FoodList.Cheapest(costs)
	return function(a, b)
		local costA, costB = costs[a.recipeID], costs[b.recipeID]
		if costA ~= costB then
			if not costA then return false end
			if not costB then return true end
			return costA < costB
		end
		return tostring(a.info.name) < tostring(b.info.name)
	end
end

-- Our list's items (ProfitList.lua, BuildTree) as one header with the dishes, cheapest first. The items as they
-- were when no dish could be told apart (item data still loading).
function FoodList:Arrange(items, list)
	wipe(shownCost)
	local withXP, wellFed = {}, {}
	for _, item in ipairs(CollectCooking(items, {}, {})) do
		local eco = CP.Calc:Get(item.recipeID)
		local itemID = eco and eco.outputItemID
		local kind = itemID and Kind(itemID)
		if kind and not TooHighLevel(itemID) then
			if kind.xp then withXP[#withXP + 1] = item end
			if kind.fed then wellFed[#wellFed + 1] = item end
		end
	end

	local dishes, title = withXP, "XP food, cheapest first"
	if #withXP == 0 then
		dishes, title = wellFed, "Well Fed food, cheapest first (no tooltip mentions XP)"
	end
	if #dishes == 0 then return items end

	for _, item in ipairs(dishes) do
		shownCost[item.recipeID] = self.PortionCost(CP.Calc:Get(item.recipeID)) or false
		item.depth = 1
	end
	table.sort(dishes, self.Cheapest(shownCost))

	local children = { { kind = "pad", data = { topPadding = true, order = -1 }, depth = 1 } }
	for _, item in ipairs(dishes) do children[#children + 1] = item end
	children[#children + 1] = { kind = "pad", data = { bottomPadding = true, order = 1 }, depth = 1 }
	local header = {
		kind = "category", name = title, unlearned = false, key = HEADER_ID,
		collapsed = list.collapsed[HEADER_ID] and true or false, depth = 0, children = children,
		data = { categoryInfo = { name = title, categoryID = HEADER_ID, uiOrder = 0 } },
	}
	return { header }
end

-- The row tag of a dish in the food list: what a portion costs. nil for any other row.
function FoodList:TagFor(recipeID)
	if not self:Shown() then return nil end
	local cost = recipeID and shownCost[recipeID]
	if cost == nil then return nil end
	local text = cost and CP:FormatMoneyShort(cost) or "no price"
	return CP:Color(CP.COLORS.muted, text)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

CP:RegisterEvent("TRADE_SKILL_SHOW", function() windowClosed = false end)
CP:RegisterEvent("TRADE_SKILL_CLOSE", function() windowClosed = true end)
CP:RegisterEvent("PLAYER_LOGIN", function()
	-- after a /reload with the profession window open
	local professions = _G.ProfessionsFrame
	windowClosed = not (professions and professions:IsShown())
end)

-- Item data that was not there when the list was built has arrived: build it again, once for the lot.
local rebuildQueued = false
CP:RegisterEvent("ITEM_DATA_LOAD_RESULT", function()
	if rebuildQueued or not (FoodList.waiting and FoodList:Shown()) then return end
	rebuildQueued = true
	C_Timer.After(0.5, function()
		rebuildQueued = false
		FoodList.waiting = false
		CP.UI:RefreshProfitList()
	end)
end)
