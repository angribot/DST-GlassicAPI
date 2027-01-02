local function zheng(zh, en)
	local LOC = {
		zh = zh,
		zht = zh,
	}
	return LOC[locale] or en
end

version = "4.99.5"
name = "Glassic API"
author = zheng("鸭子乐园", "Ducklantis")
changelog = zheng(
	[[
- Actions.Register 支持原版 Action 构造参数
- Actions.Register 支持多种动作文本及 strfn
- Actions.Register 支持通过 condition 设置动作状态的进入条件
- 动作回调报错时显示注册模组和动作 ID

最近更新：
- 模组首次使用旧 GlassicAPI 接口时，日志显示模组名和调用位置，提示在 5.0 之前改用 require("glassicapi")
- 支持通过 TUNING.ALLOW_CROSS_CHARACTER_BASE_SKINS 启用跨角色基础皮肤套用
- 跨角色套用保留皮肤所有权和角色使用限制
- 修复其他模组调用清洁扫把的 CastSpell 时省略施法者导致的崩溃
- 使用 Mods In Menu 时，珍宝柜无需加载角色实体即可显示并保留模组角色的皮肤选择
- 在 modclientmain.lua 中，请先用 Skins.Register 登记皮肤，再调用 AddModCharacter，以免默认皮肤名称冲突
- 4.99 同时支持旧 GlassicAPI 接口和 require("glassicapi").ForMod(env)，旧接口在 5.0 移除
- 在 modmain.lua 中绑定新接口前，请确保库已启用且优先级严格高于调用模组
- Assets 从调用模组的目录加载本地资源，Actions 按调用模组注册独立动作
- Recipes 只在指定分类内排序已有成员
- Tech.ExtendTree 可在 AddSimPostInit 中同步扩展后加载模组的已有科技树
- Skins.Register 与旧皮肤接口共享索引，新皮肤可分别设置拥有资格和适用角色，不自动解锁配方
- Strings 提供字符串合并和翻译加载，调试与翻译工具可分别通过 glassicapi/upvalue 和 glassicapi/tools/translation 引入
- 修复开启模组初始化日志时旧动作和预制物回调注册失败的问题
- 旧皮肤接口沿用已有索引和模组配方解锁资格，兼容省略物品类型的旧定义
- 保留原版升级和附属实体继承的物品外观，在分片间同步被堵住的洞穴、洞穴和楼梯的外观
- 角色默认皮肤定义无效时，出生和读档使用角色原始外观
- 备份底盘等实体读档时保留复制的角色外观
- 衣柜查询角色形态时跳过无效的已登记皮肤，保留原有索引
- 登记科技时保留配方中的 TECH.LOST 需求等级，联网同步的等级仍限于 0–7
- 衣柜开启“仅显示冒险家最适”时，Skins.Register 登记的对应角色皮肤仍可见
- 动作执行、动态选态和旧皮肤授权回调报错时显示注册该函数的模组
- 配方排序、搜索隐藏和稀有度名称的参数错误显示调用模组
- Tech.Register 以原版加载 components/builder 的时间为加成科技注册截止点
- 旧 AddTech 复用重复声明的科技，过晚声明加成时提示同步限制
]],
	[[
- Actions.Register supports vanilla Action constructor options
- Actions.Register supports multiple action labels and strfn
- Actions.Register supports state entry conditions through condition
- Action callback errors identify the registering mod and action ID

Recent Changes:
- Log a warning with the mod name and calling line when a mod first uses the legacy GlassicAPI, asking it to move to require("glassicapi") before 5.0
- Support cross-character base skins through TUNING.ALLOW_CROSS_CHARACTER_BASE_SKINS
- Preserve skin ownership and character restrictions when applying another character's base skin
- Fix a crash when another mod calls CastSpell on the Clean Sweeper without a caster
- With Mods In Menu, the Curio Cabinet shows and preserves mod character skin selections without loading the playable prefab
- Call Skins.Register before AddModCharacter in modclientmain.lua to avoid a default skin ID conflict
- 4.99 supports both the legacy GlassicAPI and require("glassicapi").ForMod(env). Version 5.0 removes the legacy API
- Before binding the new API in modmain.lua, enable the library with strictly higher priority than the calling mod
- Assets loads local files from the calling mod's directory and Actions registers distinct actions under that mod
- Recipes sorts existing members of a named filter only
- Tech.ExtendTree can update an existing tree from a later-loading mod synchronously in AddSimPostInit
- Skins.Register shares indices with the legacy skin API. New skins separate ownership from character restrictions and do not unlock recipes automatically
- Strings merges strings and loads translations. Require glassicapi/upvalue and glassicapi/tools/translation separately for development tools
- Fix legacy action and prefab callback registration failures when mod initialization logging is enabled
- Preserve existing indices and mod recipe unlocks for legacy skins, including item definitions that omit the type
- Preserve item appearances inherited by vanilla upgrades and attached effects, and mirror Plugged Sinkhole, Sinkhole and Stairs skins across shards
- Use the character's original appearance on spawn and load if the default skin definition is invalid
- Preserve copied character appearances when loading entities such as the Backup Chassis
- Skip invalid registered skins when the Wardrobe looks up a character's form without changing skin indices
- Preserve TECH.LOST recipe requirements during tech registration and keep networked levels within 0–7
- Keep matching skins registered with Skins.Register visible when the Wardrobe's Survivor Filter is on
- Identify the registering mod when an action, dynamic state selector or legacy skin ownership callback fails
- Identify the calling mod in argument errors for recipe sorting, search hiding and rarity names
- Tech.Register accepts bonus tech until the game loads components/builder
- Reuse duplicate legacy AddTech declarations and warn about missing bonus synchronization on late registration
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
