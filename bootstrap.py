"""First deployment from Terraform. AWS CLI and Docker use the local identity."""
import subprocess as sp
import sys

repo, tag = sys.argv[1:]
password = sp.check_output(["aws","ecr","get-login-password","--region","eu-central-1"])
sp.run(["docker","login","--username","AWS","--password-stdin",repo.split("/")[0]],
       input=password,check=True)
sp.check_call(["docker","build","--platform","linux/amd64","-t",repo+":"+tag,"."])
sp.check_call(["docker","push",repo+":"+tag])
