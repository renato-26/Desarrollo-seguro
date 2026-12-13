// Evento de seguridad: JSON en UTC sin password, token, correo, IP ni cadena de conexión.
// El agente centralizador de logs (p. ej., CloudWatch) debe aplicar acceso y retención limitados.
export function logAuthEvent(outcome, actorId = null) {
  if (!['success','failure','blocked'].includes(outcome)) throw new Error('Resultado de autenticación inválido');
  const event = {at:new Date().toISOString(),event:'auth.login',outcome};
  if (Number.isSafeInteger(actorId) && actorId > 0) event.actorId = actorId;
  console.info(JSON.stringify(event));
}
