# Build and publish the application image

First set the environment variables in the guide’s “Connect to the cluster and record its revision” section.

On a build host, export the pinned commit to a fresh directory outside the repository. Apply the supplied patch there. It contains each HTML, Dockerfile and server-side change for review. The instrumented image uses Node.js 22.

```bash
cd "$KIT"
BUILD=$(mktemp -d)
git clone https://github.com/CYSingAlex0706/CCG_POC.git "$BUILD/repo"
mkdir "$BUILD/app"
git -C "$BUILD/repo" archive \
  c0474954a0f99882d0a468ec6557daedcfa76a25:NodeJS_MSSQL | tar -x -C "$BUILD/app"
cd "$BUILD/app"
git apply --check "$KIT/manifests/application-source.patch"
git apply "$KIT/manifests/application-source.patch"
test -s public/js/guance-rum.js
TAG=c047495-aks1-$(date +%Y%m%d%H%M%S)
IMAGE="$ACR.azurecr.io/chinachem/properties-web:$TAG"
az acr login -n "$ACR"
docker buildx build --platform linux/amd64 -t "$IMAGE" --push .
cd "$KIT"
bash manifests/deploy-web.sh "$TAG"
kubectl -n "$NS" get pods -o \
  'custom-columns=NAME:.metadata.name,INIT:.spec.initContainers[*].name'
```
