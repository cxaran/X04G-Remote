# Catálogo y licencias

El catálogo es una base de datos independiente de solo lectura. Se actualiza al instalar una nueva versión. Las teclas copiadas a la biblioteca personal se mantienen aunque un perfil del catálogo cambie después. La aplicación no descarga catálogos de Internet.

- [OpenInfrared](https://github.com/openinfrared/database/tree/31929ce275a9addc79d13ef3ca559974ff89e4ec) aporta 4,663 perfiles IR. Datos originales y derivados bajo GPL-2.0.
- [Repositorio de perfiles domésticos](https://github.com/smartHomeHub/SmartIR/tree/3dca407e3c475b57c02c08b97ae521a4ef0bbf43) aporta 442 perfiles IR y las funciones de seis plantillas RF. Licencia MIT.
- [Flipper-IRDB](https://github.com/Lucaslhm/Flipper-IRDB/tree/677dcea60a8bcfb4071062bbb6bf518768505628) aporta una selección de 121 perfiles IR de archivos nuevos posteriores al corte CC0. Se procesaron las señales raw, NEC, NECext y Samsung32 admitidas.
- [RFXCOM](https://rfxcom.com/en/compatibiliteit) y [RFLink](https://rflink.nl/devlist.php) sirvieron para identificar 27 y 20 referencias domésticas, respectivamente. Las funciones sugeridas son editables al aprender las teclas.

En [originales](../originales/) se conservan los datos fuente usados para compilar el catálogo. Las herramientas están en [tools](../tools/) y los avisos en [catalog/notices.md](../catalog/notices.md). Los cambios del 16 de diciembre de 2026 comprenden la conversión a duraciones de pulso, la traducción de nombres comunes, el filtrado y la ordenación por modelo.


La aplicación utiliza Manrope con su [licencia OFL](../fonts/OFL.txt). Las licencias de terceros se aplican a sus respectivos materiales.

## Regenerar el catálogo

El proyecto incluye el catálogo listo para compilar. Si se desea reconstruirlo sin Internet a partir de las fuentes adjuntas, usar Python 3.11 o posterior con soporte de serialización SQLite desde la raíz del proyecto extraído. La carpeta temporales se puede crear vacía.

```powershell
New-Item -ItemType Directory -Force temporales
python tools/build_ir.py --inputs originales --output temporales/ir.ndjson
python tools/pack_catalog.py --upstream originales temporales/ir.ndjson originales/flipper.ndjson
python tools/verify_catalog.py
python -B -m unittest discover -s tools -p 'test_*.py'
```

El suplemento de Flipper se proporciona como datos intermedios y como selección de archivos fuente. Para repetir el filtro histórico con tools/flipper.py se requiere además el archivo ZIP del [corte 2319685](https://github.com/Lucaslhm/Flipper-IRDB/commit/2319685f2cbf0cd3f809609622cade14d24fb819) guardado bajo el nombre old-flipper.zip en originales. Ese ZIP solo sirve para excluir material previo y no se incluye con la distribución. Ejecutar python tools/flipper.py --inputs originales --output temporales/flipper.ndjson y usar ese archivo en el paso de empaquetado.
