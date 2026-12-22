# Ome

**Tus apps de Android, como apps de Mac.** Abre cualquier app del teléfono en su propia ventana de Mac, con su
ícono en el Dock y en ⌘Tab, y úsala con tu teclado, mouse y portapapeles. Sin tomar el teléfono, sin reflejar toda
la pantalla.

Conecta el teléfono una vez y las apps que no tienen versión para Mac quedan junto a tus apps de Mac. La pantalla del
teléfono queda libre mientras corren.

[English](README.md)

![Abrir Google Play desde el lanzador e instalar una app, en su propia ventana de Mac](.github/media/ome-demo.gif)

![Google Maps en una ventana de Mac, con YouTube Music, YouTube, Galaxy Store y Google Play a un lado en Stage Manager](.github/media/apps-side-by-side.png)

<p>
  <img src=".github/media/google-play.png" width="58%" alt="Google Play en una ventana de Mac">
  <img src=".github/media/youtube-music.png" width="38%" alt="YouTube Music en una ventana de Mac, en modo oscuro">
</p>

<img src=".github/media/notifications.png" width="358" alt="Notificaciones de Calendar, Gmail y Tasks del teléfono en el Centro de notificaciones de macOS">

## Qué hace

- **Una ventana por app.** Cada app de Android se vuelve una pequeña app de Mac (en `~/Applications/Ome`) que se abre
  en su propia pantalla virtual del teléfono. ⌘Q, ⌘W, pantalla completa, cambiar el tamaño y regresar con ⌘[.
- **Las apps abren sus propias ventanas.** Cuando una app abre otra (un enlace en el navegador, "Abrir" después de
  instalar un APK), la nueva tiene su propia ventana en lugar de ocupar la primera.
- **Suelta archivos sobre una app** para mandarlos al teléfono.
- **Notificaciones.** Las notificaciones del teléfono llegan como notificaciones de macOS; al hacer clic se abre su app.
- **Lanzador.** ⌃⌥Espacio busca y abre cualquier app del teléfono. Clic derecho en una app para silenciarla, forzar
  su cierre, reiniciarla, borrar sus datos o desinstalarla.
- **El sonido** sale por la Mac, o por el teléfono mientras tenga una bocina o audífonos conectados.
- **Portapapeles y volumen** pasan por la Mac.

## Limitaciones

- Las apps que protegen su pantalla, como Netflix, algunos bancos y algunas pantallas de inicio de sesión, se ven en
  negro. Android las oculta de cualquier captura y Ome no lo evita.
- Por ahora solo se ha probado en teléfonos Samsung. Si funciona, o no, en el tuyo,
  [abre un issue](../../issues/new/choose).

## Requisitos

- macOS 14 o superior.
- Un teléfono con Android 12 o superior, con la depuración USB activada y la Mac autorizada. En teléfonos Xiaomi,
  Redmi y POCO activa también **Depuración USB (ajustes de seguridad)**; sin eso, el teclado y los clics no llegan al
  teléfono.
- `adb` viene dentro de Ome. Si ya hay uno instalado (Homebrew o el SDK de Android), Ome usa ese.

## Instalar

1. Descarga `Ome-<versión>.zip` de [Releases](../../releases) y descomprímelo.
2. Mueve `Ome.app` a `/Applications` y ábrela.
3. Ome no está notarizada, así que macOS dice que no puede verificarla. Cierra ese aviso, abre **Ajustes del Sistema ›
   Privacidad y seguridad**, baja hasta el final y haz clic en **Abrir de todos modos**. Si prefieres la Terminal:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Ome.app
   ```

4. Abre Ome de nuevo. Aparece un ícono de teléfono en la barra de menús, y **Configurar** guía para conectar el teléfono,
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

La GPL cubre el código, no el nombre ni el ícono: una copia modificada tiene que usar otro nombre y otro ícono.
