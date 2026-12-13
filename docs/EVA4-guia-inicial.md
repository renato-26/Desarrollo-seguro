# EVA 4 - CI3064: Jenkins, ASVS y continuidad AWS

Este paquete es una **primera implementación a integrar y verificar en una rama de trabajo**. No acredita por sí solo que Jenkins, AWS, Cloudflare o RDS cumplan la pauta. No reemplaza las capturas reales ni el informe PDF.

## 1. Qué exige la pauta

- Git con **dos commits** identificables y dos ejecuciones Jenkins con las MISMAS reglas: primera bloqueada por un control de seguridad; segunda exitosa y desplegada en AWS QA.
- Jenkinsfile versionado, script versionado que recibe **ambiente y versión**, evidencia de instalación, análisis estático, `npm audit`, build, pruebas y despliegue.
- React + Node API + PostgreSQL RDS Multi-AZ, 2 instancias/tareas en dos AZ, ALB salud, RDS sin acceso público, SG 5432 solo desde aplicación.
- Cloudflare HTTPS, DNS (proxied/no proxied) y, si proxy, validación TLS entre Cloudflare y origen.
- 6 fichas de pruebas OWASP ASVS 5.0.0 (ver sección 4).
- Solicitudes periódicas vía Cloudflare a ruta dinámica sin caché; retirar un target, registrar interrupciones y restaurarlo.

## 2. Instalación en rama aislada, sin alterar producción

Desde la raíz del repositorio, copiar `Jenkinsfile`, `scripts/eva4`, `tests/unit`, `backend/src/services/security-audit.service.js`, y este documento. Para los cambios a archivos existentes, aplicar los dos parches DESPUÉS de revisar que su contenido coincide con la rama:

```bash
git switch -c eva4/jenkins-integracion
git apply --check patches/0001-version-publica.patch
git apply --check patches/0002-registro-login.patch
git apply patches/0001-version-publica.patch
git apply patches/0002-registro-login.patch
npm ci
npm test
node scripts/eva4/security-gate.mjs
```

No ejecutar `git apply` si los parches ya están aplicados o hay cambios de tu compañero sobre los mismos archivos; resolver el diff, no sobrescribirlo. La rama actual de `feature/fullstack-mvc` podría haber cambiado.

## 3. Configurar Jenkins (QA, no PROD)

**Agente**: Linux aislado y etiquetado `pnk-eva4-linux-node24-docker`, Node.js 24, Docker Engine, Git, AWS CLI v2, Java/Jenkins y dependencias para Chromium de Playwright. El agente debe poder usar Docker sin elevar permisos innecesarios (controlar el acceso al socket). Instalar el navegador con `npx playwright install chromium`. La pipeline guarda XML de JUnit y reportes de auditoría.

**Job**: Pipeline from SCM o Multibranch para `Jenkinsfile` en la rama `eva4/jenkins-integracion` y luego en la rama de demostración. No asociar el job de evaluación a despliegue PROD. Parámetro `DEPLOY_QA`: activar **igual** en las dos ejecuciones evaluadas (el commit inseguro no llegará a despliegue porque las pruebas abortarán el pipeline).

**Configuración de entorno (NO en Git)**: usar Jenkins credentials/IAM role; AWS CLI debe resolver la identidad sin claves de acceso expuestas en Jenkinsfile o logs. Variables de Jenkins: `AWS_REGION`, `ECR_REPOSITORY`, `QA_ASG_NAME`, `QA_LAUNCH_TEMPLATE_ID`, `QA_LAUNCH_TEMPLATE_VERSION`, `QA_PUBLIC_URL=https://dominio-qa`. El rol IAM requiere permisos mínimos de ECR (push/describir), STS identity, EC2 DescribeLaunchTemplateVersions, AutoScaling Start/DescribeInstanceRefreshes, permisos estrictamente sobre recursos de QA. Los nodos EC2, por su rol separado, obtienen `DATABASE_URL` desde Secrets Manager: nunca desde Git ni React.

**IMPORTANTE**: `deploy-qa.sh` exige que la versión numérica del Launch Template ya tenga en UserData la referencia **inmutable** ECR `repo@sha256:digest` del commit aprobado. La creación de esa nueva versión del Launch Template es un prerrequisito a coordinar con el responsable AWS. Si el despliegue real usa SSM/ECS u obtiene la imagen desde otro mecanismo, adaptar esa comprobación antes de habilitar `DEPLOY_QA` (siempre comparar el digest, nunca asumir la etiqueta `latest`). El script falla de forma deliberada si no puede comprobarlo. `asg-refresh.mjs` exige condiciones ALB/rollback aptas. No ejecuta cambios de esquema ni revierte SQL.

**Control de bloqueo**: `npm audit --audit-level=high` bloquea vulnerabilidades de nivel HIGH o CRITICAL (incluidas dependencias de desarrollo); la política estática restringida bloquea patrones explícitos de código peligroso. `npm test`, integración y E2E bloquean regresiones; ninguna etapa de despliegue usa `|| true`. Se deben archivar reportes tanto en fallo como en éxito. El escáner propio es un filtro limitado: para un SAST más robusto sumar Semgrep/SonarQube aprobado por la institución y registrar reglas/versión.

## 4. Seis fichas ASVS (cada ficha con resultado observado REAL)

Para cada una: identificador, componente, precondiciones, datos, pasos, respuesta esperada, respuesta observada, evidencia (captura, log, archivo+línea), resultado, commit y repetición tras corrección.

1. **ASVS 2.2.2 - Validación**. API `POST /api/admin/productos`: admin válido crea un precio permitido; otro POST con `precio:-1` debe devolver HTTP 400 y una consulta QA verifica que no existe el registro rechazado. Usar BD desechable con usuario autorizado. La función `validateAdminInput` valida enteros y límites en backend.
2. **ASVS 1.2.4 - SQL parametrizado**. Insertar en QA con nombre legítimo `Empanada O'Higgins`, verificar escritura/lectura sin truncamiento ni inyección. Mostrar `backend/src/models/admin.model.js` y parámetros `$1...`, con el rango de líneas real (`nl -ba archivo`).
3. **ASVS V8 - Autorización**. Dos cuentas `ADMIN_RESTAURANTE`, una asignada a restaurante A y otra a B. Cada una lee su recurso; intentar el recurso de la otra = HTTP 403. Intentar gestionar usuarios = 403. Citar requisito V8 específico de ASVS 5.0.0 en el informe.
4. **ASVS V6/V7 - Autenticación/sesión**. `GET /api/admin/productos` antes del login=401, durante=200, después de logout=401 con cookie anterior. Anotar TTL 8 horas y revocación persistida. Citar los requisitos específicos de V6 y V7 usados.
5. **ASVS 16.5.1 - Errores**. En integración con fallo simulado de PostgreSQL, devolver respuesta 503 genérica sin traza ni secretos. Mostrar `backend/src/middleware/errors.js` y `backend/src/controllers/catalog.controller.js` con líneas y una prueba reproduciendo el error.
6. **ASVS 16.3.1 - Eventos**. Registrar al menos login exitoso y fallido en QA. Este paquete incorpora un parche para registrar evento JSON en UTC y outcome sin correo, contraseña, token ni cadena de conexión. Guardar extracto anonimizado de logs reales. Ajustar retención/acceso de CloudWatch o el concentrador de logs.

No usar datos de negocio en las pruebas destructivas. Registrar datos con prefijo `EVA4_QA_`, limpiar tras comprobar su persistencia. Guardar capturas del código ANTES y DESPUÉS de corregir el defecto y de la repetición de prueba.

## 5. Dos commits para la demostración controlada

En una rama aislada `eva4/demo-pipeline`, crear la primera revisión **deliberadamente defectuosa, nunca desplegada**: modificar temporalmente en `validateAdminInput` la validación para que se acepte `precio:-1`; el test existente de `tests/unit/admin.test.js` exige HTTP 400 y bloqueará Jenkins. Registrar SHA y build rojo, mostrando que la etapa Desplegar NO se ejecutó. Luego restaurar la validación en un segundo commit, repetir Jenkins **con idénticas reglas y parámetros**, registrar el build verde y verificar la versión desplegada. No exponer una versión insegura al público. No cambiar umbral entre ejecuciones. No hacer la prueba en `main` ni en producción.

## 6. Prueba de continuidad y evidencias de AWS

Verificar **antes de tocar targets**: RDS Multi-AZ = true, PubliclyAccessible = false, SG del puerto 5432 sólo con origen SG de aplicación; ALB Target Group con 2 destinos saludables en 2 Availability Zones; dominio HTTPS y Cloudflare con certificado validado al origen.

Consultas de auditoría, sustituir identificadores ficticios:

```bash
aws rds describe-db-instances --db-instance-identifier pnksecurity-qa-db --query 'DBInstances[0].{MultiAZ:MultiAZ,Publico:PubliclyAccessible,SG:VpcSecurityGroups[*].VpcSecurityGroupId}'
aws elbv2 describe-target-health --target-group-arn arn:aws:elasticloadbalancing:region:account:targetgroup/demo/xxx
```

Iniciar la captura en una terminal: `node scripts/eva4/continuity.mjs https://dominio-qa.example 180 1000`. El operador AWS retira CONTROLADAMENTE **uno de dos** targets, verifica la continuidad, restaura el mismo target y espera HEALTHY. No quitar ambos ni tocar RDS. Registrar antes/durante/después y el CSV. La API `/api/version` muestra el SHA realmente servido y `Cache-Control: no-store`. Cloudflare debe evitar cachear esa ruta.

Ejemplos generales AWS CLI: `aws elbv2 deregister-targets --target-group-arn ARN --targets Id=i-REEMPLAZAR` y después `aws elbv2 register-targets ...` con los mismos ID/port. Usarlos únicamente después de corroborar el target group, el listener, el estado real y que el ASG no esté ejecutando otra actualización. La conmutación por error de RDS es opcional según la pauta; **NO** forzarla si no hay ventana y autorización.

## 7. Checklist del PDF final

- [ ] Diagrama real: Cloudflare → ALB → EC2 A/B en AZ distintas → RDS Multi-AZ; React y Node + API, roles/SG, Supabase sólo si efectivamente se utiliza.
- [ ] Jenkinsfile, enlace Git, 2 SHA y 2 URLs de build; artefactos de pruebas, auditoría y bloqueo.
- [ ] Script versionado `scripts/eva4/deploy-qa.sh` con ambiente y commit, estado de salida no cero cuando falla.
- [ ] Las 6 fichas ASVS con capturas, líneas reales, respuestas y persistencia/no persistencia.
- [ ] Pantallas AWS de Multi-AZ y no público; SG 5432 origen aplicación, targets 2 AZ.
- [ ] Cloudflare DNS, proxy sí/no, SSL y captura de HTTPS.
- [ ] CSV de continuidad, registro de target removido y restaurado, duración estimada de interrupción.
- [ ] Guía de prerrequisitos, instalación, variables, ejemplo ficticio de deployment/rollback y captura de la versión publicada.

El informe debe describir observaciones de verdad, no rellenar como aprobadas pruebas no ejecutadas.
