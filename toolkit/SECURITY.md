# Seguridad de ARSNET PC Maintenance Toolkit

ARSNET ejecuta herramientas que pueden modificar Windows. Su diseño parte de una premisa: **nada debe poder
ejecutarse sin que el técnico lo pida, lo entienda y quede registrado**.

## Superficie de red
- El servidor usa `TcpListener` ligado a `127.0.0.1` y **no** usa http.sys, así que el puerto no existe para la red.
- Puertos 8765–8775 (configurables).
- No hay cabeceras CORS: otros orígenes no pueden leer las respuestas.

## Autenticación de la interfaz
- Al iniciar se genera un **token aleatorio de 256 bits** (RNGCryptoServiceProvider), que solo se inyecta en la
  página servida a `127.0.0.1`.
- Toda llamada a `/api/*` exige la cabecera `X-ARSNET-Token`. La comparación es de tiempo constante.
- Se valida `Host` (`127.0.0.1:<puerto>` o `localhost:<puerto>`): bloquea DNS rebinding.
- Se valida `Origin` y `Sec-Fetch-Site`: bloquea peticiones iniciadas desde otros sitios web.
- Los `POST` exigen `Content-Type: application/json`, lo que fuerza un preflight CORS que nunca se aprueba.

## Ejecución
- **Allowlist** en `lib\Actions.ps1`. Cada acción declara:
  - `mode`: R (lectura), M (modifica) u O (abre una herramienta)
  - `requiresAdmin`, `timeoutSec`, `exclusive` y `confirm`
  - un esquema de parámetros con un patrón regex obligatorio
- Los ejecutables se resuelven siempre en `System32` (o `Sysnative` desde 32 bits). Los argumentos son fijos y
  solo se sustituyen marcadores con valores ya validados.
- El servidor **exige `confirm: true` (booleano)** para las acciones M y las que lo declaran, aunque la UI ya lo pida.
- Sin elevación, las acciones de administrador devuelven `REQUIRES_ADMIN` sin ejecutarse.
- Si hay una sesión abierta **sin autorización del cliente**, el servidor rechaza las acciones M (409
  `session-authorization`) y lo audita. La autorización exige `confirm: true` y queda en la auditoría y en el reporte.
- Solo puede haber una acción exclusiva (M o análisis pesado) a la vez, y como máximo N lecturas en paralelo.
- Cada job corre en un proceso hijo, con timeout y cancelación (`taskkill /T`).
- El worker solo carga una lista explícita de módulos `Diag.*.ps1` y valida el nombre del handler.
- Los diagnósticos de la Fase 3 son de solo lectura. Las únicas acciones que cambian algo (actualizar firmas de
  Defender, Defender Quick Scan y renovar la IP) son M, requieren administrador y confirmación, y la interfaz solo las
  ofrece cuando el diagnóstico las justifica. Los parámetros (días, síntoma) solo admiten valores de una lista.
- Los diagnósticos no cierran procesos, no deshabilitan programas al inicio, no desinstalan software ni cambian
  servicios: muestran la evidencia y la decisión es del técnico.

## Conexiones salientes
Solo la **prueba de red en cadena**, y únicamente cuando el técnico la lanza. No envía datos del equipo:
- ping (ICMP) a la puerta de enlace, a `1.1.1.1` y a `8.8.8.8`; si el ping está bloqueado, conexión TCP 443 a `1.1.1.1`
- resolución DNS de `www.microsoft.com`
- `GET http://www.msftconnecttest.com/connecttest.txt` (la prueba de conectividad que usa Windows)
- `HEAD https://www.microsoft.com/` con el User-Agent `ARSNET-ConnectivityTest`

Las actualizaciones de firmas de Defender las descarga el propio Defender desde sus orígenes configurados.

## Integridad
- `MANIFEST.json` contiene el SHA256 de cada archivo del paquete. Al arrancar se verifican los cambios, los
  faltantes y los scripts añadidos, y se avisa en la consola y en la interfaz.
- El ZIP se publica con su SHA256 en `SHA256SUMS.txt`. El build es reproducible: el mismo código fuente produce el
  mismo ZIP byte a byte (orden fijo de archivos y fecha fija tomada del CHANGELOG). El script de build lo comprueba
  compilando dos veces.
- Se quita la Mark of the Web solo a los archivos de ARSNET (raíz, `lib`, `actions`, `static`). Nunca a `tools\` ni a
  `data\`: los programas de terceros conservan la marca y los avisos de Windows.

## Instalador (opcional)
- `Install-ARSNET.ps1` **no pide administrador**. Escribe solo en la carpeta del usuario (`%LOCALAPPDATA%\ARSNET` por
  defecto), en sus accesos directos (Escritorio y menú Inicio) y en una clave de `HKCU\...\CurrentVersion\Uninstall`.
- Antes de copiar, verifica el paquete con `MANIFEST.json`. Si falta el manifiesto, si algún archivo cambió o falta,
  si hay scripts añadidos o si se ejecuta desde dentro del ZIP, no instala nada.
- Después de copiar, verifica la copia. Si no coincide, no crea los accesos directos.
- Rechaza como destino la raíz de una unidad, la carpeta de Windows, las carpetas de red, la propia carpeta del paquete
  y cualquier carpeta con archivos que no sean de ARSNET.
- No actualiza ni desinstala mientras ARSNET está abierto desde esa carpeta.
- Al actualizar, solo borra los archivos que el manifiesto anterior incluía y el nuevo no. Las rutas se validan:
  relativas, sin `..` y fuera de `data\`.
- Al desinstalar, solo borra:
  - los archivos del manifiesto, más `MANIFEST.json` e `install.json`;
  - los accesos directos anotados en `install.json` que apuntan a la carpeta instalada;
  - su propia clave de Aplicaciones.
  Una carpeta sin `install.json` no se toca. `data\`, `config.json` y las herramientas de terceros se conservan salvo
  `-RemoveData`, que pide escribir **BORRAR**.
- Quita la Mark of the Web solo a los archivos del paquete. Las herramientas de terceros que copia de `tools\` la
  conservan.
- La instalación, la actualización y la desinstalación quedan en la auditoría (`data\audit`).

## Safe Cleanup
- Solo borra en **6 categorías fijas** (temporales del usuario y de Windows, Papelera, caché de Delivery Optimization,
  informes de errores WER y caché de miniaturas). Las categorías se validan con una lista cerrada; no existe un
  parámetro de ruta.
- Solo archivos con **más de 24 h** (creación y modificación). Delivery Optimization se vacía únicamente con el cmdlet
  oficial `Delete-DeliveryOptimizationCache`.
- No sigue *junctions* ni enlaces simbólicos, omite archivos en uso y de solo lectura, nunca toca `data\` de ARSNET y
  respeta los archivos que el técnico excluye (por clave, no por ruta).
- Descargas, Escritorio, Documentos, la caché de Windows Update y `Windows.old` son **solo informativos**.
- Es una acción que modifica Windows: confirmación obligatoria en el servidor, autorización del cliente si hay sesión,
  bloqueada en `readOnlyMode`. Cada archivo queda en `cleanup-log.csv`; la auditoría guarda el resumen por categoría.

## Herramientas externas (`tools\`)
- Solo se abren las herramientas del catálogo `tools\tools.json`, por id. Las rutas del catálogo deben quedar dentro
  de `tools\` y ser `.exe`; el navegador nunca envía una ruta.
- Justo antes de abrir se recalculan el **SHA256** y la **firma Authenticode** (sin caché):
  - firma válida del editor esperado → se abre;
  - sin firma válida → se abre solo si el técnico aprobó ese SHA256 exacto (`data\tools-trusted.json`);
  - el archivo cambió tras aprobarlo, la firma no coincide con el contenido o es de otro editor → bloqueado.
- La aprobación pide confirmación expresa del SHA256 y queda en la auditoría, igual que las revocaciones, las
  aperturas y los bloqueos.
- ARSNET no descarga herramientas: el técnico las copia desde la web oficial. `tools\` no se incluye en el ZIP de ARSNET.

## Exportar e importar historial
- Exportar crea un ZIP en `data\exports\` con `arsnet-export.json`: equipo, sesiones y SHA256 de cada archivo. Solo
  incluye archivos de sesión con extensiones de datos (`.json`, `.html`, `.pdf`, `.txt`, `.csv`, `.xml`, `.reg`,
  `.log`); nunca ejecutables ni scripts.
- Importar solo lee ZIP de `data\imports\` (por nombre, sin rutas) y antes de escribir nada comprueba:
  - manifiesto válido y SHA256 de cada archivo;
  - rutas relativas sin `..`, sin unidades ni rutas absolutas, sin nombres reservados de Windows (`CON`, `NUL`, `COM1`…)
    ni segmentos terminados en punto o espacio;
  - extensiones permitidas, mismo equipo en todas las entradas, sesiones declaradas en el manifiesto y `session.json`
    coherente;
  - límites contra *ZIP bombs*: 5000 entradas, 200 MB por archivo, 1 GB en total y ratio de compresión.
- Se extrae primero a una carpeta temporal y solo se copian **sesiones nuevas**: nunca se sobrescribe una sesión
  existente. Los rechazos quedan en la auditoría.
- `/files/` sirve `.zip` únicamente desde `data\exports\`.

## Interfaz
- CSP `default-src 'self'`, sin scripts inline, `X-Frame-Options: DENY`, `nosniff`, `no-referrer` y `no-store`.
- Todo dato del sistema se inserta con `textContent`, nunca como HTML.

## Sesiones y reportes
- Los identificadores de equipo y de sesión se validan con patrones estrictos (sin rutas) antes de tocar el disco.
- Los campos de texto libre (motivo, cliente, notas) se limpian de caracteres de control y tienen longitud máxima.
  Solo se pueden editar los campos permitidos.
- El reporte HTML codifica todos los datos con `HtmlEncode`, no contiene scripts y se sirve con
  `default-src 'none'`. El PDF lo genera Edge con un perfil temporal propio que se elimina al terminar.
- `/files/` solo sirve archivos generados por ARSNET dentro de `data\` (`equipos`, `jobs`, `reports`, `exports`) y con
  extensiones permitidas.
- Los datos de clientes se quedan en `data\` del toolkit. Recomendación: cifrar el USB (BitLocker To Go).

## Auditoría
- `data\audit\audit-AAAA-MM.jsonl` es append-only. Registra el arranque y el cierre, cada acción (inicio, fin, exit code,
  duración, resultado), las aperturas de herramientas, los bloqueos y las peticiones rechazadas.

## Lo que ARSNET nunca hace
- Limpiar el registro, ni automáticamente ni a petición. *Registry Maintenance* es una guía para cambios manuales,
  investigados y con copia (`.reg`) previa.
- Desactivar Microsoft Defender, Firewall, Windows Update ni servicios de seguridad.
- Borrar archivos del cliente (Descargas, Escritorio, Documentos) ni "optimizar" la RAM o el sistema.
- Abrir un programa de terceros sin firma válida ni SHA256 aprobado.
- Ejecutar texto arbitrario recibido por la API.
- Enviar datos a servicios externos. Las únicas conexiones salientes son las pruebas de red que el técnico lanza.
- Guardar contraseñas o credenciales.
- Marcar como exitoso algo que no se ejecutó o cuya salida no se pudo interpretar.

## Reportar un problema
Anota la versión (`VERSION`), el mensaje de la consola y las últimas líneas de `data\logs\arsnet.log`.
