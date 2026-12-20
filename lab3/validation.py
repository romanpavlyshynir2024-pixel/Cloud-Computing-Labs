import json, os, secrets
from functions import api
os.environ.update(KEY=secrets.token_hex(20),QUEUE="local")
class Queue:
    def send_message(self, **kwargs):
        return {"MessageId":"local"}
api.client=lambda name:Queue()
valid=dict(sensor_id="humidity-01",sensor_type="humidity",unit="%",value=50,
           location=dict(lat=49,lon=24),measured_at="2026-12-16T12:00:00Z")
for case,changes,expected in [
    ("normal",{},202),("wrong key",{},403),("unknown type",dict(sensor_type="noise"),400),
    ("wrong unit",dict(unit="C"),400),("latitude",dict(location=dict(lat=91,lon=0)),400),
    ("no timezone",dict(measured_at="2026-12-16T12:00:00"),400),
    ("boolean",dict(value=True),400),("anomaly",dict(value=102),202)]:
    event=dict(headers={"x-api-key":"bad" if case=="wrong key" else os.environ["KEY"]},
               requestContext={"http":{"method":"POST"}},body=json.dumps(valid|changes))
    status=api.http(event,None)["statusCode"]
    print(case,status)
    assert status==expected
