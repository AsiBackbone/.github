# Passive published-site review

The `Passive OWASP ZAP review` workflow performs a crawl and passive scan of the
five public AsiBackbone GitHub Pages surfaces authorized by
[issue #74](https://github.com/AsiBackbone/.github/issues/74). It complements,
and does not replace, `published-sites-validation.yml`.

## Safety boundary

The workflow runs only on a monthly schedule or explicit manual dispatch. Each
target runs separately and sequentially, with one spider thread, bounded crawl
and passive-processing times, and a delay before the next target. The checked-in
plan disables form processing and submission, cookies, authentication, robots
and sitemap expansion, and all active/API/browser spiders. Its context includes
only the exact `https://asibackbone.github.io` origin and the intended path. The
landing target also excludes the four documentation paths, which have their own
targets, so their pages are not crawled and counted twice. The
runner renders that plan per target with `envsubst` limited to the approved
`TARGET_*` values from `targets.json`, fails if any placeholder remains, and
keeps the rendered `automation-plan.yaml` with that target's reports.

`scripts/Test-PassiveZapConfiguration.ps1` is the fail-closed contract. It
requires all five canonical targets, rejects additions or changed scopes,
rejects state-changing methods and active-scan capabilities, and checks the
workflow's permissions, trigger boundary, digest pin, timeouts, sequential
execution, and short retention. Change the validator together with any reviewed
change to this boundary; do not weaken it merely to make a proposed plan pass.

Each run also enforces the boundary from observed traffic, not only from
configuration. The plan exports every target's request history and YAML site tree,
ZAP runs with `-silent` so it makes no update or call-home requests, and
`scripts/Test-PassiveZapRequests.ps1` fails the run if any recorded request or
site-tree node leaves the exact target origin and path, uses a method other than
GET or HEAD, carries a request body, or reaches a path the target excludes. The validator then reduces the history
to a method/URL/status `request-inventory.json` and deletes the raw HAR so
captured headers and bodies are not retained in the artifact. Its `-SelfTest`
fixtures cover off-origin, off-path, excluded-path, state-changing, request-body,
unauthorized site-tree, and empty-history cases.

The scanner is the official ZAP 2.17.0 stable image, monthly rebuild dated
2026-11-03, pinned to the multi-platform digest recorded in the workflow. The
workflow also records the exact image reference, repository revision, target,
and scan timestamps in each target's metadata file.

## Triage and disclosure

The job summary contains target-level alert counts but no alert evidence or
exploit detail. JSON and HTML reports are stored as one Actions artifact for
three days so a maintainer can review them before deciding whether any
information is safe to publish.

Route remediation by ownership:

- landing-page source or assets: `AsiBackbone/asibackbone.github.io`;
- a finding unique to one documentation site: that site's repository;
- a shared DocFX pattern: first identify the repository that owns the shared
  implementation;
- shared-origin architecture or publication policy: return to an organization
  Discussion before implementation; and
- GitHub Pages platform behavior: record it as non-remediable or separately
  evaluate a hosting change; do not disguise it as a source-code suppression.

Potential vulnerabilities and any untriaged evidence must use the affected
repository's private route in `SECURITY.md`. Do not paste detailed findings into
a public issue, pull request, or Discussion.

## Reviewed baseline and enforcement

`baseline-dispositions.json` records the reviewed triage of
[run 46272899451](https://github.com/AsiBackbone/.github/actions/runs/46272899451)
under [issue #77](https://github.com/AsiBackbone/.github/issues/77). Its `mode`
is `enforce`: `scripts/Test-PassiveZapFindings.ps1` compares every alert
instance with the recorded dispositions and fails the run on any **new,
unsuppressed Medium or High** instance. Low and Informational instances are
counted in the summary but never fail the run. The step summary names only the
target, rule and count; the matching URLs are written to `findings.json` in the
short-lived artifact. Dispositions not observed in a run are listed so their
review condition can be checked.

A disposition matches an alert instance only when the rule id, risk and URL
pattern all match, and also the alert name, evidence pattern and HTTP status
when it records them. The alert name separates the several alerts one rule can
raise, such as rule 10055's CSP alerts. The status comes from the run's request
inventory. Each disposition has a rationale, an owning repository and a review
condition, and one of four kinds:

| Kind | Meaning | Constraint |
| --- | --- | --- |
| `platform-behavior` | GitHub Pages behavior that page source cannot change | Owned by `AsiBackbone/.github`; the rationale names the GitHub Pages behavior and never claims a source fix |
| `false-positive` | A rule pattern matching harmless published content | Must name the accepted evidence pattern and cannot span the whole origin |
| `expected-behavior` | An informational observation about how the sites are built | Low or Informational only, and cannot span the whole origin |
| `accepted-policy` | A tradeoff recorded in a shared organization standard | Owned by `AsiBackbone/.github`; names one alert, cites the standard in `evidenceSource`, and its rationale names the standard |

A disposition with `evidenceSource` set to
`LANDING-PAGE-STANDARD.md#content-security-policy` accepts only the exact shared
`<meta>` Content Security Policy from the
[landing-page standard](../LANDING-PAGE-STANDARD.md#content-security-policy):
its `evidenceRegex` must be that policy text, escaped and anchored, and the
configuration validator fails when the two differ. A site whose policy drifts
from the standard therefore raises a new, unsuppressed alert.

The recorded baseline, by rule:

| Rule | Risk | Kind | Owner |
| --- | --- | --- | --- |
| 10038 CSP header not set | Medium | platform-behavior | `.github` |
| 10055 CSP policy on the GitHub Pages 404 page | Medium | platform-behavior (404 responses with the platform policy only) | `.github` |
| 10055 CSP: Failure to Define Directive with No Fallback | Medium | platform-behavior (`frame-ancestors` cannot be set in the shared `<meta>` policy) | `.github` |
| 10055 CSP: style-src unsafe-inline | Medium | accepted-policy (the shared `<meta>` policy's inline-style allowance) | `.github` |
| 10020 Missing anti-clickjacking header | Medium | platform-behavior | `.github` |
| 10098 Cross-domain misconfiguration | Medium | platform-behavior | `.github` |
| 10021 `X-Content-Type-Options` missing | Low | platform-behavior | `.github` |
| 10015 Cache-control directives | Informational | platform-behavior | `.github` |
| 10050 Retrieved from cache | Informational | platform-behavior | `.github` |
| 10109 Modern web application | Informational | expected-behavior (API and coverage pages) | `.github` |
| 10062 PII disclosure | High | false-positive (generated mutation-report identifiers) | `AsiBackbone` |
| 90022 Application error disclosure | Medium | false-positive (two error-handling articles quoting the HTTP 500 reason phrase) | `Learning` |
| 10023 Debug error messages | Low | false-positive (centralized error handling article only) | `Learning` |
| 2 Private IP disclosure | Low | false-positive (RFC 1918 examples) | `NetCoreApplicationTemplate`, `ReferenceApplication` |
| 10027 Suspicious comments | Informational | false-positive (generated-content marker) | `asibackbone.github.io` |

None of the header rules is remediable in source. Under
[issue #78](https://github.com/AsiBackbone/.github/issues/78) the landing-page
standard adopted a shared `<meta>` Content Security Policy. It limits script on
every page to the site's own origin, but it is not a response header, so it does
not change rules 10038 and 10020, and ZAP reports the two 10055 alerts above
against the `<meta>` policy itself. Those two entries are recorded before the
sites adopt the policy, so the enforced run does not fail as each site rolls it
out; until then the run lists them as not observed.

To accept a new disposition, review the alert in a fresh run's artifact, add an
entry with the narrowest URL and evidence patterns that cover it, and let
`scripts/Test-PassiveZapConfiguration.ps1` check the entry. Never widen an
existing pattern only to make a run pass. Setting `mode` back to `report-only`
also requires `futureEnforcement.enabled` to be `false`.
