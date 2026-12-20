import asyncio, os, time, math, json, collections, subprocess
from datetime import datetime, timezone
import httpx

url = os.getenv("URL","http://127.0.0.1:8000").rstrip("/")
n = int(os.getenv("USERS","30"))
counts = collections.Counter()
times = []
smoke = os.getenv("SMOKE") == "1"

async def request(client,method,path,**kwargs):
    start = time.monotonic()
    try:
        r = await client.request(method,path,**kwargs)
        r.raise_for_status()
        counts[r.headers.get("x-cache","other")] += 1
        return r.json()
    except (httpx.HTTPError,ValueError):
        counts["errors"] += 1
    finally:
        times.append((time.monotonic()-start)*1000)

async def user(client,i,start):
    await asyncio.sleep(0 if smoke else 180*(i+1)/n)
    while time.monotonic()-start < (40 if smoke else 600-120*i/n):
        row = await request(client,"POST","/flights",json=dict(number="FL132",origin="WAW",destination="FRA"))
        if not row:
            await asyncio.sleep(1)
            continue
        for path in [f"/flights/{row['id']}"]+["/flights","/flights?origin=WAW"]*4:
            await request(client,"GET",path)
        await asyncio.sleep(.25)

async def main():
    async with httpx.AsyncClient(trust_env=False,base_url=url,timeout=8) as client:
        if url.startswith("http://127.0.0.1:"):
            token=(await client.post("/demo-token")).json()["token"]
        else:
            if not url.startswith("https://"):
                raise ValueError("HTTPS required")
            import jwt
            key=subprocess.check_output(["aws","ssm","get-parameter","--name","/flightlab/JWT_KEY","--with-decryption","--query","Parameter.Value","--output","text","--region","eu-central-1"],text=True).strip()
            token=jwt.encode(dict(sub="editor",iss="lab1",aud="flightlab",exp=int(time.time())+900),key,algorithm="HS256")
        client.headers["Authorization"]="Bearer "+token
        start=time.monotonic()
        stamp=datetime.now(timezone.utc).isoformat()
        await asyncio.gather(*(user(client,i,start) for i in range(n)))
        elapsed=time.monotonic()-start
        times.sort()
        total=len(times)
        print(json.dumps(dict(start=stamp,seconds=elapsed,users=n,requests=total,
            errors=counts["errors"],error_rate=counts["errors"]/total,rps=total/elapsed,
            list_sql=counts["MISS"]+counts["OFF"],hits=counts["HIT"],
            hit_rate=counts["HIT"]/max(1,counts["HIT"]+counts["MISS"]),
            **{f"p{p}_ms":times[math.ceil(total*p/100)-1] for p in (50,95,99)}),indent=2))
if __name__=="__main__":
    asyncio.run(main())
