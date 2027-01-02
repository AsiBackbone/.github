# Documentation Example Checks

**Last reviewed:** 2027-01-02 ([AsiBackbone/.github#94](https://github.com/AsiBackbone/.github/issues/94))

Documentation builds publish C# code blocks without compiling them, so an SDK, package, or API change can break an
example unnoticed. This convention says what a repository must do before it calls an example tested. It applies only to
a repository that adopts a check. It does not require one, and it does not require every example to be covered.

## What "tested" means

An example is tested when CI does all of the following:

1. **Covers the published code.** CI either extracts the code from the page, or tests a source file and fails when the
   page differs from it.
2. **Builds it** with the repository's pinned SDK and package versions.
3. **Runs its tests**, if it has any, and confirms the expected number passed. A run that finds no tests must fail.

An example that is built but has no tests is *compiled*, not tested. Code that is only compared with a source file is
*matched*. Use the word that describes what CI does.

## Marking examples

- List the covered pages in the repository's contribution or documentation guide, with the script that checks them and
  the command to run it locally.
- State that examples on other pages are not checked. Do not imply wider coverage.
- A covered page or example that goes missing must fail the check, not reduce its coverage silently.
- Leave out fragments and code that is meant to fail, unless the check can confirm the intended result.
- Before merging a new check, show that it fails for a broken example and for a page that no longer matches. Use a
  self-test, or record the result in the pull request.

## Security limits

A pull request can change the code that the check runs, so treat that code as untrusted.

- Run pull request code only in a job triggered by `pull_request`. Never run it from `pull_request_target` or
  `workflow_run`.
- Give the job `contents: read` and nothing more. Give it no secrets and no deployment environment.
- Check out with `persist-credentials: false`.
- Pin actions to full commit SHAs, and pin the SDK and package versions.
- Use a GitHub-hosted runner, a job timeout, and a temporary directory for generated files.
- Runner hardening is optional for pull-request jobs. A release job that runs the check must follow the
  [runner-hardening policy](assurance/RUNNER-HARDENING.md).

The same check may also run on pushes to protected branches and release tags, or on a schedule, under the same limits.
A scheduled run can find changes outside the repository that no pull request triggers.

## Why there is no shared workflow

Each repository has to build its examples differently: in a generated application, against its own packages, or from
code in an article. A reusable workflow would share little beyond checkout and SDK setup. Reconsider one when two
repositories have checks with substantially the same steps.

## Repository decisions

The linked issue is where each decision is made. Update this table when a maintainer records one.

| Repository | Decision | Coverage |
| --- | --- | --- |
| Learning | [Not decided](https://github.com/AsiBackbone/Learning/issues/593) | None |
| AsiBackbone | [Adopted 2027-01-02](https://github.com/AsiBackbone/AsiBackbone/issues/1027) | Five pages, compiled but not run, in [AsiBackbone PR 1030](https://github.com/AsiBackbone/AsiBackbone/pull/1030) |
| NetCoreApplicationTemplate | [Adopted 2027-01-01](https://github.com/AsiBackbone/NetCoreApplicationTemplate/issues/839) | Five articles on `release/3.0.0`, [listed in its publication checks](https://github.com/AsiBackbone/NetCoreApplicationTemplate/blob/7e80bde4c50614614e0bb4262107edaacb2e1f97/docs/articles/documentation-publication-checks.md#c-examples) |
| ReferenceApplication | [Not decided](https://github.com/AsiBackbone/ReferenceApplication/issues/233) | None |
| asibackbone.github.io | [Not decided](https://github.com/AsiBackbone/asibackbone.github.io/issues/66) | None; it has no C# examples |

This repository has no C# examples, so it needs no check.
