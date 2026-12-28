# \[DST\] Glassic API

Link: [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=2521851770)

Glassic API provides shared tools for Don't Starve Together mods. **4.99 supports both the injected `GlassicAPI` and the new module.** Migrate before 5.0 removes injection.

## Migrating a mod

Enable the library in the same game mode, with strictly higher `priority` than every caller. The Workshop dependency alone does not set load order. Keep the same registrations and settings on clients and servers. Preserve prefab, skin and recipe IDs and save keys.

In `modmain.lua`, check every method you need **before registering anything**. For example, a mod that registers skins can start with:

```lua
local why = "Check the Glassic API version (4.99 or newer), enabled game mode and load priority: "
local ok, api = GLOBAL.pcall(require, "glassicapi")
if not ok or type(api) ~= "table" or type(api.ForMod) ~= "function" then
    GLOBAL.error(why .. tostring(api))
end
local bound, ga = GLOBAL.pcall(api.ForMod, env)
if not bound then GLOBAL.error(why .. tostring(ga)) end
if not ga.Skins or type(ga.Skins.Register) ~= "function" then GLOBAL.error(why .. "Skins.Register") end
GA = ga
```

Use `GA` in `modimport` files. In prefabs, use `require("glassicapi")` for shared functions. Do not fall back to injection.

| Old call | Replacement |
| --- | --- |
| `InitCharacterAssets`, `InitMinimapAtlas`, `RegisterItemAtlas` | Create `Assets` first. Call `GA.Assets.RegisterCharacter`, `RegisterMinimapAtlas` or `RegisterItemAtlas` without the asset table. |
| `SkinHandler.AddModSkins` | Call `GA.Skins.Register(base, entries)` before prefab construction. Use `{name = id}`, `characters` instead of `exclusive_char`, and `owned(userid)` instead of `test_fn(name, userid)`. Keep supplying `CreatePrefabSkin` definitions via `PrefabFiles`. |
| `SetFloatData(inst, swap_data)` | Call `inst.components.floater:SetSwapData(swap_data)` when both the component and swap data are present. |
| `AddTech`, `MergeTechBonus` | `GA.Tech.Register` takes an array of declarations. Register bonus types before loading Builder. `GA.Tech.ExtendTree` requires an existing tree. |
| `AddRecipe`, `RecipeSortBefore/After` | Use vanilla recipe registration and `GA.Recipes.HideFromSearch` as needed. `GA.Recipes.SortBefore/After` require a named filter with both recipes already in it. |
| `COMMON_ACTION`, `ShellComponent` | Use `GA.Actions.Register` with unique IDs and existing components. Keep existing component names; use `glassicaction` only for a new marker. |
| `MergeStringsToGLOBAL`, `MergeTranslationFromPO`, `UpvalueUtil` | Use `GA.Strings.Merge`, `GA.Strings.LoadPO` and `require("glassicapi/upvalue")`. Translation tools move to `require("glassicapi/tools/translation")`. |

Use `GA.Tech.EffectiveLevel(level, bonus, tempbonus)` to check each reachable combination before applying bonuses. It returns the sum and rejects individual values or totals outside the integer range 0–7. Use zero for an absent level or bonus.

In 4.99 only, legacy skin grants can reuse existing slots and unlock mod recipes for products without a vanilla skin unlock. When migrating, specify `type = "item"` for item skins and provide gameplay access separately. Legacy `AddTech` warns if Builder has already loaded: bonus changes cannot synchronize through missing setters. Move the declaration earlier before switching to `GA.Tech.Register`, which rejects late bonus registration and duplicate types.

See [#12](https://github.com/angribot/DST-GlassicAPI/issues/12) for examples and release checks.

## If a mod fails to load

**Do not enter the world or overwrite a save with mismatched mods.** Check the installed versions, enabled mode and priority on each machine. If the module or `ForMod` is missing, update the library first. If an old mod expects the injected API on 5.0, update all old callers first.

If compatible updates are unavailable, restore matching mods, world and shard saves, and the local profile from backup. The Workshop may not offer old versions. Re-enable any dependencies the game disabled, restart clients and servers, and verify a copy of the save before resuming play.
