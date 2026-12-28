import asc, os, sys
V = sys.argv[1]
HERE = os.path.dirname(os.path.abspath(__file__))
read = lambda name: open(os.path.join(HERE, "..", name)).read().strip()
prefix = {"ja": "ja", "en-US": "en"}
for l in asc.call("GET", f"/appStoreVersions/{V}/appStoreVersionLocalizations")["data"]:
    p = prefix[l["attributes"]["locale"]]
    attrs = {k: read(f"{p}_{k}.txt") for k in ("description", "promotionalText", "whatsNew")}
    asc.call("PATCH", f"/appStoreVersionLocalizations/{l['id']}", {"data": {
        "type": "appStoreVersionLocalizations", "id": l["id"], "attributes": attrs}})
    print(l["attributes"]["locale"], "ok")
rd = asc.call("GET", f"/appStoreVersions/{V}/appStoreReviewDetail")["data"]
current = rd["attributes"].get("notes") or ""
notes = read("review_notes.txt") + ("\n\n" + current if current.strip() else "")
asc.call("PATCH", f"/appStoreReviewDetails/{rd['id']}", {"data": {"type": "appStoreReviewDetails",
    "id": rd["id"], "attributes": {"notes": notes}}})
print("review notes ok")
