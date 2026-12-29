local runtime = require("glassicapi/internal/runtime")

local function SupportsBaseSelection(skins, character)
	return skins.HasSkins(character) or skins.CrossEnabled()
end

local function FilterChoices(allowed, character, prefab, choices, ...)
	for i = #choices, 1, -1 do
		if not allowed(character, choices[i], prefab) then
			table.remove(choices, i)
		end
	end
	return choices, ...
end

local function InstallLoadout(skins, allowed)
	local Loadout = require("widgets/redux/loadoutselect")
	local load = Loadout._LoadSavedSkins
	Loadout._LoadSavedSkins = function(self, ...)
		-- The constructor calls this before deciding which panels to create.
		if skins.HasSkins(self.currentcharacter) and table.contains(MODCHARACTERLIST, self.currentcharacter) then
			self.have_base_option = true
		end
		return load(self, ...)
	end

	local choose = Loadout._SelectSkin
	Loadout._SelectSkin = function(self, slot, name, ...)
		if slot ~= "base" or allowed(self.currentcharacter, name) then
			return choose(self, slot, name, ...)
		end
	end

	local presets = Loadout.ApplySkinPresets
	Loadout.ApplySkinPresets = function(self, items, ...)
		local character = self.currentcharacter
		if not allowed(character, items.base) then
			items = shallowcopy(items)
			items.base = self.selected_skins.base
		elseif not items.base and SupportsBaseSelection(skins, character) and self.have_base_option then
			items.base = skins.DefaultBase(character)
		end
		return presets(self, items, ...)
	end

	local Wardrobe = require("screens/redux/wardrobepopupgridloadout")
	local close = Wardrobe.Close
	Wardrobe.Close = function(self, ...)
		local character, selected = self.loadout.currentcharacter, self.loadout.selected_skins
		if not allowed(character, selected.base) then
			local previous = self.initial_skins.base
			selected.base = allowed(character, previous) and previous or nil
		end
		return close(self, ...)
	end

	local ProfileClass = require("playerprofile")
	local options = ProfileClass.GetSkinsForPrefab
	ProfileClass.GetSkinsForPrefab = function(self, prefab, ...)
		if skins.HasSkins(prefab) and skins.IsCharacter(prefab) then
			return FilterChoices(allowed, prefab, nil, options(self, prefab, ...))
		end
		return options(self, prefab, ...)
	end
end

local function InstallPresets(skins, allowed)
	-- Vanilla omits the base frame on mod character rows. Add it to the
	-- reusable rows, not by making the character globally look official.
	local function AddIcons(self, ...)
		local character = self.character
		local list = self.scroll_list
		local Frame = require("widgets/redux/accountitemframe")
		for _, row in ipairs(list:GetListWidgets()) do
			row.base_icon = row.root:AddChild(Frame())
			row.base_icon:SetStyle_Normal()
			row.base_icon:SetScale(0.4)
			row.base_icon:SetPosition(-170, 0)
			row.row_label:SetPosition(-210, -1)
			row.root:SetPosition(20, 0)
		end
		local update = list.update_fn
		list.update_fn = function(context, row, data, ...)
			if data then
				row.base_icon:SetItem(allowed(character, data.base) and data.base or skins.DefaultBase(character))
			end
			return update(context, row, data, ...)
		end
		list:RefreshView()
		return ...
	end

	local Presets = require("screens/redux/skinpresetspopup")
	local create = Presets._ctor
	Presets._ctor = function(self, profile, character, ...)
		if SupportsBaseSelection(skins, character) and table.contains(MODCHARACTERLIST, character) then
			return AddIcons(self, create(self, profile, character, ...))
		end
		return create(self, profile, character, ...)
	end
end

local function InstallExplorer(skins, allowed)
	-- A host's wardrobe also calls GetCharacterSkinBases on behalf of remote
	-- players. Only filter the local list built by the clothing panel.
	local context = {}
	local Panel = require("widgets/redux/clothingexplorerpanel")
	local build = Panel._BuildItemExplorer
	Panel._BuildItemExplorer = function(self, ...)
		if self.item_type ~= "base" then
			return build(self, ...)
		end
		return runtime.WithValue(context, "selecting", self.npccharacter or self.owner.currentcharacter, build, self, ...)
	end

	local function FilterBases(character, items, ...)
		-- Missing definitions are absent from `items` but still need reporting.
		for _, name in ipairs(PREFAB_SKINS[character]) do
			if not allowed(context.selecting, name) then
				items[name] = nil
			end
		end
		return items, ...
	end
	local bases = GetCharacterSkinBases
	GetCharacterSkinBases = function(character, ...)
		if context.selecting and (character == context.selecting or skins.CrossEnabled()) and skins.HasSkins(character) then
			return FilterBases(character, bases(character, ...))
		end
		return bases(character, ...)
	end
end

local function InstallStartingItems(skins, allowed)
	local function AllowedOption(character, option, prefab)
		return allowed(character, option.item, prefab)
	end

	local Popup = require("screens/redux/defaultskinselection")
	local choices = Popup.GetSkinsList
	Popup.GetSkinsList = function(self, prefab, ...)
		if skins.HasSkins(prefab) then
			return FilterChoices(AllowedOption, self.character, prefab, choices(self, prefab, ...))
		end
		return choices(self, prefab, ...)
	end

	local function HasOptions(character, prefab)
		if not skins.HasSkins(prefab) then
			return true
		end
		for _, name in ipairs(PREFAB_SKINS[prefab]) do
			if allowed(character, name, prefab) then
				return true
			end
		end
		return false
	end

	-- The bonus-inclusive list is a fresh copy used for skin selection,
	-- not the starting inventory definition or the character's item icons.
	local starting = GetUniquePotentialCharacterStartingInventoryItems
	GetUniquePotentialCharacterStartingInventoryItems = function(character, ...)
		local with_bonus_items = ...
		if with_bonus_items then
			return FilterChoices(HasOptions, character, nil, starting(character, ...))
		end
		return starting(character, ...)
	end
end

local function InstallRequests(skins, allowed, starting_items)
	local net = getmetatable(TheNet).__index
	local lobby = net.SendLobbyCharacterRequestToServer
	net.SendLobbyCharacterRequestToServer = function(...)
		local self, character, name = ...
		if not allowed(character, name) then
			return lobby(self, character, skins.DefaultBase(character), select(4, ...))
		end
		return lobby(...)
	end

	-- The fade callback reads the last item choices again after selection.
	local spawn = net.SendSpawnRequestToServer
	net.SendSpawnRequestToServer = function(...)
		local self, character, name, body, hand, legs, feet, items = ...
		local accepted = allowed(character, name)
		if items then
			local checked = starting_items(skins, self:GetUserID(), character, items)
			if checked ~= items then
				if not accepted then
					name = skins.DefaultBase(character)
				end
				return spawn(self, character, name, body, hand, legs, feet, checked, select(9, ...))
			end
		end
		if not accepted then
			return spawn(self, character, skins.DefaultBase(character), select(4, ...))
		end
		return spawn(...)
	end
end

return function(skins, can_select, starting_items)
	local function Allowed(character, name, base)
		if not skins.IsManaged(name) then
			return true
		elseif base then
			return skins.CanApply(name, base, TheNet:GetUserID(), character)
		end
		return can_select(name, character, TheNet:GetUserID())
	end

	local function Validate(fn)
		return function(character, items, ...)
			if not Allowed(character, items.base) then
				items.base = nil
			end
			return fn(character, items, ...)
		end
	end
	ValidateItemsLocal = Validate(ValidateItemsLocal)
	ValidatePreviewItems = Validate(ValidatePreviewItems)

	-- Keep the world's widget load order. The Curio Cabinet has no lobby.
	if starting_items then
		InstallLoadout(skins, Allowed)
	end
	InstallPresets(skins, Allowed)
	InstallExplorer(skins, Allowed)
	if starting_items then
		InstallStartingItems(skins, Allowed)
		InstallRequests(skins, Allowed, starting_items)
	end
end
