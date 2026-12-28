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
local skins = require("glassicapi/internal/skins")
local recipes = require("glassicapi/internal/recipes")
local tech = require("glassicapi/internal/tech").bound
local translation = require("glassicapi/tools/translation")
local upvalue = require("glassicapi/upvalue")
local ModManager = GLOBAL.ModManager
local assert, setmetatable = GLOBAL.assert, GLOBAL.setmetatable

GlassicAPI = {
	MergeStringsToGLOBAL = api.Strings.Merge,
	MergeTranslationFromPO = api.Strings.LoadPO,
	ConvertEscapeCharactersToString = translation.ConvertEscapeCharactersToString,
	MergeSpeechFile = translation.MergeSpeechFile,
	MakePOTFromStrings = translation.MakePOTFromStrings,
	UpvalueUtil = { parant = modname, GetUpvalue = upvalue.GetUpvalue, SetUpvalue = upvalue.SetUpvalue },
	SetFloatData = api.Skins.SetFloatData,
	UpdateFloaterAnim = api.Skins.UpdateFloaterAnim,
	BasicInitFn = api.Skins.BasicInitFn,
}
GLOBAL.GlassicAPI = GlassicAPI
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

	local images = {}
	local file = GLOBAL.io.open(atlas_path, "r")
	local parser = require("glassicapi/internal/slaxml"):parser({
		attribute = function(name, value)
			if name == "name" then
				table.insert(images, value)
			end
		end,
	})
	if file then
		parser:parse(file:read("*a"))
		file:close()
	end

	if assets_table then
		table.insert(assets_table, Asset("ATLAS", atlas_path))
		table.insert(assets_table, Asset("ATLAS_BUILD", atlas_path, 256))
	end

	for _, image in ipairs(images) do
		GLOBAL.RegisterInventoryItemAtlas(atlas_path, image)
		GLOBAL.RegisterInventoryItemAtlas(atlas_path, GLOBAL.hash(image))
	end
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
	table.insert(assets_table, Asset("ATLAS", "bigportraits/" .. char_name .. ".xml"))
	table.insert(assets_table, Asset("ATLAS", "bigportraits/" .. char_name .. "_none.xml"))
	table.insert(assets_table, Asset("ATLAS", "images/names_" .. char_name .. ".xml"))
	table.insert(assets_table, Asset("ATLAS", "images/avatars/avatar_" .. char_name .. ".xml"))
	table.insert(assets_table, Asset("ATLAS", "images/avatars/avatar_ghost_" .. char_name .. ".xml"))
	table.insert(assets_table, Asset("ATLAS", "images/avatars/self_inspect_" .. char_name .. ".xml"))
	table.insert(assets_table, Asset("ATLAS", "images/saveslot_portraits/" .. char_name .. ".xml"))
	table.insert(assets_table, Asset("ATLAS", "images/crafting_menu_avatars/avatar_" .. char_name .. ".xml"))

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

local function add_tech(mod_env, name, bonus_available)
	tech.Register(mod_env, { { name = name, bonus = bonus_available } })
end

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
---@param tech table
---@param config? table
---@param filters? table
local function add_recipe(mod_env, name, ingredients, tech, config, filters)
	init_recipe_print("AddRecipe", name)
	require("recipe")
	---@diagnostic disable-next-line lowercase-global
	GLOBAL.mod_protect_Recipe = false
	local rec = GLOBAL.Recipe2(name, ingredients, tech, config)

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

local function do_sorting(mod_env, a, b, filter_name, offset)
	local filter = GLOBAL.CRAFTING_FILTERS[filter_name]
	if not filter or type(filter.recipes) ~= "table" or type(filter.default_sort_values) ~= "table" then
		return
	end

	local recipes = filter.recipes
	mod_env.AddRecipeToFilter(a, filter_name)
	table.removearrayvalue(recipes, a)
	local target_position = table.reverselookup(recipes, b)
	table.insert(recipes, target_position and target_position + offset or #recipes + 1, a)
	filter.default_sort_values = table.invert(recipes)
end

local function try_sorting(mod_env, a, b, filter_type, offset)
	assert(type(a) == "string" and a ~= "", "GlassicAPI recipe sorting requires a non-empty recipe name for a")
	assert(type(b) == "string" and b ~= "", "GlassicAPI recipe sorting requires a non-empty recipe name for b")
	assert(a ~= b, "GlassicAPI recipe sorting requires different recipe names for a and b")

	if filter_type ~= nil then
		do_sorting(mod_env, a, b, filter_type, offset)
	else
		for filter_name, filter in pairs(GLOBAL.CRAFTING_FILTERS) do
			if type(filter.recipes) == "table" and table.reverselookup(filter.recipes, b) then
				do_sorting(mod_env, a, b, filter_name, offset)
			end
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
	AddTech = add_tech,
	AddRecipe = add_recipe,
	RecipeSortBefore = recipe_sort_before,
	RecipeSortAfter = recipe_sort_after,
}

-- initprint searches the live stack for modname, including for tail calls.
local function results(...)
	return ...
end

local function bind_function(mod_env, fn)
	return GLOBAL.setfenv(function(...)
		return results(fn(mod_env, ...))
	end, mod_env)
end

local function bind(api, mod_env)
	for name, fn in GLOBAL.pairs(ENV_API) do
		api[name] = bind_function(mod_env, fn)
	end
	api.SkinHandler = BindSkinHandler(mod_env, bind_function)
	return api
end

bind(GlassicAPI, env)

local initialize_modmain = ModManager.InitializeModMain
ModManager.InitializeModMain = function(self, _modname, env, mainfile, ...)
	if mainfile == "modmain.lua" then
		env.GlassicAPI = bind(setmetatable({}, { __index = GlassicAPI }), env)
	end
	return initialize_modmain(self, _modname, env, mainfile, ...)
end

local main_files = {
	"strings",
	"glassicrarity",
	"common_action",
}

if GLOBAL.IsRail() then
	GLOBAL.error("Ban WeGame")
end

for i = 1, #main_files do
	modimport("main/" .. main_files[i])
end

if env.is_mim_enabled then
	return
end

modimport("main/reskin_tool")
