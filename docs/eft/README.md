# Evaluación Final Transversal — Evidencias y decisiones

Este documento indexa las evidencias del repositorio contra los requisitos de la
Evaluación Final Transversal (DOY0101 Ingeniería DevOps) y registra las
decisiones técnicas adoptadas para el despliegue en la nube.

## Índice de requisitos del encargo

| # | Requisito del ET | Estado | Evidencia |
|---|---|---|---|
| 1 | Esquema de branches en GitHub (main + feature/* + hotfix/*) | Listo | Historial de 20+ ramas `feature/*` y `hotfix/*` fusionadas vía pull requests |
| 2 | Flujo demostrado con una característica nueva y un hotfix vía PR | Listo | EP1–EP3: `feature/pipeline-cicd-avanzado`, `hotfix/ci-ghcr-push`, `hotfix/ci-image-lowercase`, etc. |
| 3 | Documentación del propósito de cada branch | Listo | `README.md`, sección "Estrategia de ramificación" |
| 4 | Dockerfile y construcción de imagen | Listo | `Dockerfile` (python:3.13-alpine), job `build-and-scan` |
| 5 | Automatización con GitHub Actions | Listo | `.github/workflows/ci.yml`, 7 jobs |
| 6 | Pruebas unitarias en el pipeline | Listo | Job `test` (pytest --cov, coverage 55%) |
| 7 | **Publicación de la imagen en Docker Hub si las pruebas son exitosas** | Listo | Activado el 2026-11-28 con los secrets `DOCKERHUB_USERNAME`/`DOCKERHUB_TOKEN`: el job `build-and-scan` publica en https://hub.docker.com/r/nicolasvasq/palma-bike-microservicio (`latest` + SHA) solo tras pasar `test`. Pipeline de main verificado en verde con la publicación activa. |
| 8 | Pipeline disparado en push a develop y PR a main | Listo | Triggers de `ci.yml` |
| 9 | **SonarQube en el pipeline para PRs a main** | Listo | GitHub App de SonarCloud instalada en el repositorio: analiza automáticamente cada PR y su check "SonarCloud Code Analysis" falla el PR ante vulnerabilidades críticas, bloqueando el merge. Evidencia: PR #34 rechazado por 3 alertas HIGH de supply-chain hasta corregirlas (pinning de actions por SHA) |
| 10 | Análisis de dependencias y escaneo de secretos (Snyk, Dependabot, SonarQube) | Listo | Dependabot (`.github/dependabot.yml`), Gitleaks (job `security-secrets`), SonarCloud (análisis automático en PRs), auditoría propia (`scripts/compliance_audit.py`) |
| 11 | Pipeline interrumpido ante problemas críticos | Listo | Auditoría de cumplimiento (exit 1), Bandit (-ll), Gitleaks |
| 12 | **Despliegue continuo en Kubernetes** | Listo | Clúster **EKS Auto Mode** (`eks/cluster.yaml`, us-west-2): 2 réplicas `Running`, HPA con métricas reales, PVC `Bound` en gp3, pruebas de aceptación **5/5 PASS** contra el NLB internet-facing (2026-11-27) |
| 13 | **Istio para redes y métricas** | Listo | **Ejecutado sobre EKS (2026-11-28)**: `istio/deploy_istio.sh` instaló istiod + ingressgateway (Istio 1.32.0, compatible con el lab: no requiere IRSA), inyectó sidecars (`palma-bike` + `istio-proxy` 2/2), enrutó el tráfico por Gateway + VirtualService con DestinationRule (outlier ejection), y las **pruebas de aceptación 5/5 PASS contra la URL del NLB del gateway**. `istioctl proxy-status`: ambos proxies SYNCED. Capturas del pod con sidecar, de los pods de istio-system y del NLB internet-facing guardadas por el autor. |
| 14 | **AWS CloudWatch para métricas** | Listo | Logs del control plane → CloudWatch Logs (`cloudWatch.clusterLogging` en `eks/cluster.yaml`); métricas del NLB/EC2 visibles en CloudWatch. Container Insights bloqueado por el lab (requiere IRSA, `iam:CreateRole` denegado) — documentado en `eks/README.md` |
| 15 | Pruebas de aceptación antes de producción | Listo | `scripts/acceptance_tests.py`, ejecutado en el job `deploy-simulated`; reutilizable contra el clúster EKS |
| 16 | Políticas de GitHub con revisiones/aprobaciones para desplegar | Listo | Branch protection en `main` y `develop` (PR obligatorio) |

## Decisiones técnicas para la nube

### Elección: Amazon EKS

El docente indicó que faltaba uso de EKS/AWS. Se elige **EKS** porque cubre en un
solo servicio los requisitos de mayor ponderación del ET:

- **IE10 (orquestación, 15%)**: EKS es Kubernetes gestionado; los manifiestos de
  `k8s/` (Deployment 2 réplicas, Service LoadBalancer, HPA 2–5 pods) se aplican
  casi sin cambios.
- **IE11 (monitoreo y logging, 15%)**: CloudWatch Container Insights entrega
  métricas **y logs** de los pods en la consola AWS, complementando
  Prometheus/Grafana.
- **IE12**: Istio corre sobre EKS y CloudWatch es nativo de AWS.

### Gestión del costo de EKS

EKS no entra en el free tier (≈US$0.10/hora el plano de control, más nodos EC2).
Estrategia: **clúster de vida corta** — crear, desplegar, capturar evidencia de
la consola AWS y destruir (`eksctl delete cluster`). Una tarde de trabajo cuesta
≈US$2–3. Se evaluará además el acceso a créditos de AWS Academy.

### Jobs condicionales del pipeline

- La publicación en Docker Hub se activa mediante secrets
  (`DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`) para que el pipeline quede
  verde sin cuentas externas y sea fácil demostrar la activación en vivo.
- El análisis de SonarCloud **no** requiere un job de GitHub Actions: la GitHub
  App instalada en el repositorio analiza automáticamente cada pull request y
  su check bloquea el merge ante problemas críticos (quality gate).

### Quality gate de SonarCloud en acción

El PR #34 fue rechazado inicialmente por el check "SonarCloud Code Analysis"
con 3 alertas HIGH de seguridad de la cadena de suministro: exigía fijar las
GitHub Actions nuevas por hash SHA de commit en lugar de tags flotantes
(`@v2`, `@v3`). Tras fijar `gitleaks-action` y `docker/login-action` por SHA,
el check pasó. Este episodio evidencia que el pipeline interrumpe el despliegue
ante problemas críticos de seguridad y calidad (requisitos IE9/IE13 del ET).

## Declaración de uso de inteligencia artificial

Siguiendo la pauta del ET, se declara que se utilizó asistencia de IA
(Claude/Codeium) como herramienta de apoyo para redactar scripts, configurar
workflows de GitHub Actions y estructurar documentación técnica. Las
decisiones de arquitectura, la elección de la estrategia de ramificación, el
diseño del pipeline y las justificaciones son del autor del proyecto. Todo el
código generado fue revisado, probado y validado antes de versionarse.

## Trabajo pendiente

Ninguno: los 16 requisitos del ET están completos y con evidencia
(capturas de las sesiones del 2026-11-27 y 2026-11-28 guardadas por el
autor fuera del repositorio). Mejoras futuras fuera del alcance del ET:
migraciones como Job de K8s en lugar de `migrate` al arranque, y mover
la base de SQLite a un motor multi-escritor (p. ej. RDS) para operar
con N réplicas estables.
