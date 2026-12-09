<p align="center">
  <img src="brand/blinkylite-logo.png" alt="BlinkyLite — Secure credentials. Simply." width="640">
</p>

# BlinkyLite

Issues YubiKey 5 keys from Microsoft ADCS by Enroll On Behalf Of: it issues a
key, lets you verify it, and lets the holder unblock their own PIN with a PUK
from the helpdesk. **It is not a card management system** — and that is a
decision, not a gap.

This repository holds the **documentation and the releases**. There is no
source code here and there will not be: it lives in a private repository.

## Deploy it

Take the deployment bundle from the
[latest release](https://github.com/franekSoftSF/BlinkyLite/releases/latest)
and run one script. No source code, no build, no .NET to install.

```bash
sudo mkdir -p /opt/blinkylite
sudo tar xzf blinkylite-deploy-0.1.195.tar.gz -C /opt/blinkylite --strip-components=1
cd /opt/blinkylite && sudo ./setup.sh
```

On Windows with Docker Desktop, unpack `blinkylite-deploy-0.1.195.zip`,
enter the one directory it contains, and run `pwsh -File .\setup.ps1` from an
elevated prompt.

The script checks the host, imports your TLS certificate from a `.pfx`, creates
every secret with the right owner, asks for the directory, the three AD groups
and the CA, writes `.env`, then pulls the images and starts the stack. It will
not start a stack it knows is broken, and it can be run again — it keeps every
secret that already exists.

Every answer it asks for, why it asks, and what goes wrong when one is wrong:
**[14 — Install guide](docs/14-install-guide.md)**. Start there.

## What is in a release

| File | What it is |
|---|---|
| `blinkylite-deploy-<version>.tar.gz` / `.zip` | the server: compose files, `setup.sh`, `setup.ps1`, the database init scripts and the documentation |
| `blinkylite-station-win-x64.zip` | the issuing station: the WPF client, the PIN unblock application and the command-line tool — self-contained, unzip and run |
| `blinkylite-station-win-arm64.zip` | the same for ARM64 laptops |
| `blinkylite-powershell-<version>.zip` | the binary module for pwsh 7.6+ |
| `blinkylite-station-win-x64.msi` / `-arm64.msi` | the same station as an installer: Start menu entry, desktop shortcut, `blinkylite-cardlab` on the command line. Needs an administrator |
| `blinkylite-unlock-win-x64.msi` / `-arm64.msi` | the PIN unblock application on its own, installed for one person - no administrator needed |
| `blinkylite-overview-<version>.pdf` | what BlinkyLite is, what it does and what it refuses to do - for somebody deciding whether to use it |
| `blinkylite-manual-<version>.pdf` | the manual: issuing a key, unblocking a PIN, revoking and clearing one, with screenshots |
| `SHA256SUMS.txt` | checksums for all of the above |
| `BlinkyLite-Client-<version>-x64.msix` / `-arm64.msix` | the station as an installer: Start menu entry, desktop shortcut, `blinkylite-cardlab` on the command line |
| `BlinkyLite-Unlock-<version>-x64.msix` / `-arm64.msix` | the PIN unblock application on its own, for a machine that must not be able to issue anything |
| `BlinkyLite-SelfSigned.cer` | the certificate the MSIX packages are signed with — read the paragraph below before installing one |
| `SHA256SUMS-msix.txt` | checksums for the MSIX packages and the certificate |

The MSI installers are the ones a release builds. An MSI installs without a
signature - Windows names an unknown publisher and asks - so CI can make them,
and the Unlock one installs for a single person, which matters when somebody
whose PIN is blocked has no administrator rights.

The MSIX packages are not built by CI — they are signed with a key that is not
exportable and lives on one machine, and an unsigned MSIX cannot be installed, so
a CI-built one would be a download that does not work. They are attached to a
release by hand, which means a release may not have them.

**They are signed with a self-signed certificate** (`CN=BlinkyLite`), not by a
certificate authority anybody trusts. A station installs one only after that
certificate is in its store — `BlinkyLite-SelfSigned.cer` into **Trusted People**
on the local machine (Trusted People, not Trusted Root: it then vouches for
installing this package and for nothing else). Without it `Add-AppxPackage` fails
with `0x800B0109`. For anything past an evaluation, sign the station yourself with
a code-signing certificate from your own CA, which your domain machines already
trust — then no new trust has to be granted to anybody, including us.

The station zips need neither an installer nor a signature, which is why they are
the shorter way to try this.

## Images

The server and the web console are published to the GitHub Container Registry.
Nothing has to be built:

```bash
docker pull ghcr.io/franeksoftsf/blinkylite-server:0.1.195
docker pull ghcr.io/franeksoftsf/blinkylite-web:0.1.195
```

The version number is shared by both images. A running server reports its own
version at `/health` and shows it in the console's sidebar, so you can always
see what you are talking to.

What the images do **not** carry, and what has to come from outside: the TLS
certificate, the key that encrypts the secret envelopes (the KEK), the key that
signs tokens, the database passwords and the LDAP service account. The
deployment script creates or asks for all of them;
[11](docs/11-requirements-and-deployment.md) has the details — including why a
database backup without the KEK is useless, and why that is intended.

## Documentation

The **product overview** and the **user manual** are in
[docs/product](docs/product) and, as PDFs to hand to somebody, attached to every
release.

| Document | About |
|---|---|
| [14 — install guide](docs/14-install-guide.md) | **from nothing to an issued card**, step by step |
| [11 — requirements and deployment](docs/11-requirements-and-deployment.md) | what has to exist: the server, AD, the CA, the station |
| [01 — architecture](docs/01-architecture.md) | what it is made of, and why that way |
| [02 — issuance](docs/02-issuance.md) | what happens on the card, step by step |
| [03 — data model](docs/03-data-model.md) | the tables, and what is not in them |
| [04 — security](docs/04-security.md) | the secrets, the roles, the second factor |
| [05 — roadmap](docs/05-roadmap.md) | the patches and their definitions of done |
| [07 — database](docs/07-database.md) | the `bl_*` functions, the roles, the error codes |
| [08 — languages](docs/08-localization.md) | four languages and the rules for writing them |
| [12 — hardware notes](docs/12-hardware-notes.md) | what was measured on real cards |
| [13 — recycle](docs/13-recycle.md) | wiping a token and revoking its certificates |
| [STATUS](docs/STATUS.md) | **what actually exists**, and what is only written |

English is the primary language; the Polish translation of every document is in
[docs/pl](docs/pl). The documentation is anonymised: the domain, account and
machine names in it are examples.

## Status

This is not a released product. [docs/STATUS.md](docs/STATUS.md) separates what
has been verified on a real card, in a real domain and against a real CA from
what merely passes its tests — together with the reason something has not been
verified yet. Read it before putting this in front of users.

## Author

Szymon Frankiewicz — [frankiewicz.com.pl](https://frankiewicz.com.pl) ·
[digitalworkspace.pl](https://digitalworkspace.pl)

Licence: [Apache 2.0](LICENSE).
