# Marea

Optimizador de PC para Windows, hecho en español. Revisa los programas instalados, libera espacio,
cuida los controladores y prepara el equipo para jugar. **Nada se cambia sin tu permiso.**

> Estado: en desarrollo. Úsalo bajo tu propia responsabilidad. Antes de cambios importantes,
> Marea crea un punto de restauración de Windows.

## Qué hace

- **Aplicaciones:** muestra qué programas se pueden quitar o dejar de arrancar solos, y los desinstala si tú lo confirmas.
- **Limpieza:** archivos temporales y caché, con nada marcado por defecto y una explicación de cada cosa.
- **Controladores:** muestra los dispositivos sin controlador, respalda los que tienes y limpia copias viejas. Funciona también en Windows sin Windows Update.
- **Reparar:** soluciones de un clic (sonido, internet, pantalla, dispositivos).
- **Aligerar Windows:** quita apps de fábrica y desactiva servicios que no uses, con botón para deshacer.
- **Juegos:** lista tus juegos y, al abrirlos, deja lo demás en segundo plano sin cerrar nada.

## Instalar

Descarga `Instalar Marea.exe` desde la sección *Releases* y ábrelo. Para quitarlo:
Configuración > Aplicaciones > Marea > Desinstalar.

## Compilar

```
pip install ziglang
python installer/build.py
```

El instalador queda en `dist/Instalar Marea.exe`. El programa está en `src/Marea.ps1` (Windows PowerShell 5.1).

## Privacidad

Marea no envía información a ningún servidor. Solo hace una prueba de conexión a Microsoft
(`msftconnecttest.com`) cuando tú usas "No tengo internet", y abre en tu navegador los enlaces
que tú pulsas (sitios de NVIDIA, AMD, Intel y el catálogo de Microsoft Update).

## Política de firma de código

Los instaladores publicados en *Releases* se compilan desde este repositorio con GitHub Actions.
Cuando el proyecto sea aprobado: *Free code signing provided by [SignPath.io](https://signpath.io), certificate by [SignPath Foundation](https://signpath.org).*

## Licencia

Ver el archivo `LICENSE`.
