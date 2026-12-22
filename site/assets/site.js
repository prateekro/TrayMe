// Makes the panels on the home page work like the app. Nothing here sends or saves anything:
// what you type or drop stays in this tab and is gone when you close it.
const one = (query, root = document) => root.querySelector(query);
const all = (query, root = document) => [...root.querySelectorAll(query)];
const icon = (name) => {
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  const use = document.createElementNS("http://www.w3.org/2000/svg", "use");
  use.setAttribute("href", `#i-${name}`);
  svg.setAttribute("class", "ic");
  svg.setAttribute("aria-hidden", "true");
  svg.append(use);
  return svg;
};
const make = (tag, className, text) => {
  const element = document.createElement(tag);
  if (className) element.className = className;
  if (text !== undefined) element.textContent = text;
  return element;
};
const calm = matchMedia("(prefers-reduced-motion: reduce)");

// ---- Clipboard: every word must be in the clip or describe it, as in the app ----

const kinds = { links: "link", urls: "link", images: "image", pictures: "image", photos: "image", screenshots: "image", code: "code", emails: "mail" };
const days = { today: "today", yesterday: "yesterday" };

function clipMatches(clip, query) {
  const text = clip.dataset.text ??= one(".what", clip).textContent.toLowerCase();
  if (text.includes(query)) return true;
  const words = query.split(/\s+/);
  for (let i = 0; i < words.length; i += 1) {
    const word = words[i];
    if (word === "from" && words[i + 1] && clip.dataset.app.toLowerCase().startsWith(words[i + 1])) { i += 1; continue; }
    if (kinds[word] === clip.dataset.kind || days[word] === clip.dataset.day || text.includes(word)) continue;
    return false;
  }
  return true;
}

function filter(pane, items, matches) {
  const input = one(".find input", pane);
  input.addEventListener("input", () => {
    const query = input.value.trim().toLowerCase();
    let shown = 0;
    for (const item of items()) {
      const show = !query || matches(item, query);
      item.parentElement.hidden = !show;
      if (show) shown += 1;
    }
    const none = one(".none", pane);
    if (none) none.hidden = shown > 0;
    pane.dispatchEvent(new Event("filtered"));
  });
  return input;
}

function search(root, query) {
  const input = one('[data-pane="clipboard"] .find input', root);
  input.value = query;
  input.dispatchEvent(new Event("input"));
}

for (const pane of all('[data-pane="clipboard"]')) {
  const clips = all(".clip", pane);
  const select = (clip) => {
    for (const other of clips) other.toggleAttribute("aria-current", other === clip);
    clip?.setAttribute("aria-current", "true");
  };
  const input = filter(pane, () => clips, clipMatches);
  pane.addEventListener("filtered", () => select(clips.find((clip) => !clip.parentElement.hidden)));
  for (const clip of clips) clip.addEventListener("click", () => select(clip));
  input.addEventListener("keydown", (event) => {
    const step = { ArrowDown: 1, ArrowUp: -1 }[event.key];
    if (!step) return;
    event.preventDefault();
    const shown = clips.filter((clip) => !clip.parentElement.hidden);
    const next = shown[shown.findIndex((clip) => clip.hasAttribute("aria-current")) + step];
    if (next) { select(next); next.scrollIntoView({ block: "nearest" }); }
  });
}

// ---- Files: click one to look at it ----

const look = one("#look");
const dropped = new WeakMap();

function show(file) {
  const [img, canvas, other] = [one("img", look), one("canvas", look), one(".other", look)];
  const picture = dropped.get(file);
  img.hidden = !file.dataset.look;
  canvas.hidden = !picture;
  other.hidden = Boolean(file.dataset.look || picture);
  if (file.dataset.look) {
    img.src = `/assets/look/${file.dataset.look}.webp`;
    img.alt = one(".label", file).textContent;
  } else if (picture) {
    draw(picture, canvas, 1600);
  }
  one("#look-name").textContent = one(".label", file).textContent;
  look.showModal();
}

function draw(picture, canvas, limit) {
  const scale = Math.min(1, limit / Math.max(picture.width, picture.height));
  canvas.width = Math.max(1, Math.round(picture.width * scale));
  canvas.height = Math.max(1, Math.round(picture.height * scale));
  canvas.getContext("2d").drawImage(picture, 0, 0, canvas.width, canvas.height);
}

if (look) {
  one("button", look).addEventListener("click", () => look.close());
  look.addEventListener("click", (event) => { if (event.target === look) look.close(); });
}
for (const pane of all('[data-pane="files"]')) {
  filter(pane, () => all(".file", pane), (file, query) => one(".label", file).textContent.toLowerCase().includes(query));
  one(".shelf", pane).addEventListener("click", (event) => {
    const file = event.target.closest(".file");
    if (file) show(file);
  });
}

// ---- Notes ----

const startNotes = () => [
  { title: "Spring fair", when: "18m ago", pinned: true, text: "Two weeks to go.\n\n**Friday:** pick up the posters\n**Saturday:** set up from 8\n**Sunday:** doors open at 10\n\n- Order 60 lemon tarts\n- Ask Mia to bring the long table\n- Print the new menu\n- Thank the volunteers" },
  { title: "Cabin packing list", when: "5h ago", text: "Rain jackets, board games, coffee\nBiscuit’s blanket" },
  { title: "Shop ideas", when: "1d ago", text: "A shelf for local ceramics\nLemon soda in summer" },
  { title: "Books to read", when: "3d ago", text: "The one Sam keeps talking about" }
];

function formatted(text) {
  const inline = (parent, line) => {
    line.split(/\*\*(.+?)\*\*/).forEach((part, i) => { if (part) parent.append(i % 2 ? make("b", "", part) : part); });
  };
  const result = [];
  for (const block of text.split(/\n{2,}/)) {
    const lines = block.split("\n").filter(Boolean);
    if (!lines.length) continue;
    const isList = lines.every((line) => /^[-*] /.test(line));
    const element = make(isList ? "ul" : "p");
    lines.forEach((line, i) => {
      if (isList) { const item = make("li"); inline(item, line.slice(2)); element.append(item); return; }
      if (i) element.append(make("br"));
      inline(element, line);
    });
    result.push(element);
  }
  return result;
}

for (const pane of all('[data-pane="notes"]')) {
  const notes = startNotes();
  let current = notes[0];
  const [list, title, view, body, eye] = [".notelist", ".title", ".view", ".body", ".eye"].map((query) => one(query, pane));
  const input = one(".find input", pane);

  const drawList = () => {
    const query = input.value.trim().toLowerCase();
    list.replaceChildren(...notes.filter((note) => `${note.title} ${note.text}`.toLowerCase().includes(query)).map((note) => {
      const item = make("li");
      const button = make("button");
      button.type = "button";
      if (note === current) button.setAttribute("aria-current", "true");
      const name = make("b", "", note.title || "New note");
      if (note.pinned) name.append(icon("pin"));
      button.append(name, make("small", "", `${note.when}  ${note.text.split("\n")[0].replaceAll("*", "")}`));
      button.addEventListener("click", () => { current = note; drawNote(); drawList(); });
      item.append(button);
      return item;
    }));
  };
  const drawFoot = () => {
    const words = current.text.replace(/[*]|^- /gm, "").split(/\s+/).filter(Boolean).length;
    one(".words", pane).textContent = words === 1 ? "1 word" : `${words} words`;
    one(".when", pane).textContent = `Edited ${current.when}`;
  };
  const drawNote = () => {
    title.value = current.title;
    body.value = current.text;
    view.replaceChildren(...formatted(current.text));
    drawFoot();
  };
  const write = (isWriting) => {
    if (!isWriting) view.replaceChildren(...formatted(current.text));
    view.hidden = isWriting;
    body.hidden = !isWriting;
    eye.setAttribute("aria-pressed", String(!isWriting));
  };
  const edited = () => { current.when = "now"; drawFoot(); drawList(); };

  input.addEventListener("input", drawList);
  title.addEventListener("input", () => { current.title = title.value; edited(); });
  body.addEventListener("input", () => { current.text = body.value; edited(); });
  view.addEventListener("click", () => { write(true); body.focus(); });
  eye.addEventListener("click", () => write(body.hidden));
  one(".new", pane).addEventListener("click", () => {
    current = { title: "", when: "now", text: "" };
    notes.unshift(current);
    write(true); drawNote(); drawList(); title.focus();
  });
  drawNote();
  drawList();
}

// ---- The panel in the header: four ways to open it ----

const panel = one("#panel");
const tray = one("#tray");
if (panel && tray) {
  const isOpen = () => !panel.classList.contains("up");
  const atTop = () => scrollY < panel.offsetHeight * .6;
  const reach = one('[data-pane="clipboard"] .find input', panel);

  // While the page is further down, the panel comes down over it, as it does over your other windows.
  const float = (isFloating) => {
    panel.classList.add("still", "up");
    panel.classList.toggle("floating", isFloating);
    panel.getBoundingClientRect();
    panel.classList.remove("still");
  };
  const mark = (open) => { tray.setAttribute("aria-expanded", String(open)); panel.inert = !open; };
  const open = ({ focus = true } = {}) => {
    panel.classList.remove("arrive");
    if (!isShown()) float(!atTop());
    panel.classList.remove("up");
    mark(true);
    if (focus && reach.offsetParent) reach.focus({ preventScroll: true });
  };
  const close = () => {
    panel.classList.remove("arrive");
    panel.classList.add("up");
    mark(false);
    if (!panel.classList.contains("floating")) return;
    // Back to its place at the top of the page, where it is open unless it was closed there.
    setTimeout(() => {
      if (isOpen()) return;
      float(false);
      if (atTop()) return;
      panel.classList.add("still");
      panel.classList.remove("up");
      panel.inert = false;
      panel.getBoundingClientRect();
      panel.classList.remove("still");
    }, 320);
  };
  const isShown = () => isOpen() && (panel.classList.contains("floating") || atTop());
  const toggle = () => (isShown() ? close() : open());

  panel.classList.add("arrive");
  tray.addEventListener("click", toggle);
  addEventListener("scroll", () => {
    const shown = isShown();
    if (tray.getAttribute("aria-expanded") !== String(shown)) tray.setAttribute("aria-expanded", String(shown));
  }, { passive: true });
  addEventListener("keydown", (event) => {
    if (event.key === "Escape" && !look.open && isShown()) close();
    if (event.code === "KeyU" && event.ctrlKey && event.shiftKey && event.metaKey) { event.preventDefault(); toggle(); }
  });
  addEventListener("wheel", (event) => { if (event.deltaY < 0 && scrollY <= 0 && !isShown()) open({ focus: false }); }, { passive: true });
  addEventListener("pointerdown", (event) => {
    if (panel.classList.contains("floating") && isOpen() && !look.open && !event.target.closest("#panel, #look, .bar")) close();
  });

  const tab = (name) => {
    panel.dataset.tab = name;
    for (const button of all("[data-show]", panel)) button.setAttribute("aria-pressed", String(button.dataset.show === name));
  };
  for (const button of all("[data-show]", panel)) button.addEventListener("click", () => tab(button.dataset.show));

  // Files from your Mac. They are read here to draw a small picture and go nowhere else.
  const shelf = one(".shelf", panel);
  const add = async (from) => {
    const item = make("li");
    const file = make("button", "file");
    const pic = make("span", "pic");
    file.type = "button";
    pic.append(icon("doc"));
    file.append(pic, make("span", "label", from.name));
    item.append(file);
    shelf.prepend(item);
    one(".count", panel).textContent = `${shelf.children.length}/500`;
    if (!from.type.startsWith("image/")) return;
    try {
      const picture = await createImageBitmap(from);
      const canvas = make("canvas");
      draw(picture, canvas, 176);
      dropped.set(file, picture);
      pic.replaceChildren(canvas);
    } catch { /* Not a picture this browser can read: it keeps the page symbol. */ }
  };
  const hasFiles = (event) => event.dataTransfer?.types.includes("Files");
  addEventListener("dragover", (event) => {
    if (!hasFiles(event)) return;
    event.preventDefault();
    if (panel.classList.contains("target")) return;
    tab("files");
    open({ focus: false });
    panel.classList.add("target");
  });
  addEventListener("dragleave", (event) => { if (!event.relatedTarget) panel.classList.remove("target"); });
  addEventListener("drop", (event) => {
    if (!hasFiles(event)) return;
    event.preventDefault();
    panel.classList.remove("target");
    [...event.dataTransfer.files].slice(0, 20).forEach(add);
    shelf.scrollTop = 0;
  });

  // "Search it for invoice" does what it says, one letter at a time.
  one("#try").addEventListener("click", async () => {
    tab("clipboard");
    open();
    const word = "invoice";
    if (calm.matches) { search(panel, word); return; }
    for (let i = 0; i <= word.length; i += 1) {
      search(panel, word.slice(0, i));
      await new Promise((done) => { setTimeout(done, 75); });
    }
  });
}

// ---- Searches to try ----

const finder = one("#finder");
if (finder) {
  const chips = all("[data-query]");
  const mark = () => {
    const value = one(".find input", finder).value;
    for (const chip of chips) chip.setAttribute("aria-pressed", String(chip.dataset.query === value));
    // The picture lies there only while the search is for the word that is marked on it.
    one("#proof").classList.toggle("away", !/^lake?$/i.test(value.trim()));
  };
  for (const chip of chips) chip.addEventListener("click", () => { search(finder, chip.dataset.query); mark(); });
  one(".find input", finder).addEventListener("input", mark);
  search(finder, chips[0].dataset.query);
  mark();
}
