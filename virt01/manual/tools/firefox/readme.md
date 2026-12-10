# Firefox

A Firefox browser running in a pod (`linuxserver/firefox`, KasmVNC web
desktop), at [https://firefox.k3s.nf.lab](https://firefox.k3s.nf.lab). It is
internal only (`nf-lab` issuer) and asks for a username and password.

The browser runs inside the cluster, so it can reach internal `*.nf.lab`
addresses and anything else the cluster network can. Anyone who can log in
here can browse from that position. The profile (bookmarks, logins, cookies)
is on the `firefox-config` PVC.

It runs as a single replica with `strategy: Recreate`, because the profile
cannot be shared. `/dev/shm` is a 1 Gi memory volume; with the default size,
tabs crash.

## Why not `jlesage/firefox`

That image was tried first and could not start: its `/etc/passwd`,
`/etc/group` and `/etc/shadow` are absolute symlinks into `/tmp`, and
containerd 2.2.2 (Ubuntu's package on `virt01`) fails with
`openat etc/passwd: path escapes from parent`. Setting `runAsUser: 0` did not
help. Revisit when containerd is upgraded.

## 1. Store the credentials

A person writes them to OpenBao. There is no length limit:

```bash
bao kv put secret/tools/firefox \
  CUSTOM_USER=firefox \
  PASSWORD="$(openssl rand -base64 24 | tr -d '/+=')"
```

`bao kv put` replaces the whole entry, so it also removes the old
`VNC_PASSWORD` key. Record the source in
`k8s-home-secrets/openbao/secret/tools/firefox.env`.

## 2. Deploy

```bash
kubectl apply -k "$HOME/repositories/k8s-home/virt01/manual/tools/firefox"
kubectl annotate externalsecret firefox-config -n tools force-sync="$(date +%s)" --overwrite
kubectl wait -n tools --for=condition=Ready externalsecret/firefox-config --timeout=2m
kubectl rollout status -n tools deploy/firefox --timeout=5m
kubectl wait -n tools --for=condition=Ready certificate/firefox-tls --timeout=5m
```

If the pod started before the new keys reached the Secret, it shows
`CreateContainerConfigError`; it recovers on its own once the Secret has
`CUSTOM_USER` and `PASSWORD`.

## Notes

- No public Ingress. Do not add one: the only protection is basic auth.
- Upgrade by changing the image tag; the profile on the PVC is kept.
- No Velero schedule. Losing the volume only loses the browser profile.
