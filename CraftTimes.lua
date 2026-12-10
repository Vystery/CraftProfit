-- CraftProfit :: CraftTimes
-- A line in the bottom left corner of the recipe details: how long one craft takes, the crafts in the count box
-- next to Create, everything your materials are enough for (Create All), and how many crafts fit before the
-- game logs you out for being away (30 minutes; the setting counts with less, 25 by default, for the time it
-- takes to walk over and for keys pressed during the batch). Hover it for what each part means.
-- Option: Profession window > Craft times in the recipe details.
--
-- The time of a craft is the recipe spell's cast time (the recipe ID is the spell ID), at least a global
-- cooldown. Inside a batch the game starts the next cast right away, so no gap between crafts is added.

local _, CP = ...
local CraftTimes = {}
CP.CraftTimes = CraftTimes

local MIN_CRAFT_SECONDS = 1.5        -- an instant craft still costs a global cooldown
local LONG_COOLDOWN_SECONDS = 3600   -- a recipe with a cooldown this long cannot be crafted in a row
local UPDATE_INTERVAL = 0.25         -- the count box has no change event: look four times a second
local LABEL_X, LABEL_Y = 10, 6

---------------------------------------------------------------------------
-- Times
---------------------------------------------------------------------------

-- Cast time of the recipe's spell in seconds, nil while the client has no spell data for it.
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
	return castMs / 1000
end

-- Seconds one craft takes inside a batch.
function CraftTimes.CraftSeconds(castSeconds)
	return math.max(castSeconds, MIN_CRAFT_SECONDS)
end

-- How many crafts of `perCraft` seconds fit into `minutes`.
function CraftTimes.FitIn(minutes, perCraft)
	return math.floor(minutes * 60 / perCraft)
end

local function HasLongCooldown(recipeID)
	if type(GetSpellBaseCooldown) ~= "function" then return false end
	local ok, milliseconds = pcall(GetSpellBaseCooldown, recipeID)
	return ok and type(milliseconds) == "number" and milliseconds >= LONG_COOLDOWN_SECONDS * 1000
end

-- Largest units first: "2.5s", "45s", "23m 20s", "1h 23m 20s". Below a minute one decimal (a craft takes 2.5s).
function CraftTimes.FormatDuration(seconds)
	if seconds < 59.95 then -- 59.96 would round to "60s"
		local text = string.format("%.1f", seconds):gsub("%.0$", "")
		return text .. "s"
	end
	local whole = math.floor(seconds + 0.5)
	local hours = math.floor(whole / 3600)
	local minutes = math.floor((whole % 3600) / 60)
	local secs = whole % 60
	if hours > 0 then
		return string.format("%dh %dm %ds", hours, minutes, secs)
	end
	return string.format("%dm %ds", minutes, secs)
end

---------------------------------------------------------------------------
-- The line and its explanation
---------------------------------------------------------------------------

local function Muted(text)
	return CP:Color(CP.COLORS.muted, text)
end

-- The parts of the line, each with what it means: { { text, meaning }, ... }.
--   count: the number in the count box; all: what the materials are enough for (nil when unknown)
function CraftTimes.Parts(perCraft, count, all, afkMinutes, cooldown)
	local format = CraftTimes.FormatDuration
	local parts = { { format(perCraft) .. Muted(" each"), "one craft" } }
	-- a recipe with a long cooldown is not crafted in a row: one craft is all there is to say
	if cooldown then return parts end
	if count > 1 then
		parts[#parts + 1] = { string.format("%dx %s", count, format(perCraft * count)),
			"the number in the box next to Create" }
	end
	if all and all > 1 and all ~= count then
		parts[#parts + 1] = { Muted(string.format("all %dx ", all)) .. format(perCraft * all),
			"everything your materials are enough for (Create All)" }
	end
	parts[#parts + 1] = { string.format("%dx", CraftTimes.FitIn(afkMinutes, perCraft)) .. Muted(string.format(" in %dm", afkMinutes)),
		"crafts that fit before you are logged out for being away (30 minutes; counted with the minutes set in the options)" }
	return parts
end

local label, holder

local function CraftingPage()
	local frame = _G.ProfessionsFrame
	return frame and frame.CraftingPage
end

-- The text sits on a frame of its own, one level above the recipe details, so their background cannot cover it.
local function EnsureLabel(page)
	if label then return label end
	local form = page.SchematicForm
	if not form then return nil end
	holder = CP:HideFromGamepad(CreateFrame("Frame", nil, form))
	holder:SetAllPoints(form)
	holder:SetFrameLevel(form:GetFrameLevel() + 20)
	label = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	label:SetJustifyH("LEFT")
	label:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", LABEL_X, LABEL_Y)

	local hover = CreateFrame("Frame", nil, holder)
	hover:SetAllPoints(label)
	hover:EnableMouse(true)
	hover:SetScript("OnEnter", function(self)
		if not CraftTimes.parts then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
		GameTooltip:AddLine("Craft times")
		for _, part in ipairs(CraftTimes.parts) do
			GameTooltip:AddDoubleLine(part[1], part[2], 1, 1, 1, 0.8, 0.8, 0.8)
		end
		GameTooltip:Show()
	end)
	hover:SetScript("OnLeave", GameTooltip_Hide)
	return label
end

local function CurrentRecipeID(page)
	local form = page.SchematicForm
	if not (form and type(form.GetRecipeInfo) == "function") then return nil end
	local ok, info = pcall(form.GetRecipeInfo, form)
	if ok and type(info) == "table" then return info.recipeID end
	return nil
end

local function CountInBox(page)
	local box = page.CreateMultipleInputBox
	local count = box and type(box.GetValue) == "function" and box:GetValue()
	count = tonumber(count) or 1
	return math.max(count, 1)
end

local function CraftableCount(recipeID)
	local tradeSkill = C_TradeSkillUI
	if not (tradeSkill and type(tradeSkill.GetCraftableCount) == "function") then return nil end
	local ok, count = pcall(tradeSkill.GetCraftableCount, recipeID)
	if ok and type(count) == "number" then return count end
	return nil
end

function CraftTimes:Clear()
	self.parts, self.signature = nil, nil
	if label then label:SetText("") end
end

function CraftTimes:Update()
	local page = CraftingPage()
	if not page or not page:IsVisible() then return end
	local text = EnsureLabel(page)
	if not text then return end

	local recipeID = CurrentRecipeID(page)
	local cast = recipeID and CastSeconds(recipeID)
	if not cast then
		self:Clear()
		return
	end

	local perCraft = self.CraftSeconds(cast)
	local count = CountInBox(page)
	local all = CraftableCount(recipeID)
	local afkMinutes = tonumber(CP.settings.afkMinutes) or 25
	-- nothing changed since the last look: keep the text
	local signature = table.concat({ recipeID, perCraft, count, tostring(all), afkMinutes }, "|")
	if signature == self.signature then return end
	self.signature = signature

	self.parts = self.Parts(perCraft, count, all, afkMinutes, HasLongCooldown(recipeID))
	local texts = {}
	for _, part in ipairs(self.parts) do texts[#texts + 1] = part[1] end
	text:SetText(table.concat(texts, Muted("  \194\183  ")))
end

-- Runs only while a profession window is open and the option is on.
local ticker = CreateFrame("Frame")
ticker:Hide()
local elapsed = 0
ticker:SetScript("OnUpdate", function(_, delta)
	elapsed = elapsed + delta
	if elapsed < UPDATE_INTERVAL then return end
	elapsed = 0
	local ok, err = pcall(CraftTimes.Update, CraftTimes)
	if not ok then CP:Debug("craft times: %s", tostring(err)) end
end)

local windowOpen = false

-- The ticker runs while a profession window is open and the option is on; with the option off the line goes.
local function UpdateTicker()
	local on = CP.settings and CP.settings.craftTimes and true or false
	ticker:SetShown(windowOpen and on)
	if not on then CraftTimes:Clear() end
end

CP:RegisterEvent("TRADE_SKILL_SHOW", function()
	windowOpen = true
	UpdateTicker()
end)
CP:RegisterEvent("TRADE_SKILL_CLOSE", function()
	windowOpen = false
	UpdateTicker()
end)
CP:RegisterEvent("PLAYER_LOGIN", function()
	-- after a /reload with the profession window open
	local professions = _G.ProfessionsFrame
	windowOpen = professions and professions:IsShown() and true or false
	UpdateTicker()
end)
CP:On("SETTINGS_CHANGED", function()
	CraftTimes.signature = nil
	UpdateTicker()
end)
