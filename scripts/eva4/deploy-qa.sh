#!/usr/bin/env bash
# Jenkins invoca este script VERSIONADO con ambiente y commit. Solo ASG/EC2 en QA.
# NO ejecuta migraciones ni usa contraseña de RDS. Falla cerrado si falta infraestructura.
set -Eeuo pipefail
cd "$(dirname "$0")/../.."
ENVIRONMENT="${1:-}"
VERSION="${2:-}"
[[ "$ENVIRONMENT" == 'qa' ]] || { echo 'Solo se permite despliegue Jenkins hacia QA'; exit 2; }
[[ "$VERSION" =~ ^[0-9a-f]{40}$ ]] || { echo 'Version debe ser SHA Git de 40 caracteres'; exit 2; }
: "${AWS_REGION:?AWS_REGION requerido}"
: "${ECR_REPOSITORY:?ECR_REPOSITORY requerido}"
: "${QA_ASG_NAME:?QA_ASG_NAME requerido}"
: "${QA_LAUNCH_TEMPLATE_ID:?QA_LAUNCH_TEMPLATE_ID requerido}"
: "${QA_LAUNCH_TEMPLATE_VERSION:?QA_LAUNCH_TEMPLATE_VERSION requerido}"
: "${QA_PUBLIC_URL:?QA_PUBLIC_URL HTTPS requerido}"
command -v aws >/dev/null || { echo 'AWS CLI ausente'; exit 1; }
command -v docker >/dev/null || { echo 'Docker ausente'; exit 1; }
mkdir -p reports/eva4
# Imagen del MISMO commit que superó los controles; AWS CLI usa rol IAM de Jenkins.
ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
REGISTRY="$ACCOUNT.dkr.ecr.$AWS_REGION.amazonaws.com"
IMAGE="$REGISTRY/$ECR_REPOSITORY"
aws ecr describe-repositories --region "$AWS_REGION" --repository-names "$ECR_REPOSITORY" >/dev/null
aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$REGISTRY" >/dev/null
docker tag "pnksecurity:eva4-$VERSION" "$IMAGE:$VERSION"
docker push "$IMAGE:$VERSION" >/dev/null
DIGEST="$(aws ecr describe-images --region "$AWS_REGION" --repository-name "$ECR_REPOSITORY" \
 --image-ids "imageTag=$VERSION" --query 'imageDetails[0].imageDigest' --output text)"
[[ "$DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo 'ECR no confirmó el digest'; exit 1; }
REF="$IMAGE@$DIGEST"
printf 'commit=%s\nimage=%s\n' "$VERSION" "$REF" > reports/eva4/release.txt
# La versión NUMERICA del Launch Template debe arrancar exactamente el digest aprobado.
USER_DATA="$(aws ec2 describe-launch-template-versions --region "$AWS_REGION" \
 --launch-template-id "$QA_LAUNCH_TEMPLATE_ID" --versions "$QA_LAUNCH_TEMPLATE_VERSION" \
 --query 'LaunchTemplateVersions[0].LaunchTemplateData.UserData' --output text)"
[[ "$USER_DATA" != 'None' && -n "$USER_DATA" ]] || { echo 'Launch Template no tiene UserData comprobable'; exit 1; }
if ! printf %s "$USER_DATA" | base64 -d 2>/dev/null | grep -Fq "$REF"; then
  echo 'BLOQUEO: Launch Template no contiene el digest ECR aprobado. Preparar nueva version ANTES de desplegar.'
  exit 1
fi
node scripts/release/asg-refresh.mjs refresh \
 --asg "$QA_ASG_NAME" --template "$QA_LAUNCH_TEMPLATE_ID" \
 --version "$QA_LAUNCH_TEMPLATE_VERSION" --region "$AWS_REGION" --apply
STATUS=''
for n in $(seq 1 90); do
 STATUS="$(aws autoscaling describe-instance-refreshes --auto-scaling-group-name "$QA_ASG_NAME" \
 --max-records 1 --region "$AWS_REGION" --query 'InstanceRefreshes[0].Status' --output text)"
 case "$STATUS" in
  Successful) break;;
  Failed|Cancelled|RollbackSuccessful|RollbackFailed) echo "Instance Refresh terminó: $STATUS"; exit 1;;
 esac
 sleep 15
done
[[ "$STATUS" == Successful ]] || { echo 'Tiempo agotado esperando Instance Refresh'; exit 1; }
[[ "$QA_PUBLIC_URL" == https://* ]] || { echo 'QA_PUBLIC_URL debe usar HTTPS'; exit 1; }
# /api/version debe responder {"commit":"SHA40"} y no permitir caché.
REPORTED="$(curl -fsS --max-time 15 -H 'Cache-Control: no-store' \
 "${QA_PUBLIC_URL%/}/api/version?build=$VERSION" | node -e '
let s="";process.stdin.on("data",x=>s+=x);process.stdin.on("end",()=>{try{process.stdout.write(JSON.parse(s).commit||"")}catch{process.exit(1)}})')"
[[ "$REPORTED" == "$VERSION" ]] || { echo "BLOQUEO: dominio no expone el commit esperado"; exit 1; }
printf 'ASG=%s\nInstanceRefresh=%s\nVersionPublica=%s\n' "$QA_ASG_NAME" "$STATUS" "$REPORTED" >> reports/eva4/release.txt
printf 'OK: desplegado y verificado commit %s en QA\n' "$VERSION"
