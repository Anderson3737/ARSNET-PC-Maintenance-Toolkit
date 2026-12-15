/* ARSNET - cliente de la API local. Todas las llamadas llevan el token de esta ejecución. */
'use strict';
window.ARS = window.ARS || {};

(function (ARS) {
  ARS.token = document.querySelector('meta[name="arsnet-token"]').content;
  ARS.version = document.querySelector('meta[name="arsnet-version"]').content;

  ARS.api = async function (method, path, body) {
    if (ARS.stopped) throw new Error('ARSNET está cerrado.');
    const opts = { method, headers: { 'X-ARSNET-Token': ARS.token }, cache: 'no-store' };
    if (body !== undefined) {
      opts.headers['Content-Type'] = 'application/json';
      opts.body = JSON.stringify(body);
    }
    let res;
    try {
      res = await fetch(path, opts);
    } catch (e) {
      const err = new Error('No hay conexión con el servidor local de ARSNET.');
      err.offline = true;
      if (ARS.onOffline) ARS.onOffline();
      throw err;
    }
    let data = null;
    try { data = await res.json(); } catch (e) { /* sin cuerpo JSON */ }
    if (ARS.onOnline) ARS.onOnline();
    if (res.status === 403 && data && data.code === 'token' && !ARS.reloading) {
      // ARSNET se reinició (nuevo token por ejecución): recargar la página obtiene el token vigente.
      ARS.reloading = true;
      location.reload();
    }
    if (!res.ok) {
      const err = new Error((data && data.error) || ('HTTP ' + res.status));
      err.status = res.status;
      err.code = data && data.code;
      err.data = data;
      throw err;
    }
    return data;
  };
  ARS.get = (p) => ARS.api('GET', p);
  ARS.post = (p, b) => ARS.api('POST', p, b || {});
})(window.ARS);
