"""Run against a disposable PostgreSQL database only."""
import os
os.environ["LOCAL_DEMO"] = "1"
from fastapi.testclient import TestClient
from app import app

data = dict(number="FL132", origin="WAW", destination="FRA")
with TestClient(app) as c:
    assert c.get("/health").json()["status"] == "ok"
    assert c.get("/docs").status_code == 200
    assert "/flights" in c.get("/openapi.json").json()["paths"]
    assert c.post("/flights", json=data).status_code == 401
    assert c.post("/flights", json=data, headers={"Authorization":"Bearer bad"}).status_code == 401
    auth = {"Authorization":"Bearer " + c.post("/demo-token").json()["token"]}
    assert c.post("/flights", json=dict(data, origin="FRA"), headers=auth).status_code == 422
    r = c.post("/flights", json=data, headers=auth)
    assert r.status_code == 201
    path = "/flights/" + str(r.json()["id"])
with TestClient(app) as c:
    assert r.json() in c.get("/flights?origin=waw").json()
    assert c.delete(path).status_code == 401
    assert c.delete(path, headers=auth).status_code == 204
    assert c.delete(path, headers=auth).status_code == 404
print("11 checks passed")
