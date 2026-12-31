--[[
	Follow extra rules if you want to contain any codes of Glassic API in your DST mod:
	1. You must not publish your mod to WeGame.
	2. You must make your mods compatible with Glassic API.
--]]
require("glassicapi/internal/runtime").Init(env)

Assets = {}
PrefabFiles = {}
PreloadAssets = {}

-- Transitional 4.x entry. Registrations that depend on the calling mod are
-- bound below. Do not make the injected table the require("glassicapi") API.
local api = require("glassicapi")
local assets = require("glassicapi/internal/assets")
local skins = require("glassicapi/internal/skins")
local presentation = require("glassicapi/internal/skinpresentation")
local recipes = require("glassicapi/internal/recipes")
local tech = require("glassicapi/internal/tech")
local translation = require("glassicapi/tools/translation")
local upvalue = require("glassicapi/upvalue")
local ModManager = GLOBAL.ModManager
local setmetatable = GLOBAL.setmetatable

-- Only the injected helpers defer to IA's own water and land animations.
local function update_floater_anim(inst)
	local floater = inst.components.floater
	if floater and floater:IsFloating() and not (floater.wateranim or floater.landanim) then
		floater:SwitchToDefaultAnim(true)
		floater:SwitchToFloatAnim()
	end
end

GlassicAPI = {
	MergeStringsToGLOBAL = api.Strings.Merge,
	MergeTranslationFromPO = api.Strings.LoadPO,
	ConvertEscapeCharactersToString = translation.ConvertEscapeCharactersToString,
	MergeSpeechFile = translation.MergeSpeechFile,
	MakePOTFromStrings = translation.MakePOTFromStrings,
	UpvalueUtil = { parant = modname, GetUpvalue = upvalue.GetUpvalue, SetUpvalue = upvalue.SetUpvalue },
	SetFloatData = function(inst, swap_data)
		local floater = inst.components.floater
		if floater and swap_data then
			floater:SetSwapData(swap_data)
		end
	end,
	UpdateFloaterAnim = update_floater_anim,
	BasicInitFn = presentation.MakeBasicInitFn(update_floater_anim),
}

local warned = {}
local function warn_deprecated(name)
	local caller = GLOBAL.debug.getinfo(3, "Sl")
	name = name or caller.source:match("mods[/\\]([^/\\]+)[/\\]") or caller.short_src
	if not warned[name] then
		warned[name] = true
		print(
			('[%s] GlassicAPI is deprecated and will be removed in 5.0; use require("glassicapi") instead (first used at %s:%d)'):format(
				name,
				caller.source:gsub("^@", ""),
				caller.currentline
			)
		)
	end
end

GLOBAL.GlassicAPI = setmetatable({}, {
	__index = function(_, key)
		warn_deprecated()
		return GlassicAPI[key]
	end,
	__newindex = GlassicAPI,
})
modimport("utils/skinhandler")

------------------------------------------------------------------------------------------------------------

-- RegisterItemAtlas helps you register inventory item atlas, so you don't need to specify each mod prefab's inventory image and atlas
-- It's suitable for a atlas that contains mulitiple images.
-- The root folder is "MODROOT/images"
-- e.g. GlassicAPI.RegisterItemAtlas("inventoryimages", Assets) will import "MODROOT/images/inventoryimges.xml" and register every element inside.
-- must set 'assets_table' to Assets.
---@param atlas_path string
---@param assets_table table
GlassicAPI.RegisterItemAtlas = function(atlas_path, assets_table)
	atlas_path = GLOBAL.resolvefilepath("images/" .. (atlas_path:find(".xml", 1, true) and atlas_path or atlas_path .. ".xml"))

	local file = GLOBAL.io.open(atlas_path, "r")
	local parser, images = assets.NewAtlasParser()
	if file then
		parser:parse(file:read("*a"))
		file:close()
	end

	if assets_table then
		table.insert(assets_table, Asset("ATLAS", atlas_path))
		table.insert(assets_table, Asset("ATLAS_BUILD", atlas_path, 256))
	end

	assets.RegisterAtlasImages(GLOBAL, atlas_path, images)
end

------------------------------------------------------------------------------------------------------------

-- InitCharacterAssets helps you init assets that a mod character needs.
-- e.g. GlassicAPI.InitCharacterAssets("civi", "DUCK", Assets)
-- must set 'assets_table' to Assets.
-- crafting menu avatar is required since GA 4.2
---@param mod_env table
---@param char_name string
---@param char_gender string
---@param assets_table table
local function init_character_assets(mod_env, char_name, char_gender, assets_table)
	for _, path in ipairs(assets.CharacterPaths(char_name)) do
		table.insert(assets_table, Asset("ATLAS", path))
	end

	mod_env.AddModCharacter(char_name, char_gender)
end

---@param mod_env table
---@param path_to_file string
---@param assets_table table
local function init_minimap_atlas(mod_env, path_to_file, assets_table)
	local file = "images/" .. path_to_file .. ".xml"
	if assets_table then
		table.insert(assets_table, Asset("ATLAS", file))
	end
	mod_env.AddMinimapAtlas(file)
end

--------------------------------------------------------------------------------

---@param tag string
GlassicAPI.SetExclusiveToTag = function(tag)
	---@diagnostic disable-next-line unused-local
	return function(skin_name, userid)
		local player = GlassicAPI.SkinHandler.GetPlayerFromID(userid) or GLOBAL.ThePlayer
		if player then
			return player:HasTag(tag)
		end
		return true
	end
end

--------------------------------------------------------------------------------

-- all actions require component. to avoid compatibility issues, it's better that we use a new component to set actions.
-- GlassicAPI.ShellComponent helps you create such a component.
-- e.g. "scripts/components/glasssocket.lua"
-- usage:
--	   return GlassicAPI.ShellComponent
GlassicAPI.ShellComponent = GLOBAL.Class(function(self, inst)
	self.inst = inst
end)

------------------------------------------------------------------------------------------------------------

-- Legacy trees may overwrite an existing tree or refer to a future type.
-- custom prototyper trees.
-- e.g. GlassicAPI.AddPrototyperTrees("DUMMYSCIENCE", {DUMMYTECH = 2})
---@param name string
---@param t table
GlassicAPI.AddPrototyperTrees = function(name, t)
	GLOBAL.TUNING.PROTOTYPER_TREES[name] = require("techtree").Create(t)
end

-- e.g.
-- GlassicAPI.MergeTechBonus("MOONORB_UPGRADED", "FRIENDSHIPRING", 2)
-- GlassicAPI.MergeTechBonus("MOON_ALTAR_FULL", "FRIENDSHIPRING", 2)
-- GlassicAPI.MergeTechBonus("OBSIDIAN_BENCH", "FRIENDSHIPRING", 2)
-- allows muliti prototypers to bonus a tech simultaneously.
---@param target string
---@param name string
---@param level number
GlassicAPI.MergeTechBonus = function(target, name, level)
	GLOBAL.scheduler:ExecuteInTime(0, function()
		if GLOBAL.TUNING.PROTOTYPER_TREES[target] then
			GLOBAL.TUNING.PROTOTYPER_TREES[target][name] = level
		end
	end)
end

------------------------------------------------------------------------------------------------------------

local function init_recipe_print(...)
	if GLOBAL.KnownModIndex:IsModInitPrintEnabled() then
		print("Glassic API", ...)
	end
end

-- Picks the default filter the same way official AddRecipe2/AddCharacterRecipe do:
-- exactly one of CRAFTING_STATION, CHARACTER, MODS. nomods/nochar only suppress
-- the branch they belong to.
---@param config? table
local function get_default_recipe_filter(config)
	config = config or {}
	if config.nounlock then
		return GLOBAL.CRAFTING_FILTERS.CRAFTING_STATION.name
	end
	if (config.builder_tag or config.builder_skill) and config.nochar == nil then
		return GLOBAL.CRAFTING_FILTERS.CHARACTER.name
	end
	if config.nomods == nil then
		return GLOBAL.CRAFTING_FILTERS.MODS.name
	end
end

-- a smarter way to add a mod recipe, and you don't need to think about filters too much.
-- also, with config.hidden, you can set your recipe no searching or in "EVERYTHING" filter.
-- same format as AddRecipe2
---@param mod_env table
---@param name string
---@param ingredients table
---@param level table
---@param config? table
---@param filters? table
local function add_recipe(mod_env, name, ingredients, level, config, filters)
	init_recipe_print("AddRecipe", name)
	require("recipe")
	---@diagnostic disable-next-line lowercase-global
	GLOBAL.mod_protect_Recipe = false
	local rec = GLOBAL.Recipe2(name, ingredients, level, config)

	if not rec.is_deconstruction_recipe then
		local default_filter = get_default_recipe_filter(config)
		if default_filter then
			mod_env.AddRecipeToFilter(name, default_filter)
		end

		recipes.SetHidden(name, config and config.hidden)

		if filters then
			for _, filter_name in ipairs(filters) do
				mod_env.AddRecipeToFilter(name, filter_name)
			end
		end
	end

	---@diagnostic disable-next-line lowercase-global
	GLOBAL.mod_protect_Recipe = true
	rec:SetModRPCID()
	return rec
end

------------------------------------------------------------------------------------------------------------

local function do_sorting(mod_env, a, b, filter_name, offset, require_anchor)
	local filter = recipes.GetSortableFilter(filter_name)
	if not filter or (require_anchor and not table.reverselookup(filter.recipes, b)) then
		return
	end

	local order = filter.recipes
	mod_env.AddRecipeToFilter(a, filter_name)
	table.removearrayvalue(order, a)
	local target_position = table.reverselookup(order, b)
	table.insert(order, target_position and target_position + offset or #order + 1, a)
	filter.default_sort_values = table.invert(order)
end

local sort_errors = {
	a = ": GlassicAPI recipe sorting requires a non-empty recipe name for a",
	b = ": GlassicAPI recipe sorting requires a non-empty recipe name for b",
	same = ": GlassicAPI recipe sorting requires different recipe names for a and b",
}

local function try_sorting(mod_env, a, b, filter_type, offset)
	recipes.CheckSortNames(mod_env, a, b, sort_errors)
	if filter_type ~= nil then
		do_sorting(mod_env, a, b, filter_type, offset, false)
	else
		for filter_name in pairs(GLOBAL.CRAFTING_FILTERS) do
			do_sorting(mod_env, a, b, filter_name, offset, true)
		end
	end
end

-- Adjust default recipe order during initialization, before crafting menus are created.
-- Adds a to every sortable filter containing b, or only to filter_type when specified.
-- In an explicit filter without b, both helpers append a even if it is not already a member.
-- Does not remove a from other filters or override the player's sorting mode.
-- Missing filters and filters without table-backed recipes and sort values are skipped.
---@param mod_env table
---@param a string Non-empty recipe name to add or move; must differ from b.
---@param b string Non-empty reference recipe name.
---@param filter_type? string
local function recipe_sort_before(mod_env, a, b, filter_type)
	try_sorting(mod_env, a, b, filter_type, 0)
end

---@param mod_env table
---@param a string Non-empty recipe name to add or move; must differ from b.
---@param b string Non-empty reference recipe name.
---@param filter_type? string
local function recipe_sort_after(mod_env, a, b, filter_type)
	try_sorting(mod_env, a, b, filter_type, 1)
end

------------------------------------------------------------------------------------------------------------

-- Functions that register post-init data or recipes run once per mod at load time: bound
-- to the calling mod's env so failures are attributed to that mod and its priority
-- decides the run order. Everything else is read straight from GlassicAPI.
local ENV_API = {
	InitCharacterAssets = init_character_assets,
	InitMinimapAtlas = init_minimap_atlas,
	SetOnequipSkinItem = skins.bound.SetOnequipSkinItem,
	AddTech = tech.AddLegacy,
	AddRecipe = add_recipe,
	RecipeSortBefore = recipe_sort_before,
	RecipeSortAfter = recipe_sort_after,
}

local bind_function = require("glassicapi/internal/runtime").Bind
local function bind(target, mod_env)
	for name, fn in GLOBAL.pairs(ENV_API) do
		target[name] = bind_function(mod_env, fn)
	end
	target.SkinHandler = BindSkinHandler(mod_env)
	return target
end

bind(GlassicAPI, env)

local function warn_on_first_use(bound, name)
	return setmetatable({}, {
		__index = function(self, key)
			warn_deprecated(name)
			setmetatable(self, { __index = bound })
			return bound[key]
		end,
	})
end

local initialize_modmain = ModManager.InitializeModMain
ModManager.InitializeModMain = function(self, _modname, env, mainfile, ...)
	if mainfile == "modmain.lua" then
		env.GlassicAPI = warn_on_first_use(bind(setmetatable({}, { __index = GlassicAPI }), env), _modname)
	end
	return initialize_modmain(self, _modname, env, mainfile, ...)
end

if GLOBAL.IsRail() then
	GLOBAL.error("Ban WeGame")
end

modimport("main/strings")
modimport("main/glassicrarity")
if not GLOBAL.IsInFrontEnd() then
	modimport("main/common_action")
	require("glassicapi/internal/skinreskin").RegisterTool(skins)
end
