# Guía de uso de ARSNET PC Maintenance Toolkit

**Para personas sin conocimientos técnicos.** Versión 2.0.1.

Esta guía explica qué hace ARSNET, cómo abrirlo y cómo usar cada pantalla, con palabras sencillas. Las palabras
técnicas aparecen en inglés porque así las muestra Windows; al final tienes un **diccionario** con su significado.

La tienes en la carpeta de ARSNET (`GUIA-DE-USO.md`) y, si lo instalaste, en *menú Inicio → ARSNET → Guía de uso*.
El `README.md` de la misma carpeta es el manual técnico completo.

---

## Contenido

1. [Qué es ARSNET](#1-qué-es-arsnet)
2. [Lo que necesitas](#2-lo-que-necesitas)
3. [Primeros pasos](#3-primeros-pasos)
4. [Cómo está organizada la pantalla](#4-cómo-está-organizada-la-pantalla)
5. [Un mantenimiento completo, paso a paso](#5-un-mantenimiento-completo-paso-a-paso)
6. [Las pantallas, una por una](#6-las-pantallas-una-por-una)
7. [El reporte para el cliente](#7-el-reporte-para-el-cliente)
8. [Instalar ARSNET en tu propio PC (opcional)](#8-instalar-arsnet-en-tu-propio-pc-opcional)
9. [Seguridad y privacidad](#9-seguridad-y-privacidad)
10. [Problemas frecuentes](#10-problemas-frecuentes)
11. [Diccionario](#11-diccionario)
12. [Reglas de oro](#12-reglas-de-oro)

---

## 1. Qué es ARSNET

ARSNET es un programa para **revisar, limpiar y reparar computadoras con Windows 10 y Windows 11**. Piensa en él como
un chequeo médico para el PC: mide cómo está, busca problemas, te explica lo que encuentra y te ayuda a corregirlo.
Al terminar, prepara un **reporte** para entregar al cliente.

ARSNET se abre en el navegador (Edge, Chrome…), pero **funciona solo dentro de ese PC**: no es una página de Internet
y no necesita conexión. Se lleva en un **USB** y se usa sin instalar nada en la computadora del cliente.

**Lo que ARSNET hace:**

- Muestra el estado del equipo: Windows, procesador, memoria, disco, antivirus, estabilidad.
- Busca problemas: errores, pantallas azules, fallos de red, disco o batería, programas que arrancan solos.
- Repara Windows con las herramientas oficiales de Microsoft, en el orden correcto.
- Borra archivos temporales que ocupan espacio sin servir para nada.
- Guía al técnico con listas de comprobación (checklists).
- Compara el equipo **antes y después** del mantenimiento.
- Guarda el historial de cada computadora atendida y genera el reporte en PDF.
- Anota todo lo que hace.

**Lo que ARSNET nunca hace:**

- Cambiar algo en Windows sin preguntarte antes.
- Borrar archivos personales del cliente (Descargas, Escritorio, Documentos).
- Desactivar el antivirus, el Firewall o Windows Update.
- "Limpiar el registro" de Windows (es peligroso y no mejora el rendimiento).
- Enviar datos del cliente a Internet.
- Guardar contraseñas.
- Decir que algo salió bien si no pudo comprobarlo.

---

## 2. Lo que necesitas

| Necesitas | Detalle |
|---|---|
| Una computadora con Windows 10 u 11 | Cualquier edición: Home, Pro, Enterprise… |
| La carpeta de ARSNET | En un USB o en una carpeta del PC. Ocupa alrededor de 1 MB |
| Un navegador | Edge viene con Windows y sirve |
| Para reparar: la contraseña de administrador | Solo si vas a usar las reparaciones. Para revisar no hace falta |

No necesitas instalar nada. Internet solo hace falta para la prueba de red y, a veces, para que la reparación DISM
descargue archivos de Microsoft.

---

## 3. Primeros pasos

### 3.1 Preparar el USB

ARSNET llega en un archivo **ZIP** (una carpeta comprimida). Antes de usarlo tienes que **extraerlo**:

1. Copia el ZIP al USB.
2. Haz clic derecho sobre el ZIP y elige **Extraer todo…**.
3. Pulsa **Extraer**. Aparece la carpeta `ARSNET_PC_Maintenance_Toolkit`.

> No abras ARSNET desde dentro del ZIP. Si lo haces, no funciona bien y no guarda el historial.

### 3.2 Abrir ARSNET

1. Entra en la carpeta `ARSNET_PC_Maintenance_Toolkit`.
2. Haz doble clic en **`START-ARSNET.bat`**.
3. Se abren dos cosas:
   - una **ventana negra**: es el motor de ARSNET;
   - el **navegador**, con ARSNET en la dirección `http://127.0.0.1:8765`.

> **No cierres la ventana negra** mientras uses ARSNET. Si la cierras, ARSNET se apaga y el navegador mostrará
> "Sin conexión con ARSNET".

La primera vez, Windows puede mostrar un aviso azul que dice **"Windows protegió su PC"**. Si el ZIP te lo dio ARSNET
o lo descargaste tú de su origen, pulsa **Más información** y después **Ejecutar de todas formas**.

### 3.3 Abrir ARSNET como administrador

Windows protege sus partes más delicadas. Para repararlas, ARSNET necesita un permiso especial llamado
**administrador**. Sin ese permiso puedes revisar todo, pero no reparar.

Tienes dos formas de dárselo:

- Haz doble clic en **`START-ARSNET-ADMIN.bat`** (en lugar de `START-ARSNET.bat`).
- Con ARSNET abierto, pulsa la pastilla **"Usuario estándar"** (arriba a la derecha) y después **Continuar**.
  El botón **Reiniciar como administrador** de *Ayuda y seguridad* hace lo mismo.

Windows mostrará una ventana que pregunta **"¿Quieres permitir que esta aplicación haga cambios en el dispositivo?"**
(se llama UAC). Pulsa **Sí**. Si el PC lo pide, escribe la contraseña de administrador.

Cuando ARSNET funciona como administrador, la pastilla de arriba a la derecha dice **Administrador**.

### 3.4 Cerrar ARSNET

Ve a **Ayuda y seguridad** y pulsa **Cerrar ARSNET**. También puedes hacer clic en la ventana negra y pulsar
**Ctrl + C**.

---

## 4. Cómo está organizada la pantalla

### El menú de la izquierda

Agrupa las pantallas en cuatro bloques:

| Bloque | Pantallas |
|---|---|
| **General** | Dashboard, Sesión, Repair Center, Safe Cleanup, Herramientas Windows, Herramientas externas |
| **Diagnóstico** | Diagnóstico, PC lento, Registry Maintenance |
| **Registro** | Equipos, Historial, Actividad, Auditoría |
| **Ayuda** | Ayuda y seguridad |

La pantalla en la que estás se marca con una barra rosa (magenta) a la izquierda.

### Arriba a la derecha

- **Usuario estándar / Administrador:** indica con qué permiso funciona ARSNET. Al pulsarla puedes reiniciar como
  administrador.
- **Sesión · <equipo>:** aparece cuando hay una sesión abierta. Si añade "sin autorización", ARSNET no dejará
  reparar ni limpiar en ese equipo (sección 5, paso 1).
- **Actividad:** abre un panel con lo que ARSNET está haciendo en ese momento.

### Los colores de los resultados

ARSNET pone una etiqueta de color a cada resultado:

| Etiqueta | Qué significa | Qué hacer |
|---|---|---|
| `PASS` (verde) | Está bien | Nada |
| `WARNING` (amarillo) | Conviene revisarlo | Lee el detalle y decide |
| `FAIL` (rojo) | Hay un problema | Hay que resolverlo |
| `INFO` (azul) | Es un dato, sin juicio | Solo informa |
| `NOT_TESTED` (gris) | Todavía no se revisó | Ejecuta la revisión |
| `RUNNING` | Se está ejecutando | Espera |
| `REQUIRES_ADMIN` (violeta) | Necesita permiso de administrador. **No se hizo nada** | Abre ARSNET como administrador (3.3) |
| `NOT_AVAILABLE` | El equipo no ofrece ese dato | Normal en algunos equipos |
| `NOT_INTERPRETED` | ARSNET no entendió la respuesta de Windows | Revisa el texto original o pide ayuda |
| `TIMEOUT` / `CANCELLED` | Tardó demasiado o lo detuviste | El resultado no sirve: repítelo |
| `ERROR` | La revisión falló | Repítela; si sigue, pide ayuda |

Junto a cada resultado verás la **evidencia** (el dato medido) y la **regla** que se usó. Por ejemplo: "15 % libre,
aviso por debajo del 15 %". Así puedes explicarle al cliente de dónde sale cada conclusión.

### Los tres tipos de botón

| Tipo | Qué hace | Riesgo |
|---|---|---|
| **Lectura** | Solo mira y mide | Ninguno: no cambia nada |
| **Modifica** | Cambia algo en Windows (repara, borra temporales…) | Te pide confirmación y queda anotado |
| **Abre herramienta** | Abre un programa de Windows | Lo que hagas dentro de ese programa depende de ti |

---

## 5. Un mantenimiento completo, paso a paso

Este es el recorrido recomendado cuando atiendes una computadora. La tarjeta **Flujo recomendado** del Dashboard te lo
recuerda.

### Paso 1: abre una sesión

Una **sesión** es la ficha del servicio: guarda todo lo que haces en ese equipo durante la visita.

1. Ve a **Sesión**.
2. Completa los datos:
   - **ID del equipo:** ARSNET propone uno (nombre del PC + final del número de serie). Si la computadora ya vino
     antes, la reconoce.
   - **Técnico responsable:** tu nombre. ARSNET lo recuerda para la próxima vez.
   - **Perfil de mantenimiento:** el tipo de mantenimiento (ver la tabla de abajo).
   - **Cliente** y **Contacto:** opcionales.
   - **Motivo / síntoma reportado:** lo que cuenta el cliente ("va lento", "se reinicia solo"…).
3. Marca **"El cliente autorizó modificar el equipo"** si el cliente te dio permiso. Sin esa marca, ARSNET solo deja
   revisar: bloquea las reparaciones y la limpieza. Si el permiso llega más tarde, pulsa **Registrar autorización**
   en la sesión.
4. Pulsa **Abrir sesión y tomar snapshot Before**. ARSNET toma una **foto inicial** del equipo (se llama *Before*).

**Los perfiles:**

| Perfil | Para qué |
|---|---|
| **Quick Check** | Revisión rápida: seguridad, actualizaciones y errores |
| **Basic Maintenance** | Lo anterior más programas al inicio y limpieza de temporales |
| **Full Maintenance** | Revisión completa, limpieza y reparación de Windows |
| **Advanced Troubleshooting** | Cuando hay un problema concreto: pantallas azules, red, hardware, lentitud |
| **Preventive Maintenance** | Mantenimiento periódico: seguridad, hardware, batería, limpieza y limpieza física |

La tarjeta **Guía del perfil** te muestra los pasos del perfil en orden y marca cuáles ya hiciste. El botón **Ejecutar
las lecturas pendientes** lanza de una vez todas las revisiones del perfil. Las reparaciones y la limpieza las
lanzas tú, una por una.

> La sesión sobrevive a los reinicios. Si reinicias Windows o ARSNET, al volver a abrirlo continúa donde lo dejaste.

### Paso 2: revisión rápida

Recorre la checklist **Quick Verification**. Junto a varios puntos ARSNET muestra el dato medido (espacio libre,
antivirus, reinicio pendiente…). Tú marcas el estado de cada punto.

### Paso 3: diagnóstico

Ve a **Diagnóstico** y pulsa **Ejecutar todos**. Tarda 1 o 2 minutos y no cambia nada. Si el cliente se queja de
lentitud, usa también **PC lento**.

### Paso 4: reparación (si hace falta)

Ve a **Repair Center**. Necesitas ARSNET como administrador y la autorización del cliente. Sigue los pasos en orden
(sección 6.3).

### Paso 5: limpieza de temporales

Ve a **Safe Cleanup**, pulsa **Analizar** y limpia solo lo que el cliente autorice (sección 6.4).

### Paso 6: mantenimiento y limpieza física

Completa las checklists **Maintenance Center** y **Physical Cleaning** (limpieza de polvo, ventiladores, teclado…)
según el perfil.

### Paso 7: foto final

Pulsa **Tomar snapshot After**: la foto final del equipo. Si puedes, hazlo después de reiniciar y con los mismos
programas abiertos que al principio. ARSNET compara el antes y el después. Completa la checklist **Final
Verification**.

### Paso 8: reporte y cierre

Pulsa **Generar reporte (HTML + PDF)** (sección 7) y después **Cerrar sesión**. Si olvidaste la foto final o el
reporte, ARSNET te avisa antes de cerrar.

---

## 6. Las pantallas, una por una

### 6.1 Dashboard

**Para qué sirve:** ver de un vistazo cómo está el equipo.

- **Tarjetas:** versión de Windows, procesador (CPU), memoria (RAM), actividad del disco, espacio libre, tiempo
  encendido (uptime), índice de estabilidad (Reliability Index, de 0 a 10), antivirus, reinicio pendiente y programas
  al inicio (startup items).
- **Rendimiento en vivo:** gráfica de los últimos 10 minutos. CPU en cian, RAM en magenta y disco en ámbar.
- **Recomendaciones:** lo que conviene revisar, ordenado de lo más grave a lo menos grave, con el dato y la regla que
  lo justifican, y un enlace a la pantalla donde se resuelve.
- **Accesos rápidos** a programas de Windows y el **Flujo recomendado** de trabajo.

Botones: **Actualizar snapshot** vuelve a medir el equipo; **Ver detalle** muestra cada comprobación con su
resultado.

### 6.2 Sesión

**Para qué sirve:** llevar la ficha del servicio de principio a fin (paso 1 de la sección 5).

Contiene los datos del servicio, la autorización del cliente, la guía del perfil, la comparación **Before/After**,
las checklists, las acciones realizadas, tus observaciones y el botón del reporte.

Sobre la comparación antes/después:

- El **espacio libre**, los programas al inicio, el antivirus y los problemas encontrados se pueden comparar.
- La **RAM y la CPU** cambian según lo que esté abierto en cada momento: ARSNET las muestra como referencia y no
  las usa para decir que el equipo mejoró.
- El **índice de estabilidad** lo calcula Windows con varios días de historia: no cambia en el momento.

### 6.3 Repair Center

**Para qué sirve:** reparar Windows con las herramientas oficiales de Microsoft.

**Requisitos:** ARSNET como administrador y, si hay sesión, la autorización del cliente. Cada paso pide confirmación.

Empieza por el **Pre-check**: comprueba que el equipo está listo (espacio, batería, reinicio pendiente, punto de
restauración activado…). Después sigue los pasos **en orden**:

| Paso | Qué hace, en palabras simples |
|---|---|
| 1. **Restore Point** | Crea un punto de restauración: una copia de la configuración de Windows para volver atrás si algo sale mal |
| 2. **DISM CheckHealth** | Mira si la copia de reserva de Windows está dañada (rápido) |
| 3. **DISM ScanHealth** | La revisa a fondo (tarda varios minutos) |
| 4. **DISM RestoreHealth** | La repara. Puede tardar bastante |
| 5. **SFC** (`sfc /scannow`) | Revisa los archivos de Windows y repara los dañados usando esa copia |
| 6. **Reiniciar y repetir SFC** | Si SFC reparó algo, reinicia (Reiniciar, no Apagar) y vuelve a pasarlo |
| 7. **CHKDSK** (`chkdsk /scan`) | Revisa el disco en busca de errores |

> Mientras una reparación está en marcha, **no apagues ni reinicies el equipo** y no cierres la ventana negra.

Cada paso muestra su último resultado y el comando exacto que ejecuta. Restaurar el sistema, "Restablecer este PC"
o reinstalar Windows son decisiones mayores: ARSNET no las hace por ti.

### 6.4 Safe Cleanup

**Para qué sirve:** recuperar espacio borrando archivos temporales que Windows y los programas dejan acumulados.

Funciona en tres pasos:

1. **Analizar:** mide cuánto ocupa cada categoría. No borra nada.
2. **Elegir:** marca las categorías que quieres limpiar. Si quieres conservar algún archivo concreto, exclúyelo.
3. **Limpiar:** ARSNET te muestra el resumen y pide confirmación.

| Categoría | Qué es |
|---|---|
| Temporales del usuario | Archivos provisionales de los programas |
| Temporales de Windows | Lo mismo, de Windows (necesita administrador) |
| Papelera de reciclaje | Lo que el usuario ya envió a la Papelera. **Pregunta al cliente antes**: ARSNET nunca la marca sola |
| Caché de Delivery Optimization | Copias de actualizaciones que Windows comparte (necesita administrador) |
| Informes de errores (WER) | Informes que Windows guarda cuando un programa falla |
| Caché de miniaturas | Las vistas previas de fotos y documentos. Windows las vuelve a crear solo |

**Reglas que ARSNET cumple siempre:**

- Solo borra archivos con **más de 24 horas**.
- Salta los archivos que estén en uso.
- **Nunca borra Descargas, Escritorio ni Documentos.** Te muestra cuánto ocupan para que lo revises con el cliente.
- Lo borrado **no va a la Papelera**: no se puede recuperar.
- Anota cada archivo borrado y suma el espacio liberado al reporte.

Es normal que libere algo menos de lo que calculó el análisis: algunos archivos se abren entre medias.

### 6.5 Herramientas Windows

**Para qué sirve:** abrir con un clic los programas de revisión que ya trae Windows, sin buscarlos.

Están agrupados en Rendimiento, Diagnóstico, Hardware, Almacenamiento, Seguridad, Sistema y Red. Por ejemplo: el Administrador de
tareas (Task Manager), el Visor de eventos (Event Viewer), el Administrador de dispositivos (Device Manager) o
Seguridad de Windows. ARSNET solo los abre: lo que hagas dentro de ellos es manual y depende de ti.

### 6.6 Herramientas externas

**Para qué sirve:** abrir programas de otras empresas muy usados por los técnicos, como Autoruns, Process Explorer,
CrystalDiskInfo, HWiNFO o LibreHardwareMonitor.

ARSNET no trae esos programas. Tú los descargas de su **web oficial** (cada tarjeta tiene el enlace **Web oficial**)
y los copias en la carpeta `tools` de ARSNET. **Abrir carpeta tools** te lleva a ella y **Volver a comprobar**
actualiza la lista.

Antes de abrir uno, ARSNET comprueba que es el original:

| Etiqueta | Significado | ¿Se abre? |
|---|---|---|
| **FIRMADO** | Tiene la firma digital de su fabricante | Sí |
| **APROBADO** | No tiene firma, pero tú lo aprobaste antes | Sí |
| **SIN APROBAR** | No tiene firma y no lo aprobaste | No, hasta que lo apruebes |
| **CAMBIADO** | El archivo cambió desde que lo aprobaste | No |
| **OTRO EDITOR** / **FIRMA ALTERADA** | La firma no es del fabricante o el archivo fue manipulado | No |
| **NO ESTÁ** | No está en la carpeta `tools` | No aplica |

Si un archivo sale como CAMBIADO, OTRO EDITOR o FIRMA ALTERADA, no lo uses: descárgalo otra vez de la web oficial.

### 6.7 Diagnóstico

**Para qué sirve:** buscar problemas sin cambiar nada. Todos los módulos son de solo lectura.

Pulsa **Ejecutar todos** (1 o 2 minutos) o ejecuta un módulo concreto con su botón **Ejecutar**.

| Módulo | Qué revisa |
|---|---|
| **Event Log Analyzer** | Los errores que Windows anotó en los últimos días (puedes elegir 1, 7 o 30) y te explica los importantes |
| **Pantallas azules (BSOD)** | Si el equipo tuvo pantallazos azules o apagones inesperados en los últimos 90 días |
| **Security Center** | Antivirus, Firewall, amenazas encontradas y protecciones del equipo |
| **Windows Update** | Si Windows está actualizado y si sigue teniendo soporte de Microsoft |
| **Prueba de red en cadena** | Revisa la conexión por partes (cable o WiFi, router, Internet, DNS) y te dice dónde se corta |
| **Hardware** | Modelo, procesador, memoria, tarjeta gráfica, salud de los discos y dispositivos con fallos |
| **Batería** | Cuánta capacidad le queda frente a cuando era nueva (en portátiles) |
| **Programas al inicio** | Qué arranca solo con Windows y si tiene firma de su fabricante |
| **Inventario de software** | Programas instalados. Señala "optimizadores", programas de acceso remoto y software sin soporte |
| **Temperaturas** | Temperatura del procesador, la gráfica y los discos. Necesita LibreHardwareMonitor abierto (6.6) |

Algunos botones solo aparecen cuando el resultado lo justifica. Por ejemplo, **Renovar IP** aparece si la prueba de
red detecta ese problema concreto, y **Actualizar firmas** o **Quick Scan** si el antivirus es Microsoft Defender.
Todos piden confirmación.

> La prueba de red es lo único que sale a Internet, y solo cuando la lanzas: comprueba si hay conexión. No envía
> datos del equipo.

### 6.8 PC lento

**Para qué sirve:** averiguar por qué un equipo va lento.

1. Elige el síntoma que describe el cliente: lentitud general, CPU alta, memoria llena, disco al 100 %, inicio lento
   o sobrecalentamiento.
2. Pulsa **Analizar**. La medición dura unos 15 a 25 segundos: **no uses el equipo mientras tanto**.
3. ARSNET muestra qué programas consumen más, te explica los procesos de Windows conocidos y propone qué revisar
   después.

ARSNET no cierra ningún programa: tú decides qué hacer con lo que encuentra.

### 6.9 Registry Maintenance

**Para qué sirve:** guiar cambios manuales en el **registro de Windows**, la gran base de datos donde Windows guarda su
configuración.

ARSNET **no limpia el registro** y no recomienda los programas que lo hacen: no aceleran Windows y pueden dejarlo
inservible. Esta pantalla es una guía para cuando un fabricante o Microsoft indican un cambio concreto. Te recuerda:
crear un punto de restauración, exportar una copia, hacer un solo cambio, comprobar y, si algo empeora, deshacerlo.

> Si no sabes con certeza qué cambio hacer y por qué, **no toques el registro**.

### 6.10 Equipos

**Para qué sirve:** ver todas las computadoras que atendiste con este ARSNET.

- La lista muestra modelo, cliente, número de visitas, última visita, espacio libre, estabilidad y **problemas
  repetidos**. Usa el buscador para encontrar uno.
- Al pulsar un equipo se abre su **ficha**, con gráficas de cómo evolucionó entre visitas: estabilidad, espacio libre,
  programas al inicio, memoria y errores. Cada punto es una foto: **B** (Before, al empezar) o **A** (After, al
  terminar). Pasa el ratón por un punto para ver su valor.
- **Problemas repetidos:** el mismo fallo en dos o más visitas. Indica que hay una causa de fondo.

**Llevar el historial a otro USB o a otro técnico:**

1. En la ficha del equipo, pulsa **Exportar equipo (ZIP)**. El ZIP se guarda en la carpeta de exportaciones (botón
   **Carpeta de exportaciones**).
2. Copia ese ZIP en la carpeta `data\imports` del otro ARSNET.
3. En el otro ARSNET, ve a **Equipos → Importar…** y confirma.

ARSNET comprueba que el ZIP no esté dañado ni manipulado, y nunca sobrescribe una visita que ya existe.

### 6.11 Historial

**Para qué sirve:** consultar todas las sesiones guardadas. Puedes buscarlas, ver su **Detalle**, comparar el antes y
el después, volver a generar el reporte y **Exportar** una sesión.

### 6.12 Actividad

**Para qué sirve:** ver todo lo que ARSNET ejecutó: cuándo, qué, el resultado y cuánto tardó. También muestra la
respuesta original de Windows, útil si algo salió mal.

### 6.13 Auditoría

**Para qué sirve:** es el registro de todo lo que hizo ARSNET, incluidos los intentos bloqueados por seguridad. Nadie
puede editarlo desde ARSNET: solo se añaden líneas nuevas. Sirve para demostrar qué se hizo en cada equipo.

### 6.14 Ayuda y seguridad

Incluye el uso básico, el significado de cada etiqueta de color y la tarjeta **Este equipo**:

| Dato | Significado |
|---|---|
| Versión | La versión de ARSNET |
| Privilegios | ESTÁNDAR o ADMIN |
| Modo | "Portable" (desde el USB) o "Instalado en este PC" |
| Toolkit / Datos | Dónde está ARSNET y dónde guarda la información |
| Integridad | Si los archivos de ARSNET son los originales |

Aquí están también los botones **Reiniciar como administrador** y **Cerrar ARSNET**.

---

## 7. El reporte para el cliente

En **Sesión**, pulsa **Generar reporte**. ARSNET crea dos archivos:

- un **PDF**, listo para enviar o imprimir;
- una página **HTML** con el mismo contenido (si el PDF falla, ábrela y usa **Imprimir → Guardar como PDF**).

El reporte incluye los datos de tu empresa, del equipo, del cliente y del técnico, la autorización, la comparación
antes/después, los problemas encontrados, las reparaciones (las no hechas aparecen como "No ejecutado"), el espacio
liberado, las checklists, tus observaciones y un espacio para firmas.

Los archivos se guardan dentro de la carpeta de ARSNET, en `data\equipos\<equipo>\<sesión>\`. Desde **Historial**
puedes volver a generarlo.

**Poner los datos de tu empresa en el reporte:**

1. Con ARSNET cerrado, abre el archivo `config.json` de la carpeta de ARSNET con el Bloc de notas.
2. Cambia los textos entre comillas de la parte `company`:

```json
"company": {
  "name": "Mi Empresa",
  "slogan": "Soporte técnico y mantenimiento de equipos",
  "phone": "809-555-0000",
  "email": "contacto@miempresa.com",
  "website": "www.miempresa.com",
  "address": "Calle Principal 1"
}
```

3. Guarda y vuelve a abrir ARSNET.

> Respeta las comillas y las comas. Si el archivo queda mal escrito, ARSNET avisa al arrancar y usa los valores de
> fábrica.

---

## 8. Instalar ARSNET en tu propio PC (opcional)

En las computadoras de los clientes, usa ARSNET desde el USB y no instales nada. Si quieres tenerlo en **tu propio PC**
con un acceso en el Escritorio, puedes instalarlo:

1. En la carpeta de ARSNET, haz doble clic en **`INSTALAR-ARSNET.bat`**. No pide administrador.
2. Lee el resumen y escribe **S** para continuar.
3. Al terminar tendrás:
   - los accesos **ARSNET** y **ARSNET (Administrador)** en el Escritorio;
   - la carpeta **ARSNET** en el menú Inicio, con la guía y el desinstalador;
   - ARSNET en **Configuración → Aplicaciones**.

La copia instalada guarda su propio historial, separado del USB. Para pasar el historial de un equipo entre los dos,
usa Exportar e Importar (6.10).

**Actualizar a una versión nueva:** cierra ARSNET y ejecuta `INSTALAR-ARSNET.bat` desde la carpeta de la versión
nueva. Tu historial y tu configuración se conservan.

**Desinstalar:** desde **Configuración → Aplicaciones → ARSNET PC Maintenance Toolkit** o desde **menú Inicio →
ARSNET → Desinstalar ARSNET**. El historial y la configuración se conservan por si vuelves a instalarlo.

---

## 9. Seguridad y privacidad

- **Nadie puede entrar desde fuera.** ARSNET solo responde dentro del propio PC: ni desde Internet ni desde otra
  computadora de la red se puede abrir.
- **No envía datos.** La única conexión a Internet es la prueba de red, cuando tú la lanzas, y solo comprueba si hay
  conexión.
- **Te pide permiso.** Todo lo que cambia Windows pide confirmación, y si hay una sesión abierta exige también la
  autorización del cliente.
- **Lo anota todo** en la Auditoría.
- **No guarda contraseñas.**
- **Comprueba sus propios archivos** al arrancar. Si alguien los modificó, lo avisa (Ayuda → Integridad).

**Cuida los datos de tus clientes.** El USB guarda nombres, contactos y datos de sus equipos. Si lo pierdes, otra
persona podría leerlos. Te recomendamos:

- proteger el USB con contraseña usando **BitLocker To Go** (clic derecho sobre el USB → Activar BitLocker);
- anotar solo los datos de contacto necesarios;
- borrar las carpetas de `data\equipos` que ya no necesites, después de entregar el reporte.

**Modo solo lectura.** Si quieres usar ARSNET solo para revisar, sin opción de reparar, abre `config.json` y cambia
`"readOnlyMode": false` por `"readOnlyMode": true`.

---

## 10. Problemas frecuentes

| Qué pasa | Qué hacer |
|---|---|
| Aparece "Windows protegió su PC" | Pulsa **Más información → Ejecutar de todas formas**, si el ZIP es de confianza |
| La ventana negra se abre y se cierra | Comprueba que extrajiste el ZIP (3.1). Si sigue igual, haz el autodiagnóstico de abajo |
| No se abre el navegador | En la ventana negra, busca la línea **Interfaz:** y escribe esa dirección en el navegador (suele ser `http://127.0.0.1:8765`) |
| El navegador dice "Sin conexión con ARSNET" | Se cerró la ventana negra. Vuelve a abrir `START-ARSNET.bat` |
| Un botón muestra `REQUIRES_ADMIN` | Abre ARSNET como administrador (3.3) |
| Dice que falta "la autorización del cliente" | En **Sesión**, pulsa **Registrar autorización** |
| El antivirus bloqueó o borró un archivo de ARSNET | Restáuralo desde el antivirus (cuarentena) o vuelve a extraer el ZIP. **No desactives el antivirus** |
| Una reparación tarda mucho | Es normal: DISM y SFC pueden tardar. No apagues el equipo |
| No se crea el punto de restauración | Windows solo permite uno cada 24 horas, o la protección del sistema está desactivada. Revísala en **Herramientas Windows → System Protection** |
| Temperaturas dice `NOT_AVAILABLE` | Abre LibreHardwareMonitor desde **Herramientas externas** y vuelve a ejecutar el módulo |
| Safe Cleanup liberó menos de lo calculado | Es normal: algunos archivos estaban en uso |
| No se genera el PDF | Abre el reporte HTML y usa **Imprimir → Guardar como PDF** |
| Una herramienta externa no se abre | Mira su etiqueta (6.6). Si dice SIN APROBAR, revisa su origen y apruébala; si dice CAMBIADO u OTRO EDITOR, descárgala otra vez de su web oficial |

**Autodiagnóstico.** ARSNET puede revisar si el PC cumple lo necesario y decirte qué falla:

1. Abre la carpeta de ARSNET.
2. Haz clic en la barra de dirección de la carpeta (arriba), escribe `powershell` y pulsa **Enter**.
3. En la ventana azul que se abre, escribe esto y pulsa **Enter**:

```powershell
.\START-ARSNET.bat -SelfTest
```

Cada línea dice `PASS` (bien), `WARNING` (aviso) o `FAIL` (problema), con la solución debajo.

**Si necesitas pedir ayuda,** anota la versión de ARSNET (archivo `VERSION`), el mensaje de la ventana negra y adjunta
el archivo `data\logs\arsnet.log`.

---

## 11. Diccionario

| Palabra | Significado |
|---|---|
| **Administrador** | Permiso especial de Windows para hacer cambios profundos en el sistema |
| **After / Before** | La foto del equipo al terminar (After) y al empezar (Before) |
| **Antivirus / Microsoft Defender** | Programa que protege contra virus. Defender es el que trae Windows |
| **BitLocker** | Cifrado de Windows: protege el disco o el USB con una contraseña |
| **BSOD** | La "pantalla azul": Windows se detiene por un error grave |
| **Caché** | Copias temporales que un programa guarda para ir más rápido |
| **Checklist** | Lista de comprobación: puntos que el técnico revisa y marca |
| **CHKDSK** | Herramienta de Windows que revisa el disco en busca de errores |
| **CPU** | El procesador, el "cerebro" del equipo |
| **Dashboard** | Panel principal con el resumen del equipo |
| **DHCP / IP** | La dirección de red del equipo, y el sistema del router que se la asigna al conectarse |
| **DISM** | Herramienta de Windows que repara la copia de reserva de los archivos del sistema |
| **DNS** | El servicio que traduce nombres de páginas web a direcciones |
| **Event Viewer / eventos** | El diario de Windows, donde anota los errores y avisos |
| **Fast Startup** | Opción de Windows que hace que "Apagar" no sea un apagado completo. Por eso a veces conviene **Reiniciar** |
| **Firewall** | El portero de Windows: decide qué conexiones entran y salen |
| **Firma digital** | Un sello del fabricante que demuestra que un programa es original y no fue modificado |
| **Portable** | Que funciona sin instalarse, por ejemplo desde un USB |
| **RAM** | La memoria de trabajo del equipo |
| **Registro de Windows** | La base de datos donde Windows guarda su configuración |
| **Reliability Index** | Nota de estabilidad de Windows, de 0 a 10. Por debajo de 7 conviene revisar |
| **Restore Point** | Punto de restauración: permite devolver Windows a como estaba en ese momento |
| **Secure Boot / TPM** | Protecciones del equipo que impiden arrancar programas no autorizados |
| **Sesión** | La ficha de un servicio: todo lo que haces en un equipo durante una visita |
| **SFC** | Herramienta de Windows que revisa y repara los archivos del sistema |
| **SHA256** | La "huella" de un archivo. Si el archivo cambia, la huella cambia |
| **SMART** | La información de salud que da el propio disco |
| **Snapshot** | Foto del estado del equipo en un momento dado |
| **Startup items / programas al inicio** | Programas que se abren solos al encender el equipo |
| **Temporales** | Archivos provisionales que los programas crean y luego no borran |
| **UAC** | La ventana de Windows que pregunta "¿Quieres permitir que esta aplicación haga cambios?" |
| **Uptime** | Tiempo que lleva el equipo encendido sin reiniciar |
| **Windows Update** | El servicio que instala las actualizaciones de Windows |
| **ZIP** | Una carpeta comprimida en un solo archivo |

---

## 12. Reglas de oro

1. **Pide permiso al cliente** antes de reparar o limpiar, y regístralo en la sesión.
2. **Revisa antes de cambiar:** ejecuta el diagnóstico antes de reparar.
3. **Crea un punto de restauración** antes de cualquier reparación.
4. **No apagues el equipo** mientras ARSNET repara, y no cierres la ventana negra.
5. **Lee antes de confirmar.** ARSNET te explica cada cambio en su ventana de confirmación.
6. **Pregunta antes de vaciar la Papelera:** a veces el cliente guarda algo ahí.
7. **Nunca desactives el antivirus** para que algo funcione.
8. **Si una etiqueta o un mensaje no está claro, no ejecutes la acción:** consulta esta guía o pide ayuda.
9. **Entrega el reporte** y guarda solo los datos del cliente que necesites.
