# Adventure Life · 冒险模式的生活（矮人要塞 DFHack 模组套件）

[简体中文](README.md) · [**English Version (英文版)**](README_EN.md) · [Steam 创意工坊页面文案](steam-workshop/STEAM_WORKSHOP_COPY.md)

**Adventure Life（冒险模式的生活）** 是一套面向 **Dwarf Fortress 53.17** 与 **DFHack 53.17-r1** 的模块化冒险模式扩展套件。本仓库收录以下四个独立模组的**即用发行包（`mods/`）**与**完整源码（`src/`）**——每个模组均已按需内嵌最小核心依赖，无需额外订阅核心前置，支持已有冒险存档直接加载，无需重开新世界。

---

## 包含模组总览

| 模组 | 定位 | 即用包 (`mods/`) | 源码 (`src/`) | 独立手册 | Steam 创意工坊 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **工作与建造** (`Work & Build`) | 建造、家具、钓鱼、工坊、造纸装订、同伴派工、伐木采掘、农牧养蜂、手推车与驮畜 | [`resident_contracts_work`](mods/resident_contracts_work) | [`plugins/work`](src/plugins/work) | [中文](mods/resident_contracts_work/README.md) · [EN](mods/resident_contracts_work/README_EN.md) | [Workshop #3849167042](https://steamcommunity.com/sharedfiles/filedetails/?id=3849167042) |
| **贸易与订单** (`Trade & Orders`) | 冒险世界经济、供货合同与商队承运、两地独立脚钱、自然盘点与信誉、寄售市场、工匠跨城订货、可选 Living Realms 交接 | [`resident_contracts_trade_orders`](mods/resident_contracts_trade_orders) | [`plugins/trade-orders`](src/plugins/trade-orders) | [中文](mods/resident_contracts_trade_orders/README.md) · [EN](mods/resident_contracts_trade_orders/README_EN.md) | [Workshop #3851027212](https://steamcommunity.com/sharedfiles/filedetails/?id=3851027212) |
| **艺术创作** (`Book & Art`) | 作诗、作曲、编舞、演出预览与乐器配方、端详雕刻、分章书稿、旅行日志、抄写阅读与 Markdown 导出 | [`resident_contracts_arts`](mods/resident_contracts_arts) | [`plugins/arts`](src/plugins/arts) | [中文](mods/resident_contracts_arts/README.md) · [EN](mods/resident_contracts_arts/README_EN.md) | [Workshop #3849167173](https://steamcommunity.com/sharedfiles/filedetails/?id=3849167173) |
| **简体中文汉化** (`DFCN`) | 独立 DFCN 简体中文扩展，自动识别已安装的任意 1~3 个玩法模组，短词严格隔离不污染原版 | [`dfcn_resident_contracts_zh_hans`](mods/dfcn_resident_contracts_zh_hans) | [`support/dfcn`](src/support/dfcn) | [中文](mods/dfcn_resident_contracts_zh_hans/README.md) · [EN](mods/dfcn_resident_contracts_zh_hans/README_EN.md) | [Workshop #3849167382](https://steamcommunity.com/sharedfiles/filedetails/?id=3849167382) |

---

## 安装与验证

### 方式一：Steam 创意工坊（推荐）
1. 在 Steam 安装免费工具 **[DFHack](https://store.steampowered.com/app/2346660/DFHack_Dwarf_Fortress_Modding_Engine/)**。
2. 在创意工坊按需订阅上方任意单个或多个玩法模组（如需简体中文，同时订阅 **DFCN** 与本套件的 **简体中文汉化插件**）。
3. 启动游戏并加载已有冒险模式存档（无需新建世界，也无需在创世列表中启用）。

### 方式二：从本仓库手动安装
1. 下载本仓库后，从 [`mods/`](mods/) 目录选择你需要的模组文件夹，复制到《矮人要塞》游戏目录下的 `mods/` 中：
   * Windows：`.../steamapps/common/Dwarf Fortress/mods/`
   * macOS：`~/Library/Application Support/Steam/steamapps/common/Dwarf Fortress/mods/`
2. 重启游戏并加载冒险存档。

### 游戏内检查
在 DFHack 控制台输入：
```text
resident-contracts status
```
即可确认已激活的模组（如 `work`、`trade-orders`、`arts`）。若安装了汉化扩展，还可运行：
```text
resident-contracts l10n
```
核对自动识别到的模组及 DFCN 规则集就绪状态。

---

## 四大模组亮点速览

### 1. 工作与建造 · Work & Build
* **施工与家具**：按 `b` 打开原生风格建造目录，使用随身或脚下真实材料与手持钝器砌墙、铺地、建工坊与整地；右键同层格放置或拆除实体家具。
* **工坊制作与同伴派工**：站在完工工坊/炉窑内按 `x` 或右键占地「在这里制作」，支持造纸、制卷轴/书帖与装订；可将准备好的工坊任务通过原生 `k` 对话分派给同伴接手。
* **钓鱼与野外作业**：靠近可见未结冰水面按 `x` →「钓鱼」；右键树干、岩壁或石面完成伐木、采掘、打磨与原生选图雕刻。
* **农牧与运输**：两角框选农田、蜂箱分群采蜜、笼陷阱、提桶挤奶、剪毛与牵引动物；手推车/矿车逐格校验坡道与占用并支持快旅携带；对自有驮畜按 `k` →「交易」可无偿批量装卸，按 `Alt+P` 卸在脚下。

### 2. 贸易与订单 · Trade & Orders
* **冒险模式每日世界经济**：据点每日依据人口消耗、工坊产能、工程需求与市场库存结算，持续缺货产生季度供货合同，商号沿真实路网派发商队；未装 Living Realms 首次进入冒险模式时会自动预演并结算开局前 14 个矮人日的商队与供需。
* **商队承运与两地独立脚钱**：按 `k` 找贸易负责人接单并当场领本地脚钱与采买款；在指定商铺买齐实物运抵收货点卸下并向贸易官/约定店主报到领到付（两地按各自已知信誉、负责人性格与当地繁荣度独立定价）。
* **自然盘点、分摊与信使传誉**：知情职员或约定店主自然经过收货点时清点入库，同规格替代品同样履约，多队交货按需求比例分摊并平分额外货值；信使沿商路传回评价，影响未来接单与报价。
* **工匠订货、寄售市场与自由跑商**：向本地工匠下单或请登记店主沿已有商路跨城调货；在贸易站寄售实物由居民与商号在离场后分批购买；杂货铺备出木手推车，畜主出售笼中驮畜；快旅地图标出在途商队与交付目标。
* **可选 Living Realms 跨模式交接**：兼容 Render 的 [Living Realms](https://steamcommunity.com/sharedfiles/filedetails/?id=3848401900) **0.5.1 / 0.5.0 / 0.4.0**，支持要塞与冒险同一时间线交接库存、资金、供货合同与商队；不装 Living Realms 也可完全独立运行。

### 3. 艺术创作 · Book & Art
* **演出预览与乐器配方**：按 `P` 预览曲式/作品的场地、伴奏、声部与乐器，点击乐器名称查看本世界的部件、材料与总装工坊。
* **诗乐舞创作与雕刻取材**：支持简易、精细、改编与原版快速创作，双栏调整相容节奏、速度、诗节与舞段；右键石刻「端详这幅雕刻」可在后续创作中复用图样。
* **书稿、旅行日志与导出**：`i` → 书帖/卷轴 →「…」开始写作或撰写私密旅行日志，支持分章续写、版本保留、抄写、`Ctrl+R` 阅读，支持 64 KiB UTF-8 文本导入以及 `resident-contracts export-book` 导出 Markdown。

### 4. 简体中文汉化 · Simplified Chinese (DFCN)
* 独立 DFCN 扩展包，无需创世启用，订阅即自动加载。
* 自动识别当前已安装的 `work`、`trade-orders`、`arts` 任意组合，所有通用短词均严格限定在 `::resident_contracts` 专属域内，不影响原版界面及其他 Mod。

---

## 模块合装联动

* **工作 + 艺术创作**：自己造纸、制作书帖与卷轴并装订成书，直接用来写作、抄录，并将端详过的雕刻复用于作品与工坊装饰。
* **工作 + 贸易与订单**：共用 `support/transport` 车辆与驮畜体系，手推车与驮畜操作入口自动去重、无缝共享；亲手造出的商品可直接运往贸易站寄售或跨城贩运。
* **任意玩法 + 简体中文汉化**：按装入的玩法自动匹配对应词表与规则，中英文随时切换且存档完全互通。

---

## 目录结构

* [`mods/`](mods/)：四个可直接复制到 `Dwarf Fortress/mods/` 的独立发行包（不含 Windows 原生 DLL）。
* [`src/`](src/)：对应四个模组的完整 Lua / Raw / 词表源码与共用支持库。
* [`steam-workshop/`](steam-workshop/)：四个模组的中英文 Steam 创意工坊页面 BBCode 说明文案。
