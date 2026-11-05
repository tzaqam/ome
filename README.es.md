# Ome

Tus apps de Android, como apps de Mac. Cada app del teléfono se abre en su propia ventana nativa de macOS, con su
ícono en el Dock y en ⌘Tab, y se usa con el teclado, el mouse y el portapapeles de la Mac. Pensado para darle una
segunda vida a un teléfono con la pantalla rota o que ya no es el principal, ahora que Samsung DeX for PC ya no existe.

[English](README.md)

## Qué hace

- **Una ventana por app.** Cada app de Android se vuelve una pequeña app de Mac (en `~/Applications/Ome`) que se abre
  en su propia pantalla virtual del teléfono. ⌘Q, ⌘W, pantalla completa, cambiar el tamaño y regresar con ⌘[.
- **Las apps abren sus propias ventanas.** Cuando una app abre otra (un enlace en el navegador, "Abrir" después de
  instalar un APK), la nueva tiene su propia ventana en lugar de ocupar la primera.
- **Suelta archivos sobre una app** para mandarlos al teléfono.
- **Notificaciones.** Las notificaciones del teléfono llegan como notificaciones de macOS; al hacer clic se abre su app.
- **Lanzador.** ⌃⌥Espacio busca y abre cualquier app del teléfono. Clic derecho en una app para silenciarla, forzar
  su cierre, reiniciarla, borrar sus datos o desinstalarla.
- **Audio, portapapeles y volumen** pasan por la Mac.

## Requisitos

- macOS 14 o superior.
- Un teléfono con Android 12 o superior, con la depuración USB activada y la Mac autorizada.
- `adb` viene dentro de Ome. Si ya hay uno instalado (Homebrew o el SDK de Android), Ome usa ese.

## Instalar

1. Descarga `Ome-<versión>.zip` de [Releases](../../releases) y descomprímelo.
2. Mueve `Ome.app` a `/Applications`.
3. Ome no está notarizada, así que macOS la bloquea la primera vez. Quítale la cuarentena:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Ome.app
   ```

4. Abre Ome. Aparece un ícono de teléfono en la barra de menús, y **Configurar** guía para conectar el teléfono,
   autorizar la Mac, la app de apoyo y los permisos de notificaciones.

Cada versión se firma de nuevo, así que macOS puede volver a pedir el permiso de notificaciones después de actualizar.

## Privacidad

Todo se queda entre tu Mac y tu teléfono, por el cable USB. Ome no tiene servidores, cuentas ni analíticas. Solo
se conecta a internet para buscar actualizaciones en GitHub, si lo aceptas, y no envía nada tuyo ni de tu teléfono.
La app de apoyo del teléfono lee las notificaciones y la lista de apps solo para mostrarlas en la Mac, y no las manda
a ningún otro lado.

## Cómo funciona

Ome ejecuta [scrcpy-server](https://github.com/Genymobile/scrcpy) en el teléfono y crea una pantalla virtual por
ventana, así cada app corre al tamaño de su ventana y la pantalla del teléfono queda libre. Una pequeña app de apoyo
en el teléfono (que Ome instala con `adb`) manda las notificaciones, la lista de apps con sus íconos y los cambios de
volumen. La parte de la Mac está hecha en Swift y AppKit; el video se decodifica con VideoToolbox.

## Compilar

```bash
scripts/fetch-scrcpy-server.sh
swift build
swift test
scripts/build-app.sh          # build/Ome.app, con el APK de la app de apoyo dentro
open build/Ome.app
```

Compilar la app de apoyo necesita el SDK de Android en `~/Library/Android/sdk` y JDK 17. Las compilaciones de
desarrollo la firman con la llave de depuración de `android/app`; esa llave es pública y nunca firma una versión
publicada.

Para pruebas rápidas con un teléfono conectado:

```bash
swift run ome-dev devices
swift run ome-dev apps
swift run ome-dev open com.android.settings
```

## Licencia

GPL-3.0. Incluye [Sparkle](https://sparkle-project.org) (MIT) y [scrcpy-server](https://github.com/Genymobile/scrcpy)
(Apache 2.0) sin modificar. Incluye `adb` de Android SDK Platform-Tools de Google, sin modificar. Todas las licencias
y avisos están en `Ome.app/Contents/Resources`. Android es una marca de Google LLC; Ome no está afiliada a Google ni a
Samsung.
