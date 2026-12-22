# pepper-ios

## Organización de Pepper para iPhone

Abre `Pepper.xcodeproj` y elige el esquema compartido Pepper. Usa un simulador con iOS 17 o posterior. Ejecuta con ⌘R y prueba con ⌘U.

- `Pepper/App` contiene la entrada, la composición de servicios en AppDependencies y la navegación en RootView.
- `Pepper/Features` agrupa cada funcionalidad. Sigue Transactions para nuevas pantallas. La vista muestra datos, el modelo gestiona el estado y el repositorio obtiene los datos. Los DTO pertenecen a su funcionalidad.
- `Pepper/Core` reúne Networking, Money, DesignSystem y el futuro módulo Security. Conserva el importe en Decimal junto con su moneda.
- `Pepper/Resources` se reserva para recursos de la app.
- `PepperTests` y `PepperUITests` tienen destinos independientes en la raíz.

Inicio y Gastos usan ejemplos. En Debug, el simulador permite consultar manualmente el estado de la API local en http://127.0.0.1:3000/api/v1/health. Las credenciales de Potts pertenecen al servidor.

Accounts, DetectedTransactions, Budgets, Scenarios, Chat y Commitments quedan reservados para próximas iteraciones. Face ID y la autorización de la API siguen pendientes.

## Inicio de sesión con Google

1. En Google Auth Platform configura la pantalla de consentimiento y crea un cliente OAuth de tipo iOS para `com.inliza.pepper`. Si está en pruebas, incluye tu cuenta entre los usuarios de prueba.
2. En el target Pepper, Build Settings, configura `GOOGLE_CLIENT_PREFIX` en Debug y Release con la parte del ID anterior a `.apps.googleusercontent.com`. Info.plist forma el ID y el esquema de retorno. Nunca incluyas un secreto ni el API_TOKEN del servidor.
3. Ejecuta en iPhone, inicia sesión, cierra y abre Pepper. Comprueba el cierre de sesión desde Inicio y la reinstalación eliminando la app por completo.

El SDK de Google gestiona la sesión. Para restaurarla se exige también una marca local vacía excluida de las copias de seguridad. La revocación, la caducidad de credenciales o un error de conexión pueden exigir iniciar sesión otra vez. Cerrar sesión en Pepper no desconecta otras apps.

La pantalla da acceso a datos de demostración. Antes de mostrar datos reales, el backend debe validar la identidad y autorizar al propietario. Las pruebas de interfaz usan un proveedor simulado exclusivo de Debug en simulador.
