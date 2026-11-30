# Mount Google Drive on Ubuntu Server (google-drive-ocamlfuse + systemd)

Mounts a personal Google Drive at `/mnt/gdrive`, readable by a normal user, and started automatically at boot.

**Tested on:** Ubuntu server, personal `@gmail.com` account, OAuth authentication.

> **Note:** Do not use a service account with `-serviceaccountuser` for a personal Gmail. Impersonation needs Google Workspace domain-wide delegation, and without it the mount is empty. Use OAuth instead.

## 1. Prerequisites

- `google-drive-ocamlfuse` installed (binary at `/usr/bin/google-drive-ocamlfuse`; check with `which google-drive-ocamlfuse`)
- A Google Cloud project with the **Google Drive API** enabled
- An OAuth client ID of type **Desktop app** (APIs & Services → Credentials)
- Your Gmail address added under **OAuth consent screen → Test users** if the app is in testing mode

## 2. Allow non-root users to use `allow_other`

```bash
sudo sed -i 's/^#user_allow_other/user_allow_other/' /etc/fuse.conf
grep user_allow_other /etc/fuse.conf    # should print: user_allow_other
```

## 3. Create the mount point

```bash
sudo mkdir -p /mnt/gdrive
sudo chown <user>:<user> /mnt/gdrive
```

## 4. Authorize (run as the user who will own the mount)

Run as the normal user, not root, so the credentials land in `~/.gdfuse/default`.

```bash
google-drive-ocamlfuse -headless -label default -id YOUR_CLIENT_ID -secret YOUR_CLIENT_SECRET
```

1. Open the printed URL in a browser on any machine and approve access.
2. The browser then redirects to `http://127.0.0.1:8080/?...&code=...` and shows a "connection was reset" error. This is expected, and the error page does not matter.
3. Copy the value after `code=` (up to the next `&`) from the address bar.
4. Replace `%2F` with `/` (`4%2F0Ab...` becomes `4/0Ab...`).
5. Paste it at the `Please enter the verification code:` prompt.

The code is single-use and expires in a few minutes. If you get `invalid_grant`, restart the command and repeat quickly.

## 5. Test a manual mount

```bash
google-drive-ocamlfuse -o allow_other /mnt/gdrive
ls /mnt/gdrive
fusermount -u /mnt/gdrive
```

## 6. Create the systemd service

```bash
sudo tee /etc/systemd/system/gdrive.service > /dev/null <<'EOF'
[Unit]
Description=Google Drive (ocamlfuse)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=<user>
Environment=HOME=/home/<user>
ExecStart=/usr/bin/google-drive-ocamlfuse -o allow_other /mnt/gdrive
ExecStop=/bin/fusermount -u /mnt/gdrive
Restart=on-failure
RestartSec=10
StandardInput=null

[Install]
WantedBy=multi-user.target
EOF
```

Replace `<user>` with the account that owns `/mnt/gdrive` and `~/.gdfuse`.

Enable and start it:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now gdrive.service
systemctl status gdrive.service --no-pager
ls /mnt/gdrive
```

## 7. Cleanup

- Remove any `google-drive-ocamlfuse ... fuse ...` line from `/etc/fstab` so it doesn't conflict with the service.
- Delete unused service-account credentials (`/root/.gdfuse/default/service-account.json`) and revoke the key in Google Cloud.

## Day-to-day commands

```bash
sudo systemctl restart gdrive.service        # restart the mount
sudo systemctl stop gdrive.service           # unmount
journalctl -u gdrive.service -n 30 --no-pager   # logs
cat ~/.gdfuse/default/gdfuse.log             # tool log
```

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| Mount is empty (only `.Trash`, `.shared`) | Service account without delegation. Use OAuth (step 4). |
| `Permission denied` for a normal user | Mounted as root or without `allow_other`. Mount as the user and use `-o allow_other` (steps 2 and 6). |
| `Transport endpoint is not connected` | Stale mount. Run `sudo fusermount -uz /mnt/gdrive`, then restart the service. |
| `mount -a` does nothing | The fstab entry has `noauto`. Use the systemd service instead. |
| Service hangs, then `start operation timed out` / `fuse_loop failed` | `Type=forking` with a tool that stays in the foreground. Use `Type=simple`. |
| `unknown option '-f'` | This tool has no `-f` flag. Use `-d` to force foreground with FUSE debug output. |
| Service exits immediately with status 0 | The tool daemonized. Add `-d` to `ExecStart`: `-d -o allow_other`. |
| Prompts for a verification code under systemd | The token is invalid or missing. Re-run step 4 as the service user. |
| `.desktop` files for Docs/Sheets | These are Google Docs links. Set `-docsmode libreoffice` or `msoffice` for real files (clears cache). |
| Cache growing large | Set `max_cache_size_mb` in `~/.gdfuse/default/config`. |