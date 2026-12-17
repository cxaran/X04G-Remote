# Privacidad y permisos

La app puede utilizarse con el emisor del teléfono y el catálogo incluido. El L20 y el servidor remoto son opcionales. Cada usuario administra su propio dispositivo y sus credenciales.

| Dato | Tratamiento |
| --- | --- |
| Biblioteca, ID y clave local del L20, redes de casa y dirección del servidor | Se almacenan cifrados en el dispositivo mediante una clave de Android Keystore. |
| IP local verificada, resumen de actividad y diseño de widgets | Se guardan en las preferencias privadas de la app, sin una segunda capa de cifrado. |
| Mandos y copias exportados | Se guardan en la ubicación elegida por el usuario. Se pueden abrir con la contraseña del archivo. |
| Tráfico del puente | El dominio configurado recibe solicitudes HTTPS con el contenido de la aplicación cifrado. El servicio local conserva su configuración, claves derivadas y marcas para evitar la repetición de solicitudes. El proveedor del túnel puede observar metadatos de conexión. |

## Permisos de Android

- El acceso a la red permite localizar el L20, verificarlo y, si lo decides, utilizar tu servidor. El catálogo funciona sin descargas.
- El acceso al WiFi y la ubicación precisa durante el uso permiten leer el nombre de la red conectada. La aplicación no solicita ubicación en segundo plano. Si el nombre está oculto, intenta verificar al L20 directamente en la red local.
- El permiso de infrarrojos permite enviar pulsos con el emisor del teléfono. El acceso NFC se utiliza en los perfiles experimentales compatibles.

La aplicación no configura la conexión a Internet del propio L20. Antes de compartir un archivo comprueba si contiene un mando o un perfil de vinculación. Quien tenga el perfil privado y su contraseña podrá intentar acceder al dispositivo. No publiques perfiles, señales, copias de la biblioteca ni la configuración del puente.

Para dejar de usar el servidor, desactiva **Ruta alternativa**. Para quitar la dirección del teléfono, abre **Dirección remota → Quitar dirección**. El servidor se administra por separado. Al borrar los datos de la app se pierde la biblioteca local. Guarda una copia antes de hacerlo.
