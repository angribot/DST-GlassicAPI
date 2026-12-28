## Game source

Find the local checkout of DST-scripts, the game's scripts ("游戏源码", "原版", "上游"), in the `workspace.library` entries of `.luarc.json` (machine-local, gitignored; `jq '."workspace.library"' .luarc.json`); ask if it is missing. It holds the contents of `scripts/` at its root. Each commit is one game build, so its history shows upstream updates.

Target the latest game build.

## Terminology

Name game and mod content by its in-game string in the language you are writing, in replies as well as files: English from `STRINGS` (the game's `strings.lua`, this mod's `main/strings.lua`), other languages from the matching `.po` (the game's `languages/`, this mod's `languages/`). An empty `msgstr` means the game shows the English name.

## Mod environments

Bind an API function to the calling mod's env when it registers through a per-mod env function (`AddPrefabPostInit`, `AddRecipeToFilter`, …): take `mod_env` first and export the function in the feature's `bound` table under `scripts/glassicapi/internal/`, so the game attributes failures to the caller and orders it by the caller's priority. Errors from callbacks that run later, such as event listeners, name the registering mod (`mod_env.modname`).

For injected 4.99 adapters only, bind through `ENV_API` or `BindSkinHandler` instead. Keep legacy behavior out of the new public API.

## Implementation

- Reach for vanilla interfaces and existing files first; add a helper, wrapper, component, or file only when none of them can hold the code.
- Keep one owner per hook or rule. Extract shared behavior, not pass-through layers or options without a caller.
- Guard only against states you can point to in the game source.

## Lua compatibility

Target DST's Lua 5.1 runtime plus `bit`, not LuaJIT extensions.

- Use Lua 5.1 syntax: no `goto`/labels, `\x`/`\z` escapes, floor division, or native bitwise operators. Use `bit` for bitwise operations.
- Use `unpack` and `loadstring` instead of `table.unpack` and string-based `load`. Pass arguments to `xpcall` through a closure.
- Forward a wrapped call's results through a function as `...`, or give `unpack` an explicit count; `unpack({ f() })` may drop results after a `nil`.
- Use `table.concat` for repeated strings with separators and `math.log(x) / math.log(base)` for other logarithm bases. Lua 5.1 silently ignores the extra arguments to `string.rep` and `math.log`.
- Access standard globals missing from the mod environment through `GLOBAL`, including `unpack`, `coroutine`, and `loadstring`.
- Keep coroutine yields outside C-call boundaries, including `pcall`/`xpcall`, metamethods, `table.sort` comparators, and `gsub` callbacks.
- Avoid relying on cross-runtime `math.random` sequences or out-of-range `%d` formatting.

`.lint/check-lua` checks the first rule, `table.unpack`, unpacked call results, and stylua formatting (fix with `stylua <file>`). The pre-commit hook runs it and `.lint/check-changelog`; enable the hook once per clone with `git config core.hooksPath .githooks`.

## Testing

During migration, check Night Stories' actual calls and saves first. Separate reproducible migration failures from optional cleanup.

Verify changed behavior with a simulation in a temporary directory outside the repository (e.g. `mktemp -d`); the repository keeps no test cases. Simulate on the game's Lua 5.1 runtime (`uv run --with lupa`, `lupa.lua51`) and load mod files the way `mods.lua` does.

For a refactor, compare old and new traces in order, including return values. Relax a comparison only for noise that old-vs-old also shows, and state it beside the result.

Simulations still only approximate DST, so list the engine-dependent behavior left to check in-game.

## Release notes

Release notes live in the `changelog` variable of `modinfo.lua`; there is no CHANGELOG file.

- Each language block opens with the current release's entries and no heading, since `description` already prepends "更新内容:" / "Changes:".
- After a blank line, `最近更新：` / `Recent Changes:` lists earlier entries of the current minor series, newest first.
- Publish with `.workshop/publish.sh`, after a `--dry-run`.
- Bump the version when `.workshop/publish.sh --published-version` prints the `version` in `modinfo.lua`. The user picks X (major), Y (minor), or Z (patch); propose one if they did not.
- No bump, while the published version is below `version`: add the entries to the current release in a commit of their own, leaving Recent Changes as is.
- Z bump (e.g. `4.2.13` → `4.2.14`): write the new entries at the top and move the previous release's entries to the top of Recent Changes. The first patch of a series creates that section. Recent Changes accumulates every entry since the minor release.
- X or Y bump (e.g. `4.1.1` → `4.2`, `3.4.5` → `4.0`): replace the whole changelog with this release's entries and drop Recent Changes.
- Commit a bump as `chore: bump version to X.Y.Z`, title only, carrying the release's changelog: its entries and the move into Recent Changes. The commits it releases leave the changelog alone.
- Keep Chinese and English in lockstep: same entries, same order, moved and dropped together.
- Write each entry as a mod-author-facing `- ` line describing the API's observable behavior.
- Write both languages in the simple present: `RecipeSortBefore/RecipeSortAfter要求a、b为不同的非空字符串` / `RecipeSortBefore/RecipeSortAfter require distinct, non-empty strings for a and b`. Chinese entries drop 了; English entries without a subject start with the base verb (`Keep filter indices in sync after recipe sorting`).
