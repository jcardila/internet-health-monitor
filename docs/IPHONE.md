# Monitor de Conexión para iPhone

App de uso personal (por ahora solo para Juan). No se distribuye por la App Store. Se instala gratis
con **AltStore** y un Apple ID normal, sin pagar la cuenta de Apple Developer.

## Qué hace

- **Revisión al momento** (unos 15 s), automática al abrir la app y con el botón «Revisar conexión».
- Mide **el Wi-Fi y después los datos móviles, por separado**. Cada ping sale
  obligatoriamente por su interfaz (`IP_BOUND_IF`), aunque los dos estén activos. Así se ve cuál
  funciona mejor. Si el que está en uso falla y el otro no, lo sugiere ("Datos móviles funciona mejor
  que Wi-Fi").
- Usa **el mismo diagnóstico y los mismos umbrales del PC** (latencia, variación, pérdida y calidad
  estimada), para que los resultados sean comparables:
  - **Cadena Wi-Fi**: Tu celular → Wi-Fi → Router → Proveedor → Internet.
  - **Cadena de datos móviles**: Tu celular → Celular → Operador → Internet. No hay router; el enlace
    se juzga por la tecnología de la red: 5G/LTE bien, 3G justo, 2G mal.
- **Líneas (SIM/eSIM)**: muestra cada línea, si tiene servicio y de qué tipo (5G, LTE…), y cuál lleva
  los datos.
- **Widget** (pequeño, mediano y de pantalla bloqueada):
  - Muestra la última revisión. El botón ↻ revisa sin abrir la app.
  - La app y el widget comparten la revisión por un App Group que AltStore crea con la cuenta
    gratuita (le agrega el equipo al nombre; la app lo lee de `ALTAppGroups` en su Info.plist).
    Instalada desde Xcode con Personal Team no hay grupo: cada uno guarda la suya.
  - Si la última revisión tiene más de una hora, el widget hace una propia cuando iOS lo actualiza.
    iOS decide el momento (~cada hora o más). Es un monitoreo ligero, sin gasto apreciable de batería.
- **Compartir**: un resumen en texto (WhatsApp, Teams, correo).
- Sin historial ni CSV (no hacen falta por ahora). Los datos se quedan en el celular.

## Lo que iOS no permite (no es un error de la app)

- **Monitoreo continuo en segundo plano**: iOS suspende las apps. Por eso existen la revisión al
  abrir y el widget.
- **Probar los datos de las dos eSIM a la vez**:
  - Solo una línea usa datos a la vez.
  - Con «Permitir cambio de datos celulares», iOS puede pasar los datos a la otra línea según la
    cobertura, pero la app no puede forzarlo ni elegir la línea.
  - La medición de datos móviles corresponde a la línea que iOS informa como de datos.
  - Para medir la otra: cambia la línea en Ajustes → Celular → Datos celulares y vuelve a revisar.
- **Señal (rayitas) del Wi-Fi o del celular, y nombre del operador** (este último desde iOS 16): no
  hay API pública. Las líneas se llaman "Línea 1", "Línea 2".
- **Nombre de la red Wi-Fi**: requiere un permiso que las cuentas gratuitas de Apple no tienen.

## Cómo está hecho

Código en `src/InternetHealth.iOS` (Swift/SwiftUI, iOS 17+):

| Carpeta | Contenido |
|---|---|
| `Sources/HealthCore` | Traducción a Swift de Core: `Thresholds` (mismos valores que `Thresholds.cs`), `DiagnosisEngine`, `Messages` (textos para celular), estadísticas y MOS. |
| `Sources/HealthProbe` | Mediciones: ping ICMP por interfaz (como `MacPinger`), TCP a Microsoft 365 con `NWConnection`, líneas con CoreTelephony y la orquestación `QuickCheck`. |
| `Sources/HealthUI` | Pantalla principal (SwiftUI). |
| `Widget/` | Widget y su botón (App Intent). |
| `App/` | Punto de entrada de la app. |
| `Sources/ProbeCLI` | `ihm-probe`: ejecuta la misma revisión en el Mac. |
| `project.yml` | Proyecto de Xcode (XcodeGen). El `.xcodeproj` no se guarda en git. |

**Si cambias un umbral o una regla del diagnóstico en `Core`, cámbialo también en `HealthCore`**
(y viceversa), con su prueba.

Una diferencia deliberada con el PC: la **variación (jitter)** de internet se calcula entre respuestas
del mismo destino. El PC alterna 1.1.1.1, 8.8.8.8 y 9.9.9.9 y mezcla sus diferencias. En el hotspot
del iPhone (6 dic. 2026), 1.1.1.1 respondía ~40 ms más lento que los otros: el jitter mezclado daba
35 ms ("Inestable") cuando el real era ~14 ms. Ver Pendientes en CLAUDE.md.

## Comandos

```bash
./build/build-ios.sh test      # pruebas (no necesita Xcode)
./build/build-ios.sh probe     # revisión real en este Mac con el código del iPhone (solo Wi-Fi)
./build/build-ios.sh project   # genera y abre el proyecto de Xcode en $TMPDIR/ihm-ios/proj (fuera de OneDrive)
./build/build-ios.sh ipa       # artifacts/ios/MonitorConexion.ipa sin firmar, para AltStore
```

Sin Xcode (solo herramientas de línea de comandos) se puede compilar y probar todo el paquete Swift,
incluidas las pantallas y el widget (compilados para macOS). Para el iPhone hace falta Xcode.

## Instalar con AltStore (gratis)

AltStore firma la app con tu Apple ID gratuito y la **renueva** antes de que venzan los 7 días
(«Background Refresh» en sus ajustes, con AltServer abierto en el Mac y el iPhone en el mismo Wi-Fi;
desde AltStore 2.3 también existe «Remote AltServer», que renueva por Wi-Fi sin computador).
Pasos según faq.altstore.io (dic. 2026):

1. En el Mac: descarga **AltServer** desde altstore.io (requiere macOS 11 o posterior), cópialo a
   Aplicaciones y ábrelo. Queda en la barra de menús. Permite sus notificaciones.
2. Conecta el iPhone por cable, desbloquéalo y acepta «Confiar en este computador». En el Finder, en
   el iPhone, marca «Mostrar este iPhone cuando esté conectado a Wi-Fi».
3. En el menú de AltServer: **Install AltStore → tu iPhone**. Si aparece «Install Mail Plug-in…»,
   sigue ese paso (activar AltPlugin en Mail → Ajustes → Gestionar plug-ins). Te pide tu Apple ID:
   lo escribes tú; según AltStore, se envía solo a Apple.
4. En el iPhone: **Ajustes → General → VPN y gestión de dispositivos →** tu Apple ID → Confiar.
5. **Ajustes → Privacidad y seguridad → Modo de desarrollador**: actívalo y reinicia.
6. Lleva `artifacts/ios/MonitorConexion.ipa` al iPhone (AirDrop → Archivos). Ábrelo con AltStore, o
   en AltStore **Mis apps → +** y elige el .ipa. (Este paso no aparece en la FAQ actual: lo
   confirmamos al hacerlo.)
7. Abre «Conexión» una vez (acepta el permiso de red local) y agrega el widget: mantén presionada la
   pantalla de inicio → Editar → Agregar widget → «Conexión».

Límites de la cuenta gratuita:
- Máximo 3 apps activas instaladas así (AltStore cuenta como una).
- Máximo 10 identificadores de app (App IDs) a la vez; cada uno vence en una semana. Las extensiones
  cuentan: esta app usa 2 (la app y su widget).
- Si la app no se renueva en 7 días, no abre hasta que AltStore la renueve («Refresh All»). No se
  pierde nada.

## Pendiente de verificar en el iPhone

- [x] Que el ping por la interfaz celular (`pdp_ip0`) funcione con el Wi-Fi conectado (6 dic., 1.0.0:
      LTE 131 ms, 0 % de pérdida, Wi-Fi en uso).
- [ ] Datos móviles sin «Inestable» falso: la 1.0.0 dio 52 ms de variación en LTE con el radio recién
      despertado. La 1.0.2 descarta las 4 primeras mediciones (`cellularWarmup`) y mide el Wi-Fi y los
      datos uno tras otro. Comparar con una revisión con el Wi-Fi apagado.
- [ ] Sin «Tienes una VPN activa» falso: la 1.0.0 lo decía sin VPN (túneles de VoLTE/llamadas por
      Wi-Fi). La 1.0.2 usa `__SCOPED__` de la configuración de proxies.
- [ ] Que AltStore cree el App Group y la app y el widget muestren la misma revisión (1.0.2).
- [x] Las dos líneas con su tecnología y cuál lleva los datos (6 dic.: Línea 1 y Línea 2, LTE).
- [ ] Qué informa iOS como línea de datos cuando «Permitir cambio de datos celulares» la cambia sola.
- [x] Botón ↻ del widget: probado en el simulador (iOS 27.2) y en el iPhone (6 dic.).
- [ ] Que iOS atenúe el widget mientras revisa (`invalidatableContent`); en el simulador no se notó.
- [ ] El permiso de red local (para medir el router) en la app y en el widget.
- [ ] Operadores solo IPv6: si `pdp_ip0` no tiene IPv4, el ping no sale y la app mide por TCP.
