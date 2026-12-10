# Firefox

A Firefox browser running in a pod (`linuxserver/firefox`, KasmVNC web
desktop), at [https://firefox.k3s.nf.lab](https://firefox.k3s.nf.lab) (`nf-lab` issuer,
DNS to `traefik.k3s.nf.lab`) and publicly at
[https://firefox.nforcer.com](https://firefox.nforcer.com)
(`letsencrypt-production` issuer, DNS to `dual.nforcer.com`). Both ask for a
username and password.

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

Argo CD manages this app (`tools` ApplicationSet, path
`virt01/automated/tools/firefox`), so merging to `main` deploys it. Store the
credentials first (step 1). The ExternalSecret refreshes hourly; to pick up a
changed entry at once:

```bash
kubectl annotate externalsecret firefox-config -n tools force-sync="$(date +%s)" --overwrite
kubectl get application firefox -n argocd
kubectl rollout status -n tools deploy/firefox --timeout=5m
kubectl wait -n tools --for=condition=Ready certificate/firefox-tls --timeout=5m
```

If the pod started before the new keys reached the Secret, it shows
`CreateContainerConfigError`; it recovers on its own once the Secret has
`CUSTOM_USER` and `PASSWORD`.

## Notes

- **Public exposure.** `firefox.nforcer.com` gives anyone on the internet a
  login prompt in front of a browser that sits inside the cluster network.
  Basic auth is the only protection: use a long random `PASSWORD`, and note
  there is no lockout or two-factor. To close it, delete `firefox-ext-ingress`
  from `ingress.yaml`; Argo CD prunes it.
- Upgrade by changing the image tag; the profile on the PVC is kept.
- No Velero schedule. Losing the volume only loses the browser profile.
