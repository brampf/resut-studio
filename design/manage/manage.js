/* Offline draft for 0.7. Sample data. No Engine, files or network. */
(() => {
"use strict";
const $ = (s, r = document) => r.querySelector(s);
const esc = s => String(s).replace(/[&<>"]/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"}[c]));
const P = {
  sidebar:'<rect x="2" y="3.5" width="16" height="13" rx="3"/><path d="M7.5 3.5v13"/>', compose:'<path d="M16 10.5V15a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h4.5M8 12l.6-2.6L16 2l2 2-7.4 7.4z"/>',
  search:'<circle cx="8.5" cy="8.5" r="5.5"/><path d="m13 13 4 4"/>', share:'<path d="M10 12.5V2.5M6.8 5.5 10 2.4l3.2 3.1M6.5 8.5H5V17h10V8.5h-1.5"/>', save:'<path d="M10 2.5v10M6.8 9.6l3.2 3.1 3.2-3.1M4 13v4h12v-4"/>',
  info:'<circle cx="10" cy="10" r="7.5"/><path d="M10 9v4.8M10 6.2v.1"/>', cube:'<path d="m10 2.3 6.8 3.8v7.8L10 17.7l-6.8-3.8V6.1zM3.4 6.2 10 10l6.6-3.8M10 10v7.5"/>', ratio:'<rect x="2.5" y="5" width="15" height="10" rx="2"/>',
  tune:'<path d="M3 6h7M14 6h3M3 14h3M10 14h7"/><circle cx="12" cy="6" r="2"/><circle cx="8" cy="14" r="2"/>', check:'<path d="m4 10.5 4 4 8-9"/>', plus:'<path d="M10 3.5v13M3.5 10h13"/>', back:'<path d="m12.5 4.5-5.5 5.5 5.5 5.5"/>', right:'<path d="m8 5 5 5-5 5"/>',
  gear:'<circle cx="10" cy="10" r="3"/><path d="M10 2.5v2.2M10 15.3v2.2M2.5 10h2.2M15.3 10h2.2M4.7 4.7l1.6 1.6M13.7 13.7l1.6 1.6M15.3 4.7l-1.6 1.6M6.3 13.7l-1.6 1.6"/>'
};
const icon = n => `<svg class="i" viewBox="0 0 20 20" aria-hidden="true">${P[n]}</svg>`;
// Small papercut eye: closed while the Engine is off, open while it is on.
const glyph = (p, w = 26) => { const y = 205 - 235 * p, id = "g" + w + Math.round(p * 10);
  return `<svg class="glyph" width="${w}" height="${Math.round(w * .62)}" viewBox="14 -2 292 181" aria-hidden="true"><defs><clipPath id="${id}"><path d="M28 100Q160 -30 292 100Q160 205 28 100Z"/></clipPath></defs>
   <g clip-path="url(#${id})"><path d="M0 0h320v216H0z" fill="#FDDCA6"/><circle cx="160" cy="92" r="46" fill="#E58672"/><circle cx="160" cy="92" r="21" fill="#1B1C4C"/><path d="M28 100Q160 ${y} 292 100V-60H28Z" fill="#5553B5"/></g>
   <g fill="none" stroke="var(--kohl)" stroke-width="${w > 40 ? 11 : 17}" stroke-linecap="round"><path d="M28 100Q160 205 292 100" opacity="${p ? 1 : 0}"/><path d="M28 100Q160 ${y} 292 100"/></g></svg>`; };
const FOX = "A red fox sitting in fresh snow at sunrise, soft light", PEAR = "A green pear on a white ceramic plate, side view, soft daylight";
const history = [{img:"fox-1",p:FOX,m:"FLUX.2 klein",d:"768 × 512",day:"Today"},{img:"fox-4",p:FOX,m:"Z-Image Turbo",d:"768 × 512"},{img:"fox-2",p:FOX,m:"Qwen-Image-2.1 Turbo",d:"768 × 512"},{img:"pear-1",p:PEAR,m:"FLUX.2 klein",d:"256 × 256",day:"Yesterday"},{img:"pear-2",p:PEAR,m:"Z-Image Turbo",d:"256 × 256"}];
const QT = "Research and evaluation use only.", NC = "Mostly non-commercial use.";
const base = () => [
  {id:"k", n:"FLUX.2 klein", line:"Fast, for everyday images", say:"The quickest model. Scenes hold together well, even at the largest size.", t:"9 s", img:"fox-1", gb:16, use:"Commercial use allowed.", lic:"Apache 2.0", words:"Long", here:true},
  {id:"t", n:"Qwen-Image-2.1 Turbo", line:"Lettering and portraits", say:"Good at lettering, portraits and hands. If a pose goes wrong, try another seed.", t:"30 s", img:"fox-2", gb:32.5, use:QT, lic:"Read terms", words:"8,191", here:true, own:true},
  {id:"z", n:"Z-Image Turbo", line:"Fine detail", say:"Fine surfaces and light. Detail can soften near the edges of very large images.", t:"23 s", img:"fox-4", gb:33, use:"Commercial use allowed.", lic:"Apache 2.0", words:"Long", here:true},
  {id:"f", n:"FLUX 3 Image Klein", line:"Lettering and detailed scenes", say:"Describe the whole scene. It follows long descriptions closely.", t:"52 s", img:null, gb:20.3, use:NC, lic:"Read license", words:"8,192", here:true, own:true},
  {id:"q", n:"Qwen-Image-2.1", line:"40 steps, slow", say:"The original 40-step model. Choose Turbo for everyday use.", t:"2 min 15 s", img:null, gb:33.1, use:QT, lic:"Read terms", words:"8,191", here:false, own:true}];
let s, timer;
function start(scene) {
  clearInterval(timer);
  s = {scene, open:!["closed","settings","empty"].includes(scene), page:null, engine:"on", use:"k", models:base(), dl:null, side:null, adv:false};
  const m = id => s.models.find(x => x.id === id);
  if (scene === "off") s.engine = "off";
  if (scene === "detail") s.page = "t";
  if (scene === "missing") { m("z").here = false; m("z").img = null; s.page = "z"; }
  if (scene === "terms") s.page = "q";
  if (scene === "downloading") { m("z").here = false; m("z").img = null; download("z", 42); }
  if (scene === "attention") s.engine = "bad";
  if (scene === "empty") { s.models.forEach(x => { x.here = false; x.img = null; }); s.use = null; s.engine = "off"; }
  render();
}
function download(id, from = 0) {
  s.dl = {id, v:from}; clearInterval(timer);
  timer = setInterval(() => { s.dl.v += 1;
    if (s.dl.v >= 100) { clearInterval(timer); const m = s.models.find(x => x.id === id); m.here = true; s.dl = null; s.use ??= id; }
    render(true); }, 500);
}
const used = () => s.models.filter(m => m.here).reduce((t, m) => t + m.gb, 0);
const ready = () => s.models.filter(m => m.here).length;
const state = () => s.dl ? `Downloading ${Math.round(s.dl.v)} %` : s.engine === "bad" ? "Needs attention" : !ready() ? "Add a model" : s.engine === "on" ? "Engine on" : s.engine === "starting" ? "Starting…" : "Engine off";
const open = () => s.engine === "on" ? 1 : s.engine === "starting" ? .45 : 0;
const thumb = m => m.img ? `<img class="thumb" src="../ui/samples/${m.img}.jpg" alt="">` : `<span class="thumb">${icon("cube")}</span>`;
function row(m) {
  const end = s.dl?.id === m.id ? `<span class="ring" style="--v:${s.dl.v}" role="progressbar" aria-label="Download" aria-valuenow="${Math.round(s.dl.v)}"></span>` : !m.here ? `<span class="pillbtn">Get</span>` : s.use === m.id ? `${icon("check")}` : "";
  const line = s.dl?.id === m.id ? `${(m.gb * s.dl.v / 100).toFixed(1)} of ${m.gb} GB` : m.own && m.id !== "f" ? `${m.line} · research only` : m.line;
  return `<button class="model" data-page="${m.id}" aria-label="${esc(m.n)}, ${m.here ? (s.use === m.id ? "in use" : "ready") : "not on this Mac"}">${thumb(m)}<span class="grow"><b>${m.n}</b><small>${line}</small></span><span class="end num">${m.here && s.dl?.id !== m.id ? m.t : ""}${end}</span></button>`;
}
function list() {
  const here = s.models.filter(m => m.here || s.dl?.id === m.id), more = s.models.filter(m => !here.includes(m));
  const text = {on:["The Engine is on","Ready to create images on this Mac"],off:["The Engine is off","Turns on by itself when you create an image"],starting:["Starting the Engine…","This takes a moment"],bad:["The Engine didn’t answer","Choose it again, or start it once more"]}[s.engine];
  return `<div class="head">${glyph(open(), 56)}<div class="grow"><h2>${text[0]}</h2><p>${text[1]}</p></div>${s.engine === "bad" ? `<button class="btn small" data-act="retry">Try Again</button>` : `<input class="switch" type="checkbox" role="switch" aria-label="Engine" data-act="power" ${s.engine === "off" ? "" : "checked"} ${s.engine === "starting" ? "disabled" : ""}>`}</div>
   <div class="scroll">${here.length ? `<h3>On this Mac</h3>${here.map(row).join("")}` : ""}${more.length ? `<h3>${here.length ? "More models" : "Choose your first model"}</h3>${more.map(row).join("")}` : ""}</div>
   <div class="foot"><span class="num">${ready() ? `${used().toFixed(0)} GB used · ` : ""}147 GB free</span><span class="push"><button class="tb" data-act="link" title="Add from Link" aria-label="Add from Link">${icon("plus")}</button><button class="tb" data-act="settings" title="Settings" aria-label="Settings">${icon("gear")}</button></span></div>`;
}
function detail(m) {
  const busy = s.dl?.id === m.id;
  const hero = `<div class="hero ${m.img ? "" : "plain"}">${m.img ? `<img src="../ui/samples/${m.img}.jpg" alt="Your latest image with ${m.n}">` : `<div class="blank">${icon("cube")}</div>`}<button class="back" data-act="back" aria-label="Back to all models">${icon("back")}</button></div>`;
  let action;
  if (busy) action = `<div class="progress"><div class="bar"><i style="width:${s.dl.v}%"></i></div><div class="quiet num"><span>${(m.gb * s.dl.v / 100).toFixed(1)} of ${m.gb} GB</span><span class="push"><button class="link" data-act="stopdl">Cancel</button></span></div></div>`;
  else if (m.here) action = `<div class="quiet"><span>${m.gb} GB in the shared Hugging Face folder</span><span class="push"><button class="link red" data-act="trash">Remove…</button></span></div><button class="btn ${s.use === m.id ? "" : "primary"} wide" data-act="use" ${s.use === m.id ? "disabled" : ""}>${s.use === m.id ? "In Use" : "Use This Model"}</button>`;
  else if (m.own) action = `<ol class="todo" style="padding:0"><li><i>1</i><span>Read the <a href="#" data-act="noop">model’s terms</a> and check that they fit your use.</span></li><li><i>2</i><span>Copy the download command and run it in Terminal. It needs ${m.gb} GB.</span></li></ol><button class="btn primary wide" data-act="copy">Copy Command</button><p class="cap sec" style="text-align:center;margin-top:8px">The model appears here by itself.</p>`;
  else action = `<button class="btn primary wide" data-act="get">Download · ${m.gb} GB</button><p class="cap sec" style="text-align:center;margin-top:8px">147 GB free on this Mac</p>`;
  return `${hero}<div class="about"><h2>${m.n}</h2><p>${m.say}</p><div class="trio num"><div><b>${m.t}</b><span>for 1024 × 1024</span></div><div><b>QHD</b><span>largest here</span></div><div><b>${m.words}</b><span>${m.words === "Long" ? "prompts welcome" : "prompt tokens"}</span></div></div>
   <div class="quiet"><span>${m.use}</span><a href="#" data-act="noop">${m.lic}</a></div>${action}</div>`;
}
const tb = (ic, label, extra = "") => `<button class="tb" aria-label="${label}" title="${label}" ${extra}>${icon(ic)}</button>`;
function render(quiet) {
  const small = $("#stage").classList.contains("small"), focus = quiet && document.activeElement?.dataset, top = $(".scroll")?.scrollTop;
  const lights = `<span class="lights" aria-hidden="true"><i></i><i></i><i></i></span>`, m = s.models.find(x => x.id === s.use), empty = !ready();
  const side = (s.side ?? !small) ? `<aside class="sidebar" aria-label="History"><div class="side-top">${lights}<button class="tb" data-act="side" aria-label="Hide Sidebar">${icon("sidebar")}</button></div><label class="search">${icon("search")}<input type="search" placeholder="Search" aria-label="Search history"></label><div class="recents">${empty ? "<h3>No images yet</h3>" : history.map((h, i) => `${h.day ? `<h3>${h.day}</h3>` : ""}<button class="row" aria-current="${i === 0}"><img src="../ui/samples/${h.img}.jpg" alt=""><span><b>${h.p}</b><small>${h.m} · ${h.d}</small></span></button>`).join("")}</div></aside>` : "";
  const canvas = empty ? `<div class="empty">${glyph(0, 190)}<h2>Choose your first model</h2><p>FLUX.2 klein is a good start. It needs 16 GB and stays on this Mac.</p><div class="actions"><button class="btn primary" data-act="open">Show Models</button></div></div>` : `<figure style="--r:1.5"><img src="../ui/samples/fox-1.jpg" alt="${FOX}"></figure>`;
  const composer = empty ? "" : `<div class="composer-wrap"><form class="composer"><textarea aria-label="Prompt" placeholder="Describe an image">${FOX}</textarea><div class="controls"><button type="button" class="chip">${icon("cube")}${m?.n ?? "Models"}</button><button type="button" class="chip">${icon("ratio")}3:2 · Small</button><button type="button" class="chip" aria-label="More options">${icon("tune")}</button>${m?.own ? `<span class="terms">${m.use} <a href="#" data-act="noop">Terms</a></span>` : ""}<button type="button" class="btn primary push">Create</button></div></form></div>`;
  $("#window").hidden = s.scene === "settings"; $("#settings").hidden = s.scene !== "settings";
  $("#window").innerHTML = `${side}<div class="content"><header class="toolbar">${side ? "" : `${lights}<span class="group"><button class="tb" data-act="side" aria-label="Show Sidebar">${icon("sidebar")}</button></span>`}<div class="titles"><h1>${empty ? "New Image" : FOX}</h1><p>${empty ? "No models yet" : "FLUX.2 klein · 768 × 512"}</p></div>
   <button class="status" id="status" data-act="toggle" aria-haspopup="dialog" aria-expanded="${s.open}" title="Engine and Models">${s.dl ? `<span class="ring" style="--v:${s.dl.v}"></span>` : glyph(open())}<span class="num ${s.engine === "bad" ? "warn" : ""}">${state()}</span></button>
   <span class="group">${tb("compose","New Image")}</span><span class="group">${tb("share","Share",empty ? "disabled" : "")}${tb("save","Save PNG",empty ? "disabled" : "")}</span><span class="group">${tb("info","Show Details")}</span></header><div class="canvas">${canvas}</div>${composer}</div>`;
  if (s.open) { const el = document.createElement("div"); el.className = "panel"; el.setAttribute("role","dialog"); el.setAttribute("aria-label","Engine and Models"); if (quiet) el.style.animation = "none";
    const d = s.models.find(x => x.id === s.page); el.innerHTML = d ? detail(d) : list(); $("#window").append(el);
    const a = $("#status").getBoundingClientRect(), w = $("#window").getBoundingClientRect(); el.style.left = Math.max(10, Math.min(a.left + a.width / 2 - w.left - 190, w.width - 390)) + "px"; if (top) { const sc = $(".scroll"); if (sc) sc.scrollTop = top; } }
  if (s.scene === "settings") prefs();
  if (focus?.act) $(`[data-act="${focus.act}"]`)?.focus(); else if (focus?.page) $(`[data-page="${focus.page}"]`)?.focus();
}
function prefs() {
  const r = (a, b, act) => `<div class="mrow"><div class="grow">${a}<small>${b}</small></div>${act}</div>`, ch = `<button class="btn small" data-act="noop">Change…</button>`;
  $("#settings").innerHTML = `<header class="toolbar"><span class="lights" aria-hidden="true"><i></i><i></i><i></i></span><h1>Settings</h1></header><div class="body">
   <h2>Engine</h2><div class="card">${r("Resut Engine 0.7.0","~/Resut/engine-0.7.0/resut",ch)}</div>
   <h2>Folders</h2><div class="card">${r("Shared models","Hugging Face folder, also used by other apps · 102 GB",ch)}${r("Studio’s own models","Standard location",ch)}</div>
   <h2>History</h2><div class="card">${r("128 images","Images you saved stay where they are",`<button class="btn small red" data-act="noop">Clear…</button>`)}</div>
   <h2></h2><div class="card"><button class="mrow link" style="width:100%;color:inherit;text-decoration:none" data-act="adv" aria-expanded="${s.adv}">${s.adv ? `<span style="transform:rotate(90deg)">${icon("right")}</span>` : icon("right")} Advanced</button>${s.adv ? r("Memory limit","Automatic, three quarters of this Mac’s memory",ch) + r("Engine data","Standard location",ch) + r("Engine runtime","Standard location",ch) : ""}</div></div>`;
}
function ask(title, text, yes, done) {
  const l = $("#sheet-layer"); l.hidden = false;
  l.innerHTML = `<div class="sheet" role="alertdialog" aria-label="${title}"><h2>${title}</h2><p>${text}</p><div class="actions"><button class="btn" id="no">Cancel</button><button class="btn red" id="yes">${yes}</button></div></div>`;
  const shut = () => { l.hidden = true; $("#status")?.focus(); }; $("#no").onclick = shut; $("#yes").onclick = () => { shut(); done(); }; $("#no").focus();
}
document.addEventListener("click", e => {
  const b = e.target.closest("[data-act],[data-page]");
  if (!b) { if (s.open && !e.target.closest(".panel,.demo-bar,#sheet-layer")) { s.open = false; render(); } return; }
  if (b.tagName === "A") e.preventDefault();
  if (b.dataset.page) { s.page = b.dataset.page; render(); $(".back")?.focus(); return; }
  const m = s.models.find(x => x.id === s.page);
  ({toggle() { s.open = !s.open; s.page = null; render(); $(s.open ? ".panel button,.panel input" : "#status")?.focus(); }, open() { s.open = true; render(); }, back() { const id = s.page; s.page = null; render(true); $(`[data-page="${id}"]`)?.focus(); },
    side() { s.side = !(s.side ?? !$("#stage").classList.contains("small")); render(true); }, power() { if (s.engine === "on") s.engine = "off"; else { s.engine = "starting"; setTimeout(() => { s.engine = "on"; render(true); }, 900); } render(true); },
    retry() { s.engine = "starting"; render(true); setTimeout(() => { s.engine = "on"; render(true); }, 900); }, use() { s.use = m.id; render(true); }, get() { download(m.id); render(true); }, stopdl() { clearInterval(timer); s.dl = null; render(true); },
    trash() { ask(`Move ${m.n} to the Trash?`, "Other apps may use these files too. You can put them back from the Trash.", "Move to Trash", () => { m.here = false; m.img = null; if (s.use === m.id) s.use = s.models.find(x => x.here)?.id ?? null; render(); }); },
    copy() { b.textContent = "Copied"; setTimeout(() => render(true), 1200); }, settings() { $("#scene").value = "settings"; start("settings"); }, adv() { s.adv = !s.adv; render(true); }, noop() {}, link() { ask("Add from Link", "Paste a Hugging Face link to a supported model. (Same sheet as today.)", "Check Link", () => {}); }}[b.dataset.act])?.();
});
document.addEventListener("keydown", e => { if (e.key !== "Escape") return; if (!$("#sheet-layer").hidden) return $("#no").click(); if (s.page) { s.page = null; render(); } else if (s.open) { s.open = false; render(); $("#status").focus(); } });
const q = new URLSearchParams(location.search), stage = $("#stage");
const theme = d => { stage.dataset.theme = d ? "dark" : "light"; $("#theme").textContent = d ? "Light" : "Dark"; };
$("#theme").onclick = () => theme(stage.dataset.theme === "light");
$("#scene").onchange = e => start(e.target.value);
$("#frame").onchange = e => { stage.classList.toggle("small", e.target.value === "small"); s.side = null; render(); };
theme(q.get("theme") === "dark"); if (q.get("frame") === "small") { stage.classList.add("small"); $("#frame").value = "small"; }
$("#scene").value = q.get("scene") || "panel"; start($("#scene").value);
})();
