#!/bin/sh
# Builds dist/corrosion-<arch>-unknown-linux-musl.tar.gz: a static corrosion binary of the upstream
# release in static/version, for the architecture of this machine. It needs no glibc on the host, so
# Coolify Nodes with an older glibc (RHEL 8, SLES 15, Ubuntu 22.04) and musl hosts can run it.
# Run it in a rust:<toolchain>-alpine container from the repository root:
#   docker run --rm -v "$PWD:/work" -w /work rust:1.89-alpine sh static/build.sh
set -eu

version="$(cat static/version)"
target="$(rustc -vV | sed -n 's/^host: //p')"
case "$target" in
    x86_64-unknown-linux-musl | aarch64-unknown-linux-musl) ;;
    *) echo "Run this script in a musl Rust container, not on $target." >&2; exit 1 ;;
esac
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

apk add --no-cache musl-dev gcc g++ make perl cmake clang linux-headers git binutils >/dev/null
git clone -q --depth 1 --branch "$version" https://github.com/superfly/corrosion.git "$work/src"
# tokio_unstable is set in .cargo/config.toml only for the gnu targets.
RUSTFLAGS="--cfg tokio_unstable -C target-feature=+crt-static" \
    cargo build --release --locked -p corrosion --manifest-path "$work/src/Cargo.toml" --target "$target"
binary="$work/src/target/$target/release/corrosion"
strip "$binary"
# A static binary has no program interpreter and needs no shared libraries.
if readelf -l "$binary" | grep -q INTERP; then
    echo "corrosion is not static." >&2
    exit 1
fi
"$binary" --version

mkdir -p "$work/out" dist
cp "$binary" "$work/out/corrosion"
archive="corrosion-$target.tar.gz"
tar -czf "dist/$archive" -C "$work/out" corrosion
(cd dist && sha256sum "$archive" > "$archive.sha256" && sha512sum "$archive" > "$archive.sha512")
cat "dist/$archive.sha512"
