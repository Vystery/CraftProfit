-- CraftProfit :: VendorPrices
-- Vendor buy prices for reagents. Learned automatically from every merchant the player opens,
-- seeded with well-known vanilla trade-goods vendors so common reagents have a price before the first visit.
-- Also the vendor sell price of crafted items (vendor net), read from the item data.

local _, CP = ...
local Vendor = {}
CP.Vendor = Vendor

-- itemID -> copper per unit, for items vendors sell with unlimited stock. Used until the player opens a vendor
-- that sells the item (the learned price replaces it). Like a learned price, it beats the Auction House price
-- when cheaper ("Use vendor price when cheaper"), so every value here must be the real per-unit price.
Vendor.seed = {
	-- Tailoring / Leatherworking thread
	[2320]  = 10,     -- Coarse Thread
	[2321]  = 100,    -- Fine Thread
	[4291]  = 500,    -- Silken Thread
	[8343]  = 2000,   -- Heavy Silken Thread
	[14341] = 5000,   -- Rune Thread
	-- Dyes & bleach
	[2324]  = 25,     -- Bleach
	[2604]  = 50,     -- Red Dye
	[6260]  = 50,     -- Blue Dye
	[2605]  = 100,    -- Green Dye
	[4340]  = 100,    -- Gray Dye
	[6261]  = 250,    -- Orange Dye
	[4341]  = 500,    -- Yellow Dye
	[4342]  = 2500,   -- Purple Dye
	-- Blacksmithing / Engineering
	[2880]  = 100,    -- Weak Flux
	[3466]  = 2000,   -- Strong Flux
	[3857]  = 500,    -- Coal
	-- Alchemy
	[3371]  = 4,      -- Empty Vial (20c for 5)
	[3372]  = 200,    -- Leaded Vial
	[8925]  = 2000,   -- Crystal Vial
	-- Enchanting
	[6217]  = 124,    -- Copper Rod
	-- Cooking
	[2678]  = 10,     -- Mild Spices
	[2692]  = 20,     -- Hot Spices
	[3713]  = 40,     -- Soothing Spices
	[159]   = 25,     -- Refreshing Spring Water
	[1179]  = 125,    -- Ice Cold Milk
	-- Leatherworking
	[4289]  = 50,     -- Salt
	-- Engineering / Blacksmithing wood
	[4470]  = 38,     -- Simple Wood
}

function Vendor:GetPrice(itemID)
	if not itemID then return nil end
	local learned = CP.db and CP.db.vendor and CP.db.vendor[itemID]
	-- only a plain number counts: a saved file was reported holding a table here ({ 40, <time> }), which nothing
	-- in CraftProfit writes; such an entry is ignored until a vendor visit replaces it (Learn)
	if type(learned) == "number" and learned > 0 then return learned, "learned" end
	local seed = self.seed[itemID]
	if seed then return seed, "seed" end
	return nil
end

local function ReadMerchantItem(index)
	local link = GetMerchantItemLink and GetMerchantItemLink(index)
	local itemID = CP:ItemIDFromLink(link)
	if not itemID then return nil end

	local price, stack, extended, numAvailable
	if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
		local info = C_MerchantFrame.GetItemInfo(index)
		if info then
			price = info.price
			stack = info.stackCount or info.quantity
			extended = info.hasExtendedCost
			numAvailable = info.numAvailable
		end
	elseif GetMerchantItemInfo then
		local _, _, p, q, na, _, _, ext = GetMerchantItemInfo(index)
		price, stack, numAvailable, extended = p, q, na, ext
	end

	if GetMerchantItemCostInfo then
		local costCount = GetMerchantItemCostInfo(index)
		if costCount and costCount > 0 then extended = true end
	end

	if not price or price <= 0 or extended then return nil end
	-- skip limited-stock items (numAvailable >= 0); unlimited stock is -1 or nil
	if numAvailable and numAvailable >= 0 then return nil end
	stack = (stack and stack > 0) and stack or 1
	-- kept unrounded: 7c for 5 is 1.4c each, and 1c for 5 must not round to 0
	return itemID, price / stack, price, stack
end

function Vendor:Learn()
	if not CP.db or not GetMerchantNumItems then return end
	local count = GetMerchantNumItems() or 0
	local changed = 0
	CP.db.vendorPacks = CP.db.vendorPacks or {}
	for i = 1, count do
		local ok, itemID, unit, price, stack = pcall(ReadMerchantItem, i)
		if ok and itemID and unit then
			if CP.db.vendor[itemID] ~= unit then
				CP.db.vendor[itemID] = unit
				changed = changed + 1
			end
			self:LearnPack(itemID, price, stack)
		end
	end
	if changed > 0 then
		CP:Debug("learned %d vendor prices", changed)
		CP:Fire("VENDOR_UPDATED", changed)
	end
end

---------------------------------------------------------------------------
-- Packs
---------------------------------------------------------------------------
-- Some items are only sold in packs (Empty Vial: 5 for 20c). You cannot buy fewer than a pack, so the item
-- tooltip names the pack with the price. Learned at the merchant (db.vendorPacks = { [itemID] = { size, price } }).

Vendor.seedPacks = {
	[3371] = { 5, 20 }, -- Empty Vial
}

function Vendor:LearnPack(itemID, price, stack)
	local packs = CP.db.vendorPacks
	if stack and stack > 1 then
		packs[itemID] = { stack, price }
	else
		packs[itemID] = nil
	end
end

-- Size and price of the pack a vendor sells the item in; nil when it is sold one by one.
function Vendor:GetPack(itemID)
	local learned = CP.db and CP.db.vendorPacks and CP.db.vendorPacks[itemID]
	local pack = learned or self.seedPacks[itemID]
	if not pack or not pack[1] or pack[1] <= 1 then return nil end
	return pack[1], pack[2]
end

-- A unit price for the tooltip. Vendor prices per unit can be fractions of a copper (7c for 5 is 1.4c each), which
-- CP:FormatMoney would round to whole coppers ("1c", or "0c" for 1c for 5): below 10 copper one decimal is kept.
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"

function Vendor.UnitText(copper)
	if copper >= 10 then return CP:FormatMoney(copper) end
	local text = string.format("%.1f", copper):gsub("%.0$", "")
	return text .. COPPER_ICON
end

-- The tooltip text of what a vendor sells the item for: "20c for 5 (4c each)" or "10c each"; nil when no
-- vendor price is known. A well-known price not yet seen at a merchant says "usual".
function Vendor:BuyText(itemID)
	local unit, kind = self:GetPrice(itemID)
	if not unit then return nil end
	local text
	local size, packPrice = self:GetPack(itemID)
	if size then
		text = string.format("%s for %d (%s each)", CP:FormatMoney(packPrice), size, self.UnitText(unit))
	else
		text = self.UnitText(unit) .. " each"
	end
	if kind == "seed" then text = text .. " (usual)" end
	return text
end

CP:RegisterEvent("MERCHANT_SHOW", function() Vendor:Learn() end)
CP:RegisterEvent("MERCHANT_UPDATE", function() Vendor:Learn() end)

---------------------------------------------------------------------------
-- Vendor sell price (what a merchant pays for an item)
---------------------------------------------------------------------------
-- Part of the item data, so it needs no scan. The client may not have the item cached yet: then the data is
-- requested and VENDOR_UPDATED fires (debounced) once it arrives, which re-prices the open windows.
-- Kept in memory only; 0 = the item cannot be sold to a merchant.

local sellCache, sellRequested = {}, {}
local refreshPending = false

-- Returns the price per unit, or nil plus "pending" while the item data is still loading.
function Vendor:GetSellPrice(itemID)
	if not itemID then return nil end
	local cached = sellCache[itemID]
	if cached then return cached > 0 and cached or nil end
	if not (C_Item and C_Item.GetItemInfo) then return nil end
	local ok, name, _, _, _, _, _, _, _, _, _, sellPrice = pcall(C_Item.GetItemInfo, itemID)
	if ok and name then
		sellCache[itemID] = (type(sellPrice) == "number" and sellPrice > 0) and sellPrice or 0
		return sellCache[itemID] > 0 and sellCache[itemID] or nil
	end
	if not sellRequested[itemID] and C_Item.RequestLoadItemDataByID then
		sellRequested[itemID] = true
		pcall(C_Item.RequestLoadItemDataByID, itemID)
	end
	return nil, "pending"
end

CP:RegisterEvent("GET_ITEM_INFO_RECEIVED", function(_, itemID, success)
	if not itemID or not sellRequested[itemID] then return end
	sellRequested[itemID] = nil
	if success == false then sellCache[itemID] = 0 return end
	if refreshPending then return end
	refreshPending = true
	local function Refresh()
		refreshPending = false
		CP:Fire("VENDOR_UPDATED")
	end
	if C_Timer and C_Timer.After then C_Timer.After(0.5, Refresh) else Refresh() end
end)
