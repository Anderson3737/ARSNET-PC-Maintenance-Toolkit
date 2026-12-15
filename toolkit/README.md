# ARSNET PC Maintenance Toolkit

Consola local de **mantenimiento, diagnóstico y reparación de Windows 10/11** para técnicos.
Es portable: se copia a un USB y se ejecuta con doble clic. **No necesita instalarse** ni Python, .NET adicional
o conexión a Internet. Si lo usas a diario en tu propio PC, tiene un instalador opcional (sección 2).

> Versión de esta guía: **2.0.1**
>
> ¿No eres técnico? Empieza por **`GUIA-DE-USO.md`**, en esta misma carpeta: explica ARSNET con palabras sencillas.

---

## 1. Requisitos

| Requisito | Detalle |
|---|---|
| Sistema | Windows 10 o Windows 11 (Home, Pro, Enterprise, Education; x64 o ARM64) |
| PowerShell | Windows PowerShell 5.1 (viene incluido en Windows 10/11) |
| Navegador | Cualquiera moderno (Edge viene con Windows) |
| Permisos | Usuario estándar para diagnóstico. **Administrador** para reparaciones |
| Espacio | ~1 MB el toolkit + lo que ocupen los datos (sesiones, reportes) |

---

## 2. Inicio rápido

1. **Extrae el ZIP completo.** Haz clic derecho sobre el ZIP, elige **Extraer todo…** y escoge una carpeta o un USB.
   *No lo ejecutes desde dentro del ZIP.*
2. Abre la carpeta extraída y haz doble clic en **`START-ARSNET.bat`**.
3. Se abre una ventana de consola (el servidor local) y el navegador con la interfaz en
   `http://127.0.0.1:8765`.
4. **No cierres la ventana de consola** mientras uses ARSNET. Para salir, usa *Ayuda → Cerrar ARSNET* o pulsa
   `Ctrl + C` en la consola.

### Modo administrador

Las reparaciones (DISM, SFC, CHKDSK), los Restore Points, SMART, BitLocker, Defender Quick Scan, renovar la IP,
el informe de energía, Flush DNS y, en Safe Cleanup, los temporales de Windows, la caché de Delivery Optimization y
los informes de errores de todo el equipo necesitan privilegios de administrador.
Tienes dos formas de obtenerlos:

- Ejecuta **`START-ARSNET-ADMIN.bat`**. Aparece el aviso de UAC y ARSNET se abre elevado en una ventana nueva.
- Desde la interfaz, haz clic en la píldora **"Usuario estándar"** (arriba a la derecha) y elige
  **Reiniciar como administrador**. La pestaña se reconecta sola.

Sin elevar, esas acciones devuelven el estado `REQUIRES_ADMIN` y **no ejecutan nada**.

### Verificar la descarga (SHA256)

Junto a cada ZIP se publica su SHA256 en `SHA256SUMS.txt`. Antes de extraerlo, comprueba que coinciden:

```powershell
Get-FileHash ".\ARSNET_PC_Maintenance_Toolkit_v2.0.0.zip" -Algorithm SHA256
```

Si el valor no coincide, no uses ese ZIP: descárgalo o cópialo otra vez. Al arrancar, ARSNET comprueba además el
SHA256 de cada uno de sus archivos con `MANIFEST.json` (*Ayuda → Integridad*).

### Instalar en este PC (opcional)

El modo portable sigue siendo el principal: en los equipos de los clientes, ejecuta ARSNET desde el USB y no instales
nada. El instalador es para **tu propio PC**, si quieres abrir ARSNET desde el Escritorio o el menú Inicio.

1. Extrae el ZIP y haz doble clic en **`INSTALAR-ARSNET.bat`**. **No pide administrador.**
2. Revisa el resumen y confirma con **S**. Si la carpeta `tools\` tiene herramientas de terceros, pregunta si las
   copia también.
3. El instalador:
   - comprueba el SHA256 de cada archivo con `MANIFEST.json` y no instala un paquete alterado;
   - copia ARSNET a **`%LOCALAPPDATA%\ARSNET`** y verifica la copia;
   - crea los accesos **ARSNET** y **ARSNET (Administrador)** en el Escritorio y en *Menú Inicio → ARSNET*, junto con
     *Guía de uso* (abre `GUIA-DE-USO.md`) y *Desinstalar ARSNET*;
   - añade ARSNET a **Configuración → Aplicaciones** (una clave en el registro del usuario, HKCU);
   - lo anota en la auditoría (`data\audit`).

Los datos de la copia instalada van en su propia carpeta `data\` (`%LOCALAPPDATA%\ARSNET\data`), separados de los del
USB. Para llevar el historial de un equipo del USB al PC, o al revés, usa **Equipos → Exportar / Importar**.

Opciones (se añaden al `.bat` o a `Install-ARSNET.ps1`):

| Opción | Uso |
|---|---|
| `-Destination "D:\ARSNET"` | Otra carpeta de instalación (vacía o nueva; nunca la raíz de una unidad ni la carpeta de Windows) |
| `-NoDesktopShortcut` | Sin accesos en el Escritorio (los del menú Inicio sí se crean) |
| `-NoUninstallEntry` | Sin entrada en Configuración → Aplicaciones |
| `-IncludeTools` | Copia las herramientas de `tools\` sin preguntar |
| `-Yes` | Sin preguntas (instalación desatendida) |

```powershell
.\INSTALAR-ARSNET.bat -Destination "D:\ARSNET" -NoDesktopShortcut
```

**Actualizar.** Ejecuta `INSTALAR-ARSNET.bat` desde el ZIP de la versión nueva. Conserva `data\`, tu `config.json` y
las herramientas de `tools\`, y borra solo los archivos que la versión anterior traía y la nueva ya no incluye. Antes,
cierra ARSNET: si está abierto, el instalador se detiene sin tocar nada.

**Desinstalar.** Desde *Configuración → Aplicaciones → ARSNET PC Maintenance Toolkit*, desde *Menú Inicio → ARSNET →
Desinstalar ARSNET* o con este comando:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\ARSNET\Install-ARSNET.ps1" -Uninstall
```

- Borra los archivos del programa, los accesos directos y la entrada en Aplicaciones.
- **Conserva `data\` (historial), `config.json` y las herramientas de terceros de `tools\`.** Si vuelves a instalar en la
  misma carpeta, ARSNET los reutiliza.
- Para borrarlo todo, incluido el historial, añade `-RemoveData`. Te pide que escribas **BORRAR**: no se puede
  deshacer. Si necesitas el historial, expórtalo antes desde *Equipos*.
- Una copia portable no se desinstala: basta con borrar su carpeta.

---

## 3. Flujo de trabajo recomendado

1. **Abre una Sesión** (pantalla *Sesión*):
   - ID del equipo: se sugiere el nombre del equipo + el final del serial de BIOS, y se reconoce si el equipo ya vino antes.
   - Técnico, perfil (Quick, Basic, Full, Advanced, Preventive), motivo y, opcionalmente, cliente y contacto.
   - Marca **"El cliente autorizó modificar el equipo"** si tienes su permiso. Sin esa autorización, ARSNET bloquea en
     esa sesión todas las acciones que modifican Windows. Puedes registrarla más tarde.
   - Al abrirla se toma el **snapshot Before** automáticamente.
   - La tarjeta **Guía del perfil** muestra los pasos del perfil en orden, con su estado. **Ejecutar las lecturas
     pendientes** lanza de una vez los diagnósticos del perfil (solo lectura). Las acciones que modifican Windows se
     ejecutan una a una, cada una con su confirmación.
2. **Quick Verification:** recorre la checklist. Junto a varios ítems verás la evidencia automática (espacio,
   antivirus, reinicio pendiente, Startup, Reliability). El estado de cada ítem lo decides tú.
3. **Diagnóstico:** pulsa **Ejecutar todos** (1–2 minutos, solo lectura) o, si el cliente se queja de lentitud,
   usa **PC lento** con el síntoma que describe. Los resultados llegan a la sesión, a las checklists (botón
   **Analizar** junto a cada ítem) y al reporte.
4. **Repair Center:** ejecuta el pre-check y después, en orden: Restore Point → DISM CheckHealth → ScanHealth →
   RestoreHealth → `sfc /scannow` → reinicio → `sfc /scannow` → `chkdsk /scan`.
5. **Safe Cleanup:** analiza los temporales y limpia solo las categorías que el cliente autorice.
6. **Maintenance Center / Physical Cleaning:** completa las checklists según el perfil.
7. **Snapshot After** al terminar (idealmente después de reiniciar) y **Final Verification**.
8. **Genera el reporte** (HTML + PDF) y **cierra la sesión**. En **Equipos** verás la evolución del equipo entre
   visitas y podrás exportar su historial a un ZIP.

> La sesión abierta sobrevive a los reinicios de ARSNET y de Windows (por ejemplo, al relanzar como administrador
> o al reiniciar después de SFC): al volver a abrir ARSNET continúa donde la dejaste.

---

## 4. Pantallas

| Pantalla | Qué hace |
|---|---|
| **Dashboard** | Snapshot del equipo: Windows edition y build, CPU, RAM, disco del sistema, uptime, Reliability Index, antivirus, reinicio pendiente y Startup Items. Incluye una gráfica en vivo de CPU, RAM y disco (10 min), hallazgos con el umbral aplicado y **Recomendaciones** (sección 10). |
| **Sesión** | Ficha del servicio, autorización del cliente, **Guía del perfil**, Before/After con comparación, checklists (Quick Verification, Maintenance Center, Physical Cleaning, Final Verification), acciones registradas, observaciones y reporte. |
| **Safe Cleanup** | Análisis y limpieza seleccionable de temporales con más de 24 h. Ver la sección 7. |
| **Herramientas externas** | Autoruns, Process Explorer, CrystalDiskInfo, LibreHardwareMonitor y otras que copies en `tools\`, verificadas por firma o SHA256 antes de abrirlas. Ver la sección 8. |
| **Diagnóstico** | 10 módulos de solo lectura (eventos, BSOD, seguridad, Windows Update, red, hardware, batería, inicio, software, temperaturas) con **Ejecutar todos** y acciones que solo aparecen cuando el resultado las justifica. Ver la sección 6. |
| **PC lento** | Asistente por síntoma: mide CPU, memoria, disco y procesos durante unos segundos y propone los siguientes diagnósticos. |
| **Registry Maintenance** | Guía para cambios manuales en el registro (exportar antes, un cambio cada vez, verificar, revertir) con su checklist. **ARSNET no limpia el registro.** |
| **Repair Center** | Pre-check y los 7 pasos de reparación en orden, con el último resultado de cada uno y el comando que se ejecuta. |
| **Equipos** | Inventario de los equipos atendidos, ficha de cada uno con gráficas de su evolución, problemas repetidos, exportar e importar. Ver la sección 9. |
| **Historial** | Sesiones guardadas en este toolkit: filtro, detalle, comparación y regeneración del reporte. |
| **Herramientas Windows** | Abre las consolas nativas: Task Manager, Resource Monitor, Reliability Monitor, Event Viewer, Device Manager, Disk Cleanup, Storage, Windows Security, Services, System Protection, Registry Editor, etc. |
| **Actividad** | Historial de acciones ejecutadas: estado, resultado, duración y salida original del comando. |
| **Auditoría** | Registro append-only de todo lo que hizo ARSNET (también las peticiones rechazadas por seguridad). |
| **Ayuda y seguridad** | Leyenda de estados, datos del entorno, reinicio como administrador y cierre. |

### Aspecto

La interfaz usa el tema **Grafito · Magenta**: fondo negro grafito, botones con el cian de ARSNET y detalles en
magenta (menú activo, marcas de sección, pasos, selección y foco del teclado). El magenta nunca indica un estado: los
estados tienen siempre su color y su etiqueta. En la gráfica en vivo, CPU va en cian, RAM en magenta y Disco en ámbar.
El reporte HTML/PDF no cambia con el tema: sigue en fondo blanco para imprimir.

### Estados

| Estado | Significado |
|---|---|
| `PASS` | Correcto según la regla mostrada |
| `WARNING` | Requiere atención |
| `FAIL` | Problema que conviene resolver |
| `INFO` | Dato informativo, sin juicio |
| `NOT_TESTED` | No se ha probado todavía |
| `RUNNING` | En ejecución |
| `REQUIRES_ADMIN` | Necesita ARSNET elevado; no se ejecutó nada |
| `NOT_AVAILABLE` | El equipo o el hardware no ofrece ese dato |
| `NOT_INTERPRETED` | La salida no se reconoce; revisa la salida original |
| `CANCELLED` / `TIMEOUT` | Detenido por el técnico o por superar el tiempo máximo; no es concluyente |
| `ERROR` | Falló la ejecución del diagnóstico |

### Tipos de acción

- **Lectura** (`R`): solo consulta información.
- **Modifica Windows** (`M`): pide confirmación con casilla de "entiendo el impacto", el servidor también la exige,
  y queda auditada.
- **Abre herramienta** (`O`): abre una consola de Windows. Lo que hagas dentro es manual.

### Before / After

La comparación separa lo **comparable** de lo que es **solo referencia**:

| Medición | Tratamiento |
|---|---|
| Espacio libre, Startup Items, reinicio pendiente, antivirus, Firewall, hallazgos FAIL/WARNING | Comparables. El espacio cuenta como mejora solo a partir de +0,5 GB |
| RAM y CPU | Lecturas puntuales: dependen de lo que esté abierto en ese momento. Nunca se usan para afirmar una mejora |
| Reliability Index | Windows lo recalcula cada hora con el historial de días anteriores: no refleja de inmediato las reparaciones |

También indica si el equipo se reinició entre el Before y el After.

---

## 5. Repair Center

Requiere ARSNET **como administrador** y, si hay una sesión abierta, la **autorización del cliente**.
Cada paso pide confirmación y queda en la auditoría y en el reporte.

| Paso | Comando | Cómo se interpreta |
|---|---|---|
| Pre-check | — (solo lectura) | Privilegios, reinicio pendiente, espacio (FAIL < 5 GB, WARNING < 10 GB), batería, TrustedInstaller, Windows Update, directivas de origen de reparación y System Protection |
| 1. Restore Point | `Checkpoint-Computer … MODIFY_SETTINGS` | Se verifica que el punto aparezca en la lista. Si Windows no crea uno por el límite de 24 h, es WARNING (ARSNET no cambia esa configuración) |
| 2–4. DISM | `DISM /English /Online /Cleanup-Image /CheckHealth`, `/ScanHealth`, `/RestoreHealth` | Salida en inglés y exit code. Errores conocidos explicados (0x800f081f, 0x800f0906, 0x800f0907, 0x800f082f…) |
| 5–6. SFC | `sfc /scannow` | **Líneas `[SR]` de CBS.log** escritas durante ese análisis (independiente del idioma de Windows). El texto de pantalla en inglés o español solo confirma; si discrepa, prevalece CBS.log. Se guarda `sfc-details.txt` |
| 7. CHKDSK | `chkdsk C: /scan` | Exit code: 0 correcto, 1 corregido, 2 limpieza menor, 3 requiere reparación sin conexión (`/spotfix` o `/f`, paso manual) |

- Si SFC reparó archivos, el paso 6 te pide **reiniciar** (Restart, no Shut down) y repetir SFC. ARSNET detecta el
  reinicio por el último arranque de Windows.
- Sin salida reconocible el resultado es `NOT_INTERPRETED`: **nunca se marca como correcto algo sin evidencia**.
- Restaurar el sistema, Reset this PC o una reparación in-place son decisiones manuales que requieren
  autorización expresa del cliente. ARSNET no las ejecuta.

---

## 6. Diagnóstico

Todos los módulos son **de solo lectura**: no cambian nada en Windows. Cada hallazgo muestra la evidencia y el
umbral aplicado.

| Módulo | Qué revisa | Sin administrador |
|---|---|---|
| **Event Log Analyzer** | Errores y críticos de System y Application de 1, 7 o 30 días, agrupados por Provider + Event ID. Detectores con explicación: Kernel-Power 41, EventLog 6008, BugCheck 1001, disk 7/51/153/129, Ntfs, WHEA-Logger, Display 4101, Resource-Exhaustion 2004, WindowsUpdateClient 20, Service Control Manager, Application Error 1000 / Hang 1002. Cronología por día para correlacionar con lo que cuenta el cliente | Completo |
| **Pantallas azules (BSOD)** | BugCheck de 90 días, Kernel-Power 41 con código, minidumps y configuración de volcados. La interpretación es orientativa: **no afirma la causa raíz** | La lista de minidumps puede requerir admin |
| **Security Center** | Antivirus activo (Defender o de terceros, vía Windows Security Center), firmas, Quick Scan, Tamper Protection, amenazas de 30 días, Firewall, servicios de seguridad, UAC, Secure Boot, TPM y BitLocker | BitLocker y TPM: lectura aproximada |
| **Windows Update** | Soporte de la versión de Windows (tabla de ciclo de vida), días desde la última actualización (WARNING > 45, FAIL > 90), fallos recientes con su código explicado (se descartan los que se instalaron después), reinicio pendiente, servicios y directivas (WSUS, pausa) | Completo |
| **Prueba de red en cadena** | Adaptador → IP (APIPA) → gateway → Internet → DNS → HTTP → HTTPS. Se detiene en la primera capa que falla y explica qué revisar. Proxy y adaptadores | Completo |
| **Hardware** | Equipo, BIOS, CPU, módulos de RAM, GPU y driver, discos (estado SMART), volúmenes y dispositivos con error en Device Manager | SMART detallado (temperatura, desgaste, errores) requiere admin |
| **Batería** | Salud = carga completa / capacidad de diseño (PASS ≥ 80 %, WARNING 60–80 %, FAIL < 60 %), ciclos y `battery-report.html` de Windows | Completo |
| **Programas al inicio** | Run keys, carpetas Startup, tareas al iniciar sesión y servicios de terceros, con **firma digital**, editor y estado (habilitado o deshabilitado en Startup Apps). Señala entradas huérfanas, sin firma, desde Temp o lanzadas con scripts | Completo |
| **Inventario de software** | Programas instalados (equipo y usuario) con versión, editor y fecha, exportados a CSV. Señala optimizadores y "limpiadores", acceso remoto y software sin soporte | Completo |
| **Temperaturas** | CPU, GPU, discos y placa, leídos de **LibreHardwareMonitor** (u OpenHardwareMonitor) abierto desde *Herramientas externas*. CPU y GPU: WARNING ≥ 85 °C, FAIL ≥ 95 °C. Discos: WARNING ≥ 60 °C, FAIL ≥ 70 °C. Son lecturas puntuales: mídelas con el equipo en uso | Windows no expone estos sensores: sin la herramienta abierta devuelve `NOT_AVAILABLE` |

**Acciones que solo aparecen cuando el resultado las justifica** (todas piden confirmación y quedan auditadas):

| Acción | Cuándo aparece | Tipo |
|---|---|---|
| Actualizar firmas de Defender / Defender Quick Scan | Defender es el antivirus activo (modo Normal) | Modifica · admin |
| Renovar IP (DHCP) | La prueba de red detecta un problema de DHCP (IP APIPA, o sin gateway con DHCP). **Corta la red unos segundos** | Modifica · admin |
| Informe de energía | Equipo con batería. Tarda 60 segundos (`powercfg /energy`) | Lectura · admin |

**PC lento** mide durante 6–8 segundos (no uses el equipo mientras tanto) y evalúa según el síntoma: CPU, memoria,
disco al 100 %, inicio lento o sobrecalentamiento. Muestra los procesos que más consumen, explica los procesos de
Windows conocidos y **no cierra ningún proceso**.

**La prueba de red es lo único que sale del equipo**, y solo cuando la lanzas: ping al gateway, a 1.1.1.1 y 8.8.8.8,
TCP 443 a 1.1.1.1 si el ping está bloqueado, DNS de `www.microsoft.com`, `http://www.msftconnecttest.com/connecttest.txt`
(la misma prueba que usa Windows) y una petición HEAD a `https://www.microsoft.com/`. No envía datos del equipo.

### Registry Maintenance

ARSNET **no incluye ni recomienda "registry cleaners"**: no mejoran el rendimiento de Windows 10/11 y pueden dejar
programas o el propio Windows inservibles. La pantalla *Registry Maintenance* es una guía para cuando hay una causa
identificada y una solución documentada (Microsoft o el fabricante): documentar → Restore Point → exportar la clave →
un único cambio → verificar → revertir con el `.reg` si algo empeora. Si hay sesión abierta, cada paso se registra en
la checklist *Registry Maintenance* y aparece en el reporte.

---

## 7. Safe Cleanup

Limpieza de temporales **en dos pasos**: primero se analiza (solo lectura) y después eliges qué se borra.

1. **Analizar** mide cada categoría y muestra cuánto se puede recuperar y los archivos más grandes.
2. **Elige** las categorías y, si quieres, **excluye** archivos concretos. La Papelera nunca viene marcada.
3. **Limpiar** pide confirmación, con el resumen de lo que se borrará. Si hay una sesión abierta, necesita la
   autorización del cliente.

| Categoría | Qué borra | Sin administrador |
|---|---|---|
| Temporales del usuario | `%TEMP%` | Sí |
| Temporales de Windows | `C:\Windows\Temp` | `REQUIRES_ADMIN` |
| Papelera de reciclaje | Lo que el usuario actual envió a la Papelera hace más de 24 h, en todas las unidades fijas. Confírmalo con el cliente | Sí |
| Caché de Delivery Optimization | Copias de actualizaciones compartidas. Se vacía con el cmdlet oficial `Delete-DeliveryOptimizationCache` | `REQUIRES_ADMIN` |
| Informes de errores (WER) | Informes archivados y en cola, del usuario y de todo el equipo | Solo los del usuario |
| Caché de miniaturas | `thumbcache_*.db` de Explorer (se regenera sola) | Sí |

**Reglas fijas:**
- Solo se borran archivos con **más de 24 h** (fecha de creación y de modificación). La caché de Delivery
  Optimization es la excepción: la gestiona Windows con su propio cmdlet.
- Se omiten los archivos **en uso**, los de **solo lectura** y los que excluyas. No se siguen *junctions* ni
  enlaces simbólicos, y los datos de ARSNET nunca se tocan.
- El borrado es **definitivo** (no pasa por la Papelera).
- **Descargas, Escritorio y Documentos son solo informativos**: ARSNET muestra su tamaño para revisarlos con el
  cliente, pero no los borra. La caché de Windows Update y `Windows.old` se limpian con **Disk Cleanup**, que sabe qué
  archivos siguen en uso.
- Cada archivo queda en `cleanup-log.csv` dentro del job (borrado, en uso, excluido…). La auditoría guarda el
  resumen por categoría y el reporte de la sesión incluye la tabla de limpieza.
- El espacio liberado se mide de dos formas: la suma de lo borrado y la diferencia de espacio libre del disco.

## 8. Herramientas externas (`tools\`)

ARSNET no incluye programas de terceros, pero abre los que copies en la carpeta **`tools\`** del toolkit. El catálogo
(`tools\tools.json`) reconoce estas herramientas y sus rutas habituales:

| Herramienta | Uso | Editor esperado |
|---|---|---|
| Autoruns | Todo lo que arranca con Windows | Microsoft (Sysinternals) |
| Process Explorer | Procesos, handles y DLL | Microsoft (Sysinternals) |
| TCPView | Conexiones de red por proceso | Microsoft (Sysinternals) |
| CrystalDiskInfo | SMART detallado de discos | — |
| HWiNFO | Sensores e inventario de hardware | — |
| LibreHardwareMonitor | Temperaturas (las lee el módulo *Temperaturas*) | — |
| BlueScreenView | Análisis de minidumps | — |

Descárgalas siempre de su **web oficial** (cada tarjeta tiene el enlace). Instrucciones y nombres de carpeta en
`tools\LEEME-tools.md`.

**Antes de abrir una herramienta, ARSNET comprueba el archivo:**

| Estado | Significado | ¿Se abre? |
|---|---|---|
| **FIRMADO** | Firma Authenticode válida del editor esperado | Sí |
| **APROBADO** | Sin firma válida, pero aprobaste su SHA256 en este toolkit | Sí, mientras no cambie |
| **SIN APROBAR** | Sin firma válida y sin aprobar: revisa su origen y su SHA256 y pulsa **Aprobar SHA256** | No |
| **CAMBIADO** | El SHA256 ya no es el que aprobaste (otra versión o archivo alterado). Comprueba de dónde salió y aprueba el nuevo | No |
| **OTRO EDITOR** | Firmado por alguien distinto al editor esperado | No |
| **FIRMA ALTERADA** | La firma existe pero el archivo fue modificado después de firmarlo | No |
| **NO ESTÁ** | No se encontró en `tools\` | — |

- El SHA256 y la firma se recalculan justo antes de abrir. Las aprobaciones se guardan en
  `data\tools-trusted.json` y se pueden revocar. Todo queda en la auditoría.
- Si ARSNET está elevado, la herramienta se abre también como administrador.
- *LibreHardwareMonitor:* las versiones antiguas usan el driver WinRing0, que Microsoft Defender marca como
  vulnerable. Usa una versión actual.
- `tools\` **no entra en el ZIP de ARSNET**: cada técnico copia sus herramientas.

## 9. Equipos, historial y gráficas

La pantalla **Equipos** lista todos los equipos atendidos con este toolkit: modelo, cliente, número de sesiones,
última visita, espacio libre, Reliability Index y **problemas repetidos**. Al hacer clic en un equipo se abre su
ficha:

- **Gráficas de evolución** por snapshot (B = Before, A = After): Reliability Index, % libre del disco del sistema,
  programas al inicio, RAM en uso y errores de eventos por sesión. Las líneas discontinuas marcan los umbrales;
  al pasar el ratón por un punto se ve la sesión y el valor.
- **Problemas repetidos:** el mismo hallazgo FAIL o WARNING en dos o más sesiones (por ejemplo, la misma advertencia
  de disco en cada visita). Apuntan a una causa de fondo.
- Lista de sesiones con detalle, reporte y exportación.

### Exportar e importar

Para pasar el historial a otro USB u otro técnico:

1. **Exportar:** desde la ficha del equipo (todas sus sesiones) o desde una sesión. Se crea un ZIP en
   `data\exports\` con un manifiesto SHA256 de cada archivo.
2. Copia el ZIP en la carpeta `data\imports\` del otro toolkit.
3. En **Equipos → Importar…** aparece la lista con su validación. **Importar** pide confirmación.

Al importar, ARSNET verifica el SHA256 de cada archivo, rechaza rutas peligrosas (`..`, rutas absolutas, nombres
reservados de Windows), ZIP con demasiados archivos (más de 5000), archivos de más de 200 MB, más de 1 GB en total o
compresión anómala (*ZIP bomb*), y valida cada `session.json`. **Solo añade sesiones nuevas: nunca sobrescribe una
sesión que ya existe.** El ZIP importado se mueve a `data\imports\importados\`.

> El ZIP contiene datos del cliente y de su equipo. Trátalo como los reportes (ver *Datos y privacidad*).

## 10. Recomendaciones y perfiles guiados

**Recomendaciones** (Dashboard) reúne lo que conviene revisar en el equipo, ordenado por gravedad
(FAIL → WARNING → INFO → NOT_TESTED → PASS). Cada recomendación muestra la **evidencia** y el **umbral** aplicado,
el consejo y un enlace a la pantalla donde se resuelve. Son reglas fijas y visibles:

| Regla | Umbral |
|---|---|
| Espacio libre del disco del sistema | FAIL < 10 % o < 10 GB · WARNING < 15 % o < 20 GB |
| Reliability Index | FAIL < 4 · WARNING < 7 |
| Reinicio pendiente | WARNING si Windows Update o CBS lo piden |
| Tiempo sin reiniciar | WARNING ≥ 7 días (con Fast Startup, apagar no reinicia) |
| Antivirus | FAIL sin antivirus activo · WARNING con definiciones desactualizadas |
| Windows Firewall | WARNING si algún perfil está desactivado |
| Programas al inicio | WARNING > 20 |
| RAM en uso | INFO ≥ 90 % (lectura puntual) |
| Diagnósticos | Un aviso por módulo con FAIL o WARNING en su último análisis |
| Safe Cleanup | WARNING ≥ 5 GB recuperables · INFO ≥ 1 GB |
| Problemas repetidos | Mismo hallazgo FAIL/WARNING en 2 o más sesiones del equipo |

Usan el último snapshot y los últimos diagnósticos de esta ejecución de ARSNET (o de la sesión abierta).

**Perfiles guiados.** Cada perfil de sesión es un flujo de pasos que la tarjeta *Guía del perfil* sigue en orden:

| Perfil | Pasos |
|---|---|
| Quick Check | Before → Security Center, Windows Update y eventos → Quick Verification → After → Final Verification → reporte |
| Basic Maintenance | Lo de Quick Check + Programas al inicio, análisis de Safe Cleanup, limpieza *(opcional)* y Maintenance Center |
| Full Maintenance | Los 9 diagnósticos principales, Safe Cleanup (limpieza opcional), pre-check, Restore Point, DISM CheckHealth, SFC, todas las checklists (con Physical Cleaning) |
| Advanced Troubleshooting | Eventos, BSOD, hardware, red, inicio, PC lento y temperaturas *(opcional)*; pre-check y reparaciones *(opcionales: Restore Point, DISM ScanHealth/RestoreHealth, SFC)* |
| Preventive Maintenance | Seguridad, Windows Update, hardware, batería e inicio; Safe Cleanup (limpieza opcional), Restore Point *(opcional)* y Physical Cleaning |

Los pasos opcionales no cuentan para completar el perfil. **Solo las lecturas se encadenan**; lo que modifica
Windows (limpieza, reparaciones) se lanza paso a paso desde su pantalla, con su confirmación.

---

## 11. Reporte

El botón **Generar reporte** crea dos archivos en la carpeta de la sesión:

- `ARSNET_<equipo>_<fecha>.html`: autocontenido (estilos y logo incrustados), pensado para imprimir en A4.
- `ARSNET_<equipo>_<fecha>.pdf`: lo genera **Microsoft Edge en modo headless**, con un perfil temporal que se borra
  al terminar. Si Edge no está disponible o falla, abre el HTML y usa **Imprimir → Guardar como PDF**.

Incluye:
- empresa, equipo, cliente, técnico y autorización
- Before/After con notas de comparabilidad
- diagnósticos ejecutados en la sesión, con sus fallos y avisos
- pasos de reparación (los no ejecutados figuran como "No ejecutado") y acciones
- limpieza con Safe Cleanup: espacio liberado y elementos omitidos por categoría
- checklists separadas por estado, pendientes, observaciones y firmas

Los datos de la empresa se toman de `config.json` (`company`). Puedes regenerar el reporte desde el Historial.

---

## 12. Seguridad (resumen)

- Servidor ligado **solo a 127.0.0.1**: no es accesible desde la red, ni siquiera con el Firewall desactivado.
- **Token aleatorio por ejecución**. Se rechazan peticiones de otros sitios web (validación de Host, Origin y
  Sec-Fetch-Site, y bloqueo de DNS rebinding).
- **Lista fija de acciones**. No existe ningún modo de ejecutar comandos arbitrarios desde el navegador.
- Los parámetros se validan con patrones estrictos, el cuerpo de cada petición tiene un límite de 64 KB y hay
  cabeceras CSP y anti-framing.
- **Nunca:** limpia el registro, desactiva Defender, Firewall o Windows Update, borra archivos del cliente
  (Descargas, Escritorio, Documentos) ni envía datos fuera del equipo.
- **Manifiesto SHA256:** al arrancar se verifica que los archivos del toolkit no hayan sido alterados.
- **Herramientas externas:** solo se abren con firma válida del editor esperado o con un SHA256 que aprobaste; si el
  archivo cambia, se bloquea.
- **Importar historial:** se verifica el SHA256 de cada archivo y se rechazan rutas peligrosas, extensiones no
  permitidas y *ZIP bombs*. Nunca se sobrescribe una sesión existente.

Detalle completo en [SECURITY.md](SECURITY.md).

---

## 13. Datos y privacidad

Todo se guarda en la carpeta **`data\`** junto al toolkit:

```text
data\
├── equipos\  <ID equipo>\equipo.json            ficha del equipo (nombre, serial de BIOS, modelo, cliente, visitas)
│             <ID equipo>\<ID sesión>\session.json   sesión: Before/After, checklists, acciones, notas
│             <ID equipo>\<ID sesión>\ARSNET_*.html / .pdf   reportes
├── current-session.json                          sesión abierta (para reanudarla tras reiniciar)
├── tools-trusted.json                            SHA256 aprobados de las herramientas externas
├── exports\  ARSNET_<equipo>_*.zip               historiales exportados
├── imports\  *.zip  (importados\)                ZIP para importar; los ya importados pasan a importados\
├── audit\    audit-AAAA-MM.jsonl                 registro de auditoría (una línea JSON por evento)
├── jobs\     <id>\                               job.json (resultado), output.txt (salida original), sfc-details.txt,
│                                                 cleanup-log.csv (Safe Cleanup)
└── logs\     arsnet.log                          log técnico (rota a los 2 MB)
```

- Si la carpeta del toolkit es de solo lectura, ARSNET usa `%LOCALAPPDATA%\ARSNET\data` y lo avisa.
- En la copia instalada, `data\` está en `%LOCALAPPDATA%\ARSNET\data`, junto con `install.json` (versión, fecha y
  accesos directos creados, que usa el desinstalador). *Ayuda → Este equipo → Modo* indica si ARSNET está instalado o
  es portable.
- Para empezar de cero, cierra ARSNET y borra la carpeta `data\`. **Se pierde el historial.**
- ARSNET guarda el nombre del equipo, el usuario de Windows y el serial de BIOS para identificar el equipo.
  No guarda contraseñas ni credenciales.

> **Datos de clientes en el USB.** Las sesiones y los reportes contienen el nombre y el contacto del cliente (si los
> escribes) y datos de sus equipos. Si el USB se pierde, esos datos quedan expuestos:
> - cifra el USB (por ejemplo, **BitLocker To Go**);
> - guarda solo los datos de contacto necesarios;
> - entrega el reporte al cliente y borra las carpetas de `data\equipos\` que ya no necesites.

---

## 14. Opciones de arranque

Se pasan al `.bat` o a `arsnet.ps1`:

| Opción | Uso |
|---|---|
| `-SelfTest` | Diagnostica el entorno sin iniciar el servidor |
| `-Port 8790` | Puerto preferido (si está ocupado se usa el siguiente libre hasta +10) |
| `-NoBrowser` | No abre el navegador automáticamente |
| `-Elevate` | Se relanza como administrador (lo usa `START-ARSNET-ADMIN.bat`) |
| `-DataDir "D:\ARSNET-datos"` | Carpeta de datos alternativa |

Ejemplo:

```powershell
.\START-ARSNET.bat -Port 8790 -NoBrowser
```

### config.json

| Clave | Por defecto | Descripción |
|---|---|---|
| `port` / `portRangeEnd` | 8765 / 8775 | Rango de puertos locales |
| `openBrowser` | `true` | Abrir el navegador al iniciar |
| `readOnlyMode` | `false` | Bloquea todas las acciones que modifican Windows (para equipos sin autorización de reparar) |
| `maxParallelReads` | 4 | Diagnósticos de lectura simultáneos |
| `technicianDefault` | `""` | Técnico propuesto al abrir una sesión (el navegador también recuerda el último) |
| `company` | ARSNET | Nombre, eslogan, teléfono, email, web y dirección que aparecen en los reportes |

---

## 15. Solución de problemas

> **Primer paso siempre:** ejecuta el autodiagnóstico. Indica qué falla y cómo corregirlo.

```powershell
.\START-ARSNET.bat -SelfTest
```

### 15.1 "Windows protegió su PC" (SmartScreen) al abrir el .bat
El ZIP se descargó de Internet. Haz clic en **Más información → Ejecutar de todas formas**, o quita la marca de
descarga a toda la carpeta (cambia la ruta por la tuya):

```powershell
Get-ChildItem -Path "D:\ARSNET PC Maintenance Toolkit" -Recurse | Unblock-File
```

### 15.2 La ventana se abre y se cierra enseguida
Abre PowerShell en la carpeta del toolkit (en el Explorador: Archivo → Abrir Windows PowerShell) y ejecútalo
a mano para ver el error:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\arsnet.ps1"
```

### 15.3 "La ejecución de scripts está deshabilitada en este sistema"
El `.bat` ya usa `-ExecutionPolicy Bypass` solo para ese proceso y no cambia la configuración del equipo.
Si aun así falla, una directiva de grupo (GPO) impone la política. Compruébalo:

```powershell
Get-ExecutionPolicy -List
```

Si **MachinePolicy** o **UserPolicy** valen `AllSigned` o `Restricted`, la política la fija TI y no se puede
saltar. Pide autorización al administrador del dominio.

### 15.4 "Constrained Language Mode" / ARSNET dice que no puede ejecutarse
El equipo aplica AppLocker o WDAC. Verifícalo:

```powershell
$ExecutionContext.SessionState.LanguageMode
```

Si no devuelve `FullLanguage`, ARSNET no puede funcionar en ese equipo sin autorización de TI.

### 15.5 Versión de PowerShell
```powershell
$PSVersionTable.PSVersion
```
Debe ser **5.1**. Si abriste PowerShell 7 (`pwsh`), usa el `.bat`, que siempre ejecuta Windows PowerShell 5.1.

### 15.6 El puerto 8765 está ocupado
ARSNET prueba automáticamente del 8765 al 8775. Para ver qué programa ocupa el puerto:

```powershell
Get-NetTCPConnection -LocalPort 8765 -State Listen | Select-Object LocalAddress, OwningProcess
Get-Process -Id <PID>
```

O inicia en otro puerto:

```powershell
.\START-ARSNET.bat -Port 8790
```

### 15.7 No se abre el navegador
Mira en la ventana de consola la línea **Interfaz:** y abre esa dirección a mano:

```powershell
Start-Process "http://127.0.0.1:8765"
```

### 15.8 La página dice "Sin conexión con ARSNET"
Se cerró la ventana de consola (el servidor). Vuelve a ejecutar `START-ARSNET.bat`.
Si ARSNET se reinició, la página se recarga sola para obtener el nuevo token. Si no lo hace, pulsa `F5`.

### 15.9 Las reparaciones muestran `REQUIRES_ADMIN`
Usa `START-ARSNET-ADMIN.bat` o el botón **Reiniciar como administrador**. Para comprobar si la consola está elevada:

```powershell
([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrators')
```

Si el aviso de UAC pide usuario y contraseña, la cuenta actual es estándar: introduce las credenciales de un
administrador del equipo (las escribe el técnico o el cliente; ARSNET no las guarda).

### 15.10 El antivirus bloqueó o puso en cuarentena un archivo
Los scripts de mantenimiento a veces generan falsos positivos. **No desactives el antivirus.**
Restaura el archivo desde la cuarentena y, si confías en el origen del ZIP, añade una **exclusión solo para la
carpeta de ARSNET**. Después comprueba la integridad: la consola muestra el estado del manifiesto SHA256 al iniciar.
Algunos antivirus (por ejemplo, el IPS de Norton) también inspeccionan el tráfico local y pueden cortar
peticiones con patrones sospechosos. Es normal y no afecta al uso habitual.

### 15.11 El snapshot o los diagnósticos devuelven `ERROR` (WMI/CIM)
Comprueba el repositorio WMI (lectura):

```powershell
winmgmt /verifyrepository
```

Si informa que es inconsistente, como administrador y con un Restore Point previo:

```powershell
winmgmt /salvagerepository
```

### 15.12 Ejecutaste el .bat desde dentro del ZIP
El launcher lo detecta y lo avisa. Extrae el ZIP completo (§2) y ejecuta desde la carpeta extraída.

### 15.13 La carpeta es de solo lectura (CD, USB protegido, red)
ARSNET guarda los datos en `%LOCALAPPDATA%\ARSNET\data` y lo indica en un aviso. Para mantener el historial
junto al toolkit, cópialo a una ubicación con escritura.

### 15.14 La sesión bloquea una acción: "no tiene registrada la autorización del cliente"
Ve a **Sesión → Registrar autorización** cuando el cliente lo apruebe. Las acciones de solo lectura y las
herramientas de Windows siguen disponibles sin autorización.

### 15.15 No se crea el Restore Point
- **"Ya existe uno de las últimas 24 h"**: Windows solo crea un punto al día. Usa el existente; ARSNET no cambia
  esa frecuencia.
- **System Protection desactivado**: actívalo (con autorización del cliente) en System Protection
  (`SystemPropertiesProtection`) → Configure → Turn on system protection.
- **Desactivado por directiva (GPO)**: lo decide TI; no se puede crear.

### 15.16 DISM falla con 0x800f081f o 0x800f0906
Windows no obtuvo los archivos de reparación. Comprueba Internet y que Windows Update funcione. En equipos con
WSUS o sin Internet, usa una ISO **de la misma versión, edición y build** como origen (paso manual):

```powershell
DISM /Online /Cleanup-Image /RestoreHealth /Source:WIM:X:\sources\install.wim:1 /LimitAccess
```

Para ver el índice de la edición: `DISM /Get-WimInfo /WimFile:X:\sources\install.wim`.

### 15.17 SFC dice `NOT_INTERPRETED` o CBS.log no está disponible
Revisa la salida original y el archivo `sfc-details.txt` en *Ver detalle*. Para extraer las líneas `[SR]` a mano:

```powershell
findstr /c:"[SR]" "$env:windir\Logs\CBS\CBS.log" > "$env:USERPROFILE\Desktop\sfcdetails.txt"
```

### 15.18 No se genera el PDF del reporte
Abre el reporte HTML (**Abrir HTML**) y usa **Imprimir → Guardar como PDF** o **Microsoft Print to PDF**.
Comprueba que Edge esté instalado:

```powershell
Test-Path "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
```

### 15.19 Un diagnóstico tarda o devuelve `TIMEOUT`
Event Log Analyzer con 30 días, Hardware (primera lectura de discos) y Programas al inicio (comprobación de firmas)
pueden tardar más en equipos lentos o con un antivirus que inspecciona cada archivo. Repite con 7 días o deja que
termine. Para comprobar el registro de eventos a mano:

```powershell
Get-WinEvent -LogName System -MaxEvents 5
```

### 15.20 La prueba de red falla pero el navegador sí navega
Suele deberse a un proxy, una VPN o un antivirus con inspección HTTPS. Comprueba el proxy de WinHTTP y la conexión:

```powershell
netsh winhttp show proxy
```

```powershell
Test-NetConnection www.microsoft.com -Port 443
```

### 15.21 Security Center devuelve `NOT_AVAILABLE`
Windows Security Center no existe en Windows Server y puede no responder si el servicio está detenido:

```powershell
Get-Service wscsvc, SecurityHealthService
```

### 15.22 Safe Cleanup liberó menos de lo que calculó el análisis
Es normal. Entre el análisis y la limpieza, los programas abiertos siguen usando archivos (**en uso**) y otros pasan a
tener menos de 24 h. El resultado detalla por categoría lo borrado y lo omitido, y `cleanup-log.csv` (en *Actividad →
el job → archivos*) indica el motivo de cada archivo. Para liberar más: cierra los programas del cliente (sobre todo
navegadores e instaladores), reinicia y vuelve a analizar. *Temporales de Windows* y *Delivery Optimization* requieren
ARSNET como administrador.

### 15.23 Una herramienta externa no se abre
- **NO ESTÁ:** el ejecutable no está en una de las rutas de `tools\LEEME-tools.md` (por ejemplo
  `tools\Autoruns64.exe` o `tools\CrystalDiskInfo\DiskInfo64.exe`). Pulsa **Volver a comprobar** tras copiarlo.
- **SIN APROBAR / CAMBIADO:** compara el SHA256 con el que publica el fabricante (o con el del archivo que descargaste
  tú) antes de aprobarlo:

```powershell
Get-FileHash ".\tools\Autoruns64.exe" -Algorithm SHA256
```

```powershell
Get-AuthenticodeSignature ".\tools\Autoruns64.exe" | Format-List Status, StatusMessage, SignerCertificate
```

- Si Windows muestra el aviso de SmartScreen al abrirla, el archivo conserva la marca de "descargado de Internet".
  Una vez verificado, puedes quitarla:

```powershell
Unblock-File ".\tools\Autoruns64.exe"
```

### 15.24 Temperaturas devuelve `NOT_AVAILABLE`
Windows no expone las temperaturas de CPU y GPU. Copia LibreHardwareMonitor en `tools\LibreHardwareMonitor\`,
**ábrelo desde Herramientas externas con ARSNET como administrador** (necesita leer los sensores), déjalo abierto y
repite la lectura. Para comprobar que publica sus datos:

```powershell
Get-CimInstance -Namespace root/LibreHardwareMonitor -ClassName Sensor | Where-Object SensorType -eq 'Temperature' | Select-Object -First 5 Name, Value
```

Si no responde, usa HWiNFO o el software del fabricante y anota las temperaturas en la checklist.

### 15.25 El antivirus marca LibreHardwareMonitor
Las versiones antiguas usan el driver **WinRing0**, que Microsoft Defender detecta como vulnerable. Descarga la
versión actual desde su página oficial. **No desactives el antivirus ni añadas exclusiones para esa versión antigua.**

### 15.26 La importación rechaza el ZIP
El mensaje indica el motivo. Los más habituales:
- *SHA256 no coincide*: el archivo se dañó al copiarlo. Cópialo otra vez desde el toolkit de origen.
- *Falta el manifiesto*: el ZIP no lo creó ARSNET o se volvió a comprimir. Importa el ZIP original, sin modificarlo.
- *Ruta no permitida* o *extensión no permitida*: el ZIP contiene archivos que no son de ARSNET. No lo importes.

Las sesiones que ya existen se omiten: no es un error.

### 15.27 Registros para soporte
```powershell
Get-Content ".\data\logs\arsnet.log" -Tail 50
Get-ChildItem ".\data\audit"
```

### 15.28 El instalador no instala
El instalador explica el motivo y termina con un código:

| Código | Motivo | Qué hacer |
|---|---|---|
| 1 | Cancelaste en la confirmación | Nada: no se copió ni se borró nada |
| 2 | Carpeta de destino no válida: raíz de una unidad, carpeta de Windows, carpeta de red, la propia carpeta del paquete o una carpeta con otros archivos | Usa la carpeta por defecto o una vacía, por ejemplo `-Destination "D:\ARSNET"` |
| 3 | Paquete sin `MANIFEST.json`, alterado o ejecutado desde dentro del ZIP | Extrae otra vez el ZIP original y comprueba su SHA256 |
| 4 | ARSNET está abierto desde esa carpeta | Ciérralo (*Ayuda → Cerrar ARSNET* o `Ctrl+C` en su consola) y repite |
| 5 | Error al copiar, verificar o borrar | Lee el mensaje. En `Program Files` hace falta administrador: usa la carpeta por defecto |
| 6 | Desinstalar en una carpeta sin `install.json` | Es una copia portable: bórrala a mano si ya no la quieres |
| 7 | PowerShell no es 5.1 o está en Constrained Language Mode | Igual que en 15.4 y 15.5 |

### 15.29 El acceso directo no abre ARSNET
- Si moviste o borraste la carpeta instalada, vuelve a ejecutar `INSTALAR-ARSNET.bat`: rehace los accesos directos.
- Comprueba la copia instalada con el autodiagnóstico:

```powershell
& "$env:LOCALAPPDATA\ARSNET\START-ARSNET.bat" -SelfTest
```

---

## 16. Estructura

```text
ARSNET_PC_Maintenance_Toolkit\
├── START-ARSNET.bat          Inicio normal
├── START-ARSNET-ADMIN.bat    Inicio como administrador (UAC)
├── INSTALAR-ARSNET.bat       Instalación opcional en este PC (sin administrador)
├── Install-ARSNET.ps1        Instalador, actualizador y desinstalador
├── arsnet.ps1                Servidor local y comprobaciones de arranque
├── config.json               Configuración editable
├── VERSION / MANIFEST.json   Versión y hashes SHA256 del paquete
├── GUIA-DE-USO.md            Guía para personas sin conocimientos técnicos
├── README.md / CHANGELOG.md  Manual técnico y cambios por versión
├── SECURITY.md / TESTING.md  Diseño de seguridad y matriz de pruebas
├── install.json              Solo en la copia instalada: versión, fecha y accesos directos creados
├── lib\                      Servidor HTTP, seguridad, acciones (allowlist), jobs, auditoría, métricas,
│                             sesiones, intérpretes de DISM/SFC/CHKDSK, reporte, historial (exportar/importar),
│                             herramientas externas y recomendaciones
├── actions\                  Worker y diagnósticos (Diag.System, Repair, Report, Events, Security, Update,
│                             Network, Hardware, Software, Performance, Cleanup)
├── static\                   Interfaz (HTML/CSS/JS sin librerías externas)
├── tools\                    Opcional: herramientas de terceros que copies tú (tools.json, LEEME-tools.md)
└── data\                     Se crea al usar: equipos y sesiones, auditoría, jobs, logs, exportaciones
```

---

## 17. Limitaciones conocidas

- **Probado en Windows 11 Pro (inglés), sin elevar y como administrador.** Falta probarlo en **Windows 10** y en un
  **Windows en español**. Los intérpretes de DISM, SFC y CHKDSK ya se validaron con salidas reales en inglés y en
  español. La matriz completa está en `TESTING.md`.
- La comparación Before/After es tan buena como las condiciones de la medición: toma el After con las mismas
  aplicaciones abiertas y, si puedes, después de reiniciar.
- Las temperaturas de CPU y GPU solo están disponibles con LibreHardwareMonitor (u OpenHardwareMonitor) abierto desde
  `tools\`: Windows no las expone sin un driver. Son lecturas puntuales.
- Las gráficas del equipo comparan snapshots tomados en condiciones distintas (aplicaciones abiertas, uptime): sirven
  para ver tendencias entre visitas, no para medir el efecto exacto de una reparación.
- Sin administrador, el estado de BitLocker viene de una propiedad de Explorer que Microsoft no documenta: se muestra
  como orientativo. Como administrador se usa `Get-BitLockerVolume`.
- La tabla de ciclo de vida de Windows es de ARSNET: las builds nuevas o de Insider aparecen como "no está en la
  tabla" (INFO). Verifica el soporte en learn.microsoft.com/lifecycle.
- La interpretación de pantallas azules es orientativa. Para conocer la causa, analiza el minidump con WinDbg o BlueScreenView.
- El estado del antivirus de terceros se lee de Windows Security Center. Algunos productos lo reportan de forma
  imprecisa; confirma en el propio antivirus.
- El Reliability Index depende del servicio de Reliability Analysis de Windows.
- Se debe probar en cada tipo de equipo. Los datos dependen del hardware, los drivers y la edición de Windows.
- Los scripts no llevan firma de código (Authenticode). Por eso SmartScreen o el antivirus pueden avisar la primera vez
  (ver 15.1 y 15.10). Firmarlos requiere un certificado de firma de código.

## 18. Roadmap

| Fase | Versión | Contenido |
|---|---|---|
| 1 | 1.1.0-beta | Plataforma segura, Dashboard, herramientas, actividad y auditoría ✔ |
| 2 | 1.1.0 | Sesiones de mantenimiento, Before/After, checklists, Repair Center (DISM/SFC/CHKDSK/Restore Point), reporte HTML + PDF ✔ |
| 3 | 1.5.0 | Event Log Analyzer, BSOD, Security Center, Windows Update, red en cadena, hardware, batería, Startup, software, PC lento, Registry Maintenance ✔ |
| 4 | 2.0.0-beta | Equipos con historial y gráficas, problemas repetidos, Safe Cleanup, herramientas externas verificadas, temperaturas, recomendaciones, perfiles guiados, exportar/importar ✔ |
| 4 | 2.0.0-beta.2 | Tema Grafito · Magenta ✔ |
| 5 | 2.0.0 | Instalador opcional (sin administrador, con actualización y desinstalación que conserva los datos), build reproducible, matriz de pruebas y documentación final ✔ |

**Próximos pasos posibles:** probar en Windows 10 y en Windows en español (`TESTING.md`) y firmar los scripts con un
certificado de firma de código.
