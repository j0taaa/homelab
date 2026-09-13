# One public subdomain per app on this PC

Each app has an address such as `https://my-app.jaypussy.site`.

Requests travel through Cloudflare's existing wildcard DNS/HTTPS proxy,
Traefik on `cloud`, and Tailscale to Nginx on `pczao-ubuntu`. Files and app
processes live on this PC. Both machines must be online and this PC must be
awake. This is self-hosting, not Cloudflare Pages. No router port forwarding or
new Cloudflare credentials are needed.

Cloud's existing explicit app routes have priority. Unclaimed subdomains reach
this PC; Nginx returns 404 unless an app has been explicitly published. The
helper checks Cloud for an existing route before publishing a name.
Cloud's T3 route is explicitly excluded because it also uses priority 1.

## Publish

The helper is installed as `/home/jota/.local/bin/host-app`. Run it as `jota`;
it uses sudo to validate and reload the Nginx configuration.

Publish a static website's **built public output**, containing `index.html`:

```bash
host-app static my-site /absolute/path/to/project/dist
```

Your site is available at `https://my-site.jaypussy.site`. All asset paths can
start at `/` because each app has its own hostname. The helper copies a static
snapshot into `/srv/www/pc-apps/my-site/<release>/`. Run the command again to
publish a new build. Previous snapshots remain available locally for recovery.
Publish build output only; regular non-hidden files in that directory become
public. Dotfiles are excluded, symlinks are rejected, and directory listings and
write methods are blocked.

Publish an app already listening on this PC's loopback port:

```bash
host-app proxy my-app 3000
```

Your app is available at `https://my-app.jaypussy.site`. HTTP requests,
WebSockets, and streamed responses are forwarded to `127.0.0.1:3000`. Configure
the app's public URL/allowed hosts if it requires them. The helper does not
start the app; manage it with its own systemd service to survive logout/reboot.

```bash
host-app list
host-app remove my-app
```

Removal stops public routing on this PC and retains static files. No DNS edits
are needed when adding/removing apps under the existing wildcard domain.

## Operations

```bash
sudo nginx -t
sudo systemctl reload nginx
systemctl status nginx
curl -H 'Host: my-app.jaypussy.site' http://127.0.0.1:8090/
sudo tail -n 50 /var/log/nginx/pc-apps-error.log
```

Nginx starts at boot and retries if the Tailscale address is not ready yet.
It listens only on loopback and this PC's Tailscale address, port 8090. Published
apps accept origin requests from loopback and Cloud's Tailscale IP only.

Installed configuration:

- PC: `/etc/nginx/sites-available/pc-public-pages` (enabled with a symlink).
- PC: `/etc/nginx/pc-apps/<app>.conf` (managed by `host-app`).
- PC: `/etc/systemd/system/nginx.service.d/tailscale.conf`.
- Cloud: `/home/homelab/infra/dynamic/pc-public-apps.yml` (Traefik watches it).

Configuration source copies and the helper source are in this directory.
To stop all publication from this PC, use `sudo systemctl stop nginx`.
Use `sudo systemctl disable --now nginx` to keep it stopped after reboot.
Removing Cloud's `pc-public-apps.yml` route also disables publication from
this PC without affecting existing explicit routes on Cloud.

`https://hosting-check.jaypussy.site` is a small static installation check.
Remove it whenever convenient with `host-app remove hosting-check`.

Cloudflare's existing rules still apply; automated clients may receive a
Cloudflare 403 even when the origin and ordinary browser requests work.

## Restore the PC configuration

Install `nginx-light` with Ubuntu's package manager, then install the supplied
files. These paths and IP addresses are specific to this PC and this tailnet.

```bash
sudo install -d -m 755 /etc/nginx/pc-apps /etc/systemd/system/nginx.service.d
sudo install -d -o jota -g jota -m 755 /srv/www/pc-apps
sudo install -m 644 nginx-pc.conf /etc/nginx/sites-available/pc-public-pages
sudo ln -sfn /etc/nginx/sites-available/pc-public-pages /etc/nginx/sites-enabled/pc-public-pages
sudo install -m 644 nginx-tailscale.conf /etc/systemd/system/nginx.service.d/tailscale.conf
install -m 755 host-app /home/jota/.local/bin/host-app
sudo nginx -t
sudo systemctl daemon-reload
sudo systemctl enable --now nginx
sudo systemctl restart nginx
```

During initial setup the package's default site was disabled, so Nginx does
not listen on the LAN/public interfaces. On Cloud, install `pc-cloud-route.yml`
as `infra/dynamic/pc-public-apps.yml`. The running Traefik file provider watches
that directory; no container restart is required.
