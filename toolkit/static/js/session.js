/* ARSNET - Sesión de mantenimiento: apertura, autorización, Before/After, checklists, reporte e historial. */
'use strict';

(function (ARS) {
  const { el, clear, badge, modeChip, fmtDate, fmtDuration } = ARS;
  ARS.views = ARS.views || {};

  const ITEM_STATES = [['pending', 'Pendiente'], ['done', 'Hecho'], ['issue', 'Problema'], ['na', 'No aplica']];
  const STATE_BADGE = { done: 'PASS', issue: 'WARNING', na: 'NOT_AVAILABLE', pending: 'NOT_TESTED' };

  let catalog = null;
  async function loadCatalog() {
    if (!catalog) catalog = await ARS.get('/api/checklists');
    return catalog;
  }
  function profileLabel(id) {
    const p = catalog && catalog.profiles.find((x) => x.id === id);
    return p ? p.label : id;
  }
  function fileUrl(rel) { return '/files/' + String(rel).split('/').map(encodeURIComponent).join('/'); }
  function field(label, input, hint) {
    return el('div', { class: 'field' + (input.dataset && input.dataset.full ? ' full' : '') }, el('label', { text: label }), input, hint ? el('div', { class: 'hint', text: hint }) : null);
  }

  // ------------------------------------------------------------------ Comparación Before / After
  function comparisonTable(cmp) {
    if (!cmp) return null;
    return el('div', null,
      ARS.table(['Medición', 'Before', 'After', 'Cambio', 'Comparable', 'Interpretación'],
        cmp.rows.map((r) => [r.label, r.before, r.after, r.change, r.comparable ? 'Sí' : 'Referencia', el('span', null, badge(r.status), ' ', el('span', { class: 'small muted', text: r.note || '' }))])),
      el('p', { class: 'small muted mt', text: cmp.summary }));
  }

  function snapPanel(title, snap, extra) {
    const box = el('div', { class: 'snap' }, el('div', { class: 'snap-head' }, el('strong', { text: title }), snap ? badge(snap.state === 'RUNNING' ? 'RUNNING' : (snap.status || snap.state)) : badge('NOT_TESTED')));
    if (!snap) box.append(el('div', { class: 'small muted', text: 'Todavía no se tomó.' }));
    else if (snap.state === 'RUNNING') box.append(el('div', { class: 'small muted', text: 'Tomando snapshot… (unos 10–20 s)' }));
    else {
      box.append(el('div', { class: 'small muted', text: (snap.capturedAt ? 'Capturado ' + fmtDate(snap.capturedAt) : 'Estado: ' + snap.state) }));
      if (snap.summary) box.append(el('div', { class: 'small', text: snap.summary }));
      if (snap.findings && snap.findings.length) {
        box.append(el('div', { class: 'actions' }, el('button', {
          class: 'btn small ghost', type: 'button', text: 'Ver hallazgos',
          onclick: () => ARS.modal({ title: 'Snapshot ' + title, body: ARS.findingsList(snap.findings), wide: true })
        }), snap.jobId ? el('button', { class: 'btn small ghost', type: 'button', text: 'Ver ejecución', onclick: () => ARS.jobViewer(snap.jobId) }) : null));
      }
    }
    if (extra) box.append(extra);
    return box;
  }

  // ------------------------------------------------------------------ Checklists
  function checklistCard(list, data, onChange) {
    const s = data.session;
    const readOnly = s.state !== 'OPEN';
    const saved = (s.checklists && s.checklists[list.id]) || {};
    const progressEl = el('span', { class: 'small muted' });
    const hintEls = {};
    function updateProgress(progress) {
      const p = progress[list.id];
      progressEl.textContent = `${p.done} hechos · ${p.issue} con problema · ${p.na} no aplican · ${p.pending} pendientes (de ${p.total})`;
    }
    const items = list.items.map((it) => {
      let state = (saved[it.id] && saved[it.id].state) || 'pending';
      const note = el('input', { type: 'text', class: 'ck-note', placeholder: 'Nota (opcional)', maxlength: '500', value: (saved[it.id] && saved[it.id].note) || '', disabled: readOnly });
      const seg = el('div', { class: 'seg', role: 'group', 'aria-label': 'Estado' });
      const buttons = ITEM_STATES.map(([v, label]) => el('button', { type: 'button', class: v + (v === state ? ' active' : ''), text: label, disabled: readOnly }));
      seg.append(...buttons);
      async function save(newState) {
        try {
          const res = await ARS.post('/api/session/checklist', { list: list.id, item: it.id, state: newState, note: note.value });
          state = newState;
          buttons.forEach((b, i) => b.classList.toggle('active', ITEM_STATES[i][0] === state));
          updateProgress(res.progress);
          if (onChange) onChange(res);
        } catch (e) { ARS.toast(e.message, 'err'); }
      }
      buttons.forEach((b, i) => b.addEventListener('click', () => save(ITEM_STATES[i][0])));
      note.addEventListener('change', () => save(state));
      const hint = el('span', { class: 'ck-hint' });
      if (it.hint) hintEls[it.hint] = (hintEls[it.hint] || []).concat(hint);
      const tool = it.action && ARS.state.actions[it.action] ? el('button', { class: 'btn small ghost', type: 'button', text: 'Abrir', title: ARS.state.actions[it.action].title, onclick: () => ARS.runAction(it.action) }) : null;
      const diag = it.diag && ARS.state.actions[it.diag] && !readOnly ? el('button', {
        class: 'btn small ghost', type: 'button', text: 'Analizar', title: 'Ejecutar ' + ARS.state.actions[it.diag].title + ' (solo lectura)',
        onclick: () => ARS.runAction(it.diag)
      }) : null;
      return el('div', { class: 'ck-item' },
        el('div', { class: 'ck-text' }, el('span', { text: it.text }), tool, diag, hint, it.note ? el('span', { class: 'small dim', text: it.note }) : null),
        seg, note);
    });
    let lastHints = null;
    function updateHints(hints) {
      const k = JSON.stringify(hints || null);
      if (k === lastHints) return;
      lastHints = k;
      for (const [key, els] of Object.entries(hintEls)) {
        const h = hints && hints[key];
        els.forEach((x) => { clear(x); if (h) x.append(badge(h.status), el('span', { class: 'small muted', text: ' ' + h.text })); });
      }
    }
    updateProgress(data.progress);
    updateHints(data.hints);
    const card = el('div', { class: 'card ck-list' },
      el('div', { class: 'card-head' }, el('div', null, el('h2', { text: list.title }), el('div', { class: 'small muted', text: list.description || '' })), progressEl),
      list.notice ? el('div', { class: 'notice warn', text: list.notice }) : null,
      items);
    return { card, updateHints, updateProgress };
  }
  ARS.checklistCard = checklistCard;
  ARS.loadChecklistCatalog = loadCatalog;
  ARS.fileUrl = fileUrl;
  ARS.profileLabel = profileLabel;

  // ------------------------------------------------------------------ Vista: Sesión
  ARS.views.session = {
    title: 'Sesión de mantenimiento',
    subtitle: 'Ficha del servicio, autorización, Before/After, checklists y reporte',
    render(root) {
      let alive = true;
      let timer = null;
      root.append(el('p', { class: 'muted', text: 'Cargando…' }));
      async function load() {
        try {
          await loadCatalog();
          const data = await ARS.get('/api/session');
          if (!alive) return;
          clear(root);
          if (!data.session) renderOpenForm(root, data, load);
          else renderSession(root, data);
        } catch (e) { clear(root).append(el('div', { class: 'banner fail', text: e.message })); }
      }

      function renderSession(root, data) {
        const s = data.session;
        const head = el('div');
        const snaps = el('div');
        const actionsBox = el('div');
        const reportBox = el('div');
        const lists = {};
        const notes = el('textarea', { maxlength: '4000', placeholder: 'Observaciones para el reporte: qué se encontró, qué se hizo y qué queda pendiente.' });
        notes.value = s.notes || '';
        const saveNotes = el('button', { class: 'btn small', type: 'button', text: 'Guardar observaciones' });
        saveNotes.addEventListener('click', async () => {
          try { await ARS.post('/api/session/update', { notes: notes.value }); ARS.toast('Observaciones guardadas.', 'ok'); } catch (e) { ARS.toast(e.message, 'err'); }
        });

        const guideBox = el('div');
        let runningGuide = false;
        const recommended = (catalog.profiles.find((p) => p.id === s.profile) || { lists: [] }).lists;
        const ordered = catalog.lists.slice().sort((a, b) => (recommended.includes(b.id) ? 1 : 0) - (recommended.includes(a.id) ? 1 : 0));
        const ckWrap = el('div', { class: 'stack' });
        for (const l of ordered) {
          const c = checklistCard(l, data, (res) => { for (const k in lists) lists[k].updateHints(res.hints); });
          c.card.id = 'ck-' + l.id;
          lists[l.id] = c;
          if (!recommended.includes(l.id)) c.card.classList.add('optional');
          ckWrap.append(c.card);
        }

        root.append(head,
          el('h3', { class: 'section-title', text: 'Guía del perfil' }), el('div', { class: 'card' }, guideBox),
          el('h3', { class: 'section-title', text: 'Before / After' }), el('div', { class: 'card' }, snaps),
          el('h3', { class: 'section-title', text: 'Checklists · perfil ' + profileLabel(s.profile) }),
          el('p', { class: 'small muted', text: 'Las recomendadas para el perfil aparecen primero. ARSNET muestra evidencia automática junto a algunos ítems; el estado lo decide el técnico.' }),
          ckWrap,
          el('h3', { class: 'section-title', text: 'Acciones de la sesión' }), el('div', { class: 'card' }, actionsBox),
          el('h3', { class: 'section-title', text: 'Observaciones del técnico' }), el('div', { class: 'card' }, notes, el('div', { class: 'actions mt' }, saveNotes)),
          el('h3', { class: 'section-title', text: 'Reporte' }), el('div', { class: 'card' }, reportBox));

        function drawHead(d) {
          const s = d.session;
          const auth = s.authorization && s.authorization.granted
            ? el('span', null, badge('PASS', 'AUTORIZADA'), el('span', { class: 'small muted', text: ' ' + fmtDate(s.authorization.at) + (s.authorization.note ? ' · ' + s.authorization.note : '') }))
            : el('span', null, badge('WARNING', 'SIN AUTORIZACIÓN'), ' ', el('button', { class: 'btn small warn', type: 'button', text: 'Registrar autorización', onclick: authorize }));
          const closeBtn = el('button', { class: 'btn danger', type: 'button', text: 'Cerrar sesión', onclick: () => closeSession(lastData || d) });
          clear(head).append(el('div', { class: 'card' },
            el('div', { class: 'card-head' },
              el('div', null, el('h2', { text: s.equipoId + ' · ' + profileLabel(s.profile) }), el('div', { class: 'small muted mono', text: 'Sesión ' + s.id })),
              el('div', { class: 'actions' }, el('a', { class: 'btn', href: '#/repair', text: 'Repair Center' }), closeBtn)),
            el('dl', { class: 'kv' },
              el('dt', { text: 'Técnico' }), el('dd', { text: s.technician }),
              el('dt', { text: 'Abierta' }), el('dd', { text: fmtDate(s.openedAt) }),
              el('dt', { text: 'Motivo' }), el('dd', { text: s.reason || '—' }),
              el('dt', { text: 'Cliente' }), el('dd', { text: [s.clientName, s.clientContact].filter(Boolean).join(' · ') || '—' }),
              el('dt', { text: 'Autorización de cambios' }), el('dd', null, auth)),
            !(s.authorization && s.authorization.granted) ? el('div', { class: 'notice warn mt', text: 'Sin autorización registrada, ARSNET bloquea en esta sesión las acciones que modifican Windows (reparaciones, Restore Point, Flush DNS).' }) : null));
        }

        function drawSnaps(d) {
          const s = d.session;
          const beforeDone = s.before && s.before.metrics;
          let afterExtra = null;
          if (!s.after || s.after.state !== 'RUNNING') {
            const b = el('button', { class: 'btn small primary', type: 'button', text: s.after ? 'Repetir snapshot After' : 'Tomar snapshot After', disabled: !beforeDone });
            b.addEventListener('click', () => takeSnapshot('after'));
            afterExtra = el('div', { class: 'actions' }, b, !beforeDone ? el('span', { class: 'small muted', text: 'Disponible cuando termine el Before.' }) : null);
          }
          let beforeExtra = null;
          if (s.before && s.before.state !== 'RUNNING' && !beforeDone) {
            beforeExtra = el('div', { class: 'actions' }, el('button', { class: 'btn small', type: 'button', text: 'Repetir snapshot Before', onclick: () => takeSnapshot('before') }));
          }
          clear(snaps).append(
            el('div', { class: 'snap-grid' }, snapPanel('Before', s.before, beforeExtra), snapPanel('After', s.after, afterExtra)),
            d.comparison ? el('div', { class: 'mt' }, comparisonTable(d.comparison)) : el('p', { class: 'small muted mt', text: 'Toma el snapshot After al terminar el trabajo para comparar en las mismas condiciones (idealmente después de reiniciar y con las mismas aplicaciones abiertas).' }));
        }

        function drawActions(d) {
          const s = d.session;
          const acts = (s.actions || []).filter(Boolean);
          clear(actionsBox);
          if (!acts.length) actionsBox.append(el('div', { class: 'empty', text: 'Todavía no hay acciones registradas en esta sesión (diagnósticos, reparaciones).' }));
          else {
            actionsBox.append(ARS.table(['Inicio', 'Acción', 'Tipo', 'Resultado', 'Duración', 'Resumen'],
              acts.slice().reverse().map((a) => [fmtDate(a.startedAt), a.title, modeChip(a.mode), badge(a.resultStatus || a.state), fmtDuration(a.durationSec), a.summary || '']),
              { onRowClick: (row, i) => ARS.jobViewer(acts.slice().reverse()[i].jobId) }));
          }
          const tools = (s.tools || []).filter(Boolean);
          if (tools.length) actionsBox.append(el('p', { class: 'small muted mt', text: 'Herramientas abiertas (trabajo manual): ' + [...new Set(tools.map((t) => t.title))].join(', ') }));
        }

        function drawReport(d) {
          const s = d.session;
          const r = s.report;
          const gen = el('button', { class: 'btn primary', type: 'button', text: r ? 'Regenerar reporte' : 'Generar reporte (HTML + PDF)' });
          gen.addEventListener('click', () => generateReport(s.id, gen));
          const links = [];
          if (r && r.html) links.push(el('a', { class: 'btn', href: fileUrl(r.html), target: '_blank', rel: 'noopener', text: 'Abrir HTML' }));
          if (r && r.pdf) links.push(el('a', { class: 'btn', href: fileUrl(r.pdf), target: '_blank', rel: 'noopener', text: 'Abrir PDF' }));
          links.push(el('button', { class: 'btn ghost', type: 'button', text: 'Abrir carpeta', onclick: () => ARS.post('/api/session/open-folder', { id: s.id }).catch((e) => ARS.toast(e.message, 'err')) }));
          ARS.append(clear(reportBox), [
            el('p', { class: 'small muted', text: 'Incluye equipo, cliente, técnico, Before/After, reparaciones, acciones, checklists, pendientes y observaciones. Puedes regenerarlo después de cerrar la sesión (Historial).' }),
            el('div', { class: 'actions mt' }, gen, links),
            r ? el('div', { class: 'last-run mt' }, el('span', { text: 'Generado ' + fmtDate(r.generatedAt) + ' · PDF:' }), badge(r.pdfStatus || 'NOT_TESTED'), el('span', { text: r.pdfSummary || (r.pdfStatus === 'RUNNING' ? 'generando con Microsoft Edge…' : '') })) : null]);
        }

        // Guía del perfil: pasos en orden con su estado real (snapshots, acciones de la sesión, checklists y reporte).
        const STEP_ICON = { snapshot: 'gauge', action: 'diag', list: 'check', report: 'report' };
        function drawGuide(d) {
          const g = d.guide;
          clear(guideBox);
          if (!g) { guideBox.append(el('p', { class: 'small muted', text: 'Este perfil no tiene una guía de pasos.' })); return; }
          const open = d.session.state === 'OPEN';
          const pendingAuto = g.steps.filter((st) => st.kind === 'action' && st.auto && st.state === 'pending' && !(st.requiresAdmin && !ARS.state.status.isAdmin));
          const autoBtn = el('button', { class: 'btn primary', type: 'button', text: runningGuide ? 'Ejecutando lecturas…' : 'Ejecutar las lecturas pendientes (' + pendingAuto.length + ')', disabled: runningGuide || !pendingAuto.length || !open });
          autoBtn.addEventListener('click', () => runAuto(pendingAuto.map((st) => st.ref)));
          const pct = g.total ? Math.round((g.done / g.total) * 100) : 0;
          const bar = el('span'); bar.style.width = pct + '%';
          guideBox.append(
            el('div', { class: 'card-head' },
              el('div', null, el('h2', { text: g.label + ' · ' + g.done + ' de ' + g.total + ' pasos' }), el('div', { class: 'small muted', text: 'Duración orientativa ' + g.duration + '. Los pasos opcionales no cuentan para completar el perfil.' })),
              el('div', { class: 'actions' }, autoBtn)),
            el('div', { class: 'progress' }, bar),
            el('ol', { class: 'guide' }, g.steps.map((st) => guideStep(st, g, open))),
            el('p', { class: 'small dim mt', text: 'Las lecturas (diagnósticos y análisis) se pueden encadenar. Las acciones que modifican Windows se ejecutan una a una, cada una con su confirmación, y requieren la autorización del cliente.' }));
        }
        function guideStep(st, g, open) {
          const a = st.kind === 'action' ? ARS.state.actions[st.ref] : null;
          const isNext = g.next === st.id;
          const status = st.state === 'done' ? (st.resultStatus || 'PASS') : (st.state === 'running' ? 'RUNNING' : (st.requiresAdmin && !ARS.state.status.isAdmin ? 'REQUIRES_ADMIN' : 'NOT_TESTED'));
          const label = st.state === 'done' ? (st.resultStatus ? null : 'HECHO') : (st.state === 'running' ? null : 'PENDIENTE');
          const btns = [];
          if (open && st.state !== 'running') {
            if (st.kind === 'snapshot' && (st.state !== 'done' || st.ref === 'after')) {
              btns.push(el('button', { class: 'btn small', type: 'button', text: st.state === 'done' ? 'Repetir' : 'Tomar', onclick: () => takeSnapshot(st.ref) }));
            } else if (st.kind === 'action' && a) {
              if (a.category === 'repair') btns.push(el('a', { class: 'btn small', href: '#/repair', text: 'Repair Center' }));
              else if (st.ref === 'cleanup_run') btns.push(el('a', { class: 'btn small ' + (st.state === 'done' ? '' : 'warn'), href: '#/cleanup', text: 'Elegir qué limpiar' }));
              else btns.push(el('button', { class: 'btn small ' + (a.mode === 'M' ? 'warn' : (isNext ? 'primary' : '')), type: 'button', text: st.state === 'done' ? 'Repetir' : 'Ejecutar', disabled: runningGuide, onclick: async () => { await ARS.runAction(st.ref); clearTimeout(timer); refresh(); } }));
            } else if (st.kind === 'list') {
              btns.push(el('button', { class: 'btn small ghost', type: 'button', text: 'Ir a la checklist', onclick: () => { const c = document.getElementById('ck-' + st.ref); if (c) c.scrollIntoView({ behavior: 'smooth', block: 'start' }); } }));
            } else if (st.kind === 'report') {
              btns.push(el('button', { class: 'btn small ' + (isNext ? 'primary' : ''), type: 'button', text: st.state === 'done' ? 'Regenerar' : 'Generar', onclick: async (e) => { await generateReport(d0().session.id, e.currentTarget); clearTimeout(timer); refresh(); } }));
            }
          }
          if (st.jobId && st.kind === 'action') btns.push(el('button', { class: 'btn small ghost', type: 'button', text: 'Ver', onclick: () => ARS.jobViewer(st.jobId) }));
          return el('li', { class: 'g-step ' + st.state + (isNext ? ' next' : '') + (st.optional ? ' optional' : '') },
            el('span', { class: 'g-icon' }, ARS.icon(STEP_ICON[st.kind] || 'check')),
            el('div', { class: 'g-body' },
              el('div', { class: 'g-title' }, el('span', { text: st.title }), st.optional ? el('span', { class: 'tag', text: 'opcional' }) : null, a ? modeChip(a.mode) : null),
              st.detail ? el('div', { class: 'small muted', text: st.detail }) : null),
            el('div', { class: 'g-state' }, badge(status, label || undefined)),
            el('div', { class: 'actions' }, btns));
        }
        let lastData = data;
        function d0() { return lastData; }
        async function runAuto(ids) {
          if (runningGuide || !ids.length) return;
          runningGuide = true;
          keys.guide = null; drawGuide(lastData);
          const queue = ids.slice();
          let done = 0;
          async function worker() {
            while (queue.length && alive) {
              const id = queue.shift();
              await ARS.runAction(id, { showViewer: false, quiet: true });
              done++;
              clearTimeout(timer); refresh();
            }
          }
          await Promise.all(Array.from({ length: Math.min(3, ids.length) }, worker));
          runningGuide = false;
          ARS.toast('Guía del perfil: ' + done + ' lectura(s) completadas. Revisa los resultados en la guía.', 'ok');
          keys.guide = null; clearTimeout(timer); refresh();
        }

        // Solo se redibuja lo que cambió: así no se pierden clics ni el foco durante el refresco.
        const keys = {};
        function draw(name, key, fn, d) {
          const k = JSON.stringify(key);
          if (keys[name] === k) return;
          keys[name] = k;
          fn(d);
        }
        function drawAll(d) {
          const s = d.session;
          lastData = d;
          draw('head', [s.authorization, s.state], drawHead, d);
          draw('guide', [d.guide, s.state, runningGuide, ARS.state.status.isAdmin], drawGuide, d);
          draw('snaps', [s.before, s.after, d.comparison], drawSnaps, d);
          draw('actions', [s.actions, s.tools], drawActions, d);
          draw('report', [s.report], drawReport, d);
        }
        drawAll(data);

        async function refresh() {
          if (!alive) return;
          try {
            const d = await ARS.get('/api/session');
            if (!alive) return;
            if (!d.session) { load(); return; }
            drawAll(d);
            for (const k in lists) { lists[k].updateHints(d.hints); lists[k].updateProgress(d.progress); }
          } catch (e) { /* banner de conexión */ }
          timer = setTimeout(refresh, 4000);
        }
        timer = setTimeout(refresh, 4000);

        async function takeSnapshot(which) {
          try { await ARS.post('/api/session/snapshot', { which }); ARS.toast('Snapshot ' + which + ' iniciado.'); } catch (e) { ARS.toast(e.message, 'err'); }
          clearTimeout(timer); refresh();
        }
        async function authorize() {
          const note = el('input', { type: 'text', maxlength: '300', placeholder: 'Ej.: autorizó por teléfono / firmó orden de servicio nº…' });
          const ok = await ARS.confirmDialog({
            title: 'Registrar autorización del cliente',
            lines: ['Registra que el cliente autorizó modificar el equipo en esta sesión (reparaciones, limpieza, cambios de configuración).', field('Cómo se obtuvo (opcional)', note)],
            notice: 'Queda en la auditoría y en el reporte. Cada acción seguirá pidiendo confirmación.',
            okText: 'Registrar', requireCheck: 'El cliente autorizó estos trabajos.'
          });
          if (!ok) return;
          try { await ARS.post('/api/session/authorize', { confirm: true, note: note.value }); ARS.toast('Autorización registrada.', 'ok'); ARS.refreshStatus(); } catch (e) { ARS.toast(e.message, 'err'); }
          clearTimeout(timer); refresh();
        }
        async function closeSession(d) {
          const s = d.session;
          const lines = ['Se cerrará la sesión ' + s.id + ' de ' + s.equipoId + '. Podrás consultarla y regenerar su reporte desde Historial.'];
          const warn = [];
          if (!(s.after && s.after.metrics)) warn.push('No se tomó el snapshot After: el reporte no tendrá comparación.');
          if (!s.report) warn.push('Todavía no generaste el reporte.');
          const ok = await ARS.confirmDialog({ title: 'Cerrar sesión', lines, notice: warn.join(' ') || null, okText: 'Cerrar sesión', okClass: 'danger' });
          if (!ok) return;
          try { await ARS.post('/api/session/close', { confirm: true }); ARS.toast('Sesión cerrada.', 'ok'); ARS.refreshStatus(); load(); } catch (e) { ARS.toast(e.message, 'err'); }
        }
      }

      load();
      return () => { alive = false; clearTimeout(timer); };
    }
  };

  async function generateReport(id, btn) {
    if (btn) btn.disabled = true;
    try {
      const d = await ARS.post('/api/session/report', { id });
      ARS.toast('Reporte HTML generado. Generando PDF…', 'ok');
      if (d.pdfJob) {
        const fin = await ARS.trackJob(d.pdfJob.id);
        const r = fin && fin.job && fin.job.result;
        if (r && r.status !== 'PASS') ARS.toast('PDF: ' + (r.summary || r.status) + ' Puedes abrir el HTML e imprimirlo como PDF.', 'err');
      }
      return d;
    } catch (e) { ARS.toast(e.message, 'err'); return null; } finally { if (btn) btn.disabled = false; }
  }
  ARS.generateReport = generateReport;

  // ------------------------------------------------------------------ Formulario de apertura
  function renderOpenForm(root, data, reload) {
    const sg = data.suggestion || {};
    const equipo = el('input', { type: 'text', maxlength: '40', value: sg.equipoId || '', autocomplete: 'off', spellcheck: 'false' });
    let savedTech = '';
    try { savedTech = localStorage.getItem('arsnet.technician') || ''; } catch (e) { /* sin almacenamiento */ }
    const tech = el('input', { type: 'text', maxlength: '60', value: savedTech || data.technicianDefault || '', autocomplete: 'off' });
    const profile = el('select', null, catalog.profiles.map((p) => el('option', { value: p.id, text: p.label + ' (' + p.duration + ')' })));
    profile.value = 'basic';
    const reason = el('textarea', { maxlength: '500', placeholder: 'Ej.: equipo lento al iniciar, mantenimiento preventivo anual, pantallazo azul…' });
    const client = el('input', { type: 'text', maxlength: '100', placeholder: 'Opcional', autocomplete: 'off' });
    const contact = el('input', { type: 'text', maxlength: '100', placeholder: 'Opcional (teléfono o correo)', autocomplete: 'off' });
    if (sg.knownClient) client.value = sg.knownClient;
    const auth = el('input', { type: 'checkbox' });
    const openBtn = el('button', { class: 'btn primary', type: 'button', text: 'Abrir sesión y tomar snapshot Before' });

    const known = sg.known
      ? el('div', { class: 'notice' }, 'Equipo ya registrado en este toolkit: ', el('strong', { text: sg.equipoId }), ' · ' + sg.sessions + ' sesión(es) · última visita ' + fmtDate(sg.lastSeen) + '.')
      : null;
    root.append(el('div', { class: 'card' },
      el('div', { class: 'card-head' }, el('h2', { text: 'Abrir sesión de mantenimiento' })),
      el('p', { class: 'muted', text: 'La sesión agrupa todo lo que haces en este equipo: snapshot Before y After, checklists, reparaciones y reporte para el cliente. Si ARSNET se reinicia (por ejemplo, como administrador o tras reiniciar Windows), la sesión continúa.' }),
      known,
      el('div', { class: 'form-grid mt' },
        field('ID del equipo', equipo, 'Sugerido: nombre del equipo + final del serial de BIOS (' + (sg.biosSerial || 'sin serial') + '). Letras, números, - y _.'),
        field('Técnico responsable', tech),
        field('Perfil de mantenimiento', profile, 'Define las checklists recomendadas. Las duraciones son orientativas.'),
        field('Cliente', client),
        field('Contacto', contact, 'Guarda solo los datos necesarios.'),
        el('div', { class: 'field full' }, el('label', { text: 'Motivo / síntoma reportado' }), reason)),
      el('label', { class: 'check mt' }, auth, el('span', { text: 'El cliente autorizó modificar el equipo (reparaciones, limpieza, cambios de configuración). Si no lo marcas, ARSNET bloqueará en esta sesión las acciones que modifican Windows; puedes registrarla después.' })),
      el('div', { class: 'actions mt' }, openBtn),
      el('p', { class: 'small dim mt', text: 'Se guarda en data\\equipos\\<ID>\\ junto al toolkit. ARSNET no envía nada fuera del equipo.' })));

    openBtn.addEventListener('click', async () => {
      openBtn.disabled = true;
      try {
        try { localStorage.setItem('arsnet.technician', tech.value.trim()); } catch (e) { /* sin almacenamiento */ }
        const d = await ARS.post('/api/session/open', { equipoId: equipo.value.trim(), technician: tech.value.trim(), profile: profile.value, reason: reason.value, clientName: client.value, clientContact: contact.value, authorized: auth.checked });
        ARS.toast('Sesión abierta. Tomando snapshot Before…', 'ok');
        if (d.snapshotError) ARS.toast('Snapshot Before: ' + d.snapshotError, 'err');
        await ARS.refreshStatus();
        reload();
      } catch (e) { ARS.toast(e.message, 'err'); openBtn.disabled = false; }
    });
  }

  // ------------------------------------------------------------------ Vista: Historial
  ARS.views.history = {
    title: 'Historial de sesiones',
    subtitle: 'Sesiones registradas en este toolkit (data\\equipos)',
    render(root) {
      const box = el('div', { class: 'card' }, el('p', { class: 'muted', text: 'Cargando…' }));
      const filter = el('input', { type: 'search', placeholder: 'Filtrar por equipo, técnico, cliente o motivo…' });
      root.append(el('div', { class: 'card' }, filter), el('div', { class: 'mt' }), box);
      let sessions = [];
      function draw() {
        const q = filter.value.trim().toLowerCase();
        const rows = sessions.filter((s) => !q || [s.equipoId, s.technician, s.clientName, s.reason, s.computerName, s.id].join(' ').toLowerCase().includes(q));
        clear(box);
        if (!rows.length) { box.append(el('div', { class: 'empty', text: sessions.length ? 'Sin coincidencias.' : 'Todavía no hay sesiones. Abre una desde la pantalla Sesión.' })); return; }
        box.append(ARS.table(['Apertura', 'Equipo', 'Técnico', 'Cliente', 'Estado', 'Before → After', 'Checklists', 'Reporte'],
          rows.map((s) => [fmtDate(s.openedAt), s.equipoId, s.technician, s.clientName || '—', badge(s.state === 'OPEN' ? 'RUNNING' : 'COMPLETED', s.state === 'OPEN' ? 'ABIERTA' : 'CERRADA'),
            el('span', { class: 'inline' }, s.beforeStatus ? badge(s.beforeStatus) : '—', '→', s.afterStatus ? badge(s.afterStatus) : '—'),
            s.checklistDone + ' / ' + s.checklistTotal, s.reportPdf ? 'PDF' : (s.reportHtml ? 'HTML' : '—')]),
          { onRowClick: (row, i) => sessionDetail(rows[i].id) }));
      }
      filter.addEventListener('input', draw);
      Promise.all([loadCatalog(), ARS.get('/api/sessions')]).then(([, d]) => { sessions = d.sessions || []; draw(); }).catch((e) => ARS.toast(e.message, 'err'));
    }
  };

  ARS.sessionDetail = (id) => sessionDetail(id);
  async function sessionDetail(id) {
    let d;
    try { d = await ARS.get('/api/session/get?id=' + encodeURIComponent(id)); } catch (e) { ARS.toast(e.message, 'err'); return; }
    const s = d.session;
    const linksBox = el('div', { class: 'actions' });
    function drawLinks(sess) {
      clear(linksBox);
      if (sess.report && sess.report.html) linksBox.append(el('a', { class: 'btn', href: fileUrl(sess.report.html), target: '_blank', rel: 'noopener', text: 'Abrir HTML' }));
      if (sess.report && sess.report.pdf) linksBox.append(el('a', { class: 'btn', href: fileUrl(sess.report.pdf), target: '_blank', rel: 'noopener', text: 'Abrir PDF' }));
      const gen = el('button', { class: 'btn primary', type: 'button', text: sess.report ? 'Regenerar reporte' : 'Generar reporte' });
      gen.addEventListener('click', async () => {
        const r = await generateReport(sess.id, gen);
        if (r) { const again = await ARS.get('/api/session/get?id=' + encodeURIComponent(sess.id)); drawLinks(again.session); }
      });
      linksBox.append(gen, el('button', { class: 'btn ghost', type: 'button', text: 'Abrir carpeta', onclick: () => ARS.post('/api/session/open-folder', { id: sess.id }).catch((e) => ARS.toast(e.message, 'err')) }));
      if (d.current) linksBox.append(el('a', { class: 'btn', href: '#/session', text: 'Ir a la sesión abierta', onclick: () => m.close() }));
    }
    drawLinks(s);
    const acts = (s.actions || []).filter(Boolean);
    const m = ARS.modal({
      title: 'Sesión ' + s.equipoId,
      wide: true,
      body: [
        el('dl', { class: 'kv' },
          el('dt', { text: 'Sesión' }), el('dd', { class: 'mono', text: s.id }),
          el('dt', { text: 'Estado' }), el('dd', { text: s.state === 'OPEN' ? 'Abierta' : 'Cerrada ' + fmtDate(s.closedAt) }),
          el('dt', { text: 'Técnico' }), el('dd', { text: s.technician }),
          el('dt', { text: 'Perfil' }), el('dd', { text: profileLabel(s.profile) }),
          el('dt', { text: 'Cliente' }), el('dd', { text: [s.clientName, s.clientContact].filter(Boolean).join(' · ') || '—' }),
          el('dt', { text: 'Motivo' }), el('dd', { text: s.reason || '—' }),
          el('dt', { text: 'Autorización' }), el('dd', { text: s.authorization && s.authorization.granted ? 'Sí · ' + fmtDate(s.authorization.at) : 'No registrada' })),
        linksBox,
        el('div', { class: 'table-title', text: 'Before / After' }),
        d.comparison ? comparisonTable(d.comparison) : el('p', { class: 'small muted', text: 'Sin comparación (falta el snapshot Before o After).' }),
        el('div', { class: 'table-title', text: 'Acciones (' + acts.length + ')' }),
        acts.length ? ARS.table(['Inicio', 'Acción', 'Resultado', 'Resumen'], acts.map((a) => [fmtDate(a.startedAt), a.title, badge(a.resultStatus || a.state), a.summary || ''])) : el('p', { class: 'small muted', text: 'Sin acciones.' })
      ]
    });
  }
})(window.ARS);
