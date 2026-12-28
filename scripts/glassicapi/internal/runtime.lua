local library

local function Init(env)
	library = env
end

local function Env()
	if not library then
		error("Glassic API: modmain.lua has not initialized; check the library version, enabled game mode and priority", 2)
	end
	return library
end

return { Init = Init, Env = Env }
