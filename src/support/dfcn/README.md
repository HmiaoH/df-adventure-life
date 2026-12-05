# DFCN 简体中文

安装并启用 DFCN 的简体中文语言后，原生对话、右键选项、配方和反馈使用中文。动态句中的姓名、材质、数量、品质、方位和物品名按当前对象填入。状态与约定可在中英文之间切换后继续使用。

## 到哪里查一句话

下表列出全部词条源。TSV 每行对应一句英文和一种中文表达；例如车辆表中的「拉住」和「松开」带入当前车辆的实际名称。TOML 处理组合词与识别规则。覆盖一类显示文字不代表该类的所有事件都已在世界中发生。

| 要核对的显示内容 | 词表 |
| --- | --- |
| 原生菜单、物品名、方向与通用反馈 | [strings.tsv](i18n/strings.tsv)、[gameplay.tsv](i18n/gameplay.tsv)、[dfcn-extension.toml](i18n/dfcn-extension.toml)、[item_name.toml](i18n/item_name.toml)、[action_catalog.tsv](i18n/action_catalog.tsv)、[action_icons.tsv](i18n/action_icons.tsv)、[tracker.tsv](i18n/tracker.tsv) |
| 委托、职业、订货与传闻 | [dialogue.tsv](i18n/dialogue.tsv)、[professions.tsv](i18n/professions.tsv)、[quest_context.tsv](i18n/quest_context.tsv)、[personal_needs.tsv](i18n/personal_needs.tsv)、[rumors.tsv](i18n/rumors.tsv) |
| 经历、归因、报信与更正 | [experience_learning.tsv](i18n/experience_learning.tsv)、[beliefs_learning.tsv](i18n/beliefs_learning.tsv)、[memory_events_learning.tsv](i18n/memory_events_learning.tsv)、[quest_memory_learning.tsv](i18n/quest_memory_learning.tsv)、[quest_news_learning.tsv](i18n/quest_news_learning.tsv)、[order_memory_learning.tsv](i18n/order_memory_learning.tsv) |
| 施工、选址、挖掘与家具 | [build_catalog.tsv](i18n/build_catalog.tsv)、[dig_menu.tsv](i18n/dig_menu.tsv)、[fort_jobs.tsv](i18n/fort_jobs.tsv)、[fort_work.tsv](i18n/fort_work.tsv)、[furniture.tsv](i18n/furniture.tsv)、[site_work.tsv](i18n/site_work.tsv)、[surface_work.tsv](i18n/surface_work.tsv) |
| 工坊生产、配方、选料和同伴接手 | [native_workshop.tsv](i18n/native_workshop.tsv)、[workshop_crafting.tsv](i18n/workshop_crafting.tsv)、[workshop_builtins.tsv](i18n/workshop_builtins.tsv)、[workshop_menu.tsv](i18n/workshop_menu.tsv)、[workshop_reactions.tsv](i18n/workshop_reactions.tsv)、[workshop_rules.tsv](i18n/workshop_rules.tsv)、[workshop_selection.tsv](i18n/workshop_selection.tsv)、[workshop_conversation.tsv](i18n/workshop_conversation.tsv)、[workshop_yield.tsv](i18n/workshop_yield.tsv)、[crafts.toml](i18n/crafts.toml)、[vehicle_crafts.tsv](i18n/vehicle_crafts.tsv) |
| 田地、蜂群、畜牧与车辆 | [animals.toml](i18n/animals.toml)、[farm.tsv](i18n/farm.tsv)、[beekeeping.tsv](i18n/beekeeping.tsv)、[apiary_workshops.tsv](i18n/apiary_workshops.tsv)、[husbandry.tsv](i18n/husbandry.tsv)、[lead_animal.tsv](i18n/lead_animal.tsv)、[carts.tsv](i18n/carts.tsv) |
| 音乐、诗舞、创作与教学 | [bard.tsv](i18n/bard.tsv)、[composition.tsv](i18n/composition.tsv)、[verse_dance.tsv](i18n/verse_dance.tsv)、[learning.tsv](i18n/learning.tsv)、[art_memory_learning.tsv](i18n/art_memory_learning.tsv)、[craft_learning.tsv](i18n/craft_learning.tsv)、[performance_learning.tsv](i18n/performance_learning.tsv) |
| 书籍、抄本、图书馆与借约 | [books.tsv](i18n/books.tsv)、[library_learning.tsv](i18n/library_learning.tsv)、[loan_learning.tsv](i18n/loan_learning.tsv)、[manuscript_learning.tsv](i18n/manuscript_learning.tsv) |

站在完工且可用的工坊或炉窑内按 `x`，有额外项目时会显示「工坊作业」及其说明。原版冒险制作分类仍可使用。旧版「野外木雕」入口已移除，三个反应编号保留供旧存档读取。 [原生制作入口](../../plugins/work/reference/worksites.md#按-x-亲手制作) · [旧存档兼容](../../plugins/work/reference/field-crafts.md)

工坊材料提示另标明哪件是保留工具。对话包含问话、答复、传闻与事后提示；部分动态搜索关键词沿用英文，可以在原生搜索框中使用。个人需求的分支与措辞还来自共用的需求表，职业货名会引用知识库。游戏窗口何时接受中文输入由输入法包管理。[居民需求表](../../knowledge/need-requests.json) · [知识库](../../knowledge/README.md) · [输入法](../ime/README.md)

此支持组件随所选玩法安装。[语言包版本](i18n/info.txt) · [组件清单](plugin.json)
