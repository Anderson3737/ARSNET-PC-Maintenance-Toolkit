# ARSNET PC Maintenance Toolkit — Resumen maestro v2.0

**Documento de transferencia de contexto, actualizado al cierre de la v2.0.0 (2026-12-14).** Sustituye al resumen
maestro de la v1.0 como punto de partida para continuar el proyecto en otro chat. El documento original sigue en
`Documentos\ARSNET_PC_Maintenance_Toolkit_Resumen_Maestro.md`, con una copia en `docs\Especificacion_Resumen_Maestro.md`.
Los dos se conservan sin cambios como especificación de partida.

- **Nombre:** ARSNET PC Maintenance Toolkit
- **Versión:** 2.0.1. Paquete `ARSNET_PC_Maintenance_Toolkit_v2.0.1.zip`, con su SHA256 en `SHA256SUMS.txt`.
  La 2.0.1 solo añade la guía de uso (`GUIA-DE-USO.md`) a la 2.0.0.
- **Objetivo:** mantenimiento preventivo, diagnóstico, limpieza, reparación y optimización de Windows 10/11, en el
  laboratorio propio y en equipos de clientes.
- **Idioma:** español, con los términos técnicos de Windows en inglés.
- **Diseño:** dark mode con el tema **Grafito · Magenta** y la letra Segoe UI.

---

## 1. Visión (sin cambios)

Una consola local de soporte técnico, no solo una guía. Obtiene información real del equipo, ejecuta verificaciones y
diagnósticos, guía al técnico con checklists, repara con confirmación y deja evidencia. También compara el estado
Before/After, genera reportes HTML y PDF y guarda el historial por equipo.

## 2. Decisiones que cambian la especificación original

| Especificación v1.0 | v2.0 | Motivo |
|---|---|---|
| Backend en Python (`http.server`) | **Windows PowerShell 5.1 puro** (`TcpListener` en 127.0.0.1) | Viene en todo Windows 10/11: funciona en cualquier PC sin instalar nada, desde un USB |
| SQLite | Archivos JSON por equipo y sesión en `data\`, con índice y auditoría JSONL | Sin dependencias. Se copia, se exporta y se audita fácilmente |
| Checklists en `localStorage` | Checklists en la sesión, en el servidor | Sobreviven a reinicios y llegan al reporte |
| Reporte imprimible | HTML autocontenido + **PDF nativo** con Edge headless | Sin librerías. Si Edge falla, queda el HTML |
| Instalador Windows | **Instalador opcional** en PowerShell, sin administrador | El modo portable sigue siendo el principal |
| Logo | Logo tipográfico SVG reemplazable | Identidad ARSNET sin dependencias |

Datos del cliente: el ID del equipo y el técnico son obligatorios; el nombre y el contacto del cliente, opcionales.

## 3. Arquitectura

- `arsnet.ps1` arranca un servidor HTTP propio sobre `TcpListener`, solo en `127.0.0.1` (puertos 8765–8775). Usa un
  token de 256 bits por arranque y valida Host, Origin y Sec-Fetch-Site. La CSP es `default-src 'self'`.
- La interfaz está hecha con HTML, CSS y JavaScript sin librerías. Tiene 15 pantallas y una gráfica SVG propia.
- Hay **50 acciones** en una allowlist (`lib\Actions.ps1`):
  - 19 de lectura (R), 9 que modifican Windows (M) y 22 que abren herramientas nativas (O);
  - 12 requieren administrador.
  - Cada acción corre en un proceso hijo (`actions\worker.ps1`) con timeout y cancelación.
- Los intérpretes de DISM, SFC y CHKDSK leen el exit code, `CBS.log [SR]` y `DISM /English`, nunca el texto
  localizado. Los eventos se leen por Provider + Event ID y las métricas por clases CIM.
- La integridad se comprueba con `MANIFEST.json`, que guarda el SHA256 de cada archivo del paquete.
- El tamaño aproximado es de 7.500 líneas de PowerShell y 3.000 de HTML, CSS y JS, en 55 archivos y unos 250 KB
  comprimidos.

## 4. Módulos implementados

| Módulo de la especificación | En v2.0 |
|---|---|
| 4.1 Dashboard | Snapshot con reglas y umbrales visibles. Métricas en vivo de CPU, RAM, disco y red, con gráfica de 10 min. **Recomendaciones** (11 reglas) y accesos rápidos |
| 4.2 Quick Verification · 4.3 Maintenance Center · 4.12 Physical Cleaning · 5 Final Verification | Checklists de la sesión con evidencia automática junto a cada ítem y botón **Analizar** |
| 4.4 Repair Center | Pre-check y los 7 pasos en orden: Restore Point, DISM Check/Scan/RestoreHealth, SFC, reinicio, SFC y `chkdsk /scan`, con resultado interpretado |
| 4.5 Registry Maintenance | Guía para cambios manuales con exportación previa y checklist. **Sin limpieza del registro** |
| 4.6 Slow PC Troubleshooting | Asistente *PC lento* por síntoma que mide unos segundos y propone diagnósticos |
| 4.7 Security Center | Antivirus vía Security Center (también de terceros), firmas, Firewall, Secure Boot, TPM y BitLocker. Defender Quick Scan y actualización de firmas solo si Defender es el activo |
| 4.8 Hardware · 4.9 Battery | Inventario, SMART (admin), dispositivos con error, salud de la batería, battery report y energy report |
| 4.10 Network | Prueba en cadena (adaptador → IP → gateway → Internet → DNS → HTTPS). Flush DNS y renovar IP solo cuando hacen falta |
| 4.11 Drivers & Windows Update | Últimas actualizaciones, reinicio pendiente, servicios y dispositivos con error |
| 6 Catálogo de herramientas | 22 herramientas nativas de Windows. Catálogo de 7 herramientas externas (Autoruns, Process Explorer, TCPView, CrystalDiskInfo, HWiNFO, LibreHardwareMonitor, BlueScreenView), que se abren solo con firma válida o SHA256 aprobado |
| 7 Maintenance Profiles | Quick, Basic, Full, Advanced y Preventive como guías paso a paso dentro de la sesión |
| 8 Extras | Before/After con notas de comparabilidad, historial por equipo con gráficas, problemas repetidos, Safe Cleanup seleccionable (6 categorías, archivos de más de 24 h), Event Log Analyzer y BSOD, temperaturas con LibreHardwareMonitor, exportar e importar historial en ZIP, reporte HTML y PDF con la marca ARSNET |

## 5. Seguridad

Las 15 reglas obligatorias de la especificación se cumplen y están detalladas en `SECURITY.md`. Las principales:

- Escucha solo en 127.0.0.1, con token y validación de Host, Origin y tamaño de la petición.
- Allowlist de acciones con parámetros validados por regex. No hay ejecución de texto arbitrario.
- Separación entre lectura (R), modificación (M) y apertura de herramientas (O). Las acciones M exigen
  `confirm: true` en el servidor y la autorización del cliente si hay sesión. `readOnlyMode` las bloquea todas.
- La elevación es solo por UAC. Sin elevar, las acciones de administrador devuelven `REQUIRES_ADMIN` sin ejecutarse.
- Auditoría append-only en `data\audit`.
- No envía datos fuera del equipo: la única salida es la prueba de red que lanza el técnico.
- No guarda credenciales.
- No limpia el registro ni desactiva Defender, Firewall, Windows Update o servicios de seguridad.
- Nunca marca como correcto algo que no se ejecutó.

## 6. Distribución (Fase 5)

- **Portable:** se extrae el ZIP y se ejecuta `START-ARSNET.bat` (o `START-ARSNET-ADMIN.bat`). Los datos van en `data\`,
  junto al toolkit.
- **Instalador opcional** (`INSTALAR-ARSNET.bat` → `Install-ARSNET.ps1`):
  - no pide administrador;
  - verifica el paquete con el manifiesto y lo copia a `%LOCALAPPDATA%\ARSNET`;
  - crea accesos directos (normal y administrador) en el Escritorio y en el menú Inicio, y la entrada en
    Configuración → Aplicaciones (HKCU).
  - Al actualizar conserva `data\`, `config.json` y `tools\`.
  - El desinstalador borra solo los archivos del paquete y conserva los datos, salvo `-RemoveData`.
- **Build reproducible** (`build\Build-Release.ps1`):
  - pasos: normalizar, pruebas, manifiesto, ZIP y `SHA256SUMS.txt`;
  - la fecha sale del CHANGELOG y el orden de los archivos es ordinal, así que el mismo código produce el mismo ZIP;
  - el script lo verifica compilando dos veces.

## 7. Estado de las pruebas

- **576 pruebas automáticas** en la v2.0.0, todas correctas: sintaxis, unitarias, intérpretes en inglés y español,
  diagnósticos, Fase 4, instalador y servidor real. Se ejecutan en cada build y bloquean el ZIP si alguna falla.
  Detalle en `TESTING.md`.
- **El técnico confirmó (2026-12-14)** las Fases 1 a 4 y el tema en Windows 11 Pro (inglés), también como
  administrador.
- **Pendiente:** probar en Windows 10 y en Windows en español, y que el técnico pruebe el instalador 2.0.0. La matriz y la
  checklist están en `TESTING.md`.

## 8. Versiones

| Fase | Versión | Contenido |
|---|---|---|
| 1 | 1.1.0-beta | Plataforma segura, Dashboard, herramientas, actividad y auditoría |
| 2 | 1.1.0 | Sesiones, Before/After, checklists, Repair Center, reporte HTML + PDF |
| 3 | 1.5.0 | Diagnóstico avanzado (eventos, BSOD, seguridad, Windows Update, red, hardware, batería, inicio, software), PC lento, Registry Maintenance |
| 4 | 2.0.0-beta | Equipos e historial con gráficas, problemas repetidos, Safe Cleanup, herramientas externas verificadas, temperaturas, recomendaciones, perfiles, exportar/importar |
| 4 | 2.0.0-beta.2 | Tema Grafito · Magenta |
| 5 | **2.0.0** | Instalador opcional, build reproducible, `TESTING.md` y documentación final |
| — | **2.0.1** | `GUIA-DE-USO.md`, guía para personas sin conocimientos técnicos, dentro del paquete y en el menú Inicio |

## 9. Limitaciones conocidas y próximos pasos

- Falta probarlo en Windows 10 y en Windows en español.
- Los scripts no tienen firma de código: SmartScreen o el antivirus pueden avisar. Firmarlos con un certificado
  Authenticode reduciría esos avisos en los equipos de clientes.
- Las temperaturas de CPU y GPU dependen de LibreHardwareMonitor; el estado de antivirus de terceros, de Security Center.
- Las gráficas comparan snapshots tomados en condiciones distintas: sirven para ver tendencias, no para medir el
  efecto exacto de una reparación.

## 10. Reglas para continuar

- Partir del código de la v2.0.0. No reconstruir y no reintroducir Python.
- Mantener PowerShell 5.1 sin dependencias, la marca ARSNET y el tema Grafito · Magenta. El magenta es solo un
  detalle, nunca un estado.
- Español, con los términos técnicos en inglés.
- Sin Registry Cleaner, sin comandos arbitrarios y sin desactivar protecciones de Windows.
- Separar diagnóstico, recomendación y reparación. Confirmar todo lo que modifique Windows.
- `cleanup_run` nunca se ejecuta de verdad en las pruebas.
- Cada versión se entrega con su entrada en el CHANGELOG (el build la exige), pruebas en verde, ZIP y SHA256.
- Probar en Windows real antes de dar algo por bueno.

## 11. Prompt para el siguiente chat

> Vamos a continuar el desarrollo de **ARSNET PC Maintenance Toolkit v2.0.0**, una consola local en PowerShell 5.1 +
> HTML/CSS/JS para mantenimiento, diagnóstico y reparación de Windows 10/11, portable y con instalador opcional.
>
> Adjunto la carpeta del proyecto (`toolkit\`, `build\`, `tests\`, `docs\`) y este resumen maestro. El ZIP de la
> v2.0.0 solo contiene `toolkit\`: el build y las pruebas están en la carpeta del proyecto. Primero lee `README.md`, `SECURITY.md`, `TESTING.md` y
> `CHANGELOG.md`, y analiza el código existente: no lo reconstruyas. Mantén la arquitectura sin dependencias, la
> allowlist de acciones, la auditoría y las reglas de seguridad.
>
> Antes de modificar archivos, presenta el plan y tus preguntas. Entrega cada cambio probado, con su entrada en el
> CHANGELOG y empaquetado con `build\Build-Release.ps1`.
