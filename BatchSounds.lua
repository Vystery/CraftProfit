-- CraftProfit :: BatchSounds
-- Sounds for a batch of crafts (the count next to Create, or Create All): a soft one shortly before the batch
-- ends, a clear one when it is done. Only when you are probably not watching: while you are away (the game's
-- AFK flag), or when the batch is long. A single craft, or a batch that is stopped, makes no sound.
-- Option: Profession window > Sounds for batches of crafts; /cf sounds (test: play both).
--
-- How the end is known: the game's count of crafts still queued (C_TradeSkillUI.GetRemainingRecasts) and the
-- count that was asked for (C_TradeSkillUI.CraftRecipe) give the crafts left. Each cast start sets the
-- expected end again (this cast's end + crafts left x cast time), so lag between casts corrects itself.

local _, CP = ...
local BatchSounds = {}
CP.BatchSounds = BatchSounds

local WARN_SECONDS = 30        -- the soft sound this long before the batch ends
local LONG_BATCH_MINUTES = 10  -- a batch this long sounds even when you are not away

local SOFT_SOUND = SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081
local DONE_SOUND = SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959

local requested -- { recipeID, count, done }: the last batch asked for
local batch     -- { spellID, start, finish, left, warned }: the batch being crafted
local warnTimer

---------------------------------------------------------------------------
-- When to sound
---------------------------------------------------------------------------

local function Enabled()
	return CP.settings and CP.settings.batchSounds and true or false
end

-- Seconds from the batch's start to its expected end.
function BatchSounds.Duration(start, finish)
	return math.max(finish - start, 0)
end

-- Sounds are for when you are not watching: away, or a long batch.
function BatchSounds.Wanted(isAway, durationSeconds)
	if isAway then return true end
	return durationSeconds >= LONG_BATCH_MINUTES * 60
end

local function WantedNow()
	if not batch or not Enabled() then return false end
	local isAway = UnitIsAFK and UnitIsAFK("player") and true or false
	return BatchSounds.Wanted(isAway, BatchSounds.Duration(batch.start, batch.finish))
end

local function Play(sound)
	PlaySound(sound, "Master")
end

---------------------------------------------------------------------------
-- Following the batch
---------------------------------------------------------------------------

local function CancelWarning()
	if warnTimer then
		warnTimer:Cancel()
		warnTimer = nil
	end
end

-- (Re)plans the soft sound before the end; each cast start plans it again with the new expected end.
local function ScheduleWarning()
	CancelWarning()
	if not batch or batch.warned then return end
	local delay = batch.finish - WARN_SECONDS - GetTime()
	if delay <= 0 then return end
	warnTimer = C_Timer.NewTimer(delay, function()
		warnTimer = nil
		if not batch or batch.warned then return end
		batch.warned = true
		if WantedNow() then Play(SOFT_SOUND) end
	end)
end

local function EndBatch(finished)
	CancelWarning()
	if finished and WantedNow() then
		Play(DONE_SOUND)
		if FlashClientIcon then FlashClientIcon() end -- the taskbar blinks when the game is in the background
	end
	batch = nil
	requested = nil
end

-- Crafts queued after the current one: the game's count, or what is left of the batch asked for.
function BatchSounds.CraftsLeft(fromGame, request, spellID)
	local fromRequest = 0
	if request and request.recipeID == spellID then
		fromRequest = math.max(request.count - request.done - 1, 0)
	end
	return math.max(fromGame or 0, fromRequest)
end

local function RemainingRecasts()
	local tradeSkill = C_TradeSkillUI
	if not (tradeSkill and type(tradeSkill.GetRemainingRecasts) == "function") then return 0 end
	local ok, left = pcall(tradeSkill.GetRemainingRecasts)
	if ok and type(left) == "number" then return left end
	return 0
end

local function OnCraftRequested(recipeID, count)
	count = tonumber(count) or 1
	if count < 1 then count = 1 end
	requested = { recipeID = recipeID, count = count, done = 0 }
end

local function OnCastStart()
	local name, _, _, startMs, endMs, isTradeSkill, _, _, spellID = UnitCastingInfo("player")
	if not name or not isTradeSkill or not startMs or not endMs then return end
	local left = BatchSounds.CraftsLeft(RemainingRecasts(), requested, spellID)
	local castSeconds = (endMs - startMs) / 1000

	if not (batch and batch.spellID == spellID) then
		if left <= 0 then return end -- a single craft is no batch
		batch = { spellID = spellID, start = startMs / 1000 }
	end
	batch.left = left
	batch.finish = endMs / 1000 + left * castSeconds
	ScheduleWarning()
end

local function OnCastSucceeded(spellID)
	if requested and spellID == requested.recipeID then requested.done = requested.done + 1 end
	if batch and spellID == batch.spellID and batch.left <= 0 then EndBatch(true) end
end

-- The count asked for. A new post-hook on C_TradeSkillUI.CraftRecipe (hooksecurefunc, the call wrapped in
-- pcall): it runs after the game's own function, only records the recipe and the count, and calls no protected
-- function. CraftProfit hooks C_AuctionHouse.ConfirmCommoditiesPurchase and PlaceBid the same way (Scanner.lua).
if C_TradeSkillUI and type(C_TradeSkillUI.CraftRecipe) == "function" and hooksecurefunc then
	pcall(hooksecurefunc, C_TradeSkillUI, "CraftRecipe", function(recipeID, count)
		pcall(OnCraftRequested, recipeID, count)
	end)
end

local events = CreateFrame("Frame")
events:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
events:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
events:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
events:SetScript("OnEvent", function(_, event, _, _, spellID)
	local ok, err
	if event == "UNIT_SPELLCAST_START" then
		ok, err = pcall(OnCastStart)
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		ok, err = pcall(OnCastSucceeded, spellID)
	elseif batch and not UnitCastingInfo("player") then
		-- interrupted or failed with nothing cast any more: the batch was stopped, no sound
		ok, err = pcall(EndBatch, false)
	end
	if ok == false then CP:Debug("batch sounds: %s", tostring(err)) end
end)

-- /cf sounds test: both sounds, to set the volume.
function BatchSounds:Test()
	Play(SOFT_SOUND)
	C_Timer.After(1.5, function() Play(DONE_SOUND) end)
end
