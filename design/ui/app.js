/* Offline design draft with sample data. No Engine, files or network. */
(() => {
"use strict";
const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
const esc = s => String(s).replace(/[&<>"]/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"}[c]));
const P = { // rough stand-ins for SF Symbols
  sidebar:'<rect x="2" y="3.5" width="16" height="13" rx="3"/><path d="M7.5 3.5v13"/>', compose:'<path d="M16 10.5V15a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h4.5M8 12l.6-2.6L16 2l2 2-7.4 7.4z"/>',
  search:'<circle cx="8.5" cy="8.5" r="5.5"/><path d="m13 13 4 4"/>', share:'<path d="M10 12.5V2.5M6.8 5.5 10 2.4l3.2 3.1M6.5 8.5H5V17h10V8.5h-1.5"/>', save:'<path d="M10 2.5v10M6.8 9.6l3.2 3.1 3.2-3.1M4 13v4h12v-4"/>',
  info:'<circle cx="10" cy="10" r="7.5"/><path d="M10 9v4.8M10 6.2v.1"/>', cube:'<path d="m10 2.3 6.8 3.8v7.8L10 17.7l-6.8-3.8V6.1zM3.4 6.2 10 10l6.6-3.8M10 10v7.5"/>', ratio:'<rect x="2.5" y="5" width="15" height="10" rx="2"/>',
  tune:'<path d="M3 6h7M14 6h3M3 14h3M10 14h7"/><circle cx="12" cy="6" r="2"/><circle cx="8" cy="14" r="2"/>', warn:'<path d="M10 3 18 16.5H2zM10 8.3v3.6M10 14.2v.1"/>', check:'<path d="m4 10.5 4 4 8-9"/>', down:'<path d="m5 8 5 5 5-5"/>',
  plus:'<path d="M10 3.5v13M3.5 10h13"/>', more:'<path d="M5 10h.1M10 10h.1M15 10h.1" stroke-width="2.6"/>', swap:'<path d="M3 7h13l-3-3M17 13H4l3 3"/>', gear:'<circle cx="10" cy="10" r="3"/><path d="M10 2.5v2.2M10 15.3v2.2M2.5 10h2.2M15.3 10h2.2M4.7 4.7l1.6 1.6M13.7 13.7l1.6 1.6M15.3 4.7l-1.6 1.6M6.3 13.7l-1.6 1.6"/>', disk:'<rect x="2.5" y="6" width="15" height="8" rx="2.5"/><path d="M14 10h.1"/>', x:'<path d="m5 5 10 10M15 5 5 15"/>'
};
const icon = n => `<svg class="i" viewBox="0 0 20 20" aria-hidden="true">${P[n]}</svg>`;
const FOX = "A red fox sitting in fresh snow at sunrise, soft light", PEAR = "A green pear on a white ceramic plate, side view, soft daylight";
const history = [
  {id:1,day:"Today",img:"fox-1",p:FOX,model:"FLUX.2 klein",prec:"4-bit",w:768,h:512,time:"13 s",seed:"22b618cc4c7ad910"},
  {id:2,day:"Today",img:"fox-2",p:FOX,model:"FLUX.2 klein",prec:"8-bit",w:768,h:512,time:"15 s",seed:"3180c94eb33db77c"},
  {id:3,day:"Today",img:"fox-4",p:FOX,model:"Z-Image Turbo",prec:"Full",w:768,h:512,time:"30 s",seed:"02567ed89170f1e3"},
  {id:4,day:"Yesterday",img:"pear-1",p:PEAR,model:"FLUX.2 klein",prec:"Full",w:256,h:256,time:"9 s",seed:"000000000000002a"},
  {id:5,day:"Yesterday",img:"pear-2",p:PEAR,model:"Z-Image Turbo",prec:"Full",w:256,h:256,time:"21 s",seed:"000000000000002a"}];
const SIZES = {"1:1":[[512,512],[768,768],[1024,1024],[1536,1536]],"4:3":[[640,480],[1024,768],[1280,960],[1600,1200]],"3:4":[[480,640],[768,1024],[960,1280],[1200,1600]],"3:2":[[768,512],[1152,768],[1536,1024],[1920,1280]],"2:3":[[512,768],[768,1152],[1024,1536],[1280,1920]],"16:9":[[640,368],[1280,720],[1536,864],[1920,1088]],"9:16":[[368,640],[720,1280],[864,1536],[1088,1920]]};
const STEP = ["S","M","L","XL"], STEPNAME = ["Small","Medium","Large","Extra large"];
const fresh = () => ({scene:"result",sel:1,prompt:FOX,model:"FLUX.2 klein",prec:"4-bit",ratio:"3:2",size:0,custom:null,steps:"",seed:"",lock:false,side:null,inspect:false,pop:null,progress:0,busy:false,engine:"on",query:"",pane:"engine",
  models:{"FLUX.2 klein":{note:"Fast. Good for trying out ideas.",parts:{Full:[14.1,1],"8-bit":[10.6,1],"4-bit":[8.8,1]}},"Z-Image Turbo":{note:"Slower, with finer detail.",parts:{Full:[20.3,1],"8-bit":[13.4,0],"4-bit":[10.1,0]}}},job:null});
let s = fresh(), timer = null, sheetReturn = null;
const win = $("#window"), aux = $("#aux"), layer = $("#sheet-layer"), stage = $("#stage");
const small = () => stage.classList.contains("small");
const dims = () => s.custom || SIZES[s.ratio][s.size];
const tooBig = () => dims()[0] * dims()[1] > 1536 * 1536 * .99;
const current = () => history.find(h => h.id === s.sel);

// Papercut eyelid: p = 0 closed, 1 open. Geometry follows tools/app-icon.swift in spirit.
function eye(p) {
  const y = 205 - 235 * p, q = (a, b) => `M28 100Q160 ${a} 292 100`;
  const at = t => { const u = 1 - t; return [u*u*28 + 2*u*t*160 + t*t*292, u*u*100 + 2*u*t*y + t*t*100]; };
  const lash = (t, ang, len) => { const [x, yy] = at(t), k = 1 - 2 * p; return `<path d="M${x} ${yy}l${Math.sin(ang)*len} ${Math.cos(ang)*len*k}" stroke="var(--kohl)" stroke-width="10"/>`; };
  return `<svg class="eye" viewBox="0 0 320 216" role="img" aria-label="${p ? "Opening eye" : "Closed eye"}"><defs>
   <clipPath id="lens"><path d="${q(-30)}Q160 205 28 100Z"/></clipPath><linearGradient id="sand" x2="0" y2="1"><stop stop-color="#FFE7BC"/><stop offset="1" stop-color="#FBC98A"/></linearGradient>
   <linearGradient id="lid" x2="0" y2="1"><stop stop-color="#33357F"/><stop offset="1" stop-color="#5E5BBE"/></linearGradient>
   <filter id="cut" x="-20%" y="-20%" width="140%" height="150%"><feDropShadow dy="4" stdDeviation="5" flood-color="#0A0820" flood-opacity=".38"/></filter></defs>
   <g clip-path="url(#lens)"><path d="M0 0h320v216H0z" fill="url(#sand)"/><circle cx="160" cy="92" r="44" fill="#E58672" filter="url(#cut)"/><circle cx="160" cy="92" r="20" fill="#1B1C4C"/>
    <path d="M0 108Q160 205 320 108V216H0Z" fill="#F3A978" filter="url(#cut)"/><path d="M28 100Q160 ${y} 292 100V-60H28Z" fill="url(#lid)" filter="url(#cut)"/><path d="M28 60Q160 ${y-72} 292 60V-60H28Z" fill="#282A6E" filter="url(#cut)"/></g>
   <g fill="none" stroke-linecap="round" filter="url(#cut)">${lash(.2,-.62,34)}${lash(.33,-.36,36)}
    <path d="${q(205)}" stroke="var(--kohl)" stroke-width="8" opacity="${p}"/><path d="${q(y)}" stroke="var(--kohl)" stroke-width="10"/>
    <path d="M${150} 150q-6 34 -4 56q12 -24 22 -56z" fill="var(--kohl)" stroke="var(--kohl)" stroke-width="3"/><path d="M196 146c10 34 30 56 52 56 24 0 30-30 10-34-14-2-18 16-6 18" stroke="var(--kohl)" stroke-width="9"/></g></svg>`;
}
const chip = (id, ic, text, label, warn) => `<button class="chip" data-pop="${id}" aria-haspopup="true" aria-expanded="${s.pop === id}" aria-label="${label}">${icon(ic)}<span class="${warn ? "warn" : ""}">${esc(text)}</span></button>`;
const tb = (act, ic, label, extra = "") => `<button class="tb" data-act="${act}" aria-label="${label}" title="${label}" ${extra}>${icon(ic)}</button>`;

function sidebar() {
  const thumbs = $("#thumbs").checked, hits = history.filter(h => h.p.toLowerCase().includes(s.query.toLowerCase()));
  let day = "";
  const rows = s.scene === "firstrun" || s.scene === "nomodel" ? `<h3>No images yet</h3>` : hits.length ? hits.map(h => {
    const head = h.day !== day ? `<h3>${day = h.day}</h3>` : "";
    return `${head}<button class="row" data-id="${h.id}" aria-current="${h.id === s.sel && !s.busy}">${thumbs ? `<img src="samples/${h.img}.jpg" alt="">` : ""}<span><b>${esc(h.p)}</b><small>${h.model} · ${h.w} × ${h.h}</small></span></button>`;
  }).join("") : `<h3>No matches</h3>`;
  return `<aside class="sidebar" aria-label="History"><div class="side-top"><span class="lights" aria-hidden="true"><i></i><i></i><i></i></span>${tb("side","sidebar","Hide Sidebar")}</div>
    <label class="search">${icon("search")}<input type="search" id="query" placeholder="Search" aria-label="Search history" value="${esc(s.query)}"></label><div class="recents">${rows}</div></aside>`;
}
function canvas() {
  if (s.scene === "firstrun") return `<div class="empty">${eye(0)}<h2>Connect the Resut Engine</h2><p>The Engine creates your images on this Mac. Studio is its window.</p>
    <ol class="steps" style="list-style:none;padding:0"><li><i>1</i><span>Build the Engine by following its guide.</span></li><li><i>2</i><span>Choose the finished <b>resut</b> file.</span></li></ol><div class="actions"><button class="btn" data-act="noop">Open Guide</button><button class="btn primary" data-act="connect">Choose Engine…</button></div></div>`;
  if (s.scene === "nomodel") return `<div class="empty">${eye(0)}<h2>Add your first model</h2><p>FLUX.2 klein is a good start. It needs about 25 GB during setup and stays on this Mac.</p><div class="actions"><button class="btn primary" data-act="models">Choose a Model…</button></div></div>`;
  if (s.busy) return `<div class="empty" id="working"><div id="eyebox">${eye(s.progress)}</div><h2 id="stagename">${stageName()}</h2><p class="num" id="eta">${eta()}</p><div class="bar" role="progressbar" aria-label="Image progress" aria-valuemin="0" aria-valuemax="100" aria-valuenow="${Math.round(s.progress*100)}"><i style="width:${s.progress*100}%"></i></div></div>`;
  const h = current();
  return h ? `<figure style="--r:${h.w / h.h}"><img src="samples/${h.img}.jpg" alt="${esc(h.p)}" draggable="true" title="Drag to save a PNG"></figure>` : `<div class="empty">${eye(0)}<h2>What would you like to see?</h2><p>Describe it below. Everything is created on this Mac.</p></div>`;
}
const stageName = () => s.progress < .12 ? (s.engine === "off" ? "Starting the Engine" : "Getting ready") : s.progress < .9 ? `Step ${Math.min(4, Math.ceil((s.progress - .12) / .195))} of 4` : "Finishing";
const eta = () => `${Math.floor(s.progress * 13)} s`;
function composer() {
  if (s.scene === "firstrun" || s.scene === "nomodel") return "";
  const [w, h] = dims(), label = s.custom ? `${w} × ${h}` : `${s.ratio} · ${STEPNAME[s.size]}`;
  return `<div class="composer-wrap">${s.scene === "error" ? `<div class="notice" role="alert">${icon("warn")}<span><b>This image is too large right now.</b><br><span class="sec">1536 × 1024 needs more free memory.</span></span><button class="btn small" data-act="fit">Use 1152 × 768</button></div>` : ""}
   <form class="composer" id="composer"><textarea id="prompt" aria-label="Prompt" placeholder="Describe an image" ${s.busy ? "readonly" : ""}>${esc(s.prompt)}</textarea>
   <div class="controls">${chip("model","cube",`${s.model} · ${s.prec}`,"Model and precision")}${chip("size","ratio",label,"Aspect ratio and size",tooBig())}${chip("options","tune",s.lock ? "Seed kept" : "","More options")}
   ${s.busy ? `<button type="button" class="btn push" data-act="cancel">Cancel</button>` : `<button class="btn primary push" title="Return or ⌘ Return" ${s.prompt.trim() ? "" : "disabled"}>Create</button>`}</div></form></div>`;
}
function inspector() {
  const h = current(); if (!s.inspect) return "";
  if (!h || s.busy) return `<aside class="inspector" aria-label="Details"><h2>Details</h2><p class="sec">Details appear when the image is finished.</p></aside>`;
  const kv = (a, b) => `<div class="kv"><span>${a}</span><span class="num">${b}</span></div>`;
  return `<aside class="inspector" aria-label="Details"><h2>Details</h2><p>${esc(h.p)}</p><h3>Image</h3>${kv("Model",h.model)}${kv("Precision",h.prec)}${kv("Size",`${h.w} × ${h.h}`)}${kv("Seed",h.seed)}
   <div class="stack"><button class="btn small" data-act="reuse">Use These Settings</button></div><h3>Performance</h3>${kv("Total time",h.time)}${kv("Peak memory","14.2 GB")}
   <h3>Reproduce</h3><div class="stack"><button class="btn small" data-act="copy">Copy Command</button><button class="btn small" data-act="copy">Copy Request</button></div>
   <h3></h3><details><summary>Technical details</summary>${kv("Engine","0.1.0 · Standard")}${kv("Commit","5915b77")}${kv("Estimated peak","15.0 GB")}${kv("Image checksum","16b9e38f…")}</details></aside>`;
}
function subtitle() {
  if (s.scene === "firstrun") return "No Engine connected"; if (s.busy) return "Creating image"; const h = current();
  return h && s.scene !== "error" ? `${h.model} · ${h.w} × ${h.h}` : "Ready";
}
function render(focus) {
  const keep = focus ?? document.activeElement?.id, showSide = s.side ?? !small(), h = current(), img = h && !s.busy && s.scene !== "firstrun" && s.scene !== "nomodel";
  win.innerHTML = `${showSide ? sidebar() : ""}<div class="content"><header class="toolbar">${showSide ? "" : `<span class="lights" aria-hidden="true"><i></i><i></i><i></i></span><span class="group">${tb("side","sidebar","Show Sidebar")}</span>`}
   <div class="titles"><h1>${s.busy || !img ? "New Image" : esc(h.p.split(/[ ,]+/).slice(1,3).join(" ").replace(/^./, c => c.toUpperCase()))}</h1><p>${subtitle()}</p></div>
   <span class="group">${tb("new","compose","New Image",s.busy ? "disabled" : "")}</span><span class="group">${tb("copy","share","Share",img ? "" : "disabled")}${tb("save","save","Save PNG",img ? "" : "disabled")}</span><span class="group">${tb("inspect","info",s.inspect ? "Hide Details" : "Show Details",`aria-pressed="${s.inspect}"`)}</span></header>
   <div class="canvas">${canvas()}</div>${composer()}</div>${inspector()}`;
  aux.hidden = !["models","settings"].includes(s.scene); win.hidden = !aux.hidden;
  if (s.scene === "models") models(); if (s.scene === "settings") settings();
  if (s.pop) popover();
  if (keep) { const el = document.getElementById(keep); if (el && el !== document.activeElement) { el.focus(); if (el.setSelectionRange && el.type !== "checkbox") el.setSelectionRange(el.value.length, el.value.length); } }
}
function popover() {
  const anchor = $(`[data-pop="${s.pop}"]`, win); if (!anchor) return;
  const el = document.createElement("div"); el.className = "pop"; el.id = "pop"; el.setAttribute("role", "dialog");
  if (s.pop === "model") { el.classList.add("menu"); el.innerHTML = Object.entries(s.models).map(([m, v]) => `<h3>${m}</h3>` + Object.entries(v.parts).filter(x => x[1][1]).map(([p]) => `<button data-model="${m}" data-prec="${p}"><span class="tick">${s.model === m && s.prec === p ? "✓" : ""}</span>${p === "Full" ? "Full quality" : p}</button>`).join("")).join("") + `<hr><button data-act="models"><span class="tick"></span>Manage Models…</button>`; }
  if (s.pop === "size") { const [w, h] = dims();
    el.innerHTML = `<h3>Aspect ratio</h3><div class="ratios">${Object.keys(SIZES).map(r => { const [a, b] = r.split(":"), k = 22 / Math.max(a, b); return `<button class="ratio" data-ratio="${r}" aria-pressed="${!s.custom && r === s.ratio}"><span><i style="width:${a*k}px;height:${b*k}px"></i></span>${r}</button>`; }).join("")}</div>
    <h3>Size</h3><div class="seg">${STEP.map((x, i) => `<button data-size="${i}" aria-label="${STEPNAME[i]}" aria-pressed="${!s.custom && i === s.size}">${x}</button>`).join("")}</div>
    <div class="line" style="margin-top:8px"><span class="sec">Pixels</span><span style="display:flex;gap:5px;align-items:center"><input type="text" class="dim num" id="dw" aria-label="Width" value="${w}"> × <input type="text" class="dim num" id="dh" aria-label="Height" value="${h}"><button class="btn small" style="padding:0 6px" data-act="swap" aria-label="Swap width and height">${icon("swap")}</button></span></div>
    ${tooBig() ? `<p class="cap" style="color:var(--warn);margin-top:8px">May be too large for the memory available now.</p>` : ""}`; }
  if (s.pop === "options") el.innerHTML = `<div class="line"><label for="steps">Steps</label><input type="text" id="steps" class="num" placeholder="Automatic" value="${esc(s.steps)}"></div><div class="line"><label for="lock">Keep the same seed</label><input class="switch" type="checkbox" role="switch" id="lock" ${s.lock ? "checked" : ""}></div>
    ${s.lock ? `<div class="line"><label for="seed">Seed</label><input type="text" id="seed" class="num" style="width:150px" value="${esc(s.seed || current()?.seed || "22b618cc4c7ad910")}"></div>` : ""}<p class="cap sec" style="margin-top:6px">The same seed and settings give the same image again.</p>`;
  win.append(el);
  const a = anchor.getBoundingClientRect(), b = win.getBoundingClientRect();
  el.style.left = Math.max(10, Math.min(a.left - b.left, b.width - el.offsetWidth - 10)) + "px"; el.style.bottom = b.bottom - a.top + 8 + "px";
  if (!el.contains(document.activeElement)) $("button,input", el)?.focus({preventScroll:true});
}
function models() {
  const gb = Object.values(s.models).flatMap(m => Object.values(m.parts)).reduce((t, [g, on]) => t + g * on, 0);
  aux.setAttribute("aria-label", "Models");
  aux.innerHTML = `<header class="toolbar"><span class="lights" aria-hidden="true"><i></i><i></i><i></i></span><div class="titles"><h1>Models</h1><p>${gb.toFixed(0)} GB used · 60 GB free</p></div><span class="group">${tb("link","plus","Add from Link")}</span></header><div class="body"><h2>For Resut</h2>
  ${Object.entries(s.models).map(([m, v]) => `<div class="card"><div class="mrow"><div class="grow"><strong>${m}</strong><br><span class="sec">${v.note}</span></div></div>${Object.entries(v.parts).map(([p, [g, on]]) => { const job = s.job && s.job.m === m && s.job.p === p;
    return `<div class="mrow"><span class="grow">${p === "Full" ? "Full quality" : p}</span><span class="sec num">${g.toFixed(1)} GB</span>${job ? `<span class="mini" role="progressbar" aria-label="Installing" aria-valuenow="${Math.round(s.job.v*100)}"><i style="width:${s.job.v*100}%"></i></span><button class="btn small" data-act="stopjob">Cancel</button>` : on ? `<span class="ok">${icon("check")}Installed</span><button class="btn small" data-remove="${m}|${p}" aria-label="Remove ${m} ${p}">Remove…</button>` : `<button class="btn small" data-get="${m}|${p}" ${s.job ? "disabled" : ""}>Install…</button>`}</div>`; }).join("")}</div>`).join("")}
  <h2>Other models on this Mac</h2><div class="card"><details ${s.others ? "open" : ""} id="others"><summary class="mrow"><span class="grow">From other apps, in your Hugging Face cache</span><span class="sec num">177 GB</span></summary>${[["Qwen4 35B","Language model",88.3],["Qwen3.8 27B","Language model",29.5],["flint","Language model",25]].map(([n, k, g]) => `<div class="mrow"><span class="grow off">${n}<br><span class="sec cap">${k}, can’t create images</span></span><span class="sec num">${g.toFixed(1)} GB</span><button class="btn small" data-trash="${n}|${g}">Move to Trash…</button></div>`).join("")}</details></div></div>`;
}
function settings() {
  aux.setAttribute("aria-label", "Settings"); const row = (a, b) => `<div class="mrow"><span class="grow">${a}</span>${b}</div>`;
  aux.innerHTML = `<header class="toolbar" style="border:0"><span class="lights" aria-hidden="true"><i></i><i></i><i></i></span><div class="titles"><h1>${s.pane === "engine" ? "Engine" : "Storage"}</h1></div></header><div class="tabs"><button data-pane="engine" aria-pressed="${s.pane === "engine"}">${icon("gear")}Engine</button><button data-pane="storage" aria-pressed="${s.pane === "storage"}">${icon("disk")}Storage</button></div><div class="body">${s.pane === "engine"
   ? `<div class="card">${row(`Status<br><span class="sec cap">Starts when you create an image and stays on after you quit Studio.</span>`, `<span class="sec">${s.engine === "on" ? "On" : "Off"}</span><button class="btn small" data-act="power">${s.engine === "on" ? "Stop" : "Start"}</button>`)}</div><h2>Connected Engine</h2><div class="card">${row("Version", `<span class="sec">0.1.0 · Standard</span>`)}${row("Location", `<span class="sec">resut-engine/build/target/release</span><button class="btn small" data-act="noop">Change…</button>`)}</div>`
   : `<div class="card">${row(`Resut models<br><span class="sec cap">Standard location</span>`, `<span class="sec num">64 GB</span><button class="btn small" data-act="noop">Change…</button>`)}${row(`Hugging Face cache<br><span class="sec cap">Shared with other apps</span>`, `<span class="sec num">231 GB</span><button class="btn small" data-act="noop">Change…</button>`)}</div><h2>History</h2><div class="card">${row(`200 most recent prompts<br><span class="sec cap">Stays on this Mac</span>`, `<button class="btn small red" data-act="clear">Clear…</button>`)}</div>`}</div>`;
}
function sheet(title, text, ok, run, {field, red} = {}) {
  sheetReturn = document.activeElement; layer.hidden = false;
  layer.innerHTML = `<div class="sheet" role="dialog" aria-modal="true" aria-labelledby="st"><h2 id="st">${esc(title)}</h2><p>${esc(text)}</p>${field ? `<input type="text" id="link" aria-label="Hugging Face link" placeholder="${field}">` : ""}<div class="actions"><button class="btn" data-x="no">Cancel</button><button class="btn ${red ? "red" : "primary"}" data-x="ok">${esc(ok)}</button></div></div>`;
  layer.onclick = e => { const x = e.target.closest("[data-x]")?.dataset.x; if (!x) return; closeSheet(); if (x === "ok") run(); };
  $("input,[data-x=no]", layer).focus();
}
const closeSheet = () => { layer.hidden = true; sheetReturn?.isConnected && sheetReturn.focus(); };
function stop() { clearInterval(timer); timer = null; }
function create(from = 0) {
  stop(); Object.assign(s, {scene:"generating",busy:true,progress:from,pop:null}); $("#scene").value = "generating"; render("prompt");
  timer = setInterval(() => { s.progress += .012; if (s.progress >= 1) { stop(); const [w, h] = dims(), n = history.length + 1;
      history.unshift({id:n,day:"Today",img:/pear/i.test(s.prompt) ? "pear-1" : "fox-3",p:s.prompt.trim(),model:s.model,prec:s.prec,w,h,time:"13 s",seed:s.lock && s.seed ? s.seed : "2ca2884c878dc378"});
      Object.assign(s, {scene:"result",busy:false,sel:n,engine:"on"}); $("#scene").value = "result"; return render("prompt"); }
    $("#eyebox").innerHTML = eye(s.progress); $("#stagename").textContent = stageName(); $("#eta").textContent = eta(); const b = $(".bar"); b.firstChild.style.width = s.progress*100 + "%"; b.setAttribute("aria-valuenow", Math.round(s.progress*100)); }, 90);
}
function show(scene) {
  stop(); const keep = {side:s.side}; s = Object.assign(fresh(), keep, {scene});
  if (scene === "ready") Object.assign(s, {sel:null,prompt:"",engine:"off"});
  if (scene === "error") Object.assign(s, {sel:null,size:2});
  if (scene === "nomodel" || scene === "firstrun") s.sel = null;
  if (scene === "generating") { Object.assign(s, {busy:true,progress:.55,prompt:FOX}); }
  $("#scene").value = scene; render(); 
}
const acts = {
  side:() => { s.side = !(s.side ?? !small()); render(); }, inspect:() => { s.inspect = !s.inspect; render(); }, new:() => { Object.assign(s, {scene:"ready",sel:null,prompt:"",pop:null}); $("#scene").value = "ready"; render("prompt"); },
  cancel:() => { stop(); Object.assign(s, {busy:false,scene:"ready",sel:null}); $("#scene").value = "ready"; render("prompt"); }, fit:() => { s.scene = "ready"; s.size = 1; create(); },
  swap:() => { const [w, h] = dims(), r = s.ratio.split(":").reverse().join(":"); if (!s.custom && SIZES[r]) s.ratio = r; else s.custom = [h, w]; render(); }, models:() => show("models"), connect:() => show("nomodel"), reuse:() => { const h = current(); pick(h); s.lock = true; s.seed = h.seed; render(); },
  power:() => { s.engine = s.engine === "on" ? "off" : "on"; render(); }, stopjob:() => { stop(); s.job = null; render(); }, clear:() => sheet("Clear the history?", "Prompts and settings will be removed. Images you saved stay where they are.", "Clear History", () => {}, {red:true}),
  link:() => sheet("Add from Link", "Paste a Hugging Face link to a model Resut supports.", "Check", () => {}, {field:"https://huggingface.co/…"}), copy(b) { const t = $(".sec,span", b) || b; if (b.classList.contains("btn")) { const o = b.textContent; b.textContent = "Copied"; setTimeout(() => b.textContent = o, 1200); } }, save() {}, noop() {}
};
function pick(h) { Object.assign(s, {prompt:h.p,model:h.model,prec:h.prec}); const r = Object.keys(SIZES).find(k => SIZES[k].some(x => x[0] === h.w && x[1] === h.h)); if (r) { s.custom = null; s.ratio = r; s.size = SIZES[r].findIndex(x => x[0] === h.w); } else s.custom = [h.w, h.h]; }
stage.addEventListener("click", e => {
  const b = e.target.closest("button"); if (!b) { if (s.pop && !e.target.closest("#pop")) { s.pop = null; render(); } return; } const d = b.dataset;
  if (d.x) return;
  if (d.act) { if (s.pop && d.act !== "swap") s.pop = null; return acts[d.act](b); }
  if (d.pop) { e.preventDefault(); if (s.busy) return; s.pop = s.pop === d.pop ? null : d.pop; return render(); }
  if (d.id) { const h = history.find(x => x.id == d.id); if (s.busy) return; pick(h); Object.assign(s, {sel:h.id,scene:"result",pop:null}); $("#scene").value = "result"; render(); return $(`[data-id="${h.id}"]`)?.focus(); }
  if (d.model) { s.model = d.model; s.prec = d.prec; s.pop = null; render(); return $("[data-pop=model]").focus(); }
  if (d.ratio) { s.ratio = d.ratio; s.custom = null; render(); return $(`[data-ratio="${d.ratio}"]`).focus(); }
  if (d.size) { s.size = +d.size; s.custom = null; render(); return $(`[data-size="${d.size}"]`).focus(); }
  if (d.pane) { s.pane = d.pane; return render(); }
  if (d.get) { const [m, p] = d.get.split("|"); return sheet(`Install ${m} in ${p}?`, `Needs ${s.models[m].parts[p][0]} GB. The files are already on this Mac, so nothing is downloaded. The Engine restarts afterwards.`, "Install", () => { s.job = {m,p,v:0}; render(); timer = setInterval(() => { s.job.v += .03; if (s.job.v >= 1) { stop(); s.models[m].parts[p][1] = 1; s.job = null; } models(); }, 120); }); }
  if (d.remove) { const [m, p] = d.remove.split("|"); return sheet(`Remove ${m} in ${p}?`, `Frees ${s.models[m].parts[p][0]} GB. You can install it again later.`, "Remove", () => { s.models[m].parts[p][1] = 0; render(); }, {red:true}); }
  if (d.trash) { const [n, g] = d.trash.split("|"); sheet(`Move ${n} to the Trash?`, `Other apps may use these files. The ${g} GB are freed when you empty the Trash.`, "Move to Trash", () => {}, {red:true}); }
});
stage.addEventListener("submit", e => { e.preventDefault(); if (s.prompt.trim() && !s.busy) create(); });
stage.addEventListener("input", e => { const t = e.target; if (t.id === "prompt") { s.prompt = t.value; $(".btn.primary", win).disabled = !s.prompt.trim(); } if (t.id === "query") { s.query = t.value; render("query"); } if (t.id === "steps") s.steps = t.value; if (t.id === "seed") s.seed = t.value; });
stage.addEventListener("change", e => { const t = e.target; if (t.id === "lock") { s.lock = t.checked; render("lock"); } if (t.id === "dw" || t.id === "dh") { const n = k => Math.max(256, Math.round((+$(k).value || 512) / 16) * 16); s.custom = [n("#dw"), n("#dh")]; render(t.id); } });
document.addEventListener("keydown", e => {
  if (e.key === "Escape") { if (!layer.hidden) return closeSheet(); if (s.pop) { const p = s.pop; s.pop = null; render(); $(`[data-pop="${p}"]`)?.focus(); } }
  if (e.target.id === "prompt" && e.key === "Enter" && !e.shiftKey && !e.altKey) { e.preventDefault(); $("#composer").requestSubmit(); }
  if (s.pop === "model" && /Arrow(Up|Down)/.test(e.key)) { e.preventDefault(); const b = $$("#pop button"), i = b.indexOf(document.activeElement); b[(i + (e.key === "ArrowDown" ? 1 : b.length - 1)) % b.length].focus(); }
  if (!layer.hidden && e.key === "Tab") { const f = $$("input,button", layer), i = f.indexOf(document.activeElement); e.preventDefault(); f[(i + (e.shiftKey ? f.length - 1 : 1)) % f.length].focus(); }
});
$("#scene").onchange = e => show(e.target.value);
$("#frame").onchange = e => { stage.classList.toggle("small", e.target.value === "small"); s.side = null; render(); };
$("#thumbs").onchange = () => render();
const theme = t => { stage.dataset.theme = t; $("#theme").textContent = t === "dark" ? "Light" : "Dark"; };
$("#theme").onclick = () => theme(stage.dataset.theme === "dark" ? "light" : "dark");
const q = new URLSearchParams(location.search); theme(q.get("theme") === "dark" ? "dark" : "light"); if (q.get("frame") === "small") { stage.classList.add("small"); $("#frame").value = "small"; }
show($$("#scene option").some(o => o.value === q.get("scene")) ? q.get("scene") : "result");
})();
