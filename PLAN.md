# Fireball: plan

We're building a "DnD character sheet" tool.

## Technical architecture

See: `gandalf`. Swift, HTML/CSS/JS. Localhost. Embedded pages, or dynamic rendering from templates at serve-time. No dependencies besides those shipped by Apple. Linux and Apple support. Notarization and release pipeline using `allez`.

### Database

JSON-based database in `/database/` for character stats, inventory.
- Reusable items, actions, etc. pointed to by IDs in other JSON records.
- I.e., relational database, but JSON-based; not concerned with lookup or query performance.
- UUIDs to identify items and characters durably.
- If relevant, in the future, we'll add a migration to SQLite.

## Prior art

### DnD Beyond

"First-party", but bloated. The tool we're replacing.

PDF of the official "System Reference Document": https://media.dndbeyond.com/compendium-images/srd/5.2/SRD_CC_v5.2.1.pdf

### 5e Tools 

JSON database of the 5e rules, actions, items, spells, and homebrew content. Accepted, widely-used, trusted, even enjoyed. Includes assorted utilities. Open-source, instructions for self-hosting.

Does not include many of the features we're building, but provides a foundational "description of the system" that will back them.

- https://github.com/5etools-mirror-3/5etools-src
- https://github.com/TheGiddyLimit/homebrew

**We should be compatible with this JSON format.**

## Features

### Character sheets

Interface for displaying your character sheet.

Character sheets are complex, with many interconnected components. We'll need to inventory, and build it out in stages.

### Character creator

Interface for building a character; i.e., filling out a character sheet.

Character creation has rules (e.g., some number of "points" distributed across stats). Similarly to character sheets, it's complex and we'll need to build it out in stages.

Output of this is the input to character sheets.

### Dice rolling

Easy. Roll an ad-hoc or predetermined number of dice.

### Inventory management

Database of items, as well as inventory on a character, and what's equipped.

See: Hooks

### Item builder

Interface for building new items.

### Spells

Interface for viewing spells, describing actions. Tracking spell slots. Prepared vs. known spells.

### Combat log / action economy

Non-goal: tracking "turns" and action economy in combat.

### Hooks

Very broad idea: hooks between components.
- For example, "this item has actions associated with it", where "actions" have a home in the character sheet (when item is equipped). Specific example: equipping a longsword grants you a 1d10 attack action.

Examples of hooks:
- "Equip longsword: gain 1d10 slashing-damage attack action"
- "Take rest (short/long): gain percentage of HP back, gain some action resources."
- "Leveling up"
    - Actions, powers, features scale with level
    - Gain HP
    - Gain level-locked actions, features
- Item being attuned: extra actions, features unlocked
- Status effects: poisoned, stunned, exhaustion.
- Ability scores underpinning skills, skills/ability scores/proficiencies/expertises underpinning actions.
