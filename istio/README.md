# Istio sobre EKS — service mesh de Palma Bike (IE12 / ET-13)

> **Verificado en producción real (2026-11-28)**: ejecutado sobre el clúster
> EKS Auto Mode en Kubernetes 1.36 con Istio 1.32.0 — pruebas de aceptación
> **5/5 PASS contra la URL del NLB del gateway**, sidecars `SYNCED`
> (`istioctl proxy-status`) y Service de la app en `ClusterIP`. Requisito 13
> del ET completo.

Istio gestiona el ingreso del microservicio (Gateway + VirtualService) y añade
resiliencia entre réplicas (DestinationRule con detección de outliers), que es
lo que el EFT pide en el requisito 13 sobre redes y métricas.

## Archivos

| Archivo | Propósito |
|---|---|
| `10-gateway.yml` | Gateway de ingreso en el `istio-ingressgateway` (puerto 80) |
| `11-virtualservice.yml` | Rutea el tráfico del gateway hacia el Service `palma-bike` |
| `12-destinationrule.yml` | `outlierDetection`: eyecta endpoints con 3 errores 5xx consecutivos |
| `deploy_istio.sh` | Runbook ejecutable: instala Istio, activa sidecars, enruta y verifica |

## Prerequisitos

1. El clúster EKS vivo (`eks/deploy_eks.sh`).
2. `istioctl` en el PATH. En Windows se puede bajar a `aws-tools/`:
   https://istio.io/latest/docs/setup/getting-started/#download
   Probado con **istioctl 1.32.0** (`istioctl version --remote=false`).
3. Credenciales del Learner Lab vigentes (sesión ~4 h).

## Ejecución

```bash
bash istio/deploy_istio.sh
```

Qué hace, en orden: verifica el clúster → instala Istio (perfil default:
istiod + ingressgateway) → anota el Service del gateway como
`internet-facing` (EKS Auto Mode crea NLB interno por defecto) → activa la
inyección de sidecars en el namespace `palma-bike` → aplica Gateway,
VirtualService y DestinationRule → pasa el Service de la app a `ClusterIP`
(el ingreso queda exclusivamente por el mesh) → reinicia los pods para que
levanten con sidecar → espera el NLB y el DNS → ejecuta las **pruebas de
aceptación 5/5 contra la URL del gateway** → imprime `proxy-status`.

## Qué capturar como evidencia del ET

1. `kubectl get pods -n palma-bike` — cada pod muestra **2 contenedores**
   (`palma-bike` + `istio-proxy`)
2. `istioctl proxy-status` — sidecars `SYNCED`
3. La **URL del NLB del gateway** cargando la tienda (el ingreso ya no pasa
   por el Service de la app)
4. `kubectl get svc -n istio-system istio-ingressgateway` — NLB público
5. Pruebas de aceptación 5/5 PASS contra el gateway
6. Consola AWS: segundo NLB `istio-ingressgateway` en EC2 → Load Balancers
   (además del que crea Auto Mode al inicio)

## Notas técnicas

- **Sin IRSA y sin problema:** Istio corre como pods normales, no necesita
  roles IAM, así que las restricciones del Learner Lab no lo afectan.
- **HTTP en el gateway:** mismo criterio aceptado para el NLB de la app; la
  decisión de TLS está documentada en `eks/README.md` (S5332 de SonarCloud
  resuelta como *Won't Fix* con justificación).
- **El Service pasa a ClusterIP:** la salida del balanceador original se
  limpia sola al aplicar el patch; el controlador de Auto Mode elimina el
  NLB anterior.
- **Costo:** el mesh añade ~2 pods (istiod + ingressgateway); destruir el
  clúster al terminar con `eks/destroy_eks.sh` limpia todo.
