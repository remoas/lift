#!/usr/bin/env python3
"""Apple-hosted background asset packs in App Store Connect (CI only; the API key comes from the
workflow's secrets and is never printed). Prints IDs, states and HTTP errors, nothing else.

  asc_packs.py info   <app_id>                       apps, builds, beta groups, packs and their versions
  asc_packs.py upload <app_id> <pack_id> <file.aar> [timeout_min]
                                                     create the pack record (if new), a new version,
                                                     upload the archive, commit, wait for processing
"""
import json, os, sys, time, urllib.request, urllib.parse, urllib.error
import jwt  # pyjwt

KEY = open(os.environ["ASC_KEY_PATH"]).read()

def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
                      KEY, algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})

def call(method, path, body=None, ok_404=False):
    url = path if path.startswith("http") else "https://api.appstoreconnect.apple.com" + path
    req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        detail = e.read().decode()[:1500]
        if ok_404 and e.code == 404: return None
        print(f"HTTP {e.code} {method} {path}\n{detail}", flush=True)
        raise

def show(label, obj):
    print(f"{label}: {json.dumps(obj, indent=1)[:3000]}", flush=True)

def info(app_id):
    app = call("GET", f"/v1/apps/{app_id}?fields[apps]=name,bundleId")
    show("app", app["data"]["attributes"])
    builds = call("GET", f"/v1/builds?filter[app]={app_id}&sort=-uploadedDate&limit=8&fields[builds]=version,processingState,uploadedDate,expired")
    print("builds (newest first):", [(b["attributes"]["version"], b["attributes"]["processingState"], b["attributes"]["uploadedDate"]) for b in builds["data"]])
    groups = call("GET", f"/v1/apps/{app_id}/betaGroups?fields[betaGroups]=name,isInternalGroup,hasAccessToAllBuilds")
    print("beta groups:", [(g["id"], g["attributes"]["name"], g["attributes"].get("isInternalGroup")) for g in groups["data"]])
    packs = call("GET", f"/v1/apps/{app_id}/backgroundAssets", ok_404=True)
    if packs is None:
        print("backgroundAssets endpoint: 404 for this app"); return
    print("packs:", [(p["id"], p["attributes"].get("assetPackIdentifier")) for p in packs["data"]])
    for p in packs["data"]:
        vs = call("GET", f"/v1/backgroundAssets/{p['id']}/versions", ok_404=True)
        for v in (vs or {}).get("data", []):
            print("  version", p["attributes"].get("assetPackIdentifier"), v["id"], json.dumps(v["attributes"]))

def find_pack(app_id, pack_id):
    packs = call("GET", f"/v1/apps/{app_id}/backgroundAssets?limit=200")
    return next((p for p in packs["data"] if p["attributes"].get("assetPackIdentifier") == pack_id), None)

def upload(app_id, pack_id, path, timeout_min=40):
    size = os.path.getsize(path)
    pack = find_pack(app_id, pack_id)
    if pack:
        print(f"pack {pack_id} exists: {pack['id']}")
    else:
        pack = call("POST", "/v1/backgroundAssets", {"data": {"type": "backgroundAssets",
                    "attributes": {"assetPackIdentifier": pack_id},
                    "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})["data"]
        print(f"created pack {pack_id}: {pack['id']}")
    ver = call("POST", "/v1/backgroundAssetVersions", {"data": {"type": "backgroundAssetVersions",
               "relationships": {"backgroundAsset": {"data": {"type": "backgroundAssets", "id": pack["id"]}}}}})["data"]
    print(f"created version for {pack_id}: {ver['id']} {json.dumps(ver.get('attributes', {}))}")
    res = call("POST", "/v1/backgroundAssetUploadFiles", {"data": {"type": "backgroundAssetUploadFiles",
               "attributes": {"assetType": "ASSET", "fileName": os.path.basename(path), "fileSize": size},
               "relationships": {"backgroundAssetVersion": {"data": {"type": "backgroundAssetVersions", "id": ver["id"]}}}}})["data"]
    ops = res["attributes"].get("uploadOperations") or []
    print(f"upload file {res['id']}: {len(ops)} operation(s), {size} bytes")
    with open(path, "rb") as f:
        for i, op in enumerate(ops):
            f.seek(op["offset"]); chunk = f.read(op["length"])
            headers = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
            req = urllib.request.Request(op["url"], method=op["method"], data=chunk, headers=headers)
            with urllib.request.urlopen(req) as r:
                print(f"  part {i + 1}/{len(ops)}: HTTP {r.status}", flush=True)
    call("PATCH", f"/v1/backgroundAssetUploadFiles/{res['id']}", {"data": {"type": "backgroundAssetUploadFiles",
         "id": res["id"], "attributes": {"uploaded": True}}})
    print("committed; waiting for processing", flush=True)
    deadline = time.time() + 60 * timeout_min
    last = None
    while time.time() < deadline:
        v = call("GET", f"/v1/backgroundAssetVersions/{ver['id']}")["data"]
        ibr = call("GET", f"/v1/backgroundAssetVersions/{ver['id']}/internalBetaRelease", ok_404=True)
        state = (json.dumps(v["attributes"]), json.dumps((ibr or {}).get("data", {}).get("attributes")) if ibr else None)
        if state != last:
            print(f"{pack_id} v{v['attributes'].get('version')}: {state[0]} internalBetaRelease={state[1]}", flush=True); last = state
        ibr_state = ((ibr or {}).get("data") or {}).get("attributes", {}).get("state")
        if ibr_state:
            print(f"RESULT {pack_id} version {ver['id']} internal beta state: {ibr_state}")
            if ibr_state in ("READY_FOR_TESTING", "READY_FOR_INTERNAL_TESTING"): return
            if "FAIL" in ibr_state or "REJECT" in ibr_state: sys.exit(f"{pack_id} processing failed: {ibr_state}")
        time.sleep(30)
    sys.exit(f"{pack_id}: not ready within {timeout_min} min")

if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "info": info(sys.argv[2])
    elif cmd == "upload": upload(sys.argv[2], sys.argv[3], sys.argv[4], float(sys.argv[5]) if len(sys.argv) > 5 else 40)
    else: sys.exit(__doc__)
