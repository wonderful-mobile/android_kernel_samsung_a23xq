#!/usr/bin/env bash
# Build the GKI portion of the paired vendor filesystem from this exact kernel.
# No key material is copied other than the public certificate.
set -euo pipefail
out=$1
dest=$2
for flag in MODULE_SIG MODULE_SIG_PROTECT MODVERSIONS CRYPTO_SHA256; do
    grep -qx "CONFIG_${flag}=y" "$out/.config" || {
        echo "Missing CONFIG_$flag" >&2
        exit 1
    }
done
mkdir -p "$dest"
cert="$out/certs/signing_key.x509"
openssl x509 -inform DER -in "$cert" -out "$dest/module-cert.pem"
for path in net/rfkill/rfkill lib/crypto/libarc4 net/tipc/tipc; do
    file=${path##*/}.ko
    # Strip before signing. Never sign binary input from a device.
    llvm-strip --strip-debug "$out/$path.ko" -o "$dest/$file"
    "$out/scripts/sign-file" sha256 "$out/certs/signing_key.pem" "$cert" "$dest/$file"
done
python3 "$(dirname "$0")/verify-gki.py" "$out" "$dest"
(cd "$dest" && sha256sum rfkill.ko libarc4.ko tipc.ko > modules.sha256)
