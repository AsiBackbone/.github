# Release artifact signing and supply-chain trust policy

**Owner:** AsiBackbone organization governance (`AsiBackbone/.github`)
**Scope:** published software and versioned downloadable release artifacts across the AsiBackbone organization, including the registry, GitHub Release, container and release-evidence channels they are distributed through
**Reviewed:** 2026-12-04
**Related:** [`.github` #83](https://github.com/AsiBackbone/.github/issues/83), [AsiBackbone #933](https://github.com/AsiBackbone/AsiBackbone/issues/933), [NetCoreApplicationTemplate #698](https://github.com/AsiBackbone/NetCoreApplicationTemplate/issues/698)

This policy defines the *minimum release-signing trust claims, verification expectations and supply-chain trust decisions* shared by the organization. It does not implement signing, grant runtime authority, create a compliance certification, or replace any product's release contract. The **artifact-producing repository** owns its signing workflow, validation scripts, protected publishing environment, release assets and exact consumer commands. Its implementation documentation is authoritative for those details.

This page was previously titled *Sigstore release-signing trust and verification policy*. Its path is unchanged so existing links keep resolving.

## Accepted decision: native NuGet author signing

| Field | Record |
| --- | --- |
| **Status** | **Accepted.** Adopted 2026-12-04 by maintainer approval and merge of the change resolving [`.github` #83](https://github.com/AsiBackbone/.github/issues/83). The issue records the request; the merged policy is the adoption record. |
| **Decision owner** | AsiBackbone organization maintainers, through this repository's reviewed pull-request process. Product repositories own their implementation and their product decision records. |
| **Decision** | The organization formally adopts the existing **layered release-signing architecture** described below. Native NuGet **author** signing with a project-controlled certificate is **not required** by organization policy. It is no longer carried as an indefinite deferral with an outstanding certificate implementation deadline; it is a closed decision subject to the [reconsideration triggers](#reconsideration-triggers). |
| **What this does not change** | No existing verification gate is weakened, no published artifact is modified, and no release-specific acceptance gate is closed by this decision. No certificate is procured, and no signer identity, package API or runtime governance signing behavior is added. |

### Rationale

- **Every distribution channel already has a verifiable signature or attestation.** NuGet.org repository-signs the packages it serves; GitHub Release build packages carry Sigstore keyless bundles bound to the exact producing workflow; container images carry OCI digest signatures; release evidence carries provenance attestations, SBOMs and hash manifests. Together these let a consumer verify the exact bytes from the channel they actually used.
- **Workflow identity is a more specific claim than a long-lived certificate.** Keyless signatures bind each artifact to the repository, workflow, tag and commit that produced it, with transparency-log evidence, and leave no persistent signing key to custody, rotate or leak.
- **An author certificate would add custody and lifecycle obligations without closing a known channel gap.** Procuring, storing, renewing and revoking a code-signing certificate in protected release infrastructure is a standing operational commitment. The organization does not take it on without a [reconsideration trigger](#reconsideration-triggers) that shows a consumer, contractual, regulatory or threat need the layered architecture cannot meet.
- **An open-ended deferral overstated the work outstanding.** Carrying author signing as "deferred" implied a pending implementation. Recording an explicit decision with residual risks and reconsideration criteria is more accurate.

### Residual risks and trust gap

These risks are accepted, not mitigated away. The layered architecture does **not** provide guarantees equivalent to a project-controlled NuGet author signature.

- **Consumers that require an author signature are not satisfied.** A consumer whose NuGet `trustedSigners` policy, `signatureValidationMode` configuration, contract or regulator requires a package author certificate controlled by the project cannot meet that requirement with the current architecture. A repository signature identifies the registry that served the package, not the project that authored it.
- **The registry package is verified through the registry's trust.** A NuGet.org repository signature does not cryptographically bind the package to the producing repository's workflow. Package-owner account security, publishing authentication and NuGet.org's own controls remain part of the trust chain for registry consumers.
- **The byte boundary is real.** Repository signing changes the `.nupkg` bytes, so the GitHub Release Sigstore bundle cannot verify the NuGet.org package. A consumer who wants workflow-identity verification must obtain and verify the GitHub Release build package instead.
- **Keyless verification depends on external trust services.** Sigstore trust roots, transparency logs, GitHub Actions OIDC and GitHub's attestation service are dependencies. Offline or air-gapped consumers need a verifier and trust-root distribution they control.
- **Signatures are origin evidence, not quality evidence.** No mechanism in this policy shows that an artifact is free of vulnerabilities, correct, or compliant.

### Reconsideration triggers

Revisit this decision through a new reviewed pull request, not an issue comment, when any of the following changes materially:

- **Platform:** NuGet, NuGet.org, Sigstore, GitHub or the .NET SDK change how packages are signed, verified or trusted, for example by deprecating repository signatures or supporting workflow-identity signing natively.
- **Contractual or consumer:** a supported consumer, distributor or contract requires a project-controlled NuGet author signature and cannot use the layered verification paths.
- **Regulatory:** a law, regulation or procurement standard that applies to the organization's distribution requires author signing.
- **Ownership or infrastructure:** maintainership, organization ownership, protected release infrastructure, or the availability or cost of certificate custody changes.
- **Threat or incident:** a supply-chain incident, compromise of a publishing account or trust service, or a credible threat model change shows the residual risks above are no longer acceptable.

Without a trigger, this decision follows the ordinary [policy review](#canonical-ownership-evidence-and-review) cadence. There is no outstanding author-certificate implementation deadline.

## Signature and trust mechanisms are distinct

Do not use one term for another. Release notes, documentation and verification evidence must name the mechanism they rely on.

| Mechanism | Applied by | Applies to | Required by this policy |
| --- | --- | --- | --- |
| **NuGet author signature** | The package author, with a certificate it controls | A `.nupkg`, before upload | **No.** See the [accepted decision](#accepted-decision-native-nuget-author-signing). |
| **NuGet repository signature** | NuGet.org, on packages it accepts | The registry copy of a `.nupkg`; this changes its bytes | **Yes, verified:** registry packages must pass NuGet repository-signature verification at the applicable release gate. |
| **Detached Sigstore blob signature** (Cosign bundle) | The producing workflow, keyless | The exact GitHub Release build package bytes | **Yes,** for GitHub Release build packages where the product publishes them. |
| **OCI signature** | The producing workflow, keyless | An immutable container image digest | **Yes,** where the product publishes a container image. |
| **Build provenance attestation** | The producing workflow, through GitHub artifact attestations | A subject digest, with its source and workflow claims | **Yes,** where supported for the artifact type. |
| **Publishing authentication** (NuGet Trusted Publishing, protected environments, OIDC) | The registry and repository host | The act of publishing, not the artifact | **Yes,** where the registry and repository support it. |
| **Assembly or runtime signing** (assembly strong naming or Authenticode, and AsiBackbone managed-key governance signatures) | The product build, or a consuming host at run time | Individual assemblies, or governance artifacts inside a running host | **Not governed here.** This policy neither requires nor relies on it; runtime governance signing is a host-configured product feature. |

## Required controls by distribution channel

| Channel | Required evidence | Verification gate |
| --- | --- | --- |
| **NuGet.org registry packages** | NuGet repository signature; SBOM and hash evidence for the corresponding build package; protected or OIDC-based publishing where supported | The product's release gate verifies the repository signature of the package **as downloaded from NuGet.org**, using NuGet's own signing facilities, and records the result with the tool and SDK version. |
| **GitHub Release build packages** | Matching Sigstore keyless bundle per package, provenance where supported, SBOM and checksum manifest | Bundle verification against the pinned issuer and exact workflow identity, before publication and after public download, with negative tests ([controls 1–7](#required-verification-and-publication-controls)). |
| **Container images** | OCI signature on the immutable digest, provenance and SBOM where supported | `cosign verify` against `image@sha256:...` under the producer's pinned identity; never a mutable tag. |
| **Release evidence files** | Provenance attestation or detached signature over each subject, with hashes | Verification against the pinned workflow, tag, commit and issuer before upload and after public download. Learning's evidence-attestation model is the reference implementation for this channel. |

A product may describe a release as **verified** for a channel only when that release's gate recorded passing verification for that channel. Do not claim registry-signature verification, or any other native verification, for a stable release whose gate did not record it, and do not imply that evidence added later was verified at an earlier release.

NuGet's own client verifies repository signatures when it restores packages, subject to the consumer's `signatureValidationMode` and `trustedSigners` configuration. For an explicit check of a downloaded package, use the .NET SDK, for example `dotnet nuget verify --all PACKAGE.nupkg`, and record the SDK version and platform, because trust-store behavior differs between operating systems. The product's runbook is authoritative for its exact command and expected signer.

## Artifact selection and current implementation status

| Repository | Artifact / distribution boundary | Status and responsible implementation |
| --- | --- | --- |
| [AsiBackbone](https://github.com/AsiBackbone/AsiBackbone) | Exact validated `AsiBackbone.*.nupkg` **build packages attached to GitHub Releases** | **Published beginning with [7.5.4](https://github.com/AsiBackbone/AsiBackbone/releases/tag/v7.5.4):** each release build package has a matching `*.sigstore.json` Cosign bundle. The workflow verifies every bundle against the pinned issuer, repository, tag, commit, trigger, and workflow identity before publication and after public download, with negative tests. See the [publish workflow](https://github.com/AsiBackbone/AsiBackbone/blob/main/.github/workflows/publish-packages.yml), [bundle verifier](https://github.com/AsiBackbone/AsiBackbone/blob/main/scripts/Assert-SigstorePackageBundles.ps1), and [issue #933](https://github.com/AsiBackbone/AsiBackbone/issues/933). |
| [NetCoreApplicationTemplate](https://github.com/AsiBackbone/NetCoreApplicationTemplate) | Exact GitHub Release template `.nupkg` **build package**, and independently the **immutable GHCR image digest** | **Published beginning with [2.11.10](https://github.com/AsiBackbone/NetCoreApplicationTemplate/releases/tag/v2.11.10):** the release attaches the package and its Cosign bundle; the separately published image digest has its own OCI signature and verification path. See [package publishing](https://github.com/AsiBackbone/NetCoreApplicationTemplate/blob/main/.github/workflows/publish-template-package.yml), [container publishing](https://github.com/AsiBackbone/NetCoreApplicationTemplate/blob/main/.github/workflows/publish-container.yml), and [issue #698](https://github.com/AsiBackbone/NetCoreApplicationTemplate/issues/698). The package and image signatures are not interchangeable. |
| [ReferenceApplication](https://github.com/AsiBackbone/ReferenceApplication) | Any independently distributed, immutable, versioned binary/archive, **if** the release inventory identifies one | **Deferred** ([issue #129](https://github.com/AsiBackbone/ReferenceApplication/issues/129), [PR #130](https://github.com/AsiBackbone/ReferenceApplication/pull/130)). [Release 1.0.2](https://github.com/AsiBackbone/ReferenceApplication/releases/tag/v1.0.2) confirms the assessed boundary: it attaches no assets and publishes no image or package, so there is nothing to sign and the release is **not** Sigstore-signed. The [release artifact signing assessment](https://github.com/AsiBackbone/ReferenceApplication/blob/main/docs/release-artifact-signing.md) records the inventory and revisit triggers, and its guard fails a release that attaches assets while signing is deferred. Do not create artificial archives to earn a score. |
| [Learning](https://github.com/AsiBackbone/Learning) | Durable release-evidence files attached to stable GitHub Releases: the samples SBOM, release notes and evidence manifest | **Published beginning with [1.6.0](https://github.com/AsiBackbone/Learning/releases/tag/v1.6.0)** through Sigstore keyless **GitHub provenance attestations**, not a separate Cosign signature. The release attaches `release-evidence.sigstore.json`; the workflow verifies every subject against the pinned workflow, tag, commit and issuer before upload and after public download, with negative tests. Evidence releases [1.0.0](https://github.com/AsiBackbone/Learning/releases/tag/v1.0.0) to 1.5.0 carry the same attestations, verifiable through the GitHub attestation API, but predate the published bundle and public-download verification. The [0.15.0](https://github.com/AsiBackbone/Learning/releases/tag/v0.15.0) evidence was attached after that release and has **no** attestation; it is not backfilled. The runbook's [inventory](https://github.com/AsiBackbone/Learning/blob/main/RELEASE.md#organization-policy-alignment) is authoritative for per-release coverage ([Learning #560](https://github.com/AsiBackbone/Learning/issues/560)). See [issue #480](https://github.com/AsiBackbone/Learning/issues/480), [PR #481](https://github.com/AsiBackbone/Learning/pull/481), and the [runbook's signing decision](https://github.com/AsiBackbone/Learning/blob/main/RELEASE.md#signing-decision). A Zenodo DOI is an archival identifier, not a signature, and Zenodo's archive is GitHub's unsigned tag archive: match it to a release by commit, not by claiming a GitHub bundle covers it. |
| [`.github`](https://github.com/AsiBackbone/.github) | Organization profile, governance policy and generated maps | **No per-file signing pipeline.** The repository owns this policy and the [assurance map](README.md); existing branch, review and validation gates remain authoritative. |
| [`asibackbone.github.io`](https://github.com/AsiBackbone/asibackbone.github.io) | Static GitHub Pages landing/search/sitemap content | **No general website signing pipeline: Not Applicable — Current Distribution Model** ([issue #59](https://github.com/AsiBackbone/asibackbone.github.io/issues/59), [PR #60](https://github.com/AsiBackbone/asibackbone.github.io/pull/60); previously Deferred under [issue #35](https://github.com/AsiBackbone/asibackbone.github.io/issues/35) and [PR #36](https://github.com/AsiBackbone/asibackbone.github.io/pull/36)). The repository distributes no downloadable artifact, and GitHub Pages content is neither signed nor attested. The [publication-integrity assessment](https://github.com/AsiBackbone/asibackbone.github.io/blob/main/PUBLICATION-INTEGRITY.md) owns the inventory, live-parity check and revisit triggers, and landing-site validation fails if a downloadable artifact is committed while that classification stands. Reassess only if immutable downloadable artifacts become a consumer interface. |

**State labels matter:** *implemented* describes reviewed workflow code, *published* must be demonstrated for a specific release and its assets, and *verified* means the signature checks passed under the consumer's own explicit trust policy. Closed implementation issues alone do not prove that any particular public artifact verifies.

**Applicability of the author-signing decision:** the [accepted decision](#accepted-decision-native-nuget-author-signing) affects the repositories that publish NuGet packages: AsiBackbone and NetCoreApplicationTemplate. ReferenceApplication, Learning, `.github` and `asibackbone.github.io` publish no NuGet package, so it changes nothing for them; their rows above, their conditional sign/defer decisions and their existing guards remain as recorded.

### Reconciliation tracker

This policy is authoritative first; each repository then reconciles its own records through its tracker issue. Each issue owns its acceptance criteria and status, and existing release-specific gates stay open until their own criteria are met.

| Repository | Tracker | Reconciliation |
| --- | --- | --- |
| AsiBackbone | [AsiBackbone #994](https://github.com/AsiBackbone/AsiBackbone/issues/994) | Supersede the product NuGet signing decision record and align active wording and release evidence generators, coordinating with the release gate in [#967](https://github.com/AsiBackbone/AsiBackbone/issues/967). |
| NetCoreApplicationTemplate | [NetCoreApplicationTemplate #780](https://github.com/AsiBackbone/NetCoreApplicationTemplate/issues/780) | Supersede ADR-0005 and align active wording and release evidence generators, coordinating with [#746](https://github.com/AsiBackbone/NetCoreApplicationTemplate/issues/746) and [#748](https://github.com/AsiBackbone/NetCoreApplicationTemplate/issues/748). |
| ReferenceApplication | [ReferenceApplication #203](https://github.com/AsiBackbone/ReferenceApplication/issues/203) | Confirm artifact applicability; keep the release-asset guard. |
| Learning | [Learning #560](https://github.com/AsiBackbone/Learning/issues/560) | Align the evidence-attestation posture with this policy's terminology. |
| `asibackbone.github.io` | [asibackbone.github.io #59](https://github.com/AsiBackbone/asibackbone.github.io/issues/59) | Publish the policy link and reconcile the publication-integrity assessment. |

Historical release notes, published release evidence and immutable archives are not rewritten. A superseded product decision record stays readable as history, marked superseded by this policy.

## Required verification and publication controls

1. **Verify the exact subject.** Sign and attest immutable bytes or an immutable OCI digest. Fail if an expected release asset, bundle, digest or manifest entry is missing or mismatched. Verify the **downloaded** release copy, not only an in-job temporary artifact.
2. **Pin the expected identity.** Verification must constrain both the OIDC issuer (`https://token.actions.githubusercontent.com` for GitHub Actions keyless issuance) **and the exact authorized repository/workflow identity** used by that producer, including the expected tag/ref or approved reusable-workflow identity. A valid signature by *some* Sigstore identity is insufficient. The product's published verifier is authoritative for the precise certificate identity and any additional claims checked.
3. **Validate the cryptographic trust evidence.** Use supported Cosign/GitHub tooling and trusted Sigstore roots; validate artifact hash, signature, certificate identity and validity, and transparency-log inclusion/integrated time or trusted timestamp evidence **as applicable to the bundle and verifier version**. Do not assume a bundle is safe merely because JSON parses. Record the verified tool version and the failure behavior of online/offline trust-root and log checks.
4. **Test failures.** Release validation must reject tampered artifacts, missing/mismatched bundles, an unauthorized identity/issuer and unavailable mandatory verification evidence. Never silently continue a consequential release step on signature-verification failure. Include a negative test in signing validation; use isolated staging to avoid modifying real release assets.
5. **Protect publishing authority.** Sign only from an authorized protected release workflow after build/tests and package validation. Pin third-party GitHub Actions to immutable commit SHAs, minimize GitHub token permissions, grant `id-token: write` **only to jobs that require OIDC signing**, and avoid persistent signing keys or credentials in build logs and artifacts. A separate verification job need not receive OIDC signing permission.
6. **Publish durable evidence.** Upload the exact signed subject and its matching bundle to the public release, preserve hashes and source tag/commit in release evidence, and check availability and verification after public publication. Temporary GitHub Actions artifacts are not the permanent consumer interface; if assets are mirrored, verify byte identity before claiming the same signature applies.
7. **Plan failure and recovery.** On failed signing, verification, asset upload or manifest reconciliation, block release completion, retain safe diagnostics, and fix through a reviewed follow-up. Investigate unexpected signer identities, modified artifacts, revoked/compromised issuers, and keyless trust-root events as supply-chain incidents. Preserve the prior trusted artifacts; revoke or replace affected release assets under a published incident notice, and retest independently before resuming publication. Re-signing identical bytes creates a *new* attestation/signature, not proof that an earlier compromised signature was trustworthy.

### Verifier illustration (not a universal copy/paste identity)

A consumer first downloads the package **and its matching bundle from the same release**. Consult the producing repository's runbook for the exact workflow identity and tested Cosign version:

```bash
cosign verify-blob \
  --bundle AsiBackbone.Core.VERSION.nupkg.sigstore.json \
  --certificate-identity 'EXPECTED_EXACT_GITHUB_WORKFLOW_IDENTITY' \
  --certificate-oidc-issuer 'https://token.actions.githubusercontent.com' \
  AsiBackbone.Core.VERSION.nupkg
```

The placeholder identity must be replaced with the workflow identity that **actually appears in the issuing certificate**, with expected repository/ref constraints reviewed; do not infer or wildcard it. For OCI images, use the producer's `cosign verify` procedure against `image@sha256:...` rather than a mutable tag. GitHub build-provenance attestations have a **separate** `gh attestation verify` procedure and trust policy.

## Trust boundaries and non-claims

| Mechanism | What it can establish, when correctly validated | What it does **not** establish |
| --- | --- | --- |
| Sigstore keyless Cosign blob signature | The exact blob digest was signed using a short-lived certificate linked to the accepted workflow identity, with applicable transparency evidence | Native NuGet author signing, semantic correctness, vulnerability absence, compliance, or ongoing authorization of the signer outside the verified context |
| Cosign OCI signature | A specific immutable image digest was signed by an accepted identity | Integrity of a separate NuGet artifact or equivalence of an image *tag* over time |
| GitHub build-provenance/SLSA-style attestation | A signed statement associates a subject digest with a claimed build process and source/workflow identity, under its verification rules | An independent security audit or proof the build environment was uncompromised |
| SPDX SBOM | The producer's declared inventory for a particular scope and artifact | Complete vulnerability discovery or cryptographic origin by itself |
| SHA-256 manifest | Matching bytes against a previously trusted digest | Who authored that digest or whether its publisher was authorized |
| NuGet Trusted Publishing | Authentication/authorization of the publishing workflow to the package registry | A package author signature embedded in `.nupkg` |
| NuGet.org repository signature | Repository-backed signature of package bytes served by the registry | Project-controlled author signing or equivalence to an earlier GitHub build package byte stream |
| NuGet author signature | Package-level certificate-backed signer evidence under NuGet's own verification model | A substitute for trusted build provenance or runtime governance policy |
| AsiBackbone managed-key governance signatures | A consuming host's configured cryptographic binding of governance artifacts, with trusted keys and policy | Public Sigstore release signing or automatic authorization to execute an operation |

**NuGet byte boundary:** NuGet.org may apply a repository signature to the uploaded `.nupkg`, changing the bytes. A Cosign bundle for the original GitHub Release **build package** must not be claimed to verify the repository-signed package downloaded from NuGet.org. Verify the registry package through NuGet's signing facilities and the product's separately documented package/source evidence. Native NuGet author signing is governed by the organization's [accepted decision](#accepted-decision-native-nuget-author-signing): it is not required. The earlier product records, the [AsiBackbone decision](https://github.com/AsiBackbone/AsiBackbone/blob/main/docs/articles/nuget-package-signing-decision.md) and [NCAT ADR-0005](https://github.com/AsiBackbone/NetCoreApplicationTemplate/blob/main/docs/adr/0005-defer-nuget-package-signing.md), recorded it as deferred; each product supersedes its record through the [reconciliation tracker](#reconciliation-tracker), and where a record has not yet been reconciled this policy governs the organization position.

**Runtime and privacy boundary:** Sigstore release evidence is not a new `AsiBackbone.Signing.ManagedKey` provider. Do not upload governance receipts, private actor identities, user data, capability grants, or other confidential payloads to public Rekor or release assets. Public signing metadata can expose workflow identity, signing time and artifact hashes. Any future runtime Sigstore adapter requires its own design, privacy assessment, offline/fail-closed behavior and issuer trust model.

**Scores and certification:** OpenSSF Scorecard Signed-Releases signals are helpful discovery metrics, not cryptographic validation. Signing does not certify a repository, make a supply chain compromise-proof, or authorize downstream execution. Operator trust policies remain necessary.

## Canonical ownership, evidence and review

- **Organization (`AsiBackbone/.github`):** owns this shared policy, the accepted author-signing decision, and cross-repository assurance routing; it does not issue signatures. The [generated assurance map](README.md) remains pinned to its declared compatibility baselines and must not be retroactively described as verifying newer release-signing behavior without a manifest review.
- **AsiBackbone:** owns its NuGet release workflow, its product signing decision record (reconciled with this policy), registry-signature verification evidence, bundle checks, release evidence, exact verifier commands and failure handling. [Release supply-chain documentation](https://github.com/AsiBackbone/AsiBackbone/blob/main/docs/articles/supply-chain-provenance.md).
- **NetCoreApplicationTemplate:** owns template NuGet and container-image release signing, respective verification gates including registry-signature verification evidence, release runbooks, and its product ADR on native NuGet author signing (reconciled with this policy). [Container release guidance](https://github.com/AsiBackbone/NetCoreApplicationTemplate/blob/main/docs/articles/container-publish.md).
- **ReferenceApplication / Learning:** own their artifact inventories and conditional sign/defer decisions. Documentation sites must link product-owned verification instructions rather than copying unpinned workflow identities.
- **Organization website:** owns GitHub Pages publication controls and its own future distribution decision, not the other projects' release signatures.

Review this policy when a signature workflow, trust identity/issuer, publication route, package byte boundary, verifier toolchain, Sigstore trust roots or organization ownership changes; after a signing-related incident; when a deferring repository meets one of its recorded revisit triggers; and when one of the author-signing [reconsideration triggers](#reconsideration-triggers) occurs. A change to the accepted decision requires a new dated decision record in this file, approved through a reviewed pull request. Follow the affected product's release/ADR review process and update the organization [assurance map](README.md) and [documentation ownership map](../documentation/README.md) **through their JSON manifests and generated renderers** when a tracked control or canonical owner changes.
