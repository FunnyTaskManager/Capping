local Capping = Capping
local self = Capping
local L = CappingLocale
CappingLocale = nil  -- remove global reference
local _G = getfenv(0)

local pname
local floor = math.floor
local strmatch, strlower, pairs, format, tonumber = strmatch, strlower, pairs, format, tonumber
local UnitIsEnemy, UnitName, GetTime, SendAddonMessage = UnitIsEnemy, UnitName, GetTime, SendAddonMessage
local GetWorldStateUIInfo = GetWorldStateUIInfo
local assaulted, claimed, defended, taken = L["has assaulted"], L["claims the"], L["has defended the"], L["has taken the"]

local function GroupUnit(index)
	if IsInRaid() then return "raid"..index end
	return index == 1 and "player" or "party"..(index - 1)
end

local function IsMember(sender)
	if not sender or sender == pname then return false end
	local raid = IsInRaid()
	for i = 1, GetNumGroupMembers() do
		local unit = GroupUnit(i)
		local name, realm = UnitName(unit)
		local rosterName = raid and GetRaidRosterInfo(i)
		if sender == rosterName or (name and (sender == name or (realm and realm ~= "" and sender == name.."-"..realm))) then
			return not UnitIsUnit(unit, "player")
		end
	end
	return false
end

local GetBattlefieldScore, GetNumBattlefieldScores = GetBattlefieldScore, GetNumBattlefieldScores
local function GetClassByName(name, faction)  -- retrieves a player's class by name
	for i = 1, GetNumBattlefieldScores(), 1 do
		local iname, _, _, _, _, ifaction, _, _, iclass, _, _ = GetBattlefieldScore(i)
		if ifaction == faction and gsub(iname or "blah", "-(.+)", "") == name then
			return iclass
		end
	end
end

local classcolor = { }
for class, color in pairs(CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS) do
	classcolor[class] = format("%02x%02x%02x", color.r * 255, color.g * 255, color.b * 255)
end
if CUSTOM_CLASS_COLORS then
	CUSTOM_CLASS_COLORS:RegisterCallback(function()
		for class, color in pairs(CUSTOM_CLASS_COLORS) do
			classcolor[class] = format("%02x%02x%02x", color.r * 255, color.g * 255, color.b * 255)
		end
	end)
end

local SetupAssault, GetIconData, nodestates
do  -- POI handling
	local GetNumMapLandmarks, GetMapLandmarkInfo = GetNumMapLandmarks, GetMapLandmarkInfo
	local ntime, skipkeep
	local poicons = { -- textures used on worldmap { al, ar, at, ab,   hl, hr, ht, hb,   neutral, ally, ally half, horde, horde half
		symbol = { 46, nil, nil, nil,   48, nil, nil, nil, },
		flag = { 43, nil, nil, nil,   44, nil, nil, nil, },
		graveyard = { 4, nil, nil, nil,  14, nil, nil, nil,   8, 15, 4, 13, 14, },
		tower = { 9, nil, nil, nil,   12, nil, nil, nil,   6, 11, 9, 10, 12, },
		farm = { 32, nil, nil, nil,   34, nil, nil, nil,   31, 33, 32, 35, 34, },
		blacksmith = { 27, nil, nil, nil,   29, nil, nil, nil,   26, 28, 27, 30, 29, },
		mine = { 17, nil, nil, nil,   19, nil, nil, nil,   16, 18, 17, 20, 19, },
		stables = { 37, nil, nil, nil,   39, nil, nil, nil,   36, 38, 37, 40, 39, },
		lumbermill = { 22, nil, nil, nil,   24, nil, nil, nil,   21, 23, 22, 25, 24, },
		workshop = { 137, nil, nil, nil,   139, nil, nil, nil,   135, 136, 137, 138, 139, },
		hangar = { 142, nil, nil, nil,   144, nil, nil, nil,   140, 141, 142, 143, 144, },
		docks = { 147, nil, nil, nil,   149, nil, nil, nil,   145, 146, 147, 148, 149, },
		refinery = { 152, nil, nil, nil,   154, nil, nil, nil,   150, 151, 152, 153, 154, },
		path = { "Interface\\Minimap\\POIIcons", },
	}
	for k, v in pairs(poicons) do
		if k ~= "path" then
			if k ~= "tower" then
				v[1], v[2], v[3], v[4] = GetPOITextureCoords(v[1])
				v[5], v[6], v[7], v[8] = GetPOITextureCoords(v[5])
			else
				v[2], v[1], v[3], v[4] = GetPOITextureCoords(v[1])
				v[6], v[5], v[7], v[8] = GetPOITextureCoords(v[5])
			end
		end
	end
	--[[local m = UIParent:CreateTexture(nil, "OVERLAY")
	m:SetTexture("Interface\\Minimap\\POIIcons")
	m:SetPoint("CENTER")
	m:SetWidth(256)
	m:SetHeight(256)]]--

	local path = poicons.path
	Capping.iconpath = path
	GetIconData = function(faction, name)
		local t = poicons[name or "symbol"] or poicons.symbol
		if faction == "horde" then
			path[2], path[3], path[4], path[5] = t[5], t[6], t[7], t[8]
		else
			path[2], path[3], path[4], path[5] = t[1], t[2], t[3], t[4]
		end
		return path
	end
	local function getnodetype(tindex)
		for k, v in pairs(poicons) do
			if v[9] and (not skipkeep or k ~= "tower") and (tindex == v[9] or tindex == v[10] or tindex == v[11] or tindex == v[12] or tindex == v[13]) then
				return k..tindex
			end
		end
		return "none"
	end
	SetupAssault = function(bgcaptime, nokeep)
		ntime = bgcaptime  -- cap time
		skipkeep = nokeep  -- workaround for IoC keep
		nodestates = { }
		local area = C_Map.GetBestMapForUnit("player")
		for i = 1, GetNumMapLandmarks(area) do
			local name, _, ti = GetMapLandmarkInfo(i, area)
			if name and ti then nodestates[name] = getnodetype(ti) end
		end
		Capping:RegisterTempEvent("WORLD_MAP_UPDATE")
	end
	-----------------------------------
	function Capping:WORLD_MAP_UPDATE()
	-----------------------------------
		local area = C_Map.GetBestMapForUnit("player")
		for i = 1, GetNumMapLandmarks(area) do
			local name, _, ti = GetMapLandmarkInfo(i, area)
			local ns = nodestates[name]
			if name and ti and not ns then
				nodestates[name] = getnodetype(ti)
			elseif ti and ns and ns ~= "none" then
				local nodetype, prevstate = strmatch(ns, "(%a+)(%d+)")
				if tonumber(prevstate) ~= ti then
					if ti == poicons[nodetype][11] then
						self:StartBar(name, ntime, ntime, GetIconData("alliance", nodetype), "alliance")
						if nodetype == "workshop" then  -- reset siege engine timer
							self:StopBar(GetSpellInfo(56661), nil)
						end
					elseif ti == poicons[nodetype][13] then
						self:StartBar(name, ntime, ntime, GetIconData("horde", nodetype), "horde")
						if nodetype == "workshop" then  -- reset siege engine timer
							self:StopBar(GetSpellInfo(56661), nil)
						end
					else
						self:StopBar(name)
					end
					nodestates[name] = nodetype..ti
				end
			end
		end
	end
	function Capping:TestNode(ntype, faction)
		self:StartBar("Test", 20, 20, GetIconData(faction, ntype), faction)
	end
end

-----------------------------------------------------------
local carrierButtons = {}
local function RefreshCarrier(button)
	if InCombatLockdown() then return end
	if button:GetAttribute("state-capping") == "combat" then button:SetAttribute("state-capping", nil) end
	local name = button.car
	button:SetAttribute("macrotext", name and "/targetexact [nocombat] "..name or "")
	button:SetShown(name ~= nil)
end

function Capping:CarrierName(text)
	if type(text) ~= "string" then return end
	local name = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("^|3%-1%((.-)%)$", "%1")
	if #name <= 128 and name:match("^[%a\128-\255][%a%d\128-\255'%-]*$") then return name end
end

function Capping:SetCarrierTarget(button, name)
	button.car = name
	button.display:SetShown(name ~= nil)
	RefreshCarrier(button)
end

function Capping:ClearCarrierTargets()
	for _, button in ipairs(carrierButtons) do
		self:SetCarrierTarget(button, nil)
	end
end

function Capping:CreateCarrierButton(name, w, h, postclick)  -- create common secure button
-----------------------------------------------------------
	self.CarrierOnEnter = self.CarrierOnEnter or function(this)
		if not this.car then return end
		local c = self.db.colors[strlower(this.faction)] or self.db.colors.info1
		this:SetBackdropColor(c.r, c.g, c.b, 0.4)
	end
	self.CarrierOnLeave = self.CarrierOnLeave or function(this)
		this:SetBackdropColor(0, 0, 0, 0)
	end
	local b = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate,SecureHandlerStateTemplate")
	b:SetWidth(w)
	b:SetHeight(h)
	b:RegisterForClicks("LeftButtonUp")
	b:SetAttribute("useOnKeyDown", false)
	b:SetAttribute("type1", "macro")
	b:SetAttribute("_onstate-capping", [[
		if newstate == "combat" then
			self:SetAttribute("macrotext", "")
			self:Hide(true)
		end
	]])
	RegisterStateDriver(b, "capping", "[combat] combat; peace")
	b:RegisterEvent("PLAYER_REGEN_ENABLED")
	b:SetScript("OnEvent", RefreshCarrier)
	b.display = CreateFrame("Frame", nil, UIParent)
	b.display:SetAllPoints(b)
	b.display:EnableMouse(false)
	carrierButtons[#carrierButtons + 1] = b
	self:SetCarrierTarget(b, nil)
	b:SetBackdrop(self.backdrop)
	b:SetBackdropColor(0, 0, 0, 0)
	b:SetScript("PostClick", function(button, mouse)
		if mouse == "LeftButton" and button.car and button:IsShown() and not InCombatLockdown() then postclick(button) end
	end)
	b:SetScript("OnEnter", self.CarrierOnEnter)
	b:SetScript("OnLeave", self.CarrierOnLeave)
	return b
end

-- initialize or update a final score estimation bar (AB and EotS uses this)
local NewEstimator
do
	local ascore, atime, abases, hscore, htime, hbases, updatetime, currentbg
	NewEstimator = function(bg)  -- resets estimator and sets new battleground
		if Capping.bgprofile then return end
		if not Capping.UPDATE_WORLD_STATES then
			local f2 = L["Final: %d - %d"]
			local lookup = {
				[1] = { [0] = 0, [1] = 0.8333, [2] = 1.1111, [3] = 1.6667, [4] = 3.3333, [5] = 30, }, -- ab
				[2] = { [0] = 0, [1] = 0.5, [2] = 1, [3] = 2.5, [4] = 5, }, -- eots
				[3] = L["Bases: (%d+)  Resources: (%d+)/(%d+)"],  -- ab
				[4] = L["Bases: (%d+)  Victory Points: (%d+)/(%d+)"],  -- eots
			}
			local function getlscore(ltime, pps, currentscore, maxscore, awin)  -- estimate loser's final score
				if currentbg == 1 then  -- AB
					ltime = 10 * floor((ltime * pps + currentscore + 5) * 0.1)
					ltime = (ltime < maxscore and ltime) or (maxscore - 10)
				else  -- EotS
					ltime = floor(ltime * pps + currentscore + 0.5)
					ltime = (ltime < maxscore and ltime) or (maxscore - 1)
				end
				return (awin and format(f2, maxscore, ltime)) or format(f2, ltime, maxscore)
			end
			--------------------------------------
			function Capping:UPDATE_WORLD_STATES()
			--------------------------------------
				local currenttime = GetTime()
				
				local _, _, _, text3 = GetWorldStateUIInfo(currentbg)
				local base, score, smax = strmatch(text3 or "", lookup[2 + currentbg])
				local ABases, AScore, MaxScore = tonumber(base), tonumber(score), tonumber(smax) or 2000
				
				_, _, _, text3 = GetWorldStateUIInfo(currentbg + 1)
				base, score, smax = strmatch(text3 or "", lookup[2 + currentbg])
				local HBases, HScore = tonumber(base), tonumber(score)
				
				if ABases and HBases then
					abases, hbases = ABases, HBases
					if ascore ~= AScore then
						ascore, atime, updatetime = AScore, currenttime, true
					end
					if hscore ~= HScore then
						hscore, htime, updatetime = HScore, currenttime, true
					end
				end
				
				if not updatetime then return end
				updatetime = nil

				local apps, hpps = lookup[currentbg][abases], lookup[currentbg][hbases]
				-- timeTilFinal = ((remainingScore) / scorePerSec) - (timeSinceLastUpdate)
				local ATime = ((MaxScore - ascore) / apps) - (currenttime - atime)
				local HTime = ((MaxScore - hscore) / hpps) - (currenttime - htime)
				
				local f = self:GetBar("EstFinal")
				local elapsed = (f and f:IsShown() and (f.duration - f.remaining)) or 0
				if HTime < ATime then  -- Horde is winning
					self:StartBar("EstFinal", HTime + elapsed, HTime, GetIconData("horde", "symbol"), "horde", nil, nil, getlscore(HTime, apps, ascore, MaxScore))
				else  -- Alliance is winning
					self:StartBar("EstFinal", ATime + elapsed, ATime, GetIconData("alliance", "symbol"), "alliance", nil, nil, getlscore(ATime, hpps, hscore, MaxScore, true))
				end
			end
		end
		currentbg, updatetime, ascore, atime, abases, hscore, htime, hbases = bg, nil, 0, 0, 0, 0, 0, 0
		Capping:RegisterTempEvent("UPDATE_WORLD_STATES")
	end
end


------------------------------------------------ Arathi Basin -----------------------------------------------------
function Capping:StartAB()
--------------------------
	SetupAssault(62)
	NewEstimator(1)
end


------------------------------------------------ Alterac Valley ---------------------------------------------------
function Capping:StartAV()
--------------------------
	if not self.AVSync then
		pname = pname or UnitName("player")
		---------------------------
		function Capping:AVQuests(event)
		---------------------------
			if not self.db.avquest then return end
			local target = UnitName("npc") or UnitName("target")
			local smith = target == L["Smith Regzar"] or target == L["Murgot Deepforge"]
			if not smith and target ~= L["Primalist Thurloga"] and target ~= L["Arch Druid Renferal"]
				and target ~= L["Stormpike Ram Rider Commander"] and target ~= L["Frostwolf Wolf Rider Commander"] then return end
			if event == "GOSSIP_SHOW" then
				if smith then
					-- Open Quest to Smith or Murgot
					if GetGossipOptions() and strmatch(GetGossipOptions(), L["Upgrade to"] ) then
						SelectGossipOption(1)
					elseif GetItemCount(17422) >= 20 then -- Armor Scraps 17422
						SelectGossipAvailableQuest(1)
					end
				elseif target == L["Primalist Thurloga"] then
					local num = GetItemCount(17306) -- Stormpike Soldier's Blood 17306
					if num >= 5 then
						SelectGossipAvailableQuest(2)
					elseif num > 0 then
						SelectGossipAvailableQuest(1)
					end
				elseif target == L["Arch Druid Renferal"] then
					local num = GetItemCount(17423) -- Storm Crystal 17423
					if num >= 5 then
						SelectGossipAvailableQuest(2)
					elseif num > 0 then
						SelectGossipAvailableQuest(1)
					end
				elseif target == L["Stormpike Ram Rider Commander"] then
					if GetItemCount(17643) > 0 then -- Frost Wolf Hide 17643
						SelectGossipAvailableQuest(1)
					end
				elseif target == L["Frostwolf Wolf Rider Commander"] then
					if GetItemCount(17642) > 0 then -- Alterac Ram Hide 17642
						SelectGossipAvailableQuest(1)
					end
				end
			end
			if event == "QUEST_PROGRESS" then
				if IsQuestCompletable() then
					CompleteQuest()
				end
			elseif event == "QUEST_COMPLETE" then
				GetQuestReward(0)
			end
		end

		------------------------------------------------------
		function Capping:AVSync(prefix, message, chan, sender)
		------------------------------------------------------
			if prefix ~= "cap" or type(sender) ~= "string" or sender == pname or type(message) ~= "string" or #message > 255 then return end
			if chan ~= "INSTANCE_CHAT" and chan ~= "BATTLEGROUND" and chan ~= "WHISPER" then return end
			if not IsMember(sender) then return end
			local now = GetTime()
			local function ValidTimer(name, duration, elapsed, color)
				if not name or not duration or not elapsed or duration <= 0 or elapsed < 0 or elapsed >= duration then return false end
				if color ~= "alliance" and color ~= "horde" and color ~= "info2" then return false end
				if name == L["Ivus begins moving"] or name == L["Lokholar begins moving"] then return duration <= 600 end
				return nodestates and nodestates[name] and nodestates[name] ~= "none" and duration <= math.max(245, self.bgprofile and self.bgprofile.capture or 245) and color ~= "info2"
			end
			if message == "r" then
				self.avSyncReplyTimes = self.avSyncReplyTimes or { }
				if self.avSyncReplyTimes[sender] and now - self.avSyncReplyTimes[sender] < 5 then return end
				self.avSyncReplyTimes[sender] = now
				for value, color in pairs(Capping.activebars) do
					local f = Capping:GetBar(value)
					if f and f:IsShown() and ValidTimer(value, f.duration, f.duration - f.remaining, color) then
						SendAddonMessage("cap", format("%s@%d@%d@%s", value, f.duration, f.duration - f.remaining, color), "WHISPER", sender)
					end
				end
			else
				local name, duration, elapsed, color = strmatch(message, "^(.+)@(%d+)@(%d+)@(%a+)$")
				duration, elapsed = tonumber(duration), tonumber(elapsed)
				if not ValidTimer(name, duration, elapsed, color) then return end
				if not self.avSyncReceiveTime or now - self.avSyncReceiveTime >= 1 then
					self.avSyncReceiveTime, self.avSyncReceiveCount = now, 0
				end
				if self.avSyncReceiveCount >= 20 then return end
				self.avSyncReceiveCount = self.avSyncReceiveCount + 1
				local f = self:GetBar(name)
				if name and elapsed and (not f or not f:IsShown()) then
					local icon
					if name == L["Ivus begins moving"] then
						icon = "Interface\\Icons\\Spell_Nature_NaturesBlessing"
					elseif name == L["Lokholar begins moving"] then
						icon = "Interface\\Icons\\Spell_Frost_Glacier"
					else
						icon = GetIconData(color, strmatch(nodestates[name] or "symbol0", "(%a+)(%d+)") or "symbol")
					end
					self:StartBar(name, duration, duration - elapsed, icon, color)
				end
			end
		end
		-------------------------
		function Capping:SyncAV()
		-------------------------
			SendAddonMessage("cap", "r", "INSTANCE_CHAT")
		end
	end
	
	SetupAssault(self.bgprofile and self.bgprofile.capture or 245)
	self:RegisterTempEvent("GOSSIP_SHOW", "AVQuests")
	self:RegisterTempEvent("QUEST_PROGRESS", "AVQuests")
	self:RegisterTempEvent("QUEST_COMPLETE", "AVQuests")

	self:RegisterTempEvent("CHAT_MSG_ADDON", "AVSync")
	self:SyncAV()
end


local ef, ResetCarrier
function Capping:GetEotSFlagChange(text)
	if type(text) ~= "string" then return end
	local name = strmatch(text, L["^(.+) has taken the flag!"])
	if name == "L'Alliance" then return false, true end
	if name then return self:CarrierName(name) or false end
	if strmatch(text, L["dropped"]) then return false end
	if strmatch(text, L["captured the"]) or strmatch(text, taken) then return false, true end
end
------------------------------------------------ Eye of the Storm -------------------------------------------------
function Capping:StartEotS()
----------------------------
	if not ef then
		local eficon, eftext, carrier, cclass
		-- handles secure stuff
		local function SetEotSCarrierAttribute()
			ef:SetAlpha(1)
			ef:SetFrameStrata("HIGH")
			ef:ClearAllPoints()
			local right = AlwaysUpFrame1 and AlwaysUpFrame1:GetRight()
			local bottom = AlwaysUpFrame1 and AlwaysUpFrame1:GetBottom()
			if right and bottom then
				ef:SetPoint("LEFT", UIParent, "BOTTOMLEFT", right - 14, bottom + 8.5)
			else
				ef:SetPoint("TOP", UIParent, "TOP", 0, -70)
			end
			ef.display:SetFrameStrata("HIGH")
		end
		-- resets carrier display
		ResetCarrier = function(captured)
			carrier, ef.faction = nil, nil
			self:SetCarrierTarget(ef, nil)
			eftext:SetText("")
			eficon:Hide()
			if captured then
			local duration = self.bgprofile and self.bgprofile.flagRespawn or 9
			self:StartBar(L["Flag respawns"], duration, duration, GetIconData(strlower(UnitFactionGroup("player")), "flag"), "info2")
			end
			self:CheckCombat(SetEotSCarrierAttribute)
		end
		local function CarrierOnClick(this)
			if IsControlKeyDown() and carrier then
				SendChatMessage(format(L["%s's flag carrier: %s (%s)"], this.faction, carrier, cclass or UNKNOWN), "INSTANCE_CHAT")
			end
		end
		-- parse battleground messages
		local function EotSFlag(a1, faction)
			local name, captured = self:GetEotSFlagChange(a1)
			if name == nil then return end
			if not name then ResetCarrier(captured) return end
			carrier = name
			cclass = GetClassByName(carrier, faction)
			ef.faction = (faction == 0 and _G.FACTION_HORDE) or _G.FACTION_ALLIANCE
			eftext:SetFormattedText("|cff%s%s|r", classcolor[cclass or "PRIEST"] or classcolor.PRIEST, carrier)
			eficon:SetTexture((faction == 0 and "Interface\\WorldStateFrame\\HordeFlag") or "Interface\\WorldStateFrame\\AllianceFlag")
			eficon:Show()
			self:SetCarrierTarget(ef, carrier)
			self:CheckCombat(SetEotSCarrierAttribute)
		end
		--------------------------------
		function Capping:HFlagUpdate(a1)
		--------------------------------
			EotSFlag(a1, 0)
		end
		--------------------------------
		function Capping:AFlagUpdate(a1)
		--------------------------------
			EotSFlag(a1, 1)
		end
		
		ef = self:CreateCarrierButton("CappingEotSFrame", 132, 18, CarrierOnClick)
		eficon = ef.display:CreateTexture(nil, "ARTWORK")  -- flag icon
		eficon:SetPoint("TOPLEFT", ef, "TOPLEFT", 0, 1)
		eficon:SetPoint("BOTTOMRIGHT", ef, "BOTTOMLEFT", 20, -1)

		eftext = self:CreateText(ef.display, 13, "LEFT", eficon, 22, 0, ef, 0, 0)  -- carrier text
		ef.text = eftext

		self:AddFrameToHide(ef)  -- add to the tohide list to hide when bg is over
	end
	
	ResetCarrier()
	
	-- setup for final score estimation (2 for EotS)
	NewEstimator(2)
	self:RegisterTempEvent("CHAT_MSG_BG_SYSTEM_HORDE", "HFlagUpdate")
	self:RegisterTempEvent("CHAT_MSG_BG_SYSTEM_ALLIANCE", "AFlagUpdate")
end


------------------------------------------------ Isle of Conquest --------------------------------------
function Capping:StartIoC()
---------------------------
	if not self.HIoCAssault then
		pname = pname or UnitName("player")
		local siege = GetSpellInfo(56661)
		local damaged, _, siegeicon = GetSpellInfo(67323)
		local nodes = { L["Alliance Keep"], L["Horde Keep"], }
		local function IoCAssault(text, faction)
			text = strlower(text)
			for _, value in ipairs(nodes) do
				if strmatch(text, strlower(value)) then
					if strmatch(text, assaulted) then
						local duration = self.bgprofile and self.bgprofile.capture or 62
						return self:StartBar(value, duration, duration, GetIconData(faction, "tower"), faction)
					elseif strmatch(text, defended) or strmatch(text, taken) or strmatch(text, claimed) then
						return self:StopBar(value)
					end
				end
			end
		end
		--------------------------------
		function Capping:HIoCAssault(a1)
		--------------------------------
			IoCAssault(a1, "horde")
		end
		--------------------------------
		function Capping:AIoCAssault(a1)
		--------------------------------
			IoCAssault(a1, "alliance")
		end
		-------------------------------------------------------
		function Capping:IoCSync(prefix, message, chan, sender)  -- only sync for siege engine timer
		-------------------------------------------------------
			if type(sender) ~= "string" or sender == pname or type(message) ~= "string" or #message > 255 then return end
			if chan ~= "INSTANCE_CHAT" and chan ~= "BATTLEGROUND" and chan ~= "RAID" and chan ~= "WHISPER" then return end
			if prefix ~= "cap" and prefix ~= "Cap" and prefix ~= "DBMv4-Mod" then return end
			if not IsMember(sender) then return end
			if prefix == "cap" or prefix == "Cap" then
				local f = self:GetBar(siege)
				if (not f or not f:IsShown()) and message then
					local faction, remain = strmatch(message, "^([ah])(%d+)$")
					faction = (faction == "a" and "alliance") or (faction == "h" and "horde")
					remain = (remain == "1" and 183) or (remain == "2" and 92) or tonumber(remain or 0) or 0
					if faction and remain > 0 and remain <= 183 then
						self:StartBar(siege, 183, remain, siegeicon, faction)
					end
				end
			elseif prefix == "DBMv4-Mod" then
				local isle, _, remain, faction = strsplit("\t", message)
				if isle == "IsleofConquest" then
					remain = (remain == "SEStart" and 183) or (remain == "SEHalfway" and 92) or nil
					faction = faction and strlower(faction)
					if remain and (faction == "alliance" or faction == "horde") then
						self:StartBar(siege, 183, remain, siegeicon, faction)
					end
				end
			end
		end
		------------------------------------
		function Capping:SiegeEngine(a1, a2)
		------------------------------------
			if a1 and a2 then  -- check npc yells
				if strmatch(a1, L["seaforium bombs"]) or strmatch(a1, L["It's broken"]) then
					local faction = (strmatch(a2, L["Goblin"]) and "horde") or "alliance"
					self:StartBar(siege, 183, 183, siegeicon, faction)
					SendAddonMessage("cap", faction == "alliance" and "a1" or "h1", "INSTANCE_CHAT")
				elseif strmatch(a1, L["halfway"]) then
					local faction = (strmatch(a2, L["Goblin"]) and "horde") or "alliance"
					self:StartBar(siege, 183, 92, siegeicon, faction)
					SendAddonMessage("cap", faction == "alliance" and "a2" or "h2", "INSTANCE_CHAT")
				end
			else  -- check target
				local name, _, icon, _, _, duration, endtime = UnitBuff("target", 1)
				if name == damaged and endtime then
					local remain, faction = endtime - GetTime(), strlower(UnitFactionGroup("target"))
					if remain < 5 then return end
					self:StartBar(siege, 183, remain, siegeicon, faction)
					SendAddonMessage("Cap", format("%s%d", strsub(faction, 1, 1), remain), "INSTANCE_CHAT")
				end
			end
		end
	end
	SetupAssault(self.bgprofile and self.bgprofile.capture or 62, true)
	self:RegisterTempEvent("CHAT_MSG_BG_SYSTEM_HORDE", "HIoCAssault")
	self:RegisterTempEvent("CHAT_MSG_BG_SYSTEM_ALLIANCE", "AIoCAssault")
	self:RegisterTempEvent("CHAT_MSG_MONSTER_YELL", "SiegeEngine")
	--self:RegisterTempEvent("PLAYER_TARGET_CHANGED", "SiegeEngine")
	self:RegisterTempEvent("CHAT_MSG_ADDON", "IoCSync")
end


------------------------------------------------ Warsong Gulch ----------------------------------------------------
function Capping:StartWSG()
---------------------------
	if not self.WSGBulk then  -- init some data and create carrier frames
		local wsgicon, playerfaction, prevtime
		local af, aftext, aftexthp, acarrier, aclass
		local hf, hftext, hftexthp, hcarrier, hclass
		local ahealth, hhealth = 0, 0
		local elap, found, synctime = 0, 0, 0
		local unknownhp = "|cff777777??%|r"
		pname = pname or UnitName("player")
		
		-- props to "Fedos" and the ICU mod
		-- updates a carrier's frame secure stuff, button will be slightly transparent if button cannot update (in combat)
		local function SetWSGCarrierAttribute()
			af:SetAlpha(1)
			--af:SetPoint("LEFT", UIParent, "BOTTOMLEFT", AlwaysUpFrame2:GetRight() + 38, AlwaysUpFrame2:GetTop())
			af:SetPoint("LEFT", UIParent, "BOTTOMLEFT", WorldStateTopCenterFrameLeftBar:GetLeft() - 38, WorldStateTopCenterFrameLeftBar:GetBottom() - 32)
			hf:SetAlpha(1)
			hf:SetPoint("LEFT", UIParent, "BOTTOMLEFT", WorldStateTopCenterFrameRightBar:GetLeft(), WorldStateTopCenterFrameRightBar:GetBottom() - 32)
		end
		local function SetCarrier(faction, carrier, class)  -- setup carrier frames
			carrier = self:CarrierName(carrier)
			if not faction or faction == 0 then
				hcarrier, hclass = carrier, class
				self:SetCarrierTarget(hf, carrier)
				hftext:SetFormattedText("|cff%s%s|r", classcolor[class or "PRIEST"] or classcolor.PRIEST, carrier or "")
				hhealth = 0
				hftexthp:SetText((carrier and unknownhp) or "")
			end
			if not faction or faction == 1 then
				acarrier, aclass = carrier, class
				self:SetCarrierTarget(af, carrier)
				aftext:SetFormattedText("|cff%s%s|r", classcolor[class or "PRIEST"] or classcolor.PRIEST, carrier or "")
				ahealth = 0
				aftexthp:SetText((carrier and unknownhp) or "")
			end
			Capping:CheckCombat(SetWSGCarrierAttribute)
		end
		local function UpdateHealth(faction, u, synchp)  -- Carrier's health text formatting
			if faction == "Alliance" then
				if not acarrier then return end
				local ahealth_before = ahealth
				ahealth = synchp or min(floor(100 * UnitHealth(u)/UnitHealthMax(u)), 100)
				aftexthp:SetFormattedText("|cff%s%d%%|r", (ahealth < ahealth_before and "ff2222") or "dddddd", ahealth)
				return ahealth
			else
				if not hcarrier then return end
				local hhealth_before = hhealth
				hhealth = synchp or min(floor(100 * UnitHealth(u)/UnitHealthMax(u)), 100)
				hftexthp:SetFormattedText("|cff%s%d%%|r", (hhealth < hhealth_before and "ff2222") or "dddddd", hhealth)
				return hhealth
			end
		end
		local function ScanRaid(friendcarrier, enemycarrier, enemyfaction, enemytext)  -- function to get carriers' health
			local efound, ffound
			for i = 1, GetNumGroupMembers(), 1 do
				-- scan each raid member's target to check for enemy carrier's health
				if enemycarrier and not efound then
					local t = GroupUnit(i).."target"
					if UnitIsEnemy(t, "player") and UnitName(t) == enemycarrier then
						local hp = UpdateHealth(enemyfaction, t, nil)
						found, efound = 0, true
						if synctime + 1.5 < GetTime() then
							SendAddonMessage("cap", hp, "INSTANCE_CHAT")
							synctime = GetTime()
						end
					end
				end
				-- scan own raid to get own carrier's health
				if friendcarrier and not ffound and UnitName(GroupUnit(i)) == friendcarrier then
					UpdateHealth(playerfaction, GroupUnit(i), nil)
					ffound = true
				end
			end

			-- enemy's carrier health is ?? after 6 seconds of being unknown
			found = found + 1
			if enemycarrier and found > 6 then
				enemytext:SetText(unknownhp)
			end
		end
		local function CarrierOnClick(this)  -- sends basic carrier info to battleground chat
			if IsControlKeyDown() then
				local carrier, class = acarrier, aclass
				if this == hf then
					carrier, class = hcarrier, hclass
				end
				if carrier then
					SendChatMessage(format(L["%s's flag carrier: %s (%s)"], this.faction, carrier, class or UNKNOWN), "INSTANCE_CHAT")
				end
			end
		end
		local function CreateWSGFrame()  -- create all frames
			local function CreateCarrierFrame(faction)  -- create carriers' frames
				local b = self:CreateCarrierButton("CappingTarget"..faction, 132, 18, CarrierOnClick)
				local text = self:CreateText(b.display, 14, "LEFT", b, 29, 0, b, 0, 0)
				local texthp = self:CreateText(b.display, 10, "RIGHT", b, -4, 0, b, 28 - b:GetWidth(), 0)
				b.faction = (faction == "Alliance" and _G.FACTION_ALLIANCE) or _G.FACTION_HORDE
				b.text = text
				self:AddFrameToHide(b)
				return b, text, texthp
			end
			af, aftext, aftexthp = CreateCarrierFrame("Alliance")
			hf, hftext, hftexthp = CreateCarrierFrame("Horde")

			local function UpdateCarriers(this, a1)
				if this == hf.display and af.display:IsShown() then return end
				elap = elap + a1
				if (acarrier or hcarrier) and (elap > 1) then  -- health check and display
					elap = 0
					if playerfaction == "Alliance" then
						ScanRaid(acarrier, hcarrier, "Horde", hftexthp)
					else
						ScanRaid(hcarrier, acarrier, "Alliance", aftexthp)
					end
				end
			end
			af.display:SetScript("OnUpdate", UpdateCarriers)
			hf.display:SetScript("OnUpdate", UpdateCarriers)
			CreateCarrierFrame, CreateWSGFrame = nil, nil
		end
		local abuff, hbuff = GetSpellInfo(23335), GetSpellInfo(23333)
		self.WSGBulk = function()  -- stuff to do at the beginning of every wsg, but after combat
			SetCarrier()

			self:RegisterTempEvent("CHAT_MSG_BG_SYSTEM_HORDE", "WSGHorde")
			self:RegisterTempEvent("CHAT_MSG_BG_SYSTEM_ALLIANCE", "WSGAlliance")
			self:RegisterTempEvent("CHAT_MSG_ADDON", "WSGSync")
			self:RegisterTempEvent("UPDATE_WORLD_STATES", "WSGEnd")
			prevtime = nil
			self:WSGEnd()
			
			for i = 1, GetNumGroupMembers(), 1 do
				for j = 1, UnitExists(GroupUnit(i)) and 32 or 0, 1 do
					local bname = UnitBuff(GroupUnit(i), j)
					if not bname then break end
					if bname == abuff or bname == hbuff then
						SetCarrier((playerfaction == "Alliance" and 1) or 0, UnitName(GroupUnit(i)), select(2, UnitClass(GroupUnit(i))))
						break
					end
				end
			end
			SendAddonMessage("cap", "rcar", "INSTANCE_CHAT")
		end
		--------------------------------
		function Capping:WSGAlliance(a1)
		--------------------------------
			self:WSGFlagCarrier(a1, 1)
		end
		-----------------------------
		function Capping:WSGHorde(a1)
		-----------------------------
			self:WSGFlagCarrier(a1, 0)
		end
		--------------------------------------------
		function Capping:WSGFlagCarrier(a1, faction)  -- carrier detection and setup
		--------------------------------------------
			local name = strmatch(a1, L["was picked up by (.+)!"]) or strmatch(a1, L["was picked up by (.+)!2"])
			if name then  -- flag was picked up
				SetCarrier(faction, name, GetClassByName(name, faction))
			elseif strmatch(a1, L["dropped"]) then  -- flag was dropped, reset for that carrier
				SetCarrier(faction == 0 and 1 or 0)
			elseif strmatch(a1, L["captured the"]) then  -- flag was captured, reset all carriers
				SetCarrier()
				self:StartBar(L["Flag respawns"], 23, 23, GetIconData(wsgicon, "flag"), "info2")
			end
		end
		-------------------------
		function Capping:WSGEnd()  -- timer for last 3 minutes of WSG
		-------------------------
			local _, _, timeremain = GetWorldStateUIInfo(1)
			timeremain = tonumber(strmatch(timeremain or "blah", "(%d+)") or 20) or 20
			if timeremain < 4 and prevtime and prevtime ~= timeremain then
				self:StartBar(gsub(_G.TIME_REMAINING or "Battle Ends", ":", ""), 3 * 61.5, timeremain * 61.5, "Interface\\Icons\\INV_Misc_Rune_07", "info2")
			end
			prevtime = timeremain
		end
		-------------------------------------------------------
		function Capping:WSGSync(prefix, message, chan, sender)
		-------------------------------------------------------
			if prefix ~= "cap" or type(message) ~= "string" or not IsMember(sender) or (chan ~= "WHISPER" and chan ~= "INSTANCE_CHAT" and chan ~= "BATTLEGROUND") then return end
			local synchp = tonumber(message)
			if synchp and (synchp < 0 or synchp > 100) then return end
			if synchp then
				synctime = GetTime()
				found = 0
				UpdateHealth((playerfaction == "Alliance" and "Horde") or "Alliance", nil, synchp)
			elseif message ~= "" and not message:find("[%c%s|]") then
				if message == "rcar" then
					if playerfaction == "Alliance" and hcarrier then
						SendAddonMessage("cap", hcarrier, "WHISPER", sender)
					elseif playerfaction == "Horde" and acarrier then
						SendAddonMessage("cap", acarrier, "WHISPER", sender)
					end
				elseif playerfaction == "Alliance" and not hcarrier then
					SetCarrier(0, message, GetClassByName(message, 0))
				elseif playerfaction == "Horde" and not acarrier then
					SetCarrier(1, message, GetClassByName(message, 1))
				end
			end
		end
	
		playerfaction = UnitFactionGroup("player")
		local ovverideFactionID = C_Unit.GetFactionByDebuff("player")
		if ovverideFactionID then
			playerfaction = ovverideFactionID == PLAYER_FACTION_GROUP.Alliance and "Alliance" or "Horde";
		end
		wsgicon = strlower(playerfaction)
		self:CheckCombat(CreateWSGFrame)
	end

	self:CheckCombat(self.WSGBulk)
end

------------------------------------------------ Wintergrasp ------------------------------------------
local wallid, walls = nil, nil
function Capping:StartWintergrasp()
-----------------------------------
	if not self.WinterAssault then
		wallid = {  -- wall section locations
			["4308_1733"] = "NW ", ["4311_1940"] = "NW ", ["4481_2197"] = "NW ", ["4619_2206"] = "NW ",
			["4689_2324"] = "SW ", ["4689_2523"] = "SW ", ["4861_2795"] = "S ",
			["5144_2788"] = "S ", ["5314_2527"] = "SE ", ["5316_2320"] = "SE ",
			["5391_2202"] = "NE ", ["5530_2204"] = "NE ", ["5709_1946"] = "NE ", ["5708_1733"] = "NE ",
			["4770_1664"] = "Inner W ", ["4773_1882"] = "Inner W ", ["4772_2098"] = "Inner W ",
			["4860_2205"] = "Inner S ", ["5004_2197"] = "Inner S ", ["5144_2200"] = "Inner S ",
			["5235_2090"] = "Inner E ", ["5237_1880"] = "Inner E ", ["5232_1675"] = "Inner E ",
			["5001_2793"] =  "", ["5000_1623"] =  "",  -- front gate and fortress door
		}
		
		-- POI icon texture id
		local intact = { [77] = true, [80] = true, [86] = true, [89] = true, [95] = true, [98] = true, }
		local damaged, destroyed, all = { }, { }, { }
		for k, v in pairs(intact) do
			damaged[k + 1] = true
			destroyed[k + 2] = true
			all[k], all[k + 1], all[k + 2] = true, true, true
		end
		function Capping:WinterAssault()  -- scans POI landmarks for changes in wall textures
			local area = C_Map.GetBestMapForUnit("player")
			for i = 1, GetNumMapLandmarks(area) do
				local name, _, textureIndex, x, y = GetMapLandmarkInfo(i, area)
				local tindex = floor(x * 10000).."_"..floor(y * 10000)
				local ti = walls[tindex]
				if (ti and ti ~= textureIndex) or (not ti and wallid[tindex]) then
					if intact[ti] and damaged[textureIndex] then  -- intact before, damaged now
						RaidWarningFrame_OnEvent(RaidBossEmoteFrame, "CHAT_MSG_RAID_WARNING", format("%s%s %s!", wallid[tindex], name, _G.ACTION_ENVIRONMENTAL_DAMAGE))
					elseif damaged[ti] and destroyed[textureIndex] then  -- damaged before, destroyed now
						RaidWarningFrame_OnEvent(RaidBossEmoteFrame, "CHAT_MSG_RAID_WARNING", format("%s%s %s!", wallid[tindex], name, _G.ACTION_UNIT_DESTROYED))
					end
					walls[tindex] = all[textureIndex] and textureIndex or ti
				end
			end
		end
	end
	walls = { }
	local area = C_Map.GetBestMapForUnit("player")
	for i = 1, GetNumMapLandmarks(area) do
		local _, _, textureIndex, x, y = GetMapLandmarkInfo(i, area)
		local tindex = floor(x * 10000).."_"..floor(y * 10000)
		if wallid[tindex] then
			walls[tindex] = textureIndex
		end
	end
	self:RegisterTempEvent("WORLD_MAP_UPDATE", "WinterAssault")
end
