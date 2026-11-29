#!/usr/bin/env python3
"""CI-only signing housekeeping through the App Store Connect API (key comes from the
environment, never printed). Prints only public metadata: ids, types, names, expiry, serials.
  list                      certificates, bundle IDs (com.benspink.lift*), profiles
  revoke <cert_id>          DELETE one certificate
  create <csr_path> <type>  create a certificate from a CSR made off-CI; writes <out>.cer (public)
  profile <bundle_id_str> <name> <cert_id>   create an IOS_APP_STORE profile; writes <out>.mobileprovision
"""
import base64, json, os, sys, time, urllib.request, urllib.parse, urllib.error
import jwt

key = open(os.environ["ASC_KEY_PATH"]).read()
def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
                      key, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})
def call(method, path, body=None):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, method=method,
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read(); return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        print("HTTP", e.code, e.read().decode()[:1500]); sys.exit(1)
def pages(path):
    out = []
    while path:
        d = call("GET", path); out += d["data"]
        nxt = d.get("links", {}).get("next")
        path = nxt.replace("https://api.appstoreconnect.apple.com", "") if nxt else None
    return out

cmd = sys.argv[1]
os.makedirs("signing-out", exist_ok=True)
if cmd == "list":
    print("== CERTIFICATES")
    for c in pages("/v1/certificates?limit=200&fields[certificates]=certificateType,displayName,name,expirationDate,serialNumber,platform,activated"):
        a = c["attributes"]
        print(json.dumps({"id": c["id"], "type": a.get("certificateType"), "name": a.get("name"), "display": a.get("displayName"),
                          "expires": a.get("expirationDate"), "serial": a.get("serialNumber"), "platform": a.get("platform"), "activated": a.get("activated")}))
    print("== BUNDLE IDS")
    for b in pages("/v1/bundleIds?limit=200&fields[bundleIds]=identifier,name,platform"):
        a = b["attributes"]
        if "benspink.lift" in a["identifier"]:
            caps = [x["attributes"]["capabilityType"] for x in call("GET", f"/v1/bundleIds/{b['id']}/bundleIdCapabilities")["data"]]
            print(json.dumps({"id": b["id"], "identifier": a["identifier"], "name": a["name"], "platform": a["platform"], "capabilities": caps}))
    print("== PROFILES")
    for p in pages("/v1/profiles?limit=200&fields[profiles]=name,profileType,profileState,expirationDate"):
        a = p["attributes"]
        print(json.dumps({"id": p["id"], "name": a["name"], "type": a["profileType"], "state": a["profileState"], "expires": a["expirationDate"]}))
elif cmd == "revoke":
    call("DELETE", f"/v1/certificates/{sys.argv[2]}"); print("revoked", sys.argv[2])
elif cmd == "create":
    csr = open(sys.argv[2]).read()
    d = call("POST", "/v1/certificates", {"data": {"type": "certificates", "attributes": {"certificateType": sys.argv[3], "csrContent": csr}}})["data"]
    a = d["attributes"]
    open("signing-out/cert.cer", "wb").write(base64.b64decode(a["certificateContent"]))
    print(json.dumps({"id": d["id"], "type": a["certificateType"], "name": a["name"], "expires": a["expirationDate"], "serial": a["serialNumber"]}))
elif cmd == "profile":
    ident, name, cert = sys.argv[2], sys.argv[3], sys.argv[4]
    bid = [b for b in pages("/v1/bundleIds?limit=200&filter[identifier]=" + urllib.parse.quote(ident)) if b["attributes"]["identifier"] == ident]
    assert len(bid) == 1, f"bundle id {ident}: {len(bid)} found"
    d = call("POST", "/v1/profiles", {"data": {"type": "profiles", "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
        "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bid[0]["id"]}},
                          "certificates": {"data": [{"type": "certificates", "id": cert}]}}}})["data"]
    a = d["attributes"]
    open(f"signing-out/{ident}.mobileprovision", "wb").write(base64.b64decode(a["profileContent"]))
    print(json.dumps({"id": d["id"], "name": a["name"], "type": a["profileType"], "state": a["profileState"], "expires": a["expirationDate"], "uuid": a["uuid"]}))
