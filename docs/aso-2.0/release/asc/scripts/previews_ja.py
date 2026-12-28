# jaのプレビュー動画(iPhone・iPad)を入れ替え、ポスターを1.9秒にする
import asc, hashlib, os, subprocess, sys
V = sys.argv[1]
HERE = os.path.dirname(os.path.abspath(__file__))
VIDEO = os.path.join(HERE, "..", "..", "..", "video")
JOBS = {"IPHONE_67": "iphone_v2.mp4", "IPAD_PRO_3GEN_129": "ipad_v2.mp4"}
TIME_CODE = "00:00:01:27"
loc = [l for l in asc.call("GET", f"/appStoreVersions/{V}/appStoreVersionLocalizations")["data"]
       if l["attributes"]["locale"] == "ja"][0]
for ptype, name in JOBS.items():
    sid = asc.call("GET", f"/appStoreVersionLocalizations/{loc['id']}/appPreviewSets"
                          f"?filter[previewType]={ptype}")["data"][0]["id"]
    old = asc.call("GET", f"/appPreviewSets/{sid}/appPreviews")["data"]
    data = open(os.path.join(VIDEO, name), "rb").read()
    p = asc.call("POST", "/appPreviews", {"data": {"type": "appPreviews",
        "attributes": {"fileName": name, "fileSize": len(data), "mimeType": "video/mp4"},
        "relationships": {"appPreviewSet": {"data": {"type": "appPreviewSets", "id": sid}}}}})["data"]
    for op in p["attributes"]["uploadOperations"]:
        cmd = ["curl", "-sS", "-f", "-X", op["method"], "--data-binary", "@-", op["url"]]
        for h in op.get("requestHeaders", []):
            cmd += ["-H", f"{h['name']}: {h['value']}"]
        subprocess.run(cmd, input=data[op["offset"]:op["offset"] + op["length"]], check=True, capture_output=True)
    asc.call("PATCH", f"/appPreviews/{p['id']}", {"data": {"type": "appPreviews", "id": p["id"],
        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
    # 作るときに渡したポスターの時刻は無視されたので、上げたあとに入れる
    asc.call("PATCH", f"/appPreviews/{p['id']}", {"data": {"type": "appPreviews", "id": p["id"],
        "attributes": {"previewFrameTimeCode": TIME_CODE}}})
    for o in old:
        asc.call("DELETE", f"/appPreviews/{o['id']}")
    print(ptype, p["id"])
