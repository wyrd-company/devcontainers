# Releasing Dev Container artifacts

Each Feature, the image and the Template is an independent release unit with its own `CHANGELOG.md`. Versions, changelogs and `<unit>@<version>` tags are owned by [intentional](https://github.com/wyrd-company/intentional) (`.intentional/config.yml`). A push of a release tag publishes the docs to [wyrd.foo](https://wyrd.foo): the image docs come from `docs/user/`, and each Feature page from the Feature's `README.md`.

## Prepare the release

Start from current `main` after CI passes on the source commit. Review the [release units](../.intentional/config.yml) and save the plan outside the checkout.

```sh
intentional status
intentional check
plan_path=$(mktemp)
intentional plan > "$plan_path"
intentional apply --dry-run
```

Review the plan and dry run, then run `intentional apply`. Check the resulting versions and changelogs against the saved plan before committing. With release authority, push the release commit to `main`, then create the tags from that commit and push the resulting unit tags.

```sh
intentional tag --plan "$plan_path"
```

For an image unit, also create a GitHub Release on the existing unit tag. Set `tag` to that tag and `notes_path` to a file containing the corresponding changelog entry.

```sh
gh release create "$tag" --verify-tag --notes-file "$notes_path"
```

## Follow publication

- [CD - Dev Container artifacts](../.github/workflows/cd.yml) publishes Features and Templates after successful CI on `main` or on manual dispatch.
- [CD - Ubuntu images](../.github/workflows/images.yml) publishes after successful CI on `main` when the downloaded change selection includes images. A missing or invalid selection fails the gate. The weekly schedule and manual dispatch publish independently of CI change selection.
- [Publish to wyrd.foo](../.github/workflows/publish-docs.yml) publishes docs from the pushed unit tag or the ref supplied to a manual run.

Follow the relevant run at the intended source revision. For Ubuntu images, confirm delivery in GHCR even when the tag and GitHub Release are already in place.

## Verify the Ubuntu images

Run `docker buildx imagetools inspect` for every [rolling tag](user/overview.md#tags) and record its platform digests. For each advertised image platform, pull its digest and check the `org.opencontainers.image.revision` label against the intended source commit. Verify the changed files or behavior on that platform. Set `platform` and `digest` to the values from the inspection, such as `linux/amd64` and its `sha256:…` digest.

```sh
image=ghcr.io/wyrd-company/devcontainers/base
docker pull --platform "$platform" "$image@$digest"
docker image inspect --format '{{ index .Config.Labels "org.opencontainers.image.revision" }}' "$image@$digest"
```

If publication was skipped or failed, identify which tags still serve an older revision. With release authority, confirm that `main` points to the intended source commit, then dispatch the image workflow from this repository.

```sh
gh workflow run images.yml --ref main
```

Follow that run and repeat the registry checks for every rolling tag and platform.
