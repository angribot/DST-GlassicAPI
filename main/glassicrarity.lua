Assets = { Asset("ANIM", "anim/glassicrarities.zip") }
PreloadAssets = { Asset("ANIM", "anim/glassicrarities.zip") }

modimport("main/strings")
local skins = require("glassicapi").ForMod(env).Skins
skins.SetRarity("Glassic", 0.1, { 40 / 255, 150 / 255, 128 / 255, 1 }, "glassic", "glassic_rarities")
