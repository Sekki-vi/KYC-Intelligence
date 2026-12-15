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

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "name" {
  type    = string
  default = "KYC"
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
  default     = ["us-east-1-az1", "us-east-1-az2"]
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

variable "log_retention_days" {
  type    = number
  default = 30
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
  prefix       = "${var.name}-${var.environment}"
  unique       = "${local.prefix}-${random_id.suffix.hex}"
  param_prefix = "/${var.name}/${var.environment}"
  account_id   = data.aws_caller_identity.current.account_id
  stage        = "prod"
}

resource "aws_kms_key" "data" {
  description             = "${local.prefix} data encryption"
  enable_key_rotation     = true
  deletion_window_in_days = 7
}

resource "aws_kms_alias" "data" {
  name          = "alias/${local.prefix}"
  target_key_id = aws_kms_key.data.id
}