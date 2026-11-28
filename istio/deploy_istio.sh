#!/usr/bin/env bash
# Instala Istio sobre el cluster EKS de Palma Bike y enruta el trafico por el mesh.
# Requiere el cluster vivo (eks/deploy_eks.sh) y istioctl en el PATH.
#
# Uso:  bash istio/deploy_istio.sh
set -euo pipefail

NAMESPACE="palma-bike"
ISTIO_NS="istio-system"
ISTIOCTL="${ISTIOCTL:-istioctl}"
PY="${PYTHON:-python3}"
ISTIO_DIR="$(cd "$(dirname "$0")" && pwd)"

command -v "$ISTIOCTL" >/dev/null 2>&1 || { echo "ERROR: istioctl no esta en el PATH." >&2; exit 1; }
command -v kubectl >/dev/null 2>&1 || { echo "ERROR: kubectl no esta en el PATH." >&2; exit 1; }
command -v "$PY" >/dev/null 2>&1 || PY="python"

echo "== 1/7 Verificando que el cluster y la app estan vivos =="
kubectl get namespace "$NAMESPACE" >/dev/null
kubectl get deployment palma-bike -n "$NAMESPACE" >/dev/null

echo "== 2/7 Instalando Istio (perfil default: istiod + ingressgateway) =="
if kubectl get namespace "$ISTIO_NS" >/dev/null 2>&1; then
  echo "Istio ya esta instalado, se reutiliza."
else
  "$ISTIOCTL" install --set profile=default --skip-confirmation
fi

echo "== 3/7 NLB internet-facing para el ingressgateway (EKS Auto Mode) =="
kubectl patch svc istio-ingressgateway -n "$ISTIO_NS" -p '{"metadata":{"annotations":{"service.beta.kubernetes.io/aws-load-balancer-scheme":"internet-facing"}}}' >/dev/null

echo "== 4/7 Activando inyeccion de sidecar en el namespace =="
kubectl label namespace "$NAMESPACE" istio-injection=enabled --overwrite

echo "== 5/7 Aplicando Gateway, VirtualService y DestinationRule =="
kubectl apply -f "$ISTIO_DIR/10-gateway.yml"
kubectl apply -f "$ISTIO_DIR/11-virtualservice.yml"
kubectl apply -f "$ISTIO_DIR/12-destinationrule.yml"

echo "== 6/7 Service a ClusterIP (el ingreso pasa por el gateway) y reinicio con sidecar =="
kubectl patch svc palma-bike -n "$NAMESPACE" --type merge -p '{"spec":{"type":"ClusterIP"}}' >/dev/null
kubectl rollout restart deployment/palma-bike -n "$NAMESPACE"
kubectl rollout status deployment/palma-bike -n "$NAMESPACE" --timeout=600s

echo "== 7/7 Esperando NLB del gateway y pruebas de aceptacion =="
GW_HOSTNAME=""
for i in $(seq 1 30); do
  GW_HOSTNAME="$(kubectl get svc istio-ingressgateway -n "$ISTIO_NS" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
  [[ -n "$GW_HOSTNAME" ]] && break
  echo "  Esperando hostname del gateway... ($i/30)"
  sleep 10
done
if [[ -z "$GW_HOSTNAME" ]]; then
  echo "ERROR: el gateway no obtuvo hostname de LoadBalancer." >&2
  exit 1
fi

# Mismo criterio que eks/deploy_eks.sh: el NLB publica HTTP en 80; ver la
# decision documentada sobre TLS en eks/README.md.
GW_SCHEME="http"
GW_URL="${GW_SCHEME}://${GW_HOSTNAME}"
echo "Gateway de Istio expuesto en: $GW_URL"

command -v "$PY" >/dev/null 2>&1 || PY="python"
echo "Esperando publicacion DNS del gateway (max 6 min)..."
DNS_OK=0
for i in $(seq 1 12); do
  if "$PY" -c "import socket; socket.gethostbyname('$GW_HOSTNAME')" >/dev/null 2>&1; then
    DNS_OK=1
    echo "  DNS resolvio en intento $i"
    break
  fi
  echo "  Aun no resuelve... ($i/12)"
  sleep 30
done
if [[ "$DNS_OK" != "1" ]]; then
  echo "ERROR: el DNS del gateway no resolvio a tiempo." >&2
  exit 1
fi

BASE_URL="$GW_URL" "$PY" "$ISTIO_DIR/../scripts/acceptance_tests.py"

echo ""
echo "== Verificacion del mesh =="
kubectl get pods -n "$NAMESPACE" -o custom-columns="POD:.metadata.name,SIDECARS:.spec.containers[*].name"
"$ISTIOCTL" proxy-status

echo ""
echo "Istio operativo. Recuerda destruir el cluster al terminar: bash eks/destroy_eks.sh"
