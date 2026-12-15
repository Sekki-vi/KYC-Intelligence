terraform {
  required_version = ">= 1.5"
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 6.0" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
    tls    = { source = "hashicorp/tls", version = "~> 4.0" }
    http   = { source = "hashicorp/http", version = "~> 3.4" }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Application = var.name
      Environment = var.environment
      ManagedBy   = "Terraform"
    }
  }
}

# Bedrock Guardrails reject bedrock:TagResource in many lab accounts; create them without default_tags.
provider "aws" {
  alias  = "notags"
  region = var.region
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "name" {
  type    = string
  default = "kyc"
}

variable "environment" {
  type    = string
  default = "prod"
}

variable "admin_email" {
  description = "Email of the first user; Cognito emails a temporary password here"
  type        = string
}

variable "domain" {
  description = "Private DNS name of the internal load balancer"
  type        = string
  default     = "kai.internal"
}

variable "vpc_cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "az_ids" {
  description = "Two availability zone ids supported by AgentCore in the region."
  type        = list(string)
  default     = ["use1-az1", "use1-az2"]
}

variable "model_id" {
  description = "Bedrock model or inference profile id used by the agents."
  type        = string
  default     = "us.anthropic.claude-sonnet-4-5-20250929-v1:0"
}

variable "instance_type" {
  type    = string
  default = "t3.small"
}

variable "frontend_instances" {
  type    = number
  default = 1
}

variable "python" {
  description = "Python executable used to package the Lambda and agent code."
  type        = string
  default     = "python"
}

resource "random_id" "suffix" {
  byte_length = 3
}

data "aws_caller_identity" "current" {}

locals {
  # Lowercase required for Cognito domain and S3 bucket names.
  prefix     = lower("${var.name}-${var.environment}")
  unique     = lower("${local.prefix}-${random_id.suffix.hex}")
  account_id = data.aws_caller_identity.current.account_id
  stage      = "prod"
}

# Customer-managed KMS keys are omitted: lab IAM often denies kms:ScheduleKeyDeletion.
# Resources use AWS-managed encryption (AES256 / service defaults) instead.