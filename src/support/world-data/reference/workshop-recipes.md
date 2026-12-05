# 冒险工坊配方设置

游戏安装目录下的 `dfhack-config/resident-contracts/workshop-recipes.json` 可直接编辑。第一次安装会复制默认设置，后续安装保留该文件。关闭并重新打开工坊后，游戏读取最新设置。JSON 格式、字段或材质令牌有误时，面板会提示错误，DFHack 控制台会给出路径和出错位置。

下例为木工坊的要塞作业设定利器要求。第二条在此基础上将木方的第一槽设为两份橡木，产出改为六件。把改动写进已有规则或添加新的规则。每座工坊类型只接受一条默认规则，每个作业只接受一条专属规则。

```json
{
  "version": 1,
  "rules": [
    {"building": "Workshop", "subtype": "Carpenters", "tools": ["EDGE"]},
    {
      "building": "Workshop",
      "subtype": "Carpenters",
      "job": "ConstructBlocks",
      "materials": {"1": {"count": 2, "material": "PLANT_MAT:OAK:WOOD"}},
      "output_count": 6
    }
  ]
}
```

- `building` 为 `Workshop` 或 `Furnace`，`subtype` 为相应的 DFHack 工坊类型。自定义工坊或熔炉使用 `Custom`，并填写 `custom` 为建筑原始定义的编号，如 `SCREW_PRESS`。
- `job` 为 DFHack 原生作业名，`reaction` 为原始反应编号。只填写其中一项可指定一项作业。两项均省略时，这条规则适用于整座工坊。作业专属规则继承工坊默认值，填写的字段会整体替换默认值。`"tools": []` 清空默认工具，`"materials": {}` 清空默认材料限制。
- `tools` 可填 `EDGE` 利器、`BLUNT` 钝器、`HAMMER` 锤、`AXE` 斧、`PICK` 镐、`CARVING_KNIFE` 雕刻刀（原版 `ITEM_TOOL_KNIFE_CARVING`，须有锋刃）。每个条目都需要选出可用实物，完工后可以继续使用。利器可用锋利的原版雕刻刀，钝器可用原版战锤或硬头锤。
- 图像作业更新后会使用该作业的专用工具默认值。可新增一条具体的 `job` 规则覆盖，例如给 `Clothiers` 的 `SewImage` 配置 `tools: ["EDGE"]`。 [图像作业的默认工具](../../../plugins/work/reference/worksites.md#工坊图像作业)
- `materials` 的键是从 `"1"` 开始的原生输入槽编号。`"1": 2` 把第一槽改为两份。也可用 `{"count": 2, "material": "PLANT_MAT:OAK:WOOD"}` 同时指定件数和材质，或只填写其中一个字段。设定材质后，选料仍须满足原生输入槽的物品类型和其他条件。
- `output_count` 为每次作业的成品总件数，范围为 1 至 100。支持木方和石块（`ConstructBlocks`）、床等普通家具、独轮车、空皮包（`ConstructBag`）、背包、箭袋、盾、武器和铁砧等可单独核对的普通成品。配对装备、带尺寸的护甲、原始反应的多种产物及需要特殊记录的成品会显示不支持的提示。工具默认值可放在工坊规则中，按作业填写用料和产量可直接对照原生输入槽。

作业按原有流程使用选定的原料。确认工坊、冒险者和这次作业的成品后，插件按配置交付，并保留原生成品的材质、品质和物品子类。保存退出后继续已暂停的作业时，会接手同一条原生作业和当时的配置。如果原生作业已结束且无法核实这一批产物，冒险日志会说明原因，产物保持原状。

冒险配方按游戏原始定义执行。要塞模式和居民订货继续使用各自的配方和工作流程。要恢复整份默认配置，可将项目中的 [默认文件](../config/workshop-recipes.json) 复制到游戏配置目录。
