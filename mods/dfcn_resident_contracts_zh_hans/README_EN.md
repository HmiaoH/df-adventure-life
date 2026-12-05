# Adventure Life - Simplified Chinese (DFCN)

[简体中文](README.md) · [English](README_EN.md) · [Back to Repository Home](../../README_EN.md)

Standalone Simplified Chinese DFCN localization extension for the **Adventure Life** Adventure Mode mod suite.

## Installation & Usage
1. Install and enable **DFCN** (Dwarf Fortress Simplified Chinese localization framework) together with at least one Adventure Life gameplay mod (`Work & Build`, `Trade & Orders`, `Book & Art`).
2. Subscribe via Steam Workshop, or copy `dfcn_resident_contracts_zh_hans/` into `Dwarf Fortress/mods/`.
3. No world-generation activation is required—DFCN automatically loads `dfcn-extension.toml`, `dfcn/translations.tsv`, and `dfcn/rulesets/zh-Hans/`.
4. Run `resident-contracts l10n` or `resident-contracts status` in the DFHack console to inspect detected gameplay mods and dictionary readiness.

## Highlights
* Automatically detects any installed subset of `work`, `trade-orders`, and `arts`.
* Translates native conversations, context menus, workshop recipes, freight manifests, consignment & barter prompts, art/manuscript editors, and dynamic notifications.
* Generic short strings are strictly scoped to `::resident_contracts` domains so vanilla UI and unrelated mods remain untouched.
* Existing saves and agreements remain fully compatible when switching between English and Simplified Chinese.
