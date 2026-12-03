"""Mock Fatoora (ZATCA) gateway for testing ksa_compliance without real credentials.

Serves HTTPS on 443 and is reachable by the app containers through the Docker
network alias `gw-fatoora.zatca.gov.sa`, so the app code is untouched.
It acts as a tiny CA: it signs the CSR the app generates and returns a CSID,
then accepts invoices and answers REPORTED / CLEARED.
"""
import base64
import datetime
import json
import os
import ssl
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization

CA_CRT = "/mock/ca.crt"
CA_KEY = "/mock/ca.key"
TLS_CRT = "/mock/server.crt"
TLS_KEY = "/mock/server.key"

with open(CA_CRT, "rb") as f:
    CA_CERT = x509.load_pem_x509_certificate(f.read())
with open(CA_KEY, "rb") as f:
    CA_PRIVATE_KEY = serialization.load_pem_private_key(f.read(), password=None)

# compliance_request_id -> CSR PEM (so the production CSID matches the same key)
CSRS = {}
LAST_CSR = {"pem": None}


def _load_csr(value: str):
    v = (value or "").strip().replace("\\n", "\n")
    if "CERTIFICATE REQUEST" in v:
        return x509.load_pem_x509_csr(v.encode())
    raw = base64.b64decode(v)
    if b"CERTIFICATE REQUEST" in raw:
        return x509.load_pem_x509_csr(raw)
    try:
        return x509.load_der_x509_csr(raw)
    except Exception:
        pem = (
            b"-----BEGIN CERTIFICATE REQUEST-----\n"
            + base64.encodebytes(raw)
            + b"-----END CERTIFICATE REQUEST-----\n"
        )
        return x509.load_pem_x509_csr(pem)


def sign_csr(csr_pem: str) -> str:
    try:
        csr = _load_csr(csr_pem)
    except Exception:
        # Test placeholder (the CLI stub does not generate real keys):
        # return a dummy certificate so onboarding can proceed.
        dummy = b"MOCK-CERTIFICATE-PLACEHOLDER"
        return base64.b64encode(dummy).decode()
    now = datetime.datetime.now(datetime.timezone.utc)
    cert = (
        x509.CertificateBuilder()
        .subject_name(csr.subject)
        .issuer_name(CA_CERT.subject)
        .public_key(csr.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=3650))
        .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
        .add_extension(
            x509.KeyUsage(
                digital_signature=True,
                content_commitment=False,
                key_encipherment=True,
                data_encipherment=False,
                key_agreement=False,
                key_cert_sign=False,
                crl_sign=False,
                encipher_only=False,
                decipher_only=False,
            ),
            critical=True,
        )
        .add_extension(
            x509.ExtendedKeyUsage([x509.oid.ExtendedKeyUsageOID.CLIENT_AUTH]),
            critical=False,
        )
        .sign(CA_PRIVATE_KEY, hashes.SHA256())
    )
    return base64.b64encode(cert.public_bytes(serialization.Encoding.DER)).decode()


def csid_response(csr_pem: str):
    request_id = str(uuid.uuid4())
    CSRS[request_id] = csr_pem
    return {
        "requestID": request_id,
        "dispositionMessage": "ISSUED",
        "binarySecurityToken": sign_csr(csr_pem),
        "secret": base64.b64encode(os.urandom(32)).decode(),
    }


VALIDATION_OK = {
    "infoMessages": [],
    "warningMessages": [],
    "errorMessages": [],
    "status": "PASS",
}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        print("[mock-fatoora] " + (fmt % args), flush=True)

    def _send(self, code, payload):
        body = json.dumps(payload).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self._send(200, {"mock": "fatoora", "ok": True, "path": self.path})

    def do_POST(self):
        try:
            self._handle_post()
        except Exception as exc:  # keep the connection alive and surface the error
            print("[mock-fatoora] ERROR: %r" % (exc,), flush=True)
            self._send(500, {"message": "mock error", "error": repr(exc)})

    def _handle_post(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length else b"{}"
        try:
            data = json.loads(raw or b"{}")
        except Exception:
            data = {}
        path = self.path.split("?")[0].rstrip("/")

        if path.endswith("/compliance"):
            csr = data.get("csr") or LAST_CSR["pem"]
            if not csr:
                return self._send(400, {"message": "missing csr"})
            LAST_CSR["pem"] = csr
            return self._send(200, csid_response(csr))

        if path.endswith("/production/csids"):
            request_id = data.get("compliance_request_id") or ""
            csr = CSRS.get(request_id) or LAST_CSR["pem"]
            if not csr:
                return self._send(400, {"message": "unknown compliance request"})
            out = csid_response(csr)
            out["requestID"] = request_id or out["requestID"]
            return self._send(200, out)

        if path.endswith("/compliance/invoices"):
            if self.headers.get("Clearance-Status") == "1":
                return self._send(200, {
                    "validationResults": VALIDATION_OK,
                    "clearanceStatus": "CLEARED",
                    "clearedInvoice": data.get("invoice", ""),
                    "invoiceHash": data.get("invoiceHash", ""),
                })
            return self._send(200, {
                "validationResults": VALIDATION_OK,
                "reportingStatus": "REPORTED",
                "invoiceHash": data.get("invoiceHash", ""),
            })

        if path.endswith("/invoices/reporting/single"):
            return self._send(200, {
                "validationResults": VALIDATION_OK,
                "reportingStatus": "REPORTED",
                "invoiceHash": data.get("invoiceHash", ""),
            })

        if path.endswith("/invoices/clearance/single"):
            return self._send(200, {
                "validationResults": VALIDATION_OK,
                "clearanceStatus": "CLEARED",
                "clearedInvoice": data.get("invoice", ""),
                "invoiceHash": data.get("invoiceHash", ""),
            })

        return self._send(404, {"message": "unknown endpoint", "path": path})


def main():
    server = ThreadingHTTPServer(("0.0.0.0", 443), Handler)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(certfile=TLS_CRT, keyfile=TLS_KEY)
    server.socket = ctx.wrap_socket(server.socket, server_side=True)
    print("[mock-fatoora] listening on https://0.0.0.0:443", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
