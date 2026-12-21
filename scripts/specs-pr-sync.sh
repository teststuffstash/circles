#!/usr/bin/env bash
# shellcheck disable=SC2086  # the PR-number lists split on whitespace by design
# specs-pr-sync.sh — reconcile the per-PR specs-site routes on circles-iac with circles' open PRs
# (specs-pr-site.yaml). Level-triggered, so any trigger converges the whole set:
#   open same-repo PR without a route (on master or pending)  → specs-pr-route.sh create
#   route or pending route PR whose circles PR is not open     → specs-pr-route.sh delete + purge
# A route on master that also has a pending PR is a removal in flight — left alone (no re-push).
#
# Env: GH_TOKEN (contents + pull_requests write on circles-iac — the deploy app token),
#      CIRCLES_TOKEN (read circles PRs — the job's GITHUB_TOKEN), REPO (owner/circles),
#      RCLONE_CONFIG_SPECS_* (specs-pr-purge.sh).
set -euo pipefail
: "${GH_TOKEN:?set GH_TOKEN}" "${CIRCLES_TOKEN:?set CIRCLES_TOKEN}" "${REPO:?set REPO}"
IAC_REPO="teststuffstash/circles-iac"

# Each read fails the script on error (set -e covers assignments) — an empty list is a real empty.
open="$(GH_TOKEN="$CIRCLES_TOKEN" gh pr list --repo "$REPO" --state open --limit 500 \
  --json number,isCrossRepository --jq '.[] | select(.isCrossRepository | not) | .number')"
routes="$(gh api "repos/${IAC_REPO}/contents/circles/infra?ref=master" \
  --jq '.[].name | capture("^specs-pr-(?<n>[0-9]+)\\.yaml$") | .n')"
pending="$(gh pr list --repo "$IAC_REPO" --state open --limit 500 --json headRefName \
  --jq '.[].headRefName | capture("^specs-pr/(?<n>[0-9]+)$") | .n')"

has() { printf '%s\n' $2 | grep -qx "$1"; }

for n in $open; do
  has "$n" "$routes $pending" || bash scripts/specs-pr-route.sh create "$n"
done

for n in $(printf '%s\n' $routes $pending | sort -un); do
  has "$n" "$open" && continue
  if has "$n" "$routes" && has "$n" "$pending"; then continue; fi # removal already in flight
  bash scripts/specs-pr-route.sh delete "$n"
  bash scripts/specs-pr-purge.sh "$n"
done
