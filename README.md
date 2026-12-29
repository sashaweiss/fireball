# Fireball ☄️

> "A bright streak flashes from your pointing finger to a point you choose within range and then blossoms with a low roar into an explosion of flame."

Local-only D&D character sheets, with first-class homebrew support.

![A level 6 paladin's sheet, having just rolled Breath Weapon's damage](docs/sheet.png)

Features:

- Play from a rich character sheet listing your features and tracking your resources. 
- Build characters with level-by-level features and choices.
- Homebrew anything: classes, subclasses, races, spells, features and more that work just like the built-in ones.
- Share characters and homebrew as JSON files.

> [!NOTE]
> `fireball` uses the 2014 rules, and comes with the content from the [System Reference Document 5.1](https://dnd.wizards.com/resources/systems-reference-document).

> [!IMPORTANT]
> Fireball is self-contained: it makes no network requests, needs no account, and stores characters and content locally as JSON.

## Installing

Download the appropriate [release](https://github.com/sashaweiss/fireball/releases) for your system:

- `-macos-app`: Fireball.app, for macOS 14 or later.
- `-windows-app`: Fireball.exe, for Windows.
- `-macos-cli`: the `fireball` CLI, which runs a Fireball server on `localhost`.

Unzip it, and open the app or add the CLI to your `PATH`.

> [!NOTE]
> The Windows app isn't signed, so Windows may warn you the first time you open it.

### Building from source

You can also build `fireball` from source. From the repo root:

```sh
make install # builds the macOS Fireball CLI
make app # builds the macOS Fireball.app, using Xcode
```

> [!NOTE]
> The Windows Fireball.exe is built using GitHub Runner CI.

## Usage

### Building a character

Pick a race, background, and class, and `fireball` walks you through any relevant choices! Use the "Open sheet" button to view your built character sheet.

![The builder, with a paladin's basics, hit points, ability scores, and features](docs/builder.png)

Use the "Edit character" button from the character sheet to open the builder, for example to level up.

### Homebrew

Build new content from scratch, or from a copy of existing content. Add "benefits" such as bonuses, actions, resources, and choices, and `fireball` applies them to the sheet for you.

![The homebrew editor, with a magic wand that casts Fireball](docs/homebrew.png)

> [!NOTE]
> Bonuses added via the builder are applied automatically. Features the builder doesn't support can always be explained in the "description", and left to players to apply.

### Content and characters

Content lives in JSON-based packs. Homebrew goes in packs that you can edit, export, and share with friends. (You can import packs as editable homebrew, or read-only.)

Characters are also saved as importable/exportable JSON.

User data, including characters and content packs, is stored on macOS at `~/.config/fireball` and on Windows at `%APPDATA%\fireball`.

## License

`fireball` is available under the [MIT License](LICENSE). It includes material from the SRD 5.1 by Wizards of the Coast, under CC BY 4.0: see [NOTICE](NOTICE).
