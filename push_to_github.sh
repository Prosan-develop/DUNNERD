#!/usr/bin/env bash
# Push the KIKSMA repo to GitHub: create the private repo if missing, then push main.
# Usage: push_to_github.sh <username> <pat> [repo-name]
# The token is used transiently on the command line and NEVER stored in .git/config.
set -euo pipefail

GH_USER="${1:?usage: push_to_github.sh <username> <pat> [repo-name]}"
PAT="${2:?usage: push_to_github.sh <username> <pat> [repo-name]}"
REPO="${3:-kiksma-ai-video-studio}"
SRC="/home/z/my-project/kiksma-ai-video-studio"
AUTH_HEADER="Authorization: token ${PAT}"

# 1. create the private repo (skip cleanly if it already exists)
code=$(curl -s -o /tmp/gh_create.json -w '%{http_code}' \
  -H "$AUTH_HEADER" -H "Accept: application/vnd.github+json" \
  https://api.github.com/user/repos \
  -d "{\"name\":\"${REPO}\",\"private\":true,\"description\":\"KIKSMA AI Video Studio - Khmer video dubbing suite\"}")
if [ "$code" = "201" ]; then
  echo "[1] private repo created: ${GH_USER}/${REPO}"
elif [ "$code" = "422" ]; then
  echo "[1] repo already exists: ${GH_USER}/${REPO} (reusing)"
else
  echo "[1] FAILED creating repo (HTTP ${code}):" >&2
  head -c 300 /tmp/gh_create.json >&2; echo >&2
  rm -f /tmp/gh_create.json
  exit 1
fi
rm -f /tmp/gh_create.json

# 2. sanity: the token can see the new repo
code=$(curl -s -o /dev/null -w '%{http_code}' -H "$AUTH_HEADER" \
  "https://api.github.com/repos/${GH_USER}/${REPO}")
[ "$code" = "200" ] || { echo "[2] FAILED: token cannot read ${GH_USER}/${REPO} (HTTP ${code})" >&2; exit 1; }
echo "[2] token verified against ${GH_USER}/${REPO}"

# 3. push main (inline credentials — nothing persisted in .git/config)
cd "$SRC"
git push "https://${GH_USER}:${PAT}@github.com/${GH_USER}/${REPO}.git" main:main
git remote remove origin 2>/dev/null || true
git remote add origin "https://github.com/${GH_USER}/${REPO}.git"
echo "[3] pushed main -> github.com/${GH_USER}/${REPO}"
echo "Next: enable the APK workflow at https://github.com/${GH_USER}/${REPO}/actions"
