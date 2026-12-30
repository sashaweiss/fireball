// A character's own look: theme, accent, portrait, and background.
import { imageURL } from "./api.js";
import { h, redraw, showDialog, toast } from "./dom.js";

// Nil is the usual accent.
const accents = [
  ["Ember", null], ["Crimson", "#b81f2e"], ["Rose", "#c24f86"], ["Iris", "#8a3fd1"],
  ["Cobalt", "#2f55e0"], ["Sky", "#3d9bd6"], ["Teal", "#13958f"], ["Emerald", "#239a55"],
  ["Moss", "#7b8c2e"], ["Gold", "#c9a020"], ["Rust", "#9a5530"], ["Silver", "#8c95a6"],
  ["Ash", "#777777"],
];

// Applies it to the whole page.
export function applyAppearance(appearance) {
  const root = document.documentElement;
  root.dataset.characterTheme = appearance?.theme ?? "";
  document.dispatchEvent(new Event("charactertheme"));
  root.classList.toggle("custom-accent", Boolean(appearance?.accent));
  if (appearance?.accent) root.style.setProperty("--pick", appearance.accent);
  else root.style.removeProperty("--pick");
  const background = appearance?.background;
  document.body.classList.toggle("backdrop", Boolean(background));
  if (background) document.body.style.setProperty("--backdrop", `url("${imageURL(background)}")`);
  else document.body.style.removeProperty("--backdrop");
}

// `change` saves an appearance, and resolves to whether it worked.
export function editAppearance(current, change) {
  const body = h("div", { class: "appearance" });
  const set = async (values) => {
    if (await change({ ...current(), ...values })) draw();
  };

  const swatch = (name, color) => {
    const button = h("button", {
      type: "button", class: color ? "swatch" : "swatch usual", role: "radio", title: name, "aria-label": name,
      "aria-checked": String((current().accent ?? null) === color), onclick: () => set({ accent: color ?? undefined }),
    });
    if (color) button.style.setProperty("--pick", color);
    return button;
  };

  function draw() {
    const appearance = current();
    const isCustom = appearance.accent && !accents.some(([, color]) => color === appearance.accent);
    redraw(body, [
      h("label", { class: "field" }, "Theme",
        h("select", { onchange: (event) => set({ theme: event.target.value || undefined }) },
          [["", "Same as the site"], ["light", "Light"], ["dark", "Dark"]].map(([value, name]) =>
            h("option", { value, selected: (appearance.theme ?? "") === value }, name)))),
      h("div", { class: "field" }, h("span", { id: "accent-label" }, "Accent"),
        h("div", { class: "swatches", role: "radiogroup", "aria-labelledby": "accent-label" },
          accents.map(([name, color]) => swatch(name, color)),
          h("input", {
            type: "color", class: isCustom ? "chosen" : null, title: "Another color", "aria-label": "Another color",
            value: appearance.accent ?? "#d9531e", onchange: (event) => set({ accent: event.target.value }),
          }))),
      imageField("Background", "background", appearance.background, (background) => set({ background })),
    ]);
  }

  draw();
  showDialog("Appearance", () => body);
}

// How large each kind of image is kept, and whether it's cropped to a square.
const imageSizes = { portrait: [512, true], background: [2400, false] };

// Buttons to choose, replace, or remove an image, which is a file name or a
// `data:` URL. `set` gets a `data:` URL, or undefined to remove it.
export function imageField(label, key, image, set) {
  const input = h("input", {
    type: "file", accept: "image/*", hidden: true,
    onchange: async (event) => {
      const file = event.target.files[0];
      if (!file) return;
      let data;
      try {
        data = await shrink(file, ...imageSizes[key]);
      } catch {
        toast("That file can't be read as an image.");
        return;
      }
      set(data);
    },
  });
  return h("div", { class: "image-field" },
    h("span", { class: "grow" }, label),
    image && h("img", { class: key, src: image.startsWith("data:") ? image : imageURL(image), alt: "" }),
    h("button", { type: "button", "aria-label": `Choose ${label.toLowerCase()}`, onclick: () => input.click() }, image ? "Replace…" : "Choose…"),
    image && h("button", { type: "button", "aria-label": `Remove ${label.toLowerCase()}`, onclick: () => set(undefined) }, "Remove"),
    input);
}

// A JPEG `data:` URL at most `size` across. A portrait is cropped to a square.
async function shrink(file, size, isSquare) {
  const bitmap = await createImageBitmap(file);
  let [x, y, width, height] = [0, 0, bitmap.width, bitmap.height];
  if (isSquare) {
    const side = Math.min(width, height);
    [x, y, width, height] = [(width - side) / 2, (height - side) / 2, side, side];
  }
  const scale = Math.min(1, size / Math.max(width, height));
  const canvas = h("canvas", { width: Math.round(width * scale), height: Math.round(height * scale) });
  canvas.getContext("2d").drawImage(bitmap, x, y, width, height, 0, 0, canvas.width, canvas.height);
  bitmap.close();
  return canvas.toDataURL("image/jpeg", 0.85);
}
