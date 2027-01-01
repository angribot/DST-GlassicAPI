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
| `SkinHandler.AddModSkins` | Call `GA.Skins.Register(base, entries)` before prefab construction. Use `{name = id}`, `characters = {"wilson"}` instead of `exclusive_char = "wilson"`, and `owned(userid)` instead of `test_fn(name, userid)`. Keep supplying `CreatePrefabSkin` definitions via `PrefabFiles`. |
| `BasicInitFn`, `UpdateFloaterAnim` | In prefab files, use `local Skins = require("glassicapi").Skins`, then `init_fn = Skins.BasicInitFn` or `Skins.UpdateFloaterAnim(inst)` in a custom initializer. In `modimport` files, use `GA.Skins`. |
| `SetOnequipSkinItem`, `SetRarity` | Call `GA.Skins.SetOnequipSkinItem` and `GA.Skins.SetRarity` from the registering mod. |
| `SetFloatData(inst, swap_data)` | Call `inst.components.floater:SetSwapData(swap_data)` when both the component and swap data are present. |
| `AddTech`, `AddPrototyperTrees`, `MergeTechBonus` | Declare types with `GA.Tech.Register`, create a new tree with `GA.Tech.RegisterTree(name, levels)` and update an existing tree with `GA.Tech.ExtendTree(name, levels)`. |
| `AddRecipe`, `RecipeSortBefore/After` | Use vanilla recipe registration and `GA.Recipes.HideFromSearch` as needed. `GA.Recipes.SortBefore/After` require a named filter with both recipes already in it. |
| `COMMON_ACTION` | Use [`GA.Actions.Register`](#registering-actions) for a distinct action ID and code per action in your mod. Keep existing vanilla `AddAction` calls if they already work. |
| `ShellComponent` | Keep each component's filename and name. Replace `return GlassicAPI.ShellComponent` with `return Class(function(self, inst) self.inst = inst end)`. Use `glassicaction` only for a new marker without a suitable existing component. |
| `MergeStringsToGLOBAL`, `MergeTranslationFromPO`, `UpvalueUtil` | Use `GA.Strings.Merge`, `GA.Strings.LoadPO` and `require("glassicapi/upvalue")`. Translation tools move to `require("glassicapi/tools/translation")`. |

Use `GLOBAL.TheInventory:CheckClientOwnership(userid, name)` in `modmain.lua` or `modimport` callbacks for inventory ownership and `GA.Skins.CanApply(name, base, userid, character)` for permission to apply a managed skin. A character restriction on a new declaration affects use, not ownership.

A world mod can set `GLOBAL.TUNING.ALLOW_CROSS_CHARACTER_BASE_SKINS = true` after Glassic API loads, on clients and servers. The mod supplies the expanded selection and Wardrobe lists and vanilla spawn validation. Glassic API checks managed base appearances against their original definitions and the character actually wearing them. Both characters must be registered. Only the appearance crosses characters; ownership, character restrictions and event locks still apply to new uses. Saved appearances follow the current setting.

This setting does not change item skins, registration indices, Mods in Menu or the base match required by `Skins.CanApply`.

In 4.99 only, legacy skin grants can reuse existing slots and unlock mod recipes for products without a vanilla skin unlock. When migrating, specify `type = "item"` for item skins and provide gameplay access separately.

### Registering actions

Call `GA.Actions.Register(id, def)` in the same order on clients and servers. Choose a globally unique ID. Pass the label in `str` rather than writing `STRINGS.ACTIONS[id]` first: an existing action or label blocks registration.

```lua
local toggle = GA.Actions.Register("MYMOD_TOGGLE", {
    str = { ON = "Turn on", OFF = "Turn off" },
    strfn = function(act) return act.target:HasTag("mymod_on") and "OFF" or "ON" end,
    fn = ToggleLamp,
    state = "doshortaction",
    condition = function(doer) return doer:HasTag("mymod_lamp_user") end,
    priority = 2, rmb = true, mount_valid = true,
    collectors = {
        { type = "SCENE", component = "inspectable", test = function(inst, doer, right)
            return right and inst:HasTag("mymod_lamp")
        end },
    },
})
```

Supply `fn(act)` (here `ToggleLamp`), `str` (a string or vanilla label table) and `state` (a state name or a function of `doer, act` returning one). Optional `strfn(act)` selects a label key. The same handler on `wilson` and `wilson_client` checks optional `condition(doer)` before selecting the state. Use visible tags or replicas for client checks.

`Register` returns the same action it registers and leaves `def` unchanged. Each action gets its own deep copy of a label table, so vanilla translation can change nested labels independently even when actions share a definition.

Vanilla `Action(def)` handles options such as `distance` and `invalid_hold_action` and their dependencies: for example, `rangecheckfn` requires `canforce`. Glassic API wraps action callbacks (including `pre_action_cb` and `customarrivecheck`), state selectors, conditions and collector tests to report errors with your mod name and action ID. Wrappers preserve all arguments and return values, including `nil`.

Optional `collectors` form an ordered array. Each `test` receives vanilla arguments without the output list. Actions sharing a type and component in your mod share one collector; don't also call `AddComponentAction` for that pair. Budget 63 registrations per mod including manual calls, and 31 component entries per entity per mod.

### Extending another mod's tech tree

Register types and new trees in `modmain.lua` on both ends. Register bonus types before loading `components/builder`. `ExtendTree` updates an existing tree immediately and rejects missing trees or unknown types. If an optional mod creates the tree later in its `modmain.lua`, use your own vanilla callback on both ends:

```lua
GA.Tech.Register({ { name = "CIVITECH", bonus = true } })
AddSimPostInit(function()
    if GLOBAL.TUNING.PROTOTYPER_TREES.OBSIDIAN_BENCH then
        GA.Tech.ExtendTree("OBSIDIAN_BENCH", { CIVITECH = 2 })
    end
end)
```

The update preserves references to the tree, not copies already made by other mods. Keep each networked level, permanent bonus, temporary bonus and their sum within the integer range 0–7. Recipe-only requirements such as `TECH.LOST` are separate.

Legacy `AddTech` warns if Builder has already loaded: bonus changes cannot synchronize through missing setters. Move the declaration earlier before switching to `GA.Tech.Register`, which rejects late bonus registration and duplicate types.

### Showing character skins with Mods In Menu

Enable both Glassic API (4.99.1 or newer) and your mod in Mods In Menu. Keep the same priority order as in a world. In your `modclientmain.lua`, declare skins **before** `AddModCharacter`: otherwise Mods In Menu reserves the default skin ID and `Skins.Register` rejects the batch.

```lua
if not GLOBAL.IsInFrontEnd() then return end

local GA = require("glassicapi").ForMod(env)
PrefabFiles = { "example_skins" }
GA.Skins.Register("example", {
    { name = "example_none" },
    { name = "example_classic" },
})
AddModCharacter("example", "FEMALE")
```

Supply both `CreatePrefabSkin` definitions in `scripts/prefabs/example_skins.lua` and include the character's menu assets. The Curio Cabinet can preview and save these looks without the playable prefab. `Skins.CanApply` still requires it. Keep world registration in `modmain.lua` on both clients and servers.

See [#12](https://github.com/angribot/DST-GlassicAPI/issues/12) for examples and release checks.

## If a mod fails to load

**Do not enter the world or overwrite a save with mismatched mods.** Check the installed versions, enabled mode and priority on each machine. If the module or `ForMod` is missing, update the library first. If an old mod expects the injected API on 5.0, update all old callers first.

If compatible updates are unavailable, restore matching mods, world and shard saves, and the local profile from backup. The Workshop may not offer old versions. Re-enable any dependencies the game disabled, restart clients and servers, and verify a copy of the save before resuming play.
