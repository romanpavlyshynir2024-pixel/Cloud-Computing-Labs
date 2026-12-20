"""Generate untracked Terraform inputs for a new GitHub repository."""
import json
import subprocess as sp
from pathlib import Path

repo = json.loads(sp.check_output(["gh","api","repos/{owner}/{repo}"]))
email = input("AWS alert email: ").strip()
if "@" not in email:
    raise SystemExit("Invalid email")
values = dict(email=email,repository=repo["full_name"],
              owner_id=str(repo["owner"]["id"]),repo_id=str(repo["id"]))
Path("infra/terraform.tfvars.json").write_text(json.dumps(values,indent=2),encoding="utf8")
print(values["repository"])
