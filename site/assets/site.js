// The tray icon in the header opens and closes the panel, like in the app.
const button = document.getElementById("tray");
const panel = document.getElementById("panel");
if (button && panel) {
  const show = (open) => {
    panel.classList.toggle("closed", !open);
    button.setAttribute("aria-expanded", String(open));
  };
  button.addEventListener("click", () => {
    window.scrollTo({ top: 0 });
    show(panel.classList.contains("closed"));
  });
  addEventListener("keydown", (event) => { if (event.key === "Escape") show(false); });
}
