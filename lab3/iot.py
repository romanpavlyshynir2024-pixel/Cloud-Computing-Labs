"""Local HTTP integration with PostgreSQL and in-process AWS adapters."""
import json,os,re,uuid
import psycopg
from http.server import HTTPServer,BaseHTTPRequestHandler
from threading import Thread
import asyncio
from functions import api
from emulator import main

events=[]
class Adapter:
    def send_message(self,QueueUrl,MessageBody):
        uid=str(uuid.uuid4())
        events.append(dict(messageId=uid,body=MessageBody))
        return dict(MessageId=uid)
    def execute_statement(self,sql,parameters,**kwargs):
        sql=re.sub(r":([a-z]+)",r"%(\1)s",sql)
        cur=db.execute(sql,{p["name"]:p["value"]["stringValue"] for p in parameters})
        return {"records":[[{"stringValue":r[0]}] for r in cur] if cur.description else []}

def call(body,method="POST"):
    return api.http(dict(headers={"x-api-key":os.environ["KEY"]},body=body,
        requestContext={"http":{"method":method}},pathParameters={"sensor_id":"temperature-01"}),None)

class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        r=call(self.rfile.read(int(self.headers["content-length"])))
        self.send_response(r["statusCode"])
        self.end_headers()
        self.wfile.write(r["body"].encode())
    def log_message(self,*args):
        pass

with psycopg.connect(os.environ["TEST_DSN"]) as db,HTTPServer(("127.0.0.1",0),Handler) as server:
    db.execute("CREATE TEMP TABLE measurements"+api.schema.split("measurements",1)[1])
    api.client=lambda name:Adapter()
    os.environ.update(KEY=uuid.uuid4().hex,URL=f"http://127.0.0.1:{server.server_port}",SECONDS_RUN="15",
                      SECRET="",DB="",QUEUE="",NO_PROXY="127.0.0.1")
    Thread(target=server.serve_forever,daemon=True).start()
    asyncio.run(main.main())
    server.shutdown()
    assert call("{}")["statusCode"]==400
    assert events and not main.counts["errors"]
    batch=events+[events[0],dict(messageId="bad",body="{}")]
    assert api.process({"Records":batch},None)=={"batchItemFailures":[{"itemIdentifier":"bad"}]}
    assert db.execute("SELECT count(*),count(distinct sensor_type) FROM measurements").fetchone()==(len(events),3)
    rows=json.loads(call("","GET")["body"])
    assert rows and rows==sorted(rows,key=lambda x:x["measured_at"],reverse=True)
    print("history",len(rows),"duplicate ignored")
    print(db.execute("SELECT sensor_type,count(*),count(*) filter(where anomaly),min(value),max(value) FROM measurements GROUP BY sensor_type").fetchall())
    db.rollback()
