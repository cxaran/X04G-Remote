# Puente privado de X04G para Linux

El puente permite que la app Android consulte y controle un L20 desde otra red. En casa, X04G puede comunicarse directamente con el dispositivo. Fuera de casa usa HTTPS hacia el puente y este abre una conexión local al mismo L20. Puedes comprobar ambos caminos sin emitir IR ni radio.

## Antes de empezar

- Usa un servidor Linux de confianza conectado al mismo segmento de red que el L20. Debe poder llegar al equipo por TCP 6668 y consultar su MAC en `/proc/net/arp`. Una red de invitados con aislamiento o un contenedor detrás de NAT pueden impedir esa comprobación.
- Necesitas Python 3.11 o posterior, SQLite, el paquete `cryptography` y, para la unidad incluida, una sesión de usuario de systemd. Ejecuta los pasos con la cuenta que alojará el servicio.
- Ten a mano el dominio HTTPS que administras, la subred de casa, la IPv4 y la MAC del L20, su ID y su clave local de 16 bytes. Utiliza el mismo perfil que en Android. Las claves de WiFi y de tu cuenta de domótica no sirven aquí.
- Reserva la IP del L20 en el DHCP del router si puedes. El puente también puede encontrar un cambio de IP cuando la nueva dirección ya figura en la tabla ARP de Linux.

## Primera instalación

Desde la carpeta `puente`, comprueba las dependencias del intérprete de la unidad y ejecuta las pruebas con datos ficticios.

~~~sh
/usr/bin/python3 -I -B -c 'import sqlite3, cryptography; print(cryptography.__version__)'
/usr/bin/python3 -B -m unittest -v test_server test_configure
~~~

Si falta `cryptography`, instala el paquete para el Python del sistema con el gestor de tu distribución. La unidad usa `/usr/bin/python3 -I`. Si usas un entorno virtual, ajusta `ExecStart` para utilizar su intérprete.

### Crear la configuración

En una terminal privada del servidor ejecuta el configurador sin argumentos.

~~~sh
/usr/bin/python3 -I -B configure.py
~~~

1. Introduce la subred privada en formato CIDR. Para una red como `10.20.30.0/24`, la IP del equipo podría ser `10.20.30.42`. Se admiten subredes dentro de los bloques privados RFC 1918 con direcciones de host utilizables.
2. Escribe la IP y la MAC del L20. La MAC consta de seis pares hexadecimales separados por dos puntos.
3. Introduce solo el nombre DNS del puente, por ejemplo `control.example`. Sustituye el ejemplo por tu propio dominio. Omite el esquema, la ruta y el puerto.
4. Introduce el ID del dispositivo, la clave local y su confirmación. Los tres campos se leen con la entrada oculta. Si la terminal no permite ocultarlos, el proceso se cancela.

El configurador crea `~/.local/share/x04g-l20/` con permisos `0700` y publica `config.json` con permisos `0600`. Guarda la dirección, la MAC, el dominio para clientes antiguos y cuatro claves derivadas. El ID y la clave local original se usan en memoria. **Protege el archivo como una credencial.** Evita incluirlo en Git, capturas, incidencias o respaldos sin cifrar.

El instalador se detiene si ya existe una configuración. No inicia ni reinicia servicios. Para la LAN predeterminada `192.168.0.0/24` conserva el formato de siete campos de la versión 0.9.0. Para otras LAN añade el campo `network`, que requiere un servidor 0.9.1 o posterior con soporte de CIDR configurable.

### Instalar e iniciar el servicio

Los siguientes comandos copian el código y la unidad de usuario. El último inicia el servicio de forma explícita.

~~~sh
install -m 0600 server.py "$HOME/.local/share/x04g-l20/server.py"
mkdir -p "$HOME/.config/systemd/user"
install -m 0644 x04g-l20.service "$HOME/.config/systemd/user/x04g-l20.service"
systemctl --user daemon-reload
systemctl --user start x04g-l20.service
~~~

Comprueba el estado con `systemctl --user status x04g-l20.service`. Para detenerlo, ejecuta `systemctl --user stop x04g-l20.service`. Si quieres iniciarlo al arrancar la sesión de usuario, ejecuta `systemctl --user enable x04g-l20.service`. Si debe permanecer disponible sin una sesión abierta, revisa con el administrador del servidor la persistencia de los servicios de usuario.

## Configurar HTTPS

El servicio escucha únicamente en `127.0.0.1:18724`. Configura en el mismo servidor un túnel HTTPS o un proxy inverso con certificado válido para tu dominio. Mantén privados el puerto de origen y el puerto TCP del L20.

| Parámetro | Valor esperado |
| --- | --- |
| Dirección pública de ejemplo | `https://control.example/v1/l20` |
| Origen privado | `http://127.0.0.1:18724` |
| Método y ruta al origen | `POST /v1/l20` sobre HTTP/1.1 |
| Encabezado `Host` | Dominio público solicitado por Android |
| Cuerpo | `application/octet-stream` con `Content-Length` y sin compresión |
| Comportamiento | Sin caché, redirecciones, reintentos de POST ni transferencia por fragmentos |

Si usas Cloudflare Tunnel, crea una ruta de aplicación independiente al origen indicado, conserva el `Host` público y comprueba que el conector entrega `Content-Length`. Si reenvía `Transfer-Encoding: chunked`, desactiva esa modalidad para el origen. Un inicio de sesión web interactivo o un desafío HTML interrumpen las solicitudes de la app.

Los clientes 0.9 usan el protocolo v2 sobre la misma ruta `/v1/l20`. Cada petición autentica el nombre DNS que figura en `Host`. Al añadir otro dominio válido, dirige el nuevo nombre al mismo servicio y actualiza la dirección en Android. El proceso puede seguir funcionando. Los clientes 0.8 usan las claves v1 vinculadas al nombre original de `legacy_host`.

## Verificar sin accionar el equipo

1. En Android, vincula el perfil del L20 si hace falta. En **Dispositivos → Redes de conexión** añade y guarda los nombres de las redes WiFi de casa.
2. En **Dirección remota** introduce tu URL HTTPS pública y pulsa **Probar y guardar**. El puerto de la URL corresponde al acceso HTTPS exterior. La prueba solo consulta el estado.
3. Activa **Ruta alternativa**. Comprueba **L20 · Local** en el WiFi de casa y **L20 · Remoto** con WiFi apagado y datos móviles activos. Vuelve al WiFi y verifica que recupera la conexión local.
4. Si necesitas revisar únicamente el puente, usa **Probar ruta alternativa**. No hace falta pulsar ningún botón de mando ni widget.

### Si la conexión falla

| Síntoma | Qué revisar |
| --- | --- |
| El navegador devuelve `404` | Es esperable. El servicio solo responde a solicitudes válidas de la app. |
| Android recibe `404` | Revisa el perfil vinculado, el dominio, la ruta del túnel, el `Host` recibido y el envío de `Content-Length`. |
| El puente indica que el L20 está desconectado | Comprueba su IP, MAC, subred y acceso local desde Linux. Un router intermedio puede ocultar la MAC del equipo. |
| Error de reloj | Activa la sincronización horaria en ambos extremos. Se admiten hasta 90 segundos de diferencia. |
| Resultado incierto tras una pulsación | Comprueba físicamente el equipo antes de volver a pulsar. Una pérdida de respuesta no demuestra que la orden haya fallado. |

El puente reserva en `replay.sqlite3` identificadores de solicitudes para rechazar duplicados incluso tras reiniciarse. No borres ese archivo durante el uso normal. La validación de la respuesta cifrada del L20 se completa en el teléfono.
