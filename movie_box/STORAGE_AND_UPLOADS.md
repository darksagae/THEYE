# Catalogue storage and public uploads

A proposal, not a built thing. Nothing in this document is implemented.

Read `README.md` first — particularly *On streaming current films*, which sets
the line this document extends from hosting to uploading.

Three questions:

1. Where do we get enough storage for a catalogue of films?
2. Can we let the public upload, with us reviewing what comes in?
3. Where does Telegram fit?

## 1. Storage: the bill is egress, not disk

A 90-minute film in a three-rung 1080p/720p/480p HLS ladder is roughly **3 GB
stored** and roughly **1.5–2 GB delivered per view** — a viewer pulls one rung,
not all three. So 1,000 views a day is about **60 TB/month leaving the origin**.

Same 60 TB, different providers:

| Provider | Egress for 60 TB |
|---|---:|
| AWS S3 direct | ~$5,400 |
| Cloudflare Stream | ~$2,700 |
| Bunny CDN (EU/NA) | ~$600 |
| Backblaze B2 direct, past the 3× free tier | ~$510 |
| Backblaze B2 through Cloudflare | **$0** |
| Cloudflare R2 | **$0** |

The spread is not a factor of two, and it is not something you negotiate down at
our size. Every other decision here is downstream of picking a zero-egress
origin, so pick one first.

At 1,000 titles (3 TB stored) plus that 60 TB delivered:

| Provider | Storage | Egress | Total | Trade |
|---|---:|---:|---:|---|
| **Cloudflare R2** | $45 | $0 | **$45** | Nothing on delivery; we build transcode + signed URLs |
| **Backblaze B2 + Cloudflare** | $18 | $0 | **$18** | Two vendors to wire together; cheapest cold tier |
| iDrive e2 | $15 | fair-use | $15 | "Free" egress is a policy, not a contract — archive only |
| Hetzner Object | ~$16 | 1 TB/TB incl. | ~$16+ | Included egress runs out at 3 TB; EU-only latency |
| Bunny Stream | $30 | $600 | $630 | Encoding, player, token auth and DRM included |
| Cloudflare Stream | $450 | $2,700 | $3,150 | Priced per minute regardless of size — punishes long-form |
| AWS S3 + CloudFront | $69 | $5,400 | $5,469 | Not a candidate; listed so nobody proposes it again |

**Use the top two together.** Catalogues are long-tail — a tenth of the titles
take nearly all the views. Masters and the cold tail live on B2 at $6/TB; what
people actually watch lives on R2; a lifecycle rule moves titles between them.
At 30 TB that split is roughly $180/month rather than $450.

### The cost nobody budgets for

HLS turns one film into hundreds of small requests. At 6-second segments a
90-minute view is ~900 GETs, so 5,000 views/day is ~135M Class B operations a
month — about $48 on R2 for requests alone.

Two fixes, both free:

- **10-second segments** instead of 6.
- A **Cloudflare cache rule** in front of the bucket on a custom domain, so
  popular segments are served from cache and never reach R2.

Do both before launch, not after the first surprising invoice.

### Ladder, not resolution

If the audience is East Africa, a **360p rung at ~600 kbps** is worth more than
a 4K rung will ever be, and offline download beats adaptive streaming. Movie Box
already keeps a local database and caches artwork, so it is most of the way
there. Every download that replaces three re-streams cuts egress by two-thirds.

Note also that Bunny bills African and Middle Eastern regions at several times
the EU/NA rate, which quietly changes that $600 figure if viewers are where we
think they are.

## 2. Public uploads

### The rule the whole design hangs on

**Never serve from the bucket the public wrote to.**

A public upload endpoint that writes into the delivery bucket means that for
some window — however long the review queue is — this domain is hosting *and
serving* whatever was uploaded. That window is what turns a media product into a
piracy host. Three buckets remove it:

| Bucket | Access | Holds |
|---|---|---|
| `incoming` | write-only, presigned, no CDN | raw uploads; lifecycle-deleted after 30 days if unreviewed |
| `quarantine` | private, signed reads for reviewers only | passed the automated gate, awaiting a human |
| `published` | CDN origin, signed playback | transcoded ladder only — the master never moves here |

Bytes move forward only, and only a human moves them across the last boundary. A
takedown becomes one state change plus a cache purge.

### Pipeline

1. **Earn the right to upload.** Account, verified contact, accepted terms
   before the upload control appears. A verified phone number is stronger
   identity than an email address here, and it is what makes a ban cost
   something.
2. **Presigned multipart URL** issued by a Worker after a quota check. Bytes go
   browser→storage and never transit our server — cheaper, and the only version
   that survives a 4 GB file on a connection that drops twice. Quotas from day
   one: max file size, max pending items per account, max GB/month.
3. **Structured rights claim, not a checkbox.** The uploader picks exactly one
   basis and fills its fields: *I made this* / *public domain* (year and reason)
   / *Creative Commons* (which licence) / *I hold distribution rights* (document
   attached). A free-text "I own it" box is worthless in a dispute; a structured
   claim is evidence, and it is what makes terminating a repeat infringer
   defensible.
4. **Automated gate** (below).
5. **Human approval, always.** No automated path to publish. One named reviewer;
   two for anything flagged. Decision logged with who and when.
6. **Transcode, then publish.** Only after approval — encoding before review
   means paying to encode what we are about to reject.

### The gate

Review throughput caps how open we can be, so the job is to make a decision take
ten seconds.

Machine checks, before a human looks:

- `ffprobe` — is it really video? Duration, codec, resolution, container intact.
- **SHA-256** against everything ever rejected or taken down.
- **Perceptual hash** (pHash, or FFmpeg's MPEG-7 signature) against that same
  list. This catches a re-encode, crop or resolution change of something already
  removed — the ordinary way a takedown gets defeated.
- **TMDB title match.** If the declared title matches a commercial film still in
  copyright, flag or auto-reject. Cheap and high-signal.
- **Malware scan** on the container.
- **Contact sheet** — 12 frames across the runtime. This one artefact is what
  makes review fast: a studio logo, a rental watermark or a cinema-camera frame
  is obvious at a glance.

The reviewer sees, on one screen: contact sheet, declared rights basis and
evidence, `ffprobe` summary and gate flags, the uploader's history (approved,
rejected, strikes), the TMDB match, and three buttons — approve, reject with a
reason, escalate.

Reject reasons are a fixed list, not free text. They become the strike
categories, and a strike counter is the difference between a repeat-infringer
policy that protects us and one that does not.

### What must exist before the first outside upload

The moment strangers can upload, this stops being software we sell and becomes a
service we are responsible for.

- [ ] **DMCA designated agent** registered with the US Copyright Office ($6) and
      published on the site. Without the registration there is no safe harbour
      at all — not reduced, none.
- [ ] **Repeat-infringer policy**, written *and actually enforced*. Courts have
      voided safe harbour for policies that existed only in the terms of service.
- [ ] **Takedown intake and counter-notice flow** — published address and form,
      timestamped logs, removal as a one-operation action.
- [ ] **UK Online Safety Act duties.** On a `.uk` domain, once users can upload
      to each other this is a regulated user-to-user service. The illegal-content
      duties apply *regardless of size*: a documented risk assessment, reporting
      and complaints mechanisms, a named accountable person.
- [ ] **A lawyer reads it.** The above is the shape of the problem, researched
      but not legal advice.

### Recommendation: contributors, not open upload

Do not open uploads to the general public as step two. Run an **invited
contributor programme** — verified filmmakers, local studios and rights holders,
access granted by a human.

Same product, a fraction of the review load, and the rights story is clean
because the uploader *is* the rights holder. "Bring your film, reach every TV box
in the country" is a better pitch than "anyone can upload", and it is the one
that can be defended in a letter.

Open public upload stays on the roadmap. It becomes reasonable once the
contributor programme has shown that review throughput and takedown rate are
numbers we can live with.

## 3. Telegram

**Telegram carries decisions. R2 carries bytes.**

Where it genuinely fits:

- **The moderation console.** A bot posts each pending upload into a private
  reviewers group — contact sheet, metadata, rights claim, uploader history —
  with inline *Approve / Reject / Escalate* buttons; the callback hits a Worker
  that moves the state. Reviewers work from their phones, and phase 2 ships
  without building a review UI at all. This is the highest-value use by far.
- **Operations alerting** — upload spikes, failed scans, storage thresholds, a
  takedown notice arriving.
- **Contributor intake** — a bot that collects the rights declaration and hands
  back a presigned upload URL.
- **Distribution** — a public channel announcing new titles with deep links into
  the app. Large reach in East Africa, zero legal weight.
- **A second takedown channel**, with the formal email address still primary.

What it must never be — **the storage backend.** Chunking films into bot messages
and streaming them back via `getFile` is the well-known "free unlimited storage"
trick, and it is exactly how every pirate movie bot works, which means the
pattern is thoroughly known to Telegram's abuse team.

- *Practically:* the standard Bot API caps downloads at 20 MB and uploads at
  50 MB, so reaching 2 GB needs a self-hosted local Bot API server. File paths
  expire. Rate limits are undocumented and enforced.
- *Contractually:* Telegram is not a CDN and does not claim to be. No SLA, and
  bulk public distribution is what its abuse detection exists to throttle.
- *Structurally:* no lifecycle rules, no per-object ACLs, no signed URLs with a
  TTL, no audit trail we control, no export. The whole catalogue would sit one
  policy decision away from vanishing.

## Rollout

| Phase | Catalogue | Who uploads | Storage | Egress | Total/mo |
|---|---|---|---:|---:|---:|
| 0 · today | Operator folder scan + Internet Archive public domain | nobody — already shipped | $0 | $0 | $0 |
| 1 · first batch | 50–200 titles we hold clean rights to | us only | $9 | $0 | <$15 |
| 2 · contributors | ~2,000 titles | invited verified rights holders; Telegram review bot; legal scaffolding live | $90 | $0 | ~$140 |
| 3 · open | ~10,000 titles / 30 TB | general public — only if phase 2's throughput held | $180 | $0 | ~$260 |

The legal machinery lands **between phase 1 and phase 2** — before the first
upload from someone who is not us.

Phase 1 is under $15/month and is mostly configuration. `titles` and `episodes`
already carry `source_uri` alongside `source_path`, which the README notes was
deliberate: pointing Movie Box at a signed R2 URL is what that column was for,
and it is not a schema migration. The real phase-1 work is the transcode ladder
and a Worker that signs playback URLs, both of which fit on one cheap box.

---

Pricing researched September 2026 against published provider rates; re-check
before committing. The legal sections describe the shape of the obligations and
are not legal advice.
