#!/bin/bash
# build_ownapp.sh <id> [checkout]: build a LARGE core (0.3.x, 0.4.0) that has its own app (cores/<id>/app/sdk.toml) into a .cor that starts.
# build_core.sh packs the shared coreapp.bin, which has no code of such a core ("the code of the core ... is not in this application");
# this runs build_core.sh, then links the core's own app from the published SDK named below (kept in ~/trx64-sdk) and packs the .cor around the new bitstream.
# From MultiCore 0.3.8 on build_core.sh's own pack may stop for a core outside the tree: only its bitstream is used, so only a missing or failed bitstream stops this script.
# The checkout defaults to ~/trx-<id> (one checkout per core: other sessions switch the branch of ~/TRX64U-MultiCore). No tmux needed.
set -euo pipefail
SDK_VERSION=0.10.0
SDK_SHA=00426ecc3aa1c259f094d85282757e71230ff65f9a6aaa8e759c4bf8fe7e935b
die() { echo "build_ownapp: $*" >&2; exit 1; }
id=${1:?usage: build_ownapp.sh <id> [checkout]}
repo=${2:-$HOME/trx-$id}
[ -d "$repo/.git" ] || die "$repo is not a git checkout"
cd "$repo"
[ -d "cores/$id" ] || die "$repo has no cores/$id (wrong checkout?)"
[ -f "cores/$id/app/sdk.toml" ] || die "cores/$id has no own app: plain build_core.sh is enough"
[ -f "cores/$id/mono/core.toml" ] || die "cores/$id is not a large core"
[ -z "$(git status --short)" ] || die "uncommitted changes in $repo: commit first (build_core.sh builds only the committed state)"
echo "GUARD OK: $repo, branch $(git branch --show-current), $(git log --oneline -1)"
if docker ps --format '{{.Image}}' | grep -q vivado; then die "a Vivado container is running: one build at a time"; fi

# the app first: an SDK that does not fit shows in a minute, not after the bitstream
sdk=~/trx64-sdk/trx64-sdk-$SDK_VERSION.tar.gz; mkdir -p ~/trx64-sdk
[ -s "$sdk" ] || curl -fsSL -o "$sdk" "https://github.com/trx64-mc/sdk-foundation/releases/download/sdk-$SDK_VERSION/$(basename "$sdk")" || die "the download of SDK $SDK_VERSION"
echo "$SDK_SHA  $sdk" | sha256sum -c --quiet || die "$sdk is not the published SDK $SDK_VERSION (delete it and run again)"

sha=$(git rev-parse --short=8 HEAD)
app=~/"$id-app"; cor=~/"$id-cor"
rm -rf "$app" "$cor"; mkdir -p "$app" "$cor"
echo "=== link the core's own app ($(basename "$sdk"))"
docker run --rm --entrypoint /bin/bash --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$repo":/w -v "$(dirname "$sdk")":/sdk:ro -v "$app":/out -w /w \
    1541u-build:latest -c "RV_PREFIX=riscv32-unknown-elf- bash tools/sdk_core_app.sh /sdk/$(basename "$sdk") $id /out" 2>&1 | tail -2
[ -s "$app/$id.app" ] || die "the app was not linked"

start=$(date +%s)
log=~/"$id-build.log"
echo "=== build_core.sh $id (log $log)"
set +e
TRX_REPO="$repo" build_core.sh "$id" > "$log" 2>&1
set -e
grep -E "core WNS|^RED|\.cor  *:" "$log" || true
if grep -q "cannot remove /srv/trx64-build/app-src" "$log"; then
    die "root-owned files in /srv/trx64-build/app-src: when no other build runs, 'sudo rm -rf /srv/trx64-build/app-src' and run again"
fi
! grep -q "timing failed" "$log" || die "timing failed: keep $log"
if grep -nE 'CRITICAL WARNING.*(Synth 8-4445|Synth 8-2898|Designutils 20-1307|could not open|cannot open)' "$log" | head -5 | grep .; then die "Vivado skipped a file or a constraint"; fi

bit=/srv/trx64-build/cache/multicore/runs/local/large-$id/${id}_mono.bit
[ -s "$bit" ] || die "no bitstream at $bit"
grep -q 'mono cache hit' "$log" || [ "$(stat -c %Y "$bit")" -ge "$start" ] || die "$bit is older than this build (tail -40 $log)"
name=$(sed -n 's/^name *= *"\(.*\)".*/\1/p' "cores/$id/mono/core.toml" | head -1)
version=$(sed -n 's/^version *= *"\(.*\)".*/\1/p' "cores/$id/mono/core.toml" | head -1)
echo "=== pack $name $version"
tools/pack_large_cor.sh --id "$id" --name "$name" --version "$version" --bit "$bit" --app-bin "$app/$id.app" --heap 0 \
    --sizes "cores/$id/app/sdk.toml" --bit-commit "$sha" --app-commit "$sha" --out "$cor" 2>&1 | tail -2
out=~/trx64-artifacts/"$id-$sha-ownapp.cor"
cp "$cor/$id.cor" "$out"
ls -l "$out"; sha256sum "$out"
echo "Copy to the Mac:  scp multicore:$out ~/Downloads/   (use this -ownapp.cor, not $id-$sha.cor)"
