// Creates a character, and levels them up.
import { ApiError, get, post, remove } from "./api.js";
import { randomRoll } from "./dice.js";
import { h, redraw, showDialog, signed, toast, uses } from "./dom.js";
import { openEntry, openText } from "./entry.js";
import { Form } from "./form.js";
import { byLevel, bySection, Catalog, describe, pick, replaces } from "./picker.js";
import { abilities, adjustmentsType, assignIDs, capitalize, issueTexts } from "./schema.js";
import { money } from "./sheet.js";

const ordinals = ["1st", "2nd", "3rd", "4th", "5th", "6th", "7th", "8th", "9th"];

// Such as "Spell slots: 1st 3 → 4, 2nd 0 → 2".
export function slotText(isPact, changes) {
  const ordinal = (x) => ordinals[x.slotLevel - 1];
  if (!isPact) return `Spell slots: ${changes.map((x) => `${ordinal(x)} ${x.from} → ${x.to}`).join(", ")}`;
  const [first, second] = changes;
  return second ? `Pact slots: ${ordinal(first)} → ${ordinal(second)} level` : `Pact slots: ${first.from} → ${first.to}`;
}

const pointCosts = { 8: 0, 9: 1, 10: 2, 11: 3, 12: 4, 13: 5, 14: 7, 15: 9 };
// Choices with more options than this get a search.
const listLimit = 12;

// The language a grant gives, if it does.
const languageOf = (x) => (x.type === "proficiency" && x.proficiency?.startsWith("language.") ? x.proficiency : undefined);

export async function buildPage(id) {
  const page = h("main", { class: "medium" });
  let [sheet, character, catalog] = await Promise.all([get(`characters/${id}`), get(`characters/${id}/file`), Catalog.load()]);
  const entries = new Map(catalog.entries.map((x) => [x.id, x]));
  let equipment = await startingEquipment();
  let hasUnsaved = false;
  let adjustments = newAdjustments();
  window.addEventListener("beforeunload", (event) => { if (hasUnsaved) event.preventDefault(); });

  // One at a time. `body` can be a function, to go by the results of the
  // changes before it.
  let queue = Promise.resolve();
  function change(name, body) {
    queue = queue.then(() => send(name, typeof body === "function" ? body() : body));
    return queue;
  }

  async function send(name, body) {
    try {
      sheet = await post(`characters/${id}/${name}`, body);
      character = await get(`characters/${id}/file`);
      return true;
    } catch (error) {
      toast(error.message);
      return false;
    } finally {
      render();
    }
  }

  async function changeProfile(body) {
    const before = [character.classes[0]?.id, character.background].join();
    const isChanged = await change("profile", body);
    if ([character.classes[0]?.id, character.background].join() !== before) {
      equipment = await startingEquipment(equipment);
      render();
    }
    return isChanged;
  }

  const panel = (title, ...children) => h("section", { class: "panel", "aria-label": title }, h("h2", {}, title), children);

  function render() {
    document.title = `${character.name} · Fireball`;
    redraw(page, [
      h("div", { class: "row pinned" },
        h("h1", { class: "grow" }, character.name), h("a", { class: "button primary", href: `/characters/${id}` }, "Open sheet")),
      sheet.warnings.length > 0 && h("ul", { class: "warnings", "aria-label": "Warnings" }, sheet.warnings.map((x) => h("li", {}, x))),
      sheet.notices.map((x) => h("p", { class: "muted small" }, x)),
      basics(), hitPoints(), abilityScores(), choices(), languages(), equipmentPanel(), adjustmentsPanel(),
      h("div", { class: "row" },
        h("a", { class: "button", href: `/api/characters/${id}/file`, download: "", "data-key": "export" }, "Export character"),
        h("button", { type: "button", class: "danger", onclick: confirmDelete }, "Delete character")),
    ]);
  }

  // MARK: Basics

  // A button that shows an entry's name, and picks another.
  function entryButton(label, entry, kind, onPick) {
    const name = entry?.name ?? "Choose…";
    return h("button", {
      type: "button", class: "picker", "data-key": label, "aria-label": `${label}: ${name}`,
      onclick: () => pick(label, { choices: catalog.choices({ source: "entries", kinds: [kind] }), onPick: (x) => onPick(x.value) }),
    }, name);
  }

  const info = (value) => catalog.isEntry(value)
    ? h("button", { type: "button", class: "plain info", "aria-label": `About ${catalog.name(value)}`, onclick: () => openEntry(value) }, "ⓘ")
    : null;

  function basics() {
    const name = h("input", {
      type: "text", id: "build-name", value: character.name, "data-key": "name", onchange: () => changeProfile({ name: name.value }),
    });
    const field = (label, control, value) => h("div", { class: "field" }, h("div", { class: "row label" }, label, value && info(value)), control);
    return panel("Basics", h("div", { class: "form" },
      h("div", { class: "fields" },
        h("div", { class: "field" }, h("label", { for: "build-name" }, "Name"), name),
        field("Race", entryButton("Race", sheet.race, "race", (race) => changeProfile({ race })), character.race),
        field("Background", entryButton("Background", sheet.background, "background", (background) => changeProfile({ background })), character.background)),
      h("h3", {}, "Classes"),
      h("ul", { class: "plain-list" }, character.classes.map((x, index) => classRow(x, index))),
      h("button", { type: "button", "data-key": "add-class", onclick: addClass }, character.classes.length ? "Add another class" : "Choose a class")));
  }

  const setClasses = (update) => changeProfile(() => ({ classes: update(character.classes) }));

  function classRow(characterClass, index) {
    const { name } = sheet.classes.find((x) => x.id === characterClass.id);
    const setLevel = (level) => setClasses((classes) => classes.map((x) => (x.id === characterClass.id ? { ...x, level } : x)));
    return h("li", { class: "row" },
      h("span", { class: "grow" }, name, " ", info(characterClass.id), index === 0 && character.classes.length > 1 && h("span", { class: "muted small" }, " started here")),
      h("button", {
        type: "button", disabled: characterClass.level <= 1, "aria-label": `Lower ${name} level`, "data-key": `lower-${characterClass.id}`,
        onclick: () => setLevel(characterClass.level - 1),
      }, "−"),
      h("span", {}, `Level ${characterClass.level}`),
      h("button", {
        type: "button", disabled: sheet.level >= 20, "aria-label": `Raise ${name} level`, "data-key": `raise-${characterClass.id}`,
        onclick: () => setLevel(characterClass.level + 1),
      }, "+"),
      h("button", { type: "button", "aria-label": `Remove ${name}`, "data-key": `remove-${characterClass.id}`, "data-next": "add-class",
        onclick: () => setClasses((classes) => classes.filter((x) => x.id !== characterClass.id)) }, "Remove"));
  }

  function addClass() {
    const taken = new Set(character.classes.map((x) => x.id));
    pick("Class", {
      choices: catalog.choices({ source: "entries", kinds: ["class"] }).filter((x) => !taken.has(x.value)),
      onPick: (x) => setClasses((classes) => [...classes, { id: x.value, level: 1 }]),
    });
  }

  // MARK: Hit points

  function hitPoints() {
    const { levels, maximum } = sheet.hitPoints;
    if (!levels.length) return null;
    return panel("Hit points",
      h("p", { class: "muted small" }, "What each level's Hit Die gives, before Constitution. Change any that you rolled."),
      character.classes.map(({ id: classID }) => {
        const own = levels.filter((x) => x.characterClass === classID);
        return [
          h("h3", {}, `${catalog.name(classID)} (d${own[0].die})`),
          h("ul", { class: "scores levels" }, own.map((x) => hitPointLevel(x))),
        ];
      }),
      h("p", {}, h("strong", {}, `Maximum: ${maximum.total}`), " ",
        h("span", { class: "muted small" }, maximum.parts.map((x, index) => `${x.label} ${index ? signed(x.amount) : x.amount}`).join(", "))));
  }

  function hitPointLevel({ characterClass, level, die, usual, amount, isFixed }) {
    const label = `${catalog.name(characterClass)} level ${level}`;
    if (isFixed) return h("li", {}, h("span", {}, `Level ${level}`), h("strong", {}, String(amount)));
    const set = (value) => setClasses((classes) => classes.map((x) => {
      if (x.id !== characterClass) return x;
      const { [level]: _, ...others } = x.hitPoints ?? {};
      return { ...x, hitPoints: value && value !== usual ? { ...others, [level]: value } : others };
    }));
    const input = h("input", {
      type: "number", min: 1, max: die, value: String(amount), "aria-label": `Hit points from ${label}`, "data-key": `hp-${characterClass}-${level}`,
      onchange: () => set(Number(input.value)),
    });
    return h("li", {}, h("span", {}, `Level ${level}`), h("span", { class: "row" }, input, h("button", {
      type: "button", "aria-label": `Roll for ${label}`, "data-key": `hp-roll-${characterClass}-${level}`, onclick: () => set(randomRoll(die)),
    }, "Roll")), amount !== usual && h("span", { class: "muted small" }, `Usually ${usual}`));
  }

  // MARK: Abilities

  function abilityScores() {
    const base = character.baseAbilities;
    const costs = abilities.map((x) => pointCosts[base[x.value]]);
    const cost = costs.includes(undefined) ? undefined : costs.reduce((a, b) => a + b);
    const set = (value, score) => changeProfile(() => ({ baseAbilities: { ...character.baseAbilities, [value]: score } }));
    return h("section", { class: "panel", id: "scores", "aria-label": "Ability scores" }, h("h2", {}, "Ability scores"),
      increases(),
      h("p", { class: "muted small" }, "Before any increases. The standard array is 15, 14, 13, 12, 10, and 8. ",
        cost === undefined ? "" : `As a point buy, these cost ${cost} of 27.`),
      h("ul", { class: "scores" }, abilities.map(({ value, name }) => {
        const summary = sheet.abilities.find((x) => x.id === value);
        const input = h("input", {
          type: "number", min: 1, max: 30, value: String(base[value]), "aria-label": name, "data-key": `score-${value}`,
          onchange: () => set(value, Number(input.value)),
        });
        return h("li", {}, h("span", {}, name), input,
          h("span", { class: "muted small" }, `${summary.score.total} (${signed(summary.modifier)}) in all`));
      })),
      h("button", { type: "button", onclick: rollScores }, "Roll for scores"));
  }

  // Choices that raise ability scores, besides those that come with a class
  // level.
  const isWithScores = (x) => x.count > 0 && !x.increase && x.affectsAbilityScores && !x.characterClass;

  // How the race and such raise the scores.
  function increases() {
    const all = sheet.choices.filter((x) => x.increase);
    const others = sheet.choices.filter((x) => isWithScores(x));
    if (!all.length && !others.length) return null;
    const isMoved = all.some((x) => x.increase.usual && x.answer[0] !== x.increase.usual);
    return [
      h("h3", {}, "Increases"),
      others.map((x) => choice(x)),
      all.length > 0 && h("div", { class: "row" }, all.map((item) => {
        const { usual } = item.increase;
        const select = h("select", {
          "aria-label": `${item.name} from ${item.source.name}`, "data-key": item.id,
          onchange: () => change("answer", { choice: item.id, answer: select.value && select.value !== usual ? [select.value] : [] }),
        }, !usual && h("option", { value: "" }, "Pick one"),
        item.options.map((x) => h("option", { value: x.value, selected: x.value === item.answer[0] }, x.value === usual ? `${x.name} (usual)` : x.name)));
        return h("label", { class: "row" }, h("strong", {}, item.name), select);
      }), isMoved && h("button", {
        type: "button", "data-key": "usual-increases", onclick: () => all.filter((x) => x.increase.usual).forEach((x) => change("answer", { choice: x.id, answer: [] })),
      }, "Reset")),
      all.length > 0 && h("p", { class: "muted small" }, "You can move each one, as long as they all go to different abilities."),
      h("h3", {}, "Scores"),
    ];
  }

  function rollScores() {
    const scores = abilities.map(() => {
      const dice = Array.from({ length: 4 }, () => randomRoll(6));
      return dice.reduce((a, b) => a + b) - Math.min(...dice);
    }).sort((a, b) => b - a);
    showDialog("Roll for scores", () => [
      h("p", {}, "4d6 for each, without the lowest die:"), h("p", { class: "big" }, scores.join(", ")),
      h("p", { class: "muted" }, "Enter them for whichever abilities you like."),
    ]);
  }

  // MARK: Choices

  // Picks can seem not to fit because of missing content, so those are kept.
  const hasOldPicks = (item) => item.unusedPicks.length > 0 && !sheet.isMissingContent;

  // Which choices are open. Those already made when the page loads start closed,
  // but making one doesn't close it, so that nothing moves.
  const openChoices = new Map();

  const isDone = (x) => !hasOldPicks(x) && (x.isOptional || x.answer.length >= x.count);

  function choices() {
    const all = sheet.choices.filter((x) => x.count > 0 && !x.increase && !isWithScores(x));
    const unplaced = sheet.choices.some((x) => (x.increase && !x.answer.length) || (isWithScores(x) && !isDone(x)));
    // Picks already show with their choice, and what asks for a choice does too.
    const shown = new Set(all.flatMap((x) => [x.source.id, ...x.answer]));
    const features = sheet.features.filter((x) => !shown.has(x.id));
    // An option can be named for the spell that it gives.
    const isPicked = (x) => all.some((y) => y.source.id === x.source.id && y.options.some((z) => z.name === x.name && y.answer.includes(z.value)));
    const spells = spellRows(sheet.givenSpells.filter((x) => !isPicked(x)));
    const group = (id, name) => {
      const isHere = (x) => (x.characterClass ?? "") === id;
      const items = [
        ...features.filter((x) => isHere(x)).map((x) => ({ level: x.level, feature: x })),
        ...all.filter((x) => isHere(x)).map((x) => ({ level: x.level, choice: x })),
        ...spells.filter((x) => isHere(x[0])).map((x) => ({ level: x[0].level, spells: x })),
        ...sheet.growth.filter((x) => isHere(x)).map((x) => ({ level: x.level, growth: x })),
        ...sheet.slotGrowth.filter((x) => isHere(x)).map((x) => ({ level: x.level, slots: x })),
      ];
      return { id, name, items, levels: [...new Set(items.map((x) => x.level))].sort((a, b) => a - b) };
    };
    const groups = [
      group("", "Race, background, and more"), ...character.classes.map((x) => group(x.id, catalog.name(x.id))),
    ].filter((x) => x.items.length);
    const left = (items) => items.filter((x) => x.choice && !isDone(x.choice)).length;
    const status = (items) => (left(items) ? h("span", { class: "left" }, `${left(items)} left`)
      : items.some((x) => x.choice) && h("span", { class: "muted" }, "✓ All made"));
    return h("section", { class: "panel", "aria-label": "Features and choices" }, h("h2", {}, "Features and choices"),
      !groups.length && h("p", { class: "muted" }, "None yet. Choose a class, race, and background first."),
      unplaced && h("p", {}, "There are increases to pick too, in ", h("a", { href: "#scores" }, "Ability scores"), "."),
      groups.map(({ id: key, name, items, levels }) => h("details", {
        class: "choice-group", "data-key": `group ${key}`, open: openChoices.get(`group ${key}`) ?? true,
        ontoggle: (event) => openChoices.set(`group ${key}`, event.target.open),
      },
      h("summary", {}, h("h3", {}, name), status(items)),
      levels.map((level) => [
        (key || levels.length > 1) && h("h4", {}, `Level ${level}`),
        items.filter((x) => x.level === level).map((x) => (x.choice ? choice(x.choice) : x.spells ? spellRow(x.spells) : x.growth ? growthRow(x.growth) : x.slots ? slotRow(x.slots) : featureRow(x.feature, name))),
      ]))));
  }

  const featureRow = (feature, groupName) => h("div", { class: "feature-row" },
    h("button", { type: "button", class: "link", onclick: () => openEntry(feature.id) }, feature.name),
    feature.source !== groupName && feature.source !== character.name && h("span", { class: "muted small" }, feature.source), replacement(feature.id));

  const growthRow = ({ source, name, from, to }) => h("div", { class: "feature-row" },
    h("span", {}, h("button", { type: "button", class: "link", onclick: () => openEntry(source.id) }, name), `: ${uses(from)} → ${uses(to)}`));

  const slotRow = ({ isPact, changes }) => h("div", { class: "feature-row" }, h("span", {}, slotText(isPact, changes)));

  // Groups spells that came together.
  function spellRows(spells) {
    const rows = new Map();
    for (const x of spells) {
      const key = [x.characterClass, x.level, x.source.id, x.isAlwaysPrepared].join(" ");
      rows.set(key, [...(rows.get(key) ?? []), x]);
    }
    return [...rows.values()];
  }

  const spellRow = (spells) => h("div", { class: "feature-row" },
    h("span", {}, spells[0].isAlwaysPrepared ? "Always prepared: " : "Spells: ", spells.map((x, index) => [
      index > 0 && ", ", h("button", { type: "button", class: "link", onclick: () => openEntry(x.id) }, x.name),
    ])),
    h("span", { class: "muted small" }, spells[0].source.name));

  const isFeature = (id) => sheet.features.some((x) => x.id === id);

  function choice(item) {
    const answer = (update) => change("answer", () => {
      const current = sheet.choices.find((x) => x.id === item.id);
      const picked = update(current?.answer ?? []);
      const kept = sheet.isMissingContent && item.count > 1 ? current?.unusedPicks ?? [] : [];
      return { choice: item.id, answer: [...picked, ...kept.filter((x) => item.maximumEach > 1 || !picked.includes(x))] };
    });
    if (!openChoices.has(item.id)) openChoices.set(item.id, !isDone(item));
    const nameOf = (value) => item.options.find((x) => x.value === value)?.name ?? value;
    const progress = item.isOptional ? "Optional" : isDone(item) ? "✓" : `${item.answer.length} of ${item.count}`;
    const detail = [item.source.name !== item.name && item.source.name, item.answer.map((x) => nameOf(x)).join(", ")].filter(Boolean).join(": ");
    const element = (control) => h("details", {
      class: isDone(item) ? "choice" : "choice unmade", "data-key": item.id, open: openChoices.get(item.id),
      ontoggle: (event) => openChoices.set(item.id, event.target.open),
    },
      h("summary", {}, h("span", {}, item.name, detail && h("span", { class: "choice-detail" }, detail)), h("span", { class: "muted small" }, progress)),
      isFeature(item.source.id) && h("p", {}, h("button", { type: "button", class: "link small", onclick: () => openEntry(item.source.id) }, `About ${item.source.name}`)),
      control,
      hasOldPicks(item) && h("button", {
        type: "button", "data-key": `old ${item.id}`, "aria-label": `Remove picks that no longer fit ${item.name}`, onclick: () => answer((picked) => picked),
      }, "Remove picks that no longer fit"));
    if (!item.options.length) return element(h("p", { class: "muted small" }, "There's nothing to pick yet."));
    if (item.maximumEach > 1) return element(counters(item, answer));
    if (item.options.length > listLimit) return element(searchable(item, answer));
    const clear = item.count === 1 && item.answer.length > 0 && h("button", {
      type: "button", class: "plain", "aria-label": `Clear ${item.name}`, "data-key": `clear ${item.id}`,
      "data-next": `${item.id} ${item.answer[0]}`, onclick: () => answer(() => []),
    }, "Clear");
    const options = byLevel(item.options.map((x) => ({ ...x, spellLevel: entries.get(x.value)?.spellLevel })));
    return element(h("div", { class: item.options.some((x) => x.alsoFrom || entries.get(x.value)?.replaces.length) ? "checks noted" : "checks" }, options.map(({ value, name, alsoFrom, text }) => {
      const isPicked = item.answer.includes(value);
      return h("span", {}, h("label", {}, h("input", {
        type: item.count === 1 ? "radio" : "checkbox", name: item.id, checked: isPicked, "data-key": `${item.id} ${value}`,
        disabled: !isPicked && item.count > 1 && item.answer.length >= item.count,
        onchange: () => answer((picked) => (item.count === 1 ? [value] : isPicked ? picked.filter((x) => x !== value) : [...picked, value])),
      }), name), text ? textInfo(name, text) : info(value), also(alsoFrom, isPicked), replacement(value));
    }), clear));
  }

  const textInfo = (name, text) => h("button", { type: "button", class: "plain info", "aria-label": `About ${name}`, onclick: () => openText(name, text) }, "ⓘ");

  // Says what a feature takes the place of.
  const replacement = (value) => {
    const entry = entries.get(value);
    return entry?.replaces.length > 0 && h("span", { class: "also muted small" }, capitalize(replaces(entry)));
  };

  // Says that the character already has an option.
  const also = (source, isPicked) => source && h("span", { class: isPicked ? "also small picked" : "also muted small" },
    isPicked ? `also from ${source}` : `You have it from ${source}`);

  // For picking the same thing several times.
  function counters(item, answer) {
    return h("div", { class: "checks" }, item.options.map(({ value, name }) => {
      const count = item.answer.filter((x) => x === value).length;
      const without = (picked) => picked.filter((_, index) => index !== picked.indexOf(value));
      return h("span", { class: "row" }, name,
        h("button", {
          type: "button", disabled: !count, "aria-label": `Less ${name}`, "data-key": `less ${item.id} ${value}`, onclick: () => answer(without),
        }, "−"),
        `+${count}`,
        h("button", {
          type: "button", disabled: count >= item.maximumEach || item.answer.length >= item.count, "aria-label": `More ${name}`,
          "data-key": `more ${item.id} ${value}`, onclick: () => answer((picked) => [...picked, value]),
        }, "+"));
    }));
  }

  function searchable(item, answer) {
    const choices = bySection(item.options.map((x) => {
      const known = entries.get(x.value);
      return { value: x.value, name: x.name, from: x.alsoFrom, note: known && describe(known), about: known?.id, text: x.text, spellLevel: known?.spellLevel };
    }));
    const isSingle = item.count === 1;
    const choose = () => pick(item.name, isSingle ? { tags: item.tags, choices, onPick: (x) => answer(() => [x.value]) } : {
      tags: item.tags, choices, picked: item.answer, most: item.count, onPickMany: (list) => answer(() => list.map((x) => x.value)),
    });
    return h("div", { class: "row" },
      item.answer.map((value) => {
        const { name, alsoFrom, text } = item.options.find((x) => x.value === value);
        return h("span", { class: "chip" }, name, also(alsoFrom, true), replacement(value), text ? textInfo(name, text) : info(value),
          h("button", { type: "button", class: "plain", "aria-label": `Remove ${name}`, "data-key": `remove ${item.id} ${value}`, "data-next": `add ${item.id}`,
            onclick: () => answer((picked) => picked.filter((x) => x !== value)) }, "✕"));
      }),
      h("button", {
        type: "button", "data-key": `add ${item.id}`, "aria-label": `${item.answer.length ? "Change" : "Choose"} ${item.name}`, onclick: choose,
      }, item.answer.length ? "Change…" : "Choose…"));
  }

  // MARK: Languages and adjustments

  const setGrants = (update) => change("grants", () => ({ grants: update(character.grants) }));

  function languages() {
    const known = character.grants.map((x) => languageOf(x)).filter(Boolean);
    const from = { source: "proficiencies" };
    const options = catalog.choices(from).filter((x) => x.value.startsWith("language.") && !known.includes(x.value));
    return panel("Languages",
      h("p", { class: "muted small" }, "Besides those from your race, background, and class."),
      h("div", { class: "row" },
        known.map((value) => h("span", { class: "chip" }, catalog.name(value), h("button", {
          type: "button", class: "plain", "aria-label": `Remove ${catalog.name(value)}`, "data-key": `remove-${value}`, "data-next": "add-language",
          onclick: () => setGrants((grants) => grants.filter((x) => languageOf(x) !== value)),
        }, "✕"))),
        h("button", {
          type: "button", "data-key": "add-language", "aria-label": "Add a language",
          onclick: () => pick("Language", {
            from: { source: "languages" }, choices: options,
            onPickMany: (list) => setGrants((grants) => [...grants, ...list.map((x) => ({ type: "proficiency", proficiency: x.value }))]),
          }),
        }, "Add…")));
  }

  // The form keeps its own copy until it's saved.
  function newAdjustments() {
    // Languages have their own section.
    const value = { id: "character", grants: structuredClone(character.grants.filter((x) => !languageOf(x))) };
    const save = h("button", { type: "button", class: "primary", hidden: true, onclick: () => saveAdjustments(value, form) }, "Save adjustments");
    const form = new Form({
      type: adjustmentsType, value, catalog, context: { kind: "character" },
      onChange: ({ isTyping }) => {
        if (!isTyping) assignIDs(value, { onlyNamed: true });
        save.hidden = false;
        hasUnsaved = true;
      },
    });
    return h("div", {}, form.element, save);
  }

  async function saveAdjustments(value, form) {
    if (!form.checkValidity()) return;
    await queue;
    assignIDs(value);
    form.showIssues([]);
    try {
      sheet = await post(`characters/${id}/grants`, { grants: [...value.grants, ...character.grants.filter((x) => languageOf(x))] });
      character = await get(`characters/${id}/file`);
      hasUnsaved = false;
      adjustments = newAdjustments();
      render();
      toast("Saved");
    } catch (error) {
      if (error instanceof ApiError && error.issues) form.showIssues(error.issues);
      toast(error.issues ? issueTexts(error.issues, 1).join("; ") : error.message);
    }
  }

  function adjustmentsPanel() {
    return h("section", { class: "panel", "aria-label": "Your adjustments" }, h("h2", {}, "Your adjustments"),
      h("p", { class: "muted small" }, "For anything else about this character, such as a blessing, or a rule that isn't automated."), adjustments);
  }

  // MARK: Equipment

  async function startingEquipment(previous = []) {
    const ids = [character.classes[0]?.id, character.background].filter(Boolean);
    const kept = previous.filter((x) => ids.includes(x.id));
    const responses = await Promise.all(ids.filter((x) => !kept.some((y) => y.id === x))
      .map((x) => get(`entries/${x}`).catch(() => null)));
    // Each line is one choice. `picks` are for the option that's selected.
    return kept.concat(responses.filter(Boolean).map(({ entry }) => ({
      id: entry.id,
      name: entry.name,
      lines: (entry.details.startingEquipment ?? []).map(({ options }) => ({
        options, selected: options.length === 1 ? 0 : undefined, picks: [],
      })),
    })).filter((x) => x.lines.length)).sort((a, b) => ids.indexOf(a.id) - ids.indexOf(b.id));
  }

  // "Two martial weapons" can be different ones.
  const eachPick = ({ picks = [] }) => picks.flatMap((x) => Array(x.quantity).fill(x));

  const describeOption = ({ items = [], picks = [], copper, note }) => [
    ...items.map((x) => `${x.quantity > 1 ? `${x.quantity} × ` : ""}${catalog.name(x.item)}`),
    ...picks.map((x) => (x.quantity > 1 ? `${x.quantity} × ${x.name}` : x.name)), copper > 0 && money(copper), note,
  ].filter(Boolean).join(", ");

  // Taken before, but the player wants more.
  const addingAgain = new Set();

  function equipmentPanel() {
    if (!equipment.length) return null;
    return panel("Starting equipment",
      equipment.map((source) => [h("h3", {}, source.name), character.takenEquipment?.includes(source.id) && !addingAgain.has(source.id)
        ? h("div", { class: "row" },
          h("p", { class: "grow" }, "✓ Added to the inventory"),
          h("button", {
            type: "button", "data-key": `again ${source.name}`, "data-next": `take ${source.name}`, "aria-label": `Add another copy of the ${source.name} equipment`,
            onclick: () => { addingAgain.add(source.id); render(); },
          }, "Add another copy…"))
        : [
          h("ul", { class: "plain-list" }, source.lines.map((line, index) => h("li", {}, equipmentLine(source, line, index)))),
          sheet.inventory.length > 0 && h("p", { class: "muted small" }, "This adds to what's in the inventory, and doesn't replace any of it."),
          h("button", {
            type: "button", "data-key": `take ${source.name}`, "data-next": `again ${source.name}`, onclick: () => take(source),
          }, `Add ${source.name} equipment`),
        ]]));
  }

  function equipmentLine(source, line, index) {
    const key = `${source.name} ${index}`;
    const picks = line.selected === undefined ? [] : eachPick(line.options[line.selected]);
    return [
      line.options.length === 1 ? h("span", {}, describeOption(line.options[0]))
        : h("div", { class: "checks" }, line.options.map((option, position) => h("label", {}, h("input", {
          type: "radio", name: key, checked: line.selected === position, "data-key": `${key} ${position}`,
          onchange: () => { Object.assign(line, { selected: position, picks: [] }); render(); },
        }), describeOption(option)))),
      picks.map((x, position) => h("div", {}, h("button", {
        type: "button", class: "picker", "data-key": `${key} pick ${position}`,
        onclick: () => pick(x.name, {
          tags: x.from.tags, choices: catalog.choices({ source: "entries", kinds: [x.from.kind], tags: x.from.tags }),
          onPick: ({ value }) => { line.picks[position] = value; render(); },
        }),
      }, line.picks[position] ? catalog.name(line.picks[position]) : `Choose ${x.name}…`))),
    ];
  }

  let isTaking = false;
  async function take({ id: source, name, lines }) {
    if (isTaking) return;
    const isReady = lines.every((x) => x.selected !== undefined && eachPick(x.options[x.selected]).every((_, i) => x.picks[i]));
    if (!isReady) {
      toast(`Choose the rest of the ${name} equipment first`);
      return;
    }
    const picked = lines.map((x) => ({ ...x.options[x.selected], chosen: x.picks }));
    const items = picked.flatMap((x) => [
      ...(x.items ?? []), ...x.chosen.map((item) => ({ item, quantity: 1 })),
    ]);
    const copper = picked.reduce((total, x) => total + (x.copper ?? 0), 0);
    const notes = picked.map((x) => x.note).filter(Boolean);
    isTaking = true;
    const isTaken = await change("add-equipment", { items, copper, source });
    isTaking = false;
    if (isTaken && addingAgain.delete(source)) render();
    if (isTaken) toast(notes.length ? `Added. Still to add: ${notes.join(", ")}` : "Added to the inventory");
  }

  function confirmDelete() {
    showDialog(`Delete ${character.name}?`, () => [
      h("p", {}, "This can't be undone."),
      h("button", { type: "button", class: "primary danger", onclick: async () => {
        try {
          await remove(`characters/${id}`);
          hasUnsaved = false;
          location.replace("/");
        } catch (error) {
          toast(error.message);
        }
      } }, "Delete"),
    ]);
  }

  render();
  return page;
}
