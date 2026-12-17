# Prueba JVM de transporte L20

Usa JDK 17 o posterior y un JAR local de org.json (probado con org.json:json:20250517). Los paquetes y las señales son sintéticos. Las lecturas y escrituras utilizan flujos de memoria. No se necesita un dispositivo ni un perfil.

Desde la carpeta del proyecto en PowerShell, ajusta la ruta al JAR.

```powershell
$jar = 'C:\ruta\a\json.jar'
javac -encoding UTF-8 -cp $jar -d build\qa android\app\src\main\java\mx\x04g\remote\L20.java qa\TransportTest.java
java -cp "build\qa;$jar" mx.x04g.remote.TransportTest
```

La prueba cubre la selección local y el reconocimiento del dispositivo, el formato de captura RF v2, los pulsos IR, el filtrado por modalidad, la correlación de acuses, las tramas fragmentadas, el control de errores y la salida del aprendizaje al cancelar. Un acuse válido solo demuestra que el módulo respondió a la solicitud. No acredita movimiento ni recepción óptica o de radio.

El vector de regresión utiliza el identificador de ejemplo y la clave ficticia de la prueba, la fecha Unix 1717171717 y las secuencias 1 y 2. Se cotejaron los bytes de consulta y control con el codificador de Windows. El ejemplo incluye una barra en Base64 y conserva una sola orden con cuatro repeticiones internas. La prueba comprueba también que un mando configurado con una repetición conserva ese ajuste.

El caso de widget verifica un plazo reducido para buscar la IP en caché. Si el plazo ya se agotó no se abre una conexión. En todos los casos un acuse perdido o dañado deja el estado como incierto y no se retransmite la orden.

## Laboratorio RF 0.6

El ensayo de solo escucha usa flujos en memoria para distinguir los cinco tipos de respuesta posibles del receptor. Comprueba la salida del modo de aprendizaje en caso de trama, error, cancelación y plazo agotado. La lista de escrituras permitidas en este modo solo contiene inicio y salida del aprendizaje. Se rechazan acuses de otras secuencias, errores de envío y mensajes de consulta cuya clave o contenido no se puedan validar.

Los ensayos de Flutter comparan los ocho perfiles, la cancelación, el modo sin NFC, accesibilidad de texto ampliado y la separación entre el canal de pruebas y el de mandos.

## Infrarrojo en Android 0.7

La prueba de frecuencia se ejecuta en la JVM, sin Android ni conexión. Usa PowerShell, JDK 21 y Python 3. Los argumentos opcionales representan el número de teclas por frecuencia.

~~~powershell
javac -encoding UTF-8 -d build\qa android\app\src\main\java\mx\x04g\remote\IrCarrier.java qa\IrCarrierTest.java
$hist = python -B -c "import sqlite3,json,collections; c=collections.Counter(hz for (s,) in sqlite3.connect('file:catalog/remotes.db?mode=ro&immutable=1',uri=True).execute('select labels from keys') for _,hz in json.loads(s) if hz); [print(f'{k}:{v}') for k,v in sorted(c.items())]"
java -cp build\qa mx.x04g.remote.IrCarrierTest @hist
flutter test test/catalog_test.dart test/flows_test.dart
~~~

Con el catálogo distribuido se esperan 438 comprobaciones JVM, incluidas las 19 frecuencias distintas. Se prueban intervalos, extremos, empates, límites del 1 % y el 6 %, permisos de prueba puntuales y cambios de capacidad. Flutter simula los datos de Android, los emisores recordados, la elección explícita de una prueba y el guardado de los valores originales. Estas pruebas no emiten luz ni radio.

## Redes de conexión y URL remota 0.9

En PowerShell, con el mismo JAR de JSON de la prueba de transporte y JDK 21, desde la raíz del proyecto se ejecutan las comprobaciones sin red con estos comandos.

~~~powershell
$src = 'android\app\src\main\java\mx\x04g\remote'
javac -encoding UTF-8 -cp $jar -d build\qa "$src\L20.java" "$src\L20Route.java" "$src\BridgeClient.java" "$src\RemoteEndpoint.java" "$src\HomeNetworks.java" qa\RemoteEndpointTest.java qa\HomeNetworksTest.java qa\TransportTest.java qa\L20RouteTest.java qa\BridgeClientTest.java
java -cp "build\qa;$jar" mx.x04g.remote.TransportTest
java -cp "build\qa;$jar" mx.x04g.remote.L20RouteTest
java -cp "build\qa;$jar" mx.x04g.remote.BridgeClientTest
java -cp "build\qa;$jar" mx.x04g.remote.RemoteEndpointTest
java -cp "build\qa;$jar" mx.x04g.remote.HomeNetworksTest
python -B -m unittest discover -s puente -p "test_*.py"
~~~

El puente usa Python 3 y cryptography. Los archivos server.py y x04g-l20.service se incluyen en puente. La configuración privada del servicio se crea fuera del código fuente. El cliente deriva por HMAC-SHA256 dos claves diferentes de la clave local del L20 y del contexto de la conexión. El cuerpo y la respuesta usan AES-GCM con nonces aleatorios de 96 bits. La respuesta está ligada al nonce de la petición. El servidor reserva cada nonce antes de acceder al equipo y descarta solicitudes anteriores, fuera de plazo o sin autenticación. Un control necesita la secuencia siguiente a una consulta reciente. La selección y los envíos de prueba se simulan en memoria.

### Migración del servicio

La versión 0.9 usa un dominio configurable. El servicio acepta las peticiones de la 0.8 solamente en su dominio heredado o por bucle local. La configuración privada del servicio contiene request, response, legacy_host, ip, mac, request2, response2 y, de forma opcional, network. Los dos valores nuevos son claves independientes por dirección, codificadas en hexadecimal. Se derivan en el cliente mediante HMAC-SHA256 de la cadena UTF-8 X04G-L20-2|sentido|id, con sentido igual a request o response e id igual al identificador del perfil. La clave original no se guarda en el servidor. El dominio en minúsculas, sin puerto, se autentica como parte de los datos asociados de AES-GCM para la versión nueva.

Los nombres de red se procesan en el teléfono. Las pruebas con dobles del canal nativo cubren permisos, errores, guardado, cambios de red y el reintento seguro de una configuración fallida sin accionar ningún equipo.
