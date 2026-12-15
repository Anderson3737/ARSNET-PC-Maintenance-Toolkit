/* ARSNET - Fase 4: inventario de equipos, historial por equipo con gráficas, fallos recurrentes y exportar/importar (ZIP). */
'use strict';

(function (ARS) {
  const { el, clear, badge, fmtDate, fmtSize } = ARS;
  ARS.views = ARS.views || {};

  ARS.nav.splice(ARS.nav.findIndex((n) => n.id === 'history'), 0, { id: 'equipos', label: 'Equipos', icon: 'pc' });

  function shortDate(iso) {
    const d = new Date(iso);
    return isNaN(d) ? '' : d.toLocaleDateString('es', { day: '2-digit', month: '2-digit', year: '2-digit' });
  }
  function relBadge(v) { return v === null || v === undefined ? '—' : badge(v < 4 ? 'FAIL' : (v < 7 ? 'WARNING' : 'PASS'), String(v)); }
  function freeBadge(p) { return p === null || p === undefined ? '—' : badge(p < 10 ? 'FAIL' : (p < 15 ? 'WARNING' : 'PASS'), p + ' %'); }

  // ------------------------------------------------------------------ Exportar
  async function exportZip(kind, id) {
    let d;
    try { d = await ARS.post('/api/export', { kind, id }); } catch (e) { ARS.toast(e.message, 'err'); return; }
    ARS.modal({
      title: 'Exportación creada',
      body: [
        el('dl', { class: 'kv' },
          el('dt', { text: 'Archivo' }), el('dd', { class: 'mono', text: d.name }),
          el('dt', { text: 'Contenido' }), el('dd', { text: d.sessions + ' sesión(es) · ' + d.files + ' archivo(s) · ' + fmtSize(d.size) }),
          el('dt', { text: 'Ubicación' }), el('dd', { class: 'mono', text: 'data\\exports\\' })),
        d.skipped && d.skipped.length ? el('p', { class: 'small muted mt', text: 'No se incluyeron ' + d.skipped.length + ' archivo(s) con extensión o nombre no admitidos (solo informes, JSON, CSV, TXT y XML).' }) : null,
        el('div', { class: 'notice mt', text: 'El ZIP contiene datos del cliente y del equipo. Para llevarlo a otro toolkit, cópialo en su carpeta data\\imports\\ y pulsa «Importar» en Equipos. ARSNET verifica el SHA256 de cada archivo al importarlo.' }),
        el('div', { class: 'actions mt' },
          el('a', { class: 'btn primary', href: ARS.fileUrl(d.file), download: d.name, text: 'Descargar ZIP' }),
          el('button', { class: 'btn ghost', type: 'button', text: 'Abrir carpeta de exportaciones', onclick: () => ARS.post('/api/data/open-folder', { which: 'exports' }).catch((e) => ARS.toast(e.message, 'err')) }))
      ]
    });
  }
  ARS.exportZip = exportZip;

  // ------------------------------------------------------------------ Importar (desde data\imports)
  async function importDialog(onDone) {
    const listBox = el('div', null, el('p', { class: 'muted', text: 'Buscando archivos…' }));
    const m = ARS.modal({
      title: 'Importar historial',
      wide: true,
      body: [
        el('p', { class: 'muted', text: 'Copia en data\\imports\\ los ZIP exportados desde otro toolkit ARSNET. Solo se añaden sesiones nuevas: nunca se sobrescribe una sesión que ya exista aquí.' }),
        el('div', { class: 'actions mt' },
          el('button', { class: 'btn', type: 'button', text: 'Abrir carpeta de importación', onclick: () => ARS.post('/api/data/open-folder', { which: 'imports' }).catch((e) => ARS.toast(e.message, 'err')) }),
          el('button', { class: 'btn ghost', type: 'button', text: 'Volver a buscar', onclick: () => load() })),
        listBox
      ]
    });
    async function load() {
      let d;
      try { d = await ARS.get('/api/imports'); } catch (e) { clear(listBox).append(el('div', { class: 'banner fail', text: e.message })); return; }
      clear(listBox);
      const files = d.files || [];
      if (!files.length) { listBox.append(el('div', { class: 'empty', text: 'No hay archivos ZIP en ' + d.folder })); return; }
      listBox.append(ARS.table(['Archivo', 'Equipo', 'Sesiones', 'Creado', 'Tamaño', 'Estado', ''], files.map((f) => {
        const btn = el('button', { class: 'btn small primary', type: 'button', text: 'Importar', disabled: !f.valid, onclick: () => doImport(f) });
        return [el('span', { class: 'mono', text: f.name }), f.equipoId || '—', f.sessions ? String(f.sessions) : '—', f.createdAt ? fmtDate(f.createdAt) + (f.createdOn ? ' · ' + f.createdOn : '') : '—', fmtSize(f.size),
          f.valid ? badge('PASS', 'VÁLIDO') : el('span', null, badge('FAIL', 'NO VÁLIDO'), el('div', { class: 'small muted', text: f.error || '' })), btn];
      })));
    }
    async function doImport(f) {
      const ok = await ARS.confirmDialog({
        title: 'Importar ' + f.name,
        lines: ['Se añadirán al equipo ' + f.equipoId + ' las sesiones del archivo que no existan ya en este toolkit (' + f.sessions + ' en el ZIP).', 'ARSNET valida rutas, extensiones, tamaños y el SHA256 de cada archivo antes de copiar nada. El ZIP se mueve a data\\imports\\importados\\ al terminar.'],
        okText: 'Importar'
      });
      if (!ok) return;
      try {
        const r = await ARS.post('/api/import', { name: f.name, confirm: true });
        const skipped = (r.skipped || []).length;
        ARS.toast('Importado ' + r.equipoId + ': ' + (r.imported || []).length + ' sesión(es) nueva(s)' + (skipped ? ', ' + skipped + ' ya existían' : '') + '.', 'ok');
        load();
        if (onDone) onDone(r);
      } catch (e) { ARS.toast(e.message, 'err'); load(); }
    }
    load();
    return m;
  }

  // ------------------------------------------------------------------ Vista: Equipos (inventario)
  ARS.views.equipos = {
    title: 'Equipos',
    subtitle: 'Inventario de los equipos atendidos con este toolkit, su historial y fallos recurrentes',
    render(root) {
      const filter = el('input', { type: 'search', placeholder: 'Filtrar por equipo, modelo, cliente o nombre del equipo…' });
      const box = el('div', { class: 'card' }, el('p', { class: 'muted', text: 'Cargando…' }));
      const importBtn = el('button', { class: 'btn', type: 'button', text: 'Importar…', onclick: () => importDialog(() => load()) });
      const exportsBtn = el('button', { class: 'btn ghost', type: 'button', text: 'Carpeta de exportaciones', onclick: () => ARS.post('/api/data/open-folder', { which: 'exports' }).catch((e) => ARS.toast(e.message, 'err')) });
      root.append(el('div', { class: 'card toolbar' }, filter, el('div', { class: 'actions' }, importBtn, exportsBtn)), el('div', { class: 'mt' }), box);
      let list = [];
      function draw() {
        const q = filter.value.trim().toLowerCase();
        const rows = list.filter((e) => !q || [e.id, e.model, e.manufacturer, e.clientName, e.computerName, e.biosSerial].join(' ').toLowerCase().includes(q));
        clear(box);
        if (!rows.length) { box.append(el('div', { class: 'empty', text: list.length ? 'Sin coincidencias.' : 'Todavía no hay equipos. Se registran al abrir una sesión (o al importar un historial).' })); return; }
        box.append(ARS.table(['Equipo', 'Modelo', 'Cliente', 'Sesiones', 'Última visita', 'Disco libre', 'Reliability', 'Repetidos'],
          rows.map((e) => {
            const p = e.lastPoint || {};
            return [el('span', null, el('strong', { text: e.id }), e.open ? el('span', { class: 'tag', text: 'sesión abierta' }) : null, el('div', { class: 'small muted', text: e.computerName || '' })),
              [e.manufacturer, e.model].filter(Boolean).join(' ') || '—', e.clientName || '—', String(e.sessions), fmtDate(e.lastSeen),
              freeBadge(p.freePct), relBadge(p.reliability), e.recurring ? badge('WARNING', e.recurring + ' REPETIDO(S)') : '—'];
          }),
          { onRowClick: (row, i) => ARS.navigate('equipo?id=' + encodeURIComponent(rows[i].id)) }));
        box.append(el('p', { class: 'small dim mt', text: rows.length + ' equipo(s). Clic en una fila para ver su historial y gráficas.' }));
      }
      async function load() {
        try { const d = await ARS.get('/api/equipos'); list = d.equipos || []; draw(); } catch (e) { clear(box).append(el('div', { class: 'banner fail', text: e.message })); }
      }
      filter.addEventListener('input', draw);
      load();
    }
  };

  // ------------------------------------------------------------------ Vista: ficha de un equipo
  const CHARTS = [
    { key: 'reliability', title: 'Reliability Index', unit: '', opts: { min: 0, max: 10, warn: 7, fail: 4, cls: 'c1' }, note: 'Estabilidad de Windows (0–10). Avisos por debajo de 7, fallo por debajo de 4.' },
    { key: 'freePct', title: 'Espacio libre del disco del sistema', unit: '%', opts: { min: 0, max: 100, warn: 15, fail: 10, cls: 'c2' }, note: 'Porcentaje libre. Aviso por debajo del 15 %, fallo por debajo del 10 %.' },
    { key: 'startup', title: 'Programas al inicio', unit: '', opts: { min: 0, warn: 20, higherIsWorse: true, cls: 'c3' }, note: 'Run keys + carpeta Startup. Aviso por encima de 20.' },
    { key: 'ramPct', title: 'RAM en uso', unit: '%', opts: { min: 0, max: 100, warn: 90, higherIsWorse: true, cls: 'c4' }, note: 'Lectura puntual en cada snapshot: depende de lo que estuviera abierto.' }
  ];

  ARS.views.equipo = {
    title: 'Equipo',
    subtitle: 'Historial, gráficas por sesión y fallos recurrentes',
    render(root) {
      const id = new URLSearchParams(location.hash.split('?')[1] || '').get('id') || '';
      root.append(el('p', { class: 'muted', text: 'Cargando…' }));
      Promise.all([ARS.loadChecklistCatalog(), ARS.get('/api/equipo?id=' + encodeURIComponent(id))])
        .then(([, d]) => { clear(root); draw(root, d); })
        .catch((e) => clear(root).append(el('div', { class: 'banner fail', text: e.message }), el('a', { class: 'btn mt', href: '#/equipos', text: 'Volver a Equipos' })));
    }
  };

  function draw(root, d) {
    const q = d.equipo || {};
    document.getElementById('viewTitle').textContent = 'Equipo ' + d.id;
    document.title = 'Equipo ' + d.id + ' · ARSNET';
    const sessions = d.sessions || [];
    root.append(el('div', { class: 'card' },
      el('div', { class: 'card-head' },
        el('div', null, el('h2', { text: d.id }), el('div', { class: 'small muted', text: [q.manufacturer, q.model].filter(Boolean).join(' ') || 'Modelo desconocido' })),
        el('div', { class: 'actions' },
          d.current ? el('a', { class: 'btn primary', href: '#/session', text: 'Sesión abierta' }) : null,
          el('button', { class: 'btn', type: 'button', text: 'Exportar equipo (ZIP)', onclick: () => exportZip('equipo', d.id) }),
          el('a', { class: 'btn ghost', href: '#/equipos', text: 'Volver' }))),
      el('dl', { class: 'kv' },
        el('dt', { text: 'Nombre del equipo' }), el('dd', { text: q.computerName || '—' }),
        el('dt', { text: 'Serial BIOS' }), el('dd', { class: 'mono', text: q.biosSerial || '—' }),
        el('dt', { text: 'Cliente' }), el('dd', { text: q.clientName || (sessions[0] && sessions[0].clientName) || '—' }),
        el('dt', { text: 'Primera visita' }), el('dd', { text: fmtDate(q.firstSeen) }),
        el('dt', { text: 'Última visita' }), el('dd', { text: fmtDate(q.lastSeen) }),
        el('dt', { text: 'Sesiones' }), el('dd', { text: String(sessions.length) }))));

    // Gráficas: un punto por snapshot (Before y After de cada sesión).
    const series = (d.series || []).slice().sort((a, b) => String(a.at || a.openedAt).localeCompare(String(b.at || b.openedAt)));
    // Si hay varias sesiones el mismo día, la etiqueta incluye la hora para distinguirlas.
    const days = series.map((p) => shortDate(p.at || p.openedAt));
    const sameDay = new Set(days).size < series.filter((p) => p.which !== 'after').length;
    const labelOf = (iso) => (sameDay ? new Date(iso).toLocaleString('es', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' }) : shortDate(iso));
    const pointsFor = (k) => series.map((p) => ({ value: p[k] === null || p[k] === undefined ? null : Number(p[k]), label: labelOf(p.at || p.openedAt) + (p.which === 'after' ? ' A' : ' B'), title: 'Sesión ' + p.sessionId + ' · ' + (p.which === 'after' ? 'After' : 'Before') + ' · ' + fmtDate(p.at) }));
    const evPoints = sessions.slice().reverse().filter((s) => s.events).map((s) => ({ value: Number(s.events.errors), label: shortDate(s.events.at || s.openedAt), title: 'Sesión ' + s.id + ' · ' + s.events.system + ' System + ' + s.events.application + ' Application en ' + s.events.days + ' día(s)' }));
    const charts = CHARTS.map((c) => {
      const pts = pointsFor(c.key);
      const last = pts.filter((p) => p.value !== null).slice(-1)[0];
      return chartCard(c.title, last ? last.value + (c.unit ? ' ' + c.unit : '') : '—', c.note, ARS.historyChart(pts, Object.assign({ unit: c.unit, label: c.title }, c.opts)));
    });
    const lastEv = evPoints.slice(-1)[0];
    charts.push(chartCard('Errores en el registro de eventos', lastEv ? String(lastEv.value) : '—', 'Errores y críticos de System + Application en el periodo de cada Event Log Analyzer de la sesión (normalmente 7 días).',
      ARS.historyChart(evPoints, { min: 0, higherIsWorse: true, cls: 'c5', label: 'Errores de eventos' })));
    root.append(el('h3', { class: 'section-title', text: 'Evolución' }),
      series.length ? el('p', { class: 'small muted', text: 'Cada punto es un snapshot: B = Before (al abrir la sesión), A = After (al terminar). Pasa el ratón por un punto para ver la sesión. Las líneas discontinuas marcan los umbrales.' })
        : el('div', { class: 'notice', text: 'Todavía no hay snapshots en el historial de este equipo.' }),
      el('div', { class: 'grid cols-2 mt' }, charts));

    // Fallos recurrentes
    const rec = d.recurring || [];
    root.append(el('h3', { class: 'section-title', text: 'Problemas repetidos' }),
      el('div', { class: 'card' }, rec.length
        ? [el('p', { class: 'small muted', text: 'Mismo hallazgo FAIL o WARNING en 2 o más sesiones (mismo módulo y título, sin contar las cifras). Un problema que vuelve tras repararlo suele apuntar a una causa de fondo: hardware, driver o hábitos de uso.' }),
          ARS.table(['Hallazgo', 'Origen', 'Peor estado', 'Sesiones', 'Primera vez', 'Última vez'], rec.map((r) => [r.title, r.source, badge(r.status), String(r.count), fmtDate(r.first), fmtDate(r.last)]))]
        : el('p', { class: 'muted', text: sessions.length > 1 ? 'Ningún hallazgo se repite entre sesiones.' : 'Hace falta más de una sesión para detectar problemas repetidos.' })));

    // Sesiones
    root.append(el('h3', { class: 'section-title', text: 'Sesiones (' + sessions.length + ')' }),
      el('div', { class: 'card' }, sessions.length
        ? ARS.table(['Apertura', 'Sesión', 'Técnico', 'Perfil', 'Estado', 'Before → After', 'Hallazgos', ''], sessions.map((s) => [
          fmtDate(s.openedAt), el('span', { class: 'mono', text: s.id }), s.technician || '—', ARS.profileLabel(s.profile),
          badge(s.state === 'OPEN' ? 'RUNNING' : 'COMPLETED', s.state === 'OPEN' ? 'ABIERTA' : 'CERRADA'),
          el('span', { class: 'inline' }, s.beforeStatus ? badge(s.beforeStatus) : '—', '→', s.afterStatus ? badge(s.afterStatus) : '—'),
          s.findingCount ? String(s.findingCount) : '0',
          el('span', { class: 'actions' },
            el('button', { class: 'btn small ghost', type: 'button', text: 'Detalle', onclick: (e) => { e.stopPropagation(); ARS.sessionDetail(s.id); } }),
            s.reportHtml ? el('a', { class: 'btn small ghost', href: ARS.fileUrl(s.reportHtml), target: '_blank', rel: 'noopener', text: 'Reporte', onclick: (e) => e.stopPropagation() }) : null,
            el('button', { class: 'btn small', type: 'button', text: 'Exportar', onclick: (e) => { e.stopPropagation(); exportZip('session', s.id); } }))]))
        : el('div', { class: 'empty', text: 'Sin sesiones.' })));
  }

  function chartCard(title, value, note, chart) {
    return el('div', { class: 'card' },
      el('div', { class: 'card-head' }, el('h2', { text: title }), el('span', { class: 'chart-last', text: value })),
      chart,
      el('div', { class: 'small dim', text: note }));
  }
})(window.ARS);
