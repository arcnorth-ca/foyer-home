#!/usr/bin/env bash
# One-time, on the computer that has your Android signing key: gives GitHub the key (as the
# repo's secrets FOYER_KEYSTORE_B64, FOYER_STORE_PASSWORD, FOYER_KEY_PASSWORD, FOYER_KEY_ALIAS)
# so every build is signed with it. Without it, each build gets a throwaway test key, and an
# installed copy can't update to a build signed with another key (so no self-updates).
#
# The key folder holds key.properties (storeFile, storePassword, keyPassword, keyAlias) and the
# keystore. Usage, for your own fork:
#   FOYER_HOME_REPO=you/foyer-home FOYER_SIGNING_DIR=~/my-signing bash tools/setup-ci.sh
set -e
REPO="${FOYER_HOME_REPO:-arcnorth-ca/foyer-home}"
SIGN="${FOYER_SIGNING_DIR:-$HOME/.leclair-signing}"
command -v gh >/dev/null || { echo "Install the GitHub CLI first:  brew install gh && gh auth login"; exit 1; }
[ -f "$SIGN/key.properties" ] || { echo "No signing key in $SIGN"; exit 1; }
prop() { grep "^$1=" "$SIGN/key.properties" | head -1 | cut -d= -f2-; }
JKS="$(prop storeFile)"; [ -f "$JKS" ] || JKS="$SIGN/leclair-release.jks"
[ -f "$JKS" ] || { echo "Can't find the keystore file"; exit 1; }
base64 < "$JKS" | tr -d '\n' | gh secret set FOYER_KEYSTORE_B64 --repo "$REPO"
printf %s "$(prop storePassword)" | gh secret set FOYER_STORE_PASSWORD --repo "$REPO"
printf %s "$(prop keyPassword)" | gh secret set FOYER_KEY_PASSWORD --repo "$REPO"
printf %s "$(prop keyAlias)" | gh secret set FOYER_KEY_ALIAS --repo "$REPO"
echo "GitHub has the signing key (kept secret; only the build can use it)."
echo "From now on every build of Foyer Home is signed with it: https://github.com/$REPO/actions"
