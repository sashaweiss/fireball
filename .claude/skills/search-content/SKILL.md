---
name: search-content
description: Search the Fireball content packs in packs/ for entries, rules text, or mechanics. Use when asked what the content has, which entries do something, what refers to an entry, or whether an entry's grants match its text, and before changing the format or automating a rule.
---

# Searching content

The packs are small: a few thousand entries in a few megabytes of JSON. `jq` reads all of them in well under a second, so there's no index. Query them whole each time, and print only the fields you need.

- Don't read a pack from top to bottom, or `grep` one for rules text. An entry's text is a single line, up to about 10,000 characters long, and doesn't say which entry it's from.
- Search `packs/**/*.json`, not only `srd.json`. The other packs aren't in git, so they may be missing, and tools that follow `.gitignore` (such as `rg`) skip them.
- A player's own packs are in the config directory, `~/.config/fireball` by default, under `packs/homebrew/`.

## The shape of an entry

```json
{
  "id": "srd:spell/fireball",
  "name": "Fireball",
  "text": "A bright streak flashes from your pointing finger ...",
  "details": { "kind": "spell", "level": 3, "school": "evocation", ... },
  "tags": ["sorcerer-spell", "wizard-spell"],
  "grants": [{ "type": "action", "id": "cast", "damage": [...], ... }]
}
```

- `details` is what it is, `text` is the rules as written, and `grants` is what the sheet does. A rule can be in the text and not in the grants, so check both before saying what's supported.
- `tags`, `grants`, and `scaling` are left out when they're empty. Use `.tags // []` and `.grants[]?`.
- Optional fields are left out too. For what a field can hold, read `Content/Details.swift`, `Content/Grant.swift`, and `Content/Vocabulary.swift` in `FireballServer/Sources/FireballCore/`.

## Recipes

Run these from the root of the repo, in zsh: other shells may read `**` differently, and skip `srd.json`.

Find an entry by name, then print it:

```sh
jq -r '.entries[] | select(.name | test("eldritch"; "i")) | "\(.id)\t\(.name)"' packs/**/*.json
jq '.entries[] | select(.id == "srd:feature/agonizing-blast")' packs/**/*.json
```

Search the text, with some context:

```sh
jq -r '.entries[] | .id as $id | .text | match(".{0,60}reroll.{0,60}"; "gi") | "\($id)\t\(.string)"' packs/**/*.json
```

Filter by kind, details, and tags:

```sh
jq -r '.entries[] | select(.details.kind == "spell" and .details.level == 1) | select(.tags // [] | index("warlock-spell")) | .id' packs/**/*.json
```

Find a type of grant, at any depth (effects and options contain more grants):

```sh
jq -c '.entries[] | .id as $id | .grants[]? | .. | objects | select(.type == "rollMinimum") | [$id, .]' packs/**/*.json
```

Find everything that refers to an entry, in its text or its mechanics:

```sh
jq -r --arg id srd:spell/eldritch-blast '.entries[] | select(.id != $id) | select(any(.. | strings; test($id + "(?![a-z0-9-])"))) | .id' packs/**/*.json
```

List what a class or subclass gives, by level:

```sh
jq -r '.entries[] | select(.id == "srd:class/rogue") | .grants[] | select(.type == "entry") | "\(.level // 1)\t\(.entry)"' packs/**/*.json
```

See which values are in use, before filtering by one or adding another:

```sh
jq -r '.entries[].grants[]?.type' packs/**/*.json | sort | uniq -c | sort -rn
jq -r '.entries[].tags[]?' packs/**/*.json | sort | uniq -c | sort -rn
```

Find rules that might not be automated: the text says something, and no grant does it. Read each result, since some are about another creature or have a condition that a sheet can't check:

```sh
jq -r '.entries[] | select(.text | test("you have resistance to"; "i")) | select(any(.grants[]? | .. | objects; .type == "resistance") | not) | .id' packs/**/*.json
```

For anything longer, such as joining entries or comparing numbers in text with the ones in grants, write a short Python script outside the repo. Start by loading every pack into one dictionary, keyed by ID.

## Tricks

- **Go from one entry to its family.** Find one example, look at its tags, grants, and wording, and search for each of those. Rules text is formulaic: every feature like Reliable Talent says "9 or lower".
- **Try several wordings.** Text comes from several books. Search for the shortest distinctive part, and for synonyms ("regain", "recover").
- **Quotes are curly.** `Hunter's Mark` finds nothing. Match any character instead: `Hunter.s Mark`.
- **Links and emphasis split phrases.** "cast eldritch blast" is written `cast [eldritch blast](srd:spell/eldritch-blast)`. To search for phrases, take out links first: `.text | gsub("\\[(?<t>[^\\]]*)\\]\\([^)]*\\)"; "\(.t)")`.
- **Refer by ID, not by name.** Names repeat (each class has its own Spellcasting), and an ID's prefix says which book it's from.
- **An entry isn't always where you expect.** Fighting styles, invocations, maneuvers, conditions, and actions are entries of their own, usually found by tag. A class's features are separate entries that its `entry` grants refer to.
- **The grants might be on another entry.** `srd:feature/hellish-resistance` has only text: the resistance is on the race that grants it. Before reporting a gap, look at what refers to the entry, and at what it refers to.
- **Be suspicious of no results.** Before saying that something isn't there, run the same query for something you know is.

## If this is out of date

The code is right, and this isn't. If something here turns out to be stale, wrong, or missing, finish the task, then propose an edit to this file. Prefer deleting what the code already says.
