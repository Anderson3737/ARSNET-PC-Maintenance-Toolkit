# Pruebas de ARSNET PC Maintenance Toolkit

Versión de este documento: **2.0.1**

ARSNET solo marca algo como correcto si se ejecutó y su resultado se pudo interpretar. Este documento aplica el mismo
criterio al propio toolkit: qué está probado, dónde y cómo, y qué falta.

---

## 1. Pruebas automáticas

Están en la copia de desarrollo (`tests\Run-Tests.ps1`, sin Pester ni dependencias), no en el ZIP.
`build\Build-Release.ps1` las ejecuta antes de empaquetar: **si alguna falla, no se genera el ZIP**.

| Bloque | Qué comprueba |
|---|---|
| Sintaxis y codificación | Todos los `.ps1` se analizan sin errores; UTF-8 con BOM si tienen acentos; `.bat` en ASCII y CRLF; JSON válidos |
| Unitarias | Decodificación de salidas (UTF-16, UTF-8, OEM), validación de parámetros, *path traversal*, estado agregado, tokens, allowlist de acciones |
| Intérpretes | DISM, SFC y CHKDSK con salidas reales en **inglés y español** (correcto, reparado, no reparable, 0x800f081f…) |
| Diagnósticos (Fase 3) | Event Log Analyzer, BSOD, Security Center, Windows Update, red, hardware, batería, Startup y software con datos simulados |
| Fase 4 | Safe Cleanup en carpetas simuladas (antigüedad, archivos en uso, de solo lectura, excluidos, *junctions*), herramientas por firma o SHA256, historial y fallos repetidos, exportar e importar (incluidos ZIP maliciosos), recomendaciones y perfiles |
| Fase 5: instalador | Instalación, actualización y desinstalación en carpetas de `%TEMP%`, con Escritorio, menú Inicio y clave de Aplicaciones de prueba (ver abajo) |
| Servidor | Arranca un ARSNET real en `127.0.0.1`: token, Host y Origin ajenos, tamaño del body, `confirm`, autorización del cliente, sesiones, reporte HTML y PDF, Safe Cleanup (solo análisis y bloqueos), exportar e importar |

Pruebas del instalador:
- Rechaza sin copiar nada: la copia de desarrollo sin `MANIFEST.json`, un paquete alterado, la raíz de una unidad, la
  carpeta de Windows, una carpeta de red, la carpeta del propio paquete y una carpeta con otros archivos.
- En la instalación comprueba la copia verificada con el manifiesto, `install.json`, los 6 accesos directos (destino e
  icono, y que *Guía de uso* abre `GUIA-DE-USO.md`), la entrada en Aplicaciones y la auditoría. También que no
  queda la marca de descarga.
- No actualiza ni desinstala si ARSNET está abierto desde esa carpeta.
- La actualización conserva `data\`, `config.json` y `tools\` y borra los archivos que el paquete nuevo ya no trae.
- La desinstalación se lanza desde la propia copia instalada y conserva datos y configuración. Reinstalar los
  reutiliza, y `-RemoveData` borra la carpeta completa.

**Regla fija:** `cleanup_run` nunca se ejecuta de verdad en las pruebas (borraría temporales reales). Solo se prueba
con carpetas simuladas o comprobando sus bloqueos. Lo mismo vale para las reparaciones: en las pruebas automáticas
solo se verifican sus intérpretes y bloqueos.

Resultado de la versión 2.0.1: **577 pruebas correctas, 0 fallidas** (2026-12-15). En la 2.0.0 (576 pruebas,
2026-12-14) también se comprobó de punta a punta: el ZIP se extrajo e instaló en una carpeta temporal, ARSNET se abrió desde la copia instalada (*Modo*:
"Instalado en este PC", integridad verificada) y desde la copia portable (*Modo*: "Portable"), y después se
desinstaló conservando `data\` y `config.json`.

---

## 2. Matriz de pruebas en Windows real

| Área | Automáticas | E2E en desarrollo (Windows 11, sin elevar) | Técnico: Windows 11 Pro, estándar y administrador | Windows 10 | Windows en español |
|---|---|---|---|---|---|
| Arranque, `-SelfTest`, integridad, puerto, token | ✔ | ✔ | ✔ | Pendiente | Pendiente |
| Dashboard, métricas en vivo, snapshot, recomendaciones | ✔ | ✔ | ✔ | Pendiente | Pendiente |
| Sesiones, Before/After, checklists, reporte HTML + PDF | ✔ | ✔ | ✔ | Pendiente | Pendiente |
| Repair Center: Restore Point, DISM, SFC, CHKDSK | Intérpretes y bloqueos | `REQUIRES_ADMIN` sin ejecutar | ✔ (administrador) | Pendiente | Pendiente |
| Diagnóstico de lectura (eventos, BSOD, seguridad, Windows Update, red, hardware, batería, inicio, software) | ✔ | ✔ | ✔ | Pendiente | Pendiente |
| Solo administrador: SMART, BitLocker, TPM, Defender Quick Scan y firmas, renovar IP, energy report | Bloqueos | `REQUIRES_ADMIN` | ✔ (administrador) | Pendiente | Pendiente |
| PC lento y Registry Maintenance | ✔ | ✔ | ✔ | Pendiente | Pendiente |
| Safe Cleanup: análisis | ✔ | ✔ | ✔ | Pendiente | Pendiente |
| Safe Cleanup: limpieza real (incluidas Windows Temp, Delivery Optimization y WER como administrador) | Carpetas simuladas | — | ✔ | Pendiente | Pendiente |
| Herramientas externas: firma, SHA256 aprobado, Autoruns firmado | ✔ | ✔ | ✔ | Pendiente | — |
| Temperaturas con LibreHardwareMonitor | ✔ | `NOT_AVAILABLE` sin la herramienta | ✔ | Pendiente | — |
| Equipos, gráficas, exportar e importar entre USB | ✔ | ✔ | ✔ | Pendiente | — |
| Tema Grafito · Magenta (15 pantallas) | — | ✔ | ✔ | Pendiente | — |
| Instalador: instalar, actualizar, desinstalar (v2.0.0) | ✔ | Carpetas de prueba | **Pendiente** | Pendiente | Pendiente |

✔ probado · — no aplica · Pendiente: falta probarlo.
La columna del técnico recoge lo que él confirmó el 2026-12-14: Fases 1 a 4 y el tema, también como administrador.

---

## 3. Checklist para un equipo nuevo

Úsala en Windows 10, en un Windows en español o en cualquier equipo distinto de los ya probados. Anota el resultado de
cada paso en la tabla de la sección 4.

1. **Descarga:** comprueba el SHA256 del ZIP con `SHA256SUMS.txt` (`Get-FileHash`) y extráelo completo.
2. **Entorno:** `START-ARSNET.bat -SelfTest` termina sin `FAIL`.
3. **Arranque:** `START-ARSNET.bat` abre la interfaz. En *Ayuda*, *Integridad* dice "verificada" y *Modo*, "Portable".
4. **Dashboard:** métricas en vivo, snapshot sin `ERROR`, Reliability Index y antivirus correctos (compáralos con
   Windows Security).
5. **Diagnóstico → Ejecutar todos:** ningún módulo en `ERROR` o `TIMEOUT`. En Windows en español, revisa también los
   textos de eventos, la prueba de red y las fechas.
6. **Sesión:** ábrela, recorre una checklist, toma el After y genera el reporte HTML + PDF.
7. **Como administrador** (`START-ARSNET-ADMIN.bat`):
   - Restore Point;
   - DISM CheckHealth;
   - `sfc /scannow`, que debe terminar con un estado interpretado y no con `NOT_INTERPRETED`;
   - `chkdsk /scan`;
   - SMART y BitLocker.
8. **Safe Cleanup:** analiza y limpia una categoría. El espacio liberado debe ser coherente con el análisis.
9. **Equipos:** exporta el equipo e impórtalo en otra copia (otro USB).
10. **Instalador:**
    - ejecuta `INSTALAR-ARSNET.bat`;
    - abre ARSNET desde el acceso del Escritorio (*Ayuda → Modo*: "Instalado en este PC");
    - vuelve a ejecutar el instalador (reinstalación);
    - desinstala desde *Configuración → Aplicaciones* y comprueba que `%LOCALAPPDATA%\ARSNET\data` se conserva.

Si algo falla, anota la versión (`VERSION`), el mensaje de la consola y las últimas líneas de
`data\logs\arsnet.log`.

---

## 4. Registro de pruebas en equipos

| Fecha | Equipo | Windows (edición, build, idioma) | Pasos correctos | Problemas | Notas |
|---|---|---|---|---|---|
| 2026-12-14 | MSI Summit A16 AI+ | Windows 11 Pro 26H2, inglés | Fases 1–4 y tema (confirmado por el técnico) | — | Instalador 2.0.0 pendiente |
|  |  |  |  |  |  |
