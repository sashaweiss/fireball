// Dice expressions, such as "2d6 + 3".

const maximumDice = 1000;

// A whole number from 1 to `sides`, without favoring any.
export function randomRoll(sides) {
  const limit = Math.floor(2 ** 32 / sides) * sides;
  const buffer = new Uint32Array(1);
  do crypto.getRandomValues(buffer); while (buffer[0] >= limit);
  return (buffer[0] % sides) + 1;
}

// Returns { dice: [{ count, sides, sign }], bonus }, or null if invalid.
export function parseDice(text) {
  const compact = text.toLowerCase().replaceAll("−", "-").replaceAll(/\s+/g, "");
  if (!/^[+-]?(\d*d\d+|\d+)([+-](\d*d\d+|\d+))*$/.test(compact)) return null;
  const result = { dice: [], bonus: 0 };
  for (const [, operator, term] of compact.matchAll(/([+-]?)(\d*d\d+|\d+)/g)) {
    const sign = operator === "-" ? -1 : 1;
    if (term.includes("d")) {
      const [count, sides] = term.split("d");
      result.dice.push({ count: count === "" ? 1 : Number(count), sides: Number(sides), sign });
    } else {
      result.bonus += sign * Number(term);
    }
  }
  const total = result.dice.reduce((sum, { count }) => sum + count, 0);
  const isValid = total <= maximumDice && Math.abs(result.bonus) <= 1_000_000
    && result.dice.every(({ sides }) => sides >= 1 && sides <= 1000);
  return isValid ? result : null;
}

// Rolls an expression. A critical hit doubles the dice, but not the bonus.
export function rollDice(text, { critical = false, random = randomRoll } = {}) {
  const parsed = parseDice(text);
  if (!parsed) return null;
  const groups = parsed.dice.map(({ count, sides, sign }) => ({
    sides, sign, rolls: Array.from({ length: critical ? 2 * count : count }, () => random(sides)),
  }));
  const total = groups.reduce(
    (sum, { rolls, sign }) => sum + sign * rolls.reduce((a, b) => a + b, 0), parsed.bonus);
  return { groups, bonus: parsed.bonus, total };
}

// Rolls a d20. `mode` is "normal", "advantage", or "disadvantage". With `rolls`
// from before, only rolls a second one if the mode needs it. Lower results
// than `minimum` count as it.
export function rollD20(bonus, { mode = "normal", rolls: earlier = [], minimum = 1, random = randomRoll } = {}) {
  const rolls = [...earlier];
  while (rolls.length < (mode === "normal" ? 1 : 2)) rolls.push(random(20));
  const die = { normal: rolls[0], advantage: Math.max(...rolls), disadvantage: Math.min(...rolls) }[mode];
  const kept = Math.max(die, minimum);
  return { rolls, die, kept, bonus, total: kept + bonus };
}
