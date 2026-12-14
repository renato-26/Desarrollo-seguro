// EVA 4 (CI3064): pipeline de evidencia. Agente Linux exclusivo con Node 24, Docker y AWS CLI.
// La ejecución falla y NO publica ante pruebas, análisis o auditoría de dependencias fallidos.
pipeline {
  agent { label 'pnk-eva4-linux-node24-docker' }
  options {
    skipDefaultCheckout(true)
    disableConcurrentBuilds()
    timestamps()
    timeout(time: 75, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '20'))
  }
  parameters {
    booleanParam(name: 'DEPLOY_QA', defaultValue: false, description: 'Publicar y desplegar en AWS QA si todos los controles pasaron. Usar los mismos parametros para las dos ejecuciones de demostracion.')
  }
  environment {
    EVIDENCE_DIR = 'reports/eva4'
  }
  stages {
    stage('Obtener commit') {
      steps {
        deleteDir()
        checkout scm
        sh 'mkdir -p reports/eva4; git rev-parse --verify HEAD > reports/eva4/commit.txt'
        script { env.RELEASE_SHA = readFile('reports/eva4/commit.txt').trim() }
        echo "Version evaluada: ${env.RELEASE_SHA}"
      }
    }
    stage('Instalar dependencias') {
      steps {
        sh '''node -e "if(process.versions.node.split('.')[0] !== '24') process.exit(1)"
              npm ci --ignore-scripts=false'''
      }
    }
    stage('Analisis estatico de seguridad') {
      steps {
        sh 'node scripts/eva4/security-gate.mjs > reports/eva4/static-check.txt 2>&1'
      }
    }
    stage('Analisis de dependencias') {
      steps {
        // Un hallazgo HIGH o CRITICAL bloquea la publicacion. En caso de fallo, informe archivado.
        sh 'npm audit --audit-level=high --json > reports/eva4/npm-audit.json'
      }
    }
    stage('Compilar React') {
      steps { sh 'npm run build' }
    }
    stage('Pruebas unitarias') {
      steps { sh 'node --test --test-reporter=junit tests/unit/*.test.js > reports/eva4/unit.xml' }
    }
    stage('Integracion RDS simulada en PostgreSQL QA y E2E') {
      steps { sh 'bash scripts/eva4/qa-tests.sh' }
    }
    stage('Construir imagen versionada') {
      steps {
        sh '''docker build --build-arg "VCS_REF=$RELEASE_SHA" \
                    --label "org.opencontainers.image.revision=$RELEASE_SHA" \
                    -t "pnksecurity:eva4-$RELEASE_SHA" .'''
      }
    }
    stage('Publicar ECR y desplegar QA') {
      when { expression { return params.DEPLOY_QA } }
      steps {
        sh 'bash scripts/eva4/deploy-qa.sh qa "$RELEASE_SHA"'
      }
    }
  }
  post {
    always {
      junit allowEmptyResults: true, testResults: 'reports/eva4/*.xml'
      archiveArtifacts artifacts: 'reports/eva4/**', allowEmptyArchive: true, fingerprint: true
    }
  }
}
