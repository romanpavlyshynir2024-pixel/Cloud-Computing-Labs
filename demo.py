"""Insert one flight through a private ECS task, then read it through ALB."""
import json
import subprocess as sp
from urllib.request import urlopen

def ecs(*args):
    return json.loads(sp.check_output(["aws","ecs",*args,"--region","eu-central-1",
                                       "--output","json","--no-cli-pager"]))

service = ecs("describe-services","--cluster","flightlab","--services","flightlab")["services"][0]
res = ecs("run-task","--cluster","flightlab","--launch-type","FARGATE",
          "--task-definition",service["taskDefinition"],
          "--network-configuration",json.dumps(service["networkConfiguration"]),
          "--overrides",json.dumps({"containerOverrides":[{"name":"api","command":["python","app.py"]}]}))
if res["failures"]:
    raise SystemExit(res["failures"])
arn = res["tasks"][0]["taskArn"]
sp.check_call(["aws","ecs","wait","tasks-stopped","--cluster","flightlab",
               "--tasks",arn,"--region","eu-central-1"])
task = ecs("describe-tasks","--cluster","flightlab","--tasks",arn)["tasks"][0]
if task["containers"][0].get("exitCode") != 0:
    raise SystemExit(task.get("stoppedReason","Check CloudWatch"))
url = sp.check_output(["terraform","-chdir=infra","output","-raw","url"],text=True).strip()
with urlopen(url+"/flights?origin=WAW",timeout=15) as response:
    print(json.load(response)[0])
