# Carpeta tools\ — herramientas opcionales de terceros

ARSNET **no incluye ni descarga** herramientas de terceros. Si quieres usarlas desde
*Herramientas externas*, descárgalas tú desde la web oficial y cópialas aquí. Puedes ponerlas sueltas o
en una subcarpeta con el nombre de la herramienta:

```
tools\
├── tools.json                      catálogo (no lo edites salvo que sepas lo que haces)
├── Autoruns64.exe                  o Autoruns\Autoruns64.exe
├── procexp64.exe
├── tcpview64.exe
├── CrystalDiskInfo\DiskInfo64.exe  (edición portable)
├── HWiNFO\HWiNFO64.exe             (edición portable)
├── LibreHardwareMonitor\LibreHardwareMonitor.exe
└── BlueScreenView\BlueScreenView.exe
```

## Cómo decide ARSNET si una herramienta se puede abrir

1. **Firma digital válida** (Authenticode) → se abre directamente. Si el catálogo indica el editor esperado
   (por ejemplo *Microsoft Corporation* para Sysinternals), la firma tiene que ser de ese editor.
2. **Sin firma** (o firmada por otro editor) → ARSNET muestra su **SHA256**. Compáralo con el que publica el
   fabricante (o calcula el del archivo que descargaste) y apruébalo **una vez**. La aprobación se guarda en
   `data\tools-trusted.json` y queda en la auditoría.
3. **El archivo cambia** (SHA256 distinto del aprobado) → se bloquea hasta que lo apruebes de nuevo.
4. **Firma que no coincide con el contenido** (archivo alterado) → bloqueado; no se puede aprobar.

ARSNET abre la herramienta sin argumentos. Si ARSNET se ejecuta como administrador, la herramienta también
(Autoruns, HWiNFO y LibreHardwareMonitor lo necesitan para ver todo). Los cambios que hagas dentro de una
herramienta son manuales: documéntalos en las observaciones de la sesión.

Comprobar el SHA256 de un archivo en PowerShell:

```powershell
Get-FileHash -Algorithm SHA256 ".\tools\Autoruns64.exe"
```

## Temperaturas

Con **LibreHardwareMonitor** abierto (mejor con ARSNET como administrador), *Diagnóstico > Temperaturas* lee
sus sensores de CPU, GPU y discos. Usa una versión actual: las antiguas instalan el driver WinRing0, que
Microsoft Defender marca como vulnerable. ARSNET nunca desactiva el antivirus para usar una herramienta.
