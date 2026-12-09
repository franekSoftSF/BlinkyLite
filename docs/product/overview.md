# BlinkyLite — product overview

BlinkyLite issues a smart-card logon certificate onto a YubiKey 5 from
Microsoft Active Directory Certificate Services, records the token's PUK and
management key where they can be found again, and lets a helpdesk give the PUK
back to the person who needs it. That is the whole product.

It is **not** a card management system. There is no lifecycle engine, no
renewal scheduler, no background agent, no inventory workflow. If you are
looking for those, you are looking for the full product this one was cut down
from. BlinkyLite exists for the team that has an enterprise CA, has bought a
box of YubiKeys, and needs to hand them out this month without buying a CMS to
do it.

This document is for somebody deciding whether to adopt it. The people who will
operate it want [the manual](manual.md) instead.

---

## The problem it solves

Issuing a PIV certificate to somebody else's token is a short technical job
surrounded by three ways to lose:

**You cannot issue a logon certificate to a user from that user's own
machine.** The private key has to be generated on the token the person will
carry, by somebody holding the token, while the certificate has to name *them*
— their subject, their UPN, their SID. Windows has a mechanism for exactly this,
Enroll On Behalf Of: an operator with an Enrollment Agent certificate signs a
request on the holder's behalf. It works, and it is fiddly enough that most
organisations either buy a card management system or write a script that nobody
dares to touch afterwards.

**A token that is personalised properly has secrets nobody can remember.** A
YubiKey leaving a factory state should not keep the factory PUK or the factory
management key — those are published constants. Replace them with random values
and you have created two secrets per token. Three wrong PINs later, somebody
needs the PUK, and if it is on a sticky note, in a spreadsheet, or nowhere, the
token is scrap.

**Nobody can later say who got what.** When a certificate turns up on the CA
and nobody knows which operator issued it, to which serial number, or who
authorised the PUK being read out over the phone last March, the audit question
has no answer.

BlinkyLite answers those three and stops. The CA issues, Active Directory says
who people are, the station writes to the token, and a small server keeps the
secrets and the trail.

---

## Who it is for

An organisation that already has an Active Directory domain and a Microsoft
enterprise CA, that wants smart-card logon on YubiKeys, and whose issuing is
done by people rather than by a workflow — a few operators at a desk, or at a
counter, with the holder standing in front of them. Tens to low thousands of
tokens is the shape it is built for: the database is small, the audit trail is
never pruned, and nothing in it is batched.

It fits badly where issuance has to be unattended, where the token population
needs managing rather than handing out, or where you need renewals, holds, or a
self-service portal. Those are CMS features and they are deliberately absent.

---

## What is in the box

Five programs, one of which runs on a server and four of which run on Windows.

| Part | Where it runs | What it is for |
|---|---|---|
| **Server** | Linux, in Docker | Signs operators in against Active Directory, keeps the encrypted PUKs and management keys, keeps the audit trail, answers the station and the console. It never touches a token and never talks to the CA. |
| **Web console** | a browser, served by nginx on the same host | The list of issued keys, one key's PUK with a reason, the issuance details, the audit trail, the issuance profiles, the station downloads, and the approvals for unblocking a PIN over the phone. |
| **Windows client** | the operator's station | Issues a key and verifies a key. This is the only part that writes to a token during issuance. |
| **PowerShell module** | the operator's station, PowerShell 7.6+ | The same engine without a window, for operators who would rather type. |
| **Unblock application** | the card holder's own machine | One window: a blocked PIN in, a new PIN out. No sign-in, because somebody with a blocked PIN has nothing to sign in with. |

The client and the PowerShell module share one issuance engine, so a card
issued from a console and a card issued from a window are personalised by the
same code in the same order.

![The console's main page: every key this server has issued. The people, accounts and serial numbers in the pictures in this document are invented.](images/02-issued-keys.jpg)

![One key, opened from that list. A PUK is never in the list — only here, one card at a time, and only after a reason has been written down.](images/03-key-details.jpg)

---

## What a deployment looks like, end to end

Three machines with three jobs, and none of them can do another's. The server
can be stolen and no certificate is issued from it; the station can be stolen
and it holds no PUK.

```mermaid
flowchart LR
    subgraph station["Station — Windows, domain-joined"]
        wpf["BlinkyLite client<br/>+ card reader"]
    end
    subgraph server["Server — Linux, Docker"]
        nginx["nginx :443"] --> api["BlinkyLite server"]
        api --> db[("PostgreSQL<br/>secrets, audit trail")]
    end
    subgraph domain["Active Directory + ADCS"]
        dc["Domain controller"]
        ca["Certification authority"]
    end

    wpf -->|"HTTPS: who am I, give me a PUK"| nginx
    wpf -->|"DCOM: issue this certificate"| ca
    api -->|"LDAPS: who is this, what groups"| dc
```

Getting from nothing to an issued card is five stages. Each one is a morning at
most, and each one blocks the next.

**1. Active Directory.** A read-only service account for looking users up, and
three groups whose SIDs you write down — one for each role. The groups for the
two issuing roles are the same groups that hold Enroll on the Enrollment Agent
template, so "who may issue" is one list rather than two that drift apart.

**2. The CA and the template.** A smart-card logon template whose issuance
requirements demand one authorised signature with the Certificate Request Agent
policy, whose subject is built from the directory rather than from the request,
and on which the operator groups hold Read and Enroll. Plus an Enrollment Agent
certificate for at least one operator, in their own certificate store.

**3. The server.** Unpack the deployment bundle from a release onto a Linux host
with Docker, and run one setup script. It asks for the server's name, imports
your TLS certificate, generates the secrets once, probes LDAPS, validates the
three group SIDs, takes the CA configuration string and the template name,
writes the environment file, sets the file owners, and brings the stack up.
PostgreSQL starts, three database roles are created, a one-shot container
applies the schema as the schema owner, and only then does the server start as
the application role. It finishes by asking its own health endpoint.

Docker Desktop on Windows works for a pilot and is a poor production server —
it is a desktop application that needs somebody signed in, and file permissions
do not survive the boundary into a Linux container. A small Linux VM is the
production answer.

**4. The first sign-in, and the stations.** Every operator's first sign-in
happens in the browser, because a second factor is mandatory and the console is
the only place that can show the setup code once. Then one command on the server
fetches the station packages from the release and puts them on the console's
Tools page, where a station finds them already pointed at the server it will
talk to. The station package needs no installer, no .NET and no signature: unzip
and run. One Group Policy registry value tells the whole fleet where the server
is, so nobody types an address.

**5. The first card.** An operator signs in at a station, finds the person,
picks a profile, the holder types their own PIN, and the certificate is written
to the token and read back. The full walk-through is in
[14 — Install guide](../14-install-guide.md), which explains every answer the
setup script wants and what happens when it is wrong.

### The one thing with no recovery path

One file on the server — the key-encryption key — encrypts every PUK and every
management key in the database. Lose it and every row is still there and not one
of them can be read. Copy it off the host at install time, to somewhere that is
**not** where the database backups go: whoever holds both holds every PUK you
ever issued, and whoever holds one holds nothing.

---

## What it requires

**Active Directory.** A domain, a read-only service account that can read other
accounts' group membership, LDAPS (there is no option without TLS), and three
groups given by SID. Optionally a Kerberos keytab, if operators are to be signed
in by their Windows session instead of typing an AD password.

**Microsoft ADCS.** An enterprise CA, a smart-card logon template configured for
Enroll On Behalf Of as described above, and an Enrollment Agent certificate per
issuing operator. Restricted Enrollment Agents on the CA is recommended.
BlinkyLite has no CA of its own and will not talk to anything but ADCS through
the mechanism built into Windows.

**A host for the server.** Linux with Docker Engine 24+ and `docker compose`
2.24 or newer; two cores and 2 GB of RAM is enough, four and 4 GB is
comfortable; 20 GB of disk to start, because the database grows with each
issuance and the audit trail is never pruned. Inbound 443, outbound 636 to the
domain controllers, a DNS A record matching the name on the TLS certificate
(an A record, not a CNAME, or Windows sign-in fails silently), and NTP.

**Operator stations.** Windows 10 or 11, x64 or ARM64, domain-joined, with the
operator signed in on a domain account — submitting the request to the CA uses
DCOM and needs a domain identity. A USB port and the token's CCID interface. For
the PowerShell route, PowerShell 7.6 or newer; the module is on .NET 10 and
Windows PowerShell 5.1 will not load it.

**A machine for unblocking a PIN.** Windows with a reader. No domain, no
Enrollment Agent certificate, no account in BlinkyLite.

**Tokens.** YubiKey 5, and nothing else. Measured on firmware 5.4.3 through
5.8.0, both management key algorithms. A YubiKey Bio has no PUK, so a blocked
PIN there cannot be unblocked and BlinkyLite says so instead of pretending.
Thales/SafeNet IDPrime MD cards are not supported and will not be: the card has
no PIV applet at all.

---

## The three roles

Roles come from membership of the three Active Directory groups and travel in
the token the server issues. An operator in several groups gets the union; an
operator in none gets no token at all, with a message saying the password was
right and the account has no role.

| | Admin | SecurityOfficer | Helpdesk |
|---|:-:|:-:|:-:|
| Issue a key | yes | yes | — |
| Verify a key against the record | yes | yes | — |
| The list: person, serial, date, state | yes | yes | yes |
| An issuance's details: certificate, attestation, operator | yes | yes | — |
| Reveal one key's **PUK**, with a reason | yes | yes | yes |
| Approve unblocking a PIN over the phone | yes | yes | yes |
| Reveal a **management key** | yes | — | — |
| The audit trail | yes | — | — |
| Issuance profiles and the Kerberos keytab | yes | — | — |

Two things about that table are deliberate and worth stating plainly.

**Helpdesk sees a list, never details.** The list endpoint returns a different
object from the details endpoint — a Helpdesk account does not receive fields
that the console then declines to draw. A PUK is always revealed for one named
key, after the operator types a reason, and there is no request anywhere that
returns more than one PUK.

**A role in BlinkyLite grants nothing on the CA.** The station submits and
revokes under the operator's own Windows identity, and the CA decides whether
they may. If the role mapping and the CA permissions drift apart, BlinkyLite
will let somebody click and the CA will refuse — which is visible, rather than
absent.

Every reveal of a PUK or a management key is an audit event with the actor, the
role, the source address, the key's serial number and the reason, written
**before** the value is returned. There is no other route to the stored secrets,
and the audit trail has no delete.

![The gate in front of a PUK. The reason is not a formality: it reaches the audit trail before the value reaches the screen.](images/04-puk-reason.jpg)

![The audit trail an Admin reads afterwards. Sign-ins, refusals, reveals and unblocks, each with its reason.](images/11-audit-trail.jpg)

---

## What BlinkyLite does not do

This is not a list of missing work. Each of these was considered and left out,
and most of them have a sibling product or a Windows tool that does them
properly. A tool that quietly grows one of these stops being this tool.

**It does not manage a card's life after issuance.** No PUK change or rotation,
no PIN policy changes on a live token, no `SET PIN RETRIES`. The full card
management system this product was cut down from does that. BlinkyLite issues,
verifies, and unblocks a PIN.

**It does not renew anything, and it does not publish a CRL.** Expiry and
revocation lists belong to ADCS. BlinkyLite knows when a certificate it issued
expires and does nothing about it.

**It does not run without an operator.** Issuance is interactive and
synchronous, at a station, with the holder present to type their own PIN. There
is no background agent, no job queue, no scheduled enrolment.

**It has no certificate authority of its own**, and no CES/CEP, no Samba
alternative. ADCS, through the mechanism built into Windows, or nothing.

**It does not give a card a second certificate, or write to a token outside
issuance.** Verification is read-only: the serial, the certificate and the
attestation are read out of the token and compared with the record, and nothing
is written. Across the whole product there are exactly three places that write
to a token, each of them narrow on purpose: issuance, the single unblock command
in the unblock application, and the reset step of clearing a token, which
happens only with the server's authorisation.

**It does not reset a token outside that one step.** Returning a token to its
factory state is a bench job, and the bench tool is not in any installer. The
package a station gets cannot reset or personalise a token at all.

**It has no editor for the role mapping.** Which AD group means which role lives
in the server's configuration file, changed by whoever administers the server.
Issuance profiles do have a screen, because template names change more often
than roles do.

**It does not take a PIN anywhere near the server.** The holder types their PIN
at the station, it is checked against the rules, it is written to the token, and
it is zeroed. It is in no message, no database column, no log line, and no
command parameter — a parameter would end up in shell history.

**It will not put a certificate on hold.** A hold can be undone, so a token
BlinkyLite called revoked would not be.

**It does not support cards without a PIV applet.** That decision is final for
Thales/SafeNet IDPrime MD, measured rather than assumed.

The authoritative version of this list, with the reasoning for each entry, is
"Out of scope" in [05 — Roadmap](../05-roadmap.md#out-of-scope).

---

## What exists today, and what does not

The honest state of every part of the product is [STATUS](../STATUS.md), with a
machine-readable twin beside it. Read it before you plan a rollout; it is kept
truthful rather than encouraging, and a feature is only called finished when
somebody who did not build it has checked it. The short version, at the time of
writing:

**Working, and demonstrated on real hardware against a real domain and a real
CA:** the server in Docker behind nginx; sign-in from Active Directory with a
mandatory second factor, by password or by the operator's Windows session;
issuance from the Windows client, including the certificate signing a user in to
Windows through the PIV driver built into Windows with no vendor middleware; the
encrypted secrets and the audit trail; a deployment from a published bundle onto
a clean Linux host, against a real domain and a real CA; and upgrading a live
server without losing the database, done by somebody who had not written the
script.

**Built and tested, but not yet exercised in a lab:** a Helpdesk account's own
view of the console, an Admin revealing a management key, and "Verify key" at
the station or from PowerShell. The unblock application has not yet met a
genuinely blocked PIN, in either of its two modes; the telephone flow has run
end to end in the lab on a token whose PIN still worked, and refusing a request
and letting a code expire have not been tried.

**Not available yet, and not to be planned around:**

- **Issuing from the PowerShell module.** The module loads and reads, but no
  issuance has gone through it. Issue from the Windows client.
- **Recovering an interrupted issuance** from the console. The design is
  written and the data model supports it; the feature is not built.
- **Clearing a token and revoking its certificates** ("Recycle"). Most of it is
  written and some of it has been deployed, but no station has carried a token
  through it, so treat it as unavailable and keep revocation in the CA's own
  console for now. The design is [13 — Recycle](../13-recycle.md).
- **The expiry notice through a Microsoft Teams bot.** Designed, scheduled for
  after 1.0, not started. Nothing in BlinkyLite tells anybody their certificate
  is about to expire.
- **A Linux agent for unblocking a PIN.** Same: after 1.0, not started.
- **Exporting to the full card management system.** Designed, not built. Plan
  on it as an intention, not a capability.
- **A security key on a station.** A FIDO2 key can be the second factor in the
  browser; the station takes a code from an authenticator app and nothing else.
  Every operator therefore needs the app, whatever else they have.

---

## Licensing and provenance

Apache License 2.0. The PIV layer, the attestation checks and the hardware rules
come from the full card management system this product was cut down from, where
they were measured on real tokens;
[06 — What comes from Blinky](../06-from-blinky.md) says what was carried over.

BlinkyLite is not affiliated with or endorsed by Yubico. "YubiKey" and "PIV"
appear here to name the hardware and the standard it is written against.

---

## Where to read next

| If you want to | Read |
|---|---|
| Operate it: issue, verify, unblock a PIN | [The manual](manual.md) |
| Install it, from nothing to an issued card | [14 — Install guide](../14-install-guide.md) |
| Know exactly what has to exist first | [11 — Requirements and deployment](../11-requirements-and-deployment.md) |
| Know what is really finished | [STATUS](../STATUS.md) |
| Understand the design and the decisions behind it | [01 — Architecture](../01-architecture.md) |
| Understand one issuance, step by step | [02 — Issuing a key](../02-issuance.md) |
| Review the security model | [04 — Security](../04-security.md) |
