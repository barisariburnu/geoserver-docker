# GeoServer AI agent installation guide

Use this runbook to install GeoServer from scratch on the authorized Linux host with this repository's Docker Compose configuration. Run the commands in order, check their results, and investigate the first failure before continuing. Report the checks you completed. This runbook is self-contained.

## 1. Identify the host and installation inputs

| Input | Instructions |
| --- | --- |
| Target host and access | Use the Linux host and SSH account provided by the operator. Run `hostname`, `id`, and `uname -m` to confirm the session before making changes. Verify the host key through a trusted channel before the first SSH connection. |
| Source revision | Use the revision specified by the operator. Otherwise, check out the latest commit on `main` and record the commit in the installation report. |
| Installation directory | Use the designated empty directory or select a new directory you can write to. Relative data paths resolve from this checkout. |
| Persistent data | Use an empty, writable absolute path for `GEOSERVER_DATA_ROOT`, or use the default data directories inside the checkout. If a separate disk is required, set `GEOSERVER_DATA_MOUNT` to the actual mount point and verify it with `findmnt`. |
| Database | Enable the `local-db` profile when local PostGIS is requested. For an external database, obtain the connection and schema details through a private channel. A database is optional for starting GeoServer. |
| Network access | Bind GeoServer and Nginx to loopback by default. If network access is requested, verify the hostname, port, bind address, and local paths to the TLS certificate chain and private key. |

If the target or authorization is unclear, request only the missing information. Check for existing `geoserver`, `geoserver-nginx`, and, if applicable, `postgis` containers and their ports. If a separate installation already uses any of these resources, select an isolated target or report the conflict. When resuming your own installation, reuse its `.env`, directories, and containers. Preserve existing services and data directories.

## 2. Prepare Docker and the repository

1. Check the platform and available resources with `cat /etc/os-release`, `df -h`, `free -h`, `docker info`, and `docker compose version`. The image with Oracle and ECW support has been verified on Linux/amd64. If Docker Engine or Compose is missing, follow the official package installation steps for the host distribution. If administrative access is required and unavailable, report what you completed and what remains. [Docker Engine](https://docs.docker.com/engine/install/) and [Docker Compose](https://docs.docker.com/compose/install/)
2. Clone this repository into the new installation directory. If your checkout already exists, inspect its remote, branch, and working tree. Switch to the requested ref if one was supplied.

   ```bash
   git clone https://github.com/barisariburnu/geoserver-docker.git
   cd geoserver-docker
   git rev-parse HEAD
   ```

3. Set `umask 077`. For a new setup, run `cp .env.example .env` and `chmod 600 .env`. Edit the local file with the settings below. Generate each password separately with `openssl rand -hex 32` and write it directly to the protected file. Keep passwords out of command arguments, terminal output, and Git. Treat `.env` as a settings file.

   - Set `GEOSERVER_ADMIN_USER` and `GEOSERVER_ADMIN_PASSWORD`.
   - Set `GEOSERVER_DATA_ROOT` and, when applicable, `GEOSERVER_DATA_MOUNT`. Create an absolute data root only where authorized.
   - Set `INITIAL_MEMORY` and `MAXIMUM_MEMORY`. The initial heap must fit within the maximum. Leave RAM for Docker, the operating system, and other services.
   - For local PostGIS, set `COMPOSE_PROFILES=local-db`, `POSTGRES_DB`, `POSTGRES_USER`, and a separate `POSTGRES_PASSWORD`. GeoServer connects to `postgis:5432` on the Compose network.
   - Set `GEOSERVER_PORT`, `NGINX_HTTP_PORT`, and `NGINX_HTTPS_PORT`. Use `ss -ltn` and Compose to check for port conflicts. If a loopback test port is occupied, choose an available one and record it.

4. If SELinux is enabled, install the labeling tools from the distribution packages. RHEL-based systems provide them in `policycoreutils-python-utils`. The `manage.sh setup` command checks the configured data mount. For a custom TLS directory, verify that the directory dedicated to this application has a label the container can read.

## 3. Prepare and start the services

Run these commands from the repository and check each exit status. If `setup` stops midway, inspect the error and the directories already created before retrying. If an SELinux rule already exists, verify the relevant directory label before making further changes.

```bash
docker compose config --quiet
bash manage.sh setup
bash manage.sh start --build
docker compose ps
```

The build uses a digest-pinned GeoServer base image and prepares the Oracle and GDAL ECW components. If a dependency download fails, inspect the build output. If the operator supplies a verified registry image, set `GEOSERVER_IMAGE`, pull it with `docker compose pull geoserver`, and start it with `bash manage.sh start --no-build`. If startup or a health check fails, start with `docker compose logs --tail 100 geoserver nginx`.

### Enable HTTPS when requested

The repository's Nginx configuration loads `NGINX_SSL_DIR/ingress/*.conf`. Place the authorized certificate chain and private key in the application's TLS directory. Use the [TLS server block in the quickstart](QUICKSTART.md#https-ve-sunucu-açılışı) to proxy `/geoserver/` to `http://geoserver:8080`. Set `GEOSERVER_JAVA_OPTIONS=-DPROXY_BASE_URL=<https-url>/geoserver` and `GEOSERVER_CSRF_WHITELIST` using the actual hostname and any required public port. Verify the file permissions and ensure the certificate covers the hostname.

On loopback, validate the configuration with `docker compose exec -T nginx nginx -t`, reload Nginx, and test HTTPS with a trusted CA. Keep TLS verification enabled. Once HTTPS passes, set `NGINX_BIND_ADDRESS` to the approved IP address and, if needed, set `NGINX_HTTP_BIND_ADDRESS` separately. Apply the Compose configuration again. Limit DNS and firewall changes to the authorized address and port. If the deployment uses a separate data disk, configure Docker to wait for the mount at boot. For a checkout at `/opt/geoserver`, the repository also provides a [systemd unit](geoserver.service).

## 4. Verify and report

1. Run `docker compose ps` and confirm GeoServer is healthy and the requested services are running. Use `docker inspect` to confirm `/opt/geoserver/data_dir` is mounted from the expected persistent host directory. The `uploads` subdirectory can be used for file delivery.
2. Set `GEOSERVER_PORT` in the shell to the configured HTTP port. If HTTPS was requested, also repeat the WMS check against the real HTTPS URL with certificate validation enabled.

   ```bash
   base="http://127.0.0.1:${GEOSERVER_PORT:-8080}/geoserver"
   curl --noproxy '*' -fsS -o /dev/null "$base/web/"
   curl --noproxy '*' -fsS "$base/ows?service=WMS&version=1.3.0&request=GetCapabilities" |
     python3 -c 'import sys, xml.etree.ElementTree as E; assert E.parse(sys.stdin).getroot().tag.split("}")[-1] == "WMS_Capabilities"'
   bash manage.sh verify-oracle
   docker compose exec -T geoserver gdalinfo --format ECW
   ```

3. Sign in to the web interface with the dedicated GeoServer administrator account, or use HTTP Basic Auth with `/geoserver/rest/about/version.json`. Read the password from the protected local source. The Oracle check verifies the installed libraries. Test an actual Oracle or external PostGIS connection with a separate query only when that access is authorized.
4. If the `local-db` profile is enabled, confirm this query returns a version.

   ```bash
   docker compose --profile local-db exec -T postgis sh -ec      'psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atc "SELECT PostGIS_Version()"'
   ```

5. Report the target host, source commit, installation directory, data root, service URL, and test results. Distinguish which optional services were configured and verified. Keep credentials out of the report.
