# 从源码构建并发布应用镜像

先按主手册「连接集群并记录当前版本」设置环境变量。

在有构建权限的主机执行。以独立目录从固定提交导出源码，再应用附件补丁。保留完整补丁便于客户审阅每一个 HTML、Dockerfile 和服务端改动。构建镜像使用 Node.js 22。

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
