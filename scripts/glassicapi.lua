local library = require("glassicapi/internal/runtime").Env()

local domains = {
	Assets = "assets",
	Actions = "actions",
	Recipes = "recipes",
	Tech = "tech",
	Skins = "skins",
	Strings = "strings",
}

-- Keep a modname frame for vanilla initprint even when modmain tail-calls
-- a registration. The extra call forwards every result, including nils.
local function results(...)
	return ...
end

local function bind(mod_env, fn)
	return setfenv(function(...)
		return results(fn(mod_env, ...))
	end, mod_env)
end

-- Resolve each namespace on first use. Only the binding keeps the caller alive.
local function new_api(mod_env)
	return setmetatable({}, {
		__index = function(api, name)
			local domain = domains[name]
			if not domain then
				return nil
			end
			local exports = require("glassicapi/internal/" .. domain)
			local namespace = {}
			if exports.shared then
				for key, fn in pairs(exports.shared) do
					namespace[key] = fn
				end
			end
			if mod_env and exports.bound then
				for key, fn in pairs(exports.bound) do
					namespace[key] = bind(mod_env, fn)
				end
			end
			api[name] = namespace
			return namespace
		end,
	})
end

local api = new_api()

function api.ForMod(mod_env)
	if type(mod_env) ~= "table" or rawget(mod_env, "env") ~= mod_env or type(rawget(mod_env, "modname")) ~= "string" or not rawget(mod_env, "modinfo") then
		error("Glassic API: call ForMod(env) with your mod's environment", 2)
	end
	if mod_env ~= library and (tonumber(mod_env.modinfo.priority) or 0) >= (tonumber(library.modinfo.priority) or 0) then
		error("Glassic API: library priority must be strictly higher than " .. mod_env.modname .. "'s priority", 2)
	end
	return new_api(mod_env)
end

return api
