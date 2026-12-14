"""Prints the SHA-256 of the certificate that signed each APK (APK Signature
Scheme v2 or v3), the same value apksigner shows as the certificate digest.
Prints NONE for an APK with no such signature."""
import hashlib
import struct
import sys

V2, V3 = 0x7109871A, 0xF05368C0


def _lp(b, o):
    n = struct.unpack('<I', b[o:o + 4])[0]
    return b[o + 4:o + 4 + n], o + 4 + n


def cert_sha256(path):
    d = open(path, 'rb').read()
    eocd = d.rfind(b'PK\x05\x06')
    cd = struct.unpack('<I', d[eocd + 16:eocd + 20])[0]
    if d[cd - 16:cd] != b'APK Sig Block 42':
        return None
    size = struct.unpack('<Q', d[cd - 24:cd - 16])[0]
    p, end, found = cd - size, cd - 24, {}
    while p < end:
        n, kind = struct.unpack('<QI', d[p:p + 12])
        value = d[p + 12:p + 8 + n]
        p += 8 + n
        if kind in (V2, V3):
            signers, _ = _lp(value, 0)
            signer, _ = _lp(signers, 0)
            signed, _ = _lp(signer, 0)
            _, o = _lp(signed, 0)
            certs, _ = _lp(signed, o)
            cert, _ = _lp(certs, 0)
            found[kind] = hashlib.sha256(cert).hexdigest()
    return found.get(V3) or found.get(V2)


for apk in sys.argv[1:]:
    print(apk, cert_sha256(apk) or 'NONE')
