# ARSNET PC Maintenance Toolkit

Consola local para mantener, diagnosticar y reparar Windows 10 y 11. Está hecha en PowerShell 5.1 y HTML, sin
dependencias, y funciona desde un USB sin instalar nada. Versión actual: **2.0.0**.

## Carpetas

| Carpeta | Contenido |
|---|---|
| [`toolkit/`](toolkit/) | El programa, tal como va dentro del ZIP. Empieza por [`toolkit/README.md`](toolkit/README.md) |
| [`docs/`](docs/) | [Guía de uso](docs/Guia_de_uso.md) para personas sin conocimientos técnicos, [resumen maestro v2.0](docs/Resumen_Maestro_v2.0.md) y la especificación original |
| [`build/`](build/) | `Build-Release.ps1` (pruebas, manifiesto, ZIP y SHA256), `Normalize-Files.ps1` y `New-Icon.ps1` |
| [`tests/`](tests/) | Pruebas automáticas (`Run-Tests.ps1`) |
| [`dist/`](dist/) | El ZIP de cada versión entregada y `SHA256SUMS.txt` |

## Usarlo

1. Descarga el ZIP más reciente de [`dist/`](dist/) y comprueba su SHA256 con `SHA256SUMS.txt`.
2. Extráelo y ejecuta `START-ARSNET.bat` (o `START-ARSNET-ADMIN.bat` para reparar).

## Compilar una versión

1. Cambia `toolkit/VERSION`.
2. Añade la entrada de esa versión en [`toolkit/CHANGELOG.md`](toolkit/CHANGELOG.md), con su fecha. El build no
   empaqueta una versión sin entrada.
3. Ejecuta:

```powershell
.\build\Build-Release.ps1
```

El build pasa todas las pruebas, genera `MANIFEST.json`, crea el ZIP en `dist/` y actualiza `SHA256SUMS.txt`. Si una
prueba falla, no crea el ZIP.

## Más información

- [Seguridad](toolkit/SECURITY.md)
- [Pruebas y matriz de Windows probados](toolkit/TESTING.md)
- [Historial de versiones](toolkit/CHANGELOG.md)
