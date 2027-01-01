local function zheng(zh, en)
	local LOC = {
		zh = zh,
		zht = zh,
	}
	return LOC[locale] or en
end

version = "5.0"
name = "Glassic API"
author = zheng("鸭子乐园", "Ducklantis")
changelog = zheng(
	[[
- 5.0 不再向全局或模组环境注入 GlassicAPI。请先更新所有依赖旧接口的模组，再载入存档
- 在 modmain.lua 中用 require("glassicapi").ForMod(env) 注册内容。库须在同一模式下启用，且优先级严格高于调用模组
- 使用 Mods In Menu 时，珍宝柜无需加载角色实体即可显示并保留模组角色的皮肤选择
- 在 modclientmain.lua 中，请先用 Skins.Register 登记皮肤，再调用 AddModCharacter，以免默认皮肤名称冲突
- 使用 require("glassicapi") 查询共享数据。加载、绑定和查询均不安装游戏钩子
- Assets 从调用模组的目录加载本地资源。Actions.Register 按调用模组注册独立动作，不再共用 COMMON_ACTION
- Recipes 只对指定分类的已有成员排序
- Tech.ExtendTree 可在 AddSimPostInit 中同步扩展后加载模组的已有科技树
- 首次成功调用 Skins.Register 时加载玻璃制品稀有度和相关资源。拥有新皮肤不自动解锁配方，角色限制与拥有资格分开判定
- Strings 合并字符串并加载翻译。通过 glassicapi/upvalue 和 glassicapi/tools/translation 分别引入调试与翻译工具
- 保留原版升级和附属实体继承的物品外观，在分片间同步被堵住的洞穴、洞穴和楼梯的外观
- 角色默认皮肤定义无效时，出生和读档使用角色原始外观
- 备份底盘等实体读档时保留复制的角色外观
- 衣柜查询角色形态时跳过无效的已登记皮肤，保留原有索引
- 登记科技时保留配方中的 TECH.LOST 需求等级，联网同步的等级仍限于 0–7
- 衣柜开启“仅显示冒险家最适”时，Skins.Register 登记的对应角色皮肤仍可见
- 动作执行和动态选态函数报错时显示注册模组和动作 ID
- 配方排序、搜索隐藏和稀有度名称的参数错误显示调用模组
- Tech.Register 以原版加载 components/builder 的时间为加成科技注册截止点
]],
	[[
- 5.0 no longer injects GlassicAPI into globals or mod environments. Update all mods that use the old API before loading a save
- Register content with require("glassicapi").ForMod(env) in modmain.lua. Enable the library in the same game mode with strictly higher priority than the calling mod
- With Mods In Menu, the Curio Cabinet shows and preserves mod character skin selections without loading the playable prefab
- Call Skins.Register before AddModCharacter in modclientmain.lua to avoid a default skin ID conflict
- Query shared data with require("glassicapi"). Loading, binding and querying install no game hooks
- Assets loads local files from the calling mod's directory. Actions.Register gives each mod its own actions instead of sharing COMMON_ACTION
- Recipes sorts existing members of a named filter only
- Tech.ExtendTree can update an existing tree from a later-loading mod synchronously in AddSimPostInit
- The first successful Skins.Register call loads the Glassic rarity and assets. New skins do not unlock recipes automatically. Ownership and character restrictions are separate
- Strings merges strings and loads translations. Require glassicapi/upvalue and glassicapi/tools/translation separately for debugging and translation tools
- Preserve item appearances inherited by vanilla upgrades and attached effects, and mirror Plugged Sinkhole, Sinkhole and Stairs skins across shards
- Use the character's original appearance on spawn and load if the default skin definition is invalid
- Preserve copied character appearances when loading entities such as the Backup Chassis
- Skip invalid registered skins when the Wardrobe looks up a character's form without changing skin indices
- Preserve TECH.LOST recipe requirements during tech registration and keep networked levels within 0–7
- Keep matching skins registered with Skins.Register visible when the Wardrobe's Survivor Filter is on
- Include the registering mod and action ID in errors from action functions and dynamic state selectors
- Identify the calling mod in argument errors for recipe sorting, search hiding and rarity names
- Tech.Register accepts bonus tech until the game loads components/builder
]]
)
description = zheng("版本: ", "Version: ")
	.. version
	.. zheng("\n\n更新内容:\n", "\n\nChanges:\n")
	.. changelog
	.. "\n"
	.. zheng("“帮助你快速创建一个模组以及制作皮肤。”", '"helps create mod and mod skins quickly."')

priority = 2147483647

api_version = 10
dst_compatible = true
all_clients_require_mod = true

icon_atlas = "images/modicon.xml"
icon = "modicon.tex"

folder_name = folder_name or "workshop-"
if not folder_name:find("workshop-") then
	name = name .. " - DEV"
end
