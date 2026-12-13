#!/usr/bin/env bash
set -euo pipefail
umask 077

# Run at the repository root. A manual dispatch reconciles all stacks.
: "${DEPLOY_ENV:?missing candidate environment file}"
stacks=(infra dev-env bepasty test-nginx word-mastermind divyde jaypussy-site dashboard crafty-controller make-prediction canvas-wrapper duchinese-clone)
selected=()
# A failed or superseded push must not lose earlier stack changes.
marker=$(git rev-parse --git-path homelab-last-success)
if [[ -n "${PREVIOUS_COMMIT:-}" && -f "$marker" ]]; then
  PREVIOUS_COMMIT=$(cat "$marker")
fi
all=false
if [[ -z "${PREVIOUS_COMMIT:-}" || ! -f .env ]] || ! git cat-file -e "$PREVIOUS_COMMIT^{commit}" 2>/dev/null; then
  all=true
fi

compose() { docker compose --env-file "$DEPLOY_ENV" -f "$stack/compose.yml" "$@"; }
for stack in "${stacks[@]}"; do
  if ! "$all" && git diff --quiet "$PREVIOUS_COMMIT" HEAD -- "$stack"; then
    # Compare rendered service hashes privately so a changed secret selects only its consumers.
    if cmp -s .env "$DEPLOY_ENV"; then continue; fi
    current=$(docker compose --env-file .env -f "$stack/compose.yml" config --hash '*' | sort)
    candidate=$(compose config --hash '*' | sort)
    if [[ "$current" == "$candidate" ]]; then continue; fi
  fi
  compose config --quiet
  selected+=("$stack")
done

for stack in "${selected[@]}"; do
  case "$stack" in
    dev-env) compose pull --ignore-buildable; compose build ;;
    duchinese-clone)
      compose pull duchinese-clone-db
      image=$(compose config --images | grep "^hanzilane:")
      [[ "$image" =~ ^hanzilane:([0-9a-f]{40})$ ]]
      revision=${BASH_REMATCH[1]}
      # Build only the pinned public tree. No server files or environment enter the context.
      docker build --pull --label "org.opencontainers.image.revision=$revision" \
        -t "$image" "https://github.com/j0taaa/duchinese-clone.git#$revision"
      test "$(docker image inspect --format '{{index .Config.Labels "org.opencontainers.image.revision"}}' "$image")" = "$revision"
      ;;
    *) compose pull ;;
  esac
done

export DEPLOY_ENV
for stack in "${selected[@]}"; do
  echo "Deploying $stack"
  if [[ "$stack" == duchinese-clone ]]; then
    bash duchinese-clone/rollout.sh
  else
    compose up -d --wait --wait-timeout 180 --pull never
  fi
done
mv -f -- "$DEPLOY_ENV" .env
git rev-parse HEAD > "$marker.tmp"
mv -f -- "$marker.tmp" "$marker"
