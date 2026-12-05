# Adventure Life - Book & Art（艺术创作）

[简体中文](README.md) · [English](README_EN.md) · [Back to Repository Home](../../README_EN.md)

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

Native forms, parts, and instruments

### Manuscripts, transcription, and reading

| Action | Where to start and what to expect |
| --- | --- |
| Write a book or journal | Press `i`, select an actual quire or scroll, and open its **…** actions. Use **Start writing** to choose simple or detailed writing, or select **Travel journal** directly. Quires support chapters. Scrolls carry a single work. |
| Save or continue a draft | Use `Tab` to change panes and `Ctrl+S` to save in the detailed editor. Continue an edited draft from the same item. Pressing Escape after only viewing the draft creates no record. An unbound quire you wrote can take more chapters. Published chapters are read-only, and earlier copies retain their own version. |
| Publish | Extended writing needs an available hand, an idle adventurer, and an eligible medium. New quire chapters can take 1, 4, or 12 pages. Detailed writing takes 6 game ticks plus 2 per new page, or one 2-tick unit for the scroll text. A travel journal needs at least one nonempty entry. |
| Transcribe and read | Start from a blank medium to choose a source, or from a written item to choose the medium. Review the original, author, medium, and duration before starting. Chaptered works use quires. Single works and performances use scrolls. Copies retain the author and edition. Native **Read** awards knowledge and experience. Check the recorded text of a copy you have read or written from **…** or `Ctrl+R`. |
| Import and export | Import up to 64 KiB of valid UTF-8 from `dfhack-config/resident-contracts-manuscript.txt` in the game folder. Export your published text from the loaded world as Markdown using `resident-contracts export-book "Title"` or `resident-contracts export-book --edition ID`. |

Install Work to make paper and media or bind quires. Install Interaction to take lessons, talk to audiences, arrange encores, borrow, sell, and donate books. After a teacher has reviewed a craft lesson, choose it under **Detailed manuscript → Writing form** to write a single-work notebook.

In-game writing and performance verification
