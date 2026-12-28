local merge = require("glassicapi/internal/strings").shared.Merge

-- Escape backslashes before introducing new ones for quotes and line breaks.
local function escape(str)
	local value = str:gsub("\\", "\\\\"):gsub("\n", "\\n"):gsub("\r", "\\r"):gsub('"', '\\"')
	return value
end

local function write_speech(file, base, strings, indent)
	local prefix = string.rep("\t", indent)
	for _, key, value in sorted_pairs(strings) do
		if type(value) == "table" then
			file:write(prefix .. key .. " =\n" .. prefix .. "{\n")
			write_speech(file, base and base[key], value, indent + 1)
			file:write(prefix .. "}, \n")
		else
			local comment = base and base[key] and "" or "-- "
			local field = tonumber(key) and "" or key .. " = "
			file:write(prefix .. comment .. field .. '"' .. escape(value) .. '", \n')
		end
	end
end

-- Merge into the loaded speech module, commenting out lines absent from base.
local function merge_speech_file(base, file, source)
	local speech = require(source or "speech_wilson")
	file:write("return {\n")
	merge(base, speech)
	write_speech(file, base, speech, 1)
	file:write("}")
	file:write("\n")
	file:close()
end

local function write_strings(base, data, file)
	for _, key, value in sorted_pairs(data) do
		local path = base .. "." .. key
		if type(value) == "table" then
			write_strings(path, value, file)
		else
			file:write("\n")
			file:write("#. " .. path .. "\n")
			file:write('msgctxt "' .. path .. '"\n')
			file:write('msgid "' .. escape(value) .. '"\n')
			file:write('msgstr ""\n')
		end
	end
end

local function make_pot_from_strings(file, strings)
	file:write('msgid ""\n')
	file:write('msgstr ""\n')
	file:write('"Application: Don\'t Starve Together\\n"')
	file:write("\n")
	file:write('"POT Version: 2.0\\n"')
	file:write("\n")
	write_strings("STRINGS", strings, file)
	file:close()
end

return {
	ConvertEscapeCharactersToString = escape,
	MergeSpeechFile = merge_speech_file,
	MakePOTFromStrings = make_pot_from_strings,
}
