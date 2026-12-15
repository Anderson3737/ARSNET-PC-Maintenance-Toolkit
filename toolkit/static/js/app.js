/* ARSNET - arranque de la interfaz: navegación, estado del servidor, avisos, reinicio elevado y cierre. */
'use strict';

(function (ARS) {
  const { el, clear, badge, fmtDuration } = ARS;
  ARS.state = { status: null, actions: {}, view: null, cleanup: null };

  // ------------------------------------------------------------------ Navegación
  function buildNav() {
    const nav = clear(document.getElementById('nav'));
    for (const item of ARS.nav) {
      if (item.group) { nav.append(el('div', { class: 'nav-group', text: item.group })); continue; }
      nav.append(el('a', { class: 'nav-item', href: '#/' + item.id, 'data-view': item.id }, ARS.icon(item.icon), el('span', { text: item.label }), item.tag ? el('span', { class: 'tag', text: item.tag }) : null));
    }
  }

  function route() {
    const id = (location.hash.replace(/^#\/?/, '').split('?')[0]) || 'dashboard';
    const view = ARS.views[id] ? id : 'dashboard';
    if (ARS.state.cleanup) { try { ARS.state.cleanup(); } catch (e) { console.error(e); } }
    ARS.state.cleanup = null;
    ARS.state.view = view;
    document.querySelectorAll('.nav-item').forEach((a) => a.classList.toggle('active', a.dataset.view === view));
    const v = ARS.views[view];
    document.getElementById('viewTitle').textContent = v.title;
    document.getElementById('viewSubtitle').textContent = v.subtitle || '';
    document.title = v.title + ' · ARSNET';
    const root = clear(document.getElementById('view'));
    try {
      const cleanup = v.render(root);
      if (typeof cleanup === 'function') ARS.state.cleanup = cleanup;
    } catch (e) {
      console.error(e);
      root.append(el('div', { class: 'banner fail', text: 'Error al mostrar la vista: ' + e.message }));
    }
    root.focus({ preventScroll: true });
    window.scrollTo(0, 0);
  }
  ARS.navigate = (id) => { location.hash = '#/' + id; };

  // ------------------------------------------------------------------ Estado del servidor
  let offline = false;
  ARS.onOffline = () => {
    if (offline) return;
    offline = true;
    renderBanners();
  };
  ARS.onOnline = () => { if (offline) { offline = false; renderBanners(); } };

  function renderBanners() {
    const box = clear(document.getElementById('banners'));
    if (offline) {
      box.append(el('div', { class: 'banner fail' }, el('span', { text: 'Sin conexión con ARSNET. ¿Se cerró la ventana de consola? Vuelve a ejecutar START-ARSNET.bat y recarga esta página.' })));
      return;
    }
    const st = ARS.state.status;
    if (!st) return;
    for (const w of st.warnings || []) box.append(el('div', { class: 'banner warn' }, el('span', { text: w })));
    if (st.readOnlyMode) box.append(el('div', { class: 'banner info' }, el('span', { text: 'Modo solo lectura activo (config.json): las acciones que modifican Windows están bloqueadas.' })));
  }

  async function refreshStatus() {
    try {
      const st = await ARS.get('/api/status');
      const first = !ARS.state.status;
      const prevWarn = JSON.stringify(ARS.state.status && ARS.state.status.warnings);
      ARS.state.status = st;
      const pill = document.getElementById('adminPill');
      pill.className = 'pill ' + (st.isAdmin ? 'admin' : 'user');
      pill.textContent = st.isAdmin ? 'Administrador' : 'Usuario estándar';
      pill.title = st.isAdmin ? 'ARSNET se ejecuta elevado: todas las acciones disponibles.' : 'Sin elevar: las reparaciones requieren administrador. Clic para reiniciar elevado.';
      const n = (st.runningJobs || []).length;
      const cnt = document.getElementById('runningCount');
      cnt.textContent = String(n);
      cnt.classList.toggle('hidden', n === 0);
      const chip = document.getElementById('sessionChip');
      if (st.session) {
        chip.textContent = 'Sesión · ' + st.session.equipoId + (st.session.authorized ? '' : ' · sin autorización');
        chip.title = 'Sesión ' + st.session.id + ' · técnico ' + st.session.technician;
        chip.classList.toggle('unauth', !st.session.authorized);
        chip.classList.remove('hidden');
      } else {
        chip.classList.add('hidden');
      }
      document.getElementById('sidebarComputer').textContent = st.computer + ' · ' + st.user;
      document.getElementById('sidebarVersion').textContent = 'v' + st.version + ' · 127.0.0.1:' + st.port;
      if (first || prevWarn !== JSON.stringify(st.warnings)) renderBanners();
      renderDrawer();
      return st;
    } catch (e) {
      return ARS.state.status;
    }
  }
  ARS.refreshStatus = refreshStatus;
  ARS.onJobFinished = (d) => {
    const j = d.job;
    const st = j.result ? j.result.status : j.state;
    ARS.toast(j.title + ': ' + st + (j.result && j.result.summary ? ' — ' + j.result.summary : ''), (st === 'FAIL' || st === 'ERROR') ? 'err' : 'ok');
    refreshStatus();
  };

  // ------------------------------------------------------------------ Panel de actividad en curso
  const drawer = document.getElementById('drawer');
  function renderDrawer() {
    const body = clear(document.getElementById('drawerBody'));
    const running = (ARS.state.status && ARS.state.status.runningJobs) || [];
    if (!running.length) body.append(el('div', { class: 'empty', text: 'No hay acciones en curso.' }));
    for (const j of running) {
      body.append(el('div', { class: 'job-card' },
        el('div', { class: 'j-head' }, el('strong', { text: j.title }), badge('RUNNING')),
        el('div', { class: 'small muted', text: 'Iniciado ' + ARS.fmtTime(j.startedAt) }),
        el('div', { class: 'actions' }, el('button', { class: 'btn small', type: 'button', text: 'Ver progreso', onclick: () => ARS.jobViewer(j.id) }))));
    }
    body.append(el('a', { class: 'btn ghost small', href: '#/activity', text: 'Ver todo el historial', onclick: () => toggleDrawer(false) }));
  }
  function toggleDrawer(open) {
    drawer.classList.toggle('open', open);
    drawer.setAttribute('aria-hidden', open ? 'false' : 'true');
  }
  document.getElementById('activityBtn').addEventListener('click', () => toggleDrawer(!drawer.classList.contains('open')));
  document.getElementById('drawerClose').addEventListener('click', () => toggleDrawer(false));
  document.getElementById('adminPill').addEventListener('click', () => {
    if (!ARS.state.status.isAdmin) ARS.relaunchAdmin();
    else ARS.toast('ARSNET ya se ejecuta como administrador.');
  });

  // ------------------------------------------------------------------ Overlay de espera
  function overlay(title, text) {
    const t = el('h2', { text: title });
    const p = el('p', { class: 'muted', text: text || '' });
    const o = el('div', { class: 'overlay' }, el('div', { class: 'box' }, el('div', { class: 'spinner' }), t, p));
    document.body.append(o);
    return { set(title2, text2) { t.textContent = title2; p.textContent = text2 || ''; }, stop() { o.querySelector('.spinner').remove(); }, remove() { o.remove(); } };
  }

  // ------------------------------------------------------------------ Reinicio como administrador
  ARS.relaunchAdmin = async function () {
    const ok = await ARS.confirmDialog({
      title: 'Reiniciar ARSNET como administrador',
      lines: ['Se abrirá una nueva ventana de ARSNET elevada (aparecerá el aviso de Control de cuentas de usuario).', 'Esta ventana de consola se cerrará y esta pestaña se reconectará sola.'],
      notice: 'Con privilegios de administrador se habilitan reparaciones (DISM, SFC, CHKDSK), Restore Points y lecturas SMART. Cada acción seguirá pidiendo confirmación.',
      noticeKind: 'admin',
      okText: 'Continuar'
    });
    if (!ok) return;
    const ov = overlay('Acepta el aviso de UAC…', 'Windows pedirá permiso para ejecutar PowerShell como administrador.');
    try {
      await ARS.post('/api/relaunch-admin', { confirm: true });
    } catch (e) {
      ov.remove();
      ARS.toast(e.message, 'err');
      return;
    }
    ov.set('Esperando la instancia elevada…', 'La pestaña se recargará automáticamente.');
    const started = Date.now();
    (async function wait() {
      try {
        const res = await fetch('/api/status', { headers: { 'X-ARSNET-Token': ARS.token }, cache: 'no-store' });
        if (res.status === 403) { location.reload(); return; }
      } catch (e) { /* aún no responde */ }
      if (Date.now() - started > 60000) {
        ov.stop();
        ov.set('No se detectó la instancia elevada', 'Revisa la nueva ventana de consola: indica la dirección a abrir (por ejemplo http://127.0.0.1:' + ARS.state.status.port + ').');
        return;
      }
      setTimeout(wait, 1000);
    })();
  };

  // ------------------------------------------------------------------ Cierre
  ARS.shutdown = async function () {
    const ok = await ARS.confirmDialog({ title: 'Cerrar ARSNET', lines: ['Se detendrá el servidor local y la ventana de consola.'], okText: 'Cerrar ARSNET', okClass: 'danger' });
    if (!ok) return;
    try {
      await ARS.post('/api/shutdown', { confirm: true });
    } catch (e) {
      if (e.code !== 'jobs-running') { ARS.toast(e.message, 'err'); return; }
      const force = await ARS.confirmDialog({ title: 'Hay acciones en curso', lines: [e.message], notice: 'El resultado de esas acciones no quedará registrado en ARSNET.', okText: 'Cerrar de todos modos', okClass: 'danger' });
      if (!force) return;
      try { await ARS.post('/api/shutdown', { confirm: true, force: true }); } catch (e2) { ARS.toast(e2.message, 'err'); return; }
    }
    stopPolling();
    const ov = overlay('ARSNET se cerró', 'Puedes cerrar esta pestaña. Para volver a usarlo, ejecuta START-ARSNET.bat.');
    ov.stop();
  };

  // ------------------------------------------------------------------ Inicio
  async function init() {
    try {
      const [st, acts] = await Promise.all([ARS.get('/api/status'), ARS.get('/api/actions')]);
      ARS.state.status = st;
      for (const a of acts.actions) ARS.state.actions[a.id] = a;
    } catch (e) {
      document.getElementById('view').append(el('div', { class: 'banner fail', text: 'No se pudo conectar con el servidor de ARSNET: ' + e.message }));
      return;
    }
    buildNav();
    await refreshStatus();
    window.addEventListener('hashchange', route);
    route();
    statusTimer = setInterval(refreshStatus, 5000);
  }

  // Detiene todas las consultas al servidor (tras cerrar ARSNET desde la interfaz).
  let statusTimer = null;
  function stopPolling() {
    if (statusTimer) clearInterval(statusTimer);
    statusTimer = null;
    ARS.stopped = true;
    if (ARS.state.cleanup) { try { ARS.state.cleanup(); } catch (e) { /* vista ya cerrada */ } }
    ARS.state.cleanup = null;
  }
  init();
})(window.ARS);
