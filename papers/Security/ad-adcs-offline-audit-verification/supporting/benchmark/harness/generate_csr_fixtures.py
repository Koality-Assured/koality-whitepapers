"""Generate deterministic synthetic PKCS#10 CSR edge-case fixtures using OpenSSL 3.3.1 and cryptography.

Private keys are created strictly in a temporary directory and deleted immediately after
signing each CSR; only public PKCS#10 .req files are written to the fixture directory.
All identities use synthetic corp.example.com domains.
"""

from __future__ import annotations

import base64
from pathlib import Path
import subprocess
import tempfile

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec, rsa
from cryptography.x509.oid import NameOID


FIXTURE_DIR = Path(__file__).resolve().parent.parent / "fixtures" / "csr"


def run_openssl(args: list[str]) -> None:
    proc = subprocess.run(["openssl", *args], capture_output=True, text=True, check=False)
    if proc.returncode != 0:
        raise RuntimeError(f"openssl {' '.join(args)} failed ({proc.returncode}): {proc.stderr}")


def generate_openssl_csr(
    out_name: str,
    *,
    key_args: list[str],
    digest_flag: str,
    subj: str,
    ext_cfg: str | None = None,
) -> Path:
    out_path = FIXTURE_DIR / out_name
    with tempfile.TemporaryDirectory() as tmpdir:
        tmp = Path(tmpdir)
        key_path = tmp / "ephemeral.key"
        run_openssl(["genpkey", *key_args, "-out", str(key_path)])
        req_cmd = ["req", "-new", digest_flag, "-key", str(key_path), "-subj", subj, "-out", str(out_path)]
        if ext_cfg is not None:
            cfg_path = tmp / "req.cnf"
            cfg_path.write_text(ext_cfg, encoding="ascii")
            req_cmd.extend(["-config", str(cfg_path), "-extensions", "v3_req"])
        run_openssl(req_cmd)
    return out_path


def generate_bitflipped_rsa_csr(out_name: str) -> Path:
    """Create a structurally valid ASN.1 PKCS#10 CSR whose signature bit is flipped."""
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    csr = (
        x509.CertificateSigningRequestBuilder()
        .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "tampered.corp.example.com")]))
        .add_extension(
            x509.SubjectAlternativeName([x509.DNSName("tampered.corp.example.com")]),
            critical=False,
        )
        .sign(key, hashes.SHA256())
    )
    der = bytearray(csr.public_bytes(serialization.Encoding.DER))
    # Flip a bit near the end of the DER buffer (inside the signature BIT STRING)
    der[-10] ^= 0xFF
    b64 = base64.encodebytes(bytes(der)).decode("ascii")
    pem = f"-----BEGIN CERTIFICATE REQUEST-----\n{b64}-----END CERTIFICATE REQUEST-----\n"
    out_path = FIXTURE_DIR / out_name
    out_path.write_text(pem, encoding="ascii")
    return out_path


def main() -> None:
    FIXTURE_DIR.mkdir(parents=True, exist_ok=True)

    # 1. RSA-2048 valid (should pass with NIST/BSI <3072 warning)
    generate_openssl_csr(
        "synth_rsa2048_valid.req",
        key_args=["-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:2048"],
        digest_flag="-sha256",
        subj="/C=US/O=Example Corp/CN=app01.corp.example.com",
        ext_cfg="[req]\ndistinguished_name=dn\n[dn]\n[v3_req]\nsubjectAltName=DNS:app01.corp.example.com\n",
    )

    # 2. RSA-3072 valid (should pass with zero warnings)
    generate_openssl_csr(
        "synth_rsa3072_valid.req",
        key_args=["-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:3072"],
        digest_flag="-sha256",
        subj="/C=US/O=Example Corp/CN=app02.corp.example.com",
        ext_cfg="[req]\ndistinguished_name=dn\n[dn]\n[v3_req]\nsubjectAltName=DNS:app02.corp.example.com\n",
    )

    # 3. SHA-1 signature (should be rejected by ForbiddenSignatureAlgorithms)
    generate_openssl_csr(
        "synth_rsa2048_sha1.req",
        key_args=["-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:2048"],
        digest_flag="-sha1",
        subj="/C=US/O=Example Corp/CN=legacy-sha1.corp.example.com",
        ext_cfg="[req]\ndistinguished_name=dn\n[dn]\n[v3_req]\nsubjectAltName=DNS:legacy-sha1.corp.example.com\n",
    )

    # 4. UPN SAN spoofing alongside benign CN (ADCS ESC1 / ALT_SEC_ID_USER pattern)
    generate_openssl_csr(
        "synth_upn_san_spoof.req",
        key_args=["-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:2048"],
        digest_flag="-sha256",
        subj="/C=US/O=Example Corp/CN=lowpriv-user.corp.example.com",
        ext_cfg=(
            "[req]\ndistinguished_name=dn\n[dn]\n"
            "[v3_req]\nsubjectAltName=@alt_names\n"
            "[alt_names]\n"
            "DNS.1 = lowpriv-user.corp.example.com\n"
            "otherName.1 = 1.3.6.1.4.1.311.20.2.3;UTF8:administrator@corp.example.com\n"
        ),
    )

    # 5. Multi-SAN with wildcard, DNS, IPv4, URI
    generate_openssl_csr(
        "synth_multi_san_wildcard.req",
        key_args=["-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:3072"],
        digest_flag="-sha256",
        subj="/C=US/O=Example Corp/CN=edge.corp.example.com",
        ext_cfg=(
            "[req]\ndistinguished_name=dn\n[dn]\n"
            "[v3_req]\nsubjectAltName=@alt_names\n"
            "[alt_names]\n"
            "DNS.1 = edge.corp.example.com\n"
            "DNS.2 = *.corp.example.com\n"
            "IP.1 = 192.0.2.10\n"
            "URI.1 = https://edge.corp.example.com/api\n"
        ),
    )

    # 6. ECC P-256 valid
    generate_openssl_csr(
        "synth_ecc_p256_valid.req",
        key_args=["-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-256"],
        digest_flag="-sha256",
        subj="/C=US/O=Example Corp/CN=ecc256.corp.example.com",
        ext_cfg="[req]\ndistinguished_name=dn\n[dn]\n[v3_req]\nsubjectAltName=DNS:ecc256.corp.example.com\n",
    )

    # 7. ECC P-384 valid
    generate_openssl_csr(
        "synth_ecc_p384_valid.req",
        key_args=["-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-384"],
        digest_flag="-sha384",
        subj="/C=US/O=Example Corp/CN=ecc384.corp.example.com",
        ext_cfg="[req]\ndistinguished_name=dn\n[dn]\n[v3_req]\nsubjectAltName=DNS:ecc384.corp.example.com\n",
    )

    # 8. Valid ASN.1 PKCS#10 with flipped signature bit (tests CheckSignature vs decode failure)
    generate_bitflipped_rsa_csr("synth_tampered_sig_valid_asn1.req")

    print(f"Generated {len(list(FIXTURE_DIR.glob('*.req')))} CSR fixtures in {FIXTURE_DIR}")


if __name__ == "__main__":
    main()
