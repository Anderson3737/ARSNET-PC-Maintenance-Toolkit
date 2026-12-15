/* ARSNET - Repair Center: Restore Point, DISM, SFC y CHKDSK en el orden recomendado, con evidencia. */
'use strict';

(function (ARS) {
  const { el, clear, badge, modeChip, fmtDate, fmtDuration } = ARS;
  ARS.views = ARS.views || {};

  const STEPS = [
    { n: 1, title: 'Restore Point', main: 'restore_point_create', extra: ['restore_point_list', 'open_sysprotection'], time: '1–3 min',
      cmd: 'Checkpoint-Computer -Description "ARSNET Before Maintenance" -RestorePointType MODIFY_SETTINGS',
      text: 'Crea un punto de restauración antes de reparar y verifica que exista. Windows solo permite uno cada 24 h. No sustituye un backup de archivos.' },
    { n: 2, title: 'DISM CheckHealth', main: 'dism_checkhealth', time: 'menos de 1 min', cmd: 'DISM /English /Online /Cleanup-Image /CheckHealth',
      text: 'Consulta rápida: indica si Windows ya registró daños en el component store.' },
    { n: 3, title: 'DISM ScanHealth', main: 'dism_scanhealth', time: '5–20 min', cmd: 'DISM /English /Online /Cleanup-Image /ScanHealth',
      text: 'Análisis profundo del component store. No repara.' },
    { n: 4, title: 'DISM RestoreHealth', main: 'dism_restorehealth', time: '10–30 min o más', cmd: 'DISM /English /Online /Cleanup-Image /RestoreHealth',
      text: 'Repara la imagen de Windows; puede descargar archivos de Windows Update. Ejecútalo si los pasos 2 o 3 detectan daños, o como parte de una reparación completa.' },
    { n: 5, title: 'SFC /scannow', main: 'sfc_scannow', time: '10–30 min', cmd: 'sfc /scannow',
      text: 'Verifica y repara los archivos protegidos de Windows usando el component store. ARSNET interpreta el resultado con CBS.log ([SR]), no con el texto de pantalla.' },
    { n: 6, title: 'Reiniciar y repetir SFC', main: 'sfc_scannow', verify: true, time: '10–30 min',
      text: 'Si SFC reparó archivos, reinicia el equipo (Restart, no Shut down) y vuelve a ejecutar SFC hasta obtener "sin infracciones". Al volver a abrir ARSNET la sesión continúa.' },
    { n: 7, title: 'CHKDSK /scan', main: 'chkdsk_scan', time: '2–15 min', cmd: 'chkdsk C: /scan', param: 'drive',
      text: 'Análisis online del sistema de archivos NTFS. No es una prueba física del disco ni sustituye SMART. Las reparaciones sin conexión (/spotfix, /f) son un paso manual que requiere reinicio.' }
  ];

  function lastRunLine(j) {
    if (!j) return el('div', { class: 'last-run' }, badge('NOT_TESTED'), el('span', { text: 'No ejecutado todavía.' }));
    const st = j.state === 'RUNNING' ? 'RUNNING' : (j.resultStatus || j.state);
    return el('div', { class: 'last-run' }, badge(st),
      el('span', { text: (j.state === 'RUNNING' ? 'En ejecución desde ' + ARS.fmtTime(j.startedAt) : fmtDate(j.finishedAt || j.startedAt) + ' · ' + fmtDuration(j.durationSec)) + (j.resultSummary ? ' · ' + j.resultSummary : '') }),
      el('button', { class: 'btn small ghost', type: 'button', text: j.state === 'RUNNING' ? 'Ver progreso' : 'Ver detalle', onclick: () => ARS.jobViewer(j.id) }));
  }

  ARS.views.repair = {
    title: 'Repair Center',
    subtitle: 'Reparación de Windows en el orden recomendado, con evidencia y auditoría',
    render(root) {
      let alive = true;
      let timer = null;
      let state = null;
      const notices = el('div', { class: 'stack' });
      const precheckBox = el('div');
      const stepBoxes = {};
      const drive = el('input', { type: 'text', maxlength: '1', class: 'drive-input', value: ((ARS.state.status && ARS.state.status.systemDrive) || 'C:').charAt(0), 'aria-label': 'Unidad' });

      const precheckBtn = el('button', { class: 'btn primary', type: 'button', text: 'Ejecutar pre-check' });
      precheckBtn.addEventListener('click', async () => { await ARS.runAction('repair_precheck'); refresh(); });

      root.append(notices,
        el('div', { class: 'card mt' },
          el('div', { class: 'card-head' }, el('div', null, el('h2', { text: 'Antes de empezar' }), el('div', { class: 'small muted', text: 'Comprueba privilegios, reinicio pendiente, espacio, alimentación, servicios y System Protection. Solo lectura.' })), precheckBtn),
          precheckBox));

      const list = el('div', { class: 'stack mt' });
      for (const st of STEPS) {
        const status = el('div');
        const num = el('div', { class: 'num', text: String(st.n) });
        const buttons = el('div', { class: 'actions' });
        const a = ARS.state.actions[st.main];
        if (!st.verify) {
          const run = el('button', { class: 'btn ' + (a && a.mode === 'M' ? 'warn' : 'primary'), type: 'button', text: 'Ejecutar' });
          run.addEventListener('click', () => runStep(st));
          if (st.param === 'drive') buttons.append(el('label', { class: 'small muted inline' }, 'Unidad ', drive, ':'));
          buttons.append(run);
          for (const x of st.extra || []) {
            const xa = ARS.state.actions[x];
            if (xa) buttons.append(el('button', { class: 'btn ghost', type: 'button', text: xa.title, onclick: async () => { await ARS.runAction(x); refresh(); } }));
          }
        }
        const body = el('div', { class: 'step-body' },
          el('div', { class: 't-head' }, el('h3', { text: st.title }), a ? modeChip(a.mode) : modeChip('MANUAL'), a && a.requiresAdmin ? el('span', { class: 'small muted', text: 'Requiere administrador' }) : null, el('span', { class: 'small dim', text: '· ' + st.time })),
          el('div', { class: 'small muted', text: st.text }),
          st.cmd ? el('code', { class: 'cmd', text: st.cmd }) : null,
          buttons, status);
        stepBoxes[st.n] = { num, status, buttons, step: st };
        list.append(el('div', { class: 'card repair-step' }, num, body));
      }
      root.append(el('h3', { class: 'section-title', text: 'Pasos' }), list);

      root.append(el('h3', { class: 'section-title', text: 'Si algo falla' }), el('div', { class: 'card' }, el('ul', { class: 'tips' },
        el('li', { text: 'DISM 0x800f081f / 0x800f0906: Windows no obtuvo los archivos de reparación. Comprueba Internet y Windows Update; si no es posible, usa una ISO de la misma versión y build con /Source (paso manual).' }),
        el('li', { text: 'SFC con archivos sin reparar: ejecuta DISM RestoreHealth, reinicia y repite SFC. Revisa sfc-details.txt (líneas [SR] de CBS.log) en el detalle de la ejecución.' }),
        el('li', { text: 'CHKDSK con exit code 3: hay errores que requieren reparación sin conexión (chkdsk C: /spotfix o /f con reinicio). Comprueba antes el backup y la salud SMART del disco.' }),
        el('li', { text: 'Restaurar el sistema, Reset this PC o reparación in-place son decisiones manuales que requieren autorización expresa del cliente. ARSNET no las ejecuta.' }))));

      function lastFor(id) { return state && state.last ? state.last[id] : null; }

      async function runStep(st) {
        const a = ARS.state.actions[st.main];
        if (!a) return;
        if (a.mode === 'M' && state && state.pendingReboot && state.pendingReboot.pending && /^(dism|sfc)/.test(st.main)) {
          const go = await ARS.confirmDialog({ title: 'Reinicio pendiente', lines: ['Windows tiene un reinicio pendiente (' + (state.pendingReboot.reasons || []).join(', ') + ').'], notice: 'Con un reinicio pendiente, DISM y SFC pueden fallar o no aplicar las reparaciones. Lo recomendable es reiniciar primero; la sesión se conserva al volver a abrir ARSNET.', okText: 'Continuar de todos modos', okClass: 'warn' });
          if (!go) return;
        }
        const params = st.param === 'drive' ? { drive: (drive.value || 'C').toUpperCase() } : {};
        await ARS.runAction(st.main, { params });
        refresh();
      }

      function drawNotices() {
        clear(notices);
        if (!state) return;
        if (!state.isAdmin) {
          notices.append(el('div', { class: 'notice admin' }, el('span', { text: 'ARSNET no está elevado: los pasos de reparación devolverán REQUIRES_ADMIN sin ejecutar nada. ' }),
            el('button', { class: 'btn small primary', type: 'button', text: 'Reiniciar como administrador', onclick: () => ARS.relaunchAdmin() })));
        }
        if (!state.session) {
          notices.append(el('div', { class: 'notice' }, el('span', { text: 'No hay una sesión abierta: las reparaciones quedarán en la auditoría pero no en un reporte. ' }), el('a', { class: 'btn small', href: '#/session', text: 'Abrir sesión' })));
        } else if (!state.session.authorized) {
          notices.append(el('div', { class: 'notice warn' }, el('span', { text: 'La sesión ' + state.session.equipoId + ' no tiene registrada la autorización del cliente: ARSNET bloqueará las acciones que modifican Windows. ' }), el('a', { class: 'btn small warn', href: '#/session', text: 'Registrar autorización' })));
        } else {
          notices.append(el('div', { class: 'notice' }, el('span', { text: 'Sesión ' + state.session.equipoId + ' (autorizada): cada paso queda registrado en su reporte.' })));
        }
        if (state.pendingReboot && state.pendingReboot.pending) {
          notices.append(el('div', { class: 'notice warn', text: 'Reinicio pendiente (' + (state.pendingReboot.reasons || []).join(', ') + '). Reinicia antes de DISM y SFC.' }));
        }
        if (state.readOnlyMode) notices.append(el('div', { class: 'notice warn', text: 'Modo solo lectura activo (config.json): las acciones que modifican Windows están bloqueadas.' }));
      }

      let precheckKey = null;
      async function drawPrecheck() {
        const j = lastFor('repair_precheck');
        const key = j ? j.id + ':' + j.state : 'none';
        if (key === precheckKey) return;
        precheckKey = key;
        clear(precheckBox).append(lastRunLine(j));
        if (j && j.state !== 'RUNNING') {
          try {
            const d = await ARS.get('/api/job?id=' + encodeURIComponent(j.id));
            if (d.job.result && d.job.result.findings) precheckBox.append(el('div', { class: 'mt' }, ARS.findingsList(d.job.result.findings)));
          } catch (e) { /* sin detalle */ }
        }
      }

      function drawSteps() {
        for (const st of STEPS) {
          const box = stepBoxes[st.n];
          const j = lastFor(st.main);
          let st2 = j ? (j.state === 'RUNNING' ? 'RUNNING' : (j.resultStatus || j.state)) : 'NOT_TESTED';
          clear(box.status);
          if (st.verify) {
            const runs = (state && state.sfcRuns) || [];
            const lastSfc = runs[runs.length - 1];
            const boot = state && state.lastBoot ? new Date(state.lastBoot) : null;
            const btn = el('button', { class: 'btn warn', type: 'button', text: 'Ejecutar SFC de verificación', onclick: () => runStep(st) });
            if (!lastSfc) { st2 = 'NOT_TESTED'; box.status.append(el('div', { class: 'last-run' }, badge('NOT_TESTED'), el('span', { text: 'Ejecuta primero el paso 5.' }))); }
            else if (lastSfc.resultStatus === 'PASS') {
              const repairedBefore = runs.some((r) => r.resultStatus === 'WARNING');
              st2 = 'PASS';
              box.status.append(el('div', { class: 'last-run' }, badge('PASS'), el('span', { text: repairedBefore ? 'Verificado: el último SFC no encontró infracciones tras la reparación.' : 'El último SFC no encontró infracciones: no hace falta repetirlo.' })));
            } else if (lastSfc.resultStatus === 'WARNING') {
              const finished = new Date(lastSfc.finishedAt);
              if (boot && finished < boot) {
                st2 = 'WARNING';
                box.status.append(el('div', { class: 'last-run' }, badge('WARNING'), el('span', { text: 'Ya reiniciaste después de la reparación: ejecuta SFC de nuevo para verificar.' })), el('div', { class: 'actions' }, btn));
              } else {
                st2 = 'WARNING';
                box.status.append(el('div', { class: 'last-run' }, badge('WARNING'), el('span', { text: 'SFC reparó archivos el ' + fmtDate(lastSfc.finishedAt) + '. Reinicia el equipo (Restart), vuelve a abrir ARSNET como administrador y ejecuta SFC de nuevo.' })));
              }
            } else {
              st2 = lastSfc.resultStatus || 'NOT_TESTED';
              box.status.append(el('div', { class: 'last-run' }, badge(st2), el('span', { text: 'El último SFC no terminó limpio: revisa el paso 5 (DISM RestoreHealth y repetir SFC).' })));
            }
          } else {
            box.status.append(lastRunLine(j));
          }
          box.num.className = 'num ' + st2;
        }
      }

      // Solo se redibuja lo que cambió (no se pierden clics durante el refresco).
      let noticesKey = null, stepsKey = null;
      async function refresh() {
        if (!alive) return;
        clearTimeout(timer);
        try {
          state = await ARS.get('/api/repair/state');
          if (!alive) return;
          const nk = JSON.stringify([state.isAdmin, state.session, state.pendingReboot, state.readOnlyMode]);
          if (nk !== noticesKey) { noticesKey = nk; drawNotices(); }
          const sk = JSON.stringify([state.last, state.sfcRuns, state.lastBoot]);
          if (sk !== stepsKey) { stepsKey = sk; drawSteps(); }
          drawPrecheck();
        } catch (e) { /* banner de conexión */ }
        timer = setTimeout(refresh, 3000);
      }
      refresh();
      return () => { alive = false; clearTimeout(timer); };
    }
  };
})(window.ARS);
