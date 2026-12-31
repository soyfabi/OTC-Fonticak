# Voz de Fonticak para Windows x64

## Para probar en este equipo

Con auriculares, abre Probar-voz.cmd en esta carpeta. Se preparan dos copias de prueba del mismo ejecutable y dos perfiles aislados. Aparecen dos ventanas con el panel Voice Chat antes del login. No inicies sesión en el juego en estas copias. Usa Insert en la primera ventana, suelta, cambia a la segunda y repite. Prueba Mute mic, mantén Insert y cambia de ventana. La transmisión debe detenerse. Al probar en una misma PC la salida de la otra ventana se escucha por el mismo dispositivo. Evita altavoces y baja el volumen antes de probar.

Los tokens de prueba duran 15 minutos. Cierra las dos ventanas al terminar. El servidor de prueba se detiene al cerrar ambas. Se usa Node 22 o superior solo en la estación de desarrollo. Si la aplicación no muestra el panel, revisa el registro en build/voice/manual. No distribuyas esta carpeta de pruebas.

## Paquete para jugadores

Distribuye únicamente dist/fonticak-voice-x64.zip. Extraer la carpeta completa y ejecutar otclient_dx_x64_voice.exe. No hacen falta Node, Mumble ni navegador en el PC del jugador. Windows debe permitir el uso del micrófono por aplicaciones de escritorio. El paquete incluye las DLL de LiveKit y el runtime de MSVC dentro de voice. Windows N puede requerir Media Feature Pack por las dependencias MFPlat y MFReadWrite del cliente base.

El botón de audio del panel principal abre Voice Chat. Se une automáticamente tras recibir autorización de TFS. En General Hotkeys busca Push to Talk y cambia Insert por otra tecla de teclado. Mute mic persiste entre sesiones. Close oculta la ventana y Leave desconecta la voz. Leave group devuelve al canal de servidor. Para invitar o expulsar, escribe el nombre exacto y usa Invite o Kick.

## Compilación

Se usa vc18/otclient.vcxproj, VS 2026 v145, DirectX|x64, C++23 y x64-windows-static. Desde Developer PowerShell, en la raíz del cliente con el vcpkg del proyecto preparado:

    msbuild vc18/otclient.vcxproj /p:Configuration=DirectX /p:Platform=x64 /p:PreferredToolArchitecture=x64 /p:TargetName=otclient_dx_x64_voice
    ./tools/voice/package.ps1 -Executable otclient_dx_x64_voice.exe -Name fonticak-voice-release

Usa un nombre nuevo para cada paquete. El script evita sobrescribir distribuciones existentes. El ZIP contiene los recursos sin cifrar del proyecto, no el formato de client.pak de otras ramas.

El target BuildLiveKitVoice descarga el SDK oficial 1.15.0 para Windows x64, verifica el SHA-256 y compila la DLL aislada con /MD. El cliente usa /MT y carga la DLL opcional desde su directorio de instalación. Solo se intercambian datos simples. El SDK estándar incluye PlatformAudio con captura, cancelación de eco y salida por el dispositivo predeterminado. No se necesita la variante capture con GStreamer. OpenAL continúa reproduciendo los sonidos del juego. Sin DLL el juego sigue arrancando. No se implementó Win32 ni la ruta CMake.

## Verificación de desarrollo

    ./tools/voice/test.ps1
    ./tools/voice/test.ps1 -Manual

El primer comando prepara una DLL solo de prueba con fuentes sintéticas. Levanta LiveKit Server 1.14.1 de bucle local, ejecuta dos procesos reales del cliente, mide tramas no silenciosas antes y después de reiniciar el servidor y comprueba silencio al soltar o perder el foco simulado. El segundo prepara la prueba de auriculares y usa la DLL normal. El SDK y el SFU están fijados por versión y hash. No se graba audio.

El backend de producción se configura en el repositorio TFS, tools/voice/README.md. El cliente normal consume permisos efímeros en memoria por el mensaje extendido 155. Para pruebas independientes el lanzador inyecta FONTICAK_VOICE_URL y FONTICAK_VOICE_TOKEN solo al proceso hijo. No introduzcas claves de firma en el cliente.
