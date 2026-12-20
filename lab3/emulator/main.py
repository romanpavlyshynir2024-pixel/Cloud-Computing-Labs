import asyncio,os,random,time,collections
from datetime import datetime,timezone
import httpx

counts=collections.Counter()
async def send(client,data):
    try:
        r=await client.post("/measurements",json=data)
        counts["sent" if r.status_code==202 else "errors"]+=1
    except httpx.HTTPError:
        counts["errors"]+=1

async def sensor(client,kind,unit,lo,hi,ms,stop):
    interval=int(os.getenv(kind.upper()+"_MS",ms))
    if not 20<=interval<=100:
        raise ValueError(kind)
    pending=set()
    while time.monotonic()<stop:
        if len(pending)<50:
            data=dict(sensor_id=kind+"-01",sensor_type=kind,value=round(random.uniform(lo,hi),2),
                unit=unit,location=dict(lat=49.84,lon=24.03),measured_at=datetime.now(timezone.utc).isoformat())
            task=asyncio.create_task(send(client,data))
            pending.add(task)
            task.add_done_callback(pending.discard)
        else:
            counts["errors"]+=1
        await asyncio.sleep(interval/1000)
    await asyncio.gather(*pending)

async def main():
    seconds=int(os.getenv("SECONDS_RUN","300"))
    if not 1<=seconds<=600:
        raise ValueError("duration")
    async with httpx.AsyncClient(trust_env=False,base_url=os.environ["URL"],headers={"x-api-key":os.environ["KEY"]}) as c:
        stop=time.monotonic()+seconds
        await asyncio.gather(*(sensor(c,*spec,stop) for spec in [
            ("temperature","C",10,35,80),("humidity","%",20,102,90),("light","lx",0,5000,100)]))
    print("sent",counts["sent"],"errors",counts["errors"])
if __name__=="__main__":
    asyncio.run(main())
