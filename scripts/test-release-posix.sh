#!/bin/sh
# Run an already-built release CLI from an isolated directory. Emit one JSON receipt.
set -eu

die() {
    printf '%s\n' "$*" >&2
    exit 1
}

[ "$#" -eq 2 ] || die 'usage: sh scripts/test-release-posix.sh ARTIFACT_DIRECTORY TARGET'
host_os=$(uname -s)
host_machine=$(uname -m)
target=$2
case "$target:$host_os:$host_machine" in
    linux-x64:Linux:x86_64)
        file=tigrrev-linux
        format=ELF
        machine=x86-64
        ;;
    macos-x64:Darwin:x86_64)
        file=tigrrev-macos-x64
        format=Mach-O
        machine=x86-64
        ;;
    macos-arm64:Darwin:arm64)
        file=tigrrev-macos-arm64
        format=Mach-O
        machine=arm64
        ;;
    *) die "target $target cannot be tested on $host_os $host_machine" ;;
esac

digest() {
    if [ "$host_os" = Darwin ]; then
        digest_line=$(shasum -a 256 "$1") || return 1
    else
        digest_line=$(sha256sum "$1") || return 1
    fi
    printf '%s\n' "${digest_line%% *}"
}

artifact_directory=$(cd -- "$1" && pwd -P)
artifact=$artifact_directory/$file
[ -f "$artifact" ] && [ -s "$artifact" ] || die "missing or empty artifact $file"
hash=$(digest "$artifact") || die "could not hash $file"
printf '%s\n' "$hash" | grep -Eq '^[a-f0-9]{64}$' || die "invalid SHA-256 for $file"
bytes=$(wc -c < "$artifact" | tr -d '[:space:]')
printf '%s\n' "$bytes" | grep -Eq '^[1-9][0-9]*$' || die "invalid byte count for $file"

stage=$(mktemp -d "${TMPDIR:-/tmp}/tigrrev-portable.XXXXXXXX")
executable=$stage/'TigrRev thử nghiệm'
input=$stage/'Vùng byte.bin'
cleanup() {
    rm -f "$executable" "$input"
    rmdir "$stage"
}
trap cleanup 0
trap 'exit 1' HUP INT TERM
cp "$artifact" "$executable"
chmod u+x "$executable"
[ "$(digest "$executable")" = "$hash" ] || die "staged digest mismatch for $file"
printf 'OUTSIDE\000TIGRREV_PORTABLE\000OTHER' > "$input"

run() (
    cd "$stage"
    env -i HOME="$stage" PATH=/usr/bin:/bin "$executable" "$@"
)

version=$(run version) || die "$file failed version check"
printf '%s\n' "$version" | grep -Eq '^engine=[0-9]+\.[0-9]+$' || die "missing engine version for $file"
printf '%s\n' "$version" | grep -Eq '^plugin_sdk=[0-9]+\.[0-9]+$' || die "missing SDK version for $file"
report=$(run inspect "$executable") || die "$file failed self-inspection"
for expected in "format=$format" "machine=$machine" "bits=64"; do
    printf '%s\n' "$report" | grep -Fxq "$expected" || die "unexpected inspection result for $file"
done
result=$(run plugin "$input" strings --range 8 16) || die "$file failed plugin range check"
expected=$(printf 'plugin=strings lines=1 file_offset=8 byte_count=16\nTIGRREV_PORTABLE')
[ "$result" = "$expected" ] || die "unexpected plugin range output for $file"
status=0
failure=$(run plugin "$input" strings --range 8 999) || status=$?
[ "$status" -eq 1 ] && [ "$failure" = 'error=plugin byte range is outside the input: strings' ] \
    || die "invalid range was not rejected by $file"
[ "$(digest "$artifact")" = "$hash" ] || die "artifact changed during the $target smoke test"

printf '{"schema":1,"profile":"tigrrev-posix-portable/1","target":"%s","file":"%s","sha256":"%s","bytes":%s,"host_os":"%s","host_machine":"%s"}\n' \
    "$target" "$file" "$hash" "$bytes" "$host_os" "$host_machine"
