# 艺术创作 · Arts

[简体中文](#简体中文) · [English](#english) · [插件玩法手册](../../README.md#插件玩法手册)

## 简体中文

艺术创作插件扩展冒险模式的作诗、作曲、编舞、演出、手稿和阅读。适用于 Dwarf Fortress 53.17 与 DFHack 53.17-r1。单装可用现有形式、书帖、卷轴和书籍体验下列玩法。

### 安装

退出游戏后，在仓库根目录执行。重启并进入冒险存档，在 DFHack 控制台运行 `resident-contracts status`，确认列出 `arts`。安装器会补齐共用库与 DFCN 扩展。汉化显示取决于游戏内已启用的 DFCN。重复填写 `--plugin` 可选择合装，省略该参数会启用全部四个玩法插件。

```sh
python3 install.py --plugin arts "/path/to/Dwarf Fortress"
```

### 演出与创作

- 按 `P` 打开原生演出。选实际掌握的形式或作品，预览场地、伴奏、声部及所需的便携或固定乐器。点乐器名称可查当前世界的材料、部件和工坊。演出由原生检查场地、角色和乐器后执行。
- 从「创作」进入作诗、作曲或编舞，选角色已掌握的底本。可走简易、精细或原版快速流程；同底本有已知作品时可改编。简易模式选题后进入原生计时，精细模式在双栏窗编辑相容的结构参数。只改题名或题材时沿用底本形式，编排改变时使用独立形式。
- 在相邻石面右键「端详这幅雕刻」。记录有实际图样的刻面，可在作品选题时复用。原生命名和选图结束后回到当前编辑位置。

[原生形式、声部与配方](reference/art-forms.md)

### 书稿、抄写与阅读

| 动作 | 入口和规则 |
| --- | --- |
| 写书或日志 | `i` → 实际书帖或卷轴 →「…」。从「开始写作」选简易或精细，或直接选「旅行日志」。书帖支持分章，卷轴承载单篇。 |
| 存稿与续写 | 精细窗用 `Tab` 切栏，`Ctrl+S` 保存。编辑后的草稿从同一物品继续。未修改按 Esc 返回时不会新建草稿。本人写过且未装订的书帖可续写，旧章只读，先前抄本继续引用其原版本。 |
| 定稿 | 扩展书写需要可用空手、空闲状态和合格实物。书帖新章可选 1、4 或 12 页。精细落笔耗时为 6 游戏时刻加每新写一页 2 时刻；卷轴正文按一份计。旅行日志须至少写一篇非空正文。 |
| 抄写和阅读 | 从空白介质选底本，或从已写作品选目标介质。底本、作者、目标和用时在开工前确认。分章作品配书帖，单篇和演艺录本配卷轴。抄本保留原作者与版本。原生「阅读」结算知识与经验；已读的原件和本人作品可从「…」或 `Ctrl+R` 查看已记录正文。 |
| 导入与导出 | 编辑正文时可载入游戏目录下 `dfhack-config/resident-contracts-manuscript.txt` 的有效 UTF-8 文本，最大 64 KiB。定稿的自撰正文可在已加载世界用 `resident-contracts export-book "书名"` 或 `resident-contracts export-book --edition ID` 导出 Markdown。 |

合装 [工作](../work/README.md) 可自己制纸、做介质和装订。合装 [交互](../interaction/README.md) 可请教、看听众反应、约返场、借书、售书和捐书。结课后可在「精细写作 → 体裁」把经老师验看的工艺课写成单篇笔记。

[书籍与界面的实机记录](../../docs/repro/art-creation-blueprint-acceptance.md)

## English

Arts extends Adventure Mode with poetry, music, choreography, performance, manuscript editing, and reading. It targets Dwarf Fortress 53.17 and DFHack 53.17-r1. The standalone plugin works with existing forms, quires, scrolls, and books.

### Installation

Exit the game and run this command from the repository root. Restart, load an Adventure save, and run `resident-contracts status` in the DFHack console. The active list should include `arts`. The installer includes the shared libraries and the DFCN extension. Chinese text appears when the game loads the DFCN extension. Repeat `--plugin` to select a combination, or omit it to activate all four gameplay plugins.

```sh
python3 install.py --plugin arts "/path/to/Dwarf Fortress"
```

### Performance and composition

- Press `P` for the native performance menu. Choose a known form or work to preview the venue, accompaniment, parts, and portable or built instruments. Click an instrument to inspect the world's parts, materials, and workshops. The game makes the final checks and runs the performance.
- Under **Compose**, choose poetry, music, or choreography and a form your adventurer knows. Choose simple, detailed, or native quick composition. An existing known work based on the same form can be adapted. Simple composition starts native timed work after selecting a subject. The detailed editor offers compatible structure changes. A title or subject change keeps the base form, while an altered arrangement uses a separate form.
- Right-click a nearby engraved surface and choose **Study this engraving** to record the actual image and reuse it as a subject. The native name and image selectors return to the current editing position.

[Native forms, parts, and instruments](reference/art-forms.md)

### Manuscripts, transcription, and reading

| Action | Where to start and what to expect |
| --- | --- |
| Write a book or journal | Press `i`, select an actual quire or scroll, and open its **…** actions. Use **Start writing** to choose simple or detailed writing, or select **Travel journal** directly. Quires support chapters. Scrolls carry a single work. |
| Save or continue a draft | Use `Tab` to change panes and `Ctrl+S` to save in the detailed editor. Continue an edited draft from the same item. Pressing Escape after only viewing the draft creates no record. An unbound quire you wrote can take more chapters. Published chapters are read-only, and earlier copies retain their own version. |
| Publish | Extended writing needs an available hand, an idle adventurer, and an eligible medium. New quire chapters can take 1, 4, or 12 pages. Detailed writing takes 6 game ticks plus 2 per new page, or one 2-tick unit for the scroll text. A travel journal needs at least one nonempty entry. |
| Transcribe and read | Start from a blank medium to choose a source, or from a written item to choose the medium. Review the original, author, medium, and duration before starting. Chaptered works use quires. Single works and performances use scrolls. Copies retain the author and edition. Native **Read** awards knowledge and experience. Check the recorded text of a copy you have read or written from **…** or `Ctrl+R`. |
| Import and export | Import up to 64 KiB of valid UTF-8 from `dfhack-config/resident-contracts-manuscript.txt` in the game folder. Export your published text from the loaded world as Markdown using `resident-contracts export-book "Title"` or `resident-contracts export-book --edition ID`. |

Install [Work](../work/README.md) to make paper and media or bind quires. Install [Interaction](../interaction/README.md) to take lessons, talk to audiences, arrange encores, borrow, sell, and donate books. After a teacher has reviewed a craft lesson, choose it under **Detailed manuscript → Writing form** to write a single-work notebook.

[In-game writing and performance verification](../../docs/repro/art-creation-blueprint-acceptance.md)
