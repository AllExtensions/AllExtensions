--[[
Quality of Life: loot competition in the game's own Group Finder (LFGBrowseFrame). It marks
who in a listing competes with you for loot.

  * A round armor badge after the leader's name (and after "Lvl 31" and the class
    badge of a solo player), its ring red, orange or green by how much the group
    competes (G.Level). Hovering it shows the level, the counts
    ("Cloth 2/4 · Intellect 3/4") and the rivals.
  * The same box under the game's listing tooltip.

Two kinds of loot:
  * Armor: same class, or the same armor type (by their own level: Hunters and
    Shamans wear leather and Warriors and Paladins mail below 40) with an
    overlapping main stat (from class and role).
  * Everything else (rings, necks, cloaks, trinkets, weapons): same class, or an
    overlapping main stat, whatever armor they wear. Weapon types aren't checked.

Red means sure, orange means maybe (a class with several possible main stats), green nobody.
Only you are checked against the group, not your party members.

Taint rules (the Group Finder is a protected Blizzard UI): no hooksecurefunc, no
Blizzard globals assigned, no Blizzard frames moved or resized. We only read the
C_LFGList API, add one small icon frame of our own to each list row (hover only,
clicks pass through to the row), listen to the list's "row filled" callback
(ScrollUtil.AddInitializedFrameCallback; the game runs callbacks through
secureexecuterange), HookScript the listing tooltip's OnShow/OnHide, and draw our own
box on UIParent.
]]

local ADDON, ns = ...
local M = AllExtensions:Module(ADDON)

do
	local G = {}     -- the rating functions, for the offline tests
	ns.GroupLoot = G

	-- The two displays. Each is a feature (at the end of this file) that sets its flag when it
	-- goes on and off.
	local showRows, showBox = false, false
	local function rowsOn() return showRows end
	local function boxOn() return showBox end

	local BLIZZ_ADDON = "Blizzard_GroupFinder_VanillaStyle"

	-------------------------------------------------------------------------------
	-- Class data
	-------------------------------------------------------------------------------

	-- armor below level 40 / from level 40
	local ARMOR = {
		WARRIOR = { "MAIL", "PLATE" }, PALADIN = { "MAIL", "PLATE" },
		HUNTER = { "LEATHER", "MAIL" }, SHAMAN = { "LEATHER", "MAIL" },
		ROGUE = { "LEATHER", "LEATHER" }, DRUID = { "LEATHER", "LEATHER" },
		PRIEST = { "CLOTH", "CLOTH" }, MAGE = { "CLOTH", "CLOTH" }, WARLOCK = { "CLOTH", "CLOTH" },
	}
	local ARMOR_LEVEL = 40

	local STATS = {
		WARRIOR = { TANK = { "STR" }, DAMAGER = { "STR" } },
		PALADIN = { TANK = { "STR" }, HEALER = { "INT" }, DAMAGER = { "STR" } },
		HUNTER = { DAMAGER = { "AGI" } },
		ROGUE = { DAMAGER = { "AGI" } },
		PRIEST = { HEALER = { "INT" }, DAMAGER = { "INT" } },
		MAGE = { DAMAGER = { "INT" } },
		WARLOCK = { DAMAGER = { "INT" } },
		SHAMAN = { HEALER = { "INT" }, DAMAGER = { "AGI", "STR", "INT" } },
		DRUID = { TANK = { "AGI" }, HEALER = { "INT" }, DAMAGER = { "AGI" } },
	}

	local ARMOR_WORD = { CLOTH = "cloth", LEATHER = "leather", MAIL = "mail", PLATE = "plate" }
	local STAT_WORD = { STR = "Strength", AGI = "Agility", INT = "Intellect" }

	local RED = "|cffff5a4a"
	local ORANGE = "|cffffa040"
	local GREEN = "|cff60d060"
	local GREY = "|cff9a9a9a"

	-------------------------------------------------------------------------------
	-- Helpers
	-------------------------------------------------------------------------------

	local function isSecret(v)
		local check = _G.issecretvalue
		if type(check) ~= "function" then return false end
		local ok, secret = pcall(check, v)
		return ok and secret or false
	end

	local function try(fn, ...)
		if type(fn) ~= "function" then return nil end
		local ok, a, b = pcall(fn, ...)
		if ok then return a, b end
		return nil
	end

	local function validRole(r)
		if r == "TANK" or r == "HEALER" or r == "DAMAGER" then return r end
		return nil
	end

	local function className(class)
		local names = _G.LOCALIZED_CLASS_NAMES_MALE
		return (names and names[class]) or (class and (class:sub(1, 1) .. class:sub(2):lower())) or "?"
	end

	local function classColor(class)
		local c = _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[class]
		if c and c.colorStr then return "|c" .. c.colorStr end
		if c then return ("|cff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) end
		return "|cffffffff"
	end

	-- Roles a player may play: a set role, the roles ticked in the Group Finder (solo),
	-- or every role of the class.
	local function rolesOf(m)
		if m.role then return { m.role } end
		local byRole = STATS[m.class or ""] or {}
		local out = {}
		local lfg = m.lfgRoles
		if type(lfg) == "table" then
			for key, role in pairs({ tank = "TANK", healer = "HEALER", dps = "DAMAGER" }) do
				if lfg[key] and byRole[role] then out[#out + 1] = role end
			end
		end
		if #out == 0 then
			for role in pairs(byRole) do out[#out + 1] = role end
		end
		return out
	end

	local function armorOf(m)
		local a = ARMOR[m.class or ""]
		if not a then return nil end
		return (m.level and m.level < ARMOR_LEVEL) and a[1] or a[2]
	end

	local function statsOf(m)
		local byRole = STATS[m.class or ""] or {}
		local out, seen = {}, {}
		for _, role in ipairs(rolesOf(m)) do
			for _, st in ipairs(byRole[role] or {}) do
				if not seen[st] then seen[st] = true out[#out + 1] = st end
			end
		end
		table.sort(out)
		return out
	end
	G.ArmorOf, G.StatsOf = armorOf, statsOf

	-- Main stat: "sure", "maybe" or nil (any armor). Rings, necks, cloaks, trinkets, weapoG.
	function G.StatCompetes(me, other)
		if not me.class or not other.class then return nil end
		if me.class == other.class then return "sure", "class" end
		local sa, sb = statsOf(me), statsOf(other)
		local overlap = false
		for _, x in ipairs(sa) do
			for _, y in ipairs(sb) do
				if x == y then overlap = true end
			end
		end
		if not overlap then return nil end
		return (#sa == 1 and #sb == 1) and "sure" or "maybe", "stat"
	end

	-- Armor: "sure", "maybe" or nil, plus the reason ("class" or "armor").
	function G.Competes(me, other)
		if not me.class or not other.class then return nil end
		if me.class == other.class then return "sure", "class" end
		local a, b = armorOf(me), armorOf(other)
		if not a or a ~= b then return nil end
		local v = G.StatCompetes(me, other)
		if not v then return nil end
		return v, "armor"
	end

	-------------------------------------------------------------------------------
	-- Data
	-------------------------------------------------------------------------------

	function G.Me()
		local _, class = UnitClass("player")
		local level = UnitLevel("player")
		local me = { class = class, level = level, isSelf = true }
		if IsInGroup and IsInGroup() and UnitGroupRolesAssigned then
			me.role = validRole(UnitGroupRolesAssigned("player"))
		end
		if not me.role and _G.C_LFGListRoles then
			local roles = try(C_LFGListRoles.GetRoles)
			if type(roles) == "table" then me.lfgRoles = roles end
		end
		return me
	end

	-- Members of a listing, or nil when the data is missing or secret.
	function G.Members(resultID)
		local api = _G.C_LFGList
		if not api or not api.GetSearchResultInfo then return nil end
		local info = try(api.GetSearchResultInfo, resultID)
		if not info then return nil end
		local n = info.numMembers or 0
		local members = {}
		for i = 1, n do
			local p = try(api.GetSearchResultPlayerInfo, resultID, i)
			if p then
				if isSecret(p.classFilename) or isSecret(p.level) then return nil, info end
				local m = { class = p.classFilename, level = p.level, name = p.name, isLeader = p.isLeader }
				if n == 1 then
					m.lfgRoles = p.lfgRoles
				else
					m.role = validRole(p.assignedRole)
				end
				if m.level and m.level <= 0 then m.level = nil end
				members[#members + 1] = m
			end
		end
		return members, info
	end

	-- Rating of one listing for you.
	function G.Evaluate(resultID, me)
		me = me or G.Me()
		local members, info = G.Members(resultID)
		if not info then return nil end
		local out = {
			info = info, members = members or {}, missing = members == nil,
			numMembers = info.numMembers or 0, sure = 0, maybe = 0, statSure = 0, statMaybe = 0,
			myArmor = armorOf(me), myStats = statsOf(me), me = me,
		}
		for _, m in ipairs(out.members) do
			m.verdict, m.why = G.Competes(me, m)
			if m.verdict == "sure" then out.sure = out.sure + 1
			elseif m.verdict == "maybe" then out.maybe = out.maybe + 1 end
			m.statVerdict = G.StatCompetes(me, m)
			if m.statVerdict == "sure" then out.statSure = out.statSure + 1
			elseif m.statVerdict == "maybe" then out.statMaybe = out.statMaybe + 1 end
		end
		return out
	end

	-------------------------------------------------------------------------------
	-- Texts (plain sentences, short)
	-------------------------------------------------------------------------------

	local SEP = GREY .. " · |r"

	local function cap(s) return s:sub(1, 1):upper() .. s:sub(2) end

	-- "Cloth" / "Intellect" (your one main stat) or "Stats" when you have several.
	local function labels(r)
		local armor = cap(ARMOR_WORD[r.myArmor or ""] or "armor")
		local stat = #r.myStats == 1 and STAT_WORD[r.myStats[1]] or "Stats"
		return armor, stat
	end

	local function colorFor(sure, maybe)
		if sure > 0 then return RED end
		if maybe > 0 then return ORANGE end
		return GREEN
	end

	local function verdictColor(v)
		return v == "sure" and RED or ORANGE
	end

	-- Group: "Cloth 2/4 · Intellect 3/4". Solo: "Cloth · Intellect" (only what they compete for).
	function G.RowText(r)
		if not r or r.missing or r.info.hasSelf then return nil end
		local armor, stat = labels(r)
		local n = r.numMembers
		if n <= 1 then
			local m = r.members[1]
			if not m then return nil end
			local parts = {}
			if m.verdict then parts[#parts + 1] = verdictColor(m.verdict) .. armor .. "|r" end
			if m.statVerdict then parts[#parts + 1] = verdictColor(m.statVerdict) .. stat .. "|r" end
			if #parts == 0 then return nil end
			return table.concat(parts, SEP)
		end
		return colorFor(r.sure, r.maybe) .. ("%s %d/%d"):format(armor, r.sure + r.maybe, n) .. "|r"
			.. SEP .. colorFor(r.statSure, r.statMaybe) .. ("%s %d/%d"):format(stat, r.statSure + r.statMaybe, n) .. "|r"
	end

	-- How much a listing competes with you: "high", "medium" or "low" (little or none);
	-- nil when unknown or it is your own listing.
	--   high:   someone surely needs your armor (your class, or your armor and main stat),
	--           or two or more surely need the rest
	--   medium: someone may need your armor, one surely needs the rest, or two or more may
	function G.Level(r)
		if not r or r.missing or r.info.hasSelf then return nil end
		if r.sure > 0 or r.statSure >= 2 then return "high" end
		if r.maybe > 0 or r.statSure > 0 or r.statMaybe >= 2 then return "medium" end
		return "low"
	end

	local LEVEL = {
		high = { word = "High", color = RED, r = 1, g = 0.35, b = 0.29 },
		medium = { word = "Medium", color = ORANGE, r = 1, g = 0.63, b = 0.25 },
		low = { word = "Low", color = GREEN, r = 0.38, g = 0.82, b = 0.38 },
	}

	-- What the tooltip shows, laid out like the game's listing tooltip:
	--   heading  "Loot competition: High" (the level word in its color)
	--   counts   "Cloth 2/4 · Intellect 3/4" (nil when nobody competes)
	--   rivals   { name, class, what }: who competes, and for what ("cloth, Intellect";
	--            red sure, orange maybe)
	function G.Tooltip(r)
		if not r or r.info.hasSelf then return nil end
		local t = { rivals = {} }
		if r.missing then
			t.heading = "Loot competition: " .. GREY .. "members unknown|r"
			return t
		end
		local armor, stat = labels(r)
		t.counts = G.RowText(r)
		local level = LEVEL[G.Level(r)]
		if r.sure + r.maybe + r.statSure + r.statMaybe == 0 then
			-- nobody needs your loot, group or solo
			t.heading = "Loot competition: " .. GREEN .. "none|r"
		else
			t.heading = "Loot competition: " .. level.color .. level.word:lower() .. "|r"
		end
		for _, m in ipairs(r.members) do
			if m.verdict or m.statVerdict then
				local what = {}
				if m.verdict then what[#what + 1] = verdictColor(m.verdict) .. armor:lower() .. "|r" end
				if m.statVerdict then what[#what + 1] = verdictColor(m.statVerdict) .. stat .. "|r" end
				t.rivals[#t.rivals + 1] = { name = m.name or "?", class = m.class, what = table.concat(what, GREY .. ", |r") }
			end
		end
		return t
	end

	-------------------------------------------------------------------------------
	-- UI: armor icon next to the leader's name
	-------------------------------------------------------------------------------

	local ICON = "Interface\\Icons\\INV_Chest_Chain" -- in its own colors
	local DISC = "Interface\\Minimap\\UI-Minimap-Background" -- round: the shape of every layer
	local BADGE_SIZE = 18 -- the size of the game's class badge on the row
	local RING_SIZE = 17  -- the colored ring, inside a thin dark edge
	local ICON_SIZE = 13  -- leaves the ring 2 wide

	local badges = setmetatable({}, { __mode = "k" })   -- row frame -> our icon frame
	local shownID = setmetatable({}, { __mode = "k" })  -- row frame -> resultID drawn
	local gen, drawnGen = 1, setmetatable({}, { __mode = "k" })

	-- Hovering the icon shows our box where the game shows its listing tooltip (see the
	-- box section below).
	local showIconBox, hideIconBox
	local function iconEnter(self) if self.id then showIconBox(self) end end
	local function iconLeave(self) hideIconBox(self) end

	local function badgeFor(row)
		local b = badges[row]
		if b then return b end
		-- a round badge like the game's class badge: a thin dark edge, a ring in the
		-- level's color, the armor icon in its own colors inside
		b = CreateFrame("Frame", nil, row)
		b:SetSize(BADGE_SIZE, BADGE_SIZE)
		b:SetFrameLevel(row:GetFrameLevel() + 2)
		local canMask = b.CreateMaskTexture ~= nil
		local function round(tex)
			if not canMask or not tex.AddMaskTexture then return nil end
			local mask = b:CreateMaskTexture()
			mask:SetTexture(DISC, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			mask:SetAllPoints(tex)
			tex:AddMaskTexture(mask)
			return mask
		end
		b.edge = b:CreateTexture(nil, "BACKGROUND")
		b.edge:SetAllPoints()
		b.edge:SetTexture(DISC)
		b.edge:SetVertexColor(0, 0, 0)
		b.ring = b:CreateTexture(nil, "BORDER")
		b.ring:SetSize(RING_SIZE, RING_SIZE)
		b.ring:SetPoint("CENTER")
		b.ring:SetColorTexture(1, 1, 1, 1) -- white, colored per level with SetVertexColor
		round(b.ring)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetSize(ICON_SIZE, ICON_SIZE)
		b.icon:SetPoint("CENTER")
		b.icon:SetTexture(ICON)
		b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b.mask = round(b.icon)
		-- hover only: a click on the icon still selects the listing
		b:EnableMouse(true)
		if b.SetMouseClickEnabled then pcall(b.SetMouseClickEnabled, b, false) end
		b:SetScript("OnEnter", iconEnter)
		b:SetScript("OnLeave", iconLeave)
		badges[row] = b
		return b
	end
	G.Badge = function(row) return badges[row] end

	-- The leader's line on the game's row (Blizzard_LFGVanilla_Browse.xml), left to right,
	-- each piece anchored to the right edge of the one before: the name (sized to its
	-- text, at most 176 wide), for a solo player "Lvl 31" and the class badge, and the
	-- new-player icon when the group welcomes new players.
	local LEADER_LINE = { "Name", "Level", "ClassIcon", "NewPlayerFriendlyIcon" }

	local function lastOnLeaderLine(row)
		local last
		for _, key in ipairs(LEADER_LINE) do
			local r = row[key]
			if type(r) == "table" and type(r.IsShown) == "function" and r:IsShown() then last = r end
		end
		return last
	end

	-- After the last piece shown on the leader's line. Anchored, not measured, so the
	-- game keeps it in place when the name or the pieces change.
	local function place(row, b)
		local anchor = lastOnLeaderLine(row) or row.ActivityName or row
		if b.anchor == anchor then return end
		b.anchor = anchor
		b:ClearAllPoints()
		if anchor == row then
			b:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 110, 3)
		else
			b:SetPoint("LEFT", anchor, "RIGHT", 4, 0)
		end
	end

	local function hideBadge(row)
		local b = badges[row]
		if b then
			iconLeave(b)
			b:Hide()
			b.id = nil
		end
	end

	-- The row's search result: Blizzard's row field, else its element data (Forever may
	-- wrap it one level deeper than Classic Era does).
	local function rowID(row)
		if type(row.resultID) == "number" then return row.resultID end
		if row.GetElementData then
			local data = try(row.GetElementData, row)
			if type(data) == "table" then
				if type(data.resultID) == "number" then return data.resultID end
				if type(data.data) == "table" and type(data.data.resultID) == "number" then return data.data.resultID end
			end
		end
		return nil
	end
	G.RowID = rowID

	-- Colors by level; black and white when the listing is delisted (you can't ask to
	-- join), as the game does with the class badge (ClassIcon:SetDesaturated(isDelisted)).
	local function paint(b, style, delisted)
		b.delisted = delisted
		b.icon:SetDesaturated(delisted)
		if delisted then
			local grey = 0.3 * style.r + 0.59 * style.g + 0.11 * style.b
			b.ring:SetVertexColor(grey, grey, grey)
		else
			b.ring:SetVertexColor(style.r, style.g, style.b)
		end
	end

	local function drawRow(row, me)
		local id = rowID(row)
		if not id or not rowsOn() then
			hideBadge(row)
			shownID[row] = nil
			return
		end
		local b = badges[row]
		if shownID[row] == id and drawnGen[row] == gen then
			if b and b:IsShown() then
				-- the game may show or hide pieces of the leader's line after we drew,
				-- or mark the row delisted
				place(row, b)
				if (row.isDelisted == true) ~= b.delisted and not b.listDelisted then
					paint(b, LEVEL[b.level], row.isDelisted == true)
				end
			end
			return
		end
		shownID[row], drawnGen[row] = id, gen
		local r = G.Evaluate(id, me)
		local level = G.Level(r)
		local style = LEVEL[level]
		if not style then hideBadge(row) return end
		b = badgeFor(row)
		b.id, b.level = id, level
		b.listDelisted = r.info.isDelisted == true -- the listing's own flag wins over the row's
		paint(b, style, b.listDelisted or row.isDelisted == true)
		place(row, b)
		b:Show()
	end

	local function eachRow(fn)
		local box = LFGBrowseFrame and LFGBrowseFrame.ScrollBox
		if not box then return end
		if box.ForEachFrame then
			local ok = pcall(box.ForEachFrame, box, fn)
			if ok then return end
		end
		local target = box.ScrollTarget
		if target then
			for _, child in ipairs({ target:GetChildren() }) do
				if child:IsShown() then fn(child) end
			end
		end
	end

	local function drawRows()
		local me = G.Me()
		eachRow(function(row) drawRow(row, me) end)
	end

	-------------------------------------------------------------------------------
	-- UI: our box, built like the game's listing tooltip (LFGBrowseSearchEntryTooltip in
	-- Blizzard_LFGVanilla_Browse): TooltipBackdropTemplate, 11 in from the sides and 10
	-- from the top and bottom, 8 between sections, a member per line with the name in its
	-- class color, the names in one column, details in the small font after them.
	--   Under the game's tooltip: exactly its width. When a rival does not fit on one
	--   line, every rival takes two (the name, then what, indented); text wraps, never
	--   cut off.
	--   Alone (hovering our icon): where the game puts its tooltip, at least 200 wide.
	-------------------------------------------------------------------------------

	local PAD_X, PAD_Y, GAP, MIN_WIDTH, LINE_H = 11, 10, 8, 200, 14
	local box, boxKey, boxIcon -- boxIcon: the icon whose hover shows the box alone

	local function ensureBox()
		if box then return box end
		box = CreateFrame("Frame", "AllExtensionsGroupLootBox", UIParent, "TooltipBackdropTemplate")
		box:SetFrameStrata("TOOLTIP")
		box:SetClampedToScreen(true)
		box:Hide()
		local function text(font)
			local fs = box:CreateFontString(nil, "ARTWORK", font)
			fs:SetJustifyH("LEFT")
			return fs
		end
		box.Heading = text("GameFontNormal")
		box.Heading:SetPoint("TOPLEFT", PAD_X, -PAD_Y)
		box.Counts = text("GameFontHighlightSmall")
		box.Counts:SetPoint("TOPLEFT", box.Heading, "BOTTOMLEFT", 0, -2)
		box.names, box.details = {}, {}
		box.text = text
		return box
	end

	local function rivalLine(i)
		if not box.names[i] then
			local name, detail = box.text("GameFontNormal"), box.text("GameFontDisableSmall")
			name:SetHeight(LINE_H)
			name:SetWordWrap(false) -- a name never wraps; it is cut only if wider than the box
			box.names[i], box.details[i] = name, detail
		end
		return box.names[i], box.details[i]
	end

	local function hideBox()
		if box then box:Hide() end
		boxKey, boxIcon = nil, nil
	end

	-- Fill the box for a listing. width: exact (under the game's tooltip), or nil to size
	-- it to the content like the game does. Returns false when there is nothing to show.
	local function fillBox(id, width)
		local t = G.Tooltip(G.Evaluate(id))
		if not t then return false end
		ensureBox()
		box.Heading:SetWidth(0)
		box.Heading:SetText(t.heading)
		box.Counts:SetWidth(0)
		box.Counts:SetText(t.counts or "")
		box.Counts:SetShown(t.counts ~= nil)
		-- the name in its class color, as in the game's member list (no class word), then
		-- what they compete for
		local nameW, detailW = 0, 0
		for i, rival in ipairs(t.rivals) do
			local name, detail = rivalLine(i)
			name:SetWidth(0)
			name:SetText(rival.name)
			local c = _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[rival.class]
			if c then name:SetTextColor(c.r, c.g, c.b) else name:SetTextColor(1, 0.82, 0) end
			detail:SetWidth(0)
			detail:SetText(rival.what)
			nameW = math.max(nameW, name:GetStringWidth())
			detailW = math.max(detailW, detail:GetStringWidth())
		end
		local contentW = math.max(box.Heading:GetStringWidth(), t.counts and box.Counts:GetStringWidth() or 0)
		if #t.rivals > 0 then contentW = math.max(contentW, nameW + 4 + detailW) end
		local w = width or math.max(math.ceil(contentW) + 2 * PAD_X, MIN_WIDTH)
		local inner = w - 2 * PAD_X
		-- nothing is cut off: what does not fit on one line wraps
		box.Heading:SetWidth(inner)
		if t.counts then box.Counts:SetWidth(inner) end
		-- one line each, names in one column (as the game lines up its members), when
		-- every rival fits; else each rival on two lines: the name, then what, indented
		local oneLine = nameW + 4 + detailW <= inner
		local top = t.counts and box.Counts or box.Heading
		local height = PAD_Y + box.Heading:GetStringHeight() + (t.counts and (2 + box.Counts:GetStringHeight()) or 0)
		for i = 1, #t.rivals do
			local name, detail = box.names[i], box.details[i]
			name:SetWidth(oneLine and nameW or math.min(name:GetStringWidth(), inner))
			name:ClearAllPoints()
			detail:ClearAllPoints()
			if i == 1 then
				name:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -GAP)
				height = height + GAP
			elseif oneLine then
				name:SetPoint("TOPLEFT", box.names[i - 1], "BOTTOMLEFT", 0, 0)
			else
				-- under the previous rival's second line, back at the names' left edge
				name:SetPoint("TOPLEFT", box.details[i - 1], "BOTTOMLEFT", -10, -3)
				height = height + 3
			end
			if oneLine then
				detail:SetWidth(math.max(inner - nameW - 4, 1))
				detail:SetPoint("LEFT", name, "RIGHT", 4, -1)
				height = height + LINE_H
			else
				detail:SetWidth(inner - 10)
				detail:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 10, 0)
				height = height + LINE_H + detail:GetStringHeight()
			end
			name:Show()
			detail:Show()
		end
		box.oneLine = oneLine
		for i = #t.rivals + 1, #box.names do
			box.names[i]:Hide()
			box.details[i]:Hide()
		end
		box:SetSize(w, math.ceil(height + PAD_Y))
		return true
	end
	G.BoxText = function()
		if not box or not box:IsShown() then return nil end
		local parts = { box.Heading:GetText() or "", box.Counts:IsShown() and box.Counts:GetText() or "" }
		for i, name in ipairs(box.names) do
			if name:IsShown() then parts[#parts + 1] = (name:GetText() or "") .. " " .. (box.details[i]:GetText() or "") end
		end
		return table.concat(parts, "\n")
	end

	-- Hovering our icon: the box alone, where the game puts its listing tooltip.
	function showIconBox(icon)
		local row = icon:GetParent()
		if not fillBox(icon.id, nil) then hideBox() return end
		boxKey, boxIcon = "icon:" .. icon.id .. ":" .. gen, icon
		box:ClearAllPoints()
		box:SetPoint("TOPLEFT", row, "TOPRIGHT", 8, 38)
		box:Show()
	end

	function hideIconBox(icon)
		if boxIcon == icon then hideBox() end
	end

	local function hoveredRow()
		local found
		eachRow(function(row)
			if not found and rowID(row) and row:IsVisible() and row:IsMouseOver() then found = row end
		end)
		return found
	end

	local function updateBox()
		if boxIcon then
			-- the icon's own box: redraw when the listing changes, drop it with the icon
			if not boxIcon:IsVisible() or not boxIcon.id then hideBox() return end
			if boxKey ~= "icon:" .. boxIcon.id .. ":" .. gen then showIconBox(boxIcon) end
			return
		end
		local tip = _G.LFGBrowseSearchEntryTooltip
		if not boxOn() or not tip or not tip:IsVisible() then hideBox() return end
		local row = hoveredRow()
		if not row then hideBox() return end
		local id = rowID(row)
		-- the game sizes its tooltip per listing: match its width whenever it changes
		local width = math.floor(tip:GetWidth() + 0.5)
		local key = "under:" .. id .. ":" .. gen .. ":" .. width
		if boxKey == key and box and box:IsShown() then return end
		if not fillBox(id, width) then hideBox() return end
		boxKey = key
		box:ClearAllPoints()
		box:SetPoint("TOPLEFT", tip, "BOTTOMLEFT", 0, -2)
		box:Show()
	end

	-------------------------------------------------------------------------------
	-- Wiring
	-------------------------------------------------------------------------------

	local driver -- names us to the list's "row filled" callback
	local attached = false
	local elapsedRows, elapsedTip = 0, 0

	local function invalidate()
		gen = gen + 1
	end
	G.Invalidate = invalidate

	-- The game fills a row with a listing, also when scrolling reuses the row for another
	-- one: redraw it at once, so the icon follows the new leader's name instead of
	-- catching up on the next timer tick.
	local function onRowInit(a, b)
		local row = a
		if row == driver or type(row) ~= "table" or not row.GetObjectType then row = b end
		if type(row) ~= "table" or not row.GetObjectType then return end
		shownID[row] = nil
		drawRow(row, G.Me())
		local icon = badges[row]
		if icon and boxIcon == icon then
			if icon:IsShown() and icon.id then showIconBox(icon) else hideBox() end
		end
	end

	local function onUpdate(elapsed)
		local frame = LFGBrowseFrame
		if not frame or not frame:IsVisible() then
			if box and box:IsShown() then hideBox() end
			return
		end
		elapsedRows = elapsedRows + elapsed
		elapsedTip = elapsedTip + elapsed
		if elapsedRows >= 0.2 then
			elapsedRows = 0
			drawRows()
		end
		if elapsedTip >= 0.05 then
			elapsedTip = 0
			updateBox()
		end
	end

	-- f: the handle of the feature below. Hooks and the timer made through it stop by
	-- themselves while the feature is off.
	local function attach(f)
		if attached or not LFGBrowseFrame then return end
		attached = true
		local tip = _G.LFGBrowseSearchEntryTooltip
		if tip and tip.HookScript then
			-- the game's tooltip goes when the mouse moves onto our icon: keep the icon's box
			f:HookScript(tip, "OnHide", function() if not boxIcon then hideBox() end end)
			f:HookScript(tip, "OnShow", function() if not boxIcon then boxKey = nil updateBox() end end)
		end
		-- the timer stays as the fallback when the game has no such callback
		local list, util = LFGBrowseFrame.ScrollBox, _G.ScrollUtil
		if list and util and type(util.AddInitializedFrameCallback) == "function" then
			pcall(util.AddInitializedFrameCallback, list, f:Guard(onRowInit), driver, false)
		end
		f:OnUpdate(onUpdate)
	end

	-- 1.0.0 kept these switches in the module's own table. Each one is a starting state, once.
	local function was(key)
		local value = M.data[key]
		M.data[key] = nil
		return value ~= false
	end

	M:Feature({
		id = "group-loot",
		label = "Loot competition in the Group Finder",
		desc = "Shows who in a listing needs or may need the same loot as you.",
		tip = "Your class counts for armor, as does a match on both armor type and main stat. For rings, necks, cloaks, trinkets, and weapons, either your class or a shared main stat counts. A main stat match is tentative if either player has several main stats. Weapon types are ignored.",
		default = was("groupLoot"),
		conflicts = { "GroupFinderLoot" },
		start = function(f)
			driver = CreateFrame("Frame")
			f:Event("ADDON_LOADED", function(_, addon)
				if addon == BLIZZ_ADDON then attach(f) end
			end)
			f:OnLogin(function() attach(f) end)
			-- a listing changed, or your level, group or roles changed
			f:Events({
				"PLAYER_LEVEL_UP", "GROUP_ROSTER_UPDATE", "LFG_LIST_ROLE_UPDATE", "LFG_LIST_SEARCH_RESULT_UPDATED",
				"LFG_LIST_SEARCH_RESULTS_RECEIVED", "PLAYER_ROLES_ASSIGNED",
			}, invalidate)
			attach(f) -- the Group Finder may be loaded already
		end,
		on = invalidate,
		off = function()
			eachRow(function(row)
				hideBadge(row)
				shownID[row] = nil
			end)
			hideBox()
		end,
	})

	M:Feature({
		id = "group-loot-icon",
		needs = "group-loot",
		label = "Armor icon next to the leader",
		desc = "Shows a colored ring for loot competition and details when you hover.",
		default = was("groupLootRows"),
		on = function()
			showRows = true
			invalidate()
		end,
		off = function()
			showRows = false
			invalidate()
			drawRows() -- the icons go now, not at the next timer tick
		end,
	})

	M:Feature({
		id = "group-loot-tooltip",
		needs = "group-loot",
		label = "Loot competition under the listing tooltip",
		desc = "Shows who competes for the same loot as you and what they compete for.",
		default = was("groupLootTooltip"),
		on = function() showBox = true end,
		off = function()
			showBox = false
			if not boxIcon then hideBox() end
		end,
	})
end
