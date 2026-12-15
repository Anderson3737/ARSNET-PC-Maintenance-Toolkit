/* ARSNET - Fase 3: Diagnóstico avanzado, asistente PC lento y guía de Registry Maintenance. */
'use strict';

(function (ARS) {
  const { el, clear, badge, modeChip, fmtDate, fmtDuration } = ARS;
  ARS.views = ARS.views || {};

  ARS.nav.splice(ARS.nav.findIndex((n) => n.group === 'Registro'), 0,
    { group: 'Diagnóstico' },
    { id: 'diag', label: 'Diagnóstico', icon: 'diag' },
    { id: 'slowpc', label: 'PC lento', icon: 'gauge' },
    { id: 'registry', label: 'Registry Maintenance', icon: 'registry' });

  // Módulos de diagnóstico (solo lectura) en el orden en que conviene revisarlos.
  const MODULES = [
    { id: 'diag_events', icon: 'events', short: 'Errores de System y Application agrupados, con detectores de apagados, BSOD, disco, hardware, servicios y aplicaciones.' },
    { id: 'diag_bsod', icon: 'events', short: 'Pantallas azules de 90 días, minidumps y configuración de volcados.' },
    { id: 'diag_security', icon: 'shield', short: 'Antivirus, firmas, amenazas, Firewall, UAC, Secure Boot, TPM y BitLocker.' },
    { id: 'diag_update', icon: 'update', short: 'Soporte de la versión, última actualización, fallos con su código, reinicio y servicios.' },
    { id: 'diag_network', icon: 'net', short: 'Adaptador → IP → gateway → Internet → DNS → HTTP → HTTPS. Indica la capa que falla.' },
    { id: 'diag_hardware', icon: 'cpu', short: 'Equipo, BIOS, CPU, RAM, GPU, discos (SMART), volúmenes y Device Manager.' },
    { id: 'diag_battery', icon: 'battery', short: 'Salud frente a la capacidad de diseño, ciclos e informe de batería de Windows.' },
    { id: 'diag_startup', icon: 'startup', short: 'Programas, tareas y servicios que arrancan con Windows, con firma digital.' },
    { id: 'diag_software', icon: 'apps', short: 'Inventario con CSV; señala optimizadores, acceso remoto y software sin soporte.' },
    { id: 'diag_temps', icon: 'thermo', short: 'CPU, GPU y discos desde LibreHardwareMonitor u OpenHardwareMonitor abierto (Herramientas externas). Sin ellos: No disponible.' }
  ];
  const RUN_ALL_CONCURRENCY = 3; // el servidor admite 4 lecturas a la vez: se deja una libre

  function jobStatus(j) { return j ? (j.state === 'RUNNING' ? 'RUNNING' : (j.resultStatus || j.state)) : 'NOT_TESTED'; }

  function sessionNotices(box, state) {
    clear(box);
    if (!state) return;
    if (!state.session) box.append(el('div', { class: 'notice' }, el('span', { text: 'Sin sesión abierta: los diagnósticos quedan en la auditoría pero no en un reporte. ' }), el('a', { class: 'btn small', href: '#/session', text: 'Abrir sesión' })));
    else box.append(el('div', { class: 'notice', text: 'Sesión ' + state.session.equipoId + ': cada diagnóstico se añade a la sesión y su resultado aparece en el reporte y en las checklists.' }));
    if (!state.isAdmin) box.append(el('div', { class: 'notice admin' }, el('span', { text: 'Sin elevar: SMART, BitLocker, TPM detallado, Defender Quick Scan, renovar IP e informe de energía requieren administrador. El resto funciona igual. ' }),
      el('button', { class: 'btn small primary', type: 'button', text: 'Reiniciar como administrador', onclick: () => ARS.relaunchAdmin() })));
  }

  // ------------------------------------------------------------------ Vista: Diagnóstico
  ARS.views.diag = {
    title: 'Diagnóstico',
    subtitle: 'Eventos, BSOD, seguridad, Windows Update, red, hardware, batería, inicio y software (solo lectura)',
    render(root) {
      let alive = true;
      let timer = null;
      let state = null;
      let runningAll = false;
      const notices = el('div', { class: 'stack' });
      const days = el('select', { 'aria-label': 'Días del Event Log Analyzer', title: 'Periodo del Event Log Analyzer' }, ['1', '7', '30'].map((d) => el('option', { value: d, text: 'Eventos: ' + d + (d === '1' ? ' día' : ' días') })));
      days.value = '7';
      const runAllBtn = el('button', { class: 'btn primary', type: 'button', text: 'Ejecutar todos' });
      const progress = el('span', { class: 'small muted' });
      const cards = {};
      const grid = el('div', { class: 'grid diag' });

      for (const mod of MODULES) {
        const a = ARS.state.actions[mod.id];
        if (!a) continue;
        const status = el('div', { class: 'last-run' });
        const counts = el('div', { class: 'd-counts' });
        const hint = el('div', { class: 'd-hint' });
        const extra = el('div', { class: 'actions' });
        const runBtn = el('button', { class: 'btn small primary', type: 'button', text: 'Ejecutar', onclick: () => runOne(mod.id) });
        const viewBtn = el('button', { class: 'btn small ghost', type: 'button', text: 'Ver resultado', disabled: true });
        const card = el('div', { class: 'card diag-card' },
          el('div', { class: 'd-head' }, ARS.icon(mod.icon), el('h3', { text: a.title }), modeChip(a.mode)),
          el('div', { class: 'd-desc', text: mod.short }),
          status, counts, hint, extra,
          el('div', { class: 'd-foot' }, runBtn, viewBtn));
        cards[mod.id] = { card, status, counts, hint, extra, runBtn, viewBtn, mod };
        grid.append(card);
      }

      root.append(notices,
        el('div', { class: 'card mt' },
          el('div', { class: 'card-head' },
            el('div', null, el('h2', { text: 'Diagnóstico completo' }), el('div', { class: 'small muted', text: 'Ejecuta los ' + MODULES.filter((m) => ARS.state.actions[m.id]).length + ' módulos de lectura (unos 1–2 minutos). No modifica Windows. La prueba de red contacta con el gateway, 1.1.1.1, 8.8.8.8, www.msftconnecttest.com y www.microsoft.com.' })),
            el('div', { class: 'actions' }, days, runAllBtn)),
          progress),
        el('h3', { class: 'section-title', text: 'Módulos' }), grid,
        el('h3', { class: 'section-title', text: 'Cómo interpretar' }),
        el('div', { class: 'card' }, el('ul', { class: 'tips' },
          el('li', { text: 'Cada hallazgo muestra la evidencia y el umbral usado. ARSNET orienta; la decisión es del técnico.' }),
          el('li', { text: 'Los eventos con un significado conocido aparecen como detectores; el resto se lista agrupado por Provider + Event ID para revisarlo si coincide con el síntoma.' }),
          el('li', { text: 'Una pantalla azul indica dónde falló Windows, no siempre la causa: drivers, RAM, disco o temperatura. ARSNET no afirma la causa raíz.' }),
          el('li', { text: 'ARSNET no deshabilita programas al inicio, no desinstala software, no cambia servicios y nunca desactiva Defender, Firewall ni Windows Update.' }))));

      runAllBtn.addEventListener('click', runAll);

      function paramsFor(id) { return id === 'diag_events' ? { days: days.value } : {}; }

      async function runOne(id) {
        await ARS.runAction(id, { params: paramsFor(id) });
        refresh();
      }

      async function runAll() {
        if (runningAll) return;
        runningAll = true;
        runAllBtn.disabled = true;
        const queue = MODULES.map((m) => m.id).filter((id) => ARS.state.actions[id]);
        const total = queue.length;
        let done = 0;
        const results = {};
        progress.textContent = 'Ejecutando: 0 de ' + total + ' completados…';
        async function worker() {
          while (queue.length && alive) {
            const id = queue.shift();
            const d = await ARS.runAction(id, { params: paramsFor(id), showViewer: false, quiet: true });
            results[id] = d && d.job ? (d.job.result ? d.job.result.status : d.job.state) : 'NOT_TESTED';
            done++;
            progress.textContent = 'Ejecutando: ' + done + ' de ' + total + ' completados…';
            refresh();
          }
        }
        await Promise.all(Array.from({ length: RUN_ALL_CONCURRENCY }, worker));
        runningAll = false;
        runAllBtn.disabled = false;
        const vals = Object.values(results);
        const fail = vals.filter((v) => v === 'FAIL' || v === 'ERROR').length;
        const warn = vals.filter((v) => v === 'WARNING').length;
        progress.textContent = 'Diagnóstico completo: ' + done + ' módulos · ' + fail + ' con fallos · ' + warn + ' con avisos. Revisa los módulos marcados.';
        ARS.toast('Diagnóstico completo: ' + fail + ' con fallos, ' + warn + ' con avisos.', fail ? 'err' : 'ok');
      }

      function drawCards() {
        for (const id of Object.keys(cards)) {
          const c = cards[id];
          const j = state && state.last ? state.last[id] : null;
          const st = jobStatus(j);
          c.card.className = 'card diag-card ' + st;
          clear(c.status).append(badge(st), el('span', { text: !j ? 'No ejecutado todavía.' : (j.state === 'RUNNING' ? 'En ejecución desde ' + ARS.fmtTime(j.startedAt) : fmtDate(j.finishedAt) + ' · ' + fmtDuration(j.durationSec)) }));
          clear(c.counts);
          clear(c.hint);
          if (j && j.state !== 'RUNNING') {
            const n = j.counts || {};
            for (const k of ['FAIL', 'WARNING', 'REQUIRES_ADMIN']) if (n[k]) c.counts.append(badge(k, n[k] + ' ' + k));
            if (!n.FAIL && !n.WARNING && j.resultStatus !== 'ERROR') c.counts.append(el('span', { class: 'small muted', text: 'Sin fallos ni avisos.' }));
            c.hint.textContent = j.resultSummary || '';
          }
          c.runBtn.disabled = runningAll || (j && j.state === 'RUNNING');
          c.viewBtn.disabled = !j;
          c.viewBtn.onclick = j ? () => ARS.jobViewer(j.id) : null;
          drawExtra(id, c, j);
        }
      }

      // Acciones que solo tienen sentido según el resultado (nunca se ofrecen "por si acaso").
      function drawExtra(id, c, j) {
        clear(c.extra);
        const m = (j && j.metrics) || {};
        const add = (actionId, label, note) => {
          const a = ARS.state.actions[actionId];
          if (!a) return;
          c.extra.append(el('button', { class: 'btn small ' + (a.mode === 'M' ? 'warn' : 'ghost'), type: 'button', text: label || a.title, title: a.description || '', onclick: async () => { await ARS.runAction(actionId); refresh(); } }));
          if (note) c.extra.append(el('span', { class: 'small dim', text: note }));
        };
        if (id === 'diag_network' && m.dhcpProblem) add('network_renew', 'Renovar IP (DHCP)', 'Problema de DHCP detectado');
        if (id === 'diag_security' && m.defenderMode === 'Normal') { add('defender_update'); add('defender_quickscan'); }
        if (id === 'diag_security' && j && j.state !== 'RUNNING' && m.defenderMode && m.defenderMode !== 'Normal') c.extra.append(el('span', { class: 'small dim', text: 'Defender en modo ' + m.defenderMode + ': usa el análisis del antivirus instalado.' }));
        if (id === 'diag_battery' && j && j.state !== 'RUNNING' && j.resultStatus !== 'NOT_AVAILABLE') add('energy_report');
        if (id === 'diag_update') add('open_wu_history', 'Update history');
        if (id === 'diag_hardware') add('open_devmgmt');
        if (id === 'diag_startup') add('open_startupapps');
        if (id === 'diag_events') add('open_reliability');
        if (id === 'diag_temps' && j && j.state !== 'RUNNING' && j.resultStatus === 'NOT_AVAILABLE') c.extra.append(el('a', { class: 'btn small ghost', href: '#/thirdparty', text: 'Herramientas externas' }), el('span', { class: 'small dim', text: 'Abre LibreHardwareMonitor y vuelve a ejecutar.' }));
      }

      let noticeKey = null, cardsKey = null;
      async function refresh() {
        if (!alive) return;
        clearTimeout(timer);
        try {
          state = await ARS.get('/api/diag/state');
          if (!alive) return;
          const nk = JSON.stringify([state.isAdmin, state.session]);
          if (nk !== noticeKey) { noticeKey = nk; sessionNotices(notices, state); }
          const ck = JSON.stringify([state.last, runningAll]);
          if (ck !== cardsKey) { cardsKey = ck; drawCards(); }
        } catch (e) { /* banner de conexión */ }
        const anyRunning = state && state.last && Object.values(state.last).some((j) => j.state === 'RUNNING');
        timer = setTimeout(refresh, anyRunning || runningAll ? 2000 : 5000);
      }
      refresh();
      return () => { alive = false; clearTimeout(timer); };
    }
  };

  // ------------------------------------------------------------------ Vista: PC lento
  const SYMPTOMS = [
    { id: 'general', title: 'Lentitud general', text: 'Todo va lento y no sabes por qué. Revisa CPU, memoria, disco, inicio y energía.' },
    { id: 'cpu', title: 'CPU alta', text: 'Ventilador acelerado, Task Manager muestra la CPU muy ocupada.' },
    { id: 'ram', title: 'Memoria llena', text: 'Programas que se cierran o tardan al cambiar de ventana.' },
    { id: 'disk', title: 'Disco al 100 %', text: 'Todo se congela y el disco aparece al 100 % en Task Manager.' },
    { id: 'boot', title: 'Inicio lento', text: 'Tarda mucho en arrancar o en quedar usable tras iniciar sesión.' },
    { id: 'heat', title: 'Sobrecalentamiento', text: 'Se calienta, hace ruido o baja el rendimiento tras un rato de uso.' }
  ];

  ARS.views.slowpc = {
    title: 'PC lento',
    subtitle: 'Asistente por síntoma: mide durante unos segundos y explica qué revisar (solo lectura)',
    render(root) {
      let alive = true;
      let selected = 'general';
      const resultBox = el('div', null, el('p', { class: 'muted', text: 'Elige el síntoma que describe el cliente y pulsa Analizar. La medición dura unos 15–25 segundos: no uses el equipo mientras tanto.' }));
      const nextBox = el('div');
      const runBtn = el('button', { class: 'btn primary', type: 'button', text: 'Analizar' });
      const buttons = SYMPTOMS.map((s) => {
        const b = el('button', { class: 'symptom' + (s.id === selected ? ' active' : ''), type: 'button', 'aria-pressed': s.id === selected ? 'true' : 'false' }, el('strong', { text: s.title }), el('span', { text: s.text }));
        b.addEventListener('click', () => {
          selected = s.id;
          buttons.forEach((x, i) => { x.classList.toggle('active', SYMPTOMS[i].id === selected); x.setAttribute('aria-pressed', SYMPTOMS[i].id === selected ? 'true' : 'false'); });
        });
        return b;
      });
      root.append(
        el('div', { class: 'card' },
          el('div', { class: 'card-head' }, el('div', null, el('h2', { text: '¿Qué le pasa al equipo?' }), el('div', { class: 'small muted', text: 'ARSNET no cierra procesos ni cambia la configuración: muestra qué consume y qué conviene revisar.' })), runBtn),
          el('div', { class: 'symptoms' }, buttons)),
        el('h3', { class: 'section-title', text: 'Resultado' }), el('div', { class: 'card' }, resultBox),
        el('h3', { class: 'section-title', text: 'Siguientes pasos' }), el('div', { class: 'card' }, nextBox));

      function drawNext(result) {
        clear(nextBox);
        const steps = (result && result.metrics && result.metrics.nextSteps) || [];
        if (!steps.length) { nextBox.append(el('p', { class: 'muted', text: 'Ejecuta el análisis para ver qué diagnósticos conviene ejecutar después.' })); return; }
        nextBox.append(el('ul', { class: 'next-steps' }, steps.map((s) => {
          const a = ARS.state.actions[s.action];
          return el('li', null, el('span', { text: s.text }), a ? el('button', { class: 'btn small ghost', type: 'button', text: a.title, onclick: () => ARS.runAction(s.action) }) : null);
        })));
        nextBox.append(el('p', { class: 'small muted mt' }, 'También puedes revisar el equipo en vivo con ',
          el('button', { class: 'btn small ghost', type: 'button', text: 'Task Manager', onclick: () => ARS.runAction('open_taskmgr') }), ' o ',
          el('button', { class: 'btn small ghost', type: 'button', text: 'Resource Monitor', onclick: () => ARS.runAction('open_resmon') }), '.'));
      }

      function show(d) {
        if (!alive || !d || !d.job) return;
        clear(resultBox).append(el('div', { class: 'last-run' }, el('span', { text: 'Medido ' + fmtDate(d.job.finishedAt) + ' · ' + fmtDuration(d.job.durationSec) }),
          el('button', { class: 'btn small ghost', type: 'button', text: 'Ver ejecución', onclick: () => ARS.jobViewer(d.job.id) })),
          ARS.renderResult(d.job.result));
        drawNext(d.job.result);
      }

      runBtn.addEventListener('click', async () => {
        runBtn.disabled = true;
        clear(resultBox).append(el('div', { class: 'last-run' }, badge('RUNNING'), el('span', { text: 'Midiendo CPU, memoria, disco y procesos… (' + SYMPTOMS.find((s) => s.id === selected).title + ')' })));
        try {
          const d = await ARS.runAction('diag_slowpc', { params: { symptom: selected }, showViewer: false, quiet: true });
          if (d && d.job) show(d);
          else if (alive) clear(resultBox).append(el('p', { class: 'muted', text: 'No se ejecutó el análisis.' }));
        } finally { runBtn.disabled = false; }
      });

      // Último análisis (de la sesión abierta, si la hay).
      ARS.get('/api/diag/state').then(async (st) => {
        const j = st.last && st.last.diag_slowpc;
        if (!j || !alive) { drawNext(null); return; }
        if (j.metrics && j.metrics.symptom) {
          selected = j.metrics.symptom;
          buttons.forEach((x, i) => { x.classList.toggle('active', SYMPTOMS[i].id === selected); x.setAttribute('aria-pressed', SYMPTOMS[i].id === selected ? 'true' : 'false'); });
        }
        const d = j.state === 'RUNNING' ? await ARS.trackJob(j.id) : await ARS.get('/api/job?id=' + encodeURIComponent(j.id));
        show(d);
      }).catch(() => drawNext(null));
      return () => { alive = false; };
    }
  };

  // ------------------------------------------------------------------ Vista: Registry Maintenance
  ARS.views.registry = {
    title: 'Registry Maintenance',
    subtitle: 'Guía para cambios manuales e investigados en el registro. ARSNET no limpia el registro.',
    render(root) {
      let alive = true;
      const ckBox = el('div', null, el('p', { class: 'muted', text: 'Cargando…' }));
      const btn = (id, label, cls) => (ARS.state.actions[id] ? el('button', { class: 'btn ' + (cls || ''), type: 'button', text: label || ARS.state.actions[id].title, onclick: () => ARS.runAction(id) }) : null);
      root.append(
        el('div', { class: 'notice warn', text: 'Los "registry cleaners" no mejoran el rendimiento de Windows 10/11 y pueden dejar programas o el propio Windows inservibles. ARSNET no los incluye ni los recomienda: el registro solo se toca con una causa identificada y una solución documentada.' }),
        el('div', { class: 'grid cols-2 mt' },
          el('div', { class: 'card' },
            el('h2', { text: 'Cuándo sí' }),
            el('ul', { class: 'tips' },
              el('li', { text: 'Una solución documentada por Microsoft o por el fabricante del programa o del hardware indica un valor concreto.' }),
              el('li', { text: 'Restos de un programa ya desinstalado que causan un error identificado (por ejemplo, un servicio o una entrada de inicio que apunta a un archivo inexistente, detectados en Diagnóstico).' }),
              el('li', { text: 'Una directiva aplicada por una herramienta de "optimización" que bloquea Windows Update o Defender, confirmada con el cliente.' }))),
          el('div', { class: 'card' },
            el('h2', { text: 'Cuándo no' }),
            el('ul', { class: 'tips' },
              el('li', { text: '"Limpiar" o "optimizar" el registro en general, o borrar claves "huérfanas" en bloque.' }),
              el('li', { text: 'Aplicar trucos de rendimiento sin fuente oficial (desactivar servicios, cambiar prioridades, "tweaks" de red).' }),
              el('li', { text: 'Para deshabilitar programas al inicio: usa Startup Apps o Autoruns, que son reversibles.' }),
              el('li', { text: 'Sin backup de los datos ni Restore Point.' })))),
        el('h3', { class: 'section-title', text: 'Procedimiento seguro' }),
        el('div', { class: 'card' },
          el('ol', { class: 'steps' },
            el('li', { text: 'Documenta el síntoma, la clave y la fuente de la solución.' }),
            el('li', null, el('span', null, 'Crea un Restore Point en el ', el('a', { href: '#/repair', text: 'Repair Center' }), ' (paso 1).')),
            el('li', { text: 'En Registry Editor, selecciona la clave y usa File > Export (Selected branch). Guarda el .reg en la carpeta de la sesión.' }),
            el('li', { text: 'Haz un único cambio y anota la clave, el valor anterior y el valor nuevo en las observaciones de la sesión.' }),
            el('li', { text: 'Reinicia o cierra sesión si el cambio lo requiere y verifica que el síntoma se resolvió.' }),
            el('li', { text: 'Si algo empeora: haz doble clic en el .reg exportado para restaurar la clave, o vuelve al Restore Point.' })),
          el('div', { class: 'actions mt' }, btn('open_regedit', 'Abrir Registry Editor', 'warn'), btn('open_sysprotection'), btn('open_startupapps'))),
        el('h3', { class: 'section-title', text: 'Checklist de la sesión' }),
        ckBox);

      (async () => {
        try {
          const [cat, data] = await Promise.all([ARS.loadChecklistCatalog(), ARS.get('/api/session')]);
          if (!alive) return;
          clear(ckBox);
          const list = cat.lists.find((l) => l.id === 'registry');
          if (!data.session) { ckBox.append(el('div', { class: 'card' }, el('p', { class: 'muted', text: 'Abre una sesión para registrar cada paso del procedimiento en el reporte.' }), el('a', { class: 'btn small', href: '#/session', text: 'Abrir sesión' }))); return; }
          if (!list) { ckBox.append(el('p', { class: 'muted', text: 'Checklist no disponible.' })); return; }
          ckBox.append(ARS.checklistCard(list, data).card);
        } catch (e) { clear(ckBox).append(el('div', { class: 'banner fail', text: e.message })); }
      })();
      return () => { alive = false; };
    }
  };
})(window.ARS);
