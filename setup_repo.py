"""Run from the project root after apply, before pushing main."""
import subprocess as sp
from pathlib import Path
import re

def output(name):
    return sp.check_output(["terraform","-chdir=infra","output","-raw",name],text=True).strip()

url = output("url")
file = Path("README.md")
file.write_text(re.sub(r"^Публічна адреса.*",f"Публічна адреса — [{url}]({url}) · [Swagger]({url}/docs)",
                       file.read_text(encoding="utf8"), flags=re.M),encoding="utf8")
for name, value in (("PUBLIC_URL",url),("AWS_ROLE_ARN",output("role_arn"))):
    sp.check_call(["gh","variable","set",name,"--repo",output("repository"),"--body",value])
print(url)
