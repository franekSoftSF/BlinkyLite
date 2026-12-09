# BlinkyLite — the operator's manual

This is for the people who use BlinkyLite rather than install it: an operator
issuing and verifying keys at a station, and a helpdesk person dealing with
blocked PINs. It is written to be followed at a desk, with a person and a token
in front of you.

If you want to know what the product is and whether to adopt it, read
[the overview](overview.md) instead. If you are installing it, read
[14 — Install guide](../14-install-guide.md).

Two words are used throughout, and they mean the same thing: a **key** or a
**token** is the YubiKey somebody carries. A **station** is a Windows machine in
the domain with a reader and the BlinkyLite client on it. The **console** is the
web page you open in a browser.

---

## 1. Your role decides what you see

There are three roles. You get yours from membership of an Active Directory
group, so you do not log in "as Helpdesk" — you log in as yourself and the
server works out what you may do. If you are in more than one group you get
everything those roles allow.

| | Admin | SecurityOfficer | Helpdesk |
|---|:-:|:-:|:-:|
| Issue a key at a station | yes | yes | — |
| Verify a key against the record | yes | yes | — |
| The list of issued keys | yes | yes | yes |
| An issuance's details | yes | yes | — |
| Reveal one key's PUK, with a reason | yes | yes | yes |
| Approve unblocking a PIN over the phone | yes | yes | yes |
| Reveal a management key | yes | — | — |
| The audit trail | yes | — | — |
| Issuance profiles, Kerberos keytab | yes | — | — |

**If you are Helpdesk**, nearly all of your work is in the console: find the
person's key in the list, reveal its PUK with a reason, or approve an unblock
request somebody has just read out to you over the phone. The Windows client
will sign you in and then tell you to use the console, because issuing and
verifying are not yours.

**If you are SecurityOfficer or Admin**, you issue and verify at a station, and
you have the console as well.

Two honest notes about that table. Revealing a PUK is always for one named key,
and it always asks for a reason — there is no way to get a list of PUKs, by
design. And an Admin role in BlinkyLite grants you nothing on the certification
authority: where the CA has to agree, it is your own Windows account it checks.

---

## 2. Signing in

### Your first sign-in is always in the browser

Whatever you will use afterwards, the first time you sign in it has to be the
console. A second factor is mandatory, and the console is the only place that
can show you the setup QR code for an authenticator app, and then your ten
backup codes, once.

1. Open `https://<your BlinkyLite server>/` — your administrator will have told
   you the name, something like `blinkylite.corp.example`.
2. Type your Active Directory account and password. The account may be given as
   `operator`, `DOMAIN\operator` or as a UPN.
3. Scan the QR code with an authenticator app and type the first code it shows.
4. **Write the ten backup codes down and keep them somewhere safe.** They are
   shown once, each works once, and when they run out only an Admin can give you
   new ones — and not an Admin resetting their own.

![The second step of every sign-in: touch a security key, or type a code from the authenticator app. The people, accounts and serial numbers in every picture in this manual are invented.](images/01-sign-in.jpg)

Until you have done this, every other way in answers *"second factor setup
required"* and points you back at the browser.

If the first thing you are ever shown is a request for a code rather than a QR
code, somebody else has set a factor up on your account. Report it; do not try
to work around it.

### Afterwards

| Where | How |
|---|---|
| Console | Your password and a code; or, if an administrator has set it up, your Windows session signs you in and you only type the code. If you have registered a security key, touch it instead of typing six digits. |
| Windows client at a station | The same account, and **a code from your authenticator app**. A security key does not work here — stations have no browser in them. This is why everybody needs the app even if they also carry a key. |
| PowerShell | `Connect-BlinkyLite -Server https://blinkylite.corp.example`, then the code when it asks. |

A session lasts thirty minutes and there is no renewal; signing in again is
cheap. An issuance in progress will ask you to sign in again before its next
step rather than failing.

### Adding a security key

From your name in the top bar of the console, open **My account**. It shows when
you confirmed your authenticator app, how many backup codes you have left, and
lets you add a Yubico security key. From then on, signing in to the console is
either a touch of the key or six digits, your choice each time. Only Yubico keys
are accepted, and a key is taken out of service rather than deleted.

### If sign-in refuses you

- *The password was right but you get no further* — your account is in none of
  the three groups. That is an answer, not a fault; ask for the group.
- *A correct password or a correct code is refused* — five failed attempts for
  one account in fifteen minutes and the server stops answering for a while,
  even for the right credentials. Wait, then try once.
- *A code is refused twice in a row* — check the clock on the device running the
  authenticator app. Codes last thirty seconds and the server allows one step of
  drift.

---

## 3. The console, page by page

A sidebar on the left, grouped under three headings. You only see the pages your
role may use.

![Issued keys, the page the console opens on, seen by an Admin.](images/02-issued-keys.jpg)

**Issuance → Issued keys.** The default page: every key this server has issued —
the person, their account, the key's serial number, the date and the state.
Search by name, by account or by serial number. This page never shows a PUK. All
three roles have it.

**Issuance → Tools.** The station package to download, and the one line that
tells a station where this server is. For the roles that issue.

![Tools. One installer per architecture, its checksum, and what it puts on the station.](images/13-tools.jpg)

**Helpdesk → Unblocking.** Requests to unblock a PIN that are waiting for
somebody to approve them — the subject of section 6. All three roles.

**Helpdesk → Revocations.** The queue of certificates waiting to be revoked at
the CA, and the tokens already cleared. The queue is filled here and emptied at
a station: **Carry out revocations** in the station's window, by somebody whose
own Windows account may revoke at the CA. This server never talks to the CA, so
nothing on this page revokes anything by itself. See section 9 for how far this
has actually been exercised.

![The revocation queue in the console. Asking puts a line here and nothing more.](images/09-revocation-queue.jpg)

![The other half, at a station: the queue emptied, one certificate at a time, under the operator's own identity.](images/20-revocations-carried-out.jpg)

**Administration → Audit trail.** Everything the server has written down: who,
what, which key, from where. Filter by a key's serial number. Read-only —
nothing in it can be changed or removed, by anybody, including an Admin.
Admin only.

**Administration → Settings.** The issuance profiles stations are offered, and
the Kerberos keytab. Admin only. Changing a profile takes a reason and is
recorded; it counts from the next issuance and never rewrites what has already
been issued.

![The audit trail: who, what, which key, from where. Nothing on this page can be changed or removed.](images/11-audit-trail.jpg)

![Settings. One profile per kind of card, and the keytab the server never shows again once it has it.](images/12-settings.jpg)

### Looking at one key

Click a row in **Issued keys**. All three roles see which key it is, who has it
and what state the issuance is in. Admin and SecurityOfficer also see the
details: the certificate, the attestation, the profile and template used, the CA
and request number, the operator who issued it, the station they used, and how
many times this key's PUK has been shown.

![One key, opened from the list. Everything an operator can do to a key that has already been issued is on this one panel.](images/03-key-details.jpg)

On that page is **Show PUK**. It asks for a reason — write something that will
still mean something in three months, a ticket number at least — and then shows
the eight digits. The reason, your name, your role, your address and the key's
serial number are written into the audit trail *before* the value appears on
your screen. There is no way to see a PUK without leaving that record, and that
is the point.

![Show PUK asks for the reason first, and says plainly that the reason is written down before the value appears.](images/04-puk-reason.jpg)

![The PUK itself, once the reason is written down. The eight digits here are not a real PUK.](images/05-puk-shown.jpg)

**Show management key** is the same thing for Admins, and is needed far more
rarely: it is what a tool has to present to write to the token outside
BlinkyLite.

![The same gate for the management key, which opens everything on the token rather than just the PIN.](images/06-management-key-reason.jpg)

![The management key and its algorithm. The value here is not a real one.](images/07-management-key-shown.jpg)

The other two buttons are for a key that is leaving service. **Ask for the
certificate to be revoked** puts a line into the revocation queue with a reason
for the CA and a reason for the audit trail — it does not revoke anything by
itself. **Withdraw this key** is the subject of section 6.

![Asking for a revocation. The reason at the CA and the reason in the audit trail are two different things, and both are asked for.](images/08-revocation-request.jpg)

---

## 4. Issuing a key

You will need: a station, your own Enrollment Agent certificate on it, a reader,
a factory-state YubiKey 5, and the person it is for, standing there, because
they type their own PIN and nobody else may see it.

Issuing takes under a minute when everything is in order.

![The station's one window. The person on the left, what happens on the right.](images/25-issue-steps.jpg)

1. **Open BlinkyLite on the station** and sign in (section 2). If an
   administrator has configured the server's address centrally, the address
   field shows it and cannot be edited — that is deliberate.
2. **Find the person.** Type part of their name or account and pick them from
   the list. You are picking a directory account, not typing a name: the
   certificate's subject, UPN and SID all come from the directory, so picking
   the wrong row issues a correct certificate to the wrong person.
3. **Put the token in the reader** and click **Refresh**. The line shows the
   serial number, the firmware and the state of the PIN and PUK. Check the serial
   number against the one printed on the token if it matters to you later.
4. **Pick a profile**, if you are offered a choice. A profile is the template,
   the key type and the PIN and touch policy, set centrally. Most sites have one,
   and then there is nothing to pick.
5. **Click Issue a key.** The progress list then tells you what is happening, in
   this order: the Enrollment Agent certificate is checked, the key is read, the
   PUK and management key are prepared, they are written to the token, and then
   it waits for the holder.
6. **Hand the keyboard over.** A large window asks the holder for a new PIN,
   twice. Six to eight digits; the rules reject a PIN that is too easy to guess,
   and one that matches the PUK or part of the serial number. The window says
   whether a PIN can be used while they type. **Turn away, and do not offer to
   type it for them.** You will never see this PIN and neither will the server,
   the database or any log — that is the one secret in the whole system that is
   genuinely only theirs.
7. **The rest runs by itself:** the key pair is generated on the token, the
   token's attestation is checked at the station and again at the server, the
   token signs the request, the request goes to the certification authority, the
   certificate comes back and is written to the token and read back to confirm
   it.
8. **The result.** *"The key is ready. The certificate is on it."* is what you
   are waiting for. Give the holder the token and tell them their PIN is the one
   they just typed, and that three wrong PINs will block it — and that getting it
   unblocked means ringing the helpdesk, not throwing the token away.

![Step 6, the only step that is not yours. The window is deliberately large and plain, and it says whether the PIN can be used while the holder types.](images/24-set-pin.jpg)

![The sentence you are waiting for, at the bottom of the window and at the end of the list.](images/23-issue-done.jpg)

Then hand nothing else over. The PUK is not the holder's to keep; it lives on
the server for the day they need it.

### If the certification authority has to approve it

If the result says the authority is waiting for approval, the request is
genuinely sitting in a queue at the CA for somebody to release. The issuance is
recorded with its request number and nothing is lost. When the CA has approved
it, resume that issuance rather than starting a new one — the token already
holds its PUK and management key, and a second attempt would mean a second set.

### If an issuance stops partway

Nothing is lost and nothing is left dangerous. The PUK and the management key
were created on the server **before** anything was written to the token, so a
token that received them is never a token nobody can open. Put the same token
back in the reader and issue again: BlinkyLite works out what state it is in,
uses the secrets it already recorded, and goes on. Failed issuances stay in the
record with the reason, which is why the list sometimes shows one.

### What the station refuses to do, and why

| It says | What it means | What to do |
|---|---|---|
| This key is not in a factory state, and BlinkyLite has no record of it | Somebody has personalised this token elsewhere. BlinkyLite will not overwrite secrets it does not hold | Reset it with the vendor's own tool, or with the full card management system, then issue |
| This key has no PUK | A Bio model, or a token with the PUK switched off | A key whose PIN cannot ever be unblocked is not one to issue from here |
| It cannot talk to the server | Wrong address, or the server is down | Check the address shown; the technical line under the message and the station's own log say which |
| The authority refused the request | Usually the template's permissions, or the template's display name used in place of its name | This one is for whoever administers the CA — give them the code in the message verbatim |
| It asks for the PIN of your own card while signing the request | Your Enrollment Agent certificate lives on a smart card | Normal. Type it |

The station keeps a log under your own profile — in the client, **Copy** puts it
on the clipboard and **Open folder** shows you where it is. Send that, not a
description, when you ask for help.

### Issuing from PowerShell

The module is installed with the station package and loads in PowerShell 7.6 or
newer. Today it signs in, reads tokens, searches the directory, lists issuances
and reveals a PUK — and **no issuance has yet been carried through it
end to end.** Issue from the window until that changes
([STATUS](../STATUS.md) is where it will change).

A PIN is not a parameter of any command, and never will be: a parameter ends up
in shell history and in transcripts. PUKs and management keys come back as
protected strings unless you deliberately ask for plain text.

---

## 5. Verifying a key

Somebody puts a token on the counter and asks whether it is what BlinkyLite
issued. Verifying answers that, and writes nothing to the token.

1. Put the token in the reader and open **Verify key** in the Windows client
   (Admin and SecurityOfficer; `Test-BlinkyLiteCard` does the same from
   PowerShell).
2. BlinkyLite reads the serial number, finds the issuance, and compares the
   certificate and the key pair on the token with what it recorded when it issued
   it.

Three answers:

- *The key in the reader is the key BlinkyLite issued, with the same certificate
  and the same key pair.* The token, the certificate and the record agree.
- *BlinkyLite has no record of issuing this key.* Either it came from somewhere
  else, or it was issued by a different BlinkyLite server.
- Anything else means the token and the record disagree — the certificate on it
  is not the one recorded, say. Treat it as a question worth asking rather than a
  token worth handing back.

Verification is read-only. It does not repair anything, it does not re-issue,
and it never changes the token's PIN, PUK or keys.

---

## 6. A blocked PIN

Three wrong PINs block a token. The person cannot sign in and cannot fix it
themselves: it takes the PUK, which they have never had. There are two ways to
get them going again, and both end with them choosing a new PIN that nobody
else sees.

What they need either way is the **unblock application** — one small window that
does one thing. It is on the console's sign-in page, where somebody who cannot
sign in anywhere can still reach it. It needs no account, no domain membership
and no server for the first method. It cannot issue anything.

### In person: the helpdesk reads out the PUK

Use this when the person is in front of you, or when you can hand them something
on paper.

**You, in the console:** find their key in **Issued keys**, open it, click
**Show PUK**, type a reason that says how you know who you are dealing with, and
read out or write down the eight digits.

**Them, in the unblock application:** put the key in the reader, choose **I have
the PUK**, type the PUK, then type their new PIN twice. *"Done. The new PIN works
now"* and they can sign in to Windows again.

Three things to know. A wrong PUK is counted and the window says how many
attempts are left; when they run out, the token has to be issued again from
scratch. The new PIN may not be the PUK you just read out — the rules reject it,
because unblocking to a value a stranger just heard is not unblocking. And the
unblock itself happens at the token with no server involved, so what the audit
trail records is **you revealing the PUK, and why** — which is the part worth
recording.

### Over the telephone: nobody says the PUK out loud

Use this when the person is somewhere else. It is the better way, and it exists
because a PUK read down a phone line stays in the notebook of whoever heard it.

**Them:** open the unblock application, choose **Unblock over the telephone**,
and click to ask for a code. The window shows a short code like `ABC-DEF` and
waits.

**Them, to you, on the phone:** they read the code out. They never read out
anything secret, and the code alone is useless to anybody who overhears it —
their workstation holds a secret of its own that it drew when it asked.

**You, in the console:** open **Helpdesk → Unblocking**. The waiting request is
there with the code, where it came from, when it was asked and when it stops
being valid. Check the code matches what they just read you, **satisfy yourself
that they are who they say they are**, and type your reason. The reason is a
sentence about how you know who is calling: you recognised the voice, you rang
them back on the number in the directory, their manager confirmed it. Three
months later that sentence is the only thing that explains the decision. Then
click **Approve** — or **Refuse**, which is a perfectly good answer when
something does not add up.

![The unblocking page with nobody waiting. A request appears here by itself the moment somebody asks for a code.](images/10-unblocking.jpg)

**Them, again:** their window notices the approval, collects the PUK by itself
over the encrypted connection, and asks them for a new PIN. The PUK is never
spoken, never shown to either of you, and can be collected only once.

A request nobody approves within ten minutes expires, and they ask for a new
code. Approving is open to all three roles — the same roles that may reveal a
PUK by hand.

### When neither way can help

- **The PUK is blocked too.** The window says so plainly. Nothing at the token
  can help any more and the person needs a key issued again.
- **The token has no PUK** (a Bio model). Same answer, for the same reason.

In both cases the honest thing is to say the token is finished and start an
issuance, rather than spending attempts to find out.

### A key that has gone out of use

When a token is lost, destroyed or wiped somewhere else, the right thing is to
**withdraw** it rather than pretend the record still describes something. After
a withdrawal nobody can reveal that key's PUK or management key and remote
unblock requests for it stop working, because the record stops claiming to know
a secret that no longer opens anything. Nothing is deleted — the history stays.
The same token, if it has been reset elsewhere, can be issued afresh.

This is built and tested but has not yet been exercised on a real issuance in a
lab; check [STATUS](../STATUS.md) before relying on it.

Withdrawing is a record. **Clear token**, at the station, is the physical half:
it writes down a revocation request for every certificate on the token and then
resets the token itself. It asks for a reason, then shows what it is about to
file, asks for a code from your authenticator app and makes you say in as many
words that nothing on the token can be recovered afterwards. Nothing about this
is reversible, which is why it asks three times.

![Clear token, step one: the reason, before anything is written down.](images/21-clear-token-reason.jpg)

![Step two: what will be filed, a second factor, and a sentence you have to tick.](images/22-clear-token-confirm.jpg)

---

## 7. Things not to do

Short list, each one for a reason somebody has already paid for.

- **Do not read a PUK out over the phone.** Use the telephone unblock above. It
  exists precisely so that a PUK never reaches a conversation.
- **Do not type somebody's PIN for them**, and do not watch while they do.
- **Do not write a PUK down anywhere but the audit trail.** The server already
  knows it. A copy in a spreadsheet is a copy that outlives the token.
- **Do not reveal a PUK without a reason that means something.** "test" is a
  reason you will not be able to explain later.
- **Do not approve a telephone unblock on the strength of the code alone.** The
  code proves somebody has a workstation and a token. It proves nothing about
  who they are — and the serial number is printed on the token, where anybody
  holding it can read it.
- **Do not hand out the Lab-edition command-line tool** to a station. The
  package a station gets cannot reset or personalise a token, and that is a
  feature.
- **Do not share an account.** Every entry in the audit trail names whoever's
  token was used.

---

## 8. When something does not work

| What you see | What it is | What to do |
|---|---|---|
| *Second factor setup required*, in the client or in PowerShell | That account has never signed in to the console | Sign in to the console in a browser first — always, for every operator |
| The client signs you in and offers nothing | You are Helpdesk. Issuing and verifying are not yours | Use the console |
| A correct password is refused | Too many failed attempts recently, for that account or from that address | Wait a few minutes and try once |
| *Sign in with Windows* gives a 401 | The server is not set up for Windows sign-in, or your browser does not treat the site as local | Sign in with your password instead, and mention it to your administrator |
| The station cannot reach the server | The address, or the server | Read the technical line under the message; send the station's log |
| The certification authority refuses the request | Its template configuration or your permissions on it | Pass the exact code on to whoever administers the CA |
| Issuance stops at *the server is checking the attestation* | The server would not accept the evidence about the token | Try once more with the same token; if it happens again, stop — that check exists to catch a tampered station, and it should not be worked around |
| A token reads as a different serial number than the one printed on it | It is in a reader the system names differently, which is harmless | Trust what the window shows; it asked the token |
| The console looks like unstyled HTML | A server-side problem, not yours | Report it with the page you were on |

Three habits make every one of these shorter: note the key's serial number, note
the time, and send the station's log rather than a description of it.

---

## 9. What is not here yet

So that you do not go looking for it. The current state of every part of the
product is in [STATUS](../STATUS.md), which is kept honest rather than
encouraging.

- **Issuing from PowerShell** has not been carried through end to end. Issue
  from the window.
- **Resuming an interrupted issuance from the console** is not built. Resume at
  the station, with the same token.
- **Clearing a token and revoking its certificates** has been carried out at a
  station against a real certification authority, once, in a lab — and that is
  the whole of the evidence. [STATUS](../STATUS.md) is the current word on it.
  Until a second person has done it without this page open beside them, check
  in the certification authority's own console afterwards that the certificate
  you meant to revoke is the one that was revoked. The intended flow is in
  [13 — Recycle](../13-recycle.md).
- **Nothing warns anybody that a certificate is about to expire.** A notice
  through a Microsoft Teams bot is designed and not built. Until it exists,
  expiry is something your own calendar has to know about.
- **A security key cannot sign you in at a station**, only in the browser. Keep
  the authenticator app.
- **Unblocking a PIN on Linux** is not available; the unblock application is
  Windows only.
- The unblock application, in both of its modes, **has not yet met a genuinely
  blocked PIN** in a lab. It is expected to work and it has been tested; the
  first time you use it in anger, treat a surprise as worth reporting rather
  than as something you did wrong.

---

## Where to read next

| If you want to | Read |
|---|---|
| Decide whether BlinkyLite fits, or explain it to somebody | [The overview](overview.md) |
| Install or re-configure the server | [14 — Install guide](../14-install-guide.md) |
| Understand one issuance in technical detail | [02 — Issuing a key](../02-issuance.md) |
| Understand what protects the secrets | [04 — Security](../04-security.md) |
| Know what is finished and what is not | [STATUS](../STATUS.md) |
