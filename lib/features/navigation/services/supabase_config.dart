/// Datos del proyecto gratis de Supabase donde se guardan los reportes de
/// la comunidad (tráfico, accidente, policía, hueco). Se llenan una sola
/// vez, después de crear el proyecto en supabase.com (plan gratis, sin
/// tarjeta de crédito).
///
/// La "anon key" de Supabase está pensada para ir en apps de celular: no es
/// una contraseña secreta, el acceso real se controla con las políticas de
/// seguridad (RLS) de la base de datos. Por eso se puede poner aquí mismo,
/// en el código, sin problema.
///
/// Mientras estos dos valores estén vacíos, los reportes de la comunidad no
/// se guardan (la función sigue ahí, solo falta conectarla).
const supabaseUrl = '';
const supabaseAnonKey = '';
