# Chapter 0: Setup

By the end of this chapter you have:

- Floci (local AWS) and the Floci UI running in Docker Desktop.
- The AWS CLI and Terraform installed, at the course versions.
- A **`floci` profile** with dummy credentials, so nothing you do can reach a real AWS account.
- A passing health check, and the Floci UI open in your browser.

## 0.1 What runs where

```
 Your PowerShell window                    Docker Desktop
 ┌──────────────────────┐                  ┌──────────────────────────────────┐
 │ terraform  aws (CLI) │ ── HTTP :4566 ──▶ │ floci      (emulates AWS APIs)    │
 └──────────────────────┘                  │    ▲                              │
 Your browser                              │    │ reads the same data          │
 ┌──────────────────────┐                  │ floci-ui   (web console)          │
 │ http://localhost:4500│ ── HTTP :4500 ──▶ │                                  │
 └──────────────────────┘                  └──────────────────────────────────┘
```

Terraform and the AWS CLI send normal AWS API calls, but to `http://localhost:4566` instead of `https://<service>.amazonaws.com`. Floci answers like AWS would. The Floci UI reads the same data and shows it in your browser.

## 0.2 Install the tools

Open **PowerShell** (Start menu → "Windows PowerShell").

1. **Docker Desktop.** Install it from docker.com with the default settings (WSL 2 backend, Linux containers). Start it and wait until it says "Engine running". Then check:

   ```powershell
   docker version --format "{{.Server.Version}}"
   ```

   You should see `29.9.2` (or the version in `versions.md`).

2. **Terraform 1.17.2.**

   ```powershell
   winget install --id Hashicorp.Terraform --version 1.17.2 -e
   ```

   Close and reopen PowerShell, then check:

   ```powershell
   terraform version
   ```

   The first line must be `Terraform v1.17.2`. If you see an older version, another copy is earlier on your PATH: remove it.

3. **AWS CLI v2.42.4.**

   ```powershell
   msiexec /i https://awscli.amazonaws.com/AWSCLIV2-2.42.4.msi
   ```

   Close and reopen PowerShell, then check:

   ```powershell
   aws --version
   ```

4. **Allow local scripts** (only if PowerShell later says "running scripts is disabled on this system"):

   ```powershell
   Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
   ```

5. **Check that Terraform can download providers.** `terraform init` downloads the AWS provider from HashiCorp. Some networks (often home or office Wi-Fi with IPv6) cut that connection, and Terraform doesn't retry over IPv4. Test your network now:

   ```powershell
   1..5 | ForEach-Object { curl.exe -6 -s -o NUL --max-time 15 https://registry.terraform.io/.well-known/terraform.json; "try $($_): exit code $LASTEXITCODE" }
   ```

   The problem comes and goes, so this tries five times.

   - Every try shows `exit code 0`: fine, go to 0.3. (Exit code `6` everywhere means your network has no IPv6 at all, which is also fine.)
   - **Any** try shows `exit code 35` (connection reset): your network has the problem. Do step 6.
   - Didn't test, and later `terraform init` fails with `An existing connection was forcibly closed by the remote host`? That's the same problem. Do step 6 then.

6. **Only if step 5 showed the problem:** install the AWS provider over IPv4, once. From the repository root:

   ```powershell
   .\scripts\install-terraform-provider.ps1
   ```

   It downloads the provider (about 170 MB) over IPv4, checks it against HashiCorp's published SHA256 checksum, and puts it in Terraform's local plugin folder (`%APPDATA%\terraform.d\plugins`). From then on, Terraform takes the provider from that folder, and plain `terraform init` works in every lab. Expected last lines:

   ```
     [OK]   SHA256 matches HashiCorp's published checksum
     [OK]   installed AWS provider 6.74.0 in C:\Users\<you>\AppData\Roaming\terraform.d\plugins\...
   ```

   After this, `terraform init` prints two extra things. Both are expected:

   - `Installed hashicorp/aws v6.74.0 (unauthenticated)`: the provider came from your local folder, not straight from the registry. The script already checked its checksum.
   - `Warning: Incomplete lock file information for providers`: the lock file only has the checksum for Windows. It only matters if someone on Linux or a Mac uses the same lock file.

## 0.3 Start Floci and the Floci UI

From the repository root:

```powershell
cd floci
docker compose up -d
cd ..
```

The first start downloads two images (`floci/floci:2.5.0` and `floci/floci-ui:0.8.0`). Check that both containers are up:

```powershell
docker ps --format "table {{.Names}}\t{{.Status}}"
```

You should see `floci` and `floci-ui`, both `Up` (the UI shows `healthy` after a few seconds).

Floci keeps its data in a Docker volume, so your resources survive a restart. To stop everything: `docker compose stop` in the `floci` folder. To start again: `docker compose start`.

## 0.4 Credentials: the `floci` profile

Every AWS tool needs an **access key ID** and a **secret access key**. Floci does not need real ones, and you must **never** use real AWS keys in this course. We store dummy keys in a **named profile** called `floci`:

```powershell
aws configure set aws_access_key_id test --profile floci
aws configure set aws_secret_access_key test --profile floci
aws configure set region us-east-1 --profile floci
aws configure set endpoint_url http://localhost:4566 --profile floci
```

What this did: it wrote two small text files in your user folder.

`C:\Users\<you>\.aws\credentials`

```ini
[floci]
aws_access_key_id = test
aws_secret_access_key = test
```

`C:\Users\<you>\.aws\config`

```ini
[profile floci]
region = us-east-1
endpoint_url = http://localhost:4566
```

- A **profile** is a named set of settings. Tools use the profile you name; with no name they use `[default]`.
- `endpoint_url` sends **every** AWS CLI call made with this profile to Floci. It is a safety net: even a command you forget to point at Floci stays on your laptop.
- If you already have a `[default]` profile for a real AWS account, leave it alone. The course never uses it.

**Floci note:** the access key `test` makes you the "root" of Floci's account `000000000000`. Floci checks IAM policies (the course turns this on), and root is allowed everything, just like on real AWS.

## 0.5 Point a PowerShell window at Floci

From the repository root:

```powershell
. .\floci\env.ps1
```

The leading **dot and space** matter: they run the script *inside* your window, so its settings stay. It sets three environment variables **for this window only**:

| Variable | Value | Meaning |
|---|---|---|
| `AWS_PROFILE` | `floci` | Use the dummy profile |
| `AWS_ENDPOINT_URL` | `http://localhost:4566` | Send AWS calls to Floci |
| `AWS_REGION` | `us-east-1` | Default region |

We never set these permanently, so a new window starts clean. **Run this line in every new PowerShell window you use for the labs.**

## 0.6 Check everything

```powershell
.\scripts\check-floci.ps1
```

Expected:

```
  [OK]   floci container is running
  [OK]   health endpoint: version 2.5.0, ... services
  [OK]   STS identity: account 000000000000
  [OK]   default VPC: vpc-default-us-east-1
All checks passed.
```

Two more commands to see that the AWS CLI really talks to Floci:

```powershell
aws sts get-caller-identity
aws s3 ls
```

The first prints account `000000000000`. The second lists your buckets (nothing on a fresh install).

## 0.7 Open the Floci UI

Open **http://localhost:4500** in your browser.

- The left menu lists services, grouped like the AWS Console: **Storage** (S3), **SQS**, **SNS**, **DynamoDB**, **Parameter Store**, **CloudWatch Logs**, **Networking** (VPCs, subnets, security groups), **Identity** (IAM), and more.
- Click a resource to see its details. Most detail panes have **Plain Text**, **JSON** and **Table** tabs, and many have an **Edit tags** button.
- Use **Refresh** on a page after Terraform changes something.
- **Settings** shows the account (`0000-0000-0000`).

**Floci note:** the UI has no region picker. It shows `us-east-1`. Resources you create in other regions exist (the CLI and Terraform see them) but don't appear in the UI. Chapter 5 shows this.

**Floci note:** Compute shows about 31 resources on a fresh install. These are Floci's built-in machine images (AMIs), not running servers.

## 0.8 Troubleshooting

| You see | Why | Fix |
|---|---|---|
| `error during connect` from `docker` | Docker Desktop is not running | Start Docker Desktop and wait for "Engine running" |
| `check-floci.ps1 cannot be loaded because running scripts is disabled` | PowerShell execution policy | `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` |
| `terraform version` shows an old version | Another Terraform earlier on PATH | Remove the old one; `where.exe terraform` shows all copies |
| `Could not connect to the endpoint URL: "http://localhost:4566/"` | Floci is not running | `cd floci; docker compose up -d` |
| `The config profile (floci) could not be found` | Step 0.4 was skipped | Run the four `aws configure set` lines |

Next: [Chapter 1: Your first Terraform project](01-first-project.md).
