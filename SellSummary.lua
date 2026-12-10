-- CraftProfit :: SellSummary
-- In the Auction House sell window (commodities and items), a block of up to four lines under the Post button
-- (the frame's empty bottom part; Blizzard's layout is not touched, so nothing of it moves):
--   You get 2s 44c/ea  ·  24s 32c total          what you really get after the Auction House cut
--   Profit ≈+64c/ea  ·  ≈+6s 32c total           against what the units cost at today's prices
--   Cost ≈1s 80c/ea (reagents at AH now)          your craft cost when you know the recipe, else the AH price
--   [vendor] 60c: +1s 84c/ea (+18s 40c)          how much more posting brings than selling to a vendor
-- The cost is CraftProfit's current one, not what you paid: hence the ≈. The deposit is not counted (it comes back
-- when the auction sells, and is lost when it does not). The cut is CraftProfit's setting
-- (5% by default, /cf cut), rounded down to the copper as the game does: you get price - floor(price * cut).
-- Option: Auction House > What you get when posting.

local _, CP = ...
local SellSummary = {}
CP.SellSummary = SellSummary

local UPDATE_INTERVAL = 0.15 -- the price and quantity boxes have no change event we may hook: look often
local LINE_STEP = 13         -- pixels from one line of the block to the next
local BLOCK_WIDTH = 330
local MAX_LINES = 4

local APPROX = "\226\137\136" -- "≈": the cost is today's, not what was paid
local VENDOR_ICON = "|TInterface\\GossipFrame\\VendorGossipIcon:0|t"
-- Core.lua's coin icons, at the font's height.
local function Coin(denomination)
	return string.format(CP.COIN[denomination], 0, 0)
end

---------------------------------------------------------------------------
-- Numbers
---------------------------------------------------------------------------

-- Like CP:FormatMoney, but copper keeps one decimal: per unit, cheap items cost "1.4c" (7c for 5).
function SellSummary.FormatFine(copper, sign)
	local negative = copper < 0
	local value = math.floor(math.abs(copper) * 10 + 0.5) / 10
	local gold = math.floor(value / 10000)
	local silver = math.floor((value - gold * 10000) / 100)
	local rest = value - gold * 10000 - silver * 100

	local parts = {}
	if gold > 0 then parts[#parts + 1] = gold .. Coin("g") end
	if silver > 0 then parts[#parts + 1] = silver .. Coin("s") end
	if rest > 0.05 or #parts == 0 then
		local text = string.format("%.1f", rest):gsub("%.0$", "")
		parts[#parts + 1] = text .. Coin("c")
	end

	local text = table.concat(parts, " ")
	if negative and value > 0 then
		text = "-" .. text
	elseif sign and value > 0 then
		text = "+" .. text
	end
	return text
end

-- What a sale at `price` brings after the cut.
function SellSummary.AfterCut(price, cutRate)
	if not price or price <= 0 then return 0 end
	return price - math.floor(price * cutRate)
end

-- What one unit costs today: the craft cost (reagents at today's prices) when this character knows the recipe,
-- else the price CraftProfit would pay for it. Returns copper per unit and "craft" | "ah" | "vendor", or nil.
function SellSummary.UnitCost(itemID)
	local calc = CP.Calc
	local recipeID = calc:GetCraftRecipe(itemID)
	if recipeID then
		local eco = calc:Get(recipeID)
		local made = eco and (eco.baseQuantity or eco.quantity) or 0
		if eco and eco.costComplete and #(eco.reagents or {}) > 0 and made > 0 then
			return eco.cost / made, "craft"
		end
	end
	local unit, kind = CP:GetReagentCost(itemID)
	if unit then return unit, kind end
	return nil
end

local COST_NOTE = {
	craft = "reagents at AH now",
	ah = "AH now",
	vendor = "vendor price",
}

---------------------------------------------------------------------------
-- The lines
---------------------------------------------------------------------------

local function Label(text)
	return CP:Color(CP.COLORS.label, text)
end

local function Muted(text)
	return CP:Color(CP.COLORS.muted, text)
end

local function SignColor(value)
	return value >= 0 and CP.COLORS.profit or CP.COLORS.loss
end

local SEPARATOR = "  \194\183  "

local function YouGetText(receivedEach, receivedTotal, quantity)
	local text = Label("You get ") .. CP:FormatMoney(receivedEach) .. Label("/ea")
	if quantity > 1 then
		text = text .. Label(SEPARATOR) .. CP:FormatMoney(receivedTotal) .. Label(" total")
	end
	return text
end

-- The profit line and the cost line; one "unknown" line when CraftProfit has no price for the item.
local function ProfitTexts(itemID, quantity, receivedEach, receivedTotal)
	local costEach, how = SellSummary.UnitCost(itemID)
	if not costEach then
		return Label("Profit: ") .. CP:Color(CP.COLORS.gray, "unknown (no price)")
	end
	local fine = SellSummary.FormatFine
	local profitEach = receivedEach - costEach
	local profit = Label("Profit ") .. CP:Color(SignColor(profitEach), APPROX .. fine(profitEach, true)) .. Label("/ea")
	if quantity > 1 then
		local profitTotal = receivedTotal - costEach * quantity
		profit = profit .. Label(SEPARATOR) .. CP:Color(SignColor(profitTotal), APPROX .. fine(profitTotal, true))
			.. Label(" total")
	end
	local cost = Label("Cost ") .. APPROX .. fine(costEach) .. Label("/ea") .. Muted(" (" .. (COST_NOTE[how] or "today") .. ")")
	return profit, cost
end

-- "[vendor] 60c: +1s 84c/ea (+18s 40c)": what a vendor pays each, and how much more posting brings (after the
-- cut) each and for the whole stack. nil for items a vendor does not buy.
local function VendorText(itemID, quantity, receivedEach)
	local vendorPays = CP.Vendor and CP.Vendor:GetSellPrice(itemID)
	if not vendorPays or vendorPays <= 0 then return nil end
	local fine = SellSummary.FormatFine
	local moreEach = receivedEach - vendorPays
	local hex = SignColor(moreEach)
	local text = VENDOR_ICON .. " " .. fine(vendorPays) .. Label(": ") .. CP:Color(hex, fine(moreEach, true)) .. Label("/ea")
	if quantity > 1 then
		text = text .. Muted(" (") .. CP:Color(hex, fine(moreEach * quantity, true)) .. Muted(")")
	end
	return text
end

-- The block's texts for posting `quantity` of an item at `unit` each.
function SellSummary:Texts(itemID, unit, quantity)
	local cutRate = CP.settings.ahCut or 0
	local receivedEach = self.AfterCut(unit, cutRate)
	local receivedTotal = self.AfterCut(unit * quantity, cutRate)
	local texts = { YouGetText(receivedEach, receivedTotal, quantity) }
	local profit, cost = ProfitTexts(itemID, quantity, receivedEach, receivedTotal)
	texts[#texts + 1] = profit
	texts[#texts + 1] = cost
	texts[#texts + 1] = VendorText(itemID, quantity, receivedEach)
	return texts
end

---------------------------------------------------------------------------
-- The sell frames
---------------------------------------------------------------------------

local widgets = {} -- [sell frame] = { lines = fontstrings, signature }

local function Call(object, method, ...)
	local fn = object and object[method]
	if type(fn) ~= "function" then return nil end
	local ok, value = pcall(fn, object, ...)
	if ok then return value end
	return nil
end

-- itemID, unit price and quantity of what the sell frame is set up to post.
local function ReadSellFrame(frame)
	local itemLocation = Call(frame, "GetItem")
	local itemID
	if itemLocation and C_Item and C_Item.GetItemID then
		local ok, id = pcall(C_Item.GetItemID, itemLocation)
		if ok then itemID = id end
	end
	local unit = Call(frame, "GetUnitPrice") or Call(frame.PriceInput, "GetAmount")
	local quantity = Call(frame.QuantityInput, "GetQuantity") or Call(frame, "GetQuantity") or 1
	return itemID, unit, math.max(quantity, 1)
end

-- The lines hang under the Post button, the last row of Blizzard's layout, right aligned.
local function EnsureWidgets(frame)
	local w = widgets[frame]
	if w then return w end
	w = { lines = {} }
	local anchor = frame.PostButton or frame
	for index = 1, MAX_LINES do
		local line = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		line:SetJustifyH("RIGHT")
		line:SetWidth(BLOCK_WIDTH)
		if line.SetWordWrap then line:SetWordWrap(false) end
		line:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -6 - (index - 1) * LINE_STEP)
		line:Hide()
		w.lines[index] = line
	end
	widgets[frame] = w
	return w
end

-- Prices and costs change with a scan, a vendor visit or a setting: then everything is worked out again.
local dataVersion = 0
local function DataChanged() dataVersion = dataVersion + 1 end
CP:On("PRICES_UPDATED", DataChanged)
CP:On("SETTINGS_CHANGED", DataChanged)
CP:On("VENDOR_UPDATED", DataChanged)

function SellSummary:Update(frame)
	local w = EnsureWidgets(frame)
	local itemID, unit, quantity = ReadSellFrame(frame)
	-- nothing changed since the last look: the lines still say the right thing
	local signature = table.concat({ tostring(itemID), tostring(unit), quantity, dataVersion }, "|")
	if w.signature == signature then return end
	w.signature = signature

	local texts = {}
	if itemID and unit and unit > 0 then texts = self:Texts(itemID, unit, quantity) end
	for index, line in ipairs(w.lines) do
		local text = texts[index]
		line:SetText(text or "")
		line:SetShown(text ~= nil)
	end
end

local function SellFrames()
	local house = _G.AuctionHouseFrame
	if not house then return {} end
	return { house.CommoditiesSellFrame, house.ItemSellFrame }
end

-- Runs only while the Auction House is open and the option is on.
local ticker = CreateFrame("Frame")
local elapsed = 0
ticker:Hide()
ticker:SetScript("OnUpdate", function(_, delta)
	elapsed = elapsed + delta
	if elapsed < UPDATE_INTERVAL then return end
	elapsed = 0
	for _, frame in ipairs(SellFrames()) do
		if frame and frame:IsVisible() then
			local ok, err = pcall(SellSummary.Update, SellSummary, frame)
			if not ok then CP:Debug("sell summary: %s", tostring(err)) end
		end
	end
end)

local houseOpen = false

local function HideLines()
	for _, w in pairs(widgets) do
		w.signature = nil
		for _, line in ipairs(w.lines) do line:Hide() end
	end
end

local function UpdateTicker()
	local on = CP.settings and CP.settings.sellSummary and true or false
	ticker:SetShown(houseOpen and on)
	if not on then HideLines() end
end

CP:RegisterEvent("AUCTION_HOUSE_SHOW", function()
	houseOpen = true
	UpdateTicker()
end)
CP:RegisterEvent("AUCTION_HOUSE_CLOSED", function()
	houseOpen = false
	UpdateTicker()
end)
CP:RegisterEvent("PLAYER_LOGIN", function()
	-- after a /reload with the Auction House open
	local house = _G.AuctionHouseFrame
	houseOpen = house and house:IsShown() and true or false
	UpdateTicker()
end)
CP:On("SETTINGS_CHANGED", UpdateTicker)
