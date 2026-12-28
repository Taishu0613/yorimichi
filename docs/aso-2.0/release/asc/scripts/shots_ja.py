# jaの1つの画面サイズのスクショを、指定の順に入れ替える(en-USは触らない)
import asc, sys
from screenshots import upload, wait_complete
V, dtype, files = sys.argv[1], sys.argv[2], sys.argv[3:]
loc = [l for l in asc.call("GET", f"/appStoreVersions/{V}/appStoreVersionLocalizations")["data"]
       if l["attributes"]["locale"] == "ja"][0]
sets = asc.call("GET", f"/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets"
                       f"?filter[screenshotDisplayType]={dtype}")["data"]
sid = sets[0]["id"] if sets else asc.call("POST", "/appScreenshotSets", {"data": {
    "type": "appScreenshotSets", "attributes": {"screenshotDisplayType": dtype},
    "relationships": {"appStoreVersionLocalization": {"data": {
        "type": "appStoreVersionLocalizations", "id": loc["id"]}}}}})["data"]["id"]
for s in asc.call("GET", f"/appScreenshotSets/{sid}/appScreenshots?limit=50")["data"]:
    asc.call("DELETE", f"/appScreenshots/{s['id']}")
ids = [upload(sid, f) for f in files]
for i, st in wait_complete(ids).items():
    print(i, st["state"])
asc.call("PATCH", f"/appScreenshotSets/{sid}/relationships/appScreenshots",
         {"data": [{"type": "appScreenshots", "id": i} for i in ids]})
