/* ARSNET - componentes de interfaz. Todo el texto se inserta con textContent (sin innerHTML con datos). */
'use strict';

(function (ARS) {
  // ------------------------------------------------------------------ DOM helpers
  function el(tag, attrs, ...children) {
    const e = document.createElement(tag);
    if (attrs) {
      for (const [k, v] of Object.entries(attrs)) {
        if (v === null || v === undefined || v === false) continue;
        if (k === 'class') e.className = v;
        else if (k === 'text') e.textContent = v;
        else if (k.startsWith('on') && typeof v === 'function') e.addEventListener(k.slice(2), v);
        else e.setAttribute(k, v === true ? '' : String(v));
      }
    }
    append(e, children);
    return e;
  }
  function append(parent, children) {
    for (const c of children.flat(Infinity)) {
      if (c === null || c === undefined || c === false) continue;
      parent.append(c instanceof Node ? c : document.createTextNode(String(c)));
    }
    return parent;
  }
  const SVGNS = 'http://www.w3.org/2000/svg';
  function svg(tag, attrs, ...children) {
    const e = document.createElementNS(SVGNS, tag);
    if (attrs) for (const [k, v] of Object.entries(attrs)) if (v !== null && v !== undefined) e.setAttribute(k, String(v));
    for (const c of children.flat()) if (c) e.append(c);
    return e;
  }
  function clear(node) { while (node.firstChild) node.removeChild(node.firstChild); return node; }

  // Iconos (trazos 24x24)
  const ICONS = {
    dashboard: 'M3 13h8V3H3zM13 21h8V11h-8zM3 21h8v-6H3zM13 3v6h8V3z',
    tools: 'M14.7 6.3a4 4 0 0 0-5.4 5.4L3 18l3 3 6.3-6.3a4 4 0 0 0 5.4-5.4l-2.6 2.6-2.4-.6-.6-2.4z',
    activity: 'M22 12h-4l-3 9L9 3l-3 9H2',
    audit: 'M9 4h6M9 4a2 2 0 0 0-2 2v0H5v15h14V6h-2a2 2 0 0 0-2-2M9 12h6M9 16h4',
    help: 'M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20zM9.1 9a3 3 0 0 1 5.8 1c0 2-3 3-3 3M12 17h.01',
    session: 'M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2M9 2h6v4H9zM9 13l2 2 4-4',
    check: 'M9 11l3 3L22 4M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11',
    repair: 'M12 2l9 5v10l-9 5-9-5V7zM12 22V12M21 7l-9 5-9-5',
    shield: 'M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z',
    events: 'M4 4h16v16H4zM4 9h16M9 4v16',
    cpu: 'M9 2v2M15 2v2M9 20v2M15 20v2M2 9h2M2 15h2M20 9h2M20 15h2M6 6h12v12H6zM10 10h4v4h-4z',
    net: 'M5 12.5a10 10 0 0 1 14 0M8.5 16a5 5 0 0 1 7 0M2 9a15 15 0 0 1 20 0M12 20h.01',
    report: 'M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8zM14 2v6h6M8 13h8M8 17h8',
    history: 'M3 3v5h5M3.05 13A9 9 0 1 0 6 5.3L3 8M12 7v5l4 2',
    broom: 'M19 3l-7 7M5 21l4-9 3 3zM9 12l3 3M14 21h7',
    gauge: 'M12 14l4-4M3.3 17a9 9 0 1 1 17.4 0z',
    diag: 'M11 3a8 8 0 1 0 0 16 8 8 0 0 0 0-16zM21 21l-4.3-4.3M7 11h2l1.5-3 2 6 1.5-3h2',
    registry: 'M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM15 14l3 3M18 14l-3 3',
    battery: 'M3 7h15v10H3zM21 10v4M6 10v4M9 10v4',
    disk: 'M4 5h16v14H4zM4 15h16M8 18h.01',
    startup: 'M12 2v10M6.4 6.4a8 8 0 1 0 11.2 0',
    apps: 'M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z',
    update: 'M21 12a9 9 0 1 1-3-6.7L21 8M21 3v5h-5',
    thermo: 'M14 14.8V4a2 2 0 0 0-4 0v10.8a4 4 0 1 0 4 0zM12 9v8',
    box: 'M21 8l-9-5-9 5 9 5zM3 8v8l9 5 9-5V8M12 13v8',
    external: 'M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6M15 3h6v6M10 14L21 3',
    pc: 'M3 4h18v12H3zM8 20h8M12 16v4',
    bulb: 'M9 18h6M10 22h4M12 2a7 7 0 0 0-4 12.7c.6.5 1 1.3 1 2.3h6c0-1 .4-1.8 1-2.3A7 7 0 0 0 12 2z',
    guide: 'M4 19.5A2.5 2.5 0 0 1 6.5 17H20V3H6.5A2.5 2.5 0 0 0 4 5.5zM4 19.5A2.5 2.5 0 0 0 6.5 22H20v-5M9 7h7M9 11h5'
  };
  function icon(name) {
    return svg('svg', { viewBox: '0 0 24 24', 'aria-hidden': 'true' }, svg('path', { d: ICONS[name] || ICONS.help }));
  }

  // ------------------------------------------------------------------ Formato
  const STATUS_LABEL = {
    PASS: 'Correcto', WARNING: 'Atención', FAIL: 'Fallo', INFO: 'Información', NOT_TESTED: 'No probado',
    RUNNING: 'En ejecución', REQUIRES_ADMIN: 'Requiere administrador', NOT_AVAILABLE: 'No disponible',
    NOT_INTERPRETED: 'Sin interpretar', CANCELLED: 'Cancelado', TIMEOUT: 'Tiempo agotado', ERROR: 'Error',
    COMPLETED: 'Completado', INTERRUPTED: 'Interrumpido', OPENED: 'Abierto', STARTED: 'Iniciado'
  };
  const MODE_LABEL = { R: 'Lectura', M: 'Modifica Windows', O: 'Abre herramienta', MANUAL: 'Manual' };

  function badge(status, text) {
    const s = String(status || 'NOT_TESTED').toUpperCase();
    return el('span', { class: 'badge ' + s, title: STATUS_LABEL[s] || s, text: text || s });
  }
  function modeChip(mode) {
    return el('span', { class: 'mode ' + mode, title: 'Tipo de acción', text: MODE_LABEL[mode] || mode });
  }
  function fmtDate(iso) {
    if (!iso) return '—';
    const d = new Date(iso);
    if (isNaN(d)) return String(iso);
    return d.toLocaleString('es', { year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit' });
  }
  function fmtTime(iso) {
    if (!iso) return '—';
    const d = new Date(iso);
    return isNaN(d) ? String(iso) : d.toLocaleTimeString('es', { hour: '2-digit', minute: '2-digit', second: '2-digit' });
  }
  function fmtDuration(sec) {
    if (sec === null || sec === undefined || sec === '') return '—';
    sec = Math.round(Number(sec));
    if (sec < 60) return sec + ' s';
    const m = Math.floor(sec / 60), s = sec % 60;
    if (m < 60) return m + ' min ' + s + ' s';
    return Math.floor(m / 60) + ' h ' + (m % 60) + ' min';
  }
  function fmtUptime(hours) {
    if (hours === null || hours === undefined) return '—';
    const d = Math.floor(hours / 24), h = Math.floor(hours % 24);
    return d > 0 ? `${d} d ${h} h` : `${h} h ${Math.floor((hours * 60) % 60)} min`;
  }
  function fmtRate(bytes) {
    if (bytes === null || bytes === undefined) return '—';
    const u = ['B/s', 'KB/s', 'MB/s', 'GB/s'];
    let i = 0; let v = Number(bytes);
    while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
    return v.toFixed(i ? 1 : 0) + ' ' + u[i];
  }

  function fmtSize(bytes) {
    if (bytes === null || bytes === undefined || bytes === '') return '—';
    let v = Number(bytes);
    const u = ['B', 'KB', 'MB', 'GB', 'TB'];
    let i = 0;
    while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
    return v.toLocaleString('es', { maximumFractionDigits: i >= 3 ? 1 : 0 }) + ' ' + u[i];
  }

  // ------------------------------------------------------------------ Toast / modal
  function toast(message, kind) {
    const t = el('div', { class: 'toast ' + (kind || ''), role: 'status', text: message });
    document.getElementById('toastRoot').append(t);
    setTimeout(() => t.remove(), kind === 'err' ? 8000 : 4500);
  }

  let modalStack = [];
  function modal({ title, body, foot, wide, onClose }) {
    const root = document.getElementById('modalRoot');
    const closeBtn = el('button', { class: 'btn ghost small', type: 'button', text: 'Cerrar' });
    const box = el('div', { class: 'modal' + (wide ? ' wide' : ''), role: 'dialog', 'aria-modal': 'true' },
      el('div', { class: 'modal-head' }, el('h2', { text: title }), closeBtn),
      el('div', { class: 'modal-body' }, body),
      foot ? el('div', { class: 'modal-foot' }, foot) : null);
    const backdrop = el('div', { class: 'modal-backdrop' }, box);
    const api = {
      el: box,
      body: box.querySelector('.modal-body'),
      close() {
        backdrop.remove();
        modalStack = modalStack.filter((m) => m !== api);
        if (onClose) onClose();
      }
    };
    closeBtn.addEventListener('click', () => api.close());
    backdrop.addEventListener('mousedown', (e) => { if (e.target === backdrop) api.close(); });
    root.append(backdrop);
    modalStack.push(api);
    const focusable = box.querySelector('.modal-foot .btn.primary, .modal-foot .btn, .modal-body input');
    (focusable || closeBtn).focus();
    return api;
  }
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && modalStack.length) modalStack[modalStack.length - 1].close();
  });

  function confirmDialog({ title, lines, notice, noticeKind, okText, okClass, requireCheck }) {
    return new Promise((resolve) => {
      let done = false;
      const check = requireCheck ? el('input', { type: 'checkbox' }) : null;
      const ok = el('button', { class: 'btn ' + (okClass || 'primary'), type: 'button', text: okText || 'Confirmar' });
      const cancel = el('button', { class: 'btn ghost', type: 'button', text: 'Cancelar' });
      if (check) { ok.disabled = true; check.addEventListener('change', () => { ok.disabled = !check.checked; }); }
      const m = modal({
        title,
        body: [
          ...(lines || []).map((l) => (l instanceof Node ? l : el('p', { text: l }))),
          notice ? el('div', { class: 'notice ' + (noticeKind || 'warn'), text: notice }) : null,
          check ? el('label', { class: 'check' }, check, el('span', { text: requireCheck })) : null
        ],
        foot: [cancel, ok],
        onClose: () => { if (!done) { done = true; resolve(false); } }
      });
      ok.addEventListener('click', () => { done = true; m.close(); resolve(true); });
      cancel.addEventListener('click', () => m.close());
    });
  }

  // ------------------------------------------------------------------ Tablas y resultados
  function table(columns, rows, opts) {
    opts = opts || {};
    const thead = el('thead', null, el('tr', null, columns.map((c) => el('th', { text: c }))));
    const tbody = el('tbody');
    rows.forEach((row, rowIndex) => {
      const tr = el('tr');
      row.forEach((cell, i) => {
        const td = el('td');
        if (cell instanceof Node) td.append(cell);
        else if (opts.statusColumn === i && cell) td.append(badge(cell));
        else td.textContent = cell === null || cell === undefined ? '' : String(cell);
        tr.append(td);
      });
      if (opts.onRowClick) tr.addEventListener('click', () => opts.onRowClick(row, rowIndex));
      tbody.append(tr);
    });
    return el('div', { class: 'table-wrap' }, el('table', { class: 'table' + (opts.onRowClick ? ' clickable' : '') }, thead, tbody));
  }

  function findingsList(findings) {
    if (!findings || !findings.length) return null;
    return el('ul', { class: 'findings' }, findings.map((f) => el('li', { class: 'finding' },
      badge(f.status),
      el('div', { class: 'f-title', text: f.title }),
      f.detail ? el('div', { class: 'f-detail', text: f.detail }) : null,
      f.evidence ? el('div', { class: 'f-evidence', text: f.evidence }) : null)));
  }

  function renderResult(result, opts) {
    opts = opts || {};
    const wrap = el('div', { class: 'result' });
    if (!result) { wrap.append(el('p', { class: 'muted', text: 'Sin resultado todavía.' })); return wrap; }
    if (!opts.hideHead) wrap.append(el('div', { class: 'result-head' }, badge(result.status), el('span', { text: result.summary || '' })));
    const fl = findingsList(result.findings);
    if (fl) wrap.append(fl);
    for (const t of result.tables || []) {
      wrap.append(el('div', { class: 'table-title', text: t.title }));
      wrap.append(table(t.columns || [], t.rows || [], { statusColumn: (t.columns || []).indexOf('Estado') >= 0 ? (t.columns || []).indexOf('Estado') : undefined }));
    }
    if (result.files && result.files.length) {
      wrap.append(el('div', { class: 'table-title', text: 'Archivos generados' }));
      wrap.append(el('ul', null, result.files.map((f) => el('li', null, el('a', { href: '/files/' + f.path, target: '_blank', rel: 'noopener', text: f.name })))));
    }
    return wrap;
  }

  // ------------------------------------------------------------------ Gráfica de líneas (SVG propio)
  function lineChart(seriesList, opts) {
    opts = opts || {};
    const W = 600, H = 150, max = opts.max || 100;
    const s = svg('svg', { class: 'chart', viewBox: `0 0 ${W} ${H}`, preserveAspectRatio: 'none', role: 'img', 'aria-label': opts.label || 'Gráfica' });
    for (const y of [0.25, 0.5, 0.75]) s.append(svg('line', { class: 'grid-line', x1: 0, x2: W, y1: H * y, y2: H * y }));
    for (const ser of seriesList) {
      const vals = ser.values.filter((v) => v !== null && v !== undefined);
      if (vals.length < 2) continue;
      const n = ser.values.length;
      const pts = [];
      ser.values.forEach((v, i) => {
        if (v === null || v === undefined) return;
        const x = n === 1 ? W : (i / (n - 1)) * W;
        const y = H - (Math.min(Math.max(v, 0), max) / max) * (H - 4) - 2;
        pts.push(x.toFixed(1) + ',' + y.toFixed(1));
      });
      s.append(svg('polyline', { class: 'series ' + ser.cls, points: pts.join(' ') }));
    }
    return s;
  }

  // ------------------------------------------------------------------ Gráfica histórica (SVG propio, ejes y umbrales)
  // points: [{ label, value, title }] en orden cronológico. opts: { min, max, unit, warn, fail, higherIsWorse, label, cls }
  function historyChart(points, opts) {
    opts = opts || {};
    const W = 600, H = 190, L = 44, R = 12, T = 12, B = 30;
    const vals = points.map((p) => p.value).filter((v) => v !== null && v !== undefined && !isNaN(v));
    const s = svg('svg', { class: 'hchart', viewBox: `0 0 ${W} ${H}`, role: 'img', 'aria-label': opts.label || 'Gráfica histórica' });
    if (!vals.length) {
      s.append(svg('text', { class: 'axis-label', x: W / 2, y: H / 2, 'text-anchor': 'middle' }, document.createTextNode('Sin datos en el historial')));
      return s;
    }
    let min = opts.min !== undefined ? opts.min : Math.min(...vals);
    let max = opts.max !== undefined ? opts.max : Math.max(...vals);
    for (const t of [opts.warn, opts.fail]) if (t !== undefined) { min = Math.min(min, t); max = Math.max(max, t); }
    if (max === min) { max = min + 1; if (opts.min === undefined) min = Math.max(0, min - 1); }
    const span = max - min;
    const pw = W - L - R, ph = H - T - B;
    const xAt = (i) => L + (points.length === 1 ? pw / 2 : (i / (points.length - 1)) * pw);
    const yAt = (v) => T + ph - ((Math.min(Math.max(v, min), max) - min) / span) * ph;
    const fmt = (v) => (Math.abs(v) >= 100 || Number.isInteger(v) ? Math.round(v) : Math.round(v * 10) / 10).toLocaleString('es') + (opts.unit ? ' ' + opts.unit : '');
    for (const f of [0, 0.5, 1]) {
      const v = min + span * f, y = yAt(v);
      s.append(svg('line', { class: 'grid-line', x1: L, x2: W - R, y1: y, y2: y }));
      s.append(svg('text', { class: 'axis-label', x: L - 6, y: y + 4, 'text-anchor': 'end' }, document.createTextNode(fmt(v))));
    }
    for (const [t, cls] of [[opts.warn, 'thr-warn'], [opts.fail, 'thr-fail']]) {
      if (t === undefined) continue;
      s.append(svg('line', { class: 'thr ' + cls, x1: L, x2: W - R, y1: yAt(t), y2: yAt(t) }));
    }
    const pts = [];
    points.forEach((p, i) => { if (p.value !== null && p.value !== undefined && !isNaN(p.value)) pts.push(xAt(i).toFixed(1) + ',' + yAt(p.value).toFixed(1)); });
    if (pts.length > 1) s.append(svg('polyline', { class: 'hseries ' + (opts.cls || ''), points: pts.join(' ') }));
    const bad = (v) => {
      if (opts.fail !== undefined && (opts.higherIsWorse ? v >= opts.fail : v < opts.fail)) return 'p-fail';
      if (opts.warn !== undefined && (opts.higherIsWorse ? v >= opts.warn : v < opts.warn)) return 'p-warn';
      return '';
    };
    points.forEach((p, i) => {
      if (p.value === null || p.value === undefined || isNaN(p.value)) return;
      s.append(svg('circle', { class: 'hpoint ' + (opts.cls || '') + ' ' + bad(p.value), cx: xAt(i), cy: yAt(p.value), r: 4 },
        svg('title', null, document.createTextNode((p.title || p.label || '') + ': ' + fmt(p.value)))));
    });
    const step = Math.max(1, Math.ceil(points.length / 6));
    points.forEach((p, i) => {
      if (i % step && i !== points.length - 1) return;
      s.append(svg('text', { class: 'axis-label', x: xAt(i), y: H - 8, 'text-anchor': points.length === 1 ? 'middle' : (i === 0 ? 'start' : (i === points.length - 1 ? 'end' : 'middle')) }, document.createTextNode(p.label || '')));
    });
    return s;
  }

  // ------------------------------------------------------------------ Ejecución de acciones
  const jobWatchers = new Map(); // jobId -> {promise, listeners}
  const quietJobs = new Set();   // jobs lanzados en lote: sin aviso al terminar (la vista muestra el progreso)

  function trackJob(jobId, onUpdate) {
    if (jobWatchers.has(jobId)) {
      const w = jobWatchers.get(jobId);
      if (onUpdate) w.listeners.add(onUpdate);
      return w.promise;
    }
    const listeners = new Set(onUpdate ? [onUpdate] : []);
    const promise = new Promise((resolve) => {
      async function poll() {
        let d = null;
        try { d = await ARS.get('/api/job?id=' + encodeURIComponent(jobId)); } catch (e) { if (e.offline) { setTimeout(poll, 3000); return; } }
        if (d) listeners.forEach((fn) => { try { fn(d); } catch (e) { console.error(e); } });
        if (d && d.job && d.job.state !== 'RUNNING') {
          jobWatchers.delete(jobId);
          if (quietJobs.has(jobId)) { quietJobs.delete(jobId); if (ARS.refreshStatus) ARS.refreshStatus(); }
          else if (ARS.onJobFinished) ARS.onJobFinished(d);
          resolve(d);
          return;
        }
        setTimeout(poll, 1200);
      }
      poll();
    });
    jobWatchers.set(jobId, { promise, listeners });
    return promise;
  }

  function actionNotice(a) {
    const parts = [];
    if (a.mode === 'M') parts.push('Esta acción MODIFICA Windows.');
    if (a.impact) parts.push(a.impact);
    else if (a.confirm) parts.push(a.confirm);
    return parts.join(' ');
  }

  // Ejecuta una acción de la allowlist con las confirmaciones necesarias.
  // Devuelve el detalle final del job, {status:'OPENED'}, o null si se canceló.
  async function runAction(actionId, opts) {
    opts = opts || {};
    const a = ARS.state.actions[actionId];
    if (!a) { toast('Acción no disponible: ' + actionId, 'err'); return null; }

    if (a.requiresAdmin && !ARS.state.status.isAdmin) {
      requiresAdminDialog(a);
      return { status: 'REQUIRES_ADMIN' };
    }
    let confirmed = false;
    if (a.confirm) {
      const lines = [el('div', { class: 'kv' },
        el('dt', { text: 'Acción' }), el('dd', { text: a.title }),
        el('dt', { text: 'Tipo' }), el('dd', null, modeChip(a.mode)),
        a.kind !== 'open' ? el('dt', { text: 'Tiempo máximo' }) : null,
        a.kind !== 'open' ? el('dd', { text: fmtDuration(a.timeoutSec) }) : null,
        el('dt', { text: 'Descripción' }), el('dd', { text: a.description || '' }))];
      for (const extra of opts.confirmLines || []) lines.push(extra instanceof Node ? extra : el('p', { text: extra }));
      confirmed = await confirmDialog({
        title: a.mode === 'M' ? 'Confirmar acción que modifica Windows' : 'Confirmar',
        lines,
        notice: actionNotice(a),
        okText: a.kind === 'open' ? 'Abrir' : 'Ejecutar',
        okClass: a.mode === 'M' ? 'warn' : 'primary',
        requireCheck: a.mode === 'M' ? 'Entiendo el impacto y tengo autorización para ejecutarla en este equipo.' : null
      });
      if (!confirmed) return null;
    }
    let res;
    try {
      res = await ARS.post('/api/run', { action: actionId, params: opts.params || {}, confirm: confirmed });
    } catch (e) {
      if (e.code === 'already-running' && e.data && e.data.jobId) {
        toast('Ya estaba en ejecución; mostrando su progreso.');
        if (opts.showViewer !== false) jobViewer(e.data.jobId);
        return trackJob(e.data.jobId);
      }
      toast(e.message, 'err');
      return null;
    }
    if (res.status === 'REQUIRES_ADMIN') { requiresAdminDialog(a); return res; }
    if (res.status === 'OPENED') { toast(res.message || (a.title + ' abierto.'), 'ok'); return res; }
    if (res.status === 'STARTED') {
      ARS.refreshStatus && ARS.refreshStatus();
      if (opts.quiet) quietJobs.add(res.job.id);
      if (opts.showViewer !== false && !opts.quiet) jobViewer(res.job.id);
      else if (!opts.quiet) toast(a.title + ' iniciado.');
      return trackJob(res.job.id);
    }
    return res;
  }

  function requiresAdminDialog(a) {
    const relaunch = el('button', { class: 'btn primary', type: 'button', text: 'Reiniciar ARSNET como administrador' });
    const m = modal({
      title: 'Requiere administrador',
      body: [
        el('p', null, badge('REQUIRES_ADMIN'), ' ', a ? a.title : ''),
        el('div', { class: 'notice admin', text: 'Esta acción necesita privilegios de administrador. No se ejecutó nada. Puedes reiniciar ARSNET elevado (aparecerá el aviso de UAC) o cerrar y abrir START-ARSNET-ADMIN.bat.' })
      ],
      foot: [relaunch]
    });
    relaunch.addEventListener('click', () => { m.close(); ARS.relaunchAdmin && ARS.relaunchAdmin(); });
  }

  // Visor de un job: salida en vivo, cancelar y resultado interpretado.
  function jobViewer(jobId) {
    const stateBox = el('div', { class: 'result-head' }, badge('RUNNING'), el('span', { class: 'muted', text: 'Iniciando…' }));
    const out = el('pre', { class: 'output', text: '' });
    const resultBox = el('div');
    const details = el('details', null, el('summary', { text: 'Salida original del comando' }), out);
    details.open = true;
    const cancelBtn = el('button', { class: 'btn danger', type: 'button', text: 'Cancelar' });
    const m = modal({ title: 'Ejecución', body: [stateBox, resultBox, details], foot: [cancelBtn], wide: true });
    cancelBtn.addEventListener('click', async () => {
      const ok = await confirmDialog({ title: 'Cancelar ejecución', lines: ['Se detendrá el proceso y el resultado no será concluyente.'], notice: 'Algunas operaciones de Windows (por ejemplo SFC con TrustedInstaller) pueden continuar en segundo plano.', okText: 'Cancelar ejecución', okClass: 'danger' });
      if (!ok) return;
      try { await ARS.post('/api/job/cancel', { id: jobId, confirm: true }); } catch (e) { toast(e.message, 'err'); }
    });
    let lastOut = null;
    trackJob(jobId, (d) => {
      if (!document.body.contains(m.el)) return;
      const j = d.job;
      m.el.querySelector('.modal-head h2').textContent = j.title;
      clear(stateBox);
      if (j.state === 'RUNNING') {
        stateBox.append(badge('RUNNING'), el('span', { class: 'muted', text: 'En ejecución · ' + fmtDuration(d.elapsedSec) + ' de un máximo de ' + fmtDuration(j.timeoutSec) }), modeChip(j.mode));
      } else {
        stateBox.append(badge(j.state), el('span', { class: 'muted', text: 'Duración ' + fmtDuration(j.durationSec) + (j.exitCode !== null && j.exitCode !== undefined ? ' · exit code ' + j.exitCode : '') }), modeChip(j.mode));
        cancelBtn.remove();
        clear(resultBox).append(renderResult(j.result));
        details.open = false;
      }
      if (d.output !== lastOut) {
        const atBottom = out.scrollTop + out.clientHeight >= out.scrollHeight - 20;
        out.textContent = d.output || '(sin salida todavía)';
        if (atBottom) out.scrollTop = out.scrollHeight;
        lastOut = d.output;
      }
    });
    return m;
  }

  Object.assign(ARS, {
    el, svg, clear, append, icon, badge, modeChip, fmtDate, fmtTime, fmtDuration, fmtUptime, fmtRate, fmtSize,
    toast, modal, confirmDialog, table, findingsList, renderResult, lineChart, historyChart,
    runAction, trackJob, jobViewer, requiresAdminDialog, STATUS_LABEL, MODE_LABEL
  });
})(window.ARS);
