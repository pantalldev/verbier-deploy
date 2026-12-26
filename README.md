# verbier-deploy

What runs in dev, staging and production, for every service. Code lives in each service's own repository, such as [corner-shop](https://github.com/pantalldev/corner-shop). [See the pipeline](https://pantalldev.github.io/verbier/).

| Environment | How it gets a new image |
|---|---|
| Dev | Automatically, from the service's `main` branch (checked every 15 minutes) |
| Staging | A pull request that copies the image from dev |
| Production | A pull request that copies the image from staging |

```bash
scripts/promote.sh staging      # opens the pull request
scripts/promote.sh production
```

To undo a release, revert its commit.

## What every release has to pass

1. **Order.** A release changes one environment, and only to an image that has already been in the one before it.
2. **Comparison.** [Verbier](https://github.com/pantalldev/verbier) sends the same 200 requests to the current image and the new one, and checks that a rollback would work and that every setting exists.
3. **Rehearsal.** In a temporary Kubernetes cluster, Argo CD deploys the environment as it is now, then the release. For production, Argo Rollouts gives the new image 25% of pods, then 50%, then all of them, and sends it simulated requests at each step. Two failures stop it and bring the old image back.

GitHub won't merge a pull request until all three pass.

## Layout

One folder per service. `base` is shared, and each environment sets its own image and settings. Environments are folders rather than branches, so a release moves exactly one image and one commit shows everything that is running.

```
corner-shop/base  corner-shop/dev  corner-shop/staging  corner-shop/production
argocd/           what Argo CD watches, and where it may deploy
scripts/          promote a release, check its order, rehearse it
```

## Limits

There is no permanent cluster yet: merging changes this repository, but nothing outside the rehearsal is deployed. Requests are simulated and orders are kept in temporary storage. Traffic is split by pod count, so the smallest step with four pods is 25%.
