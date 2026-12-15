# ARSNET PC Maintenance Toolkit --- Resumen maestro para continuar en otro chat

**Documento de transferencia de contexto.** Reúne la visión, módulos,
comandos, herramientas, recomendaciones, seguridad, estado de v1.0 y
roadmap del proyecto.

-   **Nombre:** ARSNET PC Maintenance Toolkit
-   **Objetivo:** mantenimiento preventivo, diagnóstico, limpieza,
    reparación y optimización de Windows 10/11.
-   **Idioma:** español, conservando términos técnicos de Windows en
    inglés.
-   **Diseño:** interfaz dark mode, moderna y profesional, identidad
    ARSNET.
-   **Arquitectura inicial:** Python local + HTML/CSS/JavaScript +
    PowerShell y herramientas nativas de Windows.

## 1. Visión del producto

La aplicación debe ser una consola local de soporte técnico, no solo una
guía. Debe permitir:

-   Obtener información real del equipo.
-   Ejecutar verificaciones y diagnósticos.
-   Guiar al técnico con checklists.
-   Ejecutar herramientas de reparación con confirmación.
-   Investigar lentitud, errores, malware, almacenamiento y hardware.
-   Registrar acciones y resultados.
-   Comparar estado Before / After.
-   Generar reportes profesionales PDF/HTML.
-   Mantener historial de mantenimientos.
-   Utilizarse en el laboratorio personal y en mantenimiento de
    computadoras de terceros.

## 2. Identidad e interfaz

Nombre: **ARSNET PC Maintenance Toolkit**. Primera versión creada:
**v1.0**.

Elementos visuales: - Dark mode con acentos azules/cian. - Navegación
lateral. - Dashboard con tarjetas de métricas. - Checklists con check
marks y barras de progreso. - Panel de salida de comandos. - Estados
visibles: PASS, WARNING, FAIL, NOT TESTED, RUNNING y REQUIRES ADMIN. -
Diferenciar instrucciones manuales, lecturas automáticas y acciones que
modifican Windows.

## 3. Arquitectura

### Implementación inicial

-   Frontend: HTML, CSS, JavaScript.
-   Backend: Python.
-   Automatización: PowerShell y utilidades nativas.
-   Servidor: `http.server`, escuchando únicamente en `127.0.0.1`.
-   Puerto inicial: `8765`.
-   Checklists: `localStorage`.
-   Reportes: HTML imprimible / Save as PDF del navegador.

### Evolución propuesta

-   SQLite para historial persistente e inventario.
-   Generación PDF nativa.
-   Gráficas históricas.
-   Agente local con permisos limitados y auditoría.
-   Separación entre lectura y reparación.
-   Empaquetado como instalador o ejecutable Windows.

## 4. Módulos funcionales

### 4.1 Dashboard

Mostrar: - Windows edition, versión y build. - CPU, RAM usada, espacio
libre en C:. - Cantidad de Startup Items. - Uptime y datos básicos del
sistema. - Estado del agente local y privilegios. - Accesos rápidos a
Quick Scan, Cleanup, Repair y Security. - Recomendaciones y flujo de
trabajo.

En v1.0, el escaneo PowerShell obtiene sistema operativo, CPU,
porcentaje de RAM usada, espacio libre/tamaño de C: y cantidad de
elementos de inicio.

### 4.2 Quick Verification

Primera revisión, objetivo aproximado 5--10 minutos: 1. Revisar CPU, RAM
y Disk en Task Manager. 2. Verificar espacio libre en C:. 3. Revisar
Windows Update. 4. Verificar antivirus y Windows Security. 5. Revisar
Startup Apps. 6. Comprobar estado SMART del disco. 7. Revisar
temperaturas y ventiladores. 8. Abrir Reliability Monitor. 9. Verificar
conectividad. 10. Revisar errores recientes en Event Viewer.

Atajos: - `Ctrl + Shift + Esc` --- Task Manager. - `cleanmgr` --- Disk
Cleanup. - `perfmon /rel` --- Reliability Monitor. - `eventvwr.msc` ---
Event Viewer. - `ms-settings:storage` --- Storage settings.

### 4.3 Maintenance Center

**Limpieza de Windows** - Settings → System → Storage. - Revisar
Temporary Files antes de eliminarlos. - Ejecutar Disk Cleanup. -
Configurar Storage Sense. - Desinstalar aplicaciones no utilizadas. -
Revisar Downloads, Desktop y Recycle Bin manualmente. - Limpiar cachés
desde el navegador. - No borrar manualmente carpetas de Windows o
archivos desconocidos.

Comandos:

``` powershell
cleanmgr
Start-Process "ms-settings:storage"
```

**RAM y procesos** - Task Manager → Processes. - Ordenar por Memory y
CPU. - Identificar procesos con consumo alto. - Validar que el proceso
sea legítimo antes de finalizarlo. - Cerrar programas innecesarios. -
Revisar Startup Apps. - Investigar memory leaks. - Reiniciar si hay
procesos atascados. - Mantener Page File como System Managed salvo
justificación técnica.

No prometer que "limpiar RAM" aumenta permanentemente el rendimiento;
Windows administra memoria y caché automáticamente.

**Inicio de Windows** - Revisar Startup Apps. - Deshabilitar solo
aplicaciones no esenciales. - Revisar servicios de terceros con
criterio. - No deshabilitar servicios de Windows al azar. - Comparar
tiempos de arranque antes/después.

### 4.4 Repair Center

Orden recomendado para la reparación de Windows:

**1.**

``` powershell
DISM /Online /Cleanup-Image /CheckHealth
```

**2.**

``` powershell
DISM /Online /Cleanup-Image /ScanHealth
```

**3.**

``` powershell
DISM /Online /Cleanup-Image /RestoreHealth
```

**4.**

``` powershell
sfc /scannow
```

Después, reiniciar si corresponde y repetir SFC para verificar.

Consideraciones: - Ejecutar Terminal/PowerShell como administrador. -
DISM RestoreHealth puede requerir Internet/Windows Update. - Los
análisis pueden tardar. - Guardar la salida original y código de
salida. - No declarar reparación exitosa sin evidencia del resultado.

**CHKDSK**

``` powershell
chkdsk C: /scan
```

Análisis online del sistema de archivos. No es una prueba física
completa ni sustituye SMART. Reparaciones offline deben planificarse y
confirmarse.

**Restore Point**

``` powershell
Checkpoint-Computer -Description "ARSNET Before Maintenance" -RestorePointType MODIFY_SETTINGS
```

Requiere System Protection habilitado y está sujeto a limitaciones de
Windows. Restore Point no sustituye un backup de archivos.

### 4.5 Registry Maintenance

Debe ser educativo y seguro, no un limpiador automático: - Crear Restore
Point antes de cambios. - Abrir Registry Editor. - Exportar la clave que
se modificará. - Investigar la función de la clave y su software. -
Documentar cambios. - No borrar claves desconocidas o del sistema.

``` powershell
regedit
```

**Decisión importante:** no incorporar Registry Cleaner automático. Los
limpiadores de registro no ofrecen beneficios de rendimiento fiables y
pueden eliminar entradas válidas o provocar inestabilidad.

### 4.6 Slow PC Troubleshooting

**CPU 90--100 %** 1. Abrir Task Manager. 2. Ordenar por CPU. 3.
Identificar proceso. 4. Verificar legitimidad. 5. Actualizar/reparar
aplicación. 6. Investigar malware si es sospechoso.

**RAM casi llena** 1. Revisar Memory. 2. Identificar aplicaciones de
alto consumo. 3. Cerrar aplicaciones innecesarias. 4. Revisar Startup
Apps. 5. Investigar memory leaks. 6. Evaluar ampliar RAM según carga de
trabajo.

**Disk 100 %** 1. Revisar procesos. 2. Comprobar SMART. 3. Revisar
errores de almacenamiento. 4. Revisar Windows Update e indexación. 5.
Comprobar espacio libre. 6. Evaluar HDD frente a SSD.

**Inicio lento** 1. Revisar Startup Apps. 2. Deshabilitar aplicaciones
no esenciales. 3. Revisar servicios de terceros. 4. Comprobar
actualizaciones. 5. Verificar salud del disco. 6. Medir arranque
antes/después.

**Lentitud general** 1. DISM y SFC. 2. Revisar CPU, RAM y Disk. 3.
Comprobar temperaturas. 4. Revisar Event Viewer. 5. Analizar malware. 6.
Verificar drivers y Windows Update. 7. Utilizar Clean Boot para aislar
conflictos.

**Sobrecalentamiento** 1. Medir temperaturas CPU/GPU con herramienta
compatible. 2. Revisar ventiladores. 3. Limpiar disipadores y rejillas.
4. Verificar flujo de aire. 5. Evaluar pasta térmica si procede. 6.
Comparar con límites del fabricante.

### 4.7 Security Center

-   Abrir Windows Security.
-   Revisar Virus & threat protection.
-   Actualizar definiciones de Microsoft Defender.
-   Ejecutar Quick Scan.
-   Full Scan si hay sospecha.
-   Revisar Protection History.
-   Revisar Firewall & network protection.
-   Investigar aplicaciones desconocidas y extensiones del navegador.
-   Verificar actualizaciones de seguridad.

``` powershell
Start-MpScan -ScanType QuickScan
```

Puede requerir elevación y debe solicitar confirmación.

### 4.8 Hardware Diagnostics

Revisar: - Fabricante/modelo. - CPU y procesadores lógicos. - RAM
instalada. - Tipo y estado de discos. - SMART cuando
hardware/controlador lo exponga. - Batería en laptops. - Temperaturas
CPU/GPU. - Ventiladores y refrigeración. - Cables/conectores. -
Diagnóstico de memoria. - BSOD.

Herramientas:

``` powershell
msinfo32
dxdiag
resmon
perfmon
devmgmt.msc
mdsched.exe
```

Consulta de discos:

``` powershell
Get-PhysicalDisk | Select-Object FriendlyName,MediaType,HealthStatus,OperationalStatus,Size
```

Disponibilidad y calidad dependen del hardware, driver y controlador de
almacenamiento.

### 4.9 Battery Diagnostics

``` powershell
powercfg /batteryreport
powercfg /energy
```

Para laptops: guardar y enlazar el informe; mostrar Design Capacity y
Full Charge Capacity cuando estén disponibles. No diagnosticar la
batería por un solo porcentaje.

### 4.10 Network Diagnostics

``` powershell
ipconfig /all
ipconfig /flushdns
ipconfig /release
ipconfig /renew
ping <gateway>
ping 1.1.1.1
nslookup google.com
```

Procedimiento: 1. Revisar IP, máscara, gateway y DNS. 2. Comprobar
adaptador. 3. Probar gateway. 4. Probar IP externa. 5. Probar DNS. 6.
Revisar driver. 7. Flush DNS si procede. 8. Release/renew solo si el
problema es DHCP.

No ejecutar network reset ni cambiar configuración sin explicar impacto
y solicitar confirmación.

### 4.11 Drivers & Windows Update

-   Revisar Windows Update.
-   Instalar actualizaciones de seguridad.
-   Revisar Device Manager.
-   Investigar dispositivos con warning.
-   Descargar drivers del fabricante cuando corresponda.
-   Verificar compatibilidad.
-   Actualizar BIOS/UEFI solo con motivo claro y siguiendo al
    fabricante.
-   Reiniciar y validar.

### 4.12 Physical Cleaning

1.  Apagar el equipo.
2.  Desconectar alimentación y periféricos.
3.  En laptops, seguir instrucciones del fabricante para batería.
4.  Limpiar ventiladores y rejillas con aire comprimido apropiado.
5.  Retirar polvo de disipadores y filtros.
6.  Limpiar teclado, pantalla y carcasa con productos adecuados.
7.  Revisar cables, conectores y ventiladores.
8.  Encender y comprobar temperaturas.

Precauciones: - Respetar garantía y procedimiento de apertura. - No
aplicar líquidos directamente. - Evitar que ventiladores giren
descontroladamente con el aire. - Usar protección ESD al manipular
componentes. - No tocar placas con manos húmedas. - Seguir
recomendaciones del fabricante.

## 5. Final Verification

Checklist: 1. Windows inicia correctamente. 2. No hay errores críticos
nuevos en Event Viewer. 3. CPU y RAM razonables en reposo. 4.
Almacenamiento con espacio suficiente. 5. DISM/SFC sin problemas
pendientes. 6. Windows Security activo. 7. Drivers y dispositivos
correctos. 8. Temperaturas dentro de límites del fabricante. 9. Internet
y red funcionan. 10. Aplicaciones principales abren.

Mostrar progreso y separar tareas completadas de pruebas no ejecutadas.

## 6. Catálogo de herramientas y comandos

  ------------------------------------------------------------------------
  Herramienta/comando                  Función
  ------------------------------------ -----------------------------------
  `Ctrl + Shift + Esc`                 Task Manager

  `cleanmgr`                           Disk Cleanup

  `perfmon /rel`                       Reliability Monitor

  `eventvwr.msc`                       Event Viewer

  `ms-settings:storage`                Storage settings

  `msinfo32`                           System Information

  `dxdiag`                             DirectX Diagnostic Tool

  `resmon`                             Resource Monitor

  `perfmon`                            Performance Monitor

  `devmgmt.msc`                        Device Manager

  `powercfg /batteryreport`            Battery report

  `powercfg /energy`                   Energy report

  `Get-PhysicalDisk`                   Physical disk information

  `Get-ComputerInfo`                   Windows/system information

  `mdsched.exe`                        Windows Memory Diagnostic

  `regedit`                            Registry Editor

  DISM CheckHealth                     Quick component store health check

  DISM ScanHealth                      Deep component store scan

  DISM RestoreHealth                   Repair Windows image

  `sfc /scannow`                       Verify/repair protected system
                                       files

  `chkdsk C: /scan`                    Online filesystem scan

  `ipconfig /all`                      Network configuration

  `ipconfig /flushdns`                 Clear DNS resolver cache

  `ipconfig /release`                  Release DHCP lease

  `ipconfig /renew`                    Renew DHCP lease

  `ping <gateway>`                     Test gateway reachability

  `ping 1.1.1.1`                       Test IP connectivity

  `nslookup google.com`                Test DNS

  `Start-MpScan -ScanType QuickScan`   Defender quick scan

  `Checkpoint-Computer`                Create restore point, subject to
                                       Windows requirements
  ------------------------------------------------------------------------

## 7. Maintenance Profiles

-   **Quick Check:** 5--10 minutos.
-   **Basic Maintenance:** 15--30 minutos.
-   **Full Maintenance:** 45--90 minutos.
-   **Advanced Troubleshooting:** diagnóstico especializado.
-   **Preventive Maintenance:** revisión periódica.

Son duraciones orientativas; los análisis dependen del equipo y del
estado del sistema.

## 8. Funcionalidades extras recomendadas

### System Health Dashboard

-   CPU, RAM, disco y uptime.
-   OS/build, espacio libre y estado de discos.
-   Temperaturas y seguridad.
-   Alertas, recomendaciones y gráficas.

### Automated Diagnostics

-   Ejecutar comandos predefinidos.
-   Resultados estructurados.
-   Reglas transparentes de interpretación.
-   PASS/WARNING/FAIL/NOT TESTED.
-   Guardar salida original.
-   No aceptar comandos arbitrarios desde el navegador.

### Maintenance Report

Incluir fecha/hora, equipo, OS, hardware, problemas, pruebas,
reparaciones, Before/After, pendientes, recomendaciones y técnico
responsable. Formatos PDF y HTML.

### Backup & Recovery

-   Comprobar backup reciente.
-   Registrar ubicación/fecha.
-   Crear Restore Point.
-   Documentar opciones de recuperación.
-   Comprobar Windows Recovery Environment cuando aplique.
-   Recordar que Restore Point no reemplaza backup.
-   Confirmar antes de restaurar/resetear.

### Hardware Health

SMART, RAM, temperaturas CPU/GPU, batería, ventiladores, diagnósticos
del fabricante y alertas.

### Maintenance History

-   Historial por equipo y fecha.
-   Técnico responsable.
-   Comandos y resultados.
-   Fallos recurrentes.
-   Exportación.

### Before / After Comparison

Comparar RAM, espacio libre, Startup Items, tiempo de arranque si se
mide bien, reparaciones, errores y temperaturas bajo condiciones
comparables. No declarar mejora sin mediciones equivalentes.

### Performance Graphs

CPU, RAM, disco, red, temperaturas compatibles e historial.

### Safe Cleanup Automation

-   Mostrar categorías/archivos candidatos.
-   Calcular espacio recuperable.
-   Selección individual.
-   Excluir datos personales y archivos críticos por defecto.
-   Confirmación antes de borrar.
-   Registrar eliminación.
-   No hacer limpieza indiscriminada.

### BSOD & Event Log Analyzer

-   Leer eventos relevantes.
-   Filtrar errores críticos/warnings.
-   Detectar eventos repetidos.
-   Identificar fechas/fuentes.
-   Correlacionar fallos de apps, drivers y hardware.
-   Analizar minidumps con herramientas adecuadas.
-   No afirmar causa raíz sin evidencia.

### Client / Technician Mode

-   Ficha de cliente.
-   Inventario de computadoras.
-   Identificador interno del equipo.
-   Fecha, técnico, observaciones y autorización.
-   Historial por equipo.
-   Reporte entregable.
-   Recomendaciones y seguimiento.
-   No almacenar datos personales innecesarios.

## 9. Seguridad del agente local

Requisitos obligatorios: 1. Escuchar solo en `127.0.0.1`. 2. Lista
permitida de acciones; nunca ejecutar texto arbitrario del navegador. 3.
Separar consultas y acciones que modifican Windows. 4. Confirmación para
reparaciones, análisis largos y cambios. 5. UAC para elevación. 6.
Mensajes claros de permisos. 7. Auditoría de fecha, acción, exit code y
resultado. 8. Validar parámetros. 9. Limitar tamaño de solicitudes. 10.
No enviar datos a servicios externos por defecto. 11. No almacenar
credenciales. 12. No marcar como exitoso algo no ejecutado o sin
evidencia. 13. No limpiar registro automáticamente. 14. No desactivar
Defender, Firewall, Windows Update ni servicios de seguridad para
"optimizar". 15. Advertencias y posibilidad de cancelar.

## 10. Estado de v1.0 ya creada

Paquete generado: **`ARSNET_PC_Maintenance_Toolkit_v1.0.zip`**.

Estructura:

``` text
ARSNET_PC_Maintenance_Toolkit/
├── app.py
├── README.md
├── START-ARSNET.bat
├── START-ARSNET-ADMIN.bat
└── static/
    └── index.html
```

### Implementado en v1.0

-   Dashboard local.
-   Escaneo PowerShell inicial.
-   Quick Verification checklist.
-   Maintenance Center checklist.
-   Repair Center.
-   Security checklist y Defender Quick Scan.
-   Hardware & Network.
-   Consulta de información del sistema.
-   Consulta de discos con `Get-PhysicalDisk`.
-   Battery Report.
-   `ipconfig /all`.
-   `ipconfig /flushdns`.
-   Apertura de Reliability Monitor.
-   Checklists persistentes en `localStorage`.
-   Historial de acciones de sesión.
-   Reporte HTML imprimible / Save as PDF del navegador.
-   Confirmación de acciones sensibles.
-   Servidor local limitado a localhost.
-   Lista fija de comandos permitidos.
-   README de instalación.

### Acciones predefinidas en backend

-   `quick_scan`
-   `system_info`
-   `disk_health`
-   `battery_report`
-   `restore_point`
-   `dism_check`
-   `dism_scan`
-   `dism_restore`
-   `sfc`
-   `chkdsk_scan`
-   `defender_quick`
-   `flush_dns`
-   `ip_config`
-   `reliability`
-   `storage`
-   `taskmgr`
-   `disk_cleanup`

### Limitaciones conocidas

-   No hay métricas continuas en tiempo real.
-   No mide temperaturas CPU/GPU.
-   No realiza limpieza automática.
-   No incluye Registry Cleaner.
-   Historial solo de sesión, no SQLite.
-   Reporte HTML imprimible, no PDF nativo.
-   Checklists guardados en navegador.
-   No gestiona clientes ni inventario multi-equipo.
-   No tiene análisis avanzado de Event Logs/BSOD.
-   Los datos de discos dependen de hardware/drivers.
-   Battery Report es principalmente para laptops.
-   Requiere Python instalado.
-   Algunas operaciones requieren administrador.
-   Debe probarse en Windows real; no asumir que todo funciona en todos
    los equipos.

### Instalación v1.0

1.  Extraer ZIP.
2.  Instalar Python 3.10+ y añadirlo al PATH.
3.  Ejecutar `START-ARSNET.bat`.
4.  Abrir `http://127.0.0.1:8765` si no abre automáticamente.
5.  Mantener consola abierta.
6.  Para operaciones elevadas, cerrar la instancia normal y ejecutar
    `START-ARSNET-ADMIN.bat` como administrador.

## 11. Roadmap

### v1.1 --- Estabilización y seguridad

-   Probar comandos en Windows 10/11.
-   Mejorar errores y timeouts.
-   Mostrar progreso/estado.
-   Manejar salida JSON, texto y arrays.
-   Mejorar UAC y permisos.
-   Validar interpretación de resultados.
-   Auditoría en archivo local.
-   Mejorar navegación y accesibilidad.

### v1.5 --- Diagnóstico avanzado

-   Métricas completas.
-   SMART y alertas.
-   Event Log Analyzer.
-   Battery health.
-   BSOD diagnostics.
-   Before/After.
-   Reporte mejorado.

### v2.0 --- Professional Toolkit

-   SQLite.
-   PDF profesional con marca ARSNET.
-   Dashboard con gráficas.
-   Temperaturas CPU/GPU mediante proveedores compatibles.
-   Limpieza segura seleccionable.
-   Historial por equipo.
-   Perfil técnico/cliente.
-   Diagnósticos automatizados.
-   Recomendaciones basadas en evidencia.
-   Instalador Windows.

## 12. Reglas para continuar en otro chat

-   Continuar desde ARSNET PC Maintenance Toolkit v1.0.
-   Revisar el ZIP y el código antes de modificar.
-   No reconstruir desde cero sin necesidad.
-   Mantener marca ARSNET y dark mode profesional.
-   Español principal y términos técnicos en inglés.
-   Priorizar seguridad, transparencia y trazabilidad.
-   No añadir Registry Cleaner automático.
-   No permitir comandos arbitrarios.
-   Separar diagnóstico, recomendación y reparación.
-   Confirmar acciones destructivas o que alteren el sistema.
-   Probar en Windows real.
-   Documentar funciones, permisos, limitaciones y resultados.
-   Entregar versiones empaquetadas y changelog.

## 13. Prompt para el siguiente chat

Copia este prompt junto con el ZIP de v1.0 y este documento:

> Vamos a continuar el desarrollo de **ARSNET PC Maintenance Toolkit**,
> una aplicación local profesional para mantenimiento, diagnóstico,
> limpieza, reparación y optimización de Windows 10/11.
>
> Adjunto el ZIP de v1.0 y el documento maestro de contexto. Primero
> analiza la estructura y el código existentes; no reconstruyas desde
> cero. Usa el documento como especificación funcional y roadmap.
>
> Quiero evolucionar hacia una versión robusta, segura y profesional.
> Conserva identidad ARSNET, interfaz dark mode, español con términos
> técnicos en inglés y arquitectura local Python + HTML/CSS/JavaScript +
> PowerShell, salvo que justifiques una mejora.
>
> Antes de modificar archivos, identifica qué está implementado, qué
> funciona, qué tiene limitaciones y qué conviene corregir. Prioriza
> estabilización y seguridad de v1.0 antes de añadir funcionalidades
> grandes. No incluyas limpiadores automáticos del registro ni ejecución
> arbitraria de comandos. Entrega cambios probados, documentados y
> empaquetados.

------------------------------------------------------------------------

**Fin del documento maestro.**
