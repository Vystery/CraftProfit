-- CraftProfit :: Tooltip
-- Item tooltip lines: the auction price CraftProfit would use for the item, where it comes from and how
-- fresh it is, or why there is none (not listed in the last scan / no scan yet). Keep every right-hand
-- text short so the block never widens the item tooltip. This is
-- the one place to see whether an item has been scanned, so companion addons can rely on it instead of
-- adding their own price lines. Retail TooltipDataProcessor when available,
-- GameTooltip OnTooltipSetItem hook otherwise.

local _, CP = ...
local Tooltip = {}
CP.Tooltip = Tooltip

local function Muted(text) return CP:Color(CP.COLORS.muted, text) end

-- Layout: the right column holds only the value (money, age, verdict), so prices line up at the right edge;
-- details (listed count, units, days, ages) go into the label, muted.
local function Label(text, detail)
	if not detail or detail == "" then return text end
	return text .. "  " .. Muted(detail)
end

-- Returns a list of { left, right, hint } lines for the item (hint = grey right-hand text), or nil.
-- `stack` (> 1): every money value is for that many items (the hovered stack, while Shift is held).
function Tooltip:Lines(itemID, stack)
	if not itemID then return nil end
	local lines = {}
	local mult = (stack and stack > 1) and stack or 1
	local function Money(v) return CP:FormatMoney(v * mult) end
	if mult > 1 then lines[1] = { "Stack of " .. mult, "totals", true, kind = "stack" } end
	local def, reason = CP.Sources:Resolve()
	local scanner = CP.Scanner
	local lastScan = (scanner and scanner:GetLastScan()) or 0
	if not def then
		lines[#lines + 1] = { "Auction price", tostring(reason), true, kind = "price" }
		return lines
	end
	local price = CP:GetSalePrice(itemID)
	if def.key == "craftprofit" then
		if price then
			local qty = scanner:GetQuantity(itemID)
			local basis = "Scanned"
			if CP.settings.saleBasis == "market" then
				local _, kind = scanner:GetMarket(itemID)
				basis = (kind == "depth") and "Scanned (depth)" or "Scanned (median)"
			end
			lines[#lines + 1] = { Label("Auction price", qty and qty > 0 and (qty .. " listed")), Money(price), kind = "price" }
			-- depth value (cheapest 20% of supply, max 1,000 units), also when it equals the price shown: then
			-- there is no cheap bait listing. Its age shows when it is older than the scan above.
			local mv, depth = scanner:GetFreshDepth(itemID)
			if mv then
				local note = "cheapest " .. depth[2]
				local age = scanner:GetAge(itemID)
				if age and time() - depth[3] > age + 3600 then note = CP:FormatAge(time() - depth[3]) end
				lines[#lines + 1] = { Label("Depth value", note), Money(mv), kind = "depth" }
			end
			lines[#lines + 1] = { basis, CP:FormatAge(scanner:GetAge(itemID)), true, kind = "age" }
		elseif lastScan > 0 then
			-- short right-hand text: a wide line widens the whole item tooltip and can flip the
			-- equipped-item comparison to the other side at the screen edge
			lines[#lines + 1] = { "Auction price", "not listed", true, kind = "price" }
			lines[#lines + 1] = { "Last scan", CP:FormatAge(time() - lastScan), true, kind = "age" }
		else
			lines[#lines + 1] = { "Auction price", "no scan yet", true, kind = "price" }
			lines[#lines + 1] = { "Scan at the AH", "/cf scan", true, kind = "age" }
		end
	else
		if price then
			lines[#lines + 1] = { "Auction price (" .. def.name .. ")", Money(price), kind = "price" }
			local age = CP:GetPriceAge(itemID)
			if age then lines[#lines + 1] = { "Updated", CP:FormatAge(age), true, kind = "age" } end
		else
			lines[#lines + 1] = { "Auction price (" .. def.name .. ")", "none", true, kind = "price" }
		end
		-- own scan as a second opinion when it has data
		if scanner and scanner:HasData() then
			local min = scanner:GetMin(itemID)
			if min then
				lines[#lines + 1] = { Label("Own scan", CP:FormatAge(scanner:GetAge(itemID))), Money(min), kind = "ownscan" }
			elseif lastScan > 0 then
				lines[#lines + 1] = { "Own scan", "not listed", true, kind = "ownscan" }
			end
		end
	end
	self:AddVerdictLines(lines, itemID, mult)
	self:AddVendorLine(lines, itemID)
	self:AddBreakEvenLine(lines, itemID, mult)
	self:AddRecipeLines(lines, itemID)
	return lines
end

---------------------------------------------------------------------------
-- Recipe items: what the recipe costs to craft and what its item is worth
---------------------------------------------------------------------------
-- A recipe item (pattern, plans, schematic, formula, ...) teaches the recipe of its own name: "Schematic:
-- Ultra-Flash Shadow Reflector" teaches "Ultra-Flash Shadow Reflector". The client has no call from the item to
-- its recipe, so the name after the first ": " is looked up in the trainer's recipe name lookup (one walk over
-- spell IDs per session, Trainer.lua), on the item's own profession only (its subclass, e.g. Engineering, against
-- the recipe's skill line). The schematic is the game's own (GetRecipeSchematic answers for unlearned recipes
-- too). No exact match, or two recipes of that name making different items: no lines (nothing guessed).
local RECIPE_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9
local BIND_ON_PICKUP = 1
Tooltip.recipeOf = {} -- recipe itemID -> recipeID, or false when it teaches no recipe found (session)

-- name, classID, subclass name, bindType; name is nil while the client has not loaded the item
local function ItemInfo(itemID)
	local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if not getInfo then return nil end
	local ok, name, _, _, _, _, _, subType, _, _, _, _, classID, _, bindType = pcall(getInfo, itemID)
	if not ok then return nil end
	return name, classID, subType, bindType
end

local function RequestItem(itemID)
	if C_Item and type(C_Item.RequestLoadItemDataByID) == "function" then pcall(C_Item.RequestLoadItemDataByID, itemID) end
end

-- The recipe a recipe item teaches; nil plus "scanning" while the name lookup is being built.
function Tooltip:RecipeFor(itemID)
	local known = self.recipeOf[itemID]
	if known ~= nil then return known or nil end
	local name, classID, subType = ItemInfo(itemID)
	if classID ~= RECIPE_CLASS or type(name) ~= "string" then return nil end -- not a recipe (or not loaded yet)
	local T = CP.Trainer
	if not (T and T.RecipeSchematic) then return nil end
	if not T.names then
		local started = T:StartScan()
		if not T.names then
			if started then return nil, "scanning" end
			self.recipeOf[itemID] = false -- this client offers no way to look the name up
			return nil
		end
	end
	local wanted = name:match("^[^:]+:%s*(.+)$") or name
	local found, foundOut, clash
	for _, id in ipairs(T.names[wanted:lower()] or {}) do
		local line = T.lineOf and T.lineOf[id]
		local sch = T.RecipeSchematic(id)
		if sch and not (type(subType) == "string" and subType ~= "" and line and not T.SameLine(line, subType)) then
			local out = (type(sch.outputItemID) == "number" and sch.outputItemID) or 0
			if found == nil then
				found, foundOut = id, out
			elseif out ~= foundOut then
				clash = true
			end
		end
	end
	if clash then found = nil end
	self.recipeOf[itemID] = found or false
	-- kept: the unlearned recipe page names the recipe item that teaches it (Unlearned.lua)
	if found and CP.db then
		CP.db.recipeItems = CP.db.recipeItems or {}
		CP.db.recipeItems[found] = itemID
	end
	return found
end

function Tooltip:IsRecipeItem(itemID)
	local _, classID = ItemInfo(itemID)
	return classID == RECIPE_CLASS
end

-- A recipe item that cannot be sold (bind on pickup, e.g. a reputation pattern): only the recipe lines, none
-- about the item's own price. Not held back by the "Show more" key: without a price line there is nothing else.
function Tooltip:RecipeOnlyLines(itemID)
	if not self:On("recipe") then return nil end
	local lines = {}
	self:AddRecipeLines(lines, itemID)
	return #lines > 0 and lines or nil
end

function Tooltip:AddRecipeLines(lines, itemID)
	if not self:On("recipe") then return end -- off: not even the name lookup
	local recipeID, state = self:RecipeFor(itemID)
	if state == "scanning" then
		lines[#lines + 1] = { "Craft cost", "looking up recipe", true, kind = "recipe" }
		return
	end
	if not recipeID or not CP.Trainer then return end
	local eco = CP.Trainer:Price(recipeID)
	if not eco or #(eco.reagents or {}) == 0 then return end
	if eco.costComplete then
		lines[#lines + 1] = { "Craft cost", CP:FormatMoney(eco.cost), kind = "recipe" }
	elseif eco.cost > 0 then
		lines[#lines + 1] = { "Craft cost", CP:FormatMoney(eco.cost) .. string.format(" +%d unpriced", eco.missing), kind = "recipe" }
	else
		lines[#lines + 1] = { "Craft cost", "no reagent prices", true, kind = "recipe" }
	end
	if not eco.outputItemID then return end -- an enchant: nothing to sell
	local outName, _, _, bind = ItemInfo(eco.outputItemID)
	local qty = (eco.quantity and eco.quantity ~= 1) and string.format("x%g", eco.quantity) or nil
	if outName == nil then
		RequestItem(eco.outputItemID)
		lines[#lines + 1] = { "Crafted item worth", "loading", true, kind = "recipe" }
	elseif bind == BIND_ON_PICKUP then
		lines[#lines + 1] = { Label("Crafted item worth", "BoP"), "N/A", true, kind = "recipe" }
	elseif eco.sale then
		lines[#lines + 1] = { Label("Crafted item worth", qty), CP:FormatMoney(eco.sale), kind = "recipe" }
		if eco.net then
			lines[#lines + 1] = { "Craft profit", CP:FormatMoney(eco.net, { sign = true }), kind = "recipe" }
		end
	else
		lines[#lines + 1] = { "Crafted item worth", "no auction price", true, kind = "recipe" }
	end
end

-- Normal price (median of the last 7 days' depth values) and how today's depth value compares. Items with
-- some history but fewer than 3 days say how far along it is; items without history add nothing.
function Tooltip:AddVerdictLines(lines, itemID, mult)
	local scanner = CP.Scanner
	if not (scanner and scanner.GetVerdict) then return end
	if not scanner:GetDaily(itemID) then return end
	local now = scanner:GetFreshDepth(itemID)
	local v, days = scanner:GetVerdict(itemID, now)
	local normal = v and v.normal or scanner:GetNormal(itemID)
	if normal then
		local _, n = scanner:GetNormal(itemID)
		lines[#lines + 1] = { Label("Normal", n .. "-day median"), CP:FormatMoney(normal * (mult or 1)), kind = "normal" }
		if v then lines[#lines + 1] = { "Now", CP:FormatVerdict(v), kind = "now" } end
	else
		lines[#lines + 1] = { "Normal price", string.format("learning, %d of %d days", days or 0, scanner.NORMAL_MIN_DAYS), true, kind = "normal" }
	end
end

-- What a vendor sells the item for, per unit and with the pack it comes in (VendorPrices.lua): you cannot buy
-- fewer than a pack.
function Tooltip:AddVendorLine(lines, itemID)
	local text = CP.Vendor and CP.Vendor:BuyText(itemID)
	if text then lines[#lines + 1] = { "Vendor sells it for", text, kind = "vendor" } end
end

-- While a recipe is open in the profession window: the most this reagent may cost before the craft stops
-- paying off (net 0).
function Tooltip:AddBreakEvenLine(lines, itemID, mult)
	local UI = CP.UI
	local eco = UI and UI.CurrentEco and UI:CurrentEco()
	if not eco then return end
	for _, r in ipairs(eco.reagents or {}) do
		if r.itemID == itemID and r.kind ~= "vendor" and r.kind ~= "craft" then
			local be = UI:BreakEven(eco, r)
			if be then
				lines[#lines + 1] = { "Break-even (recipe)", be > 0 and CP:FormatMoney(be * (mult or 1)) or "never pays off", kind = "breakeven" }
			end
			return
		end
	end
end

-- Items that can never go to the Auction House get no CraftProfit block: quest items, bind-on-pickup /
-- quest-bound items, and any item whose tooltip already says it is bound (e.g. a BoE that was equipped).
local QUEST_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Questitem) or 12
local BIND_PICKUP, BIND_QUEST = 1, 4

local BOUND_TEXTS = {}
for _, key in ipairs({ "ITEM_SOULBOUND", "ITEM_ACCOUNTBOUND", "ITEM_BNETACCOUNTBOUND", "ITEM_BIND_TO_ACCOUNT",
	"ITEM_BIND_TO_BNETACCOUNT", "ITEM_ACCOUNTBOUND_UNTIL_EQUIP", "ITEM_BIND_QUEST" }) do
	local text = _G[key]
	if type(text) == "string" and text ~= "" then BOUND_TEXTS[text] = true end
end

local function TooltipSaysBound(tooltip, data)
	if data and type(data.lines) == "table" then
		for i = 1, math.min(#data.lines, 8) do
			local line = data.lines[i]
			if line and line.leftText and BOUND_TEXTS[line.leftText] then return true end
		end
		return false
	end
	local name = tooltip.GetName and tooltip:GetName()
	if not name then return false end
	for i = 2, math.min(tooltip:NumLines() or 0, 8) do
		local fs = _G[name .. "TextLeft" .. i]
		local text = fs and fs:GetText()
		if text and BOUND_TEXTS[text] then return true end
	end
	return false
end

function Tooltip:IsUnsellable(itemID, tooltip, data)
	local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if getInfo then
		local ok, _, _, _, _, _, _, _, _, _, _, _, classID, _, bindType = pcall(getInfo, itemID)
		if ok then
			if classID == QUEST_CLASS then return true end
			if bindType == BIND_PICKUP or bindType == BIND_QUEST then return true end
		end
	end
	return tooltip and TooltipSaysBound(tooltip, data) or false
end

-- Size of the hovered stack, only when the client says so exactly (an item in a bag or bank slot);
-- nil for anything else (links, vendors, loot), so no total is ever guessed.
function Tooltip:StackCount(tooltip, data, itemID)
	if data and data.guid and C_Item and C_Item.GetItemLocation and C_Item.GetStackCount then
		local ok, loc = pcall(C_Item.GetItemLocation, data.guid)
		if ok and loc then
			local ok2, n = pcall(C_Item.GetStackCount, loc)
			if ok2 and type(n) == "number" and n > 0 then return n end
		end
	end
	-- bag slot buttons (Blizzard's and bag addons built on its template) know their bag and slot
	local owner = tooltip and type(tooltip.GetOwner) == "function" and tooltip:GetOwner()
	if owner and type(owner.GetBagID) == "function" and type(owner.GetID) == "function"
		and C_Container and C_Container.GetContainerItemInfo then
		local ok, info = pcall(C_Container.GetContainerItemInfo, owner:GetBagID(), owner:GetID())
		if ok and type(info) == "table" and info.itemID == itemID and type(info.stackCount) == "number" then
			return info.stackCount
		end
	end
	return nil
end

local function ShiftDown() return type(IsShiftKeyDown) == "function" and IsShiftKeyDown() and true or false end

-- Which lines the block shows (options: Tooltips). Each kind of line has its own setting; with a key chosen
-- under "Show more only while holding", everything but the price waits for that key.
Tooltip.KINDS = { price = "tooltipPrice", age = "tooltipAge", depth = "tooltipDepth", ownscan = "tooltipOwnScan",
	normal = "tooltipNormal", now = "tooltipNow", breakeven = "tooltipBreakEven", stack = "tooltipStack", recipe = "tooltipRecipe",
	vendor = "tooltipVendor" }
local MODIFIER_DOWN = {
	shift = function() return type(IsShiftKeyDown) == "function" and IsShiftKeyDown() end,
	ctrl = function() return type(IsControlKeyDown) == "function" and IsControlKeyDown() end,
	alt = function() return type(IsAltKeyDown) == "function" and IsAltKeyDown() end,
}
local MODIFIER_KEYS = { LSHIFT = "shift", RSHIFT = "shift", LCTRL = "ctrl", RCTRL = "ctrl", LALT = "alt", RALT = "alt" }

function Tooltip:On(kind)
	local key = self.KINDS[kind]
	return not key or CP.settings[key] ~= false
end

-- nil when no "Show more" key is chosen; else whether that key is held now
function Tooltip:ModifierHeld()
	local down = MODIFIER_DOWN[(CP.settings and CP.settings.tooltipModifier) or ""]
	if not down then return nil end
	return down() and true or false
end

-- The block's lines for a stack: the stack header first while Shift is held, the Shift hint last otherwise.
-- Both forms have the same number of lines, so Shift can rewrite the block in place (see OnModifier).
-- more: the lines that wait for the "Show more" key are included. Lines turned off in the options never are.
function Tooltip:BlockLines(itemID, stack, shift, more)
	if more == nil then more = true end
	local stackOn = self:On("stack")
	local all = self:Lines(itemID, (shift and stackOn) and stack or nil)
	if not all or #all == 0 then return nil end
	if stack and not shift and stackOn then all[#all + 1] = { "Stack of " .. stack, "Shift: totals", true, kind = "stack" } end
	local lines = {}
	for _, l in ipairs(all) do
		if self:On(l.kind) and (more or l.kind == "price") then lines[#lines + 1] = l end
	end
	if #lines == 0 then return nil end
	return lines
end

local HEADER = "CraftProfit"

function Tooltip:AddLines(tooltip, itemID, data)
	-- nothing below may leave an older stack behind
	if tooltip == GameTooltip then self.stackShown, self.block = nil, nil end
	if not (CP.settings and CP.settings.tooltip) then return end
	local held, stack, lines = self:ModifierHeld(), nil, nil
	local more = held ~= false
	if self:IsUnsellable(itemID, tooltip, data) then
		-- a recipe that binds when picked up still teaches a craft worth pricing
		if not self:IsRecipeItem(itemID) then return end
		lines, held = self:RecipeOnlyLines(itemID), nil
	else
		stack = self:StackCount(tooltip, data, itemID)
		if not (stack and stack > 1) then stack = nil end
		lines = self:BlockLines(itemID, stack, stack and ShiftDown(), more)
	end
	if not lines then return end
	if tooltip == GameTooltip then self.stackShown = stack end -- Shift re-draws only tooltips with a stack
	local title = CP.settings.tooltipTitle ~= false
	if title then
		tooltip:AddLine(" ")
		tooltip:AddLine(HEADER, 1, 0.82, 0)
	end
	-- where the block sits in the tooltip, for the Shift re-draw and the "Show more" key
	if (stack or held == false) and tooltip == GameTooltip and type(tooltip.NumLines) == "function" then
		local ok, n = pcall(tooltip.NumLines, tooltip)
		if ok and type(n) == "number" then
			self.block = { itemID = itemID, stack = stack, header = title and n or nil, first = n + 1,
				firstLeft = lines[1][1], count = #lines, more = more }
		end
	end
	for _, l in ipairs(lines) do
		if l[3] then
			tooltip:AddDoubleLine(l[1], l[2], 0.8, 0.8, 0.8, 0.6, 0.6, 0.6)
		else
			tooltip:AddDoubleLine(l[1], l[2], 0.8, 0.8, 0.8, 1, 1, 1)
		end
	end
end

local function ItemIDFromTooltip(tooltip, data)
	if data and data.id then return data.id end
	if type(tooltip.GetItem) == "function" then
		local ok, _, link = pcall(tooltip.GetItem, tooltip)
		if ok then return CP:ItemIDFromLink(link) end
	end
	return nil
end

-- True only when the client says the tooltip holds an item right now. Unknown counts as "no".
function Tooltip:ShowsItem(tooltip)
	if type(tooltip.GetPrimaryTooltipData) == "function" and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
		local ok, isItem = pcall(function()
			local data = tooltip:GetPrimaryTooltipData()
			return type(data) == "table" and data.type == Enum.TooltipDataType.Item
		end)
		return ok and isItem == true
	end
	if type(tooltip.GetItem) == "function" then
		local ok, _, link = pcall(tooltip.GetItem, tooltip)
		return ok and type(link) == "string" and link:find("item:", 1, true) ~= nil
	end
	return false
end

function Tooltip:Install()
	if self.installed then return end
	-- the stack belongs to the tooltip's current contents: forget it when they are cleared (the tooltip moves
	-- on to a unit, a spell, another item) or the tooltip hides
	if GameTooltip and type(GameTooltip.HookScript) == "function" then
		local forget = function() Tooltip.stackShown, Tooltip.block = nil, nil end
		pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipCleared", forget)
		pcall(GameTooltip.HookScript, GameTooltip, "OnHide", forget)
	end
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
		local ok = pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tooltip, data)
			if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
			local itemID = ItemIDFromTooltip(tooltip, data)
			if itemID then
				local ok2, err = pcall(Tooltip.AddLines, Tooltip, tooltip, itemID, data)
				if not ok2 then CP:Debug("tooltip failed: %s", tostring(err)) end
			end
		end)
		if ok then
			self.installed = "TooltipDataProcessor"
			return
		end
	end
	if GameTooltip and type(GameTooltip.HookScript) == "function" then
		local ok = pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tooltip)
			local itemID = ItemIDFromTooltip(tooltip)
			if itemID then pcall(Tooltip.AddLines, Tooltip, tooltip, itemID) end
		end)
		if ok then self.installed = "OnTooltipSetItem" end
	end
end

-- Pressing or releasing Shift over a stack switches the block between per-item prices and stack totals.
-- Only CraftProfit's own lines are rewritten, in place. Asking the tooltip to rebuild itself (RefreshData, or
-- the owner's OnEnter) would run Blizzard's code on CraftProfit's behalf; whatever that code stores is then
-- tainted, and a protected call that reads it later is blocked with CraftProfit named (reported with
-- SetPreferredGamepadInteractTarget when a gamepad radial opened).
function Tooltip:RewriteBlock()
	local b = self.block
	local name = b and type(GameTooltip.GetName) == "function" and GameTooltip:GetName()
	if not name then return false end
	-- lines once shown stay (a tooltip cannot lose lines without being rebuilt)
	local more = b.more or self:ModifierHeld() ~= false
	local lines = self:BlockLines(b.itemID, b.stack, ShiftDown(), more)
	if not lines or #lines < b.count then return false end -- prices changed since it was drawn: leave it
	if b.header then
		local header = _G[name .. "TextLeft" .. b.header]
		if not (header and header:GetText() == HEADER) then return false end
	else
		local first = _G[name .. "TextLeft" .. b.first]
		if not (first and first:GetText() == b.firstLeft) then return false end
	end
	if #lines > b.count then
		-- new lines go at the end: only when the block ends the tooltip (else they would land under another
		-- addon's lines); hovering the item again draws them in place
		local ok, n = pcall(GameTooltip.NumLines, GameTooltip)
		if not (ok and n == b.first + b.count - 1) then return false end
	end
	local rows = {}
	for i = 1, b.count do
		local left, right = _G[name .. "TextLeft" .. (b.first + i - 1)], _G[name .. "TextRight" .. (b.first + i - 1)]
		if not (left and right) then return false end
		rows[i] = { left, right }
	end
	for i, l in ipairs(lines) do
		if i > b.count then
			if l[3] then
				GameTooltip:AddDoubleLine(l[1], l[2], 0.8, 0.8, 0.8, 0.6, 0.6, 0.6)
			else
				GameTooltip:AddDoubleLine(l[1], l[2], 0.8, 0.8, 0.8, 1, 1, 1)
			end
		else
			local left, right = rows[i][1], rows[i][2]
			left:SetText(l[1])
			right:SetText(l[2])
			if l[3] then right:SetTextColor(0.6, 0.6, 0.6) else right:SetTextColor(1, 1, 1) end
		end
	end
	b.count, b.more, b.firstLeft = #lines, more, lines[1][1]
	GameTooltip:Show() -- fits the tooltip to the new text widths
	return true
end

function Tooltip:OnModifier(key)
	local which = MODIFIER_KEYS[key]
	if not which then return end
	if not (CP.settings and CP.settings.tooltip) then return end
	-- Shift switches a stack between unit and total prices; the "Show more" key brings the waiting lines
	local stackKey = which == "shift" and self.stackShown
	local moreKey = which == CP.settings.tooltipModifier and self.block and not self.block.more
	if not (stackKey or moreKey) then return end
	if not (self.block and GameTooltip and GameTooltip:IsShown()) then return end
	-- the tooltip must hold an item now, whatever it held when the stack was noted (unit tooltips hold
	-- secret values on this client)
	if not self:ShowsItem(GameTooltip) then
		self.stackShown, self.block = nil, nil
		return
	end
	local ok, done = pcall(self.RewriteBlock, self)
	if ok and done then
		self.lastRefresh = GetTime and GetTime() or nil -- Blocked.lua reports how long before a blocked action this ran
	end
end

CP:RegisterEvent("PLAYER_LOGIN", function() Tooltip:Install() end)
CP:RegisterEvent("MODIFIER_STATE_CHANGED", function(_, key) Tooltip:OnModifier(key) end)
