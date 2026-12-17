# X04G Remote

**Control remoto para Android con infrarrojos, radiofrecuencia y widgets de un toque.** Busca un mando en el catálogo sin conexión, adapta sus teclas o aprende las de tu propio mando con un L20.

[**Descargar APK para Android**](https://github.com/cxaran/X04G-Remote/releases/latest) · [Guía de uso](docs/guia.md) · [Puente HTTPS](puente/README.md) · [Compilación y pruebas](docs/compilar.md)

<p align="center">
  <img src="docs/img/mando.png" width="30%" alt="Mando de televisión con cruceta, volumen y canales">
  <img src="docs/img/catalogo.png" width="30%" alt="Catálogo de controles, categorías y buscador por marca y modelo">
  <img src="docs/img/redes.png" width="30%" alt="Preferencias de redes locales y conexión alternativa">
</p>

## Qué necesitas

| Función | Equipo |
| --- | --- |
| Buscar perfiles, crear mandos y preparar widgets | Android 8.0 o posterior |
| Enviar una tecla de infrarrojos | Un teléfono con emisor IR compatible o un L20 vinculado |
| Aprender IR, aprender y enviar radiofrecuencia | Un L20 compatible con el protocolo local Tuya 3.3 y, para aprender, el mando original |
| Usar el L20 fuera de casa | Un servidor Linux propio con el [puente opcional](puente/README.md) y una dirección HTTPS |

El catálogo incluye **5,226 perfiles IR con 226,466 teclas** y **53 fichas de radiofrecuencia**. Cada ficha RF sirve para organizar las funciones de un mando que debes aprender. El teléfono por sí solo no emite una orden de radio a 433.92 MHz. La compatibilidad depende del emisor y del receptor.

## Primer mando en un minuto

1. Descarga el archivo APK de [Releases](https://github.com/cxaran/X04G-Remote/releases/latest) e instálalo. La edición pública usa el identificador `mx.x04g.remote.community`.
2. Abre **Catálogo → Infrarrojo** y busca el modelo del equipo. Puedes explorar `LG 32LF650V` como ejemplo.
3. Marca las funciones que quieras y pulsa **Guardar control**. Guardar un perfil no envía señales.
4. Si tu teléfono tiene emisor IR y el equipo coincide con el perfil, prueba una tecla como **Volumen −**. Para usar un L20, abre **Dispositivos → Vincular L20** y proporciona el ID y la clave local de tu propio dispositivo.

## En casa y fuera de casa

En **Dispositivos → Redes de conexión** puedes añadir varios nombres de WiFi, buscar el L20 o verificar su IP manualmente. La app intenta la conexión directa en casa. Si activas la ruta alternativa, puedes usar tu propio servidor desde otra red o con datos móviles. La dirección se guarda después de comprobar una respuesta del L20.

> **Atención al usar accesos físicos.** Una pulsación del widget puede ejecutar una orden sin confirmación adicional. Verifica que el recorrido esté despejado. Un acuse del L20 no indica la posición del portón. Para comprobar la red utiliza **Probar ruta alternativa**.

## Proyecto

- [Guía de uso y compatibilidad](docs/guia.md)
- [Privacidad, datos locales y permisos](docs/privacidad.md)
- [Puente para Linux y configurador de primera instalación](puente/README.md)
- [Compilación del APK y verificación](docs/compilar.md)
- [Pruebas de transporte sin hardware](qa/README.md)
- [Catálogo, fuentes originales y licencias](docs/catalogo.md)

Para reportar un problema, indica la versión de Android, el modelo del equipo y los pasos para reproducirlo. Omite claves, identificadores, capturas de señales, nombres de WiFi y archivos de respaldo.
