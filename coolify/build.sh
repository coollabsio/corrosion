#!/bin/sh
# Builds dist/corrosion-<arch>-unknown-linux-gnu.tar.gz: the corrosion binary of the upstream release
# in coolify/version, linked against glibc 2.34, for the architecture of this machine. The upstream
# binaries need glibc 2.39, so Coolify Nodes with an older glibc (RHEL 9, SLES 15, Ubuntu 22.04) cannot
# run them. The binary is not static: Corrosion loads its SQLite extension (crsqlite) with dlopen.
# Run it in a Rocky Linux 9 container (glibc 2.34) from the repository root:
#   docker run --rm -v "$PWD:/work" -w /work rockylinux/rockylinux:9 sh coolify/build.sh
set -eu

version="$(cat coolify/version)"
target="$(uname -m)-unknown-linux-gnu"
case "$target" in
    x86_64-unknown-linux-gnu | aarch64-unknown-linux-gnu) ;;
    *) echo "Unsupported architecture: $(uname -m)" >&2; exit 1 ;;
esac
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

dnf install -y -q gcc gcc-c++ clang cmake perl make git binutils >/dev/null
curl -fsSL https://sh.rustup.rs | sh -s -- -y -q --profile minimal --default-toolchain 1.89 >/dev/null
. "$HOME/.cargo/env"
git clone -q --depth 1 --branch "$version" https://github.com/superfly/corrosion.git "$work/src"
# The upstream .cargo/config.toml links with mold, which Rocky Linux does not have. RUSTFLAGS replaces
# its rustflags, so tokio_unstable is set again here.
export CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER=cc CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_LINKER=cc
RUSTFLAGS="--cfg tokio_unstable" \
    cargo build --release --locked -p corrosion --manifest-path "$work/src/Cargo.toml" --target "$target"
binary="$work/src/target/$target/release/corrosion"
strip "$binary"
newest_glibc="$(objdump -T "$binary" | grep -o 'GLIBC_[0-9.]*' | sed 's/GLIBC_//' | sort -uV | tail -n 1)"
if [ "$(printf '2.34\n%s\n' "$newest_glibc" | sort -V | tail -n 1)" != 2.34 ]; then
    echo "corrosion needs glibc $newest_glibc, not 2.34." >&2
    exit 1
fi
"$binary" --version

mkdir -p "$work/out" dist
cp "$binary" "$work/out/corrosion"
archive="corrosion-$target.tar.gz"
tar -czf "dist/$archive" -C "$work/out" corrosion
(cd dist && sha256sum "$archive" > "$archive.sha256" && sha512sum "$archive" > "$archive.sha512")
cat "dist/$archive.sha512"
