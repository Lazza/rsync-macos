#!/usr/bin/env bash
# Build a universal (x86_64 + arm64) macOS rsync binary from an official
# upstream release tarball. No rsync fork is used.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ -f "${ROOT}/versions.env" ]]; then
  # shellcheck disable=SC1091
  source "${ROOT}/versions.env"
fi

RSYNC_VERSION="${RSYNC_VERSION:?Set RSYNC_VERSION or edit versions.env}"
RSYNC_SHA256="${RSYNC_SHA256:?Set RSYNC_SHA256 or edit versions.env}"
RSYNC_URL="${RSYNC_URL:-https://github.com/RsyncProject/rsync/releases/download/v${RSYNC_VERSION}/rsync-${RSYNC_VERSION}.tar.gz}"

BUILD_ROOT="${BUILD_ROOT:-${ROOT}/build}"
DIST_DIR="${DIST_DIR:-${ROOT}/dist}"
CC="${CC:-/usr/bin/clang}"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "error: this script must run on macOS (got $(uname -s))" >&2
  exit 1
fi

if [[ ! -x "${CC}" ]]; then
  echo "error: Apple clang not found at ${CC}" >&2
  exit 1
fi

echo "==> Using compiler: ${CC}"
"${CC}" --version | head -n 1

mkdir -p "${BUILD_ROOT}" "${DIST_DIR}"
cd "${BUILD_ROOT}"

TARBALL="rsync-${RSYNC_VERSION}.tar.gz"
if [[ ! -f "${TARBALL}" ]]; then
  echo "==> Downloading ${RSYNC_URL}"
  curl -fsSL -o "${TARBALL}" "${RSYNC_URL}"
fi

echo "==> Verifying SHA-256"
echo "${RSYNC_SHA256}  ${TARBALL}" | shasum -a 256 -c -

SRC_DIR="${BUILD_ROOT}/rsync-${RSYNC_VERSION}"
rm -rf "${SRC_DIR}"
tar xzf "${TARBALL}"

CONFIGURE_FLAGS=(
  --disable-openssl
  --disable-xxhash
  --disable-zstd
  --disable-lz4
  --disable-idn
  --disable-md2man
  --with-included-zlib
  --with-included-popt
)

build_one() {
  local arch="$1"
  local minos="$2"
  local work="${BUILD_ROOT}/work-${arch}"

  echo "==> Building ${arch} (MACOSX_DEPLOYMENT_TARGET=${minos})"
  rm -rf "${work}"
  mkdir -p "${work}"
  # Fresh source tree per arch so configure/make state does not leak.
  cp -a "${SRC_DIR}" "${work}/src"
  cd "${work}/src"

  export MACOSX_DEPLOYMENT_TARGET="${minos}"
  export CC
  export CFLAGS="-arch ${arch} -mmacosx-version-min=${minos} -O2"
  export LDFLAGS="-arch ${arch} -mmacosx-version-min=${minos}"
  unset CPPFLAGS LIBS

  ./configure "${CONFIGURE_FLAGS[@]}"
  make -j"$(sysctl -n hw.ncpu)"

  if [[ ! -f rsync ]]; then
    echo "error: rsync binary missing after build (${arch})" >&2
    exit 1
  fi

  cp rsync "${work}/rsync"
  file "${work}/rsync"
  otool -L "${work}/rsync"
}

build_one x86_64 10.13
build_one arm64 11.0

UNIVERSAL="${DIST_DIR}/rsync"
echo "==> Creating universal binary"
lipo -create \
  "${BUILD_ROOT}/work-x86_64/rsync" \
  "${BUILD_ROOT}/work-arm64/rsync" \
  -output "${UNIVERSAL}"
chmod +x "${UNIVERSAL}"

echo "==> Binary info"
file "${UNIVERSAL}"
lipo -info "${UNIVERSAL}"
otool -L "${UNIVERSAL}"
echo "--- version load commands ---"
otool -l "${UNIVERSAL}" | awk '
  /LC_VERSION_MIN_MACOSX|LC_BUILD_VERSION/ {p=1}
  p {print}
  /^Load command/ && p && !/LC_VERSION_MIN_MACOSX|LC_BUILD_VERSION/ {if(seen++) exit}
'

STAGE="${DIST_DIR}/rsync-${RSYNC_VERSION}-macos-universal"
echo "==> Staging release directory ${STAGE}"
rm -rf "${STAGE}"
mkdir -p "${STAGE}"
cp "${UNIVERSAL}" "${STAGE}/rsync"
cp "${SRC_DIR}/COPYING" "${STAGE}/COPYING"
cat > "${STAGE}/README.txt" <<EOF
rsync ${RSYNC_VERSION} for macOS (universal: x86_64 + arm64)

Unmodified build of the official rsync ${RSYNC_VERSION} release:
https://github.com/RsyncProject/rsync

Binaries and source for this project are published at:
https://github.com/Lazza/rsync-macos/releases

Minimum macOS versions:
  - Intel (x86_64): 10.13 High Sierra
  - Apple Silicon (arm64): 11.0 Big Sur

Optional libraries disabled (system libraries only):
  --disable-openssl --disable-xxhash --disable-zstd --disable-lz4 --disable-idn
  --with-included-zlib --with-included-popt

License: GNU GPL version 3 or later. See COPYING.

Source for this build is on the same GitHub Release as
rsync-${RSYNC_VERSION}-macos-source.tar.gz.
EOF

ARCHIVE="${DIST_DIR}/rsync-${RSYNC_VERSION}-macos-universal.tar.gz"
echo "==> Writing ${ARCHIVE}"
tar -C "${DIST_DIR}" -czf "${ARCHIVE}" "$(basename "${STAGE}")"

# Source bundle: upstream tarball + exact build inputs from this repo.
SRC_BUNDLE_DIR="${DIST_DIR}/rsync-${RSYNC_VERSION}-macos-source"
echo "==> Assembling source bundle ${SRC_BUNDLE_DIR}"
rm -rf "${SRC_BUNDLE_DIR}"
mkdir -p "${SRC_BUNDLE_DIR}/recipe"
cp "${BUILD_ROOT}/${TARBALL}" "${SRC_BUNDLE_DIR}/"
cp "${ROOT}/versions.env" "${SRC_BUNDLE_DIR}/recipe/"
cp "${ROOT}/scripts/build-macos.sh" "${SRC_BUNDLE_DIR}/recipe/"
cp "${ROOT}/LICENSE" "${SRC_BUNDLE_DIR}/recipe/"
if [[ -f "${ROOT}/.github/workflows/release.yml" ]]; then
  mkdir -p "${SRC_BUNDLE_DIR}/recipe/.github/workflows"
  cp "${ROOT}/.github/workflows/release.yml" "${SRC_BUNDLE_DIR}/recipe/.github/workflows/"
fi
cat > "${SRC_BUNDLE_DIR}/README.txt" <<EOF
Source for rsync ${RSYNC_VERSION} macOS universal build

Contents:
  - ${TARBALL}
      Official upstream release used to produce the binary (verify SHA-256
      against versions.env).
  - recipe/
      Exact build script, version pins, and CI workflow used for this build.

Rebuild on a Mac with Xcode command-line tools:

  bash recipe/build-macos.sh

Licensed under GNU GPL version 3 or later (see COPYING inside the upstream
tarball and recipe/LICENSE).
EOF

SRC_ARCHIVE="${DIST_DIR}/rsync-${RSYNC_VERSION}-macos-source.tar.gz"
tar -C "${DIST_DIR}" -czf "${SRC_ARCHIVE}" "$(basename "${SRC_BUNDLE_DIR}")"

(
  cd "${DIST_DIR}"
  shasum -a 256 \
    "$(basename "${ARCHIVE}")" \
    "$(basename "${SRC_ARCHIVE}")" \
    > SHA256SUMS
)

echo "==> Done"
echo "    ${ARCHIVE}"
echo "    ${SRC_ARCHIVE}"
echo "    ${DIST_DIR}/SHA256SUMS"
cat "${DIST_DIR}/SHA256SUMS"
