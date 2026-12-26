import { buildPage } from "./build.js";
import { charactersPage } from "./characters.js";
import { contentPage, editPage, newPage } from "./content.js";
import { h } from "./dom.js";
import { sheetPage } from "./sheet.js";
import { createTray } from "./tray.js";

async function page() {
  const [section, id, ...rest] = location.pathname.split("/").filter(Boolean);
  if (section === "characters" && rest[0] === "build") return buildPage(id);
  if (section === "characters" && id) {
    document.body.append(createTray());
    return sheetPage(id);
  }
  if (section === "content") {
    if (id === "new") return newPage(new URLSearchParams(location.search));
    // IDs can contain slashes.
    if (id === "edit") return editPage(rest.join("/"));
    return contentPage();
  }
  return charactersPage();
}

async function start() {
  const placeholder = document.querySelector("main");
  try {
    placeholder.replaceWith(await page());
  } catch (error) {
    placeholder.replaceChildren(h("h1", {}, "Something went wrong"), h("p", {}, error.message));
  }
}

start();
