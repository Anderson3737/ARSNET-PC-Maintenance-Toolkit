/* ARSNET - Fase 4: Safe Cleanup (análisis, selección por categoría y archivo, limpieza) y Herramientas externas (tools\). */
'use strict';

(function (ARS) {
  const { el, clear, badge, fmtDate, fmtSize } = ARS;
  ARS.views = ARS.views || {};

  ARS.nav.splice(ARS.nav.findIndex((n) => n.id === 'repair') + 1, 0, { id: 'cleanup', label: 'Safe Cleanup', icon: 'broom' });
  ARS.nav.splice(ARS.nav.findIndex((n) => n.id === 'tools') + 1, 0, { id: 'thirdparty', label: 'Herramientas externas', icon: 'external' });

  // Categorías que se proponen marcadas tras el análisis. La Papelera se deja sin marcar: hay que confirmarlo con el cliente.
  const DEFAULT_ON = ['user_temp', 'win_temp', 'do_cache', 'wer', 'thumbs'];

  function sessionNotice(box, state, what) {
    if (!state.session) box.append(el('div', { class: 'notice' }, el('span', { text: 'Sin sesión abierta: ' + what + ' queda en la auditoría pero no en un reporte. ' }), el('a', { class: 'btn small', href: '#/session', text: 'Abrir sesión' })));
    else if (!state.session.authorized) box.append(el('div', { class: 'notice warn' }, el('span', { text: 'La sesión ' + state.session.equipoId + ' no tiene la autorización del cliente: ARSNET bloqueará la limpieza. ' }), el('a', { class: 'btn small warn', href: '#/session', text: 'Registrar autorización' })));
    else box.append(el('div', { class: 'notice', text: 'Sesión ' + state.session.equipoId + ': la limpieza se añade a la sesión y su resumen por categoría aparece en el reporte.' }));
  }

  // ------------------------------------------------------------------ Vista: Safe Cleanup
  ARS.views.cleanup = {
    title: 'Safe Cleanup',
    subtitle: 'Archivos temporales con más de 24 h, por categoría y revisados antes de borrar',
    render(root) {
      let alive = true;
      let timer = null;
      let state = null;
      let scanId = null;
      let running = false;
      const selected = new Set();
      const excluded = new Set();
      const keyInfo = new Map(); // clave -> { cat, size }
      const notices = el('div', { class: 'stack' });
      const scanBtn = el('button', { class: 'btn primary', type: 'button', text: 'Analizar' });
      const scanMeta = el('div', { class: 'small muted', text: 'Sin análisis todavía.' });
      const driveBox = el('div', { class: 'small' });
      const grid = el('div', { class: 'grid cleanup' }, el('div', { class: 'empty', text: 'Pulsa «Analizar» para ver cuánto se puede liberar en cada categoría.' }));
      const runBox = el('div');
      const lastRunBox = el('div', null, el('p', { class: 'small muted', text: 'Todavía no se ha limpiado nada en esta ejecución de ARSNET.' }));
      const infoBox = el('div', null, el('p', { class: 'small muted', text: 'Aparece después del análisis.' }));

      root.append(notices,
        el('div', { class: 'card mt' },
          el('div', { class: 'card-head' },
            el('div', null, el('h2', { text: '1. Analizar' }), scanMeta),
            el('div', { class: 'actions' }, scanBtn)),
          el('p', { class: 'small muted', text: 'El análisis solo lee: recorre las carpetas temporales de cada categoría, cuenta lo que tiene más de 24 h y lista los elementos más grandes. No borra nada.' }),
          driveBox),
        el('h3', { class: 'section-title', text: '2. Elegir categorías y revisar' }), grid,
        el('h3', { class: 'section-title', text: '3. Limpiar' }), el('div', { class: 'card' }, runBox),
        el('h3', { class: 'section-title', text: 'Última limpieza' }), el('div', { class: 'card' }, lastRunBox),
        el('h3', { class: 'section-title', text: 'Solo informativo (ARSNET no lo borra)' }), el('div', { class: 'card' }, infoBox),
        el('h3', { class: 'section-title', text: 'Reglas de Safe Cleanup' }),
        el('div', { class: 'card' }, el('ul', { class: 'tips' },
          el('li', { text: 'Solo se borran archivos creados y modificados hace más de 24 h, dentro de las carpetas de cada categoría elegida. ARSNET vuelve a comprobar cada archivo al limpiar.' }),
          el('li', { text: 'No se siguen junctions ni enlaces simbólicos. Los archivos en uso, de solo lectura o excluidos por ti se omiten y quedan en el registro.' }),
          el('li', { text: 'Descargas, Escritorio, Documentos, la caché de Windows Update y Windows.old nunca se borran desde ARSNET: se muestran para revisarlos con el cliente o con Disk Cleanup.' }),
          el('li', { text: 'La caché de Delivery Optimization se vacía con el cmdlet de Windows (Delete-DeliveryOptimizationCache), que respeta lo que está en uso.' }),
          el('li', { text: 'El borrado es permanente (no pasa por la Papelera). Queda un registro CSV archivo por archivo y un resumen por categoría en la auditoría y en el reporte.' }))));

      scanBtn.addEventListener('click', async () => {
        scanBtn.disabled = true;
        await ARS.runAction('cleanup_scan', { showViewer: false });
        refresh();
      });

      function scanCats() { return (state && state.scan && state.scan.metrics && state.scan.metrics.categories) || []; }
      function readOnly() { return !!(state && state.readOnlyMode); }

      function drawNotices() {
        clear(notices);
        sessionNotice(notices, state, 'la limpieza');
        if (!state.isAdmin) notices.append(el('div', { class: 'notice admin' }, el('span', { text: 'Sin elevar: Windows Temp, la caché de Delivery Optimization y los informes de error de todo el equipo requieren administrador. Tu carpeta Temp, la Papelera, tus informes de error y la caché de miniaturas funcionan igual. ' }),
          el('button', { class: 'btn small primary', type: 'button', text: 'Reiniciar como administrador', onclick: () => ARS.relaunchAdmin() })));
        if (readOnly()) notices.append(el('div', { class: 'notice warn', text: 'Modo solo lectura activo (config.json): puedes analizar, pero la limpieza está bloqueada.' }));
      }

      function fileRow(f) {
        const btn = el('button', { class: 'btn small ghost', type: 'button' });
        const parts = String(f.path || '').split('\\');
        const name = parts.pop();
        const dir = parts.join('\\');
        const li = el('li', null,
          el('span', { class: 'mono f-path', text: name, title: f.path }),
          el('span', { class: 'f-size', text: fmtSize(f.size) }),
          el('span', { class: 'small dim f-dir', text: fmtDate(f.date) + (dir ? ' · ' + dir : ''), title: f.path }),
          btn);
        function upd() {
          const x = excluded.has(f.key);
          btn.textContent = x ? 'Incluir' : 'Excluir';
          btn.title = x ? 'Volver a incluir este elemento en la limpieza' : 'No borrar este elemento';
          li.classList.toggle('excluded', x);
        }
        btn.addEventListener('click', () => { if (excluded.has(f.key)) excluded.delete(f.key); else excluded.add(f.key); upd(); drawRun(); });
        upd();
        return li;
      }

      function catCard(c) {
        const can = c.eligibleFiles > 0 && !readOnly();
        const chk = el('input', { type: 'checkbox', 'aria-label': 'Limpiar ' + c.title });
        chk.checked = selected.has(c.id) && c.eligibleFiles > 0;
        chk.disabled = !can;
        const st = c.skippedAdmin && !c.eligibleFiles ? 'REQUIRES_ADMIN' : (c.eligibleFiles ? 'INFO' : 'PASS');
        const card = el('div', { class: 'card clean-card ' + st + (chk.checked ? ' selected' : '') });
        chk.addEventListener('change', () => {
          if (chk.checked) selected.add(c.id); else selected.delete(c.id);
          card.classList.toggle('selected', chk.checked);
          drawRun();
        });
        const roots = el('ul', { class: 'c-roots' }, (c.roots || []).map((r) => el('li', null,
          el('span', { class: 'mono', text: r.path }),
          r.admin ? el('span', { class: 'tag', text: 'admin' }) : null,
          !r.exists ? el('span', { class: 'tag', text: 'no existe' }) : (!r.scanned ? el('span', { class: 'tag warn', text: 'sin analizar' }) : null))));
        const top = c.top || [];
        ARS.append(card, [
          el('label', { class: 'c-head' }, chk, el('h3', { text: c.title }), badge(st, st === 'INFO' ? fmtSize(c.eligibleBytes) : undefined)),
          el('div', { class: 'c-nums' },
            el('div', null, el('div', { class: 'c-big', text: fmtSize(c.eligibleBytes) }), el('div', { class: 'small muted', text: c.eligibleFiles + ' elemento(s) de más de 24 h' })),
            el('div', null, el('div', { class: 'c-small', text: fmtSize(c.bytes) }), el('div', { class: 'small muted', text: 'Total en la carpeta (' + c.files + ')' }))),
          c.note ? el('div', { class: 'small muted', text: c.note }) : null,
          c.skippedAdmin ? el('div', { class: 'small admin-text', text: 'Algunas carpetas requieren administrador y no se analizaron.' }) : null,
          c.truncated ? el('div', { class: 'small warn-text', text: 'Análisis parcial: demasiados archivos o tiempo agotado. Los totales son mínimos.' }) : null,
          c.denied ? el('div', { class: 'small dim', text: c.denied + ' carpeta(s) sin permiso de lectura.' }) : null,
          el('details', null, el('summary', { text: 'Ubicaciones' }), roots),
          top.length ? el('details', null, el('summary', { text: (c.kind === 'recycle' ? 'Elementos de la Papelera' : 'Archivos más grandes') + ' (' + top.length + (c.eligibleFiles > top.length ? ' de ' + c.eligibleFiles : '') + ')' }), el('ul', { class: 'c-files' }, top.map(fileRow))) : null,
          c.id === 'recycle' && c.eligibleFiles ? el('div', { class: 'small warn-text', text: 'Confírmalo con el cliente: la Papelera puede contener archivos que quiera recuperar.' }) : null]);
        return card;
      }

      function drawScan() {
        const sc = state.scan;
        scanBtn.disabled = running || (sc && sc.state === 'RUNNING');
        scanBtn.textContent = sc && sc.state === 'RUNNING' ? 'Analizando…' : (sc ? 'Volver a analizar' : 'Analizar');
        clear(driveBox);
        if (!sc) { scanMeta.textContent = 'Sin análisis todavía.'; return; }
        if (sc.state === 'RUNNING') { scanMeta.textContent = 'Analizando desde ' + ARS.fmtTime(sc.startedAt) + '… (puede tardar un par de minutos con muchas carpetas)'; return; }
        scanMeta.replaceChildren(badge(sc.resultStatus || sc.state), ' ', sc.resultSummary || '', el('span', { class: 'dim', text: ' · ' + fmtDate(sc.finishedAt) }));
        const m = sc.metrics || {};
        if (m.systemDrive) {
          const d = m.systemDrive;
          driveBox.append(el('div', { class: 'mt' }, 'Disco del sistema ', el('strong', { text: d.drive }), ': ' + fmtSize(d.freeBytes) + ' libres de ' + fmtSize(d.sizeBytes) + ' (' + d.freePct + ' %). ', d.freePct < 15 ? badge('WARNING', 'POCO ESPACIO') : null));
        }
        if (sc.id === scanId) return;
        // Análisis nuevo: selección propuesta y exclusiones que sigan existiendo.
        scanId = sc.id;
        keyInfo.clear();
        for (const c of scanCats()) for (const f of c.top || []) keyInfo.set(f.key, { cat: c.id, size: f.size });
        for (const k of [...excluded]) if (!keyInfo.has(k)) excluded.delete(k);
        selected.clear();
        for (const c of scanCats()) if (DEFAULT_ON.includes(c.id) && c.eligibleFiles > 0) selected.add(c.id);
        clear(grid);
        const cats = scanCats();
        if (!cats.length) grid.append(el('div', { class: 'empty', text: 'El análisis no devolvió categorías. Abre el resultado para ver el detalle.' }));
        for (const c of cats) grid.append(catCard(c));
        drawInfo(m);
        drawRun();
      }

      function drawInfo(m) {
        clear(infoBox);
        const info = m.informative || [];
        if (!info.length) { infoBox.append(el('p', { class: 'small muted', text: 'Sin datos.' })); return; }
        infoBox.append(ARS.table(['Carpeta', 'Ubicación', 'Archivos', 'Tamaño', 'Nota'], info.map((i) => {
          const s = i.summary || {};
          return [i.title, el('span', { class: 'mono', text: s.path || '' }), s.files === null || s.files === undefined ? '—' : String(s.files), s.bytes === null || s.bytes === undefined ? (s.exists ? 'presente' : 'no existe') : fmtSize(s.bytes) + (s.truncated ? ' (parcial)' : ''), i.note || ''];
        })));
        const dl = info.find((i) => i.id === 'downloads');
        if (dl && dl.summary && dl.summary.top && dl.summary.top.length) {
          infoBox.append(el('details', { class: 'mt' }, el('summary', { text: 'Descargas: archivos más grandes (para revisarlos con el cliente)' }),
            ARS.table(['Archivo', 'Tamaño', 'Modificado'], dl.summary.top.map((f) => [el('span', { class: 'mono', text: f.path }), fmtSize(f.size), fmtDate(f.date)]))));
        }
        const tools = ['open_cleanmgr', 'open_storage', 'open_appsfeatures'].filter((id) => ARS.state.actions[id])
          .map((id) => el('button', { class: 'btn small', type: 'button', text: ARS.state.actions[id].title, onclick: () => ARS.runAction(id) }));
        if (tools.length) infoBox.append(el('div', { class: 'actions mt' }, tools));
      }

      function selection() {
        const cats = scanCats().filter((c) => selected.has(c.id) && c.eligibleFiles > 0);
        const ids = cats.map((c) => c.id);
        const keys = [...excluded].filter((k) => keyInfo.has(k) && ids.includes(keyInfo.get(k).cat)).slice(0, 200);
        let bytes = cats.reduce((n, c) => n + Number(c.eligibleBytes || 0), 0);
        for (const k of keys) bytes -= Number(keyInfo.get(k).size || 0);
        return { cats, ids, keys, bytes: Math.max(0, bytes) };
      }

      function drawRun() {
        clear(runBox);
        if (!state || !state.scan || state.scan.state === 'RUNNING' || !scanCats().length) { runBox.append(el('p', { class: 'small muted', text: 'Primero analiza.' })); return; }
        const sel = selection();
        const btn = el('button', { class: 'btn warn', type: 'button', text: running ? 'Limpiando…' : 'Limpiar ' + sel.ids.length + ' categoría(s)', disabled: running || !sel.ids.length || readOnly() });
        btn.addEventListener('click', runCleanup);
        runBox.append(
          el('p', null, sel.ids.length ? 'Seleccionado: ' + sel.cats.map((c) => c.title).join(', ') + '. Estimado: ' : 'Marca al menos una categoría con elementos recuperables.', sel.ids.length ? el('strong', { text: fmtSize(sel.bytes) }) : null,
            sel.keys.length ? el('span', { class: 'muted', text: ' · ' + sel.keys.length + ' elemento(s) excluido(s)' }) : null),
          el('div', { class: 'actions mt' }, btn),
          el('p', { class: 'small dim mt', text: 'Pide confirmación. Si hay una sesión abierta, necesita la autorización del cliente. El tamaño real puede variar: los archivos en uso se omiten y los que cumplan 24 h desde el análisis también se incluyen.' }));
      }

      async function runCleanup() {
        const sel = selection();
        if (!sel.ids.length) return;
        running = true; drawRun();
        const lines = [
          el('div', { class: 'table-title', text: 'Se limpiará' }),
          el('ul', { class: 'tips' }, sel.cats.map((c) => el('li', { text: c.title + ': ' + fmtSize(c.eligibleBytes) + ' · ' + c.eligibleFiles + ' elemento(s) de más de 24 h' }))),
          sel.keys.length ? el('p', { class: 'small muted', text: sel.keys.length + ' elemento(s) excluido(s) no se tocarán.' }) : null
        ].filter(Boolean);
        try {
          const d = await ARS.runAction('cleanup_run', { params: { categories: sel.ids.join(','), exclude: sel.keys.join(',') }, confirmLines: lines });
          if (d && d.job && d.job.state === 'COMPLETED') ARS.toast('Vuelve a analizar para ver lo que queda.', 'ok');
        } finally {
          running = false;
          refresh();
          drawRun();
        }
      }

      function drawLastRun() {
        const r = state.run;
        clear(lastRunBox);
        if (!r) { lastRunBox.append(el('p', { class: 'small muted', text: 'Todavía no se ha limpiado nada en esta ejecución de ARSNET.' })); return; }
        const m = r.metrics || {};
        ARS.append(lastRunBox, [
          el('div', { class: 'result-head' }, badge(r.state === 'RUNNING' ? 'RUNNING' : (r.resultStatus || r.state)), el('span', { text: r.state === 'RUNNING' ? 'Limpiando desde ' + ARS.fmtTime(r.startedAt) + '…' : (r.resultSummary || '') }), el('span', { class: 'dim small', text: fmtDate(r.finishedAt || r.startedAt) })),
          (m.perCategory || []).length ? ARS.table(['Categoría', 'Borrados', 'Liberado', 'En uso', 'Sin permiso', 'Excluidos', 'Carpetas vacías'],
            m.perCategory.map((c) => [c.title, String(c.deletedFiles), fmtSize(c.deletedBytes), String(c.inUse), String(c.denied), String(c.excluded), String(c.dirsRemoved)])) : null,
          el('div', { class: 'actions mt' },
            el('button', { class: 'btn small ghost', type: 'button', text: 'Ver detalle', onclick: () => ARS.jobViewer(r.id) }),
            (r.files || []).map((f) => el('a', { class: 'btn small', href: ARS.fileUrl(f.path), target: '_blank', rel: 'noopener', text: f.name })))]);
      }

      let keyN = null, keyR = null;
      async function refresh() {
        if (!alive) return;
        clearTimeout(timer);
        try {
          state = await ARS.get('/api/cleanup/state');
          if (!alive) return;
          const nk = JSON.stringify([state.isAdmin, state.session, state.readOnlyMode]);
          if (nk !== keyN) { keyN = nk; drawNotices(); }
          drawScan();
          const rk = JSON.stringify(state.run);
          if (rk !== keyR) { keyR = rk; drawLastRun(); }
        } catch (e) { /* banner de conexión */ }
        const busy = state && ((state.scan && state.scan.state === 'RUNNING') || (state.run && state.run.state === 'RUNNING'));
        timer = setTimeout(refresh, busy ? 2000 : 6000);
      }
      refresh();
      return () => { alive = false; clearTimeout(timer); };
    }
  };

  // ------------------------------------------------------------------ Vista: Herramientas externas (tools\)
  const TRUST = {
    signed: ['PASS', 'FIRMADO'],
    approved: ['PASS', 'APROBADO'],
    unapproved: ['WARNING', 'SIN APROBAR'],
    'signer-mismatch': ['WARNING', 'OTRO EDITOR'],
    changed: ['FAIL', 'CAMBIADO'],
    tampered: ['FAIL', 'FIRMA ALTERADA'],
    missing: ['NOT_AVAILABLE', 'NO ESTÁ']
  };

  ARS.views.thirdparty = {
    title: 'Herramientas externas',
    subtitle: 'Programas de terceros que copias en la carpeta tools\\ del toolkit (opcional)',
    render(root) {
      let alive = true;
      const dirLine = el('div', { class: 'small muted mono' });
      const grid = el('div', { class: 'grid tools3' }, el('p', { class: 'muted', text: 'Comprobando…' }));
      const reloadBtn = el('button', { class: 'btn ghost', type: 'button', text: 'Volver a comprobar', onclick: () => load() });
      const folderBtn = el('button', { class: 'btn', type: 'button', text: 'Abrir carpeta tools', onclick: () => ARS.post('/api/tools/open-folder', {}).catch((e) => ARS.toast(e.message, 'err')) });
      root.append(
        el('div', { class: 'notice', text: 'ARSNET no incluye ni descarga estas herramientas. Si las copias en tools\\, las abre desde aquí y registra cada apertura en la auditoría y en la sesión. Antes de abrir un programa comprueba su firma digital; si no tiene una firma válida del editor esperado, tienes que aprobar su SHA256 una vez.' }),
        el('div', { class: 'card mt' },
          el('div', { class: 'card-head' }, el('div', null, el('h2', { text: 'Carpeta tools\\' }), dirLine), el('div', { class: 'actions' }, folderBtn, reloadBtn)),
          el('ul', { class: 'tips' },
            el('li', { text: 'Descarga cada herramienta de su web oficial (enlace en cada tarjeta) y copia el ejecutable en la ruta que se indica, dentro de tools\\.' }),
            el('li', { text: 'Firma válida del editor esperado → se abre directamente. Sin firma u otro editor → muestra el SHA256 para que lo compares y lo apruebes.' }),
            el('li', { text: 'Si el archivo cambia después de aprobarlo, queda bloqueado hasta que lo apruebes de nuevo. Una firma que no coincide con el contenido (archivo alterado) no se puede aprobar.' }),
            el('li', null, 'Temperaturas: abre LibreHardwareMonitor (mejor como administrador) y ejecuta ', el('a', { href: '#/diag', text: 'Temperaturas en Diagnóstico' }), '. Usa una versión actual: las antiguas traen un driver (WinRing0) que Microsoft Defender marca.'))),
        el('h3', { class: 'section-title', text: 'Catálogo (tools\\tools.json)' }), grid);

      function toolCard(t) {
        const [st, label] = TRUST[t.trust] || ['NOT_TESTED', t.trust];
        const btns = [];
        if (t.allowed) btns.push(el('button', { class: 'btn primary small', type: 'button', text: 'Abrir', onclick: () => openTool(t) }));
        if (t.found && !t.allowed && t.approvable) btns.push(el('button', { class: 'btn warn small', type: 'button', text: t.trust === 'changed' ? 'Aprobar el nuevo SHA256' : 'Aprobar SHA256', onclick: () => approve(t) }));
        if (t.approvedAt) btns.push(el('button', { class: 'btn ghost small', type: 'button', text: 'Revocar aprobación', onclick: () => revoke(t) }));
        if (t.url) btns.push(el('a', { class: 'btn ghost small', href: t.url, target: '_blank', rel: 'noopener noreferrer', text: 'Web oficial' }));
        return el('div', { class: 'card tool3 ' + st },
          el('div', { class: 't-head' }, el('h3', { text: t.title }), badge(st, label)),
          el('div', { class: 'small muted', text: [t.vendor, t.category].filter(Boolean).join(' · ') }),
          el('div', { class: 't-desc', text: t.description || '' }),
          t.found
            ? el('dl', { class: 'kv small' },
              el('dt', { text: 'Archivo' }), el('dd', { class: 'mono', text: 'tools\\' + String(t.path).replace(/\//g, '\\') }),
              el('dt', { text: 'Versión' }), el('dd', { text: t.version || '—' }),
              el('dt', { text: 'Firma' }), el('dd', { text: (t.signature || '—') + (t.signer ? ' · ' + t.signer : '') + (t.expectedSigner ? ' (esperado: ' + t.expectedSigner + ')' : '') }),
              el('dt', { text: 'SHA256' }), el('dd', { class: 'mono hash', text: t.sha256 || '—' }),
              t.approvedAt ? el('dt', { text: 'Aprobado' }) : null, t.approvedAt ? el('dd', { text: fmtDate(t.approvedAt) }) : null)
            : el('div', { class: 'small' }, 'Cópialo en ', el('span', { class: 'mono', text: 'tools\\' + String(t.expectedPath || '').replace(/\//g, '\\') })),
          el('div', { class: 'small ' + (st === 'FAIL' ? 'fail-text' : 'muted'), text: t.reason || '' }),
          el('div', { class: 'actions t-foot' }, btns));
      }

      async function openTool(t) {
        try { const r = await ARS.post('/api/tools/open', { id: t.id }); ARS.toast(r.message || (t.title + ' abierto.'), 'ok'); } catch (e) { ARS.toast(e.message, 'err'); load(); }
      }
      async function approve(t) {
        const ok = await ARS.confirmDialog({
          title: 'Aprobar ' + t.title,
          lines: [
            t.trust === 'signer-mismatch' ? 'La firma es válida pero de otro editor (' + (t.signer || '—') + '), no de ' + t.expectedSigner + '.' : 'ARSNET no encontró una firma digital válida en este archivo.',
            el('dl', { class: 'kv' },
              el('dt', { text: 'Archivo' }), el('dd', { class: 'mono', text: 'tools\\' + String(t.path).replace(/\//g, '\\') }),
              el('dt', { text: 'Versión' }), el('dd', { text: t.version || '—' }),
              el('dt', { text: 'SHA256' }), el('dd', { class: 'mono hash', text: t.sha256 })),
            el('p', { class: 'small muted', text: 'Compáralo con el SHA256 que publica el fabricante o calcúlalo sobre el archivo que descargaste: Get-FileHash <archivo> -Algorithm SHA256' })
          ],
          notice: 'Solo se aprueba este contenido exacto. Si el archivo cambia, ARSNET lo bloqueará y tendrás que aprobarlo de nuevo.',
          okText: 'Aprobar', okClass: 'warn',
          requireCheck: 'Descargué este archivo de la web oficial y comprobé su SHA256.'
        });
        if (!ok) return;
        try { const d = await ARS.post('/api/tools/approve', { id: t.id, sha256: t.sha256, confirm: true }); ARS.toast(t.title + ' aprobado.', 'ok'); draw(d.tools); } catch (e) { ARS.toast(e.message, 'err'); load(); }
      }
      async function revoke(t) {
        const ok = await ARS.confirmDialog({ title: 'Revocar aprobación', lines: ['Se eliminará la aprobación del SHA256 de ' + t.title + '. Si no tiene una firma válida, quedará bloqueado hasta que lo apruebes otra vez.'], okText: 'Revocar', okClass: 'danger' });
        if (!ok) return;
        try { const d = await ARS.post('/api/tools/revoke', { id: t.id, confirm: true }); ARS.toast('Aprobación revocada.', 'ok'); draw(d.tools); } catch (e) { ARS.toast(e.message, 'err'); }
      }
      function draw(tools) {
        clear(grid);
        if (!tools || !tools.length) { grid.append(el('div', { class: 'empty', text: 'No se encontró tools\\tools.json o está vacío.' })); return; }
        const order = { allowed: 0, pending: 1, missing: 2 };
        tools.slice().sort((a, b) => (order[a.allowed ? 'allowed' : (a.found ? 'pending' : 'missing')] - order[b.allowed ? 'allowed' : (b.found ? 'pending' : 'missing')]) || a.title.localeCompare(b.title))
          .forEach((t) => grid.append(toolCard(t)));
      }
      async function load() {
        reloadBtn.disabled = true;
        try {
          const d = await ARS.get('/api/tools');
          if (!alive) return;
          dirLine.textContent = d.toolsDir || '';
          draw(d.tools);
        } catch (e) { clear(grid).append(el('div', { class: 'banner fail', text: e.message })); } finally { reloadBtn.disabled = false; }
      }
      load();
      return () => { alive = false; };
    }
  };
})(window.ARS);
