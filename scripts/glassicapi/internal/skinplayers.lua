local runtime = require("glassicapi/internal/runtime")
local spawn = require("glassicapi/internal/skinspawn")

local function FilterManaged(skins, items, allowed, ...)
	local checked, managed = items, false
	for key, name in pairs(items) do
		if skins.IsManaged(name) then
			managed = true
			if not allowed(name, key, ...) then
				if checked == items then
					checked = shallowcopy(items)
				end
				checked[key] = nil
			end
		end
	end
	return checked, managed
end

local function StartingItems(skins, userid, character, items)
	return FilterManaged(skins, items, skins.CanApply, userid, character)
end

local function InstallSpawn(skins)
	local function CheckedBase(userid, requested, name, seamless, character, accepted, ...)
		-- Vanilla validates the character and clothing, but ignores the base
		-- entirely for mod characters. Never extend the list of legal spawns.
		local mod = table.contains(MODCHARACTERLIST, character) and (seamless or not table.contains(SEAMLESSSWAP_CHARACTERLIST, character))
		if requested == character and (accepted == name or mod) and skins.CanApply(name, character, userid, character) then
			return character, name, ...
		end
		return character, skins.DefaultBase(character), ...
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
			return skins.DefaultBase(player.prefab)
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
	local loading = {}

	-- The Backup Chassis and other copies wear the source character's base.
	-- Swapping bodies also leaves copiedplayer_data on the actual player.
	local function CopiedBase(inst, data)
		local source = not inst.isplayer and data.copiedplayer_data
		return source and source.prefab
	end

	local function Defined(name, base)
		return skins.Definition(name) ~= nil and skins.Base(name) == base
	end

	local load = Skinner.OnLoad
	Skinner.OnLoad = function(self, data, ...)
		local base = self.inst.prefab
		if skins.IsManaged(data.skin_name) then
			if not Defined(data.skin_name, CopiedBase(self.inst, data) or base) then
				data = shallowcopy(data)
				data.skin_name = nil
			end
		elseif not skins.IsManaged(skins.DefaultBase(base)) then
			return load(self, data, ...)
		end
		return runtime.WithValue(loading, self, data, load, self, data, ...)
	end

	local function Usable(player, name, restored_base)
		if not skins.IsManaged(name) then
			return true
		elseif restored_base then
			-- Snapshots and stored copies need a definition, not a new grant.
			return Defined(name, restored_base)
		end
		return skins.CanPlayerApply(name, player.prefab, player)
	end

	local set = Skinner.SetSkinName
	Skinner.SetSkinName = function(self, name, ...)
		local player = self.inst
		local requested = name == "" and skins.DefaultBase(player.prefab) or name
		local data = loading[self]
		local snapshot = data and not InGamePlay() and player.prefab
		local copied = data and requested == data.skin_name and CopiedBase(player, data)
		if not Usable(player, requested, copied or snapshot) then
			if not data and self.skin_data then
				return -- A denied change keeps the existing appearance.
			end
			local default = skins.DefaultBase(player.prefab)
			-- nil initializes empty form data and uses the character build.
			-- An empty string would resolve to the broken default again.
			name = requested ~= default and Usable(player, default, snapshot) and default or nil
		end
		return set(self, name, ...)
	end
end

-- The Wardrobe and Plant Registry look up the current form before the
-- selection panel filters it. Vanilla traverses the slots with pairs and
-- assumes every entry has a forms table. Keep the actual network slots intact.
local function InstallSkinMode(skins)
	local function ValidForm(name, _, base)
		local skin = skins.Definition(name)
		return skin and skin.base_prefab == base and skin.type == "base"
	end

	local get_mode = GetSkinModeFromBuild
	GetSkinModeFromBuild = function(player, ...)
		local base = player.prefab
		if skins.HasSkins(base) then
			local list = PREFAB_SKINS[base]
			local checked = FilterManaged(skins, list, ValidForm, base)
			if checked ~= list then
				return runtime.WithValue(PREFAB_SKINS, base, checked, get_mode, player, ...)
			end
		end
		return get_mode(player, ...)
	end
end

local function InstallWardrobe(skins)
	local Wardrobe = require("components/wardrobe")

	local function AllowedSlot(name, slot, doer)
		return slot == "base" and skins.CanPlayerApply(name, doer.prefab, doer)
	end

	-- Wrong-character bases otherwise become explicit requests to clear the
	-- current skin. Shared wardrobes then apply the diff in a later state.
	local activate = Wardrobe.ActivateChanging
	Wardrobe.ActivateChanging = function(self, doer, slots, ...)
		if slots and not self.canbedressed then
			slots = FilterManaged(skins, slots, AllowedSlot, doer)
		end
		return activate(self, doer, slots, ...)
	end

	local apply = Wardrobe.ApplySkins
	Wardrobe.ApplySkins = function(self, doer, diff, ...)
		return apply(self, doer, FilterManaged(skins, diff, AllowedSlot, doer), ...)
	end
end

local function Install(skins)
	InstallSpawn(skins)
	InstallSkinner(skins)
	InstallSkinMode(skins)
	InstallWardrobe(skins)
end

return { Install = Install, StartingItems = StartingItems }
