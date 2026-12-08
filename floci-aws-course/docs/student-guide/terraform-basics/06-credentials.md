# Chapter 6: Passing credentials to the provider

Lab folders: `labs/terraform-basics/06-credentials/a-env-credentials`, `b-setup-role`, `c-assume-role`

## About this lab

**Purpose:** learn how Terraform **proves who you are** to AWS, and how to do that safely. Leaked AWS keys are one of the most common causes of real security incidents and surprise bills. Running against the wrong account (production instead of test) is another. You learn where the provider looks for credentials, in which order, how to lock Terraform to one account, and how to work through a **role** with only the permissions a job needs (**least privilege**).

**AWS services and terms in this lab**

| Service / term | Stands for | What it is | Why it's in this lab |
|---|---|---|---|
| **Access key** | | A pair: an **access key ID** (public part) and a **secret access key** (password part). Every AWS API call is signed with them. | You pass dummy keys (`test`/`test`) in different ways and watch which one wins. |
| **Profile** | | A named set of credentials and settings in `C:\Users\<you>\.aws\credentials` and `config`. | The `floci` profile from chapter 0, selected by the provider or by `AWS_PROFILE`. |
| **STS** | **Security Token Service** | Tells you who you are (`GetCallerIdentity`) and hands out **temporary credentials** when you assume a role (`AssumeRole`). | Lab 06a reads your identity. Lab 06c uses `AssumeRole`. |
| **IAM** role + policies | **Identity and Access Management** | A **role** is an identity you can temporarily become. Its **trust policy** says *who* may assume it. Its **permission policy** says *what* it may do. | 06b creates a read-only role. 06c works as that role and is refused a write. |
| **SSM Parameter Store** | **Systems Manager** | (See chapter 2.) | The thing being read (allowed) and written (refused), and where 06a records who applied. |
| **Account ID** | | The 12-digit number of an AWS account. Floci's is `000000000000`. | `allowed_account_ids` refuses to run if the credentials belong to another account. |

**What you build:** 06a creates one parameter recording who ran Terraform. 06b creates an IAM role with a read-only policy and a parameter to read. 06c creates nothing: it only reads, and the write you try is refused.

**What you'll be able to do by the end:**

- List the ways to give the provider credentials, and say which to use and which never to use.
- Prove the order in which the provider picks credentials.
- Protect yourself from the wrong account with `allowed_account_ids`.
- Assume a role from Terraform, and see least privilege allow a read and deny a write.

## 6.1 Where the AWS provider finds credentials

The provider needs an access key ID and a secret access key (and, for temporary credentials, a session token). It looks in this order and uses the **first** one it finds:

| Order | Source | Example |
|---|---|---|
| 1 | **Arguments in the provider block** | `profile = "floci"`, `assume_role { ... }` (or `access_key`/`secret_key`: never do this) |
| 2 | **Key environment variables** | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` |
| 3 | **Profile environment variable** | `AWS_PROFILE=floci` |
| 4 | **Shared files**, profile `[default]` | `C:\Users\<you>\.aws\credentials` and `config` |
| 5 | Container or instance role | ECS task role, EC2 instance profile (on a laptop: none) |

You will **prove this order** below, by experiment.

## 6.2 The ways to pass credentials, and which to use

| Way | Use it? |
|---|---|
| `profile = "floci"` in the provider block | Yes, in this course: all labs do this. Clear and safe, because the profile only holds dummy keys. |
| `AWS_PROFILE` environment variable (what `floci\env.ps1` sets) | Yes. The code then doesn't name a profile, so it works for anyone. Common in teams. |
| `AWS_ACCESS_KEY_ID` + `AWS_SECRET_ACCESS_KEY` environment variables | OK for automation (CI pipelines inject them). Never type real keys into a shared screen. |
| `access_key = "..."` / `secret_key = "..."` in a `.tf` file | **Never.** The keys end up in Git, in screenshots and in chat logs, and bots scan GitHub for leaked keys within minutes. |
| `assume_role { role_arn = ... }` in the provider block | Yes. Start from one identity and work as a role with fewer permissions (6.5). |
| On real AWS: IAM Identity Center (SSO) / short-lived keys | Best for people. Covered when you move to a real account. |

## 6.3 Lab 06a: prove the order

`a-env-credentials/main.tf` has a provider block with **no** profile and **no** keys, so the environment decides:

```hcl
provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = ["000000000000"]
  ...
  # NEVER do this:
  #   access_key = "AKIA...."
  #   secret_key = "...."
}

data "aws_caller_identity" "me" {}

resource "aws_ssm_parameter" "who_applied" {
  name  = "/tf-lab06/who-applied"
  type  = "String"
  value = data.aws_caller_identity.me.arn
}
```

**Floci note:** to let you play with "another account", Floci treats a 12-digit access key as that account's ID. The key `111111111111` acts as a caller in account `111111111111`. Real AWS keys look like `AKIA...` and never work this way.

Work in **one** PowerShell window, in this order.

**A. `AWS_PROFILE` (from env.ps1)**

```powershell
. .\floci\env.ps1                                       # from the repo root
cd labs\terraform-basics\06-credentials\a-env-credentials
terraform init
terraform apply
```

```
account_id = "000000000000"
caller_arn = "arn:aws:iam::000000000000:root"
```

**UI:** Parameter Store → `/tf-lab06/who-applied` exists. Its value is that ARN (`aws ssm get-parameter --name /tf-lab06/who-applied`).

**B. Key environment variables instead of a profile**

```powershell
Remove-Item Env:AWS_PROFILE
$env:AWS_ACCESS_KEY_ID = "test"
$env:AWS_SECRET_ACCESS_KEY = "test"
terraform plan
```

`No changes`: the same account, found through the keys this time.

**C. Wrong account: the safety lock**

```powershell
$env:AWS_ACCESS_KEY_ID = "111111111111"
terraform plan
```

```
Error: AWS account ID not allowed: 111111111111
```

`allowed_account_ids` stopped Terraform before it touched anything. On real AWS this is what saves you when your window still holds your company's production keys.

**D. Keys beat `AWS_PROFILE`**

```powershell
$env:AWS_PROFILE = "floci"        # the key variables are still set
terraform plan
```

Still `AWS account ID not allowed: 111111111111`. The key variables (order 2) win over `AWS_PROFILE` (order 3).

**E. The provider block beats everything**

Lab 01's provider block says `profile = "floci"`. With the wrong keys still set:

```powershell
cd ..\..\01-first-project
terraform init
terraform plan
```

No account error: the plan works (it shows lab 01's bucket to create, or `No changes` if it still exists). The `profile` argument (order 1) beat the key variables. Don't apply it.

**Reset the window:**

```powershell
Remove-Item Env:AWS_ACCESS_KEY_ID, Env:AWS_SECRET_ACCESS_KEY
cd ..\..\..
. .\floci\env.ps1
```

**What if nothing is set?** The provider falls back to the `[default]` profile in your shared files (order 4). If that has no keys either, you get `Error: No valid credential sources found`. **Don't try this in class:** if your `[default]` profile holds real AWS keys, Terraform would use them. That's the reason the course always uses `floci\env.ps1` and `allowed_account_ids`.

Clean up 06a:

```powershell
cd labs\terraform-basics\06-credentials\a-env-credentials
terraform destroy
```

## 6.4 Where the credentials end up

- The provider never writes your keys into the state file.
- `terraform plan` and `apply` never print them.
- They **do** sit in plain text in `C:\Users\<you>\.aws\credentials`. With real keys, protect that file, and prefer short-lived credentials.

## 6.5 Advanced: assume a role (06b and 06c)

Real teams rarely use powerful keys directly. They start from a basic identity and **assume a role** that has only the permissions a job needs. AWS STS hands out temporary credentials for the role.

**06b** (as root, with `profile = "floci"`) creates:

- An IAM role `tf-lab06-reader`. Its **trust policy** says who may assume it: principals in this account.
- An inline policy on the role allowing only `ssm:GetParameter` and `ssm:GetParameters` on `parameter/tf-lab06/*`.
- A parameter `/tf-lab06/release-plan` = `v2 ships on Friday`.

```powershell
cd ..\b-setup-role
terraform init
terraform apply
```

```
reader_role_arn = "arn:aws:iam::000000000000:role/tf-lab06-reader"
```

**UI:** Identity → `tf-lab06-reader` → **JSON** tab: `assumeRolePolicyDocument` is the trust policy.

The UI doesn't show a role's inline policies. Read it with the CLI:

```powershell
aws iam get-role-policy --role-name tf-lab06-reader --policy-name read-tf-lab06-parameters
```

**06c** uses the same profile, but the provider assumes the role:

```hcl
provider "aws" {
  profile = "floci"          # the starting identity
  ...
  assume_role {
    role_arn     = var.role_arn   # arn:aws:iam::000000000000:role/tf-lab06-reader
    session_name = "terraform-lab06"
  }
}
```

```powershell
cd ..\c-assume-role
terraform init
terraform apply
```

```
caller_arn = "arn:aws:sts::000000000000:assumed-role/tf-lab06-reader/terraform-lab06"
release_plan = "v2 ships on Friday"
```

Every API call now runs as the role. Reading the parameter is allowed. Now try to **write** with the read-only role:

```powershell
terraform apply -var try_to_write=true
```

```
Error: creating SSM Parameter (/tf-lab06/written-by-reader): ... AccessDeniedException:
User is not authorized to perform: ssm:PutParameter
```

The role's policy only allows reads, so AWS (here Floci) refused. This is **least privilege** in action.

**Floci note:** Floci checks IAM policies only because the course turns it on (`FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED` in `floci\compose.yaml`). By default, Floci allows everything.

Clean up, in reverse order:

```powershell
terraform destroy                     # in c-assume-role (nothing was created)
cd ..\b-setup-role
terraform destroy
```

Next: [Chapter 7: Locals and outputs](07-locals-outputs.md).
