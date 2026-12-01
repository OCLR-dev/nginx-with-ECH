# nginx-with-ECH

Build drop-in nginx.org RPMs for Enterprise Linux 9 and 10 with OpenSSL 4.x statically linked into nginx, enabling the native TLS 1.3 Encrypted ClientHello (ECH) feature. The system OpenSSL package is left untouched.

## Quick start

Use a Rocky Linux 9 or 10 (or a compatible EL distribution) build host, preferably an isolated VM/container. The default upstream versions are nginx 1.30.8 and OpenSSL 4.1.0. The build targets x86_64 and aarch64; actual target builds must be verified independently.

The official nginx.org RPM signing key must already be trusted in the host's RPM key database. On a fresh build host, follow the official [nginx Linux packages instructions](https://nginx.org/en/linux_packages.html) and independently verify the key fingerprints before importing. If build dependencies cannot be resolved, enable the appropriate EL development repository (CRB on Rocky Linux) according to your local policy.

```sh
bash build.sh --install-deps
```

`--install-deps` installs build prerequisites using DNF (sudo when non-root). Without it, the script assumes prerequisites are already installed. Neither mode installs nginx, changes live configuration, generates ECH keys or restarts services. Every build has an isolated RPM workspace under `dist/`.

The script downloads the official signed SRPM, verifies the OpenSSL archive checksum, patches both upstream configure invocations and builds the binary RPMs and SRPM. It preserves upstream packaging, including the main and debug binaries, and records `bundled(openssl)` and the additional license. It checks the linked OpenSSL version, absence of direct dynamic libssl/libcrypto dependencies, and presence of the ECH configuration directive before exporting packages, the spec, build log and SHA256SUMS.

Both build scripts use HTTP/1.1, a 30-second connection timeout and up to two retries for transient errors. Permanent HTTP errors such as 400 are not repeatedly retried. OpenSSL downloads fall back from GitHub Releases to the SourceForge release mirror and must match the pinned or independently verified SHA-256. HTTPS certificate verification remains enabled.

### Download troubleshooting

If GitHub release downloads return HTTP 400 or HTTP/2 protocol errors, the scripts automatically try the mirror. To use a local release tarball instead (including one copied from another host):

```sh
OPENSSL_SOURCE_FILE=/path/to/openssl-4.1.0.tar.gz bash build-openssl.sh
OPENSSL_SOURCE_FILE=/path/to/openssl-4.1.0.tar.gz bash build.sh
```

Alternatively set `OPENSSL_SOURCE_URL` to a trusted HTTPS release archive URL.
The SHA-256 check is mandatory for all paths, including local files. For a
non-default OpenSSL release, supply an independently verified `OPENSSL_SHA256`
if GitHub's upstream checksum cannot be downloaded. Do not substitute a GitHub
auto-generated source archive for the official release tarball.

## Automatic RPM releases

Every six hours GitHub Actions checks the nginx.org stable source RPM indexes for EL9 and EL10. It selects the newest nginx version and upstream package revision available for both. The release tag also records the pinned OpenSSL version and local build revision. Scheduled runs skip versions already published.

The workflow builds nginx and the standalone OpenSSL CLI package (`nginx-ech-tools`) in Rocky Linux 9 and 10 containers on native x86_64 and aarch64 runners. Once all four builds pass the packaged-binary checks, it publishes the unsigned binary RPMs, one SRPM per package and EL version, and a combined `SHA256SUMS` file. Download the RPM matching your OS major version and architecture from [GitHub Releases](https://github.com/OCLR-dev/nginx-with-ECH/releases). To verify one download, place it alongside the manifest and run `sha256sum --ignore-missing -c SHA256SUMS`.

Pushes to `main` and manual runs on `main` also check for a release. Pull requests build and test the packages. Each build’s Actions artifact contains a directory for each package with its spec, log, RPMs, and checksums.

## Build customization

```sh
NGINX_VERSION=1.30.7 OPENSSL_VERSION=4.1.0 BUILD_REVISION=1 \
  bash build.sh --install-deps
```

| Variable | Default | Meaning |
|---|---|---|
| `NGINX_VERSION` | `1.30.8` | Upstream nginx stable version |
| `OPENSSL_VERSION` | `4.1.0` | OpenSSL 4.x release |
| `UPSTREAM_RELEASE` | `1` | Official RPM release number |
| `BUILD_REVISION` | `2` | Custom suffix `.ech2` |
| `OUTPUT_DIR` | `$PWD/dist` | Output and retained build workspaces |
| `OPENSSL_SHA256` | pinned for 4.1.0 | Optional independently verified checksum; other releases otherwise use upstream published SHA-256 |

Expected main package: `nginx-1.30.8-1.el9.ngx.ech2.x86_64.rpm` (actual NEVRA depends on upstream packaging). To rebuild the same versions, use a new revision or output directory. The script rejects unexpected spec layouts instead of silently applying partial patches. It does not automatically rebuild separately packaged dynamic modules.

## Installation and rollback (manual)

Back up `/etc/nginx` and obtain the currently installed official RPMs before changing the production service. Check installed nginx module versions and dependencies; modules using a different OpenSSL library or nginx version may require rebuilding. In particular, do not assume `--with-compat` guarantees compatibility with all modules. Test on staging first.

```sh
rpm -q nginx
rpm -qa 'nginx*'
nginx -T 2>&1 | grep load_module || true
# Extract the new main RPM and test its binary against the existing config before installing.
# Then, in a maintenance window (official RPM scriptlets may upgrade the running service):
sudo dnf install ./dist/nginx-1.30.8-openssl-4.1.0-ech2-el9-x86_64/nginx-1.30.8-1.el9.ngx.ech2.x86_64.rpm
sudo nginx -t
sudo systemctl restart nginx
nginx -V 2>&1
openssl version
```

To roll back, remove any ECH-only directives first, restore the previous config if necessary, and use `dnf downgrade /path/to/previous-nginx.rpm` (or `dnf reinstall` as appropriate for the package EVR), then validate and restart. Keep a copy of all affected module RPMs. A newer official nginx package may supersede the custom build. If using versionlock, remember to track and apply security updates yourself.

## OpenSSL CLI RPM

Build a separate CLI package on EL9 or EL10 (EL9 installation example):

```sh
bash build-openssl.sh --install-deps
sudo dnf install ./dist/nginx-ech-tools-4.1.0-ech2-el9-$(uname -m)/nginx-ech-tools-4.1.0-2.el9.ech.$(uname -m).rpm
openssl-ech version
openssl-ech ech -help
openssl version
```

The package installs `/usr/bin/openssl-ech` and private configuration in
`/etc/opt/nginx-ech-tools/`. It statically links OpenSSL libraries, requires
system CA certificates, and does not replace system OpenSSL. Use
`OPENSSL_VERSION`, `BUILD_REVISION`, `OUTPUT_DIR`, and `OPENSSL_SHA256`
as with the server build. The package is unsigned; sign before distribution.
Its RPM build includes a real ECH key-generation smoke test; the full upstream
OpenSSL test suite is not run. Use the system CA bundle explicitly when testing
TLS, or supply `CA_FILE` to the helper. Rebuild both RPMs for OpenSSL security
updates.

## ECH configuration

This repository does not enable ECH automatically. Configure an ECH public name, a valid certificate for that name, an ECH PEM key/configuration generated using the packaged OpenSSL 4.x CLI, and publish an HTTPS DNS record containing the public ECHConfigList. See the upstream [ssl_ech_file documentation](https://nginx.org/en/docs/http/ngx_http_ssl_module.html#ssl_ech_file) and [nginx ECH guide](https://blog.nginx.org/blog/encrypted-client-hello-comes-to-nginx). Never publish the private ECH key. Validate actual successful ECH handshakes before production deployment. This does not guarantee reachability on every client or network.

### Generate, deploy and verify

Choose a public DNS name you control and provision a valid certificate for it.
The example names and paths below are placeholders. The private key directory
must be writable only by the trusted administrator.

```sh
sudo install -d -m 0700 /etc/nginx/ech
ECH_CONFIG=$(sudo ./generate-ech.sh ech.example.net /etc/nginx/ech/current.pem.ech)
```

The script prints only the public ECHConfigList to stdout and refuses to
overwrite any existing key. Copy and adapt [examples/00-ech.conf](examples/00-ech.conf)
and [examples/ech-public.conf](examples/ech-public.conf), enable TLS 1.3,
retain existing log settings, and run `sudo nginx -t` followed by
`sudo systemctl reload nginx`. Ensure the public name certificate is valid.
Test before publishing DNS:

```sh
./verify-ech.sh your-service.example.net 192.0.2.10:443 "$ECH_CONFIG"
```

Publish an HTTPS ServiceMode record for the real service (keep existing A/AAAA
records and any required HTTPS parameters): `1 . ech="<public base64>"`.
Never publish the private PEM. After DNS propagation:

```sh
./verify-ech.sh your-service.example.net
```

DNS discovery accepts a single direct HTTPS record with an ECH parameter.
For multiple records, aliases, or complex service targeting, explicitly
select the intended endpoint and public config. The probe verifies hostname
and CA trust, requires an HTTP response, and prints a unique request path.
Check the nginx ECH access log for the probe with `ECH=SUCCESS` and the expected
outer and inner names. A TLS/HTTP response alone is not claimed as proof of ECH
acceptance. The helper does not test browser or encrypted DNS behavior.
Install `bind-utils` for DNS discovery if needed.

### Rotate keys safely

```sh
NEW_CONFIG=$(sudo ./rotate-ech.sh ech.example.net \
  /etc/nginx/ech/current.pem.ech /etc/nginx/ech/next.pem.ech)
```

The rotation helper stages a new private key, prints the new public config,
and displays the two directives in the correct order (new first, old second).
Manually replace the existing directives in the same nginx context, validate
and reload, then verify both public configs before publishing the new DNS
record. Keep the old key configured until the old DNS TTL/cache and rollback
window expire. Only then remove the old directive, reload, and securely retire
the old key. Do not overwrite a live key in place. The helper never edits DNS,
nginx configuration, or services, and never deletes old keys.

Use `OPENSSL_BIN=/path/to/openssl` with the helper scripts for an alternate
trusted OpenSSL 4.x CLI. Do not run unreviewed scripts as root.

## Maintenance and security

- Bundled OpenSSL does not receive system OpenSSL security updates. Rebuild promptly for nginx and OpenSSL security fixes, and increase the custom release revision when necessary.
- Do not assume the custom binary inherits system crypto policies or FIPS validation.
- Upstream source and package signatures/checksums are verified as described above; the locally produced RPMs are unsigned. Sign them with your own release key before distributing through a trusted repository.
- Source archives, build logs, packages and keys should not be committed. Only build scripts and documentation belong in this repository.

## Testing

```sh
bash tests/test-patch.sh
bash tests/test-ech-tools.sh
bash tests/test-openssl-source.sh
```

Local tests cover spec patching, version overrides, EL platform detection, and source checksum verification. The ECH helper tests use a mock CLI to check key-file permissions, overwrite refusal, and staged rotation. Test installation, module compatibility, and the ECH handshake on your target system.

## Upstream sources

- https://nginx.org/packages/rhel/9/SRPMS/
- https://nginx.org/packages/rhel/10/SRPMS/
- https://github.com/nginx/pkg-oss
- https://www.openssl-library.org/source/

## License

This repository’s build automation, tests, and documentation are covered by the [MIT License](LICENSE). nginx and OpenSSL retain their respective upstream licenses.
