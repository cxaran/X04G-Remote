# Compilar y comprobar la aplicación

El proyecto se probó con Flutter 3.50.3, JDK 21, Android SDK 36, Build Tools 36.0.0 y NDK 28.2.13676358. El catálogo viene compilado. No se necesitan credenciales del L20 ni acceso a un servidor para construir la app.

## Desarrollo

Desde la raíz del repositorio, configura el entorno Android de Flutter y ejecuta lo siguiente.

~~~sh
flutter pub get
flutter analyze lib test
flutter test
flutter run
~~~

La variante de depuración usa el sufijo `.debug`. La variante de publicación usa `mx.x04g.remote.community`.

## APK de publicación

~~~sh
flutter build apk --release
~~~

El proyecto genera un APK **sin firmar** para que cada distribuidor use su propio certificado. Con los ejecutables de Android Build Tools en el PATH, sustituye las rutas por las de tu almacén de claves y elige el alias correspondiente. Los comandos piden la contraseña de forma interactiva.

~~~sh
zipalign -c -P 16 4 build/app/outputs/flutter-apk/app-release.apk
apksigner sign --ks /ruta/privada/firma.p12 --ks-key-alias release --out X04G-Remote.apk build/app/outputs/flutter-apk/app-release.apk
apksigner verify --verbose --print-certs X04G-Remote.apk
python tools/verify_catalog.py X04G-Remote.apk
~~~

Conserva el certificado de firma y la clave privada fuera del repositorio. Para instalar una compilación distinta junto a la edición de GitHub cambia el identificador de aplicación o utiliza la variante de depuración.

## Verificación

- [Pruebas JVM](../qa/README.md) para el protocolo local, las rutas, los emisores y la validación de entradas.
- [Catálogo y reconstrucción](catalogo.md) con Python 3.11 o posterior.
- [Puente Linux](../puente/README.md) con pruebas en memoria.

Las pruebas de software comprueban los mensajes y la lógica de selección. La respuesta de los aparatos depende de sus emisores, protocolos y condiciones físicas.
