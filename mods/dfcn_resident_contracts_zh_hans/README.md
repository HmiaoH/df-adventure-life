# Adventure Life - 简体中文汉化 (DFCN)

[简体中文](README.md) · [English](README_EN.md) · [返回仓库主页](../../README.md)

本扩展为 **Adventure Life（冒险模式的生活）** 系列模组提供完整的 DFCN 简体中文词表与递归规则集。

## 安装与使用
1. 安装并启用 **DFCN** 简体中文汉化框架，以及至少一个 Adventure Life 玩法模组（`Work & Build`、`Trade & Orders`、`Book & Art`）。
2. 通过 Steam 创意工坊订阅，或将本目录 `dfcn_resident_contracts_zh_hans/` 复制到 `Dwarf Fortress/mods/`。
3. 无需在创建世界时启用——DFCN 启动时会自动挂载 `dfcn-extension.toml`、`dfcn/translations.tsv` 与 `dfcn/rulesets/zh-Hans/`。
4. 在游戏内 DFHack 控制台输入 `resident-contracts l10n` 或 `resident-contracts status`，即可查看自动识别到的玩法模组和汉化就绪状态。

## 特性
* 自动识别当前已安装的 `work`、`trade-orders`、`arts` 任意单个或多个组合。
* 覆盖原生对话、右键菜单、工坊配方与用料、商队货单与寄售、诗乐舞创作、书稿阅读与动态提示。
* 所有短词严格限定在 `::resident_contracts` 专属作用域内，不干扰原版界面及其他第三方模组。
* 存档与运单可在中英文界面之间自由切换并继续使用。
