import json, os, math, secrets
from datetime import datetime, timezone
import re

types = {"temperature":("C",-50,60),"humidity":("%",0,100),"light":("lx",0,150000)}
schema = """CREATE TABLE IF NOT EXISTS measurements(
 sensor_id text, measured_at timestamptz, sensor_type text, value double precision,
 unit text, lat double precision, lon double precision, anomaly boolean,
 PRIMARY KEY(sensor_id,measured_at))"""
ready = False

def client(name):
    import boto3
    return boto3.client(name)

def timestamp(s):
    d=datetime.fromisoformat(s)
    if d.utcoffset() != timezone.utc.utcoffset(None):
        raise ValueError("UTC required")
    return d.isoformat()

def validate(m):
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,64}",m["sensor_id"]):
        raise ValueError("sensor_id")
    if m["unit"] != types[m["sensor_type"]][0]:
        raise ValueError("unit")
    for v,bound in [(m["value"],1e12),(m["location"]["lat"],90),(m["location"]["lon"],180)]:
        if type(v) not in (float,int) or not -bound<=v<=bound:
            raise ValueError("number or coordinates")
    timestamp(m["measured_at"])

def sql(statement,**values):
    global ready
    if not ready:
        ready=True
        try:
            sql(schema)
        except Exception:
            ready=False
            raise
    return client("rds-data").execute_statement(resourceArn=os.environ["DB"],
        secretArn=os.environ["SECRET"],database="iot",sql=statement,
        parameters=[dict(name=k,value={"stringValue":str(v)}) for k,v in values.items()])

def store(m):
    validate(m)
    _,low,high=types[m["sensor_type"]]
    sql("""INSERT INTO measurements VALUES (:id,CAST(:t AS timestamptz),:kind,
        CAST(:v AS double precision),:u,CAST(:lat AS double precision),
        CAST(:lon AS double precision),CAST(:a AS boolean)) ON CONFLICT DO NOTHING""",
        id=m["sensor_id"],t=m["measured_at"],kind=m["sensor_type"],v=m["value"],
        u=m["unit"],lat=m["location"]["lat"],lon=m["location"]["lon"],
        a=not low<=m["value"]<=high)

def process(event,context):
    failures=[]
    for r in event["Records"]:
        try:
            store(json.loads(r["body"]))
        except Exception as exc:
            print(r["messageId"],type(exc).__name__)
            failures.append({"itemIdentifier":r["messageId"]})
    print("batch",len(event["Records"]),"errors",len(failures))
    return {"batchItemFailures":failures}

def reply(status,data):
    return {"statusCode":status,"body":json.dumps(data),"headers":{"content-type":"application/json"}}

def http(event,context):
    if not secrets.compare_digest(event["headers"].get("x-api-key","").encode(),os.environ["KEY"].encode()):
        return reply(403,{"error":"API key"})
    try:
        if event["requestContext"]["http"]["method"]=="POST":
            m=json.loads(event["body"])
            validate(m)
            r=client("sqs").send_message(QueueUrl=os.environ["QUEUE"],MessageBody=json.dumps(m))
            return reply(202,{"message_id":r["MessageId"]})
        q=event.get("queryStringParameters") or {}
        start=timestamp(q.get("from","1970-01-01T00:00:00Z"))
        end=timestamp(q.get("to","9999-12-31T23:59:59Z"))
        limit=int(q.get("limit",50))
        if not 1<=limit<=500 or datetime.fromisoformat(start)>datetime.fromisoformat(end):
            raise ValueError("range or limit")
        rows=sql("""SELECT CAST(row_to_json(x) AS text) FROM (
          SELECT sensor_id,measured_at,sensor_type,value,unit,
          json_build_object('lat',lat,'lon',lon) AS location,anomaly FROM measurements
          WHERE sensor_id=:id AND measured_at BETWEEN CAST(:lo AS timestamptz)
          AND CAST(:hi AS timestamptz) ORDER BY measured_at DESC LIMIT CAST(:n AS integer)) x""",
          id=event["pathParameters"]["sensor_id"],lo=start,hi=end,n=limit)
        return reply(200,[json.loads(r[0]["stringValue"]) for r in rows["records"]])
    except (ValueError,KeyError,TypeError) as e:
        return reply(400,{"error":str(e)})
