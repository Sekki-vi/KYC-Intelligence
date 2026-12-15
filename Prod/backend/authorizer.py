import base64
import hashlib
import hmac
import json
import os
import time

import boto3

PREFIX = os.environ["PARAM_PREFIX"]
SHA256_DIGEST_INFO = bytes.fromhex("3031300d060960864801650304020105000420")
_config = None

def config():
    global _config
    if _config is None:
        names = [f"{PREFIX}/oidc/{n}" for n in ("issuer", "audience", "jwks")]
        params = boto3.client("ssm").get_parameters(Names=names, WithDecryption=True)["Parameters"]
        values = {p["Name"].rsplit("/", 1)[1]: p["Value"] for p in params}
        _config = {"issuer": values["issuer"], "audience": values["audience"], "keys": json.loads(values["jwks"])["keys"]}
    return _config

def b64d(value):
    return base64.urlsafe_b64decode(value + "=" * (-len(value) % 4))

def rs256_valid(signing_input, signature, jwk):
    n = int.from_bytes(b64d(jwk["n"]), "big")
    e = int.from_bytes(b64d(jwk["e"]), "big")
    size = (n.bit_length() + 7) // 8
    if len(signature) != size:
        return False
    digest = hashlib.sha256(signing_input).digest()
    padding = b"\xff" * (size - len(SHA256_DIGEST_INFO) - len(digest) - 3)
    expected = b"\x00\x01" + padding + b"\x00" + SHA256_DIGEST_INFO + digest
    actual = pow(int.from_bytes(signature, "big"), e, n).to_bytes(size, "big")
    return hmac.compare_digest(actual, expected)

def validate(token):
    cfg = config()
    header_b64, payload_b64, sig_b64 = token.split(".")
    header = json.loads(b64d(header_b64))
    claims = json.loads(b64d(payload_b64))
    jwk = next((k for k in cfg["keys"] if k["kid"] == header.get("kid")), None)
    if header.get("alg") != "RS256" or not jwk:
        raise ValueError("unsupported key")
    if not rs256_valid(f"{header_b64}.{payload_b64}".encode(), b64d(sig_b64), jwk):
        raise ValueError("bad signature")
    if claims.get("iss") != cfg["issuer"] or claims.get("aud") != cfg["audience"]:
        raise ValueError("wrong issuer or audience")
    if claims.get("token_use") != "id" or claims.get("exp", 0) < time.time():
        raise ValueError("expired or wrong token type")
    return claims

def policy(effect, arn, context=None):
    base = arn.split("/")[0] + "/" + arn.split("/")[1] + "/*"
    return {
        "principalId": (context or {}).get("email", "anonymous"),
        "policyDocument": {
            "Version": "2012-10-17",
            "Statement": [{"Action": "execute-api:Invoke", "Effect": effect, "Resource": base}]
        },
        "context": context or {}
    }

def handler(event,context):
    token = event.get("authorizationToken", "")
    token = token[7:] if token.lower().startswith("bearer ") else token
    try:
        claims = validate(token)
    except Exception:
        return policy("Deny", event["methodArn"])
    return policy("Allow", event["methodArn"], {"email": claims.get("email", claims["sub"])})
