#!/usr/bin/env bash
# Publishes the artifacts of every module to GitHub Packages from the machine
# of the operator (the fallback of the workflow .github/workflows/packages.yml).
#
# The token is never written into the repository and never printed:
#   - the environment variables GITHUB_ACTOR / GITHUB_TOKEN win
#   - otherwise the file of the credentials is read (mode 600, outside the tree)
#
# Usage:
#   GITHUB_ACTOR=<account> GITHUB_TOKEN=<token> bash tools/release-packages.sh
#   bash tools/release-packages.sh            # reads ~/.config/ultibiz/github-token
set -euo pipefail

cd "$(dirname "$0")/.."

REPO="${ULTIBIZ_REPO:-umaruta4/ultibiz}"
TOKEN_FILE="${ULTIBIZ_GITHUB_TOKEN_FILE:-${HOME}/.config/ultibiz/github-token}"

actor="${GITHUB_ACTOR:-}"
token="${GITHUB_TOKEN:-}"
if [ -z "$token" ] && [ -f "$TOKEN_FILE" ]; then
  token="$(head -1 "$TOKEN_FILE")"
fi
if [ -z "$token" ]; then
  echo "no token: set GITHUB_TOKEN or write it to $TOKEN_FILE" >&2
  exit 1
fi
if [ -z "$actor" ]; then
  actor="$(curl -s -H "Authorization: Bearer $token" https://api.github.com/user \
           | python3 -c 'import json,sys; print(json.load(sys.stdin).get("login",""))')"
fi
if [ -z "$actor" ]; then
  echo "the account of the token could not be read" >&2
  exit 1
fi

# the version of the POMs has to match the tag that is published
version="$(python3 - <<'PY'
import re
text = open('pom.xml', encoding='utf-8').read()
m = re.search(r'<artifactId>ultibiz-parent</artifactId>\s*<version>([^<]+)</version>', text)
print(m.group(1) if m else '')
PY
)"
if [ -z "$version" ]; then
  echo "the version of the parent could not be read" >&2
  exit 1
fi
if [ "${version}" != "${version%-SNAPSHOT}" ]; then
  echo "the version $version is a snapshot: GitHub Packages publishes releases" >&2
  exit 1
fi
if ! git tag -l "v$version" | grep -q .; then
  echo "the tag v$version does not exist: create it before the publication" >&2
  exit 1
fi

# the settings of Maven live in the home directory, never in the repository
settings="$HOME/.m2/settings-ultibiz.xml"
mkdir -p "$HOME/.m2"
cat > "$settings" <<XML
<settings>
  <servers>
    <server>
      <id>github</id>
      <username>$actor</username>
      <password>$token</password>
    </server>
  </servers>
</settings>
XML
chmod 600 "$settings"
trap 'rm -f "$settings"' EXIT

echo "== the publication of $REPO version $version =="
JAVA_HOME="${JAVA_HOME:-/opt/jdk-21}" MAVEN_OPTS="${MAVEN_OPTS:--Xmx900m}" \
  mvn -B deploy -DskipTests -s "$settings"

echo "== the published artifacts =="
for module in ultibiz-parent ultibiz-spi ultibiz-core ultibiz-web; do
  code=$(curl -s -o /dev/null -w '%{http_code}' \
    "https://maven.pkg.github.com/$REPO/com/ultibiz/$module/$version/$module-$version.pom" \
    -H "Authorization: Bearer $token")
  echo "  $module $version: the pom answers $code"
done
echo "== the publication is done =="
