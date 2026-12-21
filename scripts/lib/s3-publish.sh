# shellcheck shell=bash
# Shared upload path for the CI publish step (specs-publish.sh).
#
# Why this file exists (issue #129): the step uploaded ~25-40 small objects at *one file per
# second* — the old client's default autodetected concurrency serialized against Garage, where
# each PUT pays a 2-replica longhorn-bulk fsync. The lever is parallelism, NOT the endpoint:
# this also runs on the proxmox-vm runner where `garage.garage.svc` does not resolve, so the
# LAN default endpoint stays and only the workflow may switch SPECS_S3_ENDPOINT per job (never
# sniffed). Here we just pin an explicit, overridable concurrency so the same small-object set
# uploads in one parallel batch.
#
# Client: rclone (env-configured remote, no config file — same shape as specs-pr-purge.sh).
# minio-client was dropped: nixpkgs marks it insecure (abandoned upstream) and refuses to
# evaluate it, which broke the scheduled devbox-update for this repo.
#
# S3_PUBLISH_WORKERS: concurrent object transfers per rclone invocation. Default 32 clears
# today's object counts in ~one round; tune down if a run ever hammers Garage. Env only.
S3_PUBLISH_WORKERS="${S3_PUBLISH_WORKERS:-32}"

# s3_publish_remote <name> <endpoint> <access-key> <secret-key> [region]
# Define the rclone remote `<name>:` the upload helpers target, via RCLONE_CONFIG_<NAME>_* env.
# Garage = path-style + region `garage` (rclone's default us-east-1 fails SigV4 there).
# no_check_bucket: the writer grant has no CreateBucket; the bucket is IaC-owned.
s3_publish_remote() {
  local n
  n="$(printf '%s' "$1" | tr '[:lower:]-' '[:upper:]_')"
  export "RCLONE_CONFIG_${n}_TYPE=s3" \
    "RCLONE_CONFIG_${n}_PROVIDER=Other" \
    "RCLONE_CONFIG_${n}_ENDPOINT=$2" \
    "RCLONE_CONFIG_${n}_ACCESS_KEY_ID=$3" \
    "RCLONE_CONFIG_${n}_SECRET_ACCESS_KEY=$4" \
    "RCLONE_CONFIG_${n}_REGION=${5:-garage}" \
    "RCLONE_CONFIG_${n}_FORCE_PATH_STYLE=true" \
    "RCLONE_CONFIG_${n}_NO_CHECK_BUCKET=true"
}

# s3_publish_sync <src-dir> <dest>
# Parallel exact mirror: uploads changes AND deletes dest objects absent from src.
s3_publish_sync() {
  rclone sync --stats-one-line -v --transfers "$S3_PUBLISH_WORKERS" --checkers "$S3_PUBLISH_WORKERS" "$1" "$2"
}

# s3_publish_copy <src-dir> <dest>
# Parallel additive upload: overwrites changed objects, never deletes anything at dest.
s3_publish_copy() {
  rclone copy --stats-one-line -v --transfers "$S3_PUBLISH_WORKERS" --checkers "$S3_PUBLISH_WORKERS" "$1" "$2"
}
