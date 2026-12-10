-- CraftProfit :: CraftTime
-- How long a craft takes, and the profit per minute or per hour of crafting (the "Profit per" setting).
-- With it on, the recipe tags, "Sort by profit" and "Profitable only" use that rate instead of the profit of
-- one craft (ProfessionUI.lua, UI:ListNet). The profit panel keeps the profit of one craft and adds the rate.
--
-- The time of one craft is the recipe spell's cast time (the recipe ID is the spell ID), at least a global
-- cooldown. With "Craft reagents I can make" on, reagents priced at their own craft cost have to be crafted
-- first, so their time is added too, through every level (ore -> bar -> part -> item).
--
-- Recipes with a long cooldown (Mooncloth: days) are made when the cooldown allows, not by crafting longer, so
-- a rate says nothing about them. They, and recipes that use a reagent crafted with such a cooldown, keep the
-- profit per piece.

local _, CP = ...
local CraftTime = {}
CP.CraftTime = CraftTime

local MIN_CRAFT_SECONDS = 1.5        -- an instant craft still costs a global cooldown
local LONG_COOLDOWN_SECONDS = 3600   -- a cooldown this long makes the recipe a "cooldown recipe"
local MAX_REAGENT_DEPTH = 5          -- the same chain limit the craft cost has (Calculator.lua)

-- Seconds in each unit the "Profit per" setting offers. "craft" is the plain profit of one craft.
CraftTime.UNITS = {
	minute = { seconds = 60, suffix = "/min", name = "minute" },
	hour = { seconds = 3600, suffix = "/h", name = "hour" },
}

-- The chosen unit ({ seconds, suffix, name }), or nil while the list shows the profit per craft.
function CraftTime:Unit()
	local per = CP.settings and CP.settings.profitPer
	return self.UNITS[per]
end

---------------------------------------------------------------------------
-- Cast time
---------------------------------------------------------------------------

local castSeconds = {} -- recipeID -> seconds, for the session (cast times do not change)
local waitingForSpell = {} -- recipeID -> true: spell data asked for, the list redraws when it arrives

-- Asks the client to load a spell's data; SPELL_DATA_LOAD_RESULT says when it is there (see the end of the file).
local function RequestSpellData(recipeID)
	if waitingForSpell[recipeID] then return end
	if not (C_Spell and type(C_Spell.RequestLoadSpellData) == "function") then return end
	waitingForSpell[recipeID] = true
	pcall(C_Spell.RequestLoadSpellData, recipeID)
end

-- Cast time of the recipe's spell in seconds, nil while the client has no spell data for it yet (it is asked
-- for then, and the recipe list redraws once it arrives).
function CraftTime:CastSeconds(recipeID)
	if not recipeID then return nil end
	local cached = castSeconds[recipeID]
	if cached then return cached end
	local seconds = self:ReadCastSeconds(recipeID)
	if seconds then
		castSeconds[recipeID] = seconds
	else
		RequestSpellData(recipeID)
	end
	return seconds
end

function CraftTime:ReadCastSeconds(recipeID)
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

-- Seconds one craft takes: the cast time, but at least a global cooldown.
function CraftTime:CraftSeconds(recipeID)
	local cast = self:CastSeconds(recipeID)
	if not cast then return nil end
	return math.max(cast, MIN_CRAFT_SECONDS)
end

---------------------------------------------------------------------------
-- Cooldown recipes
---------------------------------------------------------------------------

-- The client tells a long cooldown in two ways: the spell's own cooldown, and, while the recipe is cooling
-- down, the time left. A recipe seen cooling down is remembered in the saved database (db.cooldownRecipes,
-- merged key by key when a late-loaded database is adopted, kept by /cf reset), so it still counts as a
-- cooldown recipe when it is ready again.
function CraftTime:HasLongCooldown(recipeID)
	local db = CP.db
	if not recipeID or not db then return false end
	if db.cooldownRecipes and db.cooldownRecipes[recipeID] then return true end

	if type(GetSpellBaseCooldown) == "function" then
		local ok, milliseconds = pcall(GetSpellBaseCooldown, recipeID)
		if ok and type(milliseconds) == "number" and milliseconds >= LONG_COOLDOWN_SECONDS * 1000 then
			return true
		end
	end

	local tradeSkill = C_TradeSkillUI
	if not (tradeSkill and type(tradeSkill.GetRecipeCooldown) == "function") then return false end
	local ok, left, isDayCooldown = pcall(tradeSkill.GetRecipeCooldown, recipeID)
	if ok and type(left) == "number" and (isDayCooldown or left >= LONG_COOLDOWN_SECONDS) then
		db.cooldownRecipes = db.cooldownRecipes or {}
		db.cooldownRecipes[recipeID] = true
		return true
	end
	return false
end

-- True when the recipe, or a reagent crafted for it (priced as crafted), waits for a long cooldown.
function CraftTime:LimitedByCooldown(recipeID, eco, depth)
	if self:HasLongCooldown(recipeID) then return true end
	depth = depth or 0
	if depth >= MAX_REAGENT_DEPTH then return false end
	eco = eco or CP.Calc:Get(recipeID)
	for _, reagent in ipairs(eco and eco.reagents or {}) do
		if reagent.kind == "craft" and reagent.craftRecipeID
			and self:LimitedByCooldown(reagent.craftRecipeID, nil, depth + 1) then
			return true
		end
	end
	return false
end

---------------------------------------------------------------------------
-- Time of a craft with its crafted reagents
---------------------------------------------------------------------------

-- Seconds to craft the reagents of one craft that are priced as crafted ("Craft reagents I can make").
-- nil when one of them has no known craft time, or the chain loops or runs too deep.
function CraftTime:ReagentSeconds(eco, depth, visiting)
	depth = depth or 0
	visiting = visiting or {}
	local total = 0
	for _, reagent in ipairs(eco and eco.reagents or {}) do
		local subRecipeID = reagent.kind == "craft" and reagent.craftRecipeID
		if subRecipeID then
			if depth >= MAX_REAGENT_DEPTH or visiting[subRecipeID] then return nil end

			local subEco = CP.Calc:Get(subRecipeID)
			local madePerCraft = subEco and subEco.quantity or 1
			if madePerCraft <= 0 then return nil end

			visiting[subRecipeID] = true
			local subSeconds = self:TotalSeconds(subRecipeID, subEco, depth + 1, visiting)
			visiting[subRecipeID] = nil
			if not subSeconds then return nil end

			-- 4 bolts from a recipe that makes 1 is 4 crafts of it
			local craftsNeeded = (reagent.qty or 1) / madePerCraft
			total = total + craftsNeeded * subSeconds
		end
	end
	return total
end

-- Seconds for one craft including its crafted reagents; second return: the reagents' share.
-- nil for cooldown recipes and while a cast time is unknown.
function CraftTime:TotalSeconds(recipeID, eco, depth, visiting)
	if self:HasLongCooldown(recipeID) then return nil end
	local own = self:CraftSeconds(recipeID)
	if not own then return nil end
	eco = eco or CP.Calc:Get(recipeID)
	local reagentSeconds = self:ReagentSeconds(eco, depth, visiting)
	if not reagentSeconds then return nil end
	return own + reagentSeconds, reagentSeconds
end

---------------------------------------------------------------------------
-- Profit per minute / hour
---------------------------------------------------------------------------

-- The net of one craft turned into the net per minute or hour of crafting. seconds: what one craft takes.
function CraftTime.Rate(netPerCraft, seconds, unitSeconds)
	if not netPerCraft or not seconds or seconds <= 0 then return nil end
	local craftsPerUnit = unitSeconds / seconds
	return netPerCraft * craftsPerUnit
end

-- The net the recipe list works with while "Profit per" is minute or hour. Second return: true when it is
-- the profit per piece of a cooldown recipe instead of a rate. nil while the cast time is unknown.
function CraftTime:ListNet(eco, netPerCraft)
	local unit = self:Unit()
	if not unit or not eco or not netPerCraft then return netPerCraft, false end

	if self:LimitedByCooldown(eco.recipeID, eco) then
		local pieces = math.max(eco.quantity or 1, 1)
		return netPerCraft / pieces, true
	end
	local seconds = self:TotalSeconds(eco.recipeID, eco)
	return self.Rate(netPerCraft, seconds, unit.seconds), false
end

-- "Profit per" setting: "craft", "minute" or "hour". The list and the tags redraw on SETTINGS_CHANGED.
function CraftTime:SetUnit(per)
	if per ~= "minute" and per ~= "hour" then per = "craft" end
	CP:SetSetting("profitPer", per)
end

---------------------------------------------------------------------------
-- Spell data arriving late
---------------------------------------------------------------------------
-- Until a recipe's cast time is known its rate is unknown: the tag shows a dash, Sort by profit puts it last and
-- Profitable only leaves it out. When the data arrives the list is drawn again, once for a burst of arrivals.

local REDRAW_DELAY = 0.5
local redrawQueued = false

local function Redraw()
	redrawQueued = false
	if CP.UI and CP.UI.RefreshAll then CP.UI:RefreshAll() end
end

CP:RegisterEvent("SPELL_DATA_LOAD_RESULT", function(_, spellID, success)
	if not waitingForSpell[spellID] then return end
	waitingForSpell[spellID] = nil
	if not success or not CraftTime:Unit() or redrawQueued then return end
	redrawQueued = true
	C_Timer.After(REDRAW_DELAY, Redraw)
end)
