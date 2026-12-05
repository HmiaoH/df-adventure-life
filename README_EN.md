# Adventure Life (Dwarf Fortress DFHack Mod Suite)

[**简体中文 (Simplified Chinese)**](README.md) · [English](README_EN.md) · [Steam Workshop Copy](steam-workshop/STEAM_WORKSHOP_COPY.md)

**Adventure Life** is a modular Adventure Mode expansion suite for **Dwarf Fortress 53.17** and **DFHack 53.17-r1**. This repository contains both **ready-to-install mod packages (`mods/`)** and the **source code (`src/`)** for four standalone modules. Each gameplay package bundles only the shared core modules it needs—no separate core mod required, and existing Adventure Mode saves work right away without generating a new world.

---

## Included Mods

| Mod | Focus | Ready Package (`mods/`) | Source (`src/`) | Standalone Manual | Steam Workshop |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Work & Build** | Construction, furniture, fishing, workshops, paper & bookbinding, companion work, felling/digging, farming/beekeeping, husbandry, carts & pack animals | [`resident_contracts_work`](mods/resident_contracts_work) | [`plugins/work`](src/plugins/work) | [English](mods/resident_contracts_work/README_EN.md) · [中文](mods/resident_contracts_work/README.md) | [Workshop #3849167042](https://steamcommunity.com/sharedfiles/filedetails/?id=3849167042) |
| **Trade & Orders** | Daily Adventure economy, supply contracts & freight hauling, two-end independent carriage fees, natural inspection & credit, consignment depots, artisan orders, optional Living Realms bridge | [`resident_contracts_trade_orders`](mods/resident_contracts_trade_orders) | [`plugins/trade-orders`](src/plugins/trade-orders) | [English](mods/resident_contracts_trade_orders/README_EN.md) · [中文](mods/resident_contracts_trade_orders/README.md) | [Workshop #3851027212](https://steamcommunity.com/sharedfiles/filedetails/?id=3851027212) |
| **Book & Art** | Poetry, music & dance composition, performance previews & instrument recipes, engraving study, chaptered manuscripts, travel journals, transcription, reading & Markdown export | [`resident_contracts_arts`](mods/resident_contracts_arts) | [`plugins/arts`](src/plugins/arts) | [English](mods/resident_contracts_arts/README_EN.md) · [中文](mods/resident_contracts_arts/README.md) | [Workshop #3849167173](https://steamcommunity.com/sharedfiles/filedetails/?id=3849167173) |
| **Simplified Chinese (DFCN)** | Standalone DFCN localization extension that auto-detects any installed subset of Adventure Life mods with strictly scoped domains | [`dfcn_resident_contracts_zh_hans`](mods/dfcn_resident_contracts_zh_hans) | [`support/dfcn`](src/support/dfcn) | [English](mods/dfcn_resident_contracts_zh_hans/README_EN.md) · [中文](mods/dfcn_resident_contracts_zh_hans/README.md) | [Workshop #3849167382](https://steamcommunity.com/sharedfiles/filedetails/?id=3849167382) |

---

## Installation & Verification

### Option 1: Steam Workshop (Recommended)
1. Install **[DFHack](https://store.steampowered.com/app/2346660/DFHack_Dwarf_Fortress_Modding_Engine/)** (free on Steam).
2. Subscribe to any one or more Adventure Life gameplay mods above. (For Simplified Chinese UI, also subscribe to **DFCN** and **Adventure Life - Simplified Chinese (DFCN)**.)
3. Launch Dwarf Fortress and load an existing Adventure Mode save (no new world or world-gen mod activation needed).

### Option 2: Manual Installation from GitHub
1. Copy the desired mod folder(s) from [`mods/`](mods/) into your Dwarf Fortress `mods/` directory:
   * Windows: `.../steamapps/common/Dwarf Fortress/mods/`
   * macOS: `~/Library/Application Support/Steam/steamapps/common/Dwarf Fortress/mods/`
2. Restart the game and load an Adventure Mode save.

### Verify In-Game
Open the DFHack console and run:
```text
resident-contracts status
```
Confirm the expected mods (`work`, `trade-orders`, `arts`) are listed. If using the Simplified Chinese extension, run:
```text
resident-contracts l10n
```
to verify auto-detected mods and DFCN ruleset status.

---

## Highlights

### 1. Adventure Life - Work & Build
* **Construction & Furniture:** Press `b` for a native-style build catalog using carried or underfoot materials and a wielded blunt tool. Right-click tiles on your level to install or remove real furniture.
* **Workshops & Companion Tasks:** Stand in any finished workshop/furnace and press `x` (or right-click -> **Craft at this workshop**), including paper, scrolls, quires, and bookbinding. Assign prepared workshop jobs to companions via native `k` dialogue.
* **Fishing & Field Jobs:** Press `x` -> **Go fishing** beside visible unfrozen water with no rod required; right-click trees, diggable stone, or smooth surfaces with an axe, pick, or sharp knife.
* **Farming, Beekeeping & Transport:** Two-corner farm plots, live hive management, cage traps, milking, shearing, animal leading, terrain-checked handcarts/minecarts that survive fast travel, and payment-free batch pack-animal loading via `k` -> **Trade** (`Alt+P` unloads at your feet).

### 2. Adventure Life - Trade & Orders
* **Daily Adventure Economy:** Settlements settle real population needs, workplace production, projects, and stock daily, generating quarterly supply contracts and real commercial caravans; on first standalone Adventure entry without Living Realms, the economy runs a 14-dwarven-day pre-entry warm-up so caravans and contracts are already settled and active.
* **Freight Contracts & Two-End Pricing:** Take freight loads from local trade officials (`k`), receive local carriage fee + shopping funds up front, buy real goods from named shopkeepers, haul and unload at the destination receiving tile, and report to collect the destination's independently priced carriage fee.
* **Natural Inspections & Credit:** Informed officials or named shopkeepers inspect deliveries when passing the receiving tile—supporting equivalent-quality substitutes, proportional multi-company credit, equal surplus value sharing, and road-travelling messengers.
* **Artisan Orders, Consignment & Free Trade:** Commission local craftspeople or import across active trade roads; consign stacks at depots for residents and houses to buy while you travel; buy wheelbarrows at general stores and real caged pack animals; spot caravans on the fast-travel map and meet them on the road.
* **Optional Living Realms Bridge:** Supports Render's [Living Realms](https://steamcommunity.com/sharedfiles/filedetails/?id=3848401900) **0.5.1, 0.5.0, and 0.4.0** for same-timeline Fortress <-> Adventure handoff, and runs fully standalone without it.

### 3. Adventure Life - Book & Art
* **Performance Previews & Instruments:** Press `P` to inspect venue, accompaniment, parts, and world-specific instrument recipes and workshops.
* **Composition & Engraving Study:** Simple, detailed, adaptation, and quick composition for poetry, music, and dance; right-click engraved stone to **Study this engraving** for future subjects.
* **Manuscripts, Journals & Export:** Press `i` on a quire or scroll -> **…** for simple/detailed writing or private travel journals, multi-chapter continuation, transcription, `Ctrl+R` reading, 64 KiB UTF-8 import, and Markdown export via `resident-contracts export-book`.

### 4. Adventure Life - Simplified Chinese (DFCN)
* Standalone DFCN localization extension loaded automatically without world-gen activation.
* Auto-detects any installed combination of `work`, `trade-orders`, and `arts` while keeping short UI strings strictly scoped inside `::resident_contracts` domains.

---

## Repository Layout

* [`mods/`](mods/): Four ready-to-install standalone mod packages (copy directly into `Dwarf Fortress/mods/`).
* [`src/`](src/): Clean Lua / raw / i18n source files for the four mods and their shared support libraries.
* [`steam-workshop/`](steam-workshop/): Ready-to-paste English & Simplified Chinese Steam Workshop BBCode descriptions.
