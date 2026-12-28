import asc, sys
AID = "6805073599"
v = asc.call("POST", "/appStoreVersions", {"data": {"type": "appStoreVersions",
    "attributes": {"platform": "IOS", "versionString": sys.argv[1], "releaseType": "MANUAL"},
    "relationships": {"app": {"data": {"type": "apps", "id": AID}}}}})["data"]
print(v["id"], v["attributes"]["appStoreState"])
