local function assets_for(mod_env)
	if type(mod_env.Assets) ~= "table" then
		error(mod_env.modname .. ": initialize Assets before registering assets")
	end
	return mod_env.Assets
end

-- The vanilla cache is keyed by filename, not by the mod's search hint.
local function local_path(mod_env, relative)
	relative = relative:gsub("\\", "/")
	if ("/" .. relative .. "/"):find("/../", 1, true) then
		error(mod_env.modname .. ": expected a mod-local path, got " .. relative)
	end
	local path = (mod_env.MODROOT .. relative):gsub("\\", "/")
	if not kleifileexists(path) then
		error(mod_env.modname .. ": missing asset " .. path)
	end
	return path
end

-- A name is always local. Only { path = "..." } opts into vanilla search.
local function atlas_path(mod_env, name)
	if type(name) == "table" then
		local path = resolvefilepath_soft(name.path)
		if not path then
			error(mod_env.modname .. ": missing atlas " .. name.path)
		end
		return path
	end
	return local_path(mod_env, "images/" .. (name:gsub("%.xml$", "")) .. ".xml")
end

local function new_atlas_parser()
	local images = {}
	local parser = require("glassicapi/internal/slaxml"):parser({
		attribute = function(key, value)
			if key == "name" then
				table.insert(images, value)
			end
		end,
	})
	return parser, images
end

local function register_atlas_images(registry, path, images)
	for _, image in ipairs(images) do
		registry.RegisterInventoryItemAtlas(path, image)
		registry.RegisterInventoryItemAtlas(path, hash(image))
	end
end

local function register_item_atlas(mod_env, name)
	local assets = assets_for(mod_env)
	local path = atlas_path(mod_env, name)
	local file, err = io.open(path, "r")
	if not file then
		error(mod_env.modname .. ": cannot open " .. path .. ": " .. err)
	end
	local xml = file:read("*a")
	file:close()

	local parser, images = new_atlas_parser()
	parser:parse(xml)

	table.insert(assets, Asset("ATLAS", path))
	table.insert(assets, Asset("ATLAS_BUILD", path, 256))
	register_atlas_images(mod_env, path, images)
end

local function register_minimap_atlas(mod_env, name)
	local assets = assets_for(mod_env)
	local path = atlas_path(mod_env, name)
	table.insert(assets, Asset("ATLAS", path))
	mod_env.AddMinimapAtlas(path)
end

local function character_paths(name)
	return {
		"bigportraits/" .. name .. ".xml",
		"bigportraits/" .. name .. "_none.xml",
		"images/names_" .. name .. ".xml",
		"images/avatars/avatar_" .. name .. ".xml",
		"images/avatars/avatar_ghost_" .. name .. ".xml",
		"images/avatars/self_inspect_" .. name .. ".xml",
		"images/saveslot_portraits/" .. name .. ".xml",
		"images/crafting_menu_avatars/avatar_" .. name .. ".xml",
	}
end

local character_owners = {}

local function register_character(mod_env, name, gender, modes)
	local assets = assets_for(mod_env)
	local owner = character_owners[name] or (table.contains(DST_CHARACTERLIST, name) and "DST") or (table.contains(MODCHARACTERLIST, name) and "another mod")
	if owner then
		error(mod_env.modname .. ": character " .. name .. " already registered by " .. owner)
	end
	if gender ~= nil and type(gender) ~= "string" then
		error(mod_env.modname .. ": expected a gender string for " .. name)
	end

	-- Resolve the entire set before changing Assets or the game's character list.
	local paths = character_paths(name)
	for i, path in ipairs(paths) do
		paths[i] = local_path(mod_env, path)
	end
	for _, path in ipairs(paths) do
		table.insert(assets, Asset("ATLAS", path))
	end
	mod_env.AddModCharacter(name, gender, modes)
	character_owners[name] = mod_env.modname
end

return {
	CharacterPaths = character_paths,
	NewAtlasParser = new_atlas_parser,
	RegisterAtlasImages = register_atlas_images,
	bound = {
		LocalPath = local_path,
		RegisterItemAtlas = register_item_atlas,
		RegisterMinimapAtlas = register_minimap_atlas,
		RegisterCharacter = register_character,
	},
}
