/* ARSNET - vistas generales: Dashboard, Herramientas, Actividad, Auditoría, Ayuda (Diagnóstico en diag.js). */
'use strict';

(function (ARS) {
  const { el, clear, badge, modeChip, fmtDate, fmtTime, fmtDuration, fmtUptime, fmtRate } = ARS;
  ARS.views = ARS.views || {};
  ARS.nav = ARS.nav || [];

  ARS.nav.push(
    { group: 'General' },
    { id: 'dashboard', label: 'Dashboard', icon: 'dashboard' },
    { id: 'session', label: 'Sesión', icon: 'session' },
    { id: 'repair', label: 'Repair Center', icon: 'repair' },
    { id: 'tools', label: 'Herramientas Windows', icon: 'tools' },
    { group: 'Registro' },
    { id: 'history', label: 'Historial', icon: 'history' },
    { id: 'activity', label: 'Actividad', icon: 'activity' },
    { id: 'audit', label: 'Auditoría', icon: 'audit' },
    { group: 'Ayuda' },
    { id: 'help', label: 'Ayuda y seguridad', icon: 'help' }
  );

  // ------------------------------------------------------------------ Tarjeta de métrica
  function statCard(label) {
    const value = el('div', { class: 'value', text: '—' });
    const sub = el('div', { class: 'sub', text: '' });
    const barFill = el('span');
    const bar = el('div', { class: 'bar hidden' }, barFill);
    const corner = el('div', { class: 'corner' });
    const root = el('div', { class: 'card stat' }, corner, el('div', { class: 'label', text: label }), value, sub, bar);
    return {
      root,
      set(v, s) { value.textContent = v === null || v === undefined ? '—' : v; if (s !== undefined) sub.textContent = s || ''; },
      bar(pct, warnAt, failAt) {
        bar.classList.remove('hidden');
        const p = Math.max(0, Math.min(100, Number(pct) || 0));
        barFill.style.width = p + '%';
        barFill.className = failAt !== undefined && p >= failAt ? 'fail' : (warnAt !== undefined && p >= warnAt ? 'warn' : '');
      },
      badge(status) { clear(corner); if (status) corner.append(badge(status)); }
    };
  }

  // ------------------------------------------------------------------ Dashboard
  ARS.views.dashboard = {
    title: 'Dashboard',
    subtitle: 'Estado general del equipo y métricas en vivo',
    render(root) {
      let alive = true;
      const S = {
        win: statCard('Windows'), cpu: statCard('CPU'), ram: statCard('RAM'), diskAct: statCard('Actividad de disco'),
        free: statCard('Disco del sistema'), uptime: statCard('Uptime'), rel: statCard('Reliability Index'),
        av: statCard('Antivirus'), reboot: statCard('Reinicio pendiente'), startup: statCard('Startup Items')
      };
      const identity = el('div', { class: 'muted', text: 'Leyendo información del equipo…' });
      const snapBtn = el('button', { class: 'btn primary', type: 'button', text: 'Actualizar snapshot' });
      const detailBtn = el('button', { class: 'btn ghost', type: 'button', text: 'Ver detalle', disabled: true });
      const findingsBox = el('div', null, el('p', { class: 'muted', text: 'Analizando…' }));
      const snapState = el('span');
      const chartBox = el('div');
      const legend = el('div', { class: 'legend' });
      const netLine = el('div', { class: 'muted small' });
      const recBox = el('div', null, el('p', { class: 'muted', text: 'Calculando…' }));
      const recMeta = el('div', { class: 'small muted' });
      const recBtn = el('button', { class: 'btn small ghost', type: 'button', text: 'Actualizar', onclick: () => loadRecs() });
      let lastResult = null;

      const quick = ['open_taskmgr', 'open_reliability', 'open_eventvwr', 'open_storage', 'open_cleanmgr', 'open_startupapps', 'open_windows_security', 'open_windowsupdate']
        .filter((id) => ARS.state.actions[id])
        .map((id) => el('button', { class: 'btn small', type: 'button', text: ARS.state.actions[id].title, onclick: () => ARS.runAction(id) }));

      root.append(
        el('div', { class: 'card hero' },
          el('div', { class: 'card-head' },
            el('div', null, el('h2', { text: ARS.state.status.computer }), identity),
            el('div', { class: 'actions' }, snapState, detailBtn, snapBtn))),
        el('h3', { class: 'section-title', text: 'Métricas' }),
        el('div', { class: 'grid stats' }, Object.values(S).map((s) => s.root)),
        el('div', { class: 'grid cols-2' },
          el('div', { class: 'card' },
            el('div', { class: 'card-head' }, el('h2', { text: 'Rendimiento en vivo (últimos 10 min)' })),
            chartBox, legend, netLine),
          el('div', { class: 'card' },
            el('div', { class: 'card-head' }, el('h2', { text: 'Accesos rápidos' })),
            el('div', { class: 'actions', style: null }, quick),
            el('h3', { class: 'section-title', text: 'Flujo recomendado' }),
            el('ol', { class: 'steps' },
              el('li', null, el('a', { href: '#/session', text: 'Abre una sesión' }), ' con el ID del equipo y la autorización del cliente: el snapshot Before se toma solo.'),
              el('li', null, el('span', null, 'Ejecuta el ', el('a', { href: '#/diag', text: 'Diagnóstico completo' }), ' (o ', el('a', { href: '#/slowpc', text: 'PC lento' }), ' según el síntoma) y sigue la checklist Quick Verification.')),
              el('li', null, 'En el ', el('a', { href: '#/repair', text: 'Repair Center' }), ': pre-check, Restore Point, DISM → SFC → reinicio → SFC.'),
              el('li', { text: 'Completa Maintenance / Physical Cleaning según el perfil.' }),
              el('li', { text: 'Snapshot After, Final Verification y reporte HTML + PDF para el cliente.' })))),
        el('h3', { class: 'section-title', text: 'Recomendaciones' }),
        el('div', { class: 'card' },
          el('div', { class: 'card-head' }, el('div', null, el('h2', { text: 'Qué revisar en este equipo' }), recMeta), el('div', { class: 'actions' }, recBtn)),
          recBox),
        el('h3', { class: 'section-title', text: 'Hallazgos del snapshot' }),
        el('div', { class: 'card' }, findingsBox)
      );

      function applySnapshot(result) {
        lastResult = result;
        detailBtn.disabled = false;
        const m = result.metrics || {};
        identity.textContent = [m.manufacturer, m.model].filter(Boolean).join(' ') + (m.biosSerial ? ' · S/N ' + m.biosSerial : '') + ' · capturado ' + fmtTime(m.capturedAt);
        S.win.set(m.osDisplayVersion || '—', (m.osName || '') + ' · build ' + (m.osBuild || ''));
        S.cpu.set(m.cpuLoadPct !== undefined ? m.cpuLoadPct + ' %' : '—', (m.cpuName || '') + ' · ' + m.cpuCores + 'C/' + m.cpuLogical + 'T');
        S.ram.set(m.ramUsedPct + ' %', `${m.ramTotalGB} GB instalados`);
        S.ram.bar(m.ramUsedPct, 80, 90);
        S.free.set(m.sysDriveFreeGB + ' GB libres', `${m.sysDrive} · ${m.sysDriveFreePct} % libre de ${m.sysDriveSizeGB} GB`);
        S.free.bar(100 - m.sysDriveFreePct, 85, 90);
        S.uptime.set(fmtUptime(m.uptimeHours), 'Desde ' + fmtDate(m.lastBoot) + (m.fastStartup ? ' · Fast Startup activo' : ''));
        S.uptime.badge(m.uptimeHours >= 168 ? 'WARNING' : null);
        if (m.reliability) {
          S.rel.set(m.reliability.value + ' / 10', 'Calculado ' + fmtDate(m.reliability.at));
          S.rel.badge(m.reliability.value < 4 ? 'FAIL' : (m.reliability.value < 7 ? 'WARNING' : 'PASS'));
        } else { S.rel.set('—', 'No disponible'); S.rel.badge('NOT_AVAILABLE'); }
        const av = m.antivirus || {};
        if (av.active) {
          S.av.set(av.active, av.activeUpToDate ? 'Definiciones al día' : 'Security Center: definiciones desactualizadas');
          S.av.badge(av.activeUpToDate ? 'PASS' : 'WARNING');
        } else if (av.available) { S.av.set('Ninguno activo', ''); S.av.badge('FAIL'); }
        else { S.av.set('—', 'Security Center no disponible'); S.av.badge('NOT_AVAILABLE'); }
        const pr = m.pendingReboot || {};
        S.reboot.set(pr.pending ? 'Sí' : 'No', pr.pending ? (pr.reasons || []).join(', ') : 'Windows Update / CBS');
        S.reboot.badge(pr.pending ? 'WARNING' : 'PASS');
        S.startup.set(String(m.startupCount), 'Run keys + carpeta Startup');
        clear(findingsBox).append(ARS.renderResult(result));
        snapState.replaceChildren(badge(result.status));
      }

      async function loadSnapshot(force) {
        snapBtn.disabled = true;
        snapState.replaceChildren(badge('RUNNING'));
        try {
          let detail = null;
          const lastId = ARS.state.status.lastSnapshotJob;
          if (!force && lastId) {
            detail = await ARS.get('/api/job?id=' + encodeURIComponent(lastId)).catch(() => null);
            if (detail && detail.job.state === 'RUNNING') detail = await ARS.trackJob(lastId);
          }
          if (!detail || detail.job.state !== 'COMPLETED') {
            detail = await ARS.runAction('system_snapshot', { showViewer: false });
            await ARS.refreshStatus();
          }
          if (!alive) return;
          if (detail && detail.job && detail.job.result && detail.job.result.metrics && detail.job.result.metrics.osName) applySnapshot(detail.job.result);
          else if (detail && detail.job) { clear(findingsBox).append(ARS.renderResult(detail.job.result)); snapState.replaceChildren(badge(detail.job.state)); }
        } finally { snapBtn.disabled = false; }
        loadRecs();
      }
      snapBtn.addEventListener('click', () => loadSnapshot(true));

      // Recomendaciones: reglas fijas con la evidencia y el umbral visibles (lib\Recommendations.ps1).
      function recItem(r) {
        const btns = (r.actions || []).filter((id) => ARS.state.actions[id]).map((id) => el('button', { class: 'btn small ' + (ARS.state.actions[id].mode === 'M' ? 'warn' : ''), type: 'button', text: ARS.state.actions[id].title, onclick: () => ARS.runAction(id) }));
        if (r.view) btns.push(el('a', { class: 'btn small ghost', href: r.view, text: 'Ir' }));
        return el('li', { class: 'rec ' + r.status }, badge(r.status),
          el('div', { class: 'r-body' },
            el('div', { class: 'r-title', text: r.title }),
            r.evidence ? el('div', { class: 'r-ev' }, el('span', { class: 'dim', text: 'Evidencia: ' }), r.evidence) : null,
            r.threshold ? el('div', { class: 'r-thr' }, el('span', { class: 'dim', text: 'Regla: ' }), r.threshold) : null,
            r.advice ? el('div', { class: 'r-adv', text: r.advice }) : null,
            btns.length ? el('div', { class: 'actions' }, btns) : null));
      }
      async function loadRecs() {
        recBtn.disabled = true;
        try {
          const d = await ARS.get('/api/recommendations');
          if (!alive) return;
          const items = d.items || [];
          const todo = items.filter((r) => r.status !== 'PASS');
          const ok = items.filter((r) => r.status === 'PASS');
          recMeta.textContent = (d.snapshotAt ? 'Snapshot ' + fmtDate(d.snapshotAt) + (d.from && d.from.startsWith('session') ? ' (sesión)' : '') : 'Sin snapshot') + (d.equipoId ? ' · equipo ' + d.equipoId : '') + ' · reglas fijas: cada recomendación muestra su evidencia y su umbral';
          clear(recBox).append(el('div', { class: 'actions' }, ['FAIL', 'WARNING', 'INFO', 'NOT_TESTED', 'PASS'].map((k) => (d.counts && d.counts[k] ? badge(k, d.counts[k] + ' ' + k) : null))));
          if (!todo.length) recBox.append(el('p', { class: 'muted mt', text: 'Nada que revisar según las reglas.' }));
          else recBox.append(el('ul', { class: 'recs' }, todo.map(recItem)));
          if (ok.length) recBox.append(el('details', { class: 'mt' }, el('summary', { text: ok.length + ' comprobación(es) correctas' }), el('ul', { class: 'recs' }, ok.map(recItem))));
        } catch (e) { if (alive) clear(recBox).append(el('p', { class: 'muted', text: 'No se pudieron calcular: ' + e.message })); } finally { recBtn.disabled = false; }
      }
      detailBtn.addEventListener('click', () => {
        if (lastResult) ARS.modal({ title: 'Snapshot del sistema', body: ARS.renderResult(lastResult), wide: true });
      });

      async function pollMetrics() {
        if (!alive) return;
        try {
          const d = await ARS.get('/api/metrics');
          const smp = d.samples || [];
          const last = smp[smp.length - 1];
          if (last) {
            S.cpu.set(last.cpu + ' %'); S.cpu.bar(last.cpu, 80, 95);
            S.ram.set(last.ram + ' %'); S.ram.bar(last.ram, 80, 90);
            if (last.disk !== null && last.disk !== undefined) { S.diskAct.set(last.disk + ' %', 'Tiempo activo del disco (todas las unidades)'); S.diskAct.bar(last.disk, 80, 95); }
            netLine.textContent = 'Red (todas las interfaces): ' + fmtRate(last.net);
          }
          clear(chartBox).append(ARS.lineChart([
            { cls: 's-cpu', values: smp.map((s) => s.cpu) },
            { cls: 's-ram', values: smp.map((s) => s.ram) },
            { cls: 's-disk', values: smp.map((s) => s.disk) }
          ], { label: 'CPU, RAM y disco' }));
          legend.replaceChildren(
            el('span', null, el('i', { class: 'l-cpu' }), 'CPU ' + (last ? last.cpu + ' %' : '')),
            el('span', null, el('i', { class: 'l-ram' }), 'RAM ' + (last ? last.ram + ' %' : '')),
            el('span', null, el('i', { class: 'l-disk' }), 'Disco ' + (last && last.disk !== null ? last.disk + ' %' : '')),
            el('span', { text: smp.length < 2 ? 'Recolectando muestras…' : smp.length + ' muestras cada ' + d.intervalSec + ' s' }));
        } catch (e) { /* el banner de conexión informa */ }
        if (alive) setTimeout(pollMetrics, 3000);
      }

      loadSnapshot(false);
      pollMetrics();
      return () => { alive = false; };
    }
  };

  // ------------------------------------------------------------------ Herramientas
  ARS.views.tools = {
    title: 'Herramientas de Windows',
    subtitle: 'Abre las consolas nativas de Windows y ejecuta acciones rápidas',
    render(root) {
      const actions = Object.values(ARS.state.actions);
      const groups = {};
      for (const a of actions.filter((x) => x.category === 'tools')) (groups[a.group || 'Otras'] = groups[a.group || 'Otras'] || []).push(a);
      const quick = actions.filter((x) => x.category === 'network' && x.kind !== 'open');

      function toolCard(a) {
        const btn = el('button', { class: 'btn ' + (a.mode === 'M' ? 'warn' : ''), type: 'button', text: a.kind === 'open' ? 'Abrir' : 'Ejecutar', onclick: () => ARS.runAction(a.id) });
        return el('div', { class: 'card tool' },
          el('div', { class: 't-head' }, el('h3', { text: a.title }), modeChip(a.mode)),
          el('div', { class: 't-desc', text: a.description || '' }),
          el('div', { class: 't-foot' },
            el('span', { class: 'small muted', text: a.confirm ? 'Pide confirmación' : (a.requiresAdmin ? 'Requiere administrador' : '') }),
            btn));
      }
      root.append(el('div', { class: 'notice', text: 'Las herramientas se abren en Windows, fuera del navegador. ARSNET registra en la auditoría cada apertura. Los cambios que hagas dentro de esas herramientas son manuales y conviene documentarlos.' }));
      for (const g of ['Rendimiento', 'Diagnóstico', 'Hardware', 'Almacenamiento', 'Seguridad', 'Red', 'Sistema', 'Otras']) {
        if (!groups[g]) continue;
        root.append(el('h3', { class: 'section-title', text: g }), el('div', { class: 'grid tools' }, groups[g].map(toolCard)));
      }
      if (quick.length) root.append(el('h3', { class: 'section-title', text: 'Acciones rápidas' }), el('div', { class: 'grid tools' }, quick.map(toolCard)));
    }
  };

  // ------------------------------------------------------------------ Actividad
  ARS.views.activity = {
    title: 'Actividad',
    subtitle: 'Acciones ejecutadas por ARSNET (incluye ejecuciones anteriores)',
    render(root) {
      let alive = true;
      const box = el('div', { class: 'card' }, el('p', { class: 'muted', text: 'Cargando…' }));
      root.append(box);
      async function load() {
        if (!alive) return;
        try {
          const d = await ARS.get('/api/jobs');
          clear(box);
          if (!d.jobs.length) { box.append(el('div', { class: 'empty', text: 'Todavía no se ejecutó ninguna acción.' })); }
          else {
            box.append(ARS.table(['Inicio', 'Acción', 'Tipo', 'Estado', 'Resultado', 'Duración', 'Elevado'],
              d.jobs.map((j) => [fmtDate(j.startedAt), j.title, modeChip(j.mode), badge(j.state), j.resultStatus ? badge(j.resultStatus) : '—', fmtDuration(j.durationSec), j.elevated ? 'Sí' : 'No']),
              { onRowClick: (row, i) => ARS.jobViewer(d.jobs[i].id) }));
          }
        } catch (e) { /* banner */ }
        if (alive) setTimeout(load, 3000);
      }
      load();
      return () => { alive = false; };
    }
  };

  // ------------------------------------------------------------------ Auditoría
  const EVENT_LABEL = {
    'server.start': 'Servidor iniciado', 'server.stop': 'Servidor detenido', 'server.relaunch-admin': 'Reinicio como administrador',
    'server.elevation-denied': 'Elevación denegada', 'server.shutdown-requested': 'Cierre solicitado',
    'action.start': 'Acción iniciada', 'action.finish': 'Acción terminada', 'action.cancel': 'Acción cancelada',
    'action.error': 'Error al iniciar', 'action.blocked': 'Acción bloqueada', 'action.rejected': 'Acción rechazada',
    'tool.open': 'Herramienta abierta', 'tool.open-failed': 'Error al abrir herramienta', 'security.reject': 'Petición rechazada (seguridad)',
    'session.open': 'Sesión abierta', 'session.close': 'Sesión cerrada', 'session.authorize': 'Autorización del cliente',
    'session.snapshot': 'Snapshot de sesión', 'session.update': 'Sesión actualizada', 'session.checklist': 'Checklist',
    'session.report': 'Reporte generado', 'session.open-folder': 'Carpeta de sesión abierta'
  };
  ARS.views.audit = {
    title: 'Auditoría',
    subtitle: 'Registro append-only de lo que ARSNET hizo en este equipo (data\\audit)',
    render(root) {
      const filter = el('input', { type: 'search', placeholder: 'Filtrar por evento, acción o texto…' });
      const box = el('div', { class: 'card' }, el('p', { class: 'muted', text: 'Cargando…' }));
      root.append(el('div', { class: 'card' }, filter), el('div', { class: 'grid' }), box);
      let entries = [];
      function draw() {
        const q = filter.value.trim().toLowerCase();
        const rows = entries.filter((e) => !q || JSON.stringify(e).toLowerCase().includes(q)).map((e) => {
          const detail = [];
          if (e.reason) detail.push('motivo: ' + e.reason);
          if (e.summary) detail.push(e.summary);
          if (e.exitCode !== undefined && e.exitCode !== null) detail.push('exit ' + e.exitCode);
          if (e.durationSec) detail.push(fmtDuration(e.durationSec));
          if (e.path) detail.push(e.method + ' ' + e.path);
          if (e.error) detail.push(e.error);
          if (e.version) detail.push('v' + e.version + ' · puerto ' + e.port);
          if (e.equipoId) detail.push('equipo ' + e.equipoId);
          if (e.list) detail.push(e.list + '/' + e.item + ' = ' + e.state);
          if (e.which) detail.push(e.which);
          if (e.note) detail.push(e.note);
          return [fmtDate(e.ts), EVENT_LABEL[e.event] || e.event, e.action || '', e.result ? badge(e.result) : (e.state ? badge(e.state) : ''), e.elevated ? 'Sí' : 'No', detail.join(' · ')];
        });
        clear(box).append(rows.length ? ARS.table(['Fecha', 'Evento', 'Acción', 'Resultado', 'Elevado', 'Detalle'], rows) : el('div', { class: 'empty', text: 'Sin entradas.' }));
      }
      filter.addEventListener('input', draw);
      ARS.get('/api/audit?limit=500').then((d) => { entries = d.entries || []; draw(); }).catch((e) => ARS.toast(e.message, 'err'));
    }
  };

  // ------------------------------------------------------------------ Ayuda
  ARS.views.help = {
    title: 'Ayuda y seguridad',
    subtitle: 'Cómo usar ARSNET, qué significa cada estado y cómo protege el equipo',
    render(root) {
      const st = ARS.state.status;
      const legend = ['PASS', 'WARNING', 'FAIL', 'INFO', 'NOT_TESTED', 'RUNNING', 'REQUIRES_ADMIN', 'NOT_AVAILABLE', 'NOT_INTERPRETED', 'CANCELLED', 'TIMEOUT', 'ERROR'];
      const relaunch = el('button', { class: 'btn primary', type: 'button', text: 'Reiniciar como administrador', disabled: st.isAdmin, onclick: () => ARS.relaunchAdmin() });
      const shutdown = el('button', { class: 'btn danger', type: 'button', text: 'Cerrar ARSNET', onclick: () => ARS.shutdown() });
      root.append(
        el('div', { class: 'grid cols-2' },
          el('div', { class: 'card' },
            el('h2', { text: 'Uso básico' }),
            el('ol', { class: 'steps' },
              el('li', { text: 'Ejecuta START-ARSNET.bat (lectura) o START-ARSNET-ADMIN.bat (reparaciones).' }),
              el('li', { text: 'Mantén abierta la ventana de consola: es el servidor local.' }),
              el('li', { text: 'Abre una Sesión por equipo: guarda Before/After, checklists, reparaciones y genera el reporte. La Guía del perfil te lleva paso a paso.' }),
              el('li', { text: 'Revisa el Dashboard (con sus Recomendaciones) y ejecuta Diagnóstico antes de tocar nada: eventos, BSOD, seguridad, Windows Update, red, hardware, batería, inicio, software y temperaturas.' }),
              el('li', { text: 'Si el cliente se queja de lentitud, usa PC lento con el síntoma que describe.' }),
              el('li', { text: 'Safe Cleanup analiza primero y borra solo las categorías que elijas (archivos de más de 24 h).' }),
              el('li', { text: 'En Equipos ves la evolución de cada equipo entre visitas y puedes exportar o importar su historial.' }),
              el('li', { text: 'Las acciones que modifican Windows piden confirmación y quedan auditadas.' }),
              el('li', { text: 'Para salir, usa “Cerrar ARSNET” o Ctrl+C en la consola.' }))),
          el('div', { class: 'card' },
            el('h2', { text: 'Este equipo' }),
            el('dl', { class: 'kv' },
              el('dt', { text: 'Versión' }), el('dd', { text: st.version }),
              el('dt', { text: 'Equipo / usuario' }), el('dd', { text: st.computer + ' · ' + st.user }),
              el('dt', { text: 'Privilegios' }), el('dd', null, st.isAdmin ? badge('PASS', 'ADMIN') : badge('REQUIRES_ADMIN', 'ESTÁNDAR')),
              el('dt', { text: 'Interfaz' }), el('dd', { text: 'http://127.0.0.1:' + st.port + ' (solo este equipo)' }),
              el('dt', { text: 'Modo' }), el('dd', { text: st.install && st.install.mode === 'installed'
                ? 'Instalado en este PC' + (st.install.installedAt ? ' (desde ' + fmtDate(st.install.installedAt) + ')' : '')
                : 'Portable (sin instalar)' }),
              el('dt', { text: 'Toolkit' }), el('dd', { class: 'mono', text: st.root }),
              el('dt', { text: 'Datos' }), el('dd', { class: 'mono', text: st.dataDir }),
              el('dt', { text: 'Integridad' }), el('dd', { text: (st.manifest && st.manifest.message) || '—' }),
              el('dt', { text: 'Modo solo lectura' }), el('dd', { text: st.readOnlyMode ? 'Activo' : 'No' })),
            el('div', { class: 'actions card-actions' }, relaunch, shutdown))),
        el('h3', { class: 'section-title', text: 'Estados' }),
        el('div', { class: 'card' }, el('dl', { class: 'kv' }, legend.flatMap((s) => [el('dt', null, badge(s)), el('dd', { text: ARS.STATUS_LABEL[s] })]))),
        el('h3', { class: 'section-title', text: 'Tipos de acción' }),
        el('div', { class: 'card' }, el('dl', { class: 'kv' },
          el('dt', null, modeChip('R')), el('dd', { text: 'Lee información; no cambia nada en Windows.' }),
          el('dt', null, modeChip('M')), el('dd', { text: 'Modifica Windows: exige confirmación explícita y queda auditada.' }),
          el('dt', null, modeChip('O')), el('dd', { text: 'Abre una herramienta nativa de Windows; lo que hagas dentro es manual.' }),
          el('dt', null, modeChip('MANUAL')), el('dd', { text: 'Paso manual de checklist: lo realiza y marca el técnico.' }))),
        el('h3', { class: 'section-title', text: 'Seguridad' }),
        el('div', { class: 'card' }, el('ul', null,
          el('li', { text: 'El servidor escucha solo en 127.0.0.1: no es accesible desde la red.' }),
          el('li', { text: 'Cada ejecución genera un token aleatorio; se rechazan peticiones de otros sitios web (Host/Origin).' }),
          el('li', { text: 'Solo se ejecutan acciones de una lista fija; no existe ejecución de comandos arbitrarios.' }),
          el('li', { text: 'Las acciones que modifican Windows exigen confirmación en el servidor, no solo en la interfaz.' }),
          el('li', { text: 'Todo queda en data\\audit (fecha, acción, usuario, elevación, exit code y resultado).' }),
          el('li', { text: 'ARSNET no envía datos fuera del equipo, no limpia el registro, no borra archivos del cliente (Descargas, Escritorio, Documentos) y nunca desactiva Defender, Firewall ni Windows Update.' }),
          el('li', { text: 'Las herramientas de tools\\ solo se abren con firma válida del editor o con un SHA256 que aprobaste; si el archivo cambia, se bloquea.' }),
          el('li', { text: 'La única prueba que sale del equipo es la de red, y solo cuando la lanzas: ping al gateway, 1.1.1.1 y 8.8.8.8, DNS de www.microsoft.com, http://www.msftconnecttest.com/connecttest.txt y HEAD a https://www.microsoft.com/. No envía datos del equipo.' }))));
    }
  };
})(window.ARS);
