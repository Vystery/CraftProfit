-- CraftProfit :: AuctionTotals
-- On the Auction House's Auctions tab (and Auctionator's Cancelling tab): what your sold and your unsold
-- auctions bring in all, after the Auction House cut, and the profit against what the items cost.
-- Worked out from the game's list of your auctions alone (C_AuctionHouse.GetOwnedAuctions), so it matches
-- what those tabs show. Option: Auction House > Auction totals.
--
-- The cost of an item is CraftProfit's current cost, not what you paid back then: the craft cost on this
-- character when it has the recipe, else the price CraftProfit would pay for it (CP:GetReagentCost).

local _, CP = ...
local AuctionTotals = {}
CP.AuctionTotals = AuctionTotals

local SOLD_ICON = "|TInterface\\RaidFrame\\ReadyCheck-Ready:0|t"
local OPEN_ICON = "|TInterface\\Icons\\INV_Misc_PocketWatch_01:0|t"

---------------------------------------------------------------------------
-- Totals
---------------------------------------------------------------------------

-- What a sale brings after the Auction House cut (the game rounds the cut down).
function AuctionTotals.AfterCut(price, cutRate)
	return price - math.floor(price * cutRate)
end

-- What one unit of the item costs you now, nil when CraftProfit knows no price for it.
function AuctionTotals.CostEach(itemID)
	if not itemID then return nil end
	local recipeID = CP.crafts and CP.crafts[itemID]
	local eco = recipeID and CP.Calc:Get(recipeID)
	local crafted = eco and eco.costComplete and #eco.reagents > 0 and (eco.quantity or 0) > 0
	if crafted then
		return eco.cost / eco.quantity
	end
	return (CP:GetReagentCost(itemID))
end

local function NewTotals()
	return { gets = 0, profit = 0, withoutCost = 0 }
end

-- Totals of the sold auctions and of the ones still up: { gets, profit, withoutCost } each.
--   owned:        the game's list of your auctions
--   activeStatus: the status of an auction still up (Enum.AuctionStatus.Active)
--   costEach:     function(itemID) -> what a unit costs, or nil (counted in withoutCost, left out of profit)
function AuctionTotals.Sum(owned, activeStatus, cutRate, costEach)
	local sold, open = NewTotals(), NewTotals()
	for _, auction in ipairs(owned) do
		local active = auction.status == activeStatus
		local price
		if active then
			-- Still up: only the buyout counts. Whether an active auction's bidAmount is per unit or for the stack
			-- is not certain, so an auction with a bid and no buyout is left out of the "still up" total.
			price = auction.buyoutAmount
		else
			price = auction.buyoutAmount or auction.bidAmount
		end
		if price then
			local totals = active and open or sold
			local quantity = auction.quantity or 1
			-- the game's buyout is per unit while the auction is up, and for the whole stack once it sold
			local stackPrice = active and price * quantity or price
			local gets = AuctionTotals.AfterCut(stackPrice, cutRate)
			totals.gets = totals.gets + gets

			local itemID = auction.itemKey and auction.itemKey.itemID
			local unitCost = costEach(itemID)
			if unitCost then
				totals.profit = totals.profit + gets - unitCost * quantity
			else
				totals.withoutCost = totals.withoutCost + 1
			end
		end
	end
	return sold, open
end

function AuctionTotals:Owned()
	if not (C_AuctionHouse and C_AuctionHouse.GetOwnedAuctions) then return nil end
	local ok, owned = pcall(C_AuctionHouse.GetOwnedAuctions)
	if not ok or type(owned) ~= "table" then return nil end
	local activeStatus = Enum and Enum.AuctionStatus and Enum.AuctionStatus.Active or 0
	return self.Sum(owned, activeStatus, CP.settings.ahCut or 0, self.CostEach)
end

---------------------------------------------------------------------------
-- The line on the tabs
---------------------------------------------------------------------------

local function Muted(text)
	return CP:Color(CP.COLORS.muted, text)
end

local function Signed(value)
	local hex = value >= 0 and CP.COLORS.profit or CP.COLORS.loss
	return CP:Color(hex, CP:FormatMoney(value, { sign = true, compact = true }))
end

-- "[icon] 12g 40s (+3g 10s)  ?1"
local function Part(icon, hex, totals)
	local text = icon .. " " .. CP:Color(hex, CP:FormatMoney(totals.gets, { compact = true }))
		.. " " .. Muted("(") .. Signed(totals.profit) .. Muted(")")
	if totals.withoutCost > 0 then
		text = text .. Muted("  ?" .. totals.withoutCost)
	end
	return text
end

-- Sold in green, still up in white.
function AuctionTotals.Line(sold, open)
	return Part(SOLD_ICON, CP.COLORS.profit, sold) .. "     " .. Part(OPEN_ICON, "ffffff", open)
end

local function ShowTooltip(owner)
	GameTooltip:SetOwner(owner, "ANCHOR_TOP")
	GameTooltip:AddLine("Your auctions in all (CraftProfit)")
	GameTooltip:AddDoubleLine(SOLD_ICON, "sold, money on its way", 1, 1, 1, 1, 1, 1)
	GameTooltip:AddDoubleLine(OPEN_ICON, "still up, not sold", 1, 1, 1, 1, 1, 1)
	GameTooltip:AddDoubleLine("12g", "what you get, after the Auction House cut", 1, 1, 1, 1, 1, 1)
	GameTooltip:AddDoubleLine("(+3g)", "profit: what you get minus what the items cost", 1, 1, 1, 1, 1, 1)
	GameTooltip:AddDoubleLine("?2", "auctions whose item has no known cost: in the money, not in the profit", 1, 1, 1, 1, 1, 1)
	GameTooltip:AddLine("The cost is CraftProfit's current one: the craft cost when you know the recipe, else today's price.", 0.6, 0.6, 0.6, true)
	GameTooltip:Show()
end

local summaries = {} -- tab -> our line on it

local function Summary(tab, place)
	local summary = summaries[tab]
	if summary then return summary end
	summary = CP:HideFromGamepad(CreateFrame("Frame", nil, tab))
	summary:SetFrameLevel(tab:GetFrameLevel() + 400) -- above the tab's list and buttons
	summary:SetSize(10, 16)
	summary.Text = summary:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	summary.Text:SetPoint("CENTER")
	summary:EnableMouse(true)
	summary:SetScript("OnEnter", ShowTooltip)
	summary:SetScript("OnLeave", GameTooltip_Hide)
	place(tab, summary)
	summaries[tab] = summary
	return summary
end

-- The game's Auctions tab: the free strip at the bottom, left of the Cancel Auction button.
local function PlaceOnAuctionsTab(tab, summary)
	if tab.CancelAuctionButton then
		summary:SetPoint("RIGHT", tab.CancelAuctionButton, "LEFT", -12, 0)
	else
		summary:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -200, -18)
	end
end

-- Auctionator's Cancelling tab: right above its own "Total on sale".
local function PlaceOnCancellingTab(tab, summary)
	if tab.Total then
		summary:SetPoint("BOTTOMLEFT", tab.Total, "TOPLEFT", 0, 2)
	else
		summary:SetPoint("TOPRIGHT", tab, "TOPRIGHT", -20, -30)
	end
end

-- text nil: the option is off. A line already made is hidden; none is made.
local function Show(tab, place, text)
	if not tab then return end
	if not text then
		if summaries[tab] then summaries[tab]:Hide() end
		return
	end
	local summary = Summary(tab, place)
	summary.Text:SetText(text)
	summary:SetWidth(summary.Text:GetStringWidth() + 4)
	summary:Show()
end

function AuctionTotals:Update()
	local text
	if CP.settings.auctionTotals then
		local sold, open = self:Owned()
		if not sold then return end
		text = self.Line(sold, open)
	end
	local house = _G.AuctionHouseFrame
	Show(_G.AuctionHouseFrameAuctionsFrame or (house and house.AuctionsFrame), PlaceOnAuctionsTab, text)
	Show(_G.AuctionatorCancellingFrame, PlaceOnCancellingTab, text)
end

local function SafeUpdate()
	local ok, err = pcall(AuctionTotals.Update, AuctionTotals)
	if not ok then CP:Debug("auction totals: %s", tostring(err)) end
end

local function OnAuctionsChanged()
	SafeUpdate()
	C_Timer.After(1, SafeUpdate) -- the tabs may be built just after the event
end

CP:RegisterEvent("AUCTION_HOUSE_SHOW", OnAuctionsChanged)
CP:RegisterEvent("OWNED_AUCTIONS_UPDATED", OnAuctionsChanged)
CP:On("SETTINGS_CHANGED", SafeUpdate)
CP:On("PRICES_UPDATED", SafeUpdate)
