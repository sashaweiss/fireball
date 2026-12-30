// Where the sheet's blocks go. Characters save a layout once the player changes it.
export const blockNames = {
  abilities: "Abilities", skills: "Skills", proficiencies: "Proficiencies",
  effects: "Effects", attacks: "Attacks", actions: "Actions", resources: "Resources", spells: "Spells", modifiers: "Modifiers and DCs",
  features: "Features", inventory: "Inventory", notes: "Notes",
};

export const columns = ["left", "middle", "right"];

const usual = {
  left: ["abilities", "skills", "proficiencies"],
  middle: ["effects", "attacks", "modifiers", "actions", "resources", "spells"],
  right: ["features", "inventory", "notes"],
};

// Every block once, by column. Those the saved layout doesn't have go at the
// end of their usual columns.
export function completeLayout(saved) {
  const seen = new Set();
  const isNew = (block) => Object.hasOwn(blockNames, block) && !seen.has(block) && seen.add(block);
  const layout = {};
  for (const column of columns) layout[column] = (saved?.[column] ?? []).filter(isNew);
  for (const column of columns) layout[column].push(...usual[column].filter(isNew));
  return layout;
}

export function moveBlock(layout, block, column, index) {
  const moved = Object.fromEntries(columns.map((x) => [x, layout[x].filter((other) => other !== block)]));
  moved[column].splice(index, 0, block);
  return moved;
}

// The blocks in each column of the page. In a single column, what's used most
// comes first: the middle column, if the player has their own layout.
export function pageColumns(saved, isSingleColumn) {
  if (isSingleColumn && !saved) {
    return [
      ["effects", "attacks", "modifiers", "actions", "abilities", "skills"],
      ["resources", "spells", "features", "inventory", "proficiencies", "notes"],
    ];
  }
  const layout = completeLayout(saved);
  return columnOrder(isSingleColumn).map((column) => layout[column]);
}

export const columnOrder = (isSingleColumn) => (isSingleColumn ? ["middle", "left", "right"] : columns);
