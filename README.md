# nginx-with-ECH

Build drop-in nginx.org RPMs for Enterprise Linux 9 with OpenSSL 4.x statically linked into nginx, enabling the native TLS 1.3 Encrypted ClientHello (ECH) feature. The system OpenSSL package is left untouched.

## Quick start

Use a Rocky Linux 9 (or compatible EL9) build host, preferably an isolated VM/container. The default upstream versions are nginx 1.30.8 and OpenSSL 4.0.3. The build targets x86_64 and aarch64; actual target builds must be verified independently.

The official nginx.org RPM signing key must already be trusted in the host's RPM key database. On a fresh build host, follow the official [nginx Linux packages instructions](https://nginx.org/en/linux_packages.html) and independently verify the key fingerprints before importing. If build dependencies cannot be resolved, enable the appropriate EL9 development repository (CRB on Rocky Linux) according to your local policy.

```sh
bash build.sh --install-deps
```

`--install-deps` installs build prerequisites using DNF (sudo when non-root). Without it, the script assumes prerequisites are already installed. Neither mode installs nginx, changes live configuration, generates ECH keys or restarts services. Every build has an isolated RPM workspace under `dist/`.

The script downloads the official signed SRPM, verifies the OpenSSL archive checksum, patches both upstream configure invocations and builds the binary RPMs and SRPM. It preserves upstream packaging, including the main and debug binaries, and records `bundled(openssl)` and the additional license. It checks the linked OpenSSL version, absence of direct dynamic libssl/libcrypto dependencies, and presence of the ECH configuration directive before exporting packages, the spec, build log and SHA256SUMS.

## Build customization

```sh
NGINX_VERSION=1.30.7 OPENSSL_VERSION=4.0.3 BUILD_REVISION=1 \
  bash build.sh --install-deps
```

| Variable | Default | Meaning |
|---|---|---|
| `NGINX_VERSION` | `1.30.8` | Upstream nginx stable version |
| `OPENSSL_VERSION` | `4.0.3` | OpenSSL 4.x release |
| `UPSTREAM_RELEASE` | `1` | Official RPM release number |
| `BUILD_REVISION` | `1` | Custom suffix `.ech1` |
| `OUTPUT_DIR` | `$PWD/dist` | Output and retained build workspaces |
| `OPENSSL_SHA256` | pinned for 4.0.3 | Optional independently verified checksum; other releases otherwise use upstream published SHA-256 |

Expected main package: `nginx-1.30.8-1.el9.ngx.ech1.x86_64.rpm` (actual NEVRA depends on upstream packaging). To rebuild the same versions, use a new revision or output directory. The script rejects unexpected spec layouts instead of silently applying partial patches. It does not automatically rebuild separately packaged dynamic modules.

## Installation and rollback (manual)

Back up `/etc/nginx` and obtain the currently installed official RPMs before changing the production service. Check installed nginx module versions and dependencies; modules using a different OpenSSL library or nginx version may require rebuilding. In particular, do not assume `--with-compat` guarantees compatibility with all modules. Test on staging first.

```sh
rpm -q nginx
rpm -qa 'nginx*'
nginx -T 2>&1 | grep load_module || true
# Extract the new main RPM and test its binary against the existing config before installing.
# Then, in a maintenance window (official RPM scriptlets may upgrade the running service):
sudo dnf install ./dist/nginx-1.30.8-openssl-4.0.3-ech1-x86_64/nginx-1.30.8-1.el9.ngx.ech1.x86_64.rpm
sudo nginx -t
sudo systemctl restart nginx
nginx -V 2>&1
openssl version
```

To roll back, remove any ECH-only directives first, restore the previous config if necessary, and use `dnf downgrade /path/to/previous-nginx.rpm` (or `dnf reinstall` as appropriate for the package EVR), then validate and restart. Keep a copy of all affected module RPMs. A newer official nginx package may supersede the custom build. If using versionlock, remember to track and apply security updates yourself.

## ECH configuration

This repository builds the server package; it does not enable ECH automatically. Configure an ECH public name, a valid certificate for that name, an ECH PEM key/configuration generated using a separately available OpenSSL 4.x CLI, and publish an HTTPS DNS record containing the public ECHConfigList. See the upstream [ssl_ech_file documentation](https://nginx.org/en/docs/http/ngx_http_ssl_module.html#ssl_ech_file) and [nginx ECH guide](https://blog.nginx.org/blog/encrypted-client-hello-comes-to-nginx). Never publish the private ECH key. Validate actual successful ECH handshakes before production deployment. This does not guarantee reachability on every client or network.

## Maintenance and security

- Bundled OpenSSL does not receive system OpenSSL security updates. Rebuild promptly for nginx and OpenSSL security fixes, and increase the custom release revision when necessary.
- Do not assume the custom binary inherits EL9 crypto policies or FIPS validation. OpenSSL 4.0 is not LTS.
- Upstream source and package signatures/checksums are verified as described above; the locally produced RPMs are unsigned. Sign them with your own release key before distributing through a trusted repository.
- Source archives, build logs, packages and keys should not be committed. Only build scripts and documentation belong in this repository.

## Testing

```sh
bash tests/test-patch.sh
```

Local tests cover Bash syntax, expected spec mutations, both configure invocations, version overrides and rejection of unexpected/already-patched specs. These are fixture tests, not an actual EL9 package build. A complete RPM build, installation, module compatibility and ECH handshake must still be tested on the target platform.

## Upstream sources

- https://nginx.org/packages/rhel/9/SRPMS/
- https://github.com/nginx/pkg-oss
- https://www.openssl-library.org/source/

nginx and OpenSSL retain their respective upstream licenses. The repository contains only build automation and documentation, not vendored upstream source.
