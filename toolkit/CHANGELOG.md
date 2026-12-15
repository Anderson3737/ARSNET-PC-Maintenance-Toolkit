# Changelog

## 2.0.1 — Guía de uso (2026-12-15)

### Añadido
- `GUIA-DE-USO.md`: guía de ARSNET para personas sin conocimientos técnicos. Explica cada pantalla, un mantenimiento
  completo paso a paso, el reporte, el instalador, la seguridad y los problemas frecuentes, e incluye un diccionario
  de términos técnicos.

### Cambiado
- El acceso *menú Inicio → ARSNET → Guía de uso* abre `GUIA-DE-USO.md` en lugar del manual técnico (`README.md`).
- `README.md` remite a la guía al principio y la incluye en la estructura de carpetas.
- Nueva prueba del instalador: el acceso *Guía de uso* abre la guía copiada con el paquete.

## 2.0.0 — Fase 5: distribución (2026-12-14)

### Añadido
- **Instalador opcional** `INSTALAR-ARSNET.bat` / `Install-ARSNET.ps1`. No pide administrador. El modo portable desde
  el USB sigue siendo el principal.
  - Verifica el paquete con `MANIFEST.json` antes de copiar. Un paquete alterado, sin manifiesto o ejecutado desde
    dentro del ZIP no se instala.
  - Copia ARSNET a `%LOCALAPPDATA%\ARSNET` (o a `-Destination`) y verifica la copia.
  - Crea los accesos *ARSNET* y *ARSNET (Administrador)* en el Escritorio y en el menú Inicio, junto con *Guía de uso*
    y *Desinstalar ARSNET*, con el nuevo icono `static\img\arsnet.ico`.
  - Añade ARSNET a Configuración → Aplicaciones (HKCU).
  - **Actualiza** conservando `data\`, `config.json` y las herramientas de `tools\`, y borra solo los archivos que la
    versión nueva ya no trae.
  - **Desinstala** desde Aplicaciones, desde el menú Inicio o con `-Uninstall`. Conserva `data\` y `config.json`;
    `-RemoveData` lo borra todo tras escribir BORRAR.
  - Rechaza destinos peligrosos: raíz de una unidad, carpeta de Windows, carpetas de red y carpetas con otros
    archivos. No actúa mientras ARSNET está abierto desde esa carpeta.
  - Registra la instalación, la actualización y la desinstalación en la auditoría. Termina con códigos de salida
    documentados (README 15.28).
- *Ayuda → Este equipo → Modo* indica si ARSNET está instalado o es portable.
- `TESTING.md`: pruebas automáticas, matriz de pruebas en Windows real y checklist para validar en equipos nuevos
  (Windows 10, Windows en español).
- README: verificación del SHA256 de la descarga, instalación, actualización y desinstalación, y solución de problemas
  del instalador (15.28 y 15.29).
- 42 pruebas automáticas del instalador, en carpetas temporales y con una clave de registro de prueba.

### Cambiado
- **Build reproducible:** el mismo código produce el mismo ZIP, byte a byte.
  - La fecha del paquete sale de esta entrada del CHANGELOG (el build se niega a empaquetar una versión sin
    entrada).
  - Los archivos van en orden ordinal y todas las entradas del ZIP llevan la misma fecha.
  - El build compila dos veces y compara el SHA256.
- `MANIFEST.json` guarda la fecha de la versión (`released`) en lugar de la hora del build. La lista de archivos del
  paquete se define en un solo sitio (`Test-ArsPackageFile`), que comparten el build, el instalador y las pruebas.
- Limitaciones conocidas: actualizadas con las pruebas que el técnico confirmó como administrador en Windows 11. Lo
  pendiente (Windows 10, Windows en español e instalador) queda en `TESTING.md`.

## 2.0.0-beta.2 — Tema Grafito · Magenta (2026-12-14)

### Cambiado
- Interfaz con el tema **Grafito · Magenta**, elegido en la muestra de estilos:
  - fondo negro grafito neutro en lugar del azul marino; tarjetas, bordes y textos en grises neutros;
  - el texto secundario es más legible: contraste de al menos 4,6:1 sobre las tarjetas;
  - el botón principal usa el degradado cian → azul de ARSNET con texto oscuro;
  - detalles en magenta: indicador e icono del menú activo, punto del logo, marcas de sección, línea superior de la
    tarjeta del equipo, números de los pasos, selección en Safe Cleanup, casillas y foco del teclado.
- El magenta nunca indica un estado. Los estados (PASS, WARNING, FAIL…) conservan sus colores y su etiqueta, y
  REQUIRES_ADMIN sigue en violeta.
- Gráfica en vivo: CPU en cian, RAM en magenta y Disco en ámbar, con colores comprobados para daltonismo.
- Gráficas del equipo: cada una tiene una sola serie, en cian (la RAM en magenta). El ámbar y el rojo quedan solo
  para los umbrales y los puntos fuera de rango.
- Nuevo logo de la interfaz `static\img\logo-grafito.svg` y favicon con el mismo estilo.
- El reporte HTML/PDF no cambia: sigue en fondo blanco para imprimir y con `logo.svg`.

## 2.0.0-beta — Fase 4: herramientas profesionales (2026-12-14)

### Añadido
- **Safe Cleanup:** análisis de solo lectura y limpieza seleccionable por categoría y por archivo: temporales del
  usuario y de Windows, Papelera, caché de Delivery Optimization (con su cmdlet oficial), informes de errores WER y
  caché de miniaturas.
  - Solo archivos con más de 24 h; omite los que están en uso, los de solo lectura y los excluidos, sin seguir
    *junctions*.
  - Descargas, Escritorio, Documentos, la caché de Windows Update y `Windows.old` son solo informativos.
  - Mide el espacio liberado de dos formas, registra cada archivo en `cleanup-log.csv` y añade la tabla de limpieza
    al reporte.
- **Herramientas externas:** catálogo de 7 herramientas en `tools\tools.json` (Autoruns, Process Explorer, TCPView,
  CrystalDiskInfo, HWiNFO, LibreHardwareMonitor y BlueScreenView).
  - Se abren solo con firma Authenticode válida del editor esperado o con un SHA256 aprobado por el técnico.
  - Si el archivo cambia, queda bloqueado. Las aprobaciones se pueden revocar.
  - Enlace a la web oficial de cada una y guía `tools\LEEME-tools.md`.
- **Temperaturas** (módulo 10 de Diagnóstico): CPU, GPU, discos y placa leídos de LibreHardwareMonitor u
  OpenHardwareMonitor, con umbrales por componente. Sin la herramienta: `NOT_AVAILABLE`, con los pasos para activarla.
- **Equipos:** inventario de los equipos atendidos y ficha de cada uno.
  - Gráficas SVG de su evolución (Reliability Index, % libre, programas al inicio, RAM, errores de eventos) con
    umbrales.
  - Problemas repetidos entre sesiones y lista de sesiones.
- **Exportar e importar** el historial de un equipo o de una sesión en ZIP con manifiesto SHA256, para pasarlo entre
  USB.
  - La importación valida rutas, extensiones, nombres reservados, hashes y límites contra *ZIP bombs*.
  - Nunca sobrescribe una sesión existente.
- **Recomendaciones** en el Dashboard: 11 reglas transparentes (espacio, Reliability, reinicio pendiente, uptime,
  antivirus, Firewall, inicio, RAM, diagnósticos, limpieza y problemas repetidos), ordenadas por gravedad, cada una
  con su evidencia y su umbral.
- **Perfiles guiados:** cada perfil de sesión (Quick, Basic, Full, Advanced, Preventive) define sus pasos.
  - La tarjeta *Guía del perfil* muestra el estado de cada paso y enlaza a su pantalla.
  - **Ejecutar las lecturas pendientes** encadena los diagnósticos de solo lectura. Lo que modifica Windows sigue
    siendo paso a paso.
- Ítem *Safe Cleanup* en la checklist Maintenance Center, con la evidencia del análisis.
- Rutas `GET /api/cleanup/state`, `/api/tools`, `/api/equipos`, `/api/equipo`, `/api/recommendations` e
  `/api/imports`, y `POST /api/export`, `/api/import` y `/api/tools/approve|revoke|open`.
- Pruebas: Safe Cleanup con carpetas simuladas (junction, archivos en uso, solo lectura y excluidos), confianza de
  herramientas, 8 ZIP maliciosos, recomendaciones y perfiles. Contra el servidor: bloqueos de la limpieza (que nunca
  se ejecuta en las pruebas), análisis, exportar, importar y herramientas. 523 pruebas.

### Cambiado
- El Diagnóstico tiene 10 módulos. *Ejecutar todos* incluye Temperaturas.
- La sesión guarda solo las métricas clave de cada acción para mantener ligero el `session.json`.
- La auditoría registra el detalle por categoría de la limpieza (`action.detail`).
- `Unblock-File` se aplica solo a los archivos de ARSNET, nunca a `tools\` ni a `data\`.

### Corregido
- **Fase 2:** la tarjeta del reporte de la sesión mostraba el texto "null" cuando aún no había PDF.
- **Fase 2:** al cerrar la sesión, el aviso podía decir que faltaba el snapshot After o el reporte aunque ya existieran,
  porque usaba los datos de la sesión del momento en que se dibujó el botón.
- El panel de *Actividad* cerrado ya no provoca una barra de desplazamiento horizontal en ventanas estrechas.

## 1.5.0 — Fase 3: diagnóstico avanzado (2026-12-12)

### Añadido
- Pantalla **Diagnóstico** con 9 módulos de solo lectura, **Ejecutar todos** (3 en paralelo) y tarjetas con el último
  resultado, sus recuentos y la hora:
  - **Event Log Analyzer** (1/7/30 días): errores y críticos agrupados por Provider + Event ID, 14 detectores
    explicados en español (Kernel-Power 41, 6008, BugCheck, disk, Ntfs, WHEA, Display 4101, memoria, Windows
    Update, servicios, cierres y bloqueos de aplicaciones), ruido conocido marcado y cronología por día.
  - **Pantallas azules (BSOD)**: BugCheck y Kernel-Power con código de 90 días, minidumps y configuración de
    volcados. Orientativo, sin afirmar la causa raíz.
  - **Security Center**: antivirus activo (Defender o de terceros), firmas, Quick Scan, Tamper Protection, amenazas,
    Firewall, servicios de seguridad, UAC, Secure Boot, TPM y BitLocker.
  - **Windows Update**: ciclo de vida de la versión, días desde la última actualización, fallos con su código
    explicado (descarta los que se instalaron después), reinicio pendiente, servicios y directivas.
  - **Prueba de red en cadena**: adaptador → IP → gateway → Internet → DNS → HTTP → HTTPS, con la capa que falla.
  - **Hardware**: equipo, BIOS, RAM por módulo, GPU, discos y SMART (admin), volúmenes y Device Manager.
  - **Batería**: salud frente a la capacidad de diseño, ciclos e informe de batería de Windows.
  - **Programas al inicio**: Run keys, carpetas Startup, tareas y servicios de terceros con firma digital.
  - **Inventario de software** con CSV (UTF-8, separador regional) y marcas de optimizadores, acceso remoto y
    software sin soporte.
- Acciones contextuales: **Actualizar firmas de Defender** y **Defender Quick Scan** (si Defender es el antivirus
  activo), **Renovar IP** (solo con un problema de DHCP detectado) e **Informe de energía** (`powercfg /energy`).
- Pantalla **PC lento**: asistente por síntoma (general, CPU, memoria, disco al 100 %, inicio lento,
  sobrecalentamiento) con procesos que más consumen, explicación de procesos de Windows y siguientes pasos.
- Pantalla **Registry Maintenance**: guía de cambios manuales seguros y checklist *Registry Maintenance* (8 pasos).
  ARSNET sigue sin limpiar el registro.
- Integración con la sesión: botón **Analizar** en los ítems de checklist relacionados, evidencia del diagnóstico
  en las checklists, sección **Diagnóstico** en el reporte y sus fallos y avisos en *Pendientes*.
- `GET /api/diag/state`; accesos a *Update history* y a la consola TPM.
- Pruebas: lógica de todos los diagnósticos con datos simulados y los 10 diagnósticos contra el servidor real.
  405 pruebas.

### Corregido
- **Fase 2:** el texto de progreso de Restore Point y del PDF del reporte se mezclaba con el resultado del
  diagnóstico (`Write-Output` dentro del handler). Ahora el progreso va directo a la consola del job y el worker
  descarta cualquier salida que no sea el resultado.
- Los programas de Windows que escriben en stderr (powercfg, ipconfig) ya no hacen fallar el diagnóstico.
- **Fase 2:** en el *Flujo recomendado* del Dashboard, el texto que seguía a un enlace ("Abre una sesión…",
  "En el Repair Center…") se mostraba en vertical, una palabra por línea. Las listas numeradas ya admiten texto y
  enlaces mezclados.

## 1.1.0 — Fase 2: sesiones, Repair Center y reporte (2026-12-11)

### Añadido
- **Sesiones de mantenimiento:**
  - ID de equipo sugerido (nombre + final del serial de BIOS); reconoce equipos ya registrados.
  - Técnico, perfil (Quick, Basic, Full, Advanced, Preventive), motivo, y cliente y contacto opcionales.
  - **Autorización del cliente:** sin ella, la sesión bloquea en el servidor las acciones que modifican Windows.
  - Snapshot **Before** automático y **After** a demanda. La comparación separa lo comparable de lo que es solo
    referencia (RAM, CPU, Reliability Index) y detecta si hubo reinicio.
  - Checklists persistentes con estados Hecho / Problema / No aplica / Pendiente, notas y evidencia automática:
    Quick Verification (10), Maintenance Center (14), Physical Cleaning (8, con precauciones) y Final Verification (10).
  - Registro de acciones y herramientas abiertas durante la sesión, y observaciones del técnico.
  - La sesión sobrevive a reinicios de ARSNET y de Windows (`data\current-session.json`).
- **Repair Center** en el orden recomendado:
  - pre-check: privilegios, reinicio pendiente, espacio, batería, TrustedInstaller, Windows Update, directivas y
    System Protection
  - Restore Point con verificación posterior y límite de 24 h
  - DISM CheckHealth / ScanHealth / RestoreHealth (`/English`, errores conocidos explicados)
  - `sfc /scannow` interpretado con las líneas `[SR]` de CBS.log escritas durante ese análisis
    (independiente del idioma), con `sfc-details.txt`
  - "reiniciar y repetir SFC" detectando el reinicio real
  - `chkdsk <unidad>: /scan` por exit code
- **Reporte** HTML autocontenido (A4, datos escapados, logo incrustado) y **PDF con Microsoft Edge headless**, con
  perfil temporal. Si no hay Edge, se indica el camino alternativo (Imprimir → Guardar como PDF).
- Pantallas **Sesión**, **Repair Center** e **Historial**, y chip de sesión en la barra superior.
- `GET /api/repair/state`; rutas `/api/session/*` y `/api/sessions`; eventos de auditoría `session.*`.
- Pruebas: intérpretes con salidas reales en inglés y español (incluida la salida UTF-16 de SFC), CBS.log
  rotado, escape del reporte y flujo completo de sesión contra el servidor (también tras reiniciarlo). 250 pruebas.

### Cambiado
- Una petición con el token de una ejecución anterior (pestaña vieja) ya no muestra un aviso en la consola: se
  registra en el log y la pestaña se recarga sola.
- Al cerrar ARSNET desde la interfaz se detiene el sondeo de estado de la pestaña.

## 1.1.0-beta — Fase 1: plataforma y seguridad (2026-12-11)

Reescritura completa sobre **Windows PowerShell 5.1**, sin Python ni dependencias externas, para que funcione en
cualquier Windows 10/11 desde una carpeta o un USB.

### Añadido
- Servidor HTTP propio sobre `TcpListener` ligado solo a `127.0.0.1` (sin http.sys), con selección automática
  de puerto (8765–8775).
- Seguridad:
  - token por ejecución
  - validación de Host, Origin y Sec-Fetch-Site
  - `POST` solo JSON
  - límite de 64 KB
  - CSP y anti-framing
  - auditoría de rechazos
- Allowlist de acciones con modos R/M/O, validación de parámetros, confirmación obligatoria en el servidor,
  `REQUIRES_ADMIN` y modo solo lectura.
- Motor de jobs en procesos hijo:
  - timeout, cancelación y salida en vivo
  - decodificación UTF-16/UTF-8/OEM
  - historial persistente
  - una sola acción exclusiva a la vez
- Auditoría append-only (JSONL mensual) y log técnico con rotación.
- Métricas en vivo (CPU, RAM, disco y red) por clases CIM independientes del idioma.
- Snapshot del sistema con reglas transparentes (el umbral aparece en cada hallazgo):
  - espacio libre, RAM, CPU y uptime (con aviso de Fast Startup)
  - reinicio pendiente y Reliability Index
  - antivirus vía Security Center (compatible con antivirus de terceros), Firewall y Startup
- Interfaz dark mode con identidad ARSNET:
  - Dashboard, Herramientas de Windows (21 accesos), Actividad, Auditoría y Ayuda
  - visor de ejecución en vivo
  - reinicio como administrador desde la interfaz
- `-SelfTest`: autodiagnóstico del entorno (PowerShell, Language Mode, Execution Policy, puerto, archivos
  bloqueados, integridad, permisos).
- Verificación de integridad con `MANIFEST.json` (SHA256).
- Launchers `START-ARSNET.bat` / `START-ARSNET-ADMIN.bat` que detectan la ejecución desde dentro del ZIP.
- README con guía de uso y solución de problemas, SECURITY.md.

### Notas
- `ipconfig /flushdns` requiere administrador en Windows 11 reciente; la acción está marcada como tal.
