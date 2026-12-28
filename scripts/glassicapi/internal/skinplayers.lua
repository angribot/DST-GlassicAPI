local runtime = require("glassicapi/internal/runtime")
local spawn = require("glassicapi/internal/skinspawn")

local function StartingItems(skins, userid, character, items)
	local checked, managed = items, false
	for prefab, name in pairs(items) do
		if skins.IsManaged(name) then
			managed = true
			if not skins.CanApply(name, prefab, userid, character) then
				if checked == items then
					checked = shallowcopy(items)
				end
				checked[prefab] = nil
			end
		end
	end
	return checked, managed
end

local function InstallSpawn(skins)
	local function CheckedBase(userid, requested, name, seamless, character, accepted, ...)
		-- Vanilla validates the character and clothing, but ignores the base
		-- entirely for mod characters. Never extend the list of legal spawns.
		local mod = table.contains(MODCHARACTERLIST, character) and (seamless or not table.contains(SEAMLESSSWAP_CHARACTERLIST, character))
		if requested == character and (accepted == name or mod) and skins.CanApply(name, character, userid, character) then
			return character, name, ...
		end
		return character, character .. "_none", ...
	end

	local validate = ValidateSpawnPrefabRequest
	ValidateSpawnPrefabRequest = function(...)
		local userid, character, name, _, _, _, _, seamless = ...
		if skins.IsManaged(name) then
			return CheckedBase(userid, character, name, seamless, validate(...))
		end
		return validate(...)
	end

	-- Waiting-for-players publishes the selection before there is a player.
	local lobby = RequestedLobbyCharacter
	RequestedLobbyCharacter = function(...)
		local userid, character, name = ...
		if not skins.IsManaged(name) then
			return lobby(...)
		end
		local legal, accepted = ValidateSpawnPrefabRequest(userid, character, name, "", "", "", "")
		if legal ~= character then
			return
		end
		if accepted ~= name then
			local client = TheNet:GetClientTableForUser(userid)
			if client and client.lobbycharacter == character and client.base_skin then
				local _, previous = ValidateSpawnPrefabRequest(userid, character, client.base_skin, "", "", "", "")
				accepted = previous or accepted
			end
		end
		return lobby(userid, character, accepted, select(4, ...))
	end

	local function SpawnBase(player, name)
		if skins.IsManaged(name) and not skins.CanPlayerApply(name, player.prefab, player) then
			return player.prefab .. "_none"
		end
		return name
	end

	local create = SpawnNewPlayerOnServerFromSim
	SpawnNewPlayerOnServerFromSim = function(...)
		local guid, name, body, hand, legs, feet, items = ...
		local player = Ents[guid]
		if player then
			-- OnNewSpawn can precede AllPlayers membership. Let SpawnPrefab
			-- check each actual starting item, including seasonal extras.
			if items then
				local checked, managed = StartingItems(skins, player.userid, player.prefab, items)
				if managed then
					return spawn.WithSpawnPlayer(player, create, guid, SpawnBase(player, name), body, hand, legs, feet, checked, select(8, ...))
				end
			end
			if skins.IsManaged(name) then
				return create(guid, SpawnBase(player, name), select(3, ...))
			end
		end
		return create(...)
	end

	local swap = SpawnSeamlessPlayerReplacementFromSim
	SpawnSeamlessPlayerReplacementFromSim = function(...)
		local guid, old, name = ...
		if Ents[guid] and skins.IsManaged(name) then
			return swap(guid, old, SpawnBase(Ents[guid], name), select(4, ...))
		end
		return swap(...)
	end
end

local function InstallSkinner(skins)
	local Skinner = require("components/skinner")
	local context = {}
	local load = Skinner.OnLoad
	Skinner.OnLoad = function(self, data, ...)
		local base = self.inst.prefab
		if skins.IsManaged(data.skin_name) then
			if not skins.Definition(data.skin_name) or skins.Base(data.skin_name) ~= base then
				data = shallowcopy(data)
				data.skin_name = nil
			end
		elseif not skins.IsManaged(base .. "_none") then
			return load(self, data, ...)
		end
		return runtime.WithValue(context, "loading", self, load, self, data, ...)
	end

	local function Usable(player, name, snapshot)
		if not skins.IsManaged(name) then
			return true
		elseif snapshot then
			-- The player isn't online yet. Check the definition, not ownership.
			return skins.Definition(name) ~= nil and skins.Base(name) == player.prefab
		end
		return skins.CanPlayerApply(name, player.prefab, player)
	end

	local set = Skinner.SetSkinName
	Skinner.SetSkinName = function(self, name, ...)
		local player = self.inst
		local requested = name == "" and player.prefab .. "_none" or name
		local loading = context.loading == self
		local snapshot = loading and not InGamePlay()
		if not Usable(player, requested, snapshot) then
			if not loading and self.skin_data then
				return -- A denied change keeps the existing appearance.
			end
			local default = player.prefab .. "_none"
			-- nil initializes empty form data and uses the character build.
			-- An empty string would resolve to the broken default again.
			name = requested ~= default and Usable(player, default, snapshot) and default or nil
		end
		return set(self, name, ...)
	end
end

local function InstallWardrobe(skins)
	local Wardrobe = require("components/wardrobe")

	local function CheckSlots(doer, slots)
		local checked = slots
		for slot, name in pairs(slots) do
			if skins.IsManaged(name) and (slot ~= "base" or not skins.CanPlayerApply(name, doer.prefab, doer)) then
				if checked == slots then
					checked = shallowcopy(slots)
				end
				checked[slot] = nil
			end
		end
		return checked
	end

	-- Wrong-character bases otherwise become explicit requests to clear the
	-- current skin. Shared wardrobes then apply the diff in a later state.
	local activate = Wardrobe.ActivateChanging
	Wardrobe.ActivateChanging = function(self, doer, slots, ...)
		if slots and not self.canbedressed then
			slots = CheckSlots(doer, slots)
		end
		return activate(self, doer, slots, ...)
	end

	local apply = Wardrobe.ApplySkins
	Wardrobe.ApplySkins = function(self, doer, diff, ...)
		return apply(self, doer, CheckSlots(doer, diff), ...)
	end
end

return function(skins)
	InstallSpawn(skins)
	InstallSkinner(skins)
	InstallWardrobe(skins)
	require("glassicapi/internal/skinreskin").Install(skins)
	if not TheNet:IsDedicated() then
		require("glassicapi/internal/skinselection")(skins, StartingItems)
	end
end
