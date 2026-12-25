"""Self-signed TLS certificate bootstrap for the desktop launcher.

A fresh Windows install has no certificates, and `server.py` only enables
SSL when cert+key exist — so the launcher generates a throwaway
self-signed certificate on first run (SANs covering localhost / hostname /
LAN IPs) and reuses it afterwards.  This is a
convenience certificate for LAN use: browsers will show an "untrusted"
warning the user accepts once.  Real deployments can point
MRRC_SSL_CERT / MRRC_SSL_KEY at proper certificates instead (the
launcher and server both honour those env vars first).
"""
from __future__ import annotations

import datetime
import ipaddress
import logging
import socket
from pathlib import Path

logger = logging.getLogger("mrrc.ssl")

CERT_FILENAME = "server.crt"
KEY_FILENAME = "server.key"
# Apple requires TLS server certificates issued after 2019-07-01 to carry
# ExtendedKeyUsage=serverAuth and to be valid for at most 825 days
# (support.apple.com/103769).  iOS 17 refuses the handshake otherwise, even
# when the app's URLSession delegate accepts the server trust.
MAX_VALID_DAYS = 825
VALID_DAYS = MAX_VALID_DAYS

# A pair this close to expiry is replaced instead of reused, so a certificate
# that is about to expire is never the one served.
MIN_VALID_REMAINING = datetime.timedelta(days=30)


def _lan_ips() -> list[str]:
    """Best-effort local IPv4 addresses for the certificate SAN list."""
    ips: set[str] = set()
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            # TEST-NET-1 (RFC 5737) — selects the outbound interface
            # without sending any traffic.
            s.connect(("192.0.2.1", 80))
            ips.add(s.getsockname()[0])
        finally:
            s.close()
    except OSError:
        pass
    try:
        # gethostbyname_ex returns every IPv4 address bound to the host name.
        # gethostbyname alone returns just the first one; with a VPN/proxy
        # virtual adapter ahead of the LAN interface that is the proxy's
        # address (198.18.x.x), and the real LAN IP would be missing from SAN.
        _, _, host_addrs = socket.gethostbyname_ex(socket.gethostname())
        ips.update(host_addrs)
    except OSError:
        pass
    ips.discard("127.0.0.1")
    return sorted(ips)


def _server_san_entries(x509, dns_names):
    """SAN list for a LAN-facing server cert: requested names plus this machine."""
    entries = []
    seen_dns: set[str] = set()
    seen_ips: set[str] = set()

    def add_dns(name):
        if name and name not in seen_dns:
            seen_dns.add(name)
            entries.append(x509.DNSName(name))

    def add_ip(value):
        try:
            addr = ipaddress.ip_address(str(value))
        except ValueError:
            return
        key = str(addr)
        if key not in seen_ips:
            seen_ips.add(key)
            entries.append(x509.IPAddress(addr))

    for name in dns_names:
        add_dns(name)
    hostname = socket.gethostname()
    add_dns("localhost")
    add_dns(hostname)
    add_dns(f"{hostname}.local")
    add_ip("127.0.0.1")
    add_ip("::1")
    for ip in _lan_ips():
        add_ip(ip)
    return entries


def _pair_is_usable(cert_path: Path, key_path: Path, names) -> bool:
    """Whether the pair already on disk can keep serving ``name``.

    Ways it cannot, and a bare ``exists()`` would serve every one of them as-is: it names a
    different instance (the hub verifies the upstream *by name*), it has expired, its private half
    does not match (no TLS handshake can complete), it is not a certificate at all, or it predates
    the iOS 13+ TLS requirements (missing EKU serverAuth, or valid for more than 825 days).
    """
    try:
        from cryptography import x509
        from cryptography.hazmat.primitives import serialization
    except ImportError:
        return False
    try:
        cert = x509.load_pem_x509_certificate(cert_path.read_bytes())
        key = serialization.load_pem_private_key(key_path.read_bytes(), password=None)
    except Exception:  # noqa: BLE001 — anything unreadable is a pair to replace, not to serve
        return False

    wanted = [names] if isinstance(names, str) else list(names)
    present = {str(attr.value)
               for attr in cert.subject.get_attributes_for_oid(x509.oid.NameOID.COMMON_NAME)}
    try:
        san = cert.extensions.get_extension_for_class(x509.SubjectAlternativeName).value
    except x509.ExtensionNotFound:
        pass
    else:
        present.update(san.get_values_for_type(x509.DNSName))
    # **全部**名字都要在：双节点时一张证书同时覆盖两个入口名，少一个就会在某一边 502。
    if not all(name in present for name in wanted):
        return False

    now = datetime.datetime.now(datetime.timezone.utc)
    if cert.not_valid_after_utc - MIN_VALID_REMAINING <= now:
        return False
    if cert.not_valid_after_utc - cert.not_valid_before_utc > datetime.timedelta(days=MAX_VALID_DAYS):
        return False
    try:
        eku = cert.extensions.get_extension_for_class(x509.ExtendedKeyUsage).value
    except x509.ExtensionNotFound:
        return False
    if x509.oid.ExtendedKeyUsageOID.SERVER_AUTH not in eku:
        return False

    encoding, fmt = serialization.Encoding.DER, serialization.PublicFormat.SubjectPublicKeyInfo
    return (cert.public_key().public_bytes(encoding, fmt)
            == key.public_key().public_bytes(encoding, fmt))


def sign_for(names, cert_dir: Path, filename: str = "fullchain.pem"):
    """Return a self-signed pair whose CN and SAN are ``name`` (an instance's entry name).

    The Cloud Hub verifies the instance by exactly this name (its /enroll endpoint refuses a
    certificate for any other), so the certificate the app serves when it is published through the
    hub must carry it. Same primitives as the localhost pair, different subject.

    **Idempotent**: a usable pair for ``name`` is reused, not re-signed. That is a correctness
    property rather than a saving — the hub *pins* the certificate this instance enrolled, so a
    signature that never reaches the hub (a second connect, a retry after a failed enroll) leaves
    the pinned and the served certificate as two different documents and the entry answers 502 for
    good: restarting only makes the process serve the newer file again while nginx keeps checking
    the pinned one (measured 2026-10-15 on a live Windows instance). Reusing means every later
    enroll re-sends the same bytes and any failure on the way is harmless.

    Rotating is therefore an explicit act: delete the certificate file (the shell path's
    ``FORCE=1`` does the same thing) and the next call signs a fresh pair.
    """
    names = [names] if isinstance(names, str) else [n for n in names if n]
    if not names:
        raise ValueError("sign_for needs at least one name")
    name = names[0]                      # CN = 主节点入口名（与单节点时逐字节一致）
    cert_dir = Path(cert_dir)
    cert_dir.mkdir(parents=True, exist_ok=True)
    cert_path = cert_dir / filename
    key_path = cert_dir / (name.split(".")[0] + ".key")
    if _pair_is_usable(cert_path, key_path, names):
        logger.info("reusing the certificate already signed for %s: %s", ", ".join(names), cert_path)
        return cert_path, key_path
    try:
        from cryptography import x509
        from cryptography.hazmat.primitives import hashes, serialization
        from cryptography.hazmat.primitives.asymmetric import ec
        from cryptography.x509.oid import NameOID
    except ImportError:
        logger.warning("cryptography not installed — cannot sign a certificate for %s", name)
        return None
    key = ec.generate_private_key(ec.SECP256R1())
    subject = x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, name)])
    san_entries = _server_san_entries(x509, names)
    now = datetime.datetime.now(datetime.timezone.utc)
    not_before = now - datetime.timedelta(minutes=5)
    cert = (
        x509.CertificateBuilder()
        .subject_name(subject)
        .issuer_name(subject)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(not_before)
        .not_valid_after(not_before + datetime.timedelta(days=VALID_DAYS))
        .add_extension(x509.SubjectAlternativeName(san_entries),
                       critical=False)
        .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
        .add_extension(x509.KeyUsage(
            digital_signature=True, content_commitment=False, key_encipherment=False,
            data_encipherment=False, key_agreement=False, key_cert_sign=False,
            crl_sign=False, encipher_only=False, decipher_only=False), critical=True)
        .add_extension(x509.ExtendedKeyUsage([x509.oid.ExtendedKeyUsageOID.SERVER_AUTH]),
                       critical=False)
        .sign(key, hashes.SHA256())
    )
    cert_path.write_bytes(cert.public_bytes(serialization.Encoding.PEM))
    key_path.write_bytes(
        key.private_bytes(
            serialization.Encoding.PEM,
            serialization.PrivateFormat.PKCS8,
            serialization.NoEncryption(),
        )
    )
    try:
        key_path.chmod(0o600)
    except OSError:
        pass
    logger.info("signed a self-signed certificate for %s", name)
    return cert_path, key_path


def ensure_self_signed(cert_dir: Path):
    """Return (cert_path, key_path), generating a self-signed pair if absent.

    Returns None when the cryptography package is unavailable or
    generation fails — the caller then falls back to plain HTTP.
    """
    cert_dir = Path(cert_dir)
    cert_path = cert_dir / CERT_FILENAME
    key_path = cert_dir / KEY_FILENAME
    if cert_path.exists() and key_path.exists():
        try:
            import cryptography  # noqa: F401  (the pair check needs it)
        except ImportError:
            # No way to inspect the pair, but it was servable before this
            # check existed; never degrade HTTPS because the verifier is absent.
            return cert_path, key_path
        if _pair_is_usable(cert_path, key_path, ["localhost"]):
            return cert_path, key_path

    try:
        from cryptography import x509
        from cryptography.hazmat.primitives import hashes, serialization
        from cryptography.hazmat.primitives.asymmetric import ec
        from cryptography.x509.oid import NameOID
    except ImportError:
        logger.warning("cryptography not installed — cannot generate self-signed cert")
        return None

    try:
        key = ec.generate_private_key(ec.SECP256R1())
        san_entries = _server_san_entries(x509, ["localhost"])

        now = datetime.datetime.now(datetime.timezone.utc)
        not_before = now - datetime.timedelta(minutes=5)
        cert = (
            x509.CertificateBuilder()
            .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "localhost")]))
            .issuer_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "localhost")]))
            .public_key(key.public_key())
            .serial_number(x509.random_serial_number())
            .not_valid_before(not_before)
            .not_valid_after(not_before + datetime.timedelta(days=VALID_DAYS))
            .add_extension(x509.SubjectAlternativeName(san_entries), critical=False)
            .add_extension(
                x509.BasicConstraints(ca=False, path_length=None), critical=True
            )
            .add_extension(x509.KeyUsage(
                digital_signature=True, content_commitment=False, key_encipherment=False,
                data_encipherment=False, key_agreement=False, key_cert_sign=False,
                crl_sign=False, encipher_only=False, decipher_only=False), critical=True)
            .add_extension(x509.ExtendedKeyUsage([x509.oid.ExtendedKeyUsageOID.SERVER_AUTH]),
                           critical=False)
            .sign(key, hashes.SHA256())
        )

        cert_dir.mkdir(parents=True, exist_ok=True)
        key_path.write_bytes(
            key.private_bytes(
                serialization.Encoding.PEM,
                serialization.PrivateFormat.TraditionalOpenSSL,
                serialization.NoEncryption(),
            )
        )
        try:
            key_path.chmod(0o600)
        except OSError:
            pass  # Windows ACLs don't map POSIX modes — fine
        cert_path.write_bytes(cert.public_bytes(serialization.Encoding.PEM))
        logger.info("Generated self-signed TLS certificate: %s", cert_path)
        return cert_path, key_path
    except Exception as e:
        logger.warning("Self-signed certificate generation failed: %s", e)
        return None
