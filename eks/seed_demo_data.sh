#!/usr/bin/env bash
# Siembra datos de demo (marca, 3 productos e imagen) en el cluster EKS.
#
# Con el PVC montado (k8s/05-deployment.yml) la base SQLite y los media son
# compartidos por todas las replicas, por lo que sembrar en un solo pod hace
# visible el catalogo en todo el deployment.
#
# Uso:  bash eks/seed_demo_data.sh
set -euo pipefail

NAMESPACE="${NAMESPACE:-palma-bike}"

kubectl exec deployment/palma-bike -n "$NAMESPACE" -- python manage.py shell -c '
import io
from PIL import Image, ImageDraw
from django.core.files.base import ContentFile
from articulos.models import Marca, Producto
m, _ = Marca.objects.get_or_create(nombreMarca="Trek")
items = [
    ("Bicicleta Mountain Bike", 250000),
    ("Bicicleta Urbana", 180000),
    ("Bicicleta BMX", 150000),
]
buf = io.BytesIO()
img = Image.new("RGB", (300, 200), (13, 110, 253))
d = ImageDraw.Draw(img)
d.text((20, 90), "Palma Bike", fill=(255, 255, 255))
img.save(buf, format="PNG")
for n, p in items:
    prod, _ = Producto.objects.get_or_create(
        nombre=n, defaults={"precio": p, "nombreMarca": m, "stock": 10})
    if not prod.imagen:
        prod.imagen.save("placeholder.png", ContentFile(buf.getvalue()), save=True)
print("Catalogo:", list(Producto.objects.values_list("nombre", "precio")))
'
