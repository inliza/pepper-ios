# pepper-ios

## Organización de Pepper para iPhone

Abre `Pepper.xcodeproj` y elige el esquema compartido Pepper. Usa un simulador con iOS 17 o posterior. Ejecuta con ⌘R y prueba con ⌘U.

- `Pepper/App` contiene la entrada, la composición de servicios en AppDependencies y la navegación en RootView.
- `Pepper/Features` agrupa cada funcionalidad. Sigue Transactions para nuevas pantallas. La vista muestra datos, el modelo gestiona el estado y el repositorio obtiene los datos. Los DTO pertenecen a su funcionalidad.
- `Pepper/Core` reúne Networking, Money, DesignSystem y Security. Conserva el importe en Decimal junto con su moneda.
- `Pepper/Resources` se reserva para recursos de la app.
- `PepperTests` y `PepperUITests` tienen destinos independientes en la raíz.

Inicio y Gastos consultan la API autenticada. Los saldos se separan por moneda. Inicio permite crear una cuenta bancaria o de efectivo y registrar ingresos. En Debug, el simulador permite consultar manualmente el estado de la API local en http://127.0.0.1:3000/api/v1/health. Las credenciales de Potts pertenecen al servidor.

Inicio muestra hasta tres próximos pagos por moneda y el flujo estimado del mes. El perfil contiene el diagnóstico de conexión y el cierre de sesión. La conexión de la bandeja con correos reales y Face ID siguen pendientes.

## Inicio de sesión con Google

1. En Google Auth Platform configura la pantalla de consentimiento y crea un cliente OAuth de tipo iOS para `com.inliza.pepper`. Si está en pruebas, incluye tu cuenta entre los usuarios de prueba.
2. En el target Pepper, Build Settings, configura `GOOGLE_CLIENT_PREFIX` en Debug y Release con la parte del ID anterior a `.apps.googleusercontent.com`. Info.plist forma el ID y el esquema de retorno. Nunca incluyas un secreto ni el API_TOKEN del servidor.
3. Ejecuta en iPhone, inicia sesión, cierra y abre Pepper. Comprueba el cierre de sesión desde Inicio y la reinstalación eliminando la app por completo.

El SDK de Google gestiona la sesión. Para restaurarla se exige también una marca local vacía excluida de las copias de seguridad. La revocación o la caducidad de credenciales exigen iniciar sesión otra vez. Sin conexión, o si la API no responde, la sesión se conserva: Pepper muestra Reintentar y vuelve a probar al regresar a la app. Cerrar sesión en Pepper no desconecta otras apps.

El cliente web de Google debe coincidir con GIDServerClientID en Info.plist y GOOGLE_WEB_CLIENT_ID en la API. En Debug, el simulador se conecta a 127.0.0.1:3000, o a otra API con el argumento de lanzamiento `-PepperAPIURL <url>`. El iPhone y Release usan PepperAPIURL de Info.plist, que debe ser HTTPS e incluir /api/v1. La sesión requiere validación del servidor. El token de acceso se mantiene en memoria y el de renovación en Keychain, vinculado a la cuenta y al dispositivo. Al salir se borra localmente y se intenta revocar en el servidor.

Las pruebas de interfaz usan un proveedor simulado exclusivo de Debug en simulador.

## Inicio y datos financieros

El resumen usa overview, overview/commitments y planning/evolution. Los pagos muestran el importe pendiente y se ordenan por vencimiento. Cada moneda tiene su propia proyección. Los importes de terceros se informan por separado sin restarlos dos veces del saldo propio. La bandeja muestra los avisos de cada estado, de 20 en 20. Un aviso solo cambia el saldo al confirmarlo. Aceptar, editar y descartar usan `agent/operations` con `inbox_review` y luego `agent/proposals/decision`, igual que Potts. Si se pierde la respuesta, se confirma otra vez la misma propuesta para no duplicar el movimiento.

Los avisos de pago los programa el propio iPhone (`Features/Reminders`), sin servidor ni permiso de push. Salen de lo pendiente en «Por pagar», uno por día, y se rehacen cada vez que la app lee los datos. Si no se pudo leer, se conserva lo programado. Al cerrar sesión se borran. Alcanzan los vencimientos que devuelve la API, hasta fin del mes siguiente.

El catálogo de accounts/catalogs identifica las instituciones. Cuentas permite vincular banco y últimos cuatro dígitos a una cuenta bancaria, tarjeta o préstamo. La asociación corresponde a la cuenta completa. Actividad muestra los extremos de los movimientos según la institución actual, sin duplicarla en la transacción. Los saldos iniciales de deuda se ingresan como importes positivos y se envían con signo negativo a la API. Los ingresos registrados desde Inicio son puntuales.

Inicio muestra Libre para gastar, que calcula la API: el menor entre lo que dejan las cuentas (disponible menos pagos hasta el próximo cobro, deuda de tarjetas y ahorro por apartar) y lo que queda del día a día en el presupuesto. Si la API no ofrece el presupuesto o falta una tasa, Inicio muestra el saldo por moneda.

Presupuesto reparte el ingreso del mes en Día a día, Fijos, Deudas y Ahorro y metas. Los límites por categoría se repiten cada mes. «Ver propuesta» calcula límites con los gastos anteriores y no guarda nada hasta que se aceptan. Al revisar un aviso del banco se elige de qué límite sale el gasto. Si el concepto o el comercio se parecen a uno (`LimitChoice`), Pepper lo pregunta y no lo asigna sin respuesta.

Los dibujos de gastos, ingresos, pagos y categorías salen de `ConceptArt`. Cada dibujo tiene una lista de sinónimos. Se busca primero por el nombre y después por la categoría, sin distinguir acentos, mayúsculas ni plurales. Si no hay coincidencia se muestra la inicial. Para reconocer una palabra nueva, agrégala a `synonyms`.

Gastos permite registrar un gasto con +. Admite cuentas bancarias, efectivo y tarjetas, y usa la moneda de la cuenta elegida. Los pagos de facturas o cuotas se registran desde Presupuesto o desde Inicio. Cuentas registra transferencias entre cuentas bancarias y efectivo. Si cambia la moneda se guarda como cambio, con el importe recibido real. Solo se transfiere dinero propio. Los fondos de terceros requieren las operaciones de custodia. Al pagar un compromiso puedes registrar solo una parte; lo que falte sigue pendiente. Presupuesto → Todos los pagos permite agregar pagos o ahorros, de una vez o recurrentes, y quitar los pendientes desde los tres puntos. En un recurrente se omite solo ese vencimiento. Las cuotas de préstamos y los cortes de tarjeta no se cancelan. La API solo permite deshacer cobros programados y pagos de compromisos.

## Cuentas y hojas de Pepper

Usa PepperActionsMenu (tres puntos) para las acciones de un detalle o de una fila, como Editar y Detener, y pide confirmación antes de detener. Usa PepperSheet para las hojas de la app, PepperRow para las filas y PepperAmount para el importe principal. Los selectores y las alertas de confirmación conservan el comportamiento de iOS.

El menú + permite crear cuentas de banco, efectivo, tarjetas y préstamos. Para tarjetas se envían juntos los dos días como enteros o se omiten ambos. La deuda de tarjeta es el límite menos el crédito disponible, con un mínimo de cero. El dinero propio usa personal_balance.

Al crear un préstamo, ProductSubmission conserva el identificador que devuelve accounts. Si schedules/loans falla se reenvía solo la programación. Al volver a entrar, Cuentas contrasta los préstamos con GET schedules y ofrece Completar cuotas en el detalle de cada préstamo pendiente. Al cerrar la hoja se descartan los valores de cuota sin guardar. Los importes y tasas viajan como cadenas decimales y las fechas se interpretan en America/Santo_Domingo.
