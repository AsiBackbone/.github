# Passive published-site review

The `Passive OWASP ZAP review` workflow performs a report-only crawl and passive
scan of the five public AsiBackbone GitHub Pages surfaces authorized by
[issue #74](https://github.com/AsiBackbone/.github/issues/74). It complements,
and does not replace, `published-sites-validation.yml`.

## Safety boundary

The workflow runs only on a monthly schedule or explicit manual dispatch. Each
target runs separately and sequentially, with one spider thread, bounded crawl
and passive-processing times, and a delay before the next target. The checked-in
plan disables form processing and submission, cookies, authentication, robots
and sitemap expansion, and all active/API/browser spiders. Its context includes
only the exact `https://asibackbone.github.io` origin and the intended path. The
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
GET or HEAD, or carries a request body. The validator then reduces the history
to a method/URL/status `request-inventory.json` and deletes the raw HAR so
captured headers and bodies are not retained in the artifact. Its `-SelfTest`
fixtures cover off-origin, off-path, state-changing, request-body, unauthorized
site-tree, and empty-history cases.

The scanner is the official ZAP 2.17.0 stable image, monthly rebuild dated
2026-11-03, pinned to the multi-platform digest recorded in the workflow. The
workflow also records the exact image reference, repository revision, target,
and scan timestamps in each target's metadata file.

## Triage and disclosure

The workflow begins in report-only mode. Its job summary contains target-level
alert counts but no alert evidence or exploit detail. JSON and HTML reports are
stored as one Actions artifact for three days so a maintainer can review them
before deciding whether any information is safe to publish.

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

`baseline-dispositions.json` is deliberately empty during initial triage. Every
future suppression must include the alert rule, constrained URL pattern,
rationale, owning repository, and a concrete review condition. Medium/High
enforcement may be enabled only after that baseline review and must apply only
to new, unsuppressed findings.
