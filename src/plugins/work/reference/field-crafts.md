# 旧版野外木雕存档兼容

冒险地图上的 `x` 继续打开游戏原版操作。旧版扩展在其中加入的野外木雕入口已移除。

安装器保留 `RC_CARVE_WOODEN_CUP`、`RC_CARVE_WOODEN_BOWL`、`RC_CARVE_WOODEN_FIGURINE` 三个原生反应编号，供使用过旧版配方的世界读取。只更新其他组件时，安装器也会更新游戏目录中已存在的旧木雕 raw。跨机器搬迁旧档时可用 `python3 install.py --plugin work "/path/to/Dwarf Fortress"` 安装相同的兼容定义。 [兼容 raw](../raws/reaction_resident_contracts_field_wood.txt)

木制小像可在工艺品工坊制作，并能指定图像。 [工坊图像作业](worksites.md#工坊图像作业)
