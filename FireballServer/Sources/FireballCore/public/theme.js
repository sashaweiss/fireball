// Applies the player's choice of light or dark, unless the character on the
// page has its own. Loaded before the page is drawn, so that it never starts
// in the wrong one.
{
  const key = "theme";
  let theme = "";

  const load = () => {
    try {
      theme = localStorage.getItem(key) ?? "";
    } catch {
      // Without storage, it lasts until the page closes.
    }
  };

  const apply = () => {
    if (!["light", "dark"].includes(theme)) theme = "";
    const root = document.documentElement;
    root.dataset.theme = root.dataset.characterTheme || theme;
    const select = document.querySelector("#theme");
    if (select) select.value = theme;
  };

  const reload = () => {
    load();
    apply();
  };

  reload();
  document.addEventListener("DOMContentLoaded", () => {
    apply();
    document.querySelector("#theme").addEventListener("change", (event) => {
      theme = event.target.value;
      apply();
      try {
        localStorage.setItem(key, theme);
      } catch {}
    });
  });
  // Another tab changed it, or the browser kept this page from before.
  window.addEventListener("storage", reload);
  document.addEventListener("charactertheme", apply);
  window.addEventListener("pageshow", reload);
}
