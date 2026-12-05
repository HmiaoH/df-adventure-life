# Adventure Life - Work & Build（工作与建造）

[简体中文](README.md) · [English](README_EN.md) · [Back to Repository Home](../../README_EN.md)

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

Field work and workshops · Animal handling · Transport · Native production recipes · Legacy reaction IDs

Install Arts alongside Work to write on crafted media and reuse studied engravings. Install Interaction to commission goods, take lessons, or have a teacher review your finished work.
