# Guía de X04G Remote para Android

## Vincular un emisor

El catálogo y los mandos del teléfono pueden utilizarse sin cuenta. Si Android dispone de un emisor IR compatible, aparecerá en **Dispositivos → Infrarrojo del teléfono**. Para aprender señales o utilizar la radio necesitas un L20 compatible.

1. Conecta el teléfono y tu L20 a la misma red. En **Dispositivos → Vincular L20**, introduce el identificador de dispositivo y su clave local de 16 bytes. Si ya tienes un perfil X04G cifrado, también puedes abrirlo con **Abrir archivo local**. El proyecto no incluye un perfil de ejemplo utilizable.
2. Pulsa **Buscar en la red**. La app escucha anuncios en UDP 6667 y verifica la respuesta cifrada en TCP 6668 antes de guardar una dirección privada. Si el WiFi bloquea anuncios, usa **Comprobar IP local**. Una red de invitados con aislamiento puede impedir ambos métodos.
3. Para aprender una tecla, abre un control, pulsa **Aprender botón** y elige infrarrojo o radio. Espera al indicador de escucha y acciona tu mando original. Revisa el nombre de la tecla y los parámetros antes de guardarla.
4. Para probar un perfil IR, usa el selector de emisor del mando. Puedes elegir el teléfono, el L20 o decidir en cada envío.

Usa únicamente equipos que tengas permiso de controlar. Algunos mandos de código cambiante requieren el procedimiento de vinculación del fabricante. Guardar una señal no garantiza su reproducción.

## Buscar un control sin Internet

Abre **Catálogo** en la barra inferior o pulsa **+ → Buscar en el catálogo** en Mis controles. Elige **Infrarrojo** o **Radio RF**. Puedes buscar por marca y modelo, escribir solo parte del nombre o filtrar por categoría y marca. La búsqueda ignora las mayúsculas, las tildes y los guiones. Al volver de una ficha se mantienen los resultados. Usa **Limpiar filtros** para empezar de nuevo. El icono de información de Catálogo muestra las fuentes y las licencias.

### Infrarrojo

1. Elige un equipo. Por ejemplo, busca **Samsung AA59-00484A** para abrir un mando de TV de 49 teclas. Si desconoces el modelo, filtra por tipo de equipo y fabricante y compara los perfiles disponibles.
2. Para comprobar la compatibilidad, usa **Probar** en una función sencilla, como bajar el volumen. Elige el teléfono o el L20. La elección envía esa tecla una vez. Abrir, marcar o guardar una ficha no transmite nada. Puedes guardar sin tener conectado un emisor.
3. Quita las marcas de las teclas que no uses. Cada mando admite hasta 100 teclas. Si un perfil contiene más de 100, se seleccionan 12 al principio. Puedes quitar la selección completa y buscar, por ejemplo, **Frío 24**. El filtro de texto conserva tu selección previa. **Elegidas** permite revisarla.
4. Pulsa **Guardar control**, cambia el nombre si quieres y pulsa **Guardar**. Se abre el mando nuevo. La pestaña **Teclado** en mandos de TV con muchas funciones reúne las teclas adicionales. Cuando están disponibles los diez dígitos, aparecen en orden numérico. Vuelve a **Mando** para acceder a la cruceta y al volumen.
5. Puedes recordar el emisor con el selector del mando. La app conserva la frecuencia original y resuelve la frecuencia de emisión al usar el teléfono. Los perfiles de Broadlink sin portadora explícita utilizan 38 kHz nominales. El L20 gestiona su propia portadora.

Hay 5,226 perfiles y 226,466 teclas IR en total. Los perfiles pueden referirse a una serie, un código de mando o un grupo de equipos. No equivalen a 5,226 modelos físicos verificados. Si un perfil no funciona, prueba otra variante o aprende la señal del mando original.

### Radiofrecuencia

1. Busca el modelo en **Radio RF**. Hay 53 fichas. Seis plantillas tienen funciones documentadas y las otras 47 ofrecen una selección sugerida según la categoría. Todas requieren aprendizaje y un mando compatible con el L20.
2. Por ejemplo, **Lucci Air Whitehaven DC** trae ocho nombres de tecla. Elige las funciones que tenga tu mando, pulsa **Guardar plantilla** y ponle un nombre.
3. Toca el signo **+** de una tecla. Selecciona **Radio · Automática** o **Radio · 433.92 MHz** si la frecuencia corresponde a tu mando. Espera a que el L20 indique que está escuchando, pulsa la tecla original y guarda la captura. La barra del mando indica cuántas teclas has guardado.
4. Cada botón aprendido se distingue por el símbolo de ondas. Puedes crear un widget para los botones que ya tengan señal. Al eliminar una tecla de la plantilla, su lugar vuelve a quedar disponible. Las plantillas con sus señales se pueden respaldar y compartir igual que los demás mandos. Conserva en privado las señales de acceso.

Las fichas RF no incorporan códigos ajenos. La coincidencia de frecuencia o modelo no garantiza compatibilidad. Los archivos de Broadlink no se envían al L20. Los controles con código variable pueden necesitar su procedimiento de vinculación original. Revisa la cantidad de repeticiones antes de probar un control de acceso. Un botón de portón puede enviar la orden al primer toque.

## Configurar las redes

En **Dispositivos → Redes de conexión** se configura qué redes se consideran de casa y cómo se llega al L20 desde fuera. Para configurar y probar estas opciones puedes dejar el portón quieto. Las pruebas solo consultan el estado del L20.

### Redes de casa y servidor externo

Si no aparece la sección de redes, vincula primero el L20.

1. Conéctate al WiFi de casa y abre **Redes WiFi de casa**. Pulsa **Añadir WiFi actual** o escribe el nombre de la red. Si tus redes de 2.4 y 5 GHz se llaman distinto, añade las dos. Si usan el mismo nombre, basta una. Se distinguen mayúsculas y espacios. No se pide la contraseña del WiFi.
2. Pulsa **Guardar redes**. Android puede pedir permiso de ubicación precisa mientras usas la app para identificar el WiFi. La app guarda la lista cifrada en el teléfono. No solicita ubicación en segundo plano ni envía nombres de red al servidor. [Android documenta cuándo puede ocultar el nombre de una red](https://developer.android.com/reference/android/net/wifi/WifiInfo#getSSID()).
3. En **Dirección remota**, escribe el dominio HTTPS de tu puente. Puedes usar un dominio, una URL HTTPS con puerto o una URL que termine en /v1/l20. Se usa el puerto 443 si lo omites. El puerto interno del servidor de casa se configura en el túnel. En el teléfono se usa el puerto HTTPS exterior.
4. Pulsa **Probar y guardar**. Solo se cambia la dirección si el L20 responde correctamente. Si falla, se conserva la anterior. Al cambiar la dirección luego se mantiene el estado del interruptor.
5. Activa **Ruta alternativa**. Pulsa la fila superior del L20 para refrescar el estado. En el WiFi de casa debería aparecer **L20 · Local**. Apaga el WiFi, deja activos los datos móviles y espera a ver **L20 · Remoto**. Al volver al WiFi de casa deberías ver **Local**.
6. **Probar ruta alternativa** verifica el servidor guardado incluso si el interruptor está apagado. Esta prueba no cambia la vía elegida para los mandos.

### Qué conexión usa la aplicación

| Situación | Vía de conexión |
| --- | --- |
| WiFi guardado como red de casa | Se verifica primero el L20 en la red local. Si falla y la alternativa está activa, se verifica el servidor. |
| Otro WiFi con nombre identificable y lista configurada | Se usa el servidor si está habilitado. |
| Datos móviles sin WiFi ni Ethernet | Se usa el servidor si está habilitado. |
| Lista vacía o Android oculta el nombre del WiFi | Se comprueba primero la IP privada y la identidad del L20. La ruta alternativa queda disponible si la activaste. |
| Interruptor apagado | Los controles del L20 usan únicamente la red local. La dirección remota permanece guardada. |

El nombre de una red solo orienta la selección. La app verifica la respuesta del L20 antes de enviar. Los widgets siguen la misma preferencia. Cuando Android oculta la red a un widget en segundo plano, se utiliza la regla de nombre desconocido. Una vez iniciada una orden, la app no la repite por otra vía.

Puedes quitar una red con el icono de menos y **Guardar redes**. Si quitas todas, vuelve la detección automática. **Quitar dirección** borra el servidor guardado y apaga la alternativa sin alterar la dirección local. Reemplazar el perfil privado del L20 también borra el servidor guardado. La lista de WiFi es del teléfono.

**Buscar en la red** detecta al L20 y actualiza su IP en casa. **Comprobar IP local** permite indicar una IP privada. El aprendizaje con el L20, la prueba óptica y la escucha experimental siguen siendo locales. El infrarrojo propio del teléfono es independiente de la selección de red.

Consulta la [instalación del puente](../puente/README.md) para configurar el servidor, el dominio y la conexión HTTPS. En el teléfono usa el puerto HTTPS exterior, normalmente 443.

## Ajustar la frecuencia infrarroja

Puedes usar los mandos que tienes guardados. Cada tecla conserva su frecuencia original y sus pulsos, también al compartirla. El ajuste se hace al enviar desde el teléfono. No hace falta importar el mando otra vez.

1. En **Dispositivos → Infrarrojo del teléfono** revisa las frecuencias declaradas por Android. La opción **Ajuste ampliado** viene apagada. Déjala así para la primera prueba.
2. En **Catálogo → Infrarrojo**, busca el modelo de tu equipo. La ficha muestra la frecuencia. Si un perfil mezcla varias, verás la de cada tecla. Por ejemplo, el LG 32LF650V trae 51 teclas a 38,029 Hz. Si el teléfono admite solo 38,000 Hz, la ficha indicará **38,029 Hz → 38,000 Hz**.
3. Apunta el emisor al equipo y pulsa **Probar** en una función fácil de comprobar, como bajar el volumen. Elige el teléfono. Si el control ya está guardado, puedes probarlo directamente desde **Mis controles**. Si recordaste el teléfono como emisor, el botón compatible enviará la orden al primer toque.
4. Consulta **Dispositivos → Última orden** para ver la frecuencia utilizada. La app puede registrar que pidió a Android emitir. Solo puedes confirmar que el aparato reconoció la tecla observando su respuesta.

| Diferencia respecto a la frecuencia original | Comportamiento al usar el teléfono |
| --- | --- |
| Frecuencia admitida | Se conserva sin cambios. |
| Hasta el 1 % | Se ajusta a la frecuencia admitida más cercana. |
| Más del 1 % y hasta el 6 % | La app ofrece una prueba individual, por ejemplo de 36,045 a 38,000 Hz. Si funciona, puedes activar **Dispositivos → Ajuste ampliado** para permitir ese margen en todos los mandos y widgets del teléfono. |
| Más del 6 % | El teléfono queda descartado para esa tecla. Puedes guardarla, elegir otra variante del catálogo o probar el L20 si está vinculado y el equipo es compatible. |
| Sin intervalos publicados | Se solicita a Android la frecuencia original. |

Estos márgenes son criterios de la app. Cada receptor puede tolerar una diferencia distinta. La opción ampliada se puede apagar en cualquier momento. Cancelar una prueba no envía la orden. El L20 se utiliza cuando lo eliges o ya lo tenías configurado como emisor. La app no reintenta una pulsación por el otro emisor.

Si falla un perfil, anota el modelo del catálogo, la tecla y los números de **Infrarrojo del teléfono** y **Última orden**. Con esos datos se puede distinguir un rechazo de frecuencia de un equipo que no responde al perfil elegido.

## Diseño del mando

Usa el menú de tres puntos del mando y pulsa **Diseño del mando** para elegir **Automático**, **Portón**, **Televisión** o **Botonera**. En Televisión, toca los botones libres para aprender una señal y asignarle la función indicada. Las teclas guardadas aparecen más claras. Puedes asociar Encendido, Entrada, Silencio, direcciones, OK, Atrás, Inicio, Menú, Volumen + y −, Canal + y − y Reproducir. Los nombres no reconocidos aparecen en una botonera inferior. Mantén pulsado un botón para editarlo, moverlo al inicio o crear su widget. El selector de IR permite recordar el emisor para ese mando.

## Widget de un espacio

1. Pulsa **Widgets → Crear widget** o el icono de cuatro piezas en la parte superior de un mando. Selecciona dispositivo, botón y, para IR si el teléfono lo permite, emisor.
2. Elige uno de los doce iconos y un fondo circular, cuadrado o transparente. Para editar los colores, toca **Fondo** o **Icono** y selecciona una muestra o escribe un código hexadecimal de seis dígitos. Ajusta el tamaño y revisa la vista previa. Deja la etiqueta vacía para mostrar solo el icono. Pulsa **Añadir al inicio**.
3. Si HyperOS no admite fijarlo desde la app, mantén pulsado el escritorio, elige **Widgets → X04G · Botón** y configura el botón. Cada instancia guarda su propia selección. Puedes modificar cualquier instancia desde **Widgets**, aunque el lanzador no ofrezca un botón para editarla.
4. Se solicita una celda de 1 × 1. El lanzador decide el tamaño final y puede conservar el espacio antiguo al actualizar. Si un widget anterior ocupa dos espacios, retíralo del escritorio y vuelve a añadirlo. No desinstales la app.
5. Con el teléfono desbloqueado, un toque envía directamente la señal. El widget no abre el mando ni pide confirmar. La estrella permite elegir un favorito inicial y no cambia las instancias ya configuradas.


## Compartir y migrar

En el menú del mando elige **Compartir control cifrado**. Quien lo reciba puede llegar a accionar el equipo si tiene un emisor compatible. Usa una contraseña larga y comunícala por separado. Para transferir toda la biblioteca, abre **Dispositivos → Respaldar biblioteca** y conserva la copia en un lugar privado.

La edición pública se instala aparte de las versiones de pruebas con otro identificador. Puedes trasladar tus mandos con el respaldo, volver a vincular el L20 y crear los widgets de la nueva instalación. Conserva la anterior hasta comprobar los datos.

## Laboratorio experimental

Los perfiles de pantalla, audio y NFC generan estímulos y permiten anotar observaciones. No reproducen los códigos de los mandos RF. El modo de escucha del L20 solo está disponible en la red local. Para verificar una recepción utiliza un equipo propio de bajo riesgo y un mando compatible.
