/* eMathica Documentation Dashboard —— 原生 JavaScript（无框架，只读视图）
 * 数据唯一来源：../Generated/dashboard-data.json（GENERATED，禁止手改）。
 *
 * 信息架构（Phase 6.2）：Knowledge Map / Development / Issues & Decisions 三主 Tab。
 * 布局（Phase 6.2.1）：Centered Radial / Hub-and-Spoke Knowledge Map。
 *   - eMathica 位于视觉中心；Category 按加权极角环绕分布（重分类占更大弧段）；
 *     Development Nodes 沿各自射线向外展开。
 *   - 窄屏（<640px）自动回退为 tree/group 布局；均为 auto layout，无 zoom/pan。
 *   - 节点颜色 = 当前版本进度（红→黄→绿连续插值）；点击节点 → 详情 + 依赖线（不重排地图）。
 *   - 依赖语义：箭头指向依赖者/消费者；默认隐藏，选中节点后显示。
 */
'use strict';

const DATA_URL = '../Generated/dashboard-data.json';
const DOC_PREFIX = '../';

let DATA = null;

/* ---------- utils ---------- */
function el(tag, cls, text) {
  const n = document.createElement(tag);
  if (cls) n.className = cls;
  if (text !== undefined) n.textContent = text;
  return n;
}
function esc(s) {
  return String(s == null ? '' : s).replace(/[&<>"']/g, c => (
    { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]
  ));
}
function link(path, label, newTab = false) {
  const a = el('a', null, label);
  a.href = DOC_PREFIX + path;
  if (newTab) a.target = '_blank';
  return a;
}
function badge(cls, text) { return el('span', 'status-badge ' + cls, text); }
function statusBadge(status) { return badge('s-' + status, status); }
const $ = id => document.getElementById(id);

/* ---------- data access ---------- */
function nodeByModule(name) { return DATA.developmentNodes.find(n => n.module === name); }
function activeTasksOf(module) {
  return DATA.activeTasks.filter(t => t.module === module && t.status === 'Active');
}
function knownIssuesOf(module) {
  const hits = [];
  for (const table of DATA.knownIssues) {
    for (const row of table.rows) {
      if (Object.values(row).some(v => String(v).includes(module))) {
        hits.push({ section: table.section, row });
      }
    }
  }
  return hits;
}
function dependentsOf(module) { return DATA.dependencies.filter(e => e.from === module).map(e => e.to); }
function dependenciesOf(module) { return DATA.dependencies.filter(e => e.to === module).map(e => e.from); }

/* ================================================================
 * Progress Color（连续插值：0% 红 → 50% 黄 → 100% 绿）
 * ================================================================ */
const COLOR_STOPS = [[0, [220, 60, 50]], [50, [240, 190, 50]], [100, [40, 160, 80]]];

function progressColor(p) {
  p = Math.max(0, Math.min(100, p));
  let lo = COLOR_STOPS[0], hi = COLOR_STOPS[COLOR_STOPS.length - 1];
  for (let i = 0; i < COLOR_STOPS.length - 1; i++) {
    if (p >= COLOR_STOPS[i][0] && p <= COLOR_STOPS[i + 1][0]) { lo = COLOR_STOPS[i]; hi = COLOR_STOPS[i + 1]; break; }
  }
  const t = hi[0] === lo[0] ? 0 : (p - lo[0]) / (hi[0] - lo[0]);
  const rgb = lo[1].map((c, i) => Math.round(c + (hi[1][i] - c) * t));
  return `rgb(${rgb.join(',')})`;
}
function nodeTopText(node) {
  return node.currentVersion ? `${node.currentVersion} · ${node.progress}%` : `${node.progress}%`;
}

/* ================================================================
 * Knowledge Map（6.2.1：Centered Radial / Hub-and-Spoke）
 * ================================================================ */
const MAP = { selection: null, selectedVersion: null, mode: 'radial', collapsed: new Set() };
const SVG_NS = 'http://www.w3.org/2000/svg';
const NODE_W = 150, NODE_H = 44, CORE_W = 190, CORE_H = 76;
let KM_RESIZE = null;

function renderKMSummary() {
  const p = DATA.project;
  $('kmSummary').textContent =
    `${p.developmentNodeCount} Development Nodes · ${p.highPriorityCount} High Priority · ` +
    `${p.activeTaskCount} Active Tasks · ${p.blockedCount} Blocked · ${p.adrCount} ADRs`;
}

/* 全部分类（渲染用：标签与节点一次建全，折叠只隐藏不删除） */
function allCategories() {
  const cats = [];
  const seen = new Set();
  DATA.modules.forEach(m => {
    const n = nodeByModule(m.name);
    if (!n) return;
    if (!seen.has(n.category)) { seen.add(n.category); cats.push({ name: n.category, nodes: [] }); }
    cats.find(c => c.name === n.category).nodes.push(n);
  });
  return cats;
}

/* 布局用：全部分类（标签恒有位置），节点仅可见部分（折叠分类 nodes 为空） */
function visibleCategories() {
  const cats = allCategories();
  cats.forEach(c => { if (MAP.collapsed.has(c.name)) c.nodes = []; });
  return cats;
}

function kmContainerWidth() {
  const main = document.querySelector('.km-main');
  return main ? main.clientWidth : 900;
}

/* 布局：返回 { mode, items: [{kind, x, y, module?, cat?}] }
 * 6.2.1B：两层半径模型 —— categoryRadius=R1（明显离开核心），nodeRadius=R1+R2（继续向外）；
 * 节点沿分类方向扇形展开（切线方向铺开），多节点分支占更大弧段。 */
function computeLayout(cats, cw) {
  MAP.mode = cw < 640 ? 'tree' : 'radial';
  const items = [];
  if (MAP.mode === 'radial') {
    const avail = Math.max(cw - 40, 320);
    const baseR = Math.max(190, Math.min(360, avail * 0.24)); // R1：分类层半径（明显离开核心）
    const nodeR = 86;                                         // R2：分类 → 节点径向间距
    const nodeRing = baseR + nodeR;
    // 6.2.1D：加权扇区 —— weight = 1 + (n-1)×0.5（3-node 大扇区、1-node 小扇区，避免过窄/过挤）
    const weights = cats.map(c => Math.max(1, 1 + (Math.max(c.nodes.length, 0) - 1) * 0.5));
    const totalW = weights.reduce((s, x) => s + x, 0) || 1;
    // 扇区边距仅需防止节点中心贴着扇区边界；过大会把多节点分支压挤重叠
    const nodeHalfAng = Math.atan(14 / nodeRing);
    let angle = -Math.PI / 2;
    cats.forEach((cat, ci) => {
      const n = cat.nodes.length;
      const span = (weights[ci] / totalW) * 2 * Math.PI;
      const start = angle, end = angle + span, mid = start + span / 2;
      // 分类标签锚点 = 扇区中点（半径 R1）；折叠分类 nodes 为空仍保留标签
      items.push({ kind: 'cat', cat: cat.name, x: Math.cos(mid) * baseR, y: Math.sin(mid) * baseR });
      // Sector-First：节点在扇区角度范围内沿外环铺开（不越界、不独立绕中心堆放）
      if (n > 0) {
        const usableSpan = Math.max(span - 2 * nodeHalfAng, 0.12);
        const arc = usableSpan * nodeRing;
        const gap = Math.min(NODE_W + 16, Math.max(104, (arc / Math.max(1, n - 1)) * 0.9));
        cat.nodes.forEach((nd, i) => {
          const t = (i - (n - 1) / 2) * gap;
          const a = Math.max(start + nodeHalfAng, Math.min(end - nodeHalfAng, mid + t / nodeRing));
          items.push({ kind: 'node', module: nd.module, x: Math.cos(a) * nodeRing, y: Math.sin(a) * nodeRing });
        });
      }
      angle = end;
    });
  } else {
    // tree / group 回退：核心在上，分类纵向排列，节点水平排列
    let y = CORE_H + 46;
    cats.forEach(cat => {
      const rowW = cat.nodes.length * (NODE_W + 12) - 12;
      let x = -Math.max(rowW, 0) / 2;
      items.push({ kind: 'cat', cat: cat.name, x: 0, y });
      y += 36;
      cat.nodes.forEach(n => {
        items.push({ kind: 'node', module: n.module, x: x + NODE_W / 2, y });
        x += NODE_W + 12;
      });
      y += NODE_H + 30;
    });
  }
  return items;
}

/* 估算分类标签宽度（用于 bbox 与避让；渲染后再以实测连接线校正） */
function labelWidth(catName) {
  return Math.max(64, catName.length * 13 + 46);
}

function renderKnowledgeMap() {
  const layer = $('kmBranchLayer');
  layer.replaceChildren();

  const core = el('button', 'km-core');
  core.id = 'kmCore';
  core.type = 'button';
  core.title = '恢复默认视图';
  core.onclick = resetMap;
  core.append(el('span', 'km-core-name', 'eMathica'));
  core.append(el('span', 'km-core-sub', DATA.project.developmentNodeCount + ' Development Nodes'));
  layer.append(core);

  allCategories().forEach(cat => {
    const lbl = el('button', 'km-cat-label');
    lbl.dataset.cat = cat.name;
    lbl.textContent = `${cat.name} (${cat.nodes.length})`;
    lbl.onclick = () => toggleCategory(cat.name);
    layer.append(lbl);

    cat.nodes.forEach(n => {
      const b = el('button', 'km-node');
      b.dataset.module = n.module;
      b.dataset.cat = cat.name;
      b.style.setProperty('--pc', progressColor(n.progress));
      // 6.2.1C：Foundation 节点标题前加 ◆ Signal（中性蓝灰，不影响 progress 颜色）
      const titleEl = el('span', 'km-node-title');
      if (n.architectureRole === 'foundation') {
        titleEl.append(el('span', 'km-node-signal', '◆'), document.createTextNode(' ' + n.title));
      } else {
        titleEl.textContent = n.title;
      }
      b.append(titleEl, el('span', 'km-node-sub', nodeTopText(n)));
      b.onclick = () => selectNode(n.module);
      layer.append(b);
    });
  });

  requestAnimationFrame(() => { relayout(); observeMap(); });
}

/* 布局渲染失败时的防御回退（6.2.1A §10：不静默显示空白） */
function showMapError(msg) {
  console.error('Knowledge Map layout error:', msg);
  const layer = $('kmBranchLayer');
  if (!layer) return;
  layer.replaceChildren();
  const box = el('div', 'panel km-error');
  box.append(el('p', 'km-error-title', 'Knowledge Map could not be rendered.'));
  if (msg) box.append(el('p', 'km-error-msg', 'layout error: ' + msg));
  layer.append(box);
}

/* 重算布局 → 应用到 DOM → 画连接线（分类折叠 / 缩放 / 切换 Tab 时调用） */
function relayout() {
  const km = $('kmContainer');
  const layer = $('kmBranchLayer');
  const core = $('kmCore'); // 核心节点由 renderKnowledgeMap 创建（此前的回归：误用外层局部变量）
  if (!km || !layer || !core) return;
  try {
    const cats = visibleCategories();
    const items = computeLayout(cats, kmContainerWidth());
    for (const it of items) {
      if (!Number.isFinite(it.x) || !Number.isFinite(it.y)) {
        throw new Error(`非有限坐标: ${it.kind} ${it.module || it.cat}`);
      }
    }
    const pos = {};

    // 位置（核心在原点）
    pos.core = { x: 0, y: 0 };
    items.forEach(it => { pos[it.kind === 'cat' ? 'cat:' + it.cat : 'node:' + it.module] = it; });

    // 碰撞轻微外推（3 轮，确定性；最小间距 ≥ 节点宽度，避免 overlap）
    const nodes = items.filter(it => it.kind === 'node');
    const minDist = NODE_W + 8;
    for (let pass = 0; pass < 3; pass++) {
      for (let i = 0; i < nodes.length; i++) {
        for (let j = i + 1; j < nodes.length; j++) {
          const a = nodes[i], b = nodes[j];
          const dx = b.x - a.x, dy = b.y - a.y;
          const dist = Math.hypot(dx, dy);
          if (dist < minDist && dist > 0.01) {
            const push = (minDist - dist) / 2;
            const ux = dx / dist, uy = dy / dist;
            a.x -= ux * push; a.y -= uy * push;
            b.x += ux * push; b.y += uy * push;
          }
        }
      }
    }

    // 标签避让（2 轮，确定性）：分类标签互不重叠（径向/侧向推开）
    const catItems = items.filter(it => it.kind === 'cat');
    for (let pass = 0; pass < 2; pass++) {
      for (let i = 0; i < catItems.length; i++) {
        for (let j = i + 1; j < catItems.length; j++) {
          const a = catItems[i], b = catItems[j];
          const dx = b.x - a.x, dy = b.y - a.y;
          const dist = Math.hypot(dx, dy);
          const need = (labelWidth(a.cat) + labelWidth(b.cat)) / 2 + 14;
          if (dist < need && dist > 0.01) {
            const push = (need - dist) / 2;
            const ux = dx / dist, uy = dy / dist;
            a.x -= ux * push; a.y -= uy * push;
            b.x += ux * push; b.y += uy * push;
          }
        }
      }
    }

    // 估算 bbox（含核心与分类标签）
    const pad = 34;
    let minX = -CORE_W / 2, maxX = CORE_W / 2, minY = -CORE_H / 2, maxY = CORE_H / 2;
    items.forEach(it => {
      const w = it.kind === 'cat' ? labelWidth(it.cat) : NODE_W;
      const h = it.kind === 'cat' ? 32 : NODE_H;
      minX = Math.min(minX, it.x - w / 2); maxX = Math.max(maxX, it.x + w / 2);
      minY = Math.min(minY, it.y - h / 2); maxY = Math.max(maxY, it.y + h / 2);
    });
    const ox = pad - minX, oy = pad - minY;
    km.style.width = (maxX - minX + pad * 2) + 'px';
    km.style.height = (maxY - minY + pad * 2) + 'px';

    const place = (elem, x, y) => {
    elem.style.left = (x + ox) + 'px';
    elem.style.top = (y + oy) + 'px';
    elem.style.transform = 'translate(-50%, -50%)';
    elem.style.display = ''; // 恢复显示（分类展开/重置后节点与标签重新可见）
  };

  place(core, pos.core.x, pos.core.y);
  layer.querySelectorAll('.km-cat-label').forEach(lbl => {
    const p = pos['cat:' + lbl.dataset.cat];
    if (p) place(lbl, p.x, p.y);
    else lbl.style.display = 'none';
  });
  layer.querySelectorAll('.km-node').forEach(b => {
    const p = pos['node:' + b.dataset.module];
    if (p) place(b, p.x, p.y);
    else b.style.display = 'none';
  });

    drawConnectors();
    if (MAP.selection) drawDepLines(MAP.selection);
  } catch (e) {
    showMapError(String(e && e.message ? e.message : e));
  }
}

function observeMap() {
  const main = document.querySelector('.km-main');
  if (!main) return;
  if (KM_RESIZE) KM_RESIZE.disconnect();
  KM_RESIZE = new ResizeObserver(() => {
    relayout();
  });
  KM_RESIZE.observe(main);
  if (document.fonts && document.fonts.ready) {
    document.fonts.ready.then(relayout);
  }
}

/* 层级连接线：eMathica → Category → Node（中性柔和曲线，无箭头） */
function anchor(selector) {
  const km = $('kmContainer');
  const e = document.querySelector(selector);
  if (!e || e.style.display === 'none') return null;
  const kmRect = km.getBoundingClientRect();
  const r = e.getBoundingClientRect();
  return { x: r.left - kmRect.left + r.width / 2, y: r.top - kmRect.top + r.height / 2 };
}

function drawConnectors() {
  const svg = $('kmLines');
  const km = $('kmContainer');
  if (!svg || !km) return;
  const w = km.clientWidth, h = km.clientHeight;
  if (w === 0) return;
  svg.setAttribute('viewBox', `0 0 ${w} ${h}`);
  svg.innerHTML = '';

  const path = (x1, y1, x2, y2, cls) => {
    const p = document.createElementNS(SVG_NS, 'path');
    const mx = (x1 + x2) / 2;
    p.setAttribute('d', `M${x1},${y1} C${mx},${y1} ${mx},${y2} ${x2},${y2}`);
    p.setAttribute('class', cls);
    svg.append(p);
  };

  const core = anchor('#kmCore');
  if (!core) return;
  document.querySelectorAll('.km-cat-label').forEach(lbl => {
    const cat = anchor(`.km-cat-label[data-cat="${lbl.dataset.cat}"]`);
    if (!cat) return;
    path(core.x, core.y, cat.x, cat.y, 'hier-cat');
    if (!MAP.collapsed.has(lbl.dataset.cat)) {
      document.querySelectorAll(`.km-node[data-cat="${lbl.dataset.cat}"]`).forEach(nd => {
        const np = anchor(`.km-node[data-module="${nd.dataset.module}"]`);
        if (np) path(cat.x, cat.y, np.x, np.y, 'hier-node');
      });
    }
  });
}

/* 依赖线：仅选中时显示；箭头指向依赖者/消费者（6.2 §7.3 语义不变） */
function drawDepLines(module) {
  const svg = $('kmDep');
  const km = $('kmContainer');
  if (!svg || !km) return;
  const w = km.clientWidth, h = km.clientHeight;
  if (w === 0) return;
  svg.setAttribute('viewBox', `0 0 ${w} ${h}`);
  svg.innerHTML = '';

  const defs = document.createElementNS(SVG_NS, 'defs');
  const marker = (id, color) => {
    const mk = document.createElementNS(SVG_NS, 'marker');
    mk.setAttribute('id', id);
    mk.setAttribute('viewBox', '0 0 10 10');
    mk.setAttribute('refX', '9'); mk.setAttribute('refY', '5');
    mk.setAttribute('markerWidth', '7'); mk.setAttribute('markerHeight', '7');
    mk.setAttribute('orient', 'auto');
    const p = document.createElementNS(SVG_NS, 'path');
    p.setAttribute('d', 'M0,0 L10,5 L0,10 z');
    p.setAttribute('fill', color);
    mk.append(p);
    defs.append(mk);
  };
  marker('arrowDep', '#5b7fd4');
  marker('arrowDpt', '#3f9d6b');
  svg.append(defs);

  const edge = (fromMod, toMod, cls, markerId) => {
    const a = anchor(`.km-node[data-module="${fromMod}"]`);
    const b = anchor(`.km-node[data-module="${toMod}"]`);
    const core = anchor('#kmCore');
    if (!a || !b) return;
    const p = document.createElementNS(SVG_NS, 'path');
    // 二次贝塞尔：控制点向远离核心方向弓出，避免依赖线穿过中心节点/其他模块
    const mx = (a.x + b.x) / 2, my = (a.y + b.y) / 2;
    let bowX = mx, bowY = my;
    if (core) {
      const vx = mx - core.x, vy = my - core.y;
      const vl = Math.hypot(vx, vy) || 1;
      const bow = Math.min(Math.hypot(b.x - a.x, b.y - a.y), 170) * 0.28;
      bowX = mx + (vx / vl) * bow;
      bowY = my + (vy / vl) * bow;
    }
    p.setAttribute('d', `M${a.x},${a.y} Q${bowX},${bowY} ${b.x},${b.y}`);
    p.setAttribute('class', cls);
    p.style.markerEnd = `url(#${markerId})`;
    svg.append(p);
  };

  DATA.dependencies.forEach(e => {
    if (e.to === module) edge(e.from, module, 'dep-line', 'arrowDep');       // dependency → 选中（箭头指向选中）
    else if (e.from === module) edge(module, e.to, 'dpt-line', 'arrowDpt');  // 选中 → dependent（箭头指向 dependent）
  });
}

function toggleCategory(name) {
  // 6.2.1D：只切换折叠集合；分类标签恒保留（由 relayout 定位），节点隐藏/恢复由 relayout 的 display 处理
  if (MAP.collapsed.has(name)) MAP.collapsed.delete(name); else MAP.collapsed.add(name);
  relayout();
}

function selectNode(module) {
  const node = nodeByModule(module);
  if (!node) return;
  // 6.2.1D：再次点击当前选中节点 → 撤销选择（地图保持稳定，不清折叠态）
  if (MAP.selection === module) { clearSelection(); return; }
  MAP.selection = module;
  MAP.selectedVersion = null;
  const deps = dependenciesOf(module);
  const dpts = dependentsOf(module);
  document.querySelectorAll('.km-node').forEach(b => {
    const m = b.dataset.module;
    b.classList.toggle('sel', m === module);
    b.classList.toggle('dim', m !== module && !deps.includes(m) && !dpts.includes(m));
  });
  drawDepLines(module);
  $('depLegend').classList.remove('hidden');
  showNodeDetail(node);
}

/* 清除选择与依赖 overlay（不清折叠态、不重排布局） */
function clearSelection() {
  MAP.selection = null;
  MAP.selectedVersion = null;
  document.querySelectorAll('.km-node').forEach(b => b.classList.remove('sel', 'dim'));
  $('depLegend').classList.add('hidden');
  const dep = $('kmDep');
  if (dep) dep.innerHTML = '';
  $('nodeDetail').classList.add('hidden');
}

/* 点击中心 eMathica → 恢复默认视图（全部展开 + 无选择 + 无 overlay + 无详情） */
function resetMap() {
  MAP.collapsed.clear();
  clearSelection();
  relayout();
}

/* ================================================================
 * Detail Panel（6.2 §11–14：紧凑头 + 分组 + 可折叠；空节不显示）
 * ================================================================ */
function detailSection(title, bodyBuilder, opts = {}) {
  const { expanded = true, collapsible = true } = opts;
  const sec = el('section', 'dsec');
  const body = el('div', 'dsec-body' + (expanded ? '' : ' hidden'));
  bodyBuilder(body);
  if (!body.firstChild) return null;
  if (collapsible) {
    const hdr = el('button', 'dsec-hdr');
    hdr.append(el('span', 'dsec-title', title), el('span', 'dsec-caret', expanded ? '▾' : '▸'));
    hdr.onclick = () => {
      const open = body.classList.toggle('hidden');
      hdr.querySelector('.dsec-caret').textContent = open ? '▸' : '▾';
    };
    sec.append(hdr, body);
  } else {
    sec.append(el('div', 'dsec-hdr-static', title), body);
  }
  return sec;
}

function showNodeDetail(node) {
  const panel = $('nodeDetail');
  panel.classList.remove('hidden');
  panel.replaceChildren();

  const h = el('h3');
  h.append(node.title, ' ', statusBadge(node.status));
  panel.append(h);
  const meta = el('div', 'node-meta');
  meta.textContent = (node.currentVersion ? `${node.currentVersion} · ` : '') + `${node.progress}% · ${node.priority} Priority`;
  panel.append(meta);
  // 6.2.1C：Foundation 节点在详情轻量标注（Consumer 不显示）
  if (node.architectureRole === 'foundation') {
    panel.append(el('div', 'node-role-tag', 'Foundation Capability'));
  }

  const devBody = b => {
    const dl = el('dl', 'dl');
    dl.append(el('dt', null, 'Status'), el('dd', null, node.status));
    dl.append(el('dt', null, 'Progress'), el('dd', null, node.progress + '%'));
    dl.append(el('dt', null, 'Current Version'), el('dd', null, node.currentVersion || '—'));
    b.append(dl);
    if (node.versions && node.versions.length) {
      b.append(el('div', 'dsub', 'Versions'));
      const vWrap = el('div', 'versions');
      node.versions.forEach(v => {
        const row = el('div', 'vrow' + (v.version === node.currentVersion ? ' vcur' : ''));
        const left = el('span', 'v-name', v.version);
        const right = el('span', 'v-meta', `${v.status} · ${v.progress}%`);
        if (v.version === node.currentVersion) right.append(el('span', 'v-cur-badge', 'CURRENT'));
        row.append(left, right);
        row.onclick = () => {
          MAP.selectedVersion = v.version;
          document.querySelectorAll('.vrow').forEach(r => r.classList.remove('vsel'));
          row.classList.add('vsel');
          const info = el('div', 'vinfo', `V${v.version.replace(/^V/i, '')} — ${v.status} · ${v.progress}%（结构化信息；版本级详情见模块 Development.md）`);
          b.querySelector('.vinfo')?.remove();
          b.append(info);
        };
        vWrap.append(row);
      });
      b.append(vWrap);
    }
  };
  const devSec = detailSection('Development', devBody, { collapsible: false });
  if (devSec) panel.append(devSec);

  const depBody = b => {
    const list = (label, arr) => {
      b.append(el('div', 'dsub', label));
      const ul = el('ul');
      (arr.length ? arr : ['（无）']).forEach(d => {
        const li = el('li');
        li.append(link('Modules/' + d + '/Status.md', d, true));
        ul.append(li);
      });
      b.append(ul);
    };
    list('Dependencies', dependenciesOf(node.module));
    list('Dependents', dependentsOf(node.module));
  };
  const depSec = detailSection('Dependencies', depBody, { expanded: true });
  if (depSec) panel.append(depSec);

  const taskSec = detailSection('Tasks', b => {
    const ul = el('ul');
    const tasks = activeTasksOf(node.module);
    if (tasks.length) tasks.forEach(t => ul.append(el('li', null, t.task)));
    else ul.append(el('li', null, '（无 Active 任务）'));
    b.append(ul);
  }, { expanded: false });
  if (taskSec) panel.append(taskSec);

  const issueSec = detailSection('Issues', b => {
    const ul = el('ul');
    const issues = knownIssuesOf(node.module);
    if (issues.length) issues.forEach(ki => ul.append(el('li', null, ki.row['问题'] || Object.values(ki.row).join(' / '))));
    else ul.append(el('li', null, '（无匹配问题）'));
    b.append(ul);
  }, { expanded: false });
  if (issueSec) panel.append(issueSec);

  const decSec = detailSection('Decisions', b => {
    const ul = el('ul');
    (node.relatedADR.length ? node.relatedADR : ['（无）']).forEach(id => {
      const li = el('li');
      const adr = DATA.adrs.find(a => a.id === id);
      li.append(adr ? link(adr.file, id + ' — ' + adr.title, true) : document.createTextNode(id));
      ul.append(li);
    });
    b.append(ul);
  }, { expanded: false });
  if (decSec) panel.append(decSec);

  const docSec = detailSection('Documents', b => {
    const ul = el('ul');
    [['design', 'Design'], ['development', 'Development'], ['status', 'Status']].forEach(([k, label]) => {
      const li = el('li');
      li.append(link(node.documents[k], label, true));
      ul.append(li);
    });
    b.append(ul);
  }, { expanded: false });
  if (docSec) panel.append(docSec);
}

/* ---------- Search locate（展开目标分类 → 重排 → 滚动 → 高亮 → 详情；不缩放，不清其他折叠态） ---------- */
function locateNode(module) {
  const node = nodeByModule(module);
  if (!node) return false;
  MAP.collapsed.delete(node.category); // 6.2.1D：仅临时展开目标分类，保留其他分类折叠状态
  relayout();
  const btn = document.querySelector(`.km-node[data-module="${module}"]`);
  if (btn) btn.scrollIntoView({ behavior: 'smooth', block: 'center' });
  selectNode(module);
  switchTab('map');
  return true;
}

/* ================================================================
 * Development（6.2 §10）
 * ================================================================ */
function renderDev() {
  const filter = $('devFilterModule').value;
  const tasks = DATA.activeTasks.filter(t => t.status === 'Active' && (!filter || t.module === filter));
  const hp = el('ul', 'list');
  tasks.forEach(t => {
    const li = el('li');
    li.append(el('div', 'li-title', (t.module ? t.module + ' — ' : '') + t.task));
    li.append(el('div', 'li-meta', 'Priority: ' + t.priority + (t.note ? ' · ' + t.note : '')));
    hp.append(li);
  });
  if (!tasks.length) hp.append(el('li', null, '（无 Active 任务）'));
  $('highPriorityList').replaceChildren(hp);

  const blocked = DATA.blocked.filter(b => !filter || b.module === filter);
  const bl = el('ul', 'list');
  blocked.forEach(b => {
    const li = el('li');
    li.append(el('div', 'li-title', b.module));
    li.append(el('div', 'li-meta', b.reason));
    bl.append(li);
  });
  if (!blocked.length) bl.append(el('li', null, 'None'));
  $('blockedList').replaceChildren(bl);
}

function fillDevFilter() {
  const devSel = $('devFilterModule');
  devSel.replaceChildren(el('option', null, 'Module: All'));
  DATA.modules.forEach(m => devSel.append(Object.assign(el('option', null, m.name), { value: m.name })));
  const issueSel = $('issueFilterModule');
  issueSel.replaceChildren(el('option', null, 'Module: All'));
  DATA.modules.forEach(m => issueSel.append(Object.assign(el('option', null, m.name), { value: m.name })));
}

/* ================================================================
 * Issues & Decisions（6.2 §9）
 * ================================================================ */
function showIDTab(name) {
  document.querySelectorAll('.id-tab').forEach(t => t.classList.toggle('active', t.dataset.id === name));
  $('idIssues').classList.toggle('hidden', name !== 'issues');
  $('idDecisions').classList.toggle('hidden', name !== 'decisions');
}

function issueMatches(row, module, q) {
  const values = Object.values(row).map(String);
  if (q && !values.some(v => v.toLowerCase().includes(q))) return false;
  if (module && !values.some(v => v.includes(module))) return false;
  return true;
}

function renderIssues() {
  const module = $('issueFilterModule').value;
  const q = $('issueSearch').value.trim().toLowerCase();
  const wrap = $('issueTables');
  wrap.replaceChildren();
  if (!DATA.knownIssues.length) {
    wrap.append(el('p', null, '（无已知问题数据）'));
    return;
  }
  DATA.knownIssues.forEach(table => {
    const rows = table.rows.filter(r => issueMatches(r, module, q));
    if (!rows.length) return;
    wrap.append(el('h3', null, table.section));
    const t = el('table');
    const thead = el('thead');
    const tr = el('tr');
    table.columns.forEach(c => tr.append(el('th', null, c)));
    thead.append(tr);
    const tbody = el('tbody');
    rows.forEach(r => {
      const rtr = el('tr');
      table.columns.forEach(c => rtr.append(el('td', null, r[c] || '')));
      tbody.append(rtr);
    });
    t.append(thead, tbody);
    wrap.append(t, el('p', null, ' '));
  });
}

function renderDecisions() {
  const q = $('adrSearch').value.trim().toLowerCase();
  const list = el('ul', 'list');
  DATA.adrs.forEach(a => {
    const hay = (a.id + ' ' + a.title + ' ' + a.modules.join(' ')).toLowerCase();
    if (q && !hay.includes(q)) return;
    const li = el('li');
    const title = el('div', 'li-title');
    title.append(link(a.file, a.id + ' — ' + a.title, true), ' ', badge('s-' + a.status, a.status));
    li.append(title);
    li.append(el('div', 'li-meta', 'Modules: ' + (a.modules.length ? a.modules.join(', ') : '—')));
    if (a.decision) li.append(el('div', null, esc(a.decision)));
    list.append(li);
  });
  $('adrList').replaceChildren(list);
}

/* ================================================================
 * Global Search（6.2 §15：按类型路由）
 * ================================================================ */
function doSearch(q) {
  const box = $('searchResults');
  if (!q) { box.classList.add('hidden'); box.replaceChildren(); return; }
  const low = q.toLowerCase();
  const hits = [];

  DATA.developmentNodes.forEach(n => {
    if (n.title.toLowerCase().includes(low) || n.module.toLowerCase().includes(low) || n.category.toLowerCase().includes(low)) {
      hits.push({ kind: 'Node', title: n.title, sub: nodeTopText(n) + ' · ' + n.category, action: () => locateNode(n.module) });
    }
    (n.versions || []).forEach(v => {
      if (v.version.toLowerCase().includes(low)) {
        hits.push({ kind: 'Version', title: n.title + ' ' + v.version, sub: v.status + ' · ' + v.progress + '%', action: () => locateNode(n.module) });
      }
    });
  });
  DATA.activeTasks.forEach(t => {
    if (t.task.toLowerCase().includes(low) || t.module.toLowerCase().includes(low)) {
      hits.push({ kind: 'Task', title: (t.module ? t.module + ' — ' : '') + t.task, sub: t.status + ' · ' + t.priority, action: () => switchTab('dev') });
    }
  });
  DATA.knownIssues.forEach(table => table.rows.forEach(r => {
    const hit = Object.values(r).find(v => String(v).toLowerCase().includes(low));
    if (hit) {
      hits.push({
        kind: 'Issue', title: r['问题'] || String(hit), sub: table.section,
        action: () => { switchTab('issues'); showIDTab('issues'); },
      });
    }
  }));
  DATA.adrs.forEach(a => {
    if (a.id.toLowerCase().includes(low) || a.title.toLowerCase().includes(low) || a.modules.some(m => m.toLowerCase().includes(low))) {
      hits.push({
        kind: 'ADR', title: a.id + ' ' + a.title, sub: a.status,
        action: () => { switchTab('issues'); showIDTab('decisions'); },
      });
    }
  });

  box.classList.remove('hidden');
  box.replaceChildren();
  const cap = el('div', 'sr-item');
  cap.textContent = hits.length + ' results';
  box.append(cap);
  hits.slice(0, 20).forEach(h => {
    const item = el('div', 'sr-item');
    item.append(el('span', 'sr-kind', h.kind), document.createTextNode(h.title));
    item.onclick = () => { box.classList.add('hidden'); h.action(); };
    box.append(item);
  });
}

/* ================= tabs / init ================= */
function switchTab(name) {
  document.querySelectorAll('.tab').forEach(t => t.classList.toggle('active', t.dataset.tab === name));
  document.querySelectorAll('.view').forEach(v => v.classList.toggle('active', v.id === name));
  if (name === 'map') {
    requestAnimationFrame(relayout);
  }
}

async function init() {
  try {
    const res = await fetch(DATA_URL);
    if (!res.ok) throw new Error('HTTP ' + res.status);
    DATA = await res.json();
  } catch (e) {
    const msg = el('div', 'panel');
    msg.append(el('h2', null, '无法加载 ' + DATA_URL));
    msg.append(el('p', null, '原因：' + esc(e.message) + '。若通过 file:// 直接打开，浏览器会阻止本地 fetch。'));
    msg.append(el('p', null, '请通过静态服务器运行，例如在 eMathica-main/Documentation 下执行：'));
    msg.append(el('code', null, 'python3 -m http.server 8080'));
    msg.append(el('p', null, '然后访问 http://localhost:8080/Dashboard/ 。'));
    document.querySelector('main').replaceChildren(msg);
    return;
  }

  renderKMSummary();
  renderKnowledgeMap();
  fillDevFilter();
  renderDev();
  renderIssues();
  renderDecisions();

  document.querySelectorAll('.tab').forEach(t => t.onclick = () => switchTab(t.dataset.tab));
  document.querySelectorAll('.id-tab').forEach(t => t.onclick = () => showIDTab(t.dataset.id));
  $('devFilterModule').onchange = renderDev;
  $('issueFilterModule').onchange = renderIssues;
  $('issueSearch').oninput = renderIssues;
  $('adrSearch').oninput = renderDecisions;
  $('searchInput').oninput = e => doSearch(e.target.value.trim());
  document.addEventListener('click', e => {
    if (!$('searchResults').contains(e.target) && e.target.id !== 'searchInput') {
      $('searchResults').classList.add('hidden');
    }
  });
}

init();
