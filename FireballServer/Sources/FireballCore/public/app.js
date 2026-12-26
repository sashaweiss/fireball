import { charactersPage } from "./characters.js";
import { h } from "./dom.js";
import { sheetPage } from "./sheet.js";
import { createTray } from "./tray.js";

async function page() {
  const [section, id] = location.pathname.split("/").filter(Boolean);
  if (section === "characters" && id) return sheetPage(id);
  return charactersPage();
}

async function start() {
  document.body.append(createTray());
  const placeholder = document.querySelector("main");
  try {
    placeholder.replaceWith(await page());
  } catch (error) {
    placeholder.replaceChildren(h("h1", {}, "Something went wrong"), h("p", {}, error.message));
  }
}

start();
