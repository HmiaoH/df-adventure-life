# 工作 · Work

[简体中文](#简体中文) · [English](#english) · [插件玩法手册](../../README.md#插件玩法手册)

## 简体中文

工作插件为冒险模式提供建造、钓鱼、工坊制作、同伴派工、野外作业、农牧和车辆运输。适用于 Dwarf Fortress 53.17 与 DFHack 53.17-r1。

### 安装

退出游戏，在仓库根目录执行下列命令。重启后载入冒险存档，在 DFHack 控制台运行 `resident-contracts status`，确认列出 `work`。安装器会补齐共用库与 DFCN 扩展。汉化显示取决于游戏内已启用的 DFCN。

```sh
python3 install.py --plugin work "/path/to/Dwarf Fortress"
```

同一条命令可重复填写 `--plugin` 选择合装范围。省略该参数会启用全部四个玩法插件。

### 玩法入口

| 玩法 | 从哪里进入 | 条件与结果 |
| --- | --- | --- |
| 施工、家具 | 按 `b` 打开建造目录。右键同层目标格可安放或拆下成品。 | 墙或地板各耗一件合格原木、岩块或方块，并要求手持可重复使用的钝器。家具安装使用手中的实际成品。选址时可查看场地和用料限制。 |
| 钓鱼 | 靠近可见水面，按 `x` →「钓鱼」，用鼠标或方向键选相邻水面。 | 身边有未结冰且可指选的水面时才显示。一次确认发起一次原生 `Fish` 作业，基础为 16 个工作节拍，由引擎结算未处理的渔获。无需鱼竿、鱼饵或工坊。 |
| 工坊制作、造纸与装订 | 站进完工工坊或炉窑，按 `x` 选工种；也可右键建筑占地选「在这里制作」。 | 逐槽挑选合格实物。耗材可来自随身和工坊，配方指定的手持工具须握在手中。造纸、制卷轴、制书帖和装订使用各自的原生配方，装订保留原书页引用。 |
| 同伴派工 | 从原生工坊准备任务，选择保留任务，然后在原生对话请具体同伴接手。 | 候选根据技能、关系、可达性和手头事务答应、推迟或拒绝。可向接手人查询或叫停。在同一冒险者名下同时最多登记一项同伴工坊作业。 |
| 伐木、采掘、石面 | 在目标旁右键树干、可开凿地块或石面。 | 分别使用斧、镐或手持锐利小刀。图样通过原生选择器确认，作业完成后改变实际地形或刻面。 |
| 农耕与养蜂 | 按 `b` 整地，右键农田或蜂箱。成熟作物用原生 `g` 收取。 | 农田通过两个角确定矩形。播种和施肥消耗选定材料。活蜂群随蜂箱计时，分群和采收按当前蜂种规则。 |
| 畜牧与车辆 | 在实物或动物旁右键，查看牵引、松开、采集或安置选项。对自有驮畜按 `k` 选择「交易」装卸货物。 | 驮运交易可在同层横纵各 9 格内批量搬运和选堆量，无需付款。选「取出并放置在地上」（`Alt+P`）会把取出的货放在脚下，同时照常装上另一侧选中的货。可单选装在袋中的货物。挤奶需手持空提桶，剪毛需合格利器。牵引占用空手。车辆逐格检查地形、坡道及占用，移动和快旅期间仍追踪同一辆车及其货物。 |

工作开始后可用「停止行动」暂停。「继续」每次推进 10 个游戏时刻，也可持续至完工。取消会释放仍由该项作业保留的材料或工具；已消耗的实物按实际作业状态结算。详细用料、产量、工具、阶段和例外见下列参考。

[现场工作与工坊](reference/worksites.md) · [畜牧](reference/husbandry.md) · [车辆](reference/mobility.md) · [原生配方](../../support/production/README.md) · [旧木雕反应编号](reference/field-crafts.md)

合装 [艺术创作](../arts/README.md) 可在书帖或卷轴上写作，并为雕刻复用已研读的图样；合装 [交互](../interaction/README.md) 可向工匠订货、跟师傅学习并请他验看自己的成品。

## English

Work adds construction, fishing, workshop crafting, companion work, field jobs, farming, animal handling, and transport to Adventure Mode. It targets Dwarf Fortress 53.17 and DFHack 53.17-r1.

### Installation

Exit the game and run the command below from the repository root. Restart, load an Adventure save, and run `resident-contracts status` in the DFHack console. The active list should include `work`. The installer includes the shared libraries and the DFCN extension. Chinese text appears when the game loads the DFCN extension.

```sh
python3 install.py --plugin work "/path/to/Dwarf Fortress"
```

Repeat `--plugin` in the same command to select a combination. Omit it to activate all four gameplay plugins.

### Playing

| Activity | Where to start | Requirements and results |
| --- | --- | --- |
| Construction and furniture | Press `b` for the build catalog. Right-click a tile on the current level to install or remove furniture. | A wall or floor consumes one eligible log, boulder, or block and requires a wielded blunt tool, which is retained. Furniture installation uses the actual hauled furnishing. Site placement shows terrain and material restrictions. |
| Fishing | By visible water, press `x`, choose **Go fishing**, and point to the adjacent water with the mouse or arrow keys. | Unfrozen, reachable water must be visible nearby. Each confirmation starts one native `Fish` job with 16 base work steps. The engine determines the unprocessed catch. A rod, bait, and workshop are unnecessary. |
| Crafting, paper, and bookbinding | Stand in a finished workshop or furnace and press `x`, or right-click its footprint and choose **Craft at this workshop**. | Select the actual inputs for each slot. Consumables may come from carried or workshop stock. Wield any hand tool required by the recipe. Paper, scroll, quire, and binding jobs use their respective native recipes. Binding retains the written content references. |
| Companion assignments | Prepare a native workshop job, leave it available for a companion, and speak to the companion through native conversation. | Acceptance, deferral, and refusal depend on skill, relationships, access, and current activity. Ask the assigned companion about progress or stopping. Each adventurer can have one companion workshop assignment at a time. |
| Felling, digging, and engraving | Right-click a nearby tree trunk, diggable tile, or stone surface. | Use an axe, pick, or wielded sharp knife respectively. Confirm an engraving image through the native selector. Completed work changes the actual terrain or carved surface. |
| Farming and beekeeping | Use `b` to prepare a plot; right-click a plot or hive for current actions. Use native `g` to gather a mature crop. | Select two corners for a rectangular plot. Sowing and fertilizing consume the selected inputs. A hive tracks its live colony and uses the world's bee type to determine splitting and harvest. |
| Animals and transport | Right-click the actual animal, cart, or fixture. To move goods to or from your own pack animal, use `k` and choose Trade. | Choose individual stacks, quantities, or goods inside bags without payment while on the same level and within nine tiles on each axis. **Retrieve and place on the ground** (`Alt+P`) sets the retrieved goods at your feet and still loads the goods selected on your side. Milking needs a wielded empty bucket and shearing needs a suitable sharp tool. Leading or pulling occupies a hand. Transport checks terrain, ramps, and occupancy as it moves, retaining the cart and its actual cargo during fast travel. |

Use **Stop action** to pause a job. **Continue working** advances 10 game ticks at a time, and continuous work can run until completion. Cancellation releases resources still reserved by the job. Consumption depends on what the job has already performed. The references give recipes, tool requirements, yields, and job stages.

[Field work and workshops](reference/worksites.md) · [Animal handling](reference/husbandry.md) · [Transport](reference/mobility.md) · [Native production recipes](../../support/production/README.md) · [Legacy reaction IDs](reference/field-crafts.md)

Install [Arts](../arts/README.md) alongside Work to write on crafted media and reuse studied engravings. Install [Interaction](../interaction/README.md) to commission goods, take lessons, or have a teacher review your finished work.
