# Chart information

helm chart location: [  ](https://github.com/pgadmin-org/pgadmin4/blob/master/pkg/helm/README.md)

>Deploying the chart

```bash
helm repo add dpage/pgadmin4-helm oci://docker.io/dpage/pgadmin4-helm
helm repo update
```

```bash
cd ~/repositories/k8s-home
helm upgrade pgadmin virt01/manual/databases/pgadmin4 -n databases \
  -f virt01/manual/databases/pgadmin4/values.yaml --wait --timeout 5m
kubectl rollout status deploy/pgadmin4 -n databases
```
