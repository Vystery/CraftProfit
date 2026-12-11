-- CraftProfit :: ProfitList
-- "Sort by profit" and "Profitable only" without changing the default UI's recipe list.
--
-- Anything an addon writes into that list (a comparator, a re-sorted or removed entry, a refresh it starts)
-- is marked as addon-written by the game. The profession window reads the list all the time, so the mark
-- spreads to whatever it sets up next, and a protected action that later reads one of those values is
-- blocked ("CraftProfit has been blocked", e.g. using an item after the bank was opened next to the
-- profession window). So the list is only READ here:
--   * the rows Blizzard built (categories, recipes, what search and filters left) are copied into a list of
--     our own, sorted and filtered there;
--   * that list is drawn by a frame of our own in the place of Blizzard's, which stays underneath, unchanged
--     and invisible;
--   * a click asks the game to open the recipe (C_TradeSkillUI.OpenRecipe); the default UI answers the
--     game's event itself and selects it.
-- With both options off the frame is hidden and Blizzard's list is shown as it is.

local _, CP = ...
local UI = CP.UI
local List = { offset = 0, rows = {}, collapsed = {} }
UI.ProfitList = List

local ROW_H = 20
local WHEEL_ROWS = 3
local PENDING_SECONDS = 3 -- how long a clicked row stays highlighted while the game has not opened it yet
local LABEL_X = 21 -- where Blizzard's recipe names start (after the skill-up arrow)
local SKILL_ATLAS = { "Professions-Icon-Skill-High", "Professions-Icon-Skill-Medium", "Professions-Icon-Skill-Low" }

local function NodeData(node)
	if not node then return nil end
	if type(node.GetData) == "function" then return node:GetData() end
	return node.data or node
end

-- A recipe's skill-up state as the game has it now. Blizzard's list keeps the recipe info from when it was
-- built, so after a skill-up its orange recipes stayed orange in our list until the window was rebuilt. Only
-- recipes that still give skill can change colour, so only those are asked again. Blizzard's table is never
-- written to: a changed recipe gets a copy with the new skill fields.
local function Current(info)
	if not (info and info.canSkillUp and info.recipeID and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo) then return info end
	local ok, now = pcall(C_TradeSkillUI.GetRecipeInfo, info.recipeID)
	if not ok or type(now) ~= "table" then return info end
	if now.canSkillUp == info.canSkillUp and now.relativeDifficulty == info.relativeDifficulty and now.numSkillUps == info.numSkillUps then
		return info
	end
	local copy = {}
	for k, v in pairs(info) do copy[k] = v end
	copy.canSkillUp, copy.relativeDifficulty, copy.numSkillUps = now.canSkillUp, now.relativeDifficulty, now.numSkillUps
	return copy
end

local function Children(node)
	if type(node.GetNodes) == "function" then return node:GetNodes() or {} end
	return node.nodes or {}
end

-- optional widget methods: not every client (or the test harness) has all of them
local function Call(obj, method, ...)
	if obj and type(obj[method]) == "function" then return pcall(obj[method], obj, ...) end
end

function List:Active()
	local s = CP.settings
	return s and (s.sortByProfit or s.profitableOnly or s.recipeList == "flat" or s.showUnlearned) and true or false
end

-- Someone else's list in the window: a linked profession from chat, a guild member's, an NPC's. A click on our
-- list asks the game to open the recipe, and the game opens it in the player's OWN profession, so our list
-- steps aside there and the default list handles the clicks. Unknown (no API): not external.
local EXTERNAL = { "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember", "IsNPCCrafting" }

function List:External()
	local T = C_TradeSkillUI
	if not T then return false end
	for _, name in ipairs(EXTERNAL) do
		if type(T[name]) == "function" then
			local ok, yes = pcall(T[name])
			if ok and yes then return true end
		end
	end
	return false
end

---------------------------------------------------------------------------
-- A session the game closes when it is asked for a recipe
---------------------------------------------------------------------------
-- Players reported the profession window closing when they click a recipe in our list (from 2026-12-03; no
-- error, no block). Their records show the game ending the profession session from inside
-- C_TradeSkillUI.OpenRecipe: TRADE_SKILL_CLOSE arrives during the call and the default UI hides the window.
-- The recipe always belonged to the open profession, and the same click works in most sessions, of the same
-- professions too. Eight such closes were recorded by 2026-12-04. The ones that say how the session came about:
--   * opened with another spell than the first the spellbook lists for the profession: Blacksmithing opened
--     with "Blacksmithing" where the book lists "Armorsmith" first (closed 4 s after opening), Leatherworking
--     opened with "Tribal Leatherworking" (every click; in that record the game's answer to the request,
--     OPEN_RECIPE_RESPONSE, arrives right after the close: the game did act on the request, and closed the
--     window on its way);
--   * a rank of the profession learned while its window was open: opened with Alchemy 2259, the book had 3101
--     at the click two seconds after the trainer; one more at a trainer, a third with the same recipe and rank.
-- The window's own tabs open a profession with the first spell of its place in the spellbook, and sessions
-- opened that way work (also for a player with a specialisation). So the game answers OpenRecipe only in a
-- session opened with that spell as the book has it now; in any other it "opens" the profession itself,
-- which shuts the window that is open. The game does not say so anywhere an addon can read. The first half
-- was tested on the author's client on 2026-12-04 (build 71139), with CraftProfit's list out of the way:
-- OpenRecipe from a /run line, for the recipe on show, closed an Engineering window opened with "Goblin
-- Engineer" and left one opened with "Engineering" (first in the book) open.
-- 0.6.2 left such sessions to the default list and told the player which spell to open the window with. The
-- author would not have it ("We want it to work whether you open tribal or normal leatherworking. Not showing
-- you some message that you did wrong"). What his client showed the same evening (2026-12-04, build 71139):
--   * the game's answer to a request in such a session is a toggle: casting the first spell by hand with a
--     "Goblin Engineer" window open closes that window just as OpenRecipe does;
--   * OpenRecipe twice in one /run line or one macro: the window closed, the second request opened the
--     profession again, and clicks in our list after that worked ("it reopened and click works, doesnt
--     close"). The session the game opens for itself is one it answers in;
--   * the same two requests from a click in our list: the game answered both (OPEN_RECIPE_RESPONSE twice) but
--     refused to open the profession inside the second ("Interface action failed because of an AddOn"). Code
--     of an addon may not make the game cast the spell, whatever it is asked through;
--   * a macro that casts "Engineering" twice by name also closes and reopens the window, but a click in our
--     list then closed it once more. Not explained: a cast by name need not be the spell the book lists first.
-- The window can open its profession by itself, though, and that is the game's own code. Read from the
-- client's UI source:
--   * shown while no profession is open, the window's OnShow casts the first spell of the profession it had
--     last (Camelot's RecastSelectedProfession, through the profession's tab: the cast the tabs make, and
--     sessions opened by them are the ones that work);
--   * ShowUIPanel hands the showing to the game's own code also when an addon calls it ("Dispatch to secure
--     code": an attribute set on a frame of the game's, the way RegisterStateDriver and SecureHandlerExecute
--     let addon code start the game's). Outside combat only;
--   * the game's answer to the request that closed the window is not lost: the default UI keeps an answer
--     that arrives while no profession is open, and acts on it at the next list update.
-- Hence:
--   * Reopen: when the game ends the session inside a click's request, the same click shows the window again.
--     The window opens the profession with its first spell, the answer the default UI kept selects the recipe
--     that was clicked, and the session answers from then on. Nothing is said and nothing is remembered. How
--     the session was opened is not looked at before asking, except in combat: there an addon may not show a
--     window, so a click the game is known to answer by closing is not made (WillClose).
--   * Guarded: when the window is not back within REOPEN_SECONDS, the close is remembered for the character,
--     the profession and the spell the window was opened with, reported, and such sessions are left to the
--     default list from then on: one close, not one for every click. /cf sort retry forgets it.
-- 0.6.0 and 0.6.1 remembered a close for "the profession's spells the game flags as current". The game flags
-- all of them the whole time, so one close switched our list off for every later session of that
-- profession on that character, also after a single rank-up. Those entries no longer count (GUARD_EPOCH).
-- What 0.6.2 remembered was a close after which nothing was tried: those no longer count either.
local GUARD_EPOCH = 3 -- raised when what is remembered changes its meaning: older entries are dropped
local REOPEN_SECONDS = 2 -- how long the window may take to open its profession again after it was shown
local MAX_SPELLS = 6  -- a profession has one to three spells in the book; never walk further than this

-- What is read and remembered here must never cost a click: anything unexpected in it reads as "not known".
local function Safe(fn, ...)
	local ok, a, b, c, d = pcall(fn, ...)
	if ok then return a, b, c, d end
	CP:Debug("recipe list: session check failed: %s", tostring(a))
	return nil
end

-- A yes/no the game gives, or nil when it cannot be asked. The answer is tested inside the protected call:
-- a value this client will not let an addon look at fails there and counts as "cannot say".
local function Truth(fn, ...) return fn(...) and true or false end
local function Flag(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(Truth, fn, ...)
	if not ok then return nil end
	return v
end

-- The player's professions as the spellbook lists them: fn(skill line, spells) for each, the spells in the
-- book's order with their place among them (n; the window's own tab casts the one at place 1). Read only.
-- Returns false when the client cannot say.
local function EachProfession(fn)
	local book = C_SpellBook
	if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" or not (book and book.GetSpellBookItemInfo) then return false end
	local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
	local function Look(...)
		for i = 1, select("#", ...) do
			local index = select(i, ...)
			if index then
				local _, _, _, _, numSpells, offset, line, _, specIndex, specOffset = GetProfessionInfo(index)
				local spells = { specIndex = specIndex, specOffset = specOffset }
				for n = 1, math.min(tonumber(numSpells) or 0, MAX_SPELLS) do
					local slot = (tonumber(offset) or 0) + n
					local item = book.GetSpellBookItemInfo(slot, bank)
					if type(item) == "table" and item.spellID then
						local sp = { id = item.spellID, name = item.name, n = n, slot = slot, passive = item.isPassive and true or false }
						if not sp.name and C_Spell and C_Spell.GetSpellName then sp.name = C_Spell.GetSpellName(sp.id) end
						spells[#spells + 1] = sp
					end
				end
				if line then fn(line, spells) end
			end
		end
	end
	local ok, err = pcall(function() Look(GetProfessions()) end)
	if not ok then CP:Debug("recipe list: profession spells not readable: %s", tostring(err)) end
	return ok
end

-- The open profession's spells; nil when the client cannot say.
local function ProfessionSpells(baseID)
	local out
	EachProfession(function(line, spells) if line == baseID and not out then out = spells end end)
	return out
end

local function IDs(spells)
	local ids = {}
	for i, sp in ipairs(spells) do ids[i] = tostring(sp.id) end
	return table.concat(ids, ",")
end

-- Every profession's spells as the book has them now, skill line -> "9788,9785". Kept when a session opens:
-- a rank or a specialisation learned while the window is open shows as a difference at the next click.
local function SpellBook()
	local out = {}
	if not EachProfession(function(line, spells) if #spells > 0 then out[line] = IDs(spells) end end) then return nil end
	return out
end

-- For the record of a request: what the game says of each spell right now. "current" is what lights up an
-- action button, "selected" what lit up the profession book.
local function Describe(spells)
	for _, sp in ipairs(spells or {}) do
		sp.current = Flag(C_Spell and C_Spell.IsCurrentSpell, sp.id)
		sp.selected = Flag(IsSelectedSpellBookItem, sp.slot, "player")
		sp.ui = Flag(C_TradeSkillUI and C_TradeSkillUI.CanTradeSkillShowCraftingUI, sp.id)
	end
	return spells
end

local function SpellsText(spells)
	if not spells then return "not readable" end
	local parts = {}
	for _, sp in ipairs(spells) do
		local flags = {}
		if sp.current then flags[#flags + 1] = "current" end
		if sp.selected then flags[#flags + 1] = "selected" end
		if sp.passive then flags[#flags + 1] = "passive" end
		if sp.ui == false then flags[#flags + 1] = "no crafting UI" end
		parts[#parts + 1] = string.format("%s %s%s", tostring(sp.id), tostring(sp.name or "?"), #flags > 0 and (" [" .. table.concat(flags, ", ") .. "]") or "")
	end
	return string.format("%s (specialisation index %s, offset %s)", #parts > 0 and table.concat(parts, "; ") or "none in the spellbook",
		tostring(spells.specIndex), tostring(spells.specOffset))
end

-- The open session:
--   spells   the profession's spells as the spellbook lists them now (ids: the same as one text)
--   changed  they are not the ones the profession had when the session opened
--   first    the spell at the first place, when it is one that opens the window (what the window's tab casts)
--   opener   the spell the player cast to open the session, when it is one of them that opens the window
--   seen     the session's opening was seen: only then is anything known of how it came about
--   how      the opener's ID for the key of what is remembered, "?" when no such cast was seen (the window's
--            own tab or key opened the session, a link did, or the spells cannot be read)
function List:Session()
	local T = C_TradeSkillUI
	if not (T and T.GetBaseProfessionInfo) then return nil end
	local ok, base = pcall(T.GetBaseProfessionInfo)
	if not (ok and type(base) == "table" and base.professionID and base.professionID ~= 0) then return nil end
	-- What is on record of how a session came about is this session's only once its own event has been seen
	-- (Blocked.lua keeps sessionAt from then until the session closes): before that it is the last session's.
	local B = CP.Blocked
	local s = { base = base.professionID, name = base.professionName, spells = ProfessionSpells(base.professionID), how = "?",
		seen = B ~= nil and B.sessionAt ~= nil }
	if not s.spells then return s end
	if #s.spells == 0 then return s end -- the book has nothing for it right now: reads as "not known"
	s.ids = IDs(s.spells)
	local was = self.opened and self.opened[s.base]
	s.changed = was ~= nil and was ~= s.ids
	-- a profession's place in the book also holds spells that open nothing (Disenchant, Find Minerals): the
	-- same question the window's own tab asks of the first one
	local function Opens(sp) return Flag(T.CanTradeSkillShowCraftingUI, sp.id) == true end
	local first = s.spells[1]
	if first and first.n == 1 and Opens(first) then s.first = first end
	local cast = s.seen and B.openerID
	if cast then
		for _, sp in ipairs(s.spells) do
			if sp.id == cast and Opens(sp) then s.opener = sp end
		end
	end
	if s.opener then s.how = tostring(s.opener.id) end
	return s
end

-- The session as one line for the record of a request (Blocked.lua).
function List:Detail(session, recipeID, childBefore)
	local T = C_TradeSkillUI or {}
	local function Value(fn)
		if type(fn) ~= "function" then return "?" end
		local ok, v = pcall(fn)
		return ok and tostring(v) or "?"
	end
	local parts = {}
	parts[#parts + 1] = session and string.format("profession %s %s", tostring(session.base), tostring(session.name or "?")) or "profession not readable"
	local child = Value(T.GetProfessionChildSkillLineID)
	if childBefore ~= nil and tostring(childBefore) ~= child then
		parts[#parts + 1] = string.format("child line %s -> %s", tostring(childBefore), child)
	else
		parts[#parts + 1] = "child line " .. child
	end
	if recipeID and T.GetTradeSkillLineForRecipe then
		local ok, line, _, parent = pcall(T.GetTradeSkillLineForRecipe, recipeID)
		if ok then parts[#parts + 1] = string.format("recipe on line %s of %s", tostring(line), tostring(parent)) end
	end
	parts[#parts + 1] = "ready " .. Value(T.IsTradeSkillReady)
	parts[#parts + 1] = "spells: " .. SpellsText(Describe(session and session.spells))
	return table.concat(parts, " | ")
end

local function GuardKey(session)
	return string.format("%s|%s|%s", CP:GetCharKey(), tostring(session.base), tostring(session.how or "?"))
end

-- The remembered close for the open session, when there is one. Also returns its key and the session.
function List:Guarded(session)
	local store = CP.db and CP.db.listGuard
	if type(store) ~= "table" then return nil end
	if self.guardStore ~= store then
		-- once for each saved table: what an older version remembered meant something else and no longer counts
		self.guardStore = store
		for key, g in pairs(store) do
			if type(g) ~= "table" or g.epoch ~= GUARD_EPOCH then store[key] = nil end
		end
	end
	if next(store) == nil then return nil end
	session = session or self:Session()
	if not session then return nil end
	local key = GuardKey(session)
	local g = store[key]
	if type(g) ~= "table" then return nil end
	if g.ids and session.ids and g.ids ~= session.ids then
		-- remembered for other spells than the profession has now (a rank or a specialisation since)
		store[key] = nil
		return nil
	end
	return g, key, session
end

-- Whether the open session is left to the default list, and why. There is one reason:
--   "guard"    the game closed a session like this one inside a request and the window did not come back
--              (remembered)
-- Returns the reason, the session, the remembered close and its key.
function List:Aside(session)
	session = session or self:Session()
	if not session then return nil end
	local g, key = self:Guarded(session)
	if g then return "guard", session, g, key end
	return nil
end

-- Where our list steps aside the window looks like the default UI, with nothing in it to say why (the author's
-- own first sight of it: "it's like the default UI opened but not our UI"). So the player is told twice:
--   * on screen, in the game's message area: one short line with what to do, each time such a window opens
--     and each time a list option is changed in it (List.asideShown is emptied for that);
--   * in chat, the whole reason: once per login for each kind of session.
-- "CraftProfit's recipe list" is everything this file draws: sorted by profit, profitable only, one list,
-- unlearned recipes. None of it shows in such a window, so "not sorted" would be only a part of it.
local function OnScreen(text)
	local area = UIErrorsFrame
	-- the frame's own AddMessage (the widget's): nothing of the game's Lua is written
	if area and type(area.AddMessage) == "function" then pcall(area.AddMessage, area, text, 1, 0.82, 0) end
end

function List:AsideNotice(why, session, g, key)
	local said = key
	if not said then return end
	-- nothing is said about a session before its opening was seen: what is known then is the last session's.
	-- The list is drawn again once the session is there.
	if not session.seen then return end
	local name = tostring(session.name or (g and g.profession) or "this profession")

	local shown = said .. "|" .. tostring(self.openCount or 0)
	if self.asideShown ~= shown then
		self.asideShown = shown
		OnScreen("CraftProfit's recipe list is off here: the game closed this window on a click. /cf sort retry tries it again.")
	end

	self.guardSaid = self.guardSaid or {}
	if self.guardSaid[said] then return end
	self.guardSaid[said] = true
	local when = type(g.t) == "number" and (date or (os and os.date))
	CP:Print("%s: the game's own recipe list is shown on this character%s, because the game closed the window when a recipe was clicked in CraftProfit's list%s. |cffffffff/cf sort retry|r turns CraftProfit's list on again.",
		name, g.spell and (" when the window is opened with the spell " .. tostring(g.spell)) or "", when and (" on " .. when("%Y-%m-%d", g.t)) or "")
end

-- The game ended the session inside a request (see Ask) and the window did not come back (see Reopen):
-- remember the session, report the close and tell the player. rec: the record the hide made (Blocked.lua).
function List:ClosedInside(recipeID, session, what, rec)
	rec = rec or (CP.Blocked and CP.Blocked.closing)
	local reported = CP.Blocked and CP.Blocked.ReportClose and CP.Blocked:ReportClose(rec) or false
	local name = session and session.name or "profession"
	local opener = session and session.opener and (session.opener.name or tostring(session.opener.id)) or nil
	if session and CP.db then
		local key = GuardKey(session)
		CP.db.listGuard = CP.db.listGuard or {}
		CP.db.listGuard[key] = { t = time(), recipe = recipeID, what = what, version = CP.version, epoch = GUARD_EPOCH,
			profession = session.name, spell = opener, ids = session.ids }
		self.guardSaid = self.guardSaid or {}
		self.guardSaid[key] = true
	end
	CP:Print("the game closed the %s window when CraftProfit asked it to show the recipe you clicked, and it did not open again. So that it cannot happen again, CraftProfit leaves the recipe list to the game on this character%s: the game's own list, where clicks work as usual. %s |cffffffff/cf sort retry|r brings CraftProfit's list back.",
		tostring(name), opener and (" when the window is opened with the spell " .. opener) or "",
		reported and "A report goes to the author (|cffffffff/cf report|r turns that off)."
			or "Please type |cffffffff/cf blocked|r and send what it shows to the author.")
end

-- The other half of the question. The same character and profession opened another way, and there the game
-- does open the recipe: next to the close remembered for it, that says what the close depends on. It goes to
-- the author once, and the player learns which way of opening the window keeps our list.
function List:Sibling(session)
	local store = CP.db and CP.db.listGuard
	if not (session and type(store) == "table") then return nil end
	local prefix, own = string.format("%s|%s|", CP:GetCharKey(), tostring(session.base)), GuardKey(session)
	for key, g in pairs(store) do
		if type(key) == "string" and key ~= own and key:sub(1, #prefix) == prefix and type(g) == "table"
			and g.epoch == GUARD_EPOCH and not g.worksWith and (not g.ids or not session.ids or g.ids == session.ids) then
			return g
		end
	end
	return nil
end

function List:Worked(w)
	local g, session = w.guard, w.session
	local opener = session.opener and (session.opener.name or tostring(session.opener.id)) or nil
	g.worksWith = session.how ~= "?" and session.how or "no cast seen"
	local name = tostring(session.name or g.profession or "this profession")
	local queued = CP.Blocked and CP.Blocked.SendNote and CP.Blocked:SendNote(string.format(
		"recipe %s opened where the game closed the window before (then: recipe %s, opened with %s)",
		tostring(w.recipeID), tostring(g.recipe), tostring(g.spell or "no cast seen")), w.detail)
	local how = (opener and g.spell) and string.format(" when its window is opened with the spell %s (the game closed one opened with %s)", opener, g.spell)
		or " in this window (the game closed one opened another way)"
	CP:Print("CraftProfit's recipe list works for %s%s.%s", name, how,
		queued and " A note about that goes to the author: it helps find why the game closed the window." or "")
end

-- /cf sort retry: forget the closes remembered for this character, so its windows show our list again. Returns how
-- many were forgotten, and why the open window is left to the default list all the same when it is (the
-- reason is said again on the way: AsideNotice).
function List:Retry()
	local store = CP.db and CP.db.listGuard
	local prefix, n = CP:GetCharKey() .. "|", 0
	if type(store) == "table" then
		for key, g in pairs(store) do
			if type(key) == "string" and key:sub(1, #prefix) == prefix then
				store[key] = nil
				-- what an older version remembered is gone with this version anyway: not something to retry
				if type(g) == "table" and g.epoch == GUARD_EPOCH then n = n + 1 end
			end
		end
		if next(store) == nil then CP.db.listGuard = nil end
	end
	self.guardSaid, self.asideShown = nil, nil
	if self.frame then self:Refresh() end
	return n, self.aside
end

-- The spellbook as it is when a session opens (Session: "changed"). Every TRADE_SKILL_SHOW is a session of
-- its own, also one that follows another with no close between them.
CP:RegisterEvent("TRADE_SKILL_SHOW", function()
	List.opened = Safe(SpellBook)
	List.openCount = (List.openCount or 0) + 1
	List.reopen = nil -- the window is back after a close inside a click (Reopen)
end)
CP:RegisterEvent("TRADE_SKILL_CLOSE", function() List.opened = nil end)
-- The cast that opened the session can arrive just after the list was first drawn (Blocked.lua): a list of
-- ours that is on screen then steps aside at once, not at the first click.
CP:On("SESSION_OPENER", function() if List.frame and List.frame:IsShown() then List:Refresh() end end)

-- A request to the game, made from a click. `asking` is set for the length of the call, so a
-- TRADE_SKILL_CLOSE that arrives meanwhile is known to come from inside it. Returns false when the game
-- ended the session during the call (and did not open one again).
function List:Ask(what, fn, ...)
	self.asking, self.closedInside = what, nil
	pcall(fn, ...)
	self.asking = nil
	local closed = self.closedInside
	self.closedInside = nil
	return not closed
end
CP:RegisterEvent("TRADE_SKILL_CLOSE", function() if List.asking then List.closedInside = true end end)
CP:RegisterEvent("TRADE_SKILL_SHOW", function() if List.asking then List.closedInside = nil end end)

local function InCombat() return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false end

-- A session the game is known to answer a request in by closing the window (the top of this section): opened
-- with another spell than the first the book lists for the profession, or the book has other spells for it
-- than when the session opened. Only asked in combat, where the window cannot be shown again (Select).
function List:WillClose(session)
	if not session then return false end
	if session.changed then return true end
	return session.opener ~= nil and session.first ~= nil and session.opener.id ~= session.first.id
end

-- Why the window cannot be asked to bring its profession back, nil when it can:
--   "combat"   an addon may not show a window in combat
--   "window"   the window is not there, is still on screen (showing it would do nothing), or the profession it
--              would open is not the one that was open (the default UI remembers that one as the selected
--              tab's, and only when the profession has a tab: read here, never written)
local function CannotReopen(frame, session)
	if type(ShowUIPanel) ~= "function" or type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return "window" end
	if InCombat() then return "combat" end
	if frame:IsShown() then return "window" end
	local line = frame.selectedSkillLine
	if not line or (session and session.base and line ~= session.base) then return "window" end
	return nil
end

-- The session is back inside the click that closed it. The default UI selects the recipe from the game's
-- answer to that click's request, which it kept while no profession was open. Should it not hold that answer
-- (and the form does not show the recipe either), the recipe is asked for once more: the session that is open
-- now is one the window opened itself. Returns false when the game closed that one too.
function List:Reselect(recipeID, session, rec, detail)
	local T = C_TradeSkillUI
	local frame = ProfessionsFrame
	local kept = type(frame) == "table" and frame.openRecipeResponse or nil
	if (type(kept) == "table" and kept.recipeID == recipeID) or self:SelectedRecipe() == recipeID then return true end
	CP:Debug("recipe list: the window is back without the game's answer for recipe %s, asking again", tostring(recipeID))
	if CP.Blocked then CP.Blocked:Request("open recipe " .. tostring(recipeID) .. " in the window that is back", detail) end
	if self:Ask("open recipe", T.OpenRecipe, recipeID) then return true end
	-- remembered for the session as the player opened it: that is the kind that cannot be made to work
	Safe(self.ClosedInside, self, recipeID, session, "open recipe", rec)
	return false
end

-- The game ended the session inside the click's request. The same click shows the window again: with no
-- profession open, the window's own code casts the first spell of the profession it had, and the session that
-- opens is one the game answers in (the top of this section). ShowUIPanel is the one thing asked for; the
-- cast, the opening and the selecting of the recipe are the default UI's. Nothing is said.
-- Returns whether the click still counts as a selection. When the window cannot be shown, or is not back with
-- its profession after REOPEN_SECONDS, the close is remembered and reported (ClosedInside); in combat it is
-- only said. The timer asks nothing of the game: it puts away a window that came back empty.
function List:Reopen(recipeID, session, rec, detail)
	local frame = ProfessionsFrame
	local why = CannotReopen(frame, session)
	if why == "combat" then
		OnScreen("CraftProfit: the game closed this window on that click, and in combat an addon may not open it again.")
		return false
	elseif why then
		CP:Debug("recipe list: the game closed the window on recipe %s and it cannot be shown again", tostring(recipeID))
		Safe(self.ClosedInside, self, recipeID, session, "open recipe", rec)
		return false
	end
	local try = { recipeID = recipeID }
	self.reopen = try
	CP:Debug("recipe list: the game closed the window on recipe %s, showing it again", tostring(recipeID))
	if CP.Blocked then CP.Blocked:Request("show the window again for recipe " .. tostring(recipeID), detail) end
	pcall(ShowUIPanel, frame)
	if self.reopen ~= try then return self:Reselect(recipeID, session, rec, detail) end -- back inside the call
	local function Check()
		if self.reopen ~= try then return end -- back meanwhile: the default UI selects the recipe
		self.reopen = nil
		-- on screen with no profession in it: put away again, as the game's close left it
		local empty = Safe(function() return frame:IsShown() and not (frame.BookPage and frame.BookPage:IsShown()) and not self:Session() end)
		if empty and not InCombat() and type(HideUIPanel) == "function" then pcall(HideUIPanel, frame) end
		Safe(self.ClosedInside, self, recipeID, session, "open recipe", rec)
	end
	if C_Timer and C_Timer.After then C_Timer.After(REOPEN_SECONDS, Check) else Check() end
	return true
end

---------------------------------------------------------------------------
-- Model: Blizzard's tree -> our rows (read only)
---------------------------------------------------------------------------

local function CategoryKey(data)
	local info = data.categoryInfo
	return info.categoryID or info.name or "?"
end

-- Collapsed the way the player left it here; until they touch a header, the way Blizzard has it.
function List:IsCollapsed(node, data)
	local own = self.collapsed[CategoryKey(data)]
	if own ~= nil then return own end
	if type(node.IsCollapsed) == "function" then
		local ok, c = pcall(node.IsCollapsed, node)
		return ok and c and true or false
	end
	return node.collapsed and true or false
end

-- Items for everything under `node`, as a tree: categories hold their own items. Returns the items, the
-- number of recipes shown below the node and whether Blizzard's list holds any recipe there at all (a header
-- Blizzard keeps without recipes is not ours to drop). Every item keeps the data table of the node it was
-- read from (`data`), which is only ever read.
local FAVORITES = -1 -- Blizzard's category ID for Favorites

-- A recipe favorited while the window was open, as a Favorites row (a copy; Blizzard's info is never written).
local function FavoriteInfo(recipeID)
	if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo) then return nil end
	local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeID)
	if not ok or type(info) ~= "table" or not info.recipeID then return nil end
	local copy = {}
	for k, v in pairs(info) do copy[k] = v end
	copy.favorite, copy.favoritesInstance = true, true
	return copy
end

function List:Emit(node, depth)
	local sort, only = CP.settings.sortByProfit, CP.settings.profitableOnly
	local items, recipes, had = {}, {}, false
	local learned, seen = self.learned, {}
	local favorite, listed = self.favorite, self.listed or {}
	local nodeData = NodeData(node)
	local nodeCat = nodeData and nodeData.categoryInfo
	local categoryID = nodeCat and nodeCat.categoryID
	local isFavorites = categoryID == FAVORITES
	local function Add(info, d)
		had = true
		local net = UI:GetNet(info.recipeID)
		if net ~= nil then self.priced = (self.priced or 0) + 1 end
		-- profitable only: a loss, break-even or unknown result is not shown as profitable
		if not (only and (net == nil or net <= 0)) then
			recipes[#recipes + 1] = { kind = "recipe", recipeID = info.recipeID, info = info, net = net,
				data = d, depth = depth, index = #recipes + 1 }
		end
	end
	for _, child in ipairs(Children(node)) do
		local d = NodeData(child)
		if d and d.recipeInfo and d.recipeInfo.recipeID and not d.categoryInfo then
			local info = Current(d.recipeInfo)
			local id = info.recipeID
			seen[id] = true
			if isFavorites and favorite and favorite[id] == false then
				-- unfavorited since Blizzard built its list
				had = true
			elseif info.learned == false and learned and learned[id] and self.learnedCats and self.learnedCats[categoryID] then
				-- learned since Blizzard built its list: it moves up into the same category among the learned ones
				had = true
			else
				if info.learned == false and learned and learned[id] then
					-- learned, and no learned category to move it to: it stays here, shown as learned
					local copy = {}
					for k, v in pairs(info) do copy[k] = v end
					copy.learned = true
					info = copy
				end
				Add(info, d)
			end
		end
	end
	-- Changes since Blizzard built its list, which it does not build again until the next list update or a
	-- recipe being opened: recipes learned with the window open go into their category, new favorites into
	-- Favorites.
	local new = {}
	if categoryID and learned and not isFavorites and not (nodeCat and nodeCat.unlearned) then
		for id, info in pairs(learned) do
			if info.categoryID == categoryID and not seen[id] and listed[id] ~= true then new[#new + 1] = info end
		end
	end
	if isFavorites and favorite then
		for id, on in pairs(favorite) do
			if on and not seen[id] then
				local info = self.favInfo and self.favInfo[id]
				if info then new[#new + 1] = info end
			end
		end
	end
	table.sort(new, function(a, b) return tostring(a.name) < tostring(b.name) end)
	for _, info in ipairs(new) do Add(info, {}) end
	local pending = #new > 0
	if sort then
		-- highest net first; recipes without one keep Blizzard's order after them
		table.sort(recipes, function(a, b)
			if a.net ~= b.net then
				if a.net == nil then return false end
				if b.net == nil then return true end
				return a.net > b.net
			end
			return a.index < b.index
		end)
	end

	local shown, placed = #recipes, false
	for _, child in ipairs(Children(node)) do
		local d = NodeData(child)
		if d and d.categoryInfo then
			local sub, n, subHad = self:Emit(child, depth + 1)
			had = had or subHad
			shown = shown + n
			-- a category emptied (by the filter, or by recipes moving out of it) goes with its recipes
			if not (n == 0 and subHad) then
				items[#items + 1] = { kind = "category", name = d.categoryInfo.name, unlearned = d.categoryInfo.unlearned and true or false,
					key = CategoryKey(d), collapsed = self:IsCollapsed(child, d), data = d, depth = depth, children = sub }
			end
		elseif d and d.isDivider then
			items[#items + 1] = { kind = "divider", data = d, depth = depth }
		elseif d and (d.topPadding or d.bottomPadding) then
			items[#items + 1] = { kind = "pad", data = d, depth = depth }
		elseif d and d.recipeInfo and d.recipeInfo.recipeID and not placed then
			-- the category's recipes go where its first recipe stood
			placed = true
			for _, r in ipairs(recipes) do items[#items + 1] = r end
		end
	end
	if pending and not placed then
		-- a category that listed no recipe of its own before: the new ones go first, after its padding
		local at = 1
		while items[at] and items[at].kind == "pad" do at = at + 1 end
		for i, r in ipairs(recipes) do table.insert(items, at + i - 1, r) end
	end
	if depth == 0 and not nodeCat and favorite and not self.hasFavorites then
		-- the first favorite: Blizzard's list has no Favorites header yet, so ours gets one on top
		local favRoot = { categoryInfo = { name = PROFESSIONS_CATEGORY_FAVORITE or "Favorites", categoryID = FAVORITES, uiOrder = 0 } }
		local sub, n = self:Emit({ data = favRoot, children = {} }, depth + 1)
		if n > 0 then
			local at = 1
			while items[at] and items[at].kind == "pad" do at = at + 1 end
			table.insert(items, at, { kind = "category", name = favRoot.categoryInfo.name, unlearned = false,
				key = FAVORITES, collapsed = self.collapsed[FAVORITES] and true or false, data = favRoot, depth = depth, children = sub })
			shown = shown + n
		end
	end
	return items, shown, had
end

local function AnyUnlearned(items, from)
	for j = from, #items do
		if items[j].kind == "category" and items[j].unlearned then return true end
	end
	return false
end

---------------------------------------------------------------------------
-- Unlearned recipes (Options: Show unlearned recipes)
---------------------------------------------------------------------------
-- The default list hides them (its "show unlearned" filter is off on Forever), but the client lists every recipe
-- of the open profession in GetAllRecipeIDs, learned or not, with name and category (/cf unlearned, 2026-12-04:
-- Tailoring 471, of them 139 learned). They are added to our list below the divider, in their categories (shown
-- as unlearned, collapsed at first), the way the default list shows its unlearned section. Left out: test and
-- retired spells, and a second spell of a recipe already learned (same name, or same item from the same
-- reagents: an unlearned "Faction Banner" stood next to the learned one). Asking the game to open one does not
-- open it (the recipe details stay on the recipe before), so a click shows CraftProfit's own page
-- (Unlearned.lua). Their schematics stay out of the saved schematic cache.
local EXCLUDED_NAMES = { "%[DNT%]", "^Test ", "^TEST ", "DEPRECATED", "Deprecated", "UNUSED", "%(OLD%)", "^OLD ", "^QA " }

local function ExcludedName(name)
	for _, pattern in ipairs(EXCLUDED_NAMES) do
		if name:find(pattern) then return true end
	end
	return false
end

-- what a recipe makes from what: the same text means the same craft
local function CraftSignature(recipeID)
	local read = CP.Calc and CP.Calc.ReadSchematic
	local sch = read and read(recipeID)
	if type(sch) ~= "table" then return nil end
	local basic = (Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic) or 0
	local parts = {}
	for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
		if slot.reagentType == basic and slot.required ~= false then
			local first = slot.reagents and slot.reagents[1]
			parts[#parts + 1] = tostring(first and first.itemID) .. "x" .. tostring(slot.quantityRequired or 1)
		end
	end
	table.sort(parts)
	local out = (type(sch.outputItemID) == "number" and sch.outputItemID > 0) and sch.outputItemID or 0
	if out == 0 and #parts == 0 then return nil end
	return out .. ":" .. table.concat(parts, ",")
end

-- The unlearned recipes of the open profession worth listing (copies of the game's recipe info), read once per
-- profession and session.
function List:Unlearned()
	local T = C_TradeSkillUI
	if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo and T.GetBaseProfessionInfo) then return {} end
	local ok, base = pcall(T.GetBaseProfessionInfo)
	local key = ok and type(base) == "table" and base.professionID or nil
	if not key or key == 0 then return {} end
	local c = self.unlearnedCache
	if c and c.key == key then return c.list end
	-- While the window goes from one profession to another the game already names the new one and still lists
	-- the old one's recipes: read then, Tailoring's unlearned recipes were kept as Engineering's and the other
	-- way round. So nothing is read while the list is being rebuilt, every recipe is asked which profession it
	-- belongs to, and a reading that held another profession's recipes is not kept.
	if T.IsDataSourceChanging and T.IsDataSourceChanging() then return {} end
	local ok2, ids = pcall(T.GetAllRecipeIDs)
	if not ok2 or type(ids) ~= "table" then return {} end
	local function Foreign(id)
		if not T.GetTradeSkillLineForRecipe then return false end
		local okl, line, _, parent = pcall(T.GetTradeSkillLineForRecipe, id)
		if not (okl and line) then return false end -- the game cannot say: as before
		return line ~= key and parent ~= key
	end
	local learnedNames, learnedSigs, pending = {}, {}, {}
	local noCache = CP.Calc and CP.Calc.noCache
	local foreign = false
	for _, id in ipairs(ids) do
		local ok3, info = pcall(T.GetRecipeInfo, id)
		if Foreign(id) then
			foreign = true
		elseif ok3 and type(info) == "table" and type(info.name) == "string" then
			if info.learned then
				learnedNames[info.name:lower()] = true
				local sig = CraftSignature(id)
				if sig then learnedSigs[sig] = true end
			elseif info.name ~= "" and not ExcludedName(info.name) then
				pending[#pending + 1] = info
			end
		end
	end
	local list, set, seenNames = {}, {}, {}
	for _, info in ipairs(pending) do
		local id, lname = info.recipeID, info.name:lower()
		if noCache then noCache[id] = true end
		if not learnedNames[lname] and not seenNames[lname] then
			local sig = CraftSignature(id)
			if sig and not learnedSigs[sig] then
				seenNames[lname] = true
				local copy = {}
				for k, v in pairs(info) do copy[k] = v end
				copy.learned, copy.cpUnlearned = false, true
				list[#list + 1] = copy
				set[id] = copy
			end
		end
	end
	self.unlearnedSet = set
	if foreign then
		self.unlearnedCache = nil -- read again at the next draw
		return list
	end
	self.unlearnedCache = { key = key, list = list }
	return list
end

local function UnlearnedCategory(categoryID)
	local T = C_TradeSkillUI
	if categoryID and T and T.GetCategoryInfo then
		local ok, info = pcall(T.GetCategoryInfo, categoryID)
		if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then
			local copy = {}
			for k, v in pairs(info) do copy[k] = v end
			copy.unlearned = true
			return copy
		end
	end
	return { name = OTHER or "Other", categoryID = categoryID, uiOrder = 0, unlearned = true }
end

-- The unlearned recipes that pass what the list shows now (search text, Profitable only, the default list's
-- "can craft" filters), in their categories after the divider.
function List:AddUnlearned(items)
	local T = C_TradeSkillUI
	for _, name in ipairs({ "GetOnlyShowMakeableRecipes", "GetOnlyShowSkillUpRecipes", "GetOnlyShowFirstCraftRecipes" }) do
		if T and type(T[name]) == "function" then
			local ok, on = pcall(T[name])
			if ok and on then return items end -- nothing unlearned can be crafted or give skill
		end
	end
	local search = (self.search or ""):lower()
	local only, sort = CP.settings.profitableOnly, CP.settings.sortByProfit
	local listed, learned = self.listed or {}, self.learned or {}
	local cats, order = {}, {}
	for _, info in ipairs(self:Unlearned()) do
		local id = info.recipeID
		if listed[id] == nil and not learned[id] and (search == "" or tostring(info.name):lower():find(search, 1, true)) then
			local net = UI:GetNet(id)
			if net ~= nil then self.priced = (self.priced or 0) + 1 end
			if not (only and (net == nil or net <= 0)) then
				local catID = info.categoryID or 0
				local c = cats[catID]
				if not c then
					c = { info = UnlearnedCategory(info.categoryID), recipes = {} }
					cats[catID] = c
					order[#order + 1] = catID
				end
				c.recipes[#c.recipes + 1] = { kind = "recipe", recipeID = id, info = info, net = net, data = {}, depth = 1 }
			end
		end
	end
	if #order == 0 then return items end
	table.sort(order, function(a, b) return tostring(cats[a].info.name) < tostring(cats[b].info.name) end)
	local hasDivider = false
	for _, it in ipairs(items) do if it.kind == "divider" then hasDivider = true end end
	if not hasDivider then items[#items + 1] = { kind = "divider", data = { isDivider = true, dividerHeight = 10 }, depth = 0 } end
	for _, catID in ipairs(order) do
		local c = cats[catID]
		table.sort(c.recipes, function(a, b)
			if sort and a.net ~= b.net then
				if a.net == nil then return false end
				if b.net == nil then return true end
				return a.net > b.net
			end
			return tostring(a.info.name) < tostring(b.info.name)
		end)
		local children = { { kind = "pad", data = { topPadding = true, order = -1 }, depth = 1 } }
		for _, r in ipairs(c.recipes) do children[#children + 1] = r end
		children[#children + 1] = { kind = "pad", data = { bottomPadding = true, order = 1 }, depth = 1 }
		local key = "cpUnlearned" .. tostring(catID)
		local collapsed = self.collapsed[key]
		if collapsed == nil then collapsed = true end -- like the default list's unlearned section
		items[#items + 1] = { kind = "category", name = c.info.name, unlearned = true, key = key, collapsed = collapsed,
			data = { categoryInfo = c.info }, depth = 0, children = children }
	end
	return items
end

-- An unlearned recipe of ours: the click shows CraftProfit's page for it instead of asking the game.
function List:IsUnlearned(recipeID)
	return recipeID ~= nil and self.unlearnedSet ~= nil and self.unlearnedSet[recipeID] ~= nil
		and not (self.learned and self.learned[recipeID]) and true or false
end

function List:ShowUnlearned(recipeID)
	self.unlearnedShown = recipeID
	if CP.Unlearned then CP.Unlearned:ShowPanel(recipeID) end
	self:Draw()
end

function List:HideUnlearned()
	if not self.unlearnedShown then return end
	self.unlearnedShown = nil
	if CP.Unlearned then CP.Unlearned:HidePanel() end
	if self.frame and self.frame:IsShown() then self:Draw() end
end

-- "One list" (Options: Recipe list): the categories' recipes in one list under one header, Favorites kept on
-- top as Blizzard has them. Recipes not learned yet go below the divider under a header of their own, so they
-- do not mix with the ones that can be crafted. A recipe is listed once (Blizzard can list it in two categories).
-- Sorted by name, or by profit with "Sort by profit" on (unpriced ones by name after the priced).
local ALL, UNLEARNED = -2, -3 -- our own header IDs, like FAVORITES not a real category

local function Synthetic(name, id, unlearned, recipes, collapsed)
	local children = { { kind = "pad", data = { topPadding = true, order = -1 }, depth = 1 } }
	for _, r in ipairs(recipes) do children[#children + 1] = r end
	children[#children + 1] = { kind = "pad", data = { bottomPadding = true, order = 1 }, depth = 1 }
	local data = { categoryInfo = { name = name, categoryID = id, uiOrder = 0, unlearned = unlearned or nil } }
	return { kind = "category", name = name, unlearned = unlearned, key = id, collapsed = collapsed and true or false,
		data = data, depth = 0, children = children }
end

function List:OneList(items)
	local sort = CP.settings.sortByProfit
	local out, learned, unlearned, seen, divider = {}, {}, {}, {}, nil
	local unlearnedOpen = false -- Blizzard's unlearned categories start collapsed; ours follows while all are
	local function Walk(list, inUnlearned)
		for _, it in ipairs(list) do
			if it.kind == "category" then
				Walk(it.children, inUnlearned or it.unlearned)
			elseif it.kind == "recipe" and not seen[it.recipeID] then
				seen[it.recipeID] = true
				it.depth = 1
				local bucket = (it.info.learned == false or (inUnlearned and it.info.learned ~= true)) and unlearned or learned
				bucket[#bucket + 1] = it
			elseif it.kind == "divider" then
				divider = divider or it
			end
		end
	end
	for _, it in ipairs(items) do
		if it.kind == "category" and it.key == FAVORITES then
			out[#out + 1] = it
		elseif it.kind == "category" then
			if it.unlearned and not it.collapsed then unlearnedOpen = true end
			Walk({ it }, false)
		elseif it.kind == "recipe" then
			Walk({ it }, false)
		elseif it.kind == "divider" then
			divider = divider or it
		end
	end
	local function Order(a, b)
		if sort and a.net ~= b.net then
			if a.net == nil then return false end
			if b.net == nil then return true end
			return a.net > b.net
		end
		local an, bn = tostring(a.info.name or ""), tostring(b.info.name or "")
		if an ~= bn then return an < bn end
		return a.recipeID < b.recipeID
	end
	table.sort(learned, Order)
	table.sort(unlearned, Order)
	if #learned > 0 then
		out[#out + 1] = Synthetic("All recipes", ALL, false, learned, self.collapsed[ALL])
	end
	if #unlearned > 0 then
		-- no divider: its "Unlearned" label would only repeat the header
		out[#out + 1] = Synthetic("Unlearned", UNLEARNED, true, unlearned, self.collapsed[UNLEARNED] == nil and not unlearnedOpen or self.collapsed[UNLEARNED])
	end
	return out
end

-- The tree of what our list shows, read from Blizzard's list.
function List:BuildTree(dataProvider)
	if not dataProvider or type(dataProvider.GetRootNode) ~= "function" then return {} end
	local ok, root = pcall(dataProvider.GetRootNode, dataProvider)
	if not ok or not root then return {} end
	-- what Blizzard's list holds as it is: each recipe's learned state, the learned categories, a Favorites header
	local listed, learnedCats, hasFavorites = {}, {}, false
	local function Survey(node)
		for _, child in ipairs(Children(node)) do
			local d = NodeData(child)
			if d and d.categoryInfo then
				if d.categoryInfo.categoryID == FAVORITES then
					hasFavorites = true
				elseif not d.categoryInfo.unlearned and d.categoryInfo.categoryID then
					learnedCats[d.categoryInfo.categoryID] = true
				end
				Survey(child)
			elseif d and d.recipeInfo and d.recipeInfo.recipeID and not d.recipeInfo.favoritesInstance then
				local id = d.recipeInfo.recipeID
				listed[id] = listed[id] or (d.recipeInfo.learned ~= false)
			end
		end
	end
	pcall(Survey, root)
	self.listed, self.learnedCats, self.hasFavorites = listed, learnedCats, hasFavorites
	local items = self:Emit(root, 0)
	-- the divider stands above the unlearned categories: without one below it, it goes
	for i = #items, 1, -1 do
		if items[i].kind == "divider" and (i == 1 or not AnyUnlearned(items, i + 1)) then table.remove(items, i) end
	end
	if CP.settings.showUnlearned then items = self:AddUnlearned(items) end
	if CP.settings.recipeList == "flat" then items = self:OneList(items) end
	return items
end

-- The rows on screen, top to bottom: collapsed categories keep their rows to themselves, padding is no row.
local function Flatten(items, out)
	for _, it in ipairs(items) do
		if it.kind == "category" then
			out[#out + 1] = it
			if not it.collapsed then Flatten(it.children, out) end
		elseif it.kind ~= "pad" then
			out[#out + 1] = it
		end
	end
	return out
end

-- Every recipe in the tree (also under a collapsed header), and the one listed first.
local function Recipes(items, set, first)
	for _, it in ipairs(items) do
		if it.kind == "recipe" then
			set[it.recipeID] = true
			first = first or it.recipeID
		elseif it.kind == "category" then
			first = Recipes(it.children, set, first)
		end
	end
	return first
end

function List:Build(dataProvider)
	self.priced = 0 -- recipes with a known profit, counted while reading Blizzard's list
	self.tree = self:BuildTree(dataProvider)
	self.recipeSet = {}
	self.firstRecipe = Recipes(self.tree, self.recipeSet, nil)
	return Flatten(self.tree, {})
end

-- What the list shows, as text (tests, /cf status).
function List:Names()
	local names = {}
	for _, r in ipairs(self.rows) do
		names[#names + 1] = r.kind == "category" and ("[" .. tostring(r.name) .. "]") or r.kind == "divider" and "--" or tostring(r.info.name)
	end
	return table.concat(names, ",")
end

---------------------------------------------------------------------------
-- View
---------------------------------------------------------------------------

local function Blizzard()
	local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
	local list = page and page.RecipeList
	local scrollBox = list and list.ScrollBox
	if not scrollBox then return nil end
	return page, list, scrollBox
end

local function Color(name, r, g, b)
	local c = _G[name]
	if type(c) == "table" and type(c.GetRGB) == "function" then return c:GetRGB() end
	return r, g, b
end

function List:SelectedRecipe()
	local page = Blizzard()
	local form = page and page.SchematicForm
	local info = form and type(form.GetRecipeInfo) == "function" and form:GetRecipeInfo() or nil
	return info and info.recipeID or nil
end

-- The default list's click sound.
local function ClickSound()
	if type(PlaySound) == "function" and SOUNDKIT and SOUNDKIT.UI_90_BLACKSMITHING_TREEITEMCLICK then
		pcall(PlaySound, SOUNDKIT.UI_90_BLACKSMITHING_TREEITEMCLICK)
	end
end

-- Is the recipe in the list Blizzard shows right now? Read from the list at this moment, not from our copy.
local function InBlizzardList(recipeID)
	local _, _, scrollBox = Blizzard()
	local dp = scrollBox and type(scrollBox.GetDataProvider) == "function" and scrollBox:GetDataProvider() or nil
	if not dp or type(dp.GetRootNode) ~= "function" then return false end
	local function Has(node)
		for _, child in ipairs(Children(node)) do
			local d = NodeData(child)
			if d and d.recipeInfo and d.recipeInfo.recipeID == recipeID then return true end
			if Has(child) then return true end
		end
		return false
	end
	local ok, found = pcall(function() return Has(dp:GetRootNode()) end)
	return ok and found or false
end

-- false when the game says the recipe belongs to another profession than the open one, nil when it cannot say.
local function InOpenProfession(recipeID)
	local T = C_TradeSkillUI
	if not (T and T.GetTradeSkillLineForRecipe and T.GetBaseProfessionInfo) then return nil end
	local ok, line, _, parent = pcall(T.GetTradeSkillLineForRecipe, recipeID)
	local ok2, base = pcall(T.GetBaseProfessionInfo)
	if not (ok and ok2 and line and type(base) == "table" and base.professionID) then return nil end
	return line == base.professionID or parent == base.professionID
end

-- Asks the game to open a recipe of the profession that is open. Never for any other recipe: opening a recipe
-- of another profession makes the game open that profession, which addons may not do ("Interface action
-- failed because of an AddOn", seen when the request for the old profession's recipe went out while the
-- window was switching professions). Returns whether the request was made.
-- A second result says whether a refusal is only for the moment (the window is rebuilding its list): such a
-- request can be made again shortly.
function List:Open(recipeID, session, childBefore)
	local T = C_TradeSkillUI
	if not (recipeID and T and T.OpenRecipe) then return false, false end
	if InOpenProfession(recipeID) == false then return false, false end
	if T.IsDataSourceChanging and T.IsDataSourceChanging() then return false, true end -- the window is switching
	-- a recipe learned since Blizzard built its list is not in it yet, nor is a search result when our list is
	-- the game's own (FromGame); opening it makes Blizzard build its list again
	if not InBlizzardList(recipeID) and not (self.learned and self.learned[recipeID])
		and not (self.fromGame and self.recipeSet and self.recipeSet[recipeID]) then return false, true end
	CP:Debug("recipe list: asking the game for recipe %s at %.2f", tostring(recipeID), GetTime and GetTime() or 0)
	session = session or Safe(self.Session, self) -- read before the call: a closed session has nothing left to read
	local detail = Safe(self.Detail, self, session, recipeID, childBefore)
	if CP.Blocked then CP.Blocked:Request("open recipe " .. tostring(recipeID), detail) end
	-- the game closed another kind of session of this profession: when it answers in this one, that is noted
	-- (Worked). Set before the call, the answer can come from inside it.
	local sibling = Safe(self.Sibling, self, session)
	self.worked = sibling and { recipeID = recipeID, guard = sibling, session = session, detail = detail } or nil
	if not self:Ask("open recipe", T.OpenRecipe, recipeID) then
		-- the game ended the session inside the request: the same click shows the window again, and the window
		-- opens the profession and selects this recipe by itself (Reopen)
		self.worked = nil
		local rec = CP.Blocked and CP.Blocked.closing -- the record the hide just made
		return self:Reopen(recipeID, session, rec, detail) and true or false, false
	end
	local w = self.worked
	if w and w.answered then
		self.worked = nil
		Safe(self.Worked, self, w)
	end
	return true
end

-- A click: the default UI handles the game's answer and selects the recipe.
-- Requests to the game go out from a click and nothing else. 0.5.13 to 0.5.16 also made them from timers (a
-- click that came while the window was rebuilding was retried, the first recipe of a filtered list was opened
-- when the window showed a hidden one, the child line was chosen as soon as the window was ready): the game
-- blocked those ("UNKNOWN() blocked" right after the window opened, called from CraftProfit's pcall), and
-- the automatic opening could keep the window rebuilding until it closed. A click that comes while the window
-- is rebuilding does nothing; the next click works.
function List:Select(recipeID)
	if not recipeID or self:External() then return false end
	if self:IsUnlearned(recipeID) then
		self:ShowUnlearned(recipeID)
		return true
	end
	self:HideUnlearned()
	local session = Safe(self.Session, self)
	if session and Safe(self.Aside, self, session) then
		-- a session whose window did not come back after a close (Aside): not asked, the default list takes over
		self:Refresh()
		return false
	end
	if InCombat() and Safe(self.WillClose, self, session) then
		-- the game would close the window on this request, and in combat it cannot be shown again (Reopen)
		OnScreen("CraftProfit: recipes can be picked in this window again once you are out of combat.")
		return false
	end
	local T = C_TradeSkillUI
	local childBefore
	if T and T.GetProfessionChildSkillLineID then
		local okc, child = pcall(T.GetProfessionChildSkillLineID)
		if okc then childBefore = child end
	end
	local _, closed = self:Prime(recipeID, session)
	if closed then
		Safe(self.ClosedInside, self, recipeID, session, "choose child line")
		return false
	end
	local ok = self:Open(recipeID, session, childBefore)
	if not ok then return false end
	self.pending = recipeID -- highlighted at once; the form's own selection takes over when it arrives
	self.pendingAt = GetTime and GetTime() or 0
	self:Draw()
	return true
end

-- Makes the first click after the window opened as fast as the later ones. Done from that click, right
-- before the recipe is asked for.
-- On this client the window opens on the profession itself (skill line 197 for Tailoring) with no "child"
-- line chosen, while the game answers OpenRecipe with the recipe's child line (2948). The default UI then
-- finds the two do not match, treats the answer as one for another profession and keeps it until the next
-- recipe list update, which can be ten seconds away; handling that answer is also what finally chooses the
-- child line, so every later answer is acted on at once. Choosing the line first, with the game's own function,
-- skips that wait. Returns false while it cannot be done yet.
List.childLine = {} -- base profession -> child line, as the game's answers gave it (this session)

function List:Prime(recipeID, session)
	local T = C_TradeSkillUI
	if not (T and T.SetProfessionChildSkillLineID and T.GetProfessionChildSkillLineID and T.GetBaseProfessionInfo) then return true end
	if T.IsDataSourceChanging and T.IsDataSourceChanging() then return false end
	local okb, base = pcall(T.GetBaseProfessionInfo)
	local baseID = okb and type(base) == "table" and base.professionID or nil
	if not baseID or baseID == 0 then return false end
	local okc, current = pcall(T.GetProfessionChildSkillLineID)
	if okc and current and current ~= 0 then return true end -- a line is chosen already

	local line
	-- the line of the recipe on screen, when it is a child of the open profession
	if recipeID and T.GetTradeSkillLineForRecipe then
		local ok, l, _, parent = pcall(T.GetTradeSkillLineForRecipe, recipeID)
		if ok and l and l ~= 0 and l ~= baseID and parent == baseID then line = l end
	end
	-- or the profession's only child line
	if not line and T.GetChildProfessionInfos then
		local ok, infos = pcall(T.GetChildProfessionInfos)
		if ok and type(infos) == "table" and #infos == 1 and type(infos[1]) == "table" then line = infos[1].professionID end
	end
	-- or what the game answered earlier this session
	line = line or self.childLine[baseID]
	if not line or line == 0 or line == baseID then
		CP:Debug("recipe list: no child line known for profession %s, the first click will take its time", tostring(baseID))
		return true
	end
	CP:Debug("recipe list: choosing child line %s of profession %s", tostring(line), tostring(baseID))
	if CP.Blocked then CP.Blocked:Request("choose child line " .. tostring(line), Safe(self.Detail, self, session, recipeID)) end
	-- a second result: the game ended the session inside this call (not seen so far; OpenRecipe is where it does)
	if not self:Ask("choose child line", T.SetProfessionChildSkillLineID, line) then return false, true end
	return true
end

-- Selected in our list: the recipe the form shows, or the one just clicked until the form follows.
function List:IsSelected(recipeID)
	if self.unlearnedShown then return recipeID ~= nil and recipeID == self.unlearnedShown end
	local selected = self:SelectedRecipe()
	-- a click that the game never answers must not hide the real selection for good
	if self.pending and (selected == self.pending or (GetTime and GetTime() - (self.pendingAt or 0) > PENDING_SECONDS)) then
		self.pending = nil
	end
	return recipeID ~= nil and recipeID == (self.pending or selected)
end

function List:RowClicked(row, button)
	local r = row.cpRow
	if not r then return end
	if r.kind == "category" then
		self.collapsed[r.key] = not r.collapsed
		self:Refresh()
	elseif r.kind == "recipe" then
		-- Shift-click: link to chat, like the default list
		if type(IsModifiedClick) == "function" and IsModifiedClick("CHATLINK") and C_TradeSkillUI and C_TradeSkillUI.GetRecipeLink then
			local ok, link = pcall(C_TradeSkillUI.GetRecipeLink, r.recipeID)
			if ok and link and type(ChatEdit_InsertLink) == "function" and ChatEdit_InsertLink(link) then return end
		end
		self:Select(r.recipeID)
		ClickSound()
	end
end

local function CreateRow(parent, index)
	local row = CreateFrame("Button", nil, parent)
	row:SetHeight(ROW_H)
	row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * ROW_H)
	row:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
	Call(row, "RegisterForClicks", "LeftButtonUp")

	row.Selected = row:CreateTexture(nil, "BACKGROUND")
	row.Selected:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
	row.Selected:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
	row.Selected:SetColorTexture(1, 0.82, 0, 0.18)
	row.Hover = row:CreateTexture(nil, "BACKGROUND")
	row.Hover:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
	row.Hover:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
	row.Hover:SetColorTexture(1, 1, 1, 0.08)
	row.Hover:Hide()
	row.Line = row:CreateTexture(nil, "ARTWORK")
	row.Line:SetHeight(1)
	row.Line:SetPoint("LEFT", row, "LEFT", 4, 0)
	row.Line:SetPoint("RIGHT", row, "RIGHT", -4, 0)
	row.Line:SetColorTexture(1, 1, 1, 0.15)
	row.Skill = row:CreateTexture(nil, "ARTWORK")
	row.Skill:SetSize(14, 14)
	row.Skill:SetPoint("LEFT", row, "LEFT", 3, 0)

	row.Label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.Label:SetJustifyH("LEFT")
	Call(row.Label, "SetWordWrap", false)
	row.Count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	row.Count:SetPoint("LEFT", row.Label, "RIGHT", 0, 0)
	row.Tag = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.Tag:SetJustifyH("RIGHT")
	row.Tag:SetPoint("RIGHT", row, "RIGHT", -4, 0)
	Call(row.Tag, "SetWordWrap", false)

	row:SetScript("OnClick", function(self, button) List:RowClicked(self, button) end)
	row:SetScript("OnEnter", function(self)
		local r = self.cpRow
		if not r or r.kind == "divider" then return end
		self.Hover:Show()
		if r.kind == "recipe" and r.info and r.info.cpUnlearned then
			List.UnlearnedTooltip(self, r.info) -- defined further down
		-- a name that does not fit is shown in full
		elseif r.kind == "recipe" and self.cpTruncated and GameTooltip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(r.info.name, 1, 1, 1)
			GameTooltip:Show()
		end
	end)
	row:SetScript("OnLeave", function(self)
		self.Hover:Hide()
		if GameTooltip_Hide then GameTooltip_Hide() end
	end)
	return row
end

function List:Ensure()
	if self.frame then return self.frame end
	local _, list, scrollBox = Blizzard()
	if not scrollBox then return nil end
	local f = CP:HideFromGamepad(CreateFrame("Frame", "CraftProfitList", list))
	f:SetPoint("TOPLEFT", scrollBox, "TOPLEFT", 0, 0)
	f:SetPoint("BOTTOMRIGHT", scrollBox, "BOTTOMRIGHT", 0, 0)
	f:EnableMouse(true) -- clicks must not reach Blizzard's rows underneath
	Call(f, "EnableMouseWheel", true)
	f:SetScript("OnMouseWheel", function(_, delta) List:Scroll(-delta * WHEEL_ROWS) end)
	f:SetScript("OnSizeChanged", function() List:Draw() end)
	f.Rows = {}

	f.Empty = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	f.Empty:SetPoint("TOP", f, "TOP", 0, -40)
	f.Empty:SetWidth(220)
	f.Empty:SetJustifyH("CENTER")
	Call(f.Empty, "SetWordWrap", true)
	f.Empty:Hide()

	-- our own scroll bar in the place of Blizzard's
	local ok, bar = pcall(CreateFrame, "Slider", nil, f)
	if ok and bar and type(bar.SetMinMaxValues) == "function" then
		bar:SetWidth(8)
		bar:SetPoint("TOPLEFT", f, "TOPRIGHT", 6, 0)
		bar:SetPoint("BOTTOMLEFT", f, "BOTTOMRIGHT", 6, 0)
		Call(bar, "SetOrientation", "VERTICAL")
		Call(bar, "SetValueStep", 1)
		Call(bar, "SetObeyStepOnDrag", true)
		local track = bar:CreateTexture(nil, "BACKGROUND")
		track:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
		track:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
		track:SetColorTexture(0, 0, 0, 0.35)
		local thumb = bar:CreateTexture(nil, "ARTWORK")
		thumb:SetSize(8, 40)
		thumb:SetColorTexture(0.6, 0.6, 0.6, 0.8)
		Call(bar, "SetThumbTexture", thumb)
		bar:SetScript("OnValueChanged", function(_, value)
			if List.settingBar then return end
			List.offset = math.floor((value or 0) + 0.5)
			List:Draw()
		end)
		f.Bar = bar
	end
	self.frame = f
	return f
end

-- Blizzard's list and scroll bar stay where they are, drawn invisible while ours is shown. Alpha is a widget
-- setting, not a value the default UI's code reads.
function List:Cover(covered)
	local _, list, scrollBox = Blizzard()
	if not scrollBox then return end
	local alpha = covered and 0 or 1
	Call(scrollBox, "SetAlpha", alpha)
	Call(list.ScrollBar, "SetAlpha", alpha)
	self.covered = covered and true or false
end

function List:VisibleRows()
	local f = self.frame
	local h = f and f:GetHeight() or 0
	return math.max(1, math.floor(h / ROW_H))
end

function List:Scroll(by)
	self.offset = self.offset + by
	self:Draw()
end

local function DrawRow(row, r, selected)
	row.cpRow = r
	row.cpTruncated = false
	row.Selected:Hide()
	row.Line:Hide()
	row.Skill:Hide()
	row.Count:Hide()
	row.Tag:Hide()
	row.Label:Hide()
	row.Label:ClearAllPoints()
	if r.kind == "divider" then return end

	local indent = math.max(0, (r.depth or 0) - (r.kind == "recipe" and 1 or 0)) * 8
	if r.kind == "category" then
		row.Label:SetPoint("LEFT", row, "LEFT", 6 + indent, 0)
		row.Label:SetText((r.collapsed and "+ " or "- ") .. tostring(r.name))
		if r.unlearned then
			row.Label:SetTextColor(Color("DISABLED_FONT_COLOR", 0.5, 0.5, 0.5))
		else
			row.Label:SetTextColor(Color("NORMAL_FONT_COLOR", 1, 0.82, 0))
		end
		row.Label:SetWidth(math.max(30, row:GetWidth() - 12 - indent))
		row.Label:Show()
		return
	end

	local info = r.info
	row.Label:SetPoint("LEFT", row, "LEFT", LABEL_X + indent, 0)
	row.Label:SetText(info.name or "?")
	if info.learned == false then
		row.Label:SetTextColor(Color("DISABLED_FONT_COLOR", 0.5, 0.5, 0.5))
	else
		row.Label:SetTextColor(Color("PROFESSION_RECIPE_COLOR", 0.88, 0.73, 0.51))
	end
	row.Label:Show()

	-- skill-up arrow, as in the default list
	local diff = Enum and Enum.TradeskillRelativeDifficulty
	if info.canSkillUp and diff and info.relativeDifficulty then
		local atlas = (info.relativeDifficulty == diff.Optimal and SKILL_ATLAS[1]) or (info.relativeDifficulty == diff.Medium and SKILL_ATLAS[2])
			or (info.relativeDifficulty == diff.Easy and SKILL_ATLAS[3]) or nil
		if atlas and Call(row.Skill, "SetAtlas", atlas) then row.Skill:Show() end
	end

	-- how many you can craft
	local countWidth = 0
	if C_TradeSkillUI and C_TradeSkillUI.GetCraftableCount and not info.cpUnlearned then
		local ok, count = pcall(C_TradeSkillUI.GetCraftableCount, r.recipeID)
		if ok and type(count) == "number" and count > 0 then
			row.Count:SetText(string.format(" [%d] ", count))
			row.Count:SetTextColor(row.Label:GetTextColor())
			row.Count:Show()
			countWidth = row.Count:GetStringWidth() or 0
		end
	end

	-- the profit tag, the same one the default rows get
	local tagWidth = 0
	if CP.settings.showRowTags then
		local eco = UI:GetEco(r.recipeID)
		local net, margin = UI:DisplayNet(eco)
		if not (eco and not eco.error and not eco.outputItemID and net == nil) then
			row.Tag:SetText(UI:TagText(net, margin))
			row.Tag:Show()
			tagWidth = (row.Tag:GetStringWidth() or 0) + 10
		end
	end

	local available = math.max(30, row:GetWidth() - LABEL_X - indent - countWidth - tagWidth - 4)
	local wanted = row.Label:GetStringWidth() or available
	row.cpTruncated = wanted > available
	row.Label:SetWidth(math.min(wanted, available))
	if selected then row.Selected:Show() end
end

-- Why the list is empty. "Profitable only" with no price known for any recipe hides them all: that is a missing
-- Auction House scan, not a profession without profit, and the text says how to get prices.
List.EMPTY_NO_PRICES = "No prices yet, so no recipe can be shown as profitable.\n\nScan the Auction House (the CraftProfit Scan button there, or /cf scan), or turn off Profitable only (/cf profit)."
List.EMPTY_NO_PROFIT = "No recipe makes a profit at the current prices.\n\nTurn off Profitable only (/cf profit) to see them all."

List.EMPTY_NO_MATCH = "No recipes match the search and filters."

function List:EmptyText()
	if #self.rows > 0 then return nil end
	if self.noMatch then return self.EMPTY_NO_MATCH end
	if CP.settings.profitableOnly and (self.priced or 0) == 0 then return self.EMPTY_NO_PRICES end
	return self.EMPTY_NO_PROFIT
end

function List:ShowEmpty()
	local f = self.frame
	if not f then return end
	local text = self:EmptyText()
	if text then f.Empty:SetText(text) end
	f.Empty:SetShown(text ~= nil)
end

function List:Draw()
	local f = self.frame
	if not f or not f:IsShown() then return end
	if self.native then
		-- Blizzard's scroll box draws the rows; only the selection can have changed
		for _, row in ipairs(f.Rows) do row:Hide() end
		if f.Bar then f.Bar:Hide() end
		self:ShowEmpty()
		self:NativeSelection()
		return
	end
	local rows, visible = self.rows, self:VisibleRows()
	local maxOffset = math.max(0, #rows - visible)
	if self.offset > maxOffset then self.offset = maxOffset end
	if self.offset < 0 then self.offset = 0 end

	-- the form's own selection is the truth; a click is shown until it arrives
	for i = 1, visible do
		local row = f.Rows[i]
		if not row then
			row = CreateRow(f, i)
			f.Rows[i] = row
		end
		local r = rows[self.offset + i]
		if r then
			DrawRow(row, r, r.kind == "recipe" and self:IsSelected(r.recipeID))
			if r.kind == "divider" then row.Line:Show() end
			row:Show()
		else
			row.cpRow = nil
			row:Hide()
		end
	end
	for i = visible + 1, #f.Rows do f.Rows[i]:Hide() end
	self:ShowEmpty()

	if f.Bar then
		self.settingBar = true
		f.Bar:SetMinMaxValues(0, maxOffset)
		Call(f.Bar, "SetValue", self.offset)
		f.Bar:SetShown(maxOffset > 0)
		self.settingBar = nil
	end
end

---------------------------------------------------------------------------
-- Native view: Blizzard's scroll box, scroll bar and row templates, in instances of our own
---------------------------------------------------------------------------
-- The same building blocks the default recipe list is made of (ProfessionsRecipeListMixin:OnLoad), so the
-- list looks and behaves like it: header art and rank bars, fonts, spacing, hover and selection art, the
-- scroll bar. The scroll box, its view, its data provider and every row are created here and belong to
-- CraftProfit; nothing of the default list is shared but the recipe and category info tables, which are read.
-- Without these pieces (another client, the test harness) the plain rows above are drawn instead.

local function NativeAvailable()
	return type(CreateScrollBoxListTreeListView) == "function" and type(CreateTreeDataProvider) == "function"
		and type(ScrollUtil) == "table" and type(ScrollUtil.InitScrollBoxListWithScrollBar) == "function"
		and type(ProfessionsRecipeListRecipeMixin) == "table" and type(ProfessionsRecipeListCategoryMixin) == "table"
end

local function RecipeClicked(button, buttonName, info)
	if buttonName == "LeftButton" then
		if type(IsModifiedClick) == "function" and IsModifiedClick() then
			-- Shift-click links, the track modifier tracks: as in the default list
			local ok, link = pcall(C_TradeSkillUI.GetRecipeLink, info.recipeID)
			local handled = ok and link and type(HandleModifiedItemClick) == "function" and HandleModifiedItemClick(link)
			if not handled and IsModifiedClick("RECIPEWATCHTOGGLE") and C_TradeSkillUI.IsRecipeTracked and C_TradeSkillUI.SetRecipeTracked then
				local ok2, tracked = pcall(C_TradeSkillUI.IsRecipeTracked, info.recipeID, false)
				if ok2 then pcall(C_TradeSkillUI.SetRecipeTracked, info.recipeID, not tracked, false) end
			end
		else
			List:Select(info.recipeID)
		end
	elseif buttonName == "RightButton" then
		-- favourite / unfavourite, through the game's own function
		if info.learned and type(MenuUtil) == "table" and type(MenuUtil.CreateContextMenu) == "function"
			and C_TradeSkillUI.IsRecipeFavorite and C_TradeSkillUI.SetRecipeFavorite then
			pcall(MenuUtil.CreateContextMenu, button, function(_, rootDescription)
				local recipeID = info.recipeID
				if C_TradeSkillUI.IsRecipeFavorite(recipeID) then
					rootDescription:CreateButton(BATTLE_PET_UNFAVORITE or "Unfavorite", function() C_TradeSkillUI.SetRecipeFavorite(recipeID, false) end)
				else
					rootDescription:CreateButton(BATTLE_PET_FAVORITE or "Favorite", function() C_TradeSkillUI.SetRecipeFavorite(recipeID, true) end)
				end
			end)
		end
	end
	ClickSound()
end

-- An unlearned recipe on a default-look row. The row's own setup already greys the name (it reads learned = false);
-- the padlock the default list puts on recipes you cannot craft is added, and no craftable count.
local function UnlearnedTooltip(owner, info)
	if not (GameTooltip and info) then return end
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:AddLine(info.name or "?", 1, 1, 1)
	if CP.Unlearned then CP.Unlearned:AddTooltipLines(GameTooltip, info.recipeID) end
	GameTooltip:Show()
end

local function UnlearnedLook(button, info)
	if not (info and info.cpUnlearned) then return end
	if button.Count then button.Count:Hide() end
	local lock = button.LockedIcon
	if not lock then return end
	lock:ClearAllPoints()
	lock:SetPoint("RIGHT")
	lock:SetScript("OnClick", function(_, name, down) button:Click(name, down) end)
	lock:SetScript("OnEnter", function()
		if HIGHLIGHT_FONT_COLOR and button.SetLabelFontColors then button:SetLabelFontColors(HIGHLIGHT_FONT_COLOR) end
		UnlearnedTooltip(button, info)
	end)
	lock:Show()
	local width = (button:GetWidth() or 0) - (lock:GetWidth() or 0) - 30
	if width > 30 and button.Label then button.Label:SetWidth(math.min(width, button.Label:GetStringWidth() or width)) end
end
List.UnlearnedLook = UnlearnedLook
List.UnlearnedTooltip = UnlearnedTooltip

function List:EnsureNative()
	if self.native then return true end
	if self.nativeFailed or not NativeAvailable() then return false end
	local f = self.frame
	local ok, err = pcall(function()
		local box = CreateFrame("Frame", "CraftProfitListScrollBox", f, "WowScrollBoxList")
		box:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
		box:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
		local bar = CreateFrame("EventFrame", "CraftProfitListScrollBar", f, "MinimalScrollBar")
		bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 0, 0)
		bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 0, 0)

		-- indent, padding and spacing of the default list
		local view = CreateScrollBoxListTreeListView(10, 5, 5, 0, 5, 1)
		view:SetElementFactory(function(factory, node)
			local data = node:GetData()
			if data.categoryInfo then
				factory("ProfessionsRecipeListCategoryTemplate", function(button, node)
					button:Init(node)
					button:SetScript("OnClick", function(button)
						node:ToggleCollapsed()
						button:UpdateCollapsedState(node:IsCollapsed())
						List.collapsed[data.cpKey] = node:IsCollapsed() and true or false
						List.rows = Flatten(List:MarkCollapsed(List.tree), {})
						List.sig = List:Sig()
					end)
					button:SetScript("OnEnter", function() ProfessionsRecipeListCategoryMixin.OnEnter(button) end)
				end)
			elseif data.recipeInfo then
				factory("ProfessionsRecipeListRecipeTemplate", function(button, node)
					button:Init(node, false)
					UnlearnedLook(button, data.recipeInfo)
					button:SetSelected(List:IsSelected(data.recipeInfo.recipeID))
					UI:UpdateRow(button, node) -- the profit tag, as on the default rows
					button:SetScript("OnClick", function(button, buttonName) RecipeClicked(button, buttonName, data.recipeInfo) end)
					-- the default hover, without announcing it to the rest of the UI
					button:SetScript("OnEnter", function()
						if HIGHLIGHT_FONT_COLOR then button:SetLabelFontColors(HIGHLIGHT_FONT_COLOR) end
						if data.recipeInfo.cpUnlearned then
							UnlearnedTooltip(button, data.recipeInfo)
						elseif button.Label:IsTruncated() then
							GameTooltip:SetOwner(button.Label, "ANCHOR_RIGHT")
							GameTooltip:AddLine(data.recipeInfo.name, 1, 1, 1)
							GameTooltip:Show()
						end
					end)
				end)
			elseif data.isDivider then
				factory("ProfessionsRecipeListDividerTemplate")
			else
				factory("Frame")
			end
		end)
		view:SetElementExtentCalculator(function(_, node)
			local data = node:GetData()
			if data.recipeInfo then return 20 end
			if data.categoryInfo then return 25 end
			if data.dividerHeight then return data.dividerHeight end
			if data.topPadding then return 1 end
			if data.bottomPadding then return 10 end
			return 1
		end)
		ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
		self.box, self.bar = box, bar
	end)
	if not ok then
		CP:Print("recipe list: could not use the default list look, showing plain rows instead (%s)", tostring(err))
		self.nativeFailed = true
		if self.box then self.box:Hide() end
		if self.bar then self.bar:Hide() end
		self.box, self.bar = nil, nil
		return false
	end
	self.native = true
	return true
end

-- Writes the collapse state the player set here back into the tree items (after a header click).
function List:MarkCollapsed(items)
	for _, it in ipairs(items or {}) do
		if it.kind == "category" then
			local own = self.collapsed[it.key]
			if own ~= nil then it.collapsed = own end
			self:MarkCollapsed(it.children)
		end
	end
	return items or {}
end

-- What the rows are, as text: the same text means the same rows in the same order.
local function Signature(items, out)
	for _, it in ipairs(items) do
		if it.kind == "category" then
			out[#out + 1] = "c" .. tostring(it.key) .. (it.collapsed and "-" or "+")
			Signature(it.children, out)
			out[#out + 1] = "."
		elseif it.kind == "recipe" then
			out[#out + 1] = "r" .. tostring(it.recipeID)
		else
			out[#out + 1] = it.kind == "divider" and "d" or "p"
		end
	end
	return out
end

function List:Sig()
	return table.concat(Signature(self.tree or {}, {}))
end

-- Same rows as before: the frames stay as they are, only what they show is brought up to date (craftable
-- counts, profit tags, selection). Handing the scroll box a new provider would build every row again, and a
-- click whose press and release fall on either side of that is lost. The default UI rebuilds its own list on
-- every selection, so without this each click would rebuild ours too.
function List:NativeUpdateRows()
	if not (self.box and type(self.box.ForEachFrame) == "function") then return end
	-- Blizzard's rebuilt list carries fresh recipe info (learned, skill-ups): our nodes take it over
	local fresh = {}
	local function Collect(items)
		for _, it in ipairs(items) do
			if it.kind == "recipe" then fresh[it.recipeID] = it.info elseif it.kind == "category" then Collect(it.children) end
		end
	end
	Collect(self.tree or {})
	local function Renew(node)
		for _, child in ipairs(Children(node)) do
			local d = NodeData(child)
			if d and d.recipeInfo and fresh[d.recipeInfo.recipeID] then d.recipeInfo = fresh[d.recipeInfo.recipeID] end
			Renew(child)
		end
	end
	pcall(function()
		local dp = type(self.box.GetDataProvider) == "function" and self.box:GetDataProvider() or self.box.dp
		if dp and type(dp.GetRootNode) == "function" then Renew(dp:GetRootNode()) end
	end)
	pcall(self.box.ForEachFrame, self.box, function(frame)
		local node = type(frame.GetElementData) == "function" and frame:GetElementData() or nil
		local data = node and NodeData(node)
		if data and data.recipeInfo then
			-- the row's own setup again, on the same frame: name colour, skill-up arrow, craftable count
			if type(frame.Init) == "function" then pcall(frame.Init, frame, node, false) end
			pcall(UnlearnedLook, frame, data.recipeInfo)
			UI:UpdateRow(frame, node)
			if type(frame.SetSelected) == "function" then frame:SetSelected(List:IsSelected(data.recipeInfo.recipeID)) end
		end
	end)
end

-- Fills a tree data provider of our own with the items and hands it to our scroll box.
function List:Populate()
	local sig = self:Sig()
	if sig == self.sig then
		self:NativeUpdateRows()
		return
	end
	local dp = CreateTreeDataProvider()
	local function Add(parent, items)
		for _, it in ipairs(items) do
			local d = it.data or {}
			if it.kind == "recipe" then
				parent:Insert({ recipeInfo = it.info, order = d.order })
			elseif it.kind == "category" then
				local node = parent:Insert({ categoryInfo = d.categoryInfo, cpKey = it.key })
				Add(node, it.children)
				node:SetCollapsed(it.collapsed and true or false, false, true)
			elseif it.kind == "divider" then
				parent:Insert({ isDivider = true, dividerHeight = d.dividerHeight })
			elseif it.kind == "pad" then
				parent:Insert({ topPadding = d.topPadding, bottomPadding = d.bottomPadding, order = d.order })
			end
		end
	end
	Add(dp:GetRootNode(), self.tree or {})
	-- like the default list: a new search starts at the top. Kept, the scroll position of a long list (One
	-- list) pointed past the end of the few results, and the box showed nothing new until the next rebuild.
	local keep = ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition
	if self.searchChanged then keep = ScrollBoxConstants and ScrollBoxConstants.DiscardScrollPosition end
	self.searchChanged = nil
	self.box:SetDataProvider(dp, keep)
	self.sig = sig
end

-- The selection moved: only the rows on screen need to know.
function List:NativeSelection()
	if not (self.native and self.box and type(self.box.ForEachFrame) == "function") then return end
	pcall(self.box.ForEachFrame, self.box, function(frame)
		local node = type(frame.GetElementData) == "function" and frame:GetElementData() or nil
		local data = node and NodeData(node)
		if data and data.recipeInfo and type(frame.SetSelected) == "function" then
			frame:SetSelected(List:IsSelected(data.recipeInfo.recipeID))
		end
	end)
end

-- The game's list as it is now, when the default UI has not built its own again since the game changed it.
-- On this client the default UI's list update handler (ProfessionsMixin:SetProfessionInfo) returns without
-- building the list once the window's profession and the game's child line differ, which they do after the
-- first recipe is opened (see Prime). Its list, and ours read from it, then kept the old search results until
-- a recipe was clicked (opening one builds it directly). Built here with the default UI's own function, which
-- only reads C_TradeSkillUI and makes new tables, into a data provider of our own: nothing of Blizzard's is
-- written. Collapsed categories are taken from the default list. nil: Blizzard's list is current, or the
-- function is missing (then Blizzard's list is read as before).
function List:FromGame(blizzardDP, searchText)
	if not self.behind then return nil end
	local T = C_TradeSkillUI
	local Generate = Professions and Professions.GenerateCraftingDataProvider
	if type(Generate) ~= "function" or not T then return nil end
	if T.IsDataSourceChanging and T.IsDataSourceChanging() then return nil end -- the default UI waits too
	if T.IsRuneforging and T.IsRuneforging() then return nil end -- built with categories of its own
	local page = Blizzard()
	local info = page and page.professionInfo -- the profession the default list was last built for
	local professionID = type(info) == "table" and info.professionID or nil
	if (not professionID or professionID == 0) and type(Professions.GetProfessionInfo) == "function" then
		local ok, now = pcall(Professions.GetProfessionInfo)
		professionID = ok and type(now) == "table" and now.professionID or nil
	end
	if not professionID or professionID == 0 then return nil end
	local collapses = {}
	if blizzardDP and type(blizzardDP.GetRootNode) == "function" then
		local function Walk(node)
			for _, child in ipairs(Children(node)) do
				local d = NodeData(child)
				if d and d.categoryInfo then
					if d.categoryInfo.categoryID and type(child.IsCollapsed) == "function" and child:IsCollapsed() then
						collapses[d.categoryInfo.categoryID] = true
					end
					Walk(child)
				end
			end
		end
		pcall(function() Walk(blizzardDP:GetRootNode()) end)
	end
	local ok, dp = pcall(Generate, professionID, (searchText or "") ~= "", nil, collapses)
	if not ok or type(dp) ~= "table" or type(dp.GetRootNode) ~= "function" then
		CP:Debug("recipe list: could not read the game's list (%s)", tostring(dp))
		return nil
	end
	return dp
end

-- Rebuilds our rows from Blizzard's list and shows or hides our frame. `dataProvider` is the list Blizzard
-- just set (from the SetDataProvider hook); without it the one on screen is read, or the game's own list
-- when Blizzard has not built its list again since the game changed it (FromGame).
function List:Refresh(dataProvider)
	local _, _, scrollBox = Blizzard()
	if not scrollBox then return false end
	if dataProvider then self.behind = nil end -- Blizzard built its list just now
	if not dataProvider and type(scrollBox.GetDataProvider) == "function" then dataProvider = scrollBox:GetDataProvider() end

	-- the default list's search text (read only): a new search starts at the top of the list
	local page = Blizzard()
	local search = page and page.RecipeList and page.RecipeList.SearchBox
	local text = search and type(search.GetText) == "function" and select(2, pcall(search.GetText, search)) or ""
	if type(text) ~= "string" then text = "" end

	local fromGame = self:Active() and not self:External() and Safe(self.FromGame, self, dataProvider, text) or nil
	if fromGame then dataProvider = fromGame end
	self.fromGame = fromGame and true or nil

	-- off, or Blizzard has nothing to list (its own "no results" text shows): Blizzard's list as it is. Not
	-- when the list is the game's own: Blizzard's under ours is out of date, so ours stays and says why it
	-- is empty.
	local empty = not dataProvider or (type(dataProvider.IsEmpty) == "function" and dataProvider:IsEmpty())
	self.noMatch = (empty and fromGame) and true or nil
	-- a session the game closes when it is asked for a recipe (Aside): the default list, like for a linked
	-- profession, and the player is told why
	local ours = self:Active() and (not empty or fromGame ~= nil) and not self:External()
	local aside, asideSession, guard, guardKey
	if ours then aside, asideSession, guard, guardKey = Safe(self.Aside, self) end
	if aside then Safe(self.AsideNotice, self, aside, asideSession, guard, guardKey) end
	self.aside = aside or nil
	if not ours or aside then
		self.rows = {}
		self:HideUnlearned()
		if self.frame then self.frame:Hide() end
		if self.covered then self:Cover(false) end
		return false
	end

	if text ~= (self.search or "") then
		self.search, self.searchChanged, self.offset = text, true, 0
	end

	local ok, rows = pcall(self.Build, self, dataProvider)
	if not ok then
		CP:Debug("profit list failed: %s", tostring(rows))
		self.rows = {}
		if self.frame then self.frame:Hide() end
		if self.covered then self:Cover(false) end
		return false
	end
	self.rows = rows
	if self.unlearnedShown and not self:IsUnlearned(self.unlearnedShown) then self:HideUnlearned() end
	local f = self:Ensure()
	if not f then return false end
	-- above Blizzard's rows, whatever level they were given
	Call(f, "SetFrameLevel", (scrollBox:GetFrameLevel() or 1) + 30)
	self:Cover(true)
	f:Show()
	if self:EnsureNative() then
		local ok2, err = pcall(self.Populate, self)
		if not ok2 then
			-- Blizzard's pieces did not take our data: the plain rows from here on
			CP:Print("recipe list: could not use the default list look, showing plain rows instead (%s)", tostring(err))
			self.native, self.nativeFailed = false, true
			if self.box then self.box:Hide() end
			if self.bar then self.bar:Hide() end
		end
	end
	self:Draw()
	return true
end

-- The game changed its list (a search, a filter, craftable counts after the bags changed). Until the default UI
-- builds its list again (the SetDataProvider hook), ours is the game's own (FromGame). Also while ours is
-- hidden because the default list had nothing: the new search may have results.
CP:RegisterEvent("TRADE_SKILL_LIST_UPDATE", function()
	List.behind = true
	if (List.frame and List.frame:IsShown()) or (List:Active() and ProfessionsFrame and ProfessionsFrame:IsShown()) then List:Refresh() end
end)
-- a skill-up: the arrows change colour
CP:RegisterEvent("SKILL_LINES_CHANGED", function() if List.frame and List.frame:IsShown() then List:Refresh() end end)
-- A recipe learned with the window open. Blizzard's list on Forever is not built again until the next list
-- update or until a recipe is opened, so the recipe did not show up until another one was clicked. Our list
-- adds it from the game's recipe info (read only; nothing of Blizzard's is called or written).
function List:Learned(recipeID, baseRecipeID)
	local id = baseRecipeID or recipeID
	if not (id and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo) then return end
	local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, id)
	if not ok or type(info) ~= "table" or not info.recipeID then return end
	if info.learned == false then
		-- a higher rank was learned: the base row stays and shows the new rank
		return
	end
	self.learned = self.learned or {}
	self.learned[info.recipeID] = info
	if self.frame and self.frame:IsShown() then self:Refresh() end
end

-- Is the recipe in the profession line on screen? nil when the game cannot say.
local function InShownLine(recipeID)
	local T = C_TradeSkillUI
	if not (T and T.IsRecipeInSkillLine) then return nil end
	local line
	if T.GetProfessionChildSkillLineID then
		local ok, l = pcall(T.GetProfessionChildSkillLineID)
		if ok and l and l ~= 0 then line = l end
	end
	if not line and T.GetBaseProfessionInfo then
		local ok, base = pcall(T.GetBaseProfessionInfo)
		if ok and type(base) == "table" then line = base.professionID end
	end
	if not line or line == 0 then return nil end
	local ok, yes = pcall(T.IsRecipeInSkillLine, recipeID, line)
	if not ok then return nil end
	return yes and true or false
end

-- The recipes the window would list now that Blizzard's list does not have as learned. The learned event
-- alone was not enough: on Forever it can come before the game counts the recipe as learned (and learning
-- from a trainer may not send it at all), so the window's current recipe IDs (search and filters applied) are
-- read again after anything that can teach a recipe. Read only: nothing of Blizzard's is called or written.
function List:ScanLearned()
	self.scanQueued = false
	local T = C_TradeSkillUI
	if not (self.listed and self.frame and self.frame:IsShown() and T and T.GetFilteredRecipeIDs and T.GetRecipeInfo) then return end
	if T.IsDataSourceChanging and T.IsDataSourceChanging() then return end
	local ok, ids = pcall(T.GetFilteredRecipeIDs)
	if not ok or type(ids) ~= "table" then return end
	local changed = false
	for _, id in ipairs(ids) do
		if self.listed[id] ~= true and not (self.learned and self.learned[id]) then
			local ok2, info = pcall(T.GetRecipeInfo, id)
			if ok2 and type(info) == "table" and info.learned and info.recipeID == id
				and not info.previousRecipeID -- a higher rank: the base row shows it
				and InShownLine(id) ~= false then
				self.learned = self.learned or {}
				self.learned[id] = info
				changed = true
			end
		end
	end
	if changed then
		CP:Debug("recipe list: learned since the window built its list, added")
		self:Refresh()
	end
end

function List:QueueScan()
	if self.scanQueued or not (self.frame and self.frame:IsShown()) then return end
	self.scanQueued = true
	if C_Timer and C_Timer.After then C_Timer.After(0.3, function() List:ScanLearned() end) else self:ScanLearned() end
end

CP:RegisterEvent("NEW_RECIPE_LEARNED", function(_, recipeID, _, baseRecipeID)
	List:Learned(recipeID, baseRecipeID)
	List:QueueScan()
end)
for _, event in ipairs({ "LEARNED_SPELL_IN_TAB", "LEARNED_SPELL_IN_SKILL_LINE", "SPELLS_CHANGED", "TRAINER_UPDATE", "SKILL_LINES_CHANGED" }) do
	CP:RegisterEvent(event, function() List:QueueScan() end)
end

-- Favorites set or cleared with the window open: Blizzard's list keeps its Favorites as they were until it is
-- built again, so ours follows the game's event (copies of the recipe info; Blizzard's are never written).
function List:FavoriteChanged(isFavorite, recipeID)
	if not recipeID then return end
	self.favorite = self.favorite or {}
	self.favInfo = self.favInfo or {}
	self.favorite[recipeID] = isFavorite and true or false
	if isFavorite then self.favInfo[recipeID] = FavoriteInfo(recipeID) end
	if self.frame and self.frame:IsShown() then self:Refresh() end
end
CP:RegisterEvent("TRADE_SKILL_FAVORITES_CHANGED", function(_, isFavorite, recipeID) List:FavoriteChanged(isFavorite, recipeID) end)
CP:RegisterEvent("TRADE_SKILL_CLOSE", function()
	List.learned, List.favorite, List.favInfo, List.worked, List.behind = nil, nil, nil, nil, nil
	List:HideUnlearned()
end)
-- another profession: its own unlearned recipes, and the page of the old one goes
CP:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGED", function() List:HideUnlearned() end)
CP:RegisterEvent("BAG_UPDATE_DELAYED", function()
	if not (List.frame and List.frame:IsShown()) then return end
	if List.native then List:Refresh() else List:Draw() end
end)
CP:On("FORM_INIT", function()
	if not (List.frame and List.frame:IsShown()) then return end
	List:Draw()
end)

-- /cf debug: when the game answers a request and when the window gets its next list update. The first answer
-- after the window opened is acted on late by the default UI (it waits for a list update); these lines show
-- which ids it compared, to find out why.
local function DebugState(what, ...)
	if not (CP.settings and CP.settings.debug) then return end
	local T = C_TradeSkillUI
	local function Try(fn, field)
		if type(fn) ~= "function" then return "?" end
		local ok, v = pcall(fn)
		if not ok then return "?" end
		if field then v = type(v) == "table" and v[field] or nil end
		return tostring(v)
	end
	local args = {}
	for i = 1, select("#", ...) do args[i] = tostring((select(i, ...))) end
	CP:Debug("recipe list: %s(%s) at %.2f | child line %s, base %s, child info %s, changing %s", what, table.concat(args, ", "),
		GetTime and GetTime() or 0, Try(T and T.GetProfessionChildSkillLineID), Try(T and T.GetBaseProfessionInfo, "professionID"),
		Try(T and T.GetChildProfessionInfo, "professionID"), Try(T and T.IsDataSourceChanging))
end
CP:RegisterEvent("OPEN_RECIPE_RESPONSE", function(_, recipeID, professionLine, childLine)
	if professionLine and childLine and childLine ~= 0 then List.childLine[professionLine] = childLine end
	-- the answer to a click in a profession the game closed before (Worked): inside the call it waits for
	-- the call to end, the session can still close in it
	local w = List.worked
	if w and w.recipeID == recipeID then
		if List.asking then
			w.answered = true
		else
			List.worked = nil
			Safe(List.Worked, List, w)
		end
	end
	DebugState("OPEN_RECIPE_RESPONSE", recipeID, professionLine, childLine)
end)
CP:RegisterEvent("TRADE_SKILL_LIST_UPDATE", function() DebugState("TRADE_SKILL_LIST_UPDATE") end)
CP:RegisterEvent("TRADE_SKILL_SHOW", function() DebugState("TRADE_SKILL_SHOW") end)
