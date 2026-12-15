# KYC Agentic Intelligence (Prod)

Private-VPC KYC case review stack for AWS. Matches the production architecture with one intentional change: **Amazon Cognito** replaces Microsoft Entra ID so a fresh account can deploy without an enterprise IdP.

## Prerequisites

- Terraform `>= 1.5`
- Python 3.12+ (for packaging Lambdas/agents)
- Node.js 20+ and npm on the machine running `terraform apply` (for the Next.js BFF build)
- AWS credentials with permission to create VPC, Lambda, API Gateway, Cognito, Bedrock AgentCore, etc.
- In the target account/region, enable access to the Bedrock model in `var.model_id` (default Claude Sonnet profile)
- SSM Session Manager plugin (for local UI access without VPN)

## Deploy (one apply)

```bash
cd Prod/terraform
cp terraform.tfvars.example terraform.tfvars
# edit admin_email (Cognito sends a temporary password here)

terraform init
terraform apply
```

`terraform apply` runs `scripts/build.py`, which builds:

- `lambda.zip` / `agent.zip` for backend and AgentCore
- `frontend.zip` (Next.js standalone) for the EC2 BFF

## Test path

1. Confirm the Cognito invite email for `admin_email` and set a permanent password.
2. Port-forward to the frontend instance (output `ssm_port_forward`):

```bash
# value is printed by terraform output ssm_port_forward
```

3. Open `http://localhost:8080`, sign in via Cognito Hosted UI.
4. Create a client → case → upload documents → **Analyze documents** → wait for `review_ready`.

## Layout

| Path | Role |
|------|------|
| `terraform/` | VPC, ALB, API Gateway, Lambdas, Cognito, AgentCore, storage |
| `backend/` | API Lambdas + JWT authorizer |
| `agents/` | Orchestrator + five specialists |
| `frontend/` | Next.js App Router BFF + React UI |
| `scripts/build.py` | Package artifacts for S3 |
| `architecture/` | Production reference diagram |

## Notes

- Network is private-only (no NAT/IGW). The browser reaches Cognito on the public Hosted UI; API calls stay inside the VPC via the BFF and `execute-api` VPC endpoint.
- ALB uses a Terraform-generated self-signed certificate for `var.domain` (default `kai.internal`).
- SNS email subscription for the SQS DLQ alarm must be confirmed in the `admin_email` inbox after apply.
