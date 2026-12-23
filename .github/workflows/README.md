# CI/CD Pipeline

Numbered workflows each own one responsibility. `03` is a directly dispatched
workflow, not a reusable one: it is the only PowerShell Gallery publisher.

```text
01-ci        <- encoding / version / lint / tests + package install check
02-tag-sync  <- CI -> tag and GitHub Release -> dispatch 03 (separate run)
03-publish   <- validate/build -> PSGallery upload -> attach .nupkg to release
```

## Modes

| Mode | 02 | 03 |
| --- | --- | --- |
| create | CI, create the version tag and the release, dispatch 03 on that tag | Quality gate, build, upload, attach the package |
| skip | Version tag exists: nothing to do | Not dispatched |
| preview | Off-main dispatch: CI, no tag, dispatch 03 on the source ref | Quality gate and build, no upload |

`03` also supports manual dispatch with `create` or `preview` (default). It
always replays the full quality gate, including on automated dispatches.

A tag pushed by `GITHUB_TOKEN` does not trigger a tag-push workflow, but
`workflow_dispatch` is exempt from that loop protection. The dispatch is
asynchronous: a green `02` means the release exists and `03` was accepted, not
that the module is on the Gallery. Check **03 · Publish** for that.

## Recovery

`vX.Y.Z` is created once and never moved, and a Gallery version can be unlisted
but not replaced. Re-running `02` after the tag exists takes the `skip` path.

- **Release creation failed in 02**: create it from the existing tag with
  `gh release create vX.Y.Z --verify-tag --generate-notes`, then dispatch `03`.
- **Upload failed in 03**: run **03 · Publish** from **tag `vX.Y.Z`** with
  `tag_action=create`. A version already on the Gallery is skipped.

## Secret

`PSGALLERY_API_KEY` is the only secret, read by the upload step alone. The
Gallery has no trusted publishing (OIDC), so the key has to be renewed before it
expires:

```sh
gh secret set PSGALLERY_API_KEY --repo neuraaak/PS-Python-Utilities
```

## Local checks

```powershell
pwsh -NoProfile -File scripts/Invoke-Check.ps1      # same gate as CI
powershell -NoProfile -File scripts/Invoke-Check.ps1 # same gate, Windows PowerShell 5.1
pwsh -NoProfile -File scripts/Build-Package.ps1     # build and verify dist/*.nupkg
```
