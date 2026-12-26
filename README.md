# verbier-deploy

What runs in each environment. Changing an image digest here is a release; [Verbier](https://github.com/pantalldev/verbier) decides whether it is safe.

```bash
scripts/set-image.sh sha256:...   # then open a pull request
```

Every pull request runs two checks:

1. **Compare with production.** Verbier runs the live image and the new one side by side, replays the same 200 requests, and checks that a rollback would work and that every setting exists.
2. **Rehearse the rollout.** A throwaway Kubernetes cluster starts with what is live now. Argo CD then deploys the pull request to staging and production. Argo Rollouts gives the new version 25% of pods, then 50%, then all of them, sending simulated shoppers to it at each step. Two failed requests stop it and put the live image back.

To undo a release, revert its commit.

## Layout

- `corner-shop/base`: the app, with a read-only filesystem, no extra privileges and a memory limit
- `corner-shop/staging`, `corner-shop/production`: image digest and settings for each environment
- `argocd/`: what Argo CD watches, and where it may deploy
- `scripts/rehearse.sh`: the rollout rehearsal

## Limits

There is no permanent cluster yet: merging changes this repository, but nothing outside the rehearsal is deployed. Shoppers are simulated and orders are kept in temporary storage. Traffic is split by pod count, so the smallest step with four pods is 25%.
