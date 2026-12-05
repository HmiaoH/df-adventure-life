"""Compile the Resident Contracts DFCN dictionaries using the release knowledge snapshot."""
from collections import Counter
from itertools import combinations, permutations
import json
from pathlib import Path
import re
import sqlite3
import tomllib

ROOT = Path(__file__).resolve().parent
NAMESPACE = "resident_contracts"
INPUT_TOKEN = re.compile(r"\{([sdiep])\}")
OUTPUT_TOKEN = re.compile(r"\{([sdiep])(\d+)\}")
PUBLIC_PERSON_SENTENCES = (
    "The settlement honored {p}.",
    "Two settlements honored {p}.",
    "They withdrew recognition of {p}.",
    "{p} repeatedly missed commitments that left local workshops short of supplies.",
)
SOWING_SEASONS = ("Spring", "Summer", "Autumn", "Winter")
SOWING_LINES = {
    "Sow in {s}. With the right ground, sow on {s} for a harvest around {s}.": 1,
    "Sow in {s}. There is no full growing window under these conditions.": 1,
    "Could you {s}? Sow in {s}. Harvest around {s}.": 2,
    "Could you {s}? Sow in {s}. No full growing window.": 2,
}
BOOK_READER_LINES = (
    "Author: {s}", "Subject: {s}", "Chapter {d} - {s}", "Pages {d} to {d}",
    "Pages not recorded", "Written work", "Missing text #{d}",
    "This copy has a damaged layout. The native reader is disabled for this copy.",
)
MANUSCRIPT_READER_LABELS = (
    "Time span", "Biographical approach", "Sources and citations", "Place or region", "Chronology",
    "Area or topic", "Route or organization", "Skill or topic", "Materials and tools",
    "Procedure", "Historical approach", "Point of view", "Tone", "Argument", "Conclusion",
    "Setting", "Plot", "Ending", "Storyteller", "Speaker", "Purpose", "Rhyme and meter notes",
    "Passage order notes", "Voice and instrument notes", "Dancers and roles",
    "Accompaniment notes", "Movement and rhythm notes",
    "Chapter nature", "Chapter date", "Chapter place", "Chapter citations",
)


def read_strings():
    pairs = {}
    for path in sorted((ROOT / "i18n").glob("*.tsv")):
        for n, text in enumerate(path.read_text(encoding="utf-8-sig").splitlines(), 1):
            if not text.strip() or text.startswith("#"):
                continue
            fields = text.split("\t")
            if len(fields) != 2 or not all(value.strip() for value in fields):
                raise ValueError(f"{path}:{n}: expected two non-empty columns")
            source, target = fields
            if source in pairs and pairs[source] != target:
                raise ValueError(f"{path}:{n}: conflicting translation for {source!r}")
            counts = Counter(INPUT_TOKEN.findall(source))
            expected = {(kind, str(i)) for kind, count in counts.items() for i in range(1, count+1)}
            if set(OUTPUT_TOKEN.findall(target)) != expected:
                raise ValueError(f"{path}:{n}: capture mismatch: {source!r} -> {target!r}")
            pairs[source] = target
    if not pairs:
        raise ValueError("Missing i18n translations")
    return pairs


def prose_pair(source, target, *, preserve_strings=False):
    # DFCN's scoped WrappedLabel TOML uses the same named capture in source
    # and target. The TSV console translator instead numbers each capture type.
    counts = Counter()
    def capture(kind, n):
        if kind == "i":
            return "{@bt_item" + str(n) + "|::resident_contracts::item_name}"
        if kind == "p":
            news_person = source in PUBLIC_PERSON_SENTENCES or source in (
                "{p} killed {p}.", "{p} died.", "Immediate source: {p}") or source.startswith(
                ("{p} was slain", "{p} was seen", "A native report mentioned a sighting of {p}."))
            scope = "|::text::person" if news_person else ""
            return "{@bt_person" + str(n) + scope + "}"
        if kind == "e":
            return "{@bt_place" + str(n) + "|::text::english_site}"
        if kind == "s":
            if preserve_strings:
                return "{@bt_s" + str(n) + "}"
            if source in ("My original work: {s}", "My transcription: {s}", "A book I read: {s}"):
                return "{@bt_title" + str(n) + "|::text::book}"
            if source.startswith(("Milk the ", "Shear the ", "You milk the ", "You shear the ",
                                  "Lead the ", "You lead the ", "Stop leading the ", "You stop leading the ",
                                  "Tame the ", "Continue taming the ", "Stop taming the ", "You tame the ",
                                  "Release the ", "You release the ", "Tie the ", "You tie the ",
                                  "Untie the ", "You untie the ", "Leave the ", "You leave the ",
                                  "You lost your hold on the ", "You could not start leading the ", "You could not let go of the ")):
                return "{@bt_animal" + str(n) + "|::resident_contracts::animals}"
            if source in ("Collect {s} from the nest box", "You collect the {s}."):
                return "{@bt_item" + str(n) + "|::items}"
            # These are historical figure/site names supplied by the world.
            if source.startswith(("Settlement center:", "Destination on map:", "Accepted at:",
                                  "Order location on map:")) or source in {
                    "Scout {s}", "Patrol the approaches to {s}", "Carry word to {s}", "Check conditions at {s}",
            }:
                return "{@bt_place" + str(n) + "|::text::english_site}"
            if source.startswith(("Issued by:", "Accept the bounty:", "Turn in the quest:", "Speak to ",
                                  "Last known location:")) or (source.startswith("Scout:") and int(n) == 2):
                return "{@bt_name" + str(n) + "}"
            return "{@bt_s" + str(n) + "|::resident_contracts::words}"
        return "{@d" + str(n) + "}"

    def next_capture(match):
        kind = match[1]
        counts[kind] += 1
        return capture(kind, counts[kind])

    return INPUT_TOKEN.sub(next_capture, source), OUTPUT_TOKEN.sub(lambda m: capture(m[1], m[2]), target)


def rules_file(namespace, pairs):
    lines = [f'base = "{namespace}"', "", "[[rulesets]]", "[rulesets.rules]"]
    for source, target in pairs:
        lines.append(f"{json.dumps(source, ensure_ascii=False)} = {json.dumps(target, ensure_ascii=False)}")
    return ("\n".join(lines) + "\n").encode()


def season_names(pairs):
    for count in range(1, len(SOWING_SEASONS) + 1):
        for seasons in combinations(SOWING_SEASONS, count):
            yield ", ".join(seasons), "、".join(pairs[season] for season in seasons)


def specialize_string(source, target, index, english, chinese):
    parts = source.split("{s}")
    source = "{s}".join(parts[:index]) + english + "{s}".join(parts[index:])

    def replace_capture(match):
        number = int(match[1])
        if number == index:
            return chinese
        if number > index:
            number -= 1
        return f"{{s{number}}}"

    return source, re.sub(r"\{s(\d+)\}", replace_capture, target)


def native_dialogue_rows(pairs, knowledge):
    """Complete talk-choice and speech fields understood by the 53.17 DFCN renderer."""
    # Only register our actual native sentences and short task titles. Generic
    # journal/status vocabulary stays scoped to the DFHack user interface.
    native_sources = set()
    extra_topics = {line.split('\t', 1)[0] for line in (ROOT / 'i18n/rumors.tsv').read_text().splitlines() if line and not line.startswith('#')}
    learning_files = sorted(p.name for p in (ROOT / "i18n").glob("*learning.tsv"))
    workshop_sources = set()
    journey_sources = set()
    for name in ["dialogue.tsv", "quest_context.tsv", "quest_followups.tsv", "professions.tsv", "rumors.tsv", "resident_events.tsv", "bard.tsv", "workshop_conversation.tsv",
                 "personal_needs.tsv", "resident_news.tsv", "public_standing.tsv", "art_knowledge.tsv", "journeys.tsv", *learning_files]:
        for row in (ROOT / "i18n" / name).read_text(encoding="utf-8").splitlines():
            if row and not row.startswith("#"):
                source = row.split("\t", 1)[0]
                native_sources.add(source)
                if name in ("personal_needs.tsv", "quest_followups.tsv", "resident_events.tsv") or name in learning_files:
                    extra_topics.add(source)
                if name == "workshop_conversation.tsv":
                    workshop_sources.add(source)
                if name == "journeys.tsv" and source.endswith(("?", ".", "!")):
                    journey_sources.add(source)
    prefixes = ("Ask for a task ", "Order goods ", "Scout ", "Patrol the approaches ",
                "Carry word ", "Find ", "Bring ", "Supply ", "Outfit ", "Hunt ",
                "Deliver a message ", "Check conditions at ", "Back to the previous topic", "engrave a ")
    native = {}
    for source in sorted(native_sources.difference(SOWING_LINES)):
        if not (source.endswith((".", "?", "!")) or source.startswith(prefixes) or source in extra_topics):
            continue
        native[source] = pairs[source]

    # The first block holds the fixed help subjects. Specialize the reply
    # choice so the native formatter translates the subject as part of speech.
    help_subjects, _, _ = (ROOT / "i18n/quest_followups.tsv").read_text(encoding="utf-8-sig").partition("\n\n")
    help_question = "Could you tell me about {s}?"
    native["You: " + help_question] = "你：" + pairs[help_question]
    fixed_subjects = {}
    for row in help_subjects.splitlines():
        if not row.strip() or row.startswith("#"):
            continue
        subject = row.split("\t", 1)[0]
        if "{" in subject:
            continue
        spoken = subject[:1].lower() + subject[1:]
        fixed_subjects[spoken] = pairs[subject]
        question = help_question.replace("{s}", spoken)
        native[question] = pairs[help_question].replace("{s1}", fixed_subjects[spoken])
        native["You: " + question] = "你：" + native[question]
    # Two fixed subjects can appear in either order. Dynamic requests keep
    # the normal capture and do not add combinations to the dictionary.
    help_pair = "I could use help with {s} or {s}."
    for first, second in permutations(fixed_subjects, 2):
        statement = help_pair.replace("{s}", first, 1).replace("{s}", second, 1)
        native[statement] = pairs[help_pair].replace("{s1}", fixed_subjects[first]).replace("{s2}", fixed_subjects[second])

    # Use complete lesson choices so the native UI also translates the skill
    # inside the question. Its free-text captures do not translate recursively.
    skill_names = (ROOT / "i18n/skill_names_learning.tsv").read_text(encoding="utf-8-sig")
    skill_templates = ("Could you explain {s} to me?", "Could you supervise me as I practice {s}?",
                       "Could I teach you about {s}?", "Would you practice {s} with me?",
                       "I have experience in {s}.", "Oral lesson in {s}", "Supervised practice in {s}")
    for row in skill_names.splitlines():
        if not row.strip() or row.startswith("#"):
            continue
        english = row.split("\t", 1)[0]
        for template in skill_templates:
            native[template.replace("{s}", english)] = pairs[template].replace("{s1}", pairs[english])

    # The native dialogue renderer does not recursively translate arbitrary
    # string captures. Seasons form a small, finite vocabulary; expand it
    # while leaving both numeric dates and seed names tied to the live world.
    for english, chinese in season_names(pairs):
        for template, position in SOWING_LINES.items():
            source, target = specialize_string(template, pairs[template], position, english, chinese)
            native[source] = target
            if position == 2:
                gather = pairs["gather {s}"].replace("{s1}", "{i1}")
                source, target = specialize_string(source, target, 1, "gather {i}", gather)
                native[source] = target

    # Newly appended native reports can paint the speaker and speech together.
    # Match the full line as well as speech wrapped into separate native lines.
    for source in PUBLIC_PERSON_SENTENCES:
        target = pairs[source]
        native["{p}: " + source] = "{p1}：" + target.replace("{p1}", "{p2}")
        native["You: " + source] = "你：" + target

    # An escort proposal and reports of arrival always use a known site.
    # The general guide instructions can also name a person.
    journey_places = {"Could we travel together to {s}?", "We made it to {s} together.",
                      "We made it to safety at {s}.", "After they got free, we traveled together to {s}."}
    for source in sorted(journey_sources):
        target = native[source]
        if source in journey_places:
            del native[source]
            source, target = source.replace("{s}", "{e}"), target.replace("{s1}", "{e1}")
            native[source] = target
        native["You: " + source] = "你：" + target
        native["{p}: " + source] = "{p1}：" + target

    # The native speech renderer resolves a complete English item noun but
    # cannot parse a custom recipe verb in a generic string slot. Compose the
    # verb with its actual request, so DFCN only needs to resolve the noun.
    recipes = dict(occupation_recipe_words(pairs, knowledge))
    for wrapper in ("Could you {s}?", "I will {s}. When the goods are ready, we can trade.",
                    "Your commission for {s} is ready."):
        for english, chinese in recipes.items():
            native[wrapper.replace("{s}", english)] = pairs[wrapper].replace("{s1}", chinese)
    # Resolve our job captions before the outer talk sentence reaches DFCN.
    with sqlite3.connect((knowledge / "fortress.sqlite").as_uri() + "?mode=ro", uri=True) as db:
        jobs = {row[0] for row in db.execute(
            "SELECT label FROM builtins UNION SELECT name FROM raw_objects WHERE kind='REACTION'")}
    terms = {s.lower(): t for s, t in pairs.items() if "{" not in s}
    terms.update({s.lower(): t for s, t in recipes.items()})
    titles = {r["title"]: pairs[r["title"]]
              for r in json.loads((knowledge / "need-requests.json").read_text())}
    for job in jobs:
        meaning = terms.get(job.lower())
        if not meaning:
            continue
        for caption in {job, job[:1].upper() + job[1:]}:
            title = "Bring workshop supplies for " + caption
            titles[title] = pairs["Bring workshop supplies for {s}"].replace("{s1}", meaning)
            native[title] = titles[title]
            summary = "Supplies: " + caption
            if len(summary) <= 29:
                native[summary] = pairs["Supplies: {s}"].replace("{s1}", meaning)
            native[f'This is for the workshop task "{caption}".'] = pairs['This is for the workshop task "{s}".'].replace("{s1}", meaning)
    workshop_jobs = jobs | {label for label in pairs if label.startswith(("Construct ", "Make "))}
    workshop_jobs.update(label[:1].upper() + label[1:] for label in tuple(workshop_jobs) if label)
    workshop_jobs.update(recipes)
    tools = ("edged item", "edged tool", "blunt tool", "hammer", "axe", "pickaxe", "carving knife", "chisel")
    workshop_lines = {source: pairs[source] for source in workshop_sources if "{s}" not in source}
    for source in sorted(workshop_sources - workshop_lines.keys()):
        names = sorted(workshop_jobs) if '"{s}"' in source else tools
        for label in names:
            meaning = terms.get(label.lower())
            if meaning:
                english = source.replace("{s}", label)
                workshop_lines[english] = pairs[source].replace("{s1}", meaning)
    for source, target in workshop_lines.items():
        native[source] = target
        native["You: " + source] = "你：" + target
        numbered = target.replace("{p1}", "{p2}")
        native["{p}: " + source] = "{p1}：" + numbered
    for title, translated in titles.items():
        native[f"I have news about {title}."] = pairs["I have news about {s}."].replace("{s1}", translated)
        summary = "Pinned: " + title
        if len(summary) <= 29:
            native[summary] = pairs["Pinned: {s}"].replace("{s1}", translated)
    # Native speech can resolve a registered topic but does not use the
    # DFHack prose ruleset to render it inside a conversation capture.
    for row in (ROOT / "i18n/resident_news_titles.tsv").read_text(encoding="utf-8").splitlines():
        if not row.strip() or row.startswith("#"):
            continue
        title = row.split("\t", 1)[0]
        native[title] = pairs[title]
        for wrapper in ("Could we revisit the news about {s}?", "Tell about {s}."):
            native[wrapper.replace("{s}", title)] = pairs[wrapper].replace("{s1}", pairs[title])
    for name in ("fresh raw hide", "leather", "Logs", "Wood"):
        native[f"Please bring {{d}} x {name}."] = pairs["Please bring {d} x {s}."].replace("{s1}", pairs[name])
    legacy_completion = "Your commission for carve wooden cup is ready."
    native[legacy_completion] = pairs["Your commission for {s} is ready."].replace("{s1}", pairs["carve wooden cup"])

    place = ("Check conditions at ", "Scout ", "Shall I scout ", "Visit ", "Patrol the approaches ", "Carry word to ",
             "Tell a resident of ", "We have identified a living enemy at ")
    person = ("Find ", "Hunt ", "Will you pursue ", "Deliver a message from ", "Speak to ",
              "I bring a message from ", "Return to ", "May I speak with ")
    item = ("You will receive my ", "Here is my ", "Use my ")
    rows = []
    for source, target in sorted(native.items()):
        if source == "Find {s} near {s}.":
            source, target = "Find {p} near {e}.", target.replace("{s1}", "{p1}").replace("{s2}", "{e1}")
        elif "{s}" in source and source.startswith(place + person + item):
            kind = "e" if source.startswith(place) else "p" if source.startswith(person) else "i"
            source, target = source.replace("{s}", "{"+kind+"}"), target.replace("{s1}", "{"+kind+"1}")
        # hP uses the full native UI message; D admits the sentence in a
        # spoken turn; t enables the checked and numbered typed captures.
        rows.append((source, target, "hPtD" if "{" in source else "hPD"))
    return rows


def occupation_recipe_words(pairs, knowledge):
    for row in (ROOT / "i18n/professions.tsv").read_text(encoding="utf-8").splitlines():
        key = row.split("\t", 1)[0]
        if key.startswith(("gather ", "catch ", "prepare ", "engrave ", "clean ", "forage ", "cut ", "mine ", "tan ")):
            yield key, pairs[key]
    crafts = tomllib.loads((ROOT / "i18n/crafts.toml").read_text(encoding="utf-8"))["rulesets"]
    verbs, nouns = (section["rules"] for section in crafts)
    for source, target in verbs.items():
        if "{" not in source:
            yield source, target
    # Read only confirmed game captions. This dictionary is for translation;
    # the playable catalog continues to come from the current world's raws.
    with sqlite3.connect((knowledge / "fortress.sqlite").as_uri() + "?mode=ro", uri=True) as db:
        known = {row[0] for row in db.execute(
            "SELECT label FROM builtins UNION SELECT name FROM raw_objects WHERE kind='REACTION'")}
    for pattern, meaning in verbs.items():
        if "{noun}" not in pattern:
            continue
        for noun, translated in nouns.items():
            phrase = pattern.replace("{noun}", noun)
            if "{" not in noun and phrase in known and phrase not in verbs:
                yield phrase, meaning.replace("{noun}", translated)


def translations(knowledge):
    pairs = read_strings()
    # Each key has a DFCN semantic domain. Short words such as Back are only
    # translated inside this script's registered prose fields.
    tsv = ["# Resident Contracts. DFCN runtime TSV: source, translation, flags."]
    records = {
        "DFHack GUI Extension prose: focus:resident-contracts||rc_text": "::resident_contracts",
        "DFHack GUI Extension prose: Resident Contracts||rc_text": "::resident_contracts",
        "DFHack GUI Extension prose: focus:resident-contracts/agreements||rc_text": "::resident_contracts",
        "DFHack GUI Extension prose: focus:resident-contracts/orders||rc_text": "::resident_contracts",
        "DFHack GUI Extension prose: Resident map||rc_text": "::resident_contracts",
        "DFHack GUI Extension prose: focus:dungeonmode/Travel||rc_text": "::resident_contracts",
        "DFHack GUI Extension prose: focus:dungeonmode/Default||rc_text": "::resident_contracts",
        "DFHack GUI Extension prose: Freight manifest||rc_text": "::resident_contracts",
        "DFHack GUI Extension prose: Resident map||rc_map_name": "::text::english_site",
        "DFHack GUI Title: Resident Contracts": pairs["Resident Contracts"],
        "DFHack GUI Extension prose: Adventure work||rc_text": "::resident_contracts",
        "DFHack GUI Extension prose: focus:resident-contracts/work||rc_text": "::resident_contracts",
        "DFHack GUI Title: Adventure work": pairs["Adventure work"],
        "DFHack GUI Extension prose: Commissions||rc_text": "::resident_contracts",
        "DFHack GUI Title: Commissions": pairs["Commissions"],
    }
    records["DFHack GUI Extension prose: Adventure cart||rc_text"] = "::resident_contracts"
    records["DFHack GUI Extension prose: Adventure barter||rc_text"] = "::resident_contracts"
    records["DFHack GUI Extension prose: focus:resident-contracts/reader||rc_reader_line"] = "::resident_contracts::book_reader"
    for widget in ("rc_contents", "rc_previous_chapter", "rc_next_chapter", "rc_close_reader"):
        records[f"DFHack GUI Extension prose: focus:resident-contracts/reader||{widget}"] = "::resident_contracts"
    records["DFHack GUI Extension prose: Book inventory actions||rc_book_action"] = "::resident_contracts"
    records["DFHack GUI Extension prose: Manuscript||rc_text"] = "::resident_contracts"
    records["DFHack GUI Extension prose: focus:resident-contracts/manuscript-page||rc_text"] = "::resident_contracts"
    records["DFHack GUI Extension prose: focus:resident-contracts/manuscript-editor||rc_text"] = "::resident_contracts"
    for title in ("Manuscript", "Load UTF-8 file", "Choose a blank medium", "Choose a work to copy",
                  "Discard manuscript draft", "Cancel writing task", "Travel journal", "Custom book",
                  "Finish writing",
                  "Detailed composition", "Discard composition draft", "Finish composition"):
        records[f"DFHack GUI Title: {title}"] = pairs[title]
    for name in ("Edged tool", "Blunt tool", "Hammer", "Axe", "Pickaxe", "Carving knife"):
        records[f"Workshop recipe: {name.lower()} (kept)"] = pairs["{s} (kept)"].replace("{s1}", pairs[name])
    for key in ("focus:dungeonmode/Perform", "Performance conditions", "Performance composition",
                "Detailed composition", "Required materials", "Adventure workshop"):
        records["DFHack GUI Extension prose: " + key + "||rc_text"] = "::resident_contracts"
    if "Performance conditions" in pairs:
        records["DFHack GUI Title: Performance conditions"] = pairs["Performance conditions"]
    if "Name your account" in pairs:
        records["DFHack GUI Title: Name your account"] = pairs["Name your account"]
    records["DFHack GUI Title: Required materials"] = pairs["Required materials"]
    for source, target in pairs.items():
        if source.startswith(("Ctrl-Q ", "Ctrl-J ", "Ctrl-K ")):
            records["DFHack GUI Overlay control: " + source + "||I|0|-1|0"] = target + "|"
        if source.endswith((".", "!")):
            records["DFHack output: " + source] = target
    # CATEGORY_NAME, CATEGORY_DESCRIPTION and reaction NAME are independent
    # semantic fields, including when the native UI capitalizes their first letter.
    records["Adventure crafting category: Field woodcarving"] = pairs["Field woodcarving"]
    records["Adventure crafting description: Carve a log with an edged tool."] = pairs["Carve a log with an edged tool."]
    records["Adventure crafting category: Workshop tasks"] = pairs["Workshop tasks"]
    records["Adventure crafting description: Make items at the workshop underfoot."] = pairs["Make items at the workshop underfoot."]
    for source, target in pairs.items():
        if source.startswith(("Adventure crafting category: ", "Adventure crafting description: ",
                              "Adventure crafting message: ", "Adventure crafting reagent: ")):
            records[source] = target
    # The native x list draws added fortress jobs and branches as categories.
    # Reuse known job captions in both the raw and title-cased forms.
    recipe_captions = dict(occupation_recipe_words(pairs, knowledge))
    for source, target in pairs.items():
        if re.match(r"^(?:make|prepare|smelt|forge|tan|cook|weave|cut|construct|brew|mill|process|spin|sew) ",
                    source, re.IGNORECASE) and "{" not in source:
            recipe_captions[source] = target
    for source, target in recipe_captions.items():
        for caption in (source, source[:1].upper() + source[1:]):
            records.setdefault("Adventure crafting category: " + caption, target)
            records.setdefault("Adventure crafting reaction: " + caption, target)
    for recipe in ("carve wooden cup", "carve wooden bowl", "carve wooden figurine"):
        records["Adventure crafting reaction: " + recipe] = pairs[recipe]
    for words, translated in (("tasks work", "委托 工作"), ("order goods", "订购 货物"),
                              ("accept work", "接受 接活"), ("report", "回报"), ("work", "委托"),
                              ("request item", "订购 物品"), ("order progress", "订单 进度"),
                              ("more", "更多"), ("previous", "上一组"), ("back", "返回")):
        records["Conversation keyword: " + words] = translated
    tsv.extend(f"{key}\t{value}\tl" for key, value in records.items())
    # These headings are drawn directly by DF's native image creator.
    for heading in ("Specify image", "Choose a subject for the poem", "Choose a subject for the music",
                    "Choose a subject for the dance", "Choose a subject for the book", "Choose a subject for the chapter"):
        tsv.append(f"{heading}\t{pairs[heading]}\tw")
    reports = {key: (value, flags) for key, value, flags in native_dialogue_rows(pairs, knowledge)}
    directory = ROOT / "i18n"
    report_files = [directory / (name + ".tsv") for name in
                    ("carts", "farm", "beekeeping", "husbandry", "apiary_workshops", "books", "lead_animal", "bard", "composition", "rumors",
                     "furniture", "dig_menu", "surface_work", "native_workshop", "fort_work", "fort_jobs", "site_work", "build_catalog", "vehicle_crafts",
                     "manuscript_editor")]
    for path in report_files + sorted(directory.glob("workshop_*.tsv")):
        for row in path.read_text(encoding="utf-8").splitlines():
            source = row.split("\t", 1)[0]
            if source in pairs and source not in records and source.endswith((".", "!")):
                flags = "hPtD" if INPUT_TOKEN.search(source) else "hPD"
                reports.setdefault(source, (pairs[source], flags))
    tsv.extend(f"{key}\t{value}\t{flags}" for key, (value, flags) in reports.items())
    files = {name: (ROOT / "i18n" / name).read_bytes() for name in ("info.txt", "dfcn-extension.toml")}
    files["dfcn/translations.tsv"] = ("\n".join(tsv)+"\n").encode()
    base = "dfcn/rulesets/zh-Hans/"
    crafts = "{::resident_contracts::crafts}"
    item = "{::items}"
    compass = "{::resident_contracts::compass}"
    body = rules_file(NAMESPACE, [prose_pair(*p) for p in pairs.items()] + [
        (crafts, crafts),
        (f"Destination: {compass} {{@bt_place}}",
         pairs["Destination: {s}"].replace("{s1}", f"{compass} {{@bt_place}}")),
    ])
    files[base + NAMESPACE + ".toml"] = body
    manuscript_lines = ("Documented account", "Retelling", "Fiction", *(f"{label}: {{s}}" for label in MANUSCRIPT_READER_LABELS))
    files[base + NAMESPACE + "/book_reader.toml"] = rules_file(NAMESPACE + "::book_reader",
        (prose_pair(source, pairs[source], preserve_strings=True) for source in (*BOOK_READER_LINES, *manuscript_lines)))
    directions = "north northeast east southeast south southwest west northwest nearby".split()
    files[base + NAMESPACE + "/compass.toml"] = rules_file(NAMESPACE + "::compass",
        ((direction, pairs[direction]) for direction in directions))
    words = {s: t for s, t in pairs.items() if not INPUT_TOKEN.search(s)}
    words.update(season_names(pairs))
    files[base + NAMESPACE + "/words.toml"] = rules_file(NAMESPACE + "::words",
        [*words.items(), (crafts, crafts), (item, item)])
    files[base + NAMESPACE + "/crafts.toml"] = (ROOT / "i18n/crafts.toml").read_bytes()
    files[base + NAMESPACE + "/item_name.toml"] = (ROOT / "i18n/item_name.toml").read_bytes()
    files[base + NAMESPACE + "/animals.toml"] = (ROOT / "i18n/animals.toml").read_bytes()
    return files
