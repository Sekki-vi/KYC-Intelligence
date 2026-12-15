locals {
  tiers = ["alb", "app", "service", "data", "ai"]
  subnets = merge([
    for ti, tier in local.tiers : {
      for ai, az in var.az_ids : "${tier}-${ai}" => { tier = tier, az = az, cidr = cidrsubnet(var.vpc_cidr, 8, ti * 10 + ai) }
    }
  ]...)
  tier_subnets = { for tier in local.tiers : tier => [for k, s in aws_subnet.this : s.id if local.subnets[k].tier == tier] }
  # Omit kms (no CMK). Keep ecr.* for AgentCore runtime image pulls.
  interface_endpoints = [
    "execute-api", "secretsmanager", "ssm", "ssmmessages", "ec2messages", "sqs", "logs",
    "ecr.api", "ecr.dkr", "bedrock-runtime", "bedrock-agentcore"
  ]
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = local.prefix }
}

resource "aws_subnet" "this" {
  for_each             = local.subnets
  vpc_id               = aws_vpc.this.id
  cidr_block           = each.value.cidr
  availability_zone_id = each.value.az
  tags                 = { Name = "${local.prefix}-${each.key}", Tier = each.value.tier }
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${local.prefix}-private" }
}

resource "aws_route_table_association" "private" {
  for_each       = aws_subnet.this
  subnet_id      = each.value.id
  route_table_id = aws_route_table.private.id
}

resource "aws_vpc_endpoint" "gateway" {
  for_each          = toset(["s3", "dynamodb"])
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${var.region}.${each.key}"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.private.id]
  tags              = { Name = "${local.prefix}-${each.key}" }
}

resource "aws_security_group" "endpoints" {
  name_prefix = "${local.prefix}-endpoints-"
  vpc_id      = aws_vpc.this.id
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_endpoint" "interface" {
  for_each            = toset(local.interface_endpoints)
  vpc_id              = aws_vpc.this.id
  service_name        = "com.amazonaws.${var.region}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = local.tier_subnets["service"]
  security_group_ids  = [aws_security_group.endpoints.id]
  private_dns_enabled = true
  tags                = { Name = "${local.prefix}-${each.key}" }
}

resource "aws_security_group" "alb" {
  name_prefix = "${local.prefix}-alb-"
  vpc_id      = aws_vpc.this.id
  ingress {
    description = "HTTPS from private networks"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"]
  }
  egress {
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group" "app" {
  name_prefix = "${local.prefix}-app-"
  vpc_id      = aws_vpc.this.id
  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }
  egress {
    from_port       = 443
    to_port         = 443
    protocol        = "tcp"
    cidr_blocks     = [var.vpc_cidr]
    prefix_list_ids = [aws_vpc_endpoint.gateway["s3"].prefix_list_id]
  }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group" "service" {
  name_prefix = "${local.prefix}-service-"
  vpc_id      = aws_vpc.this.id
  egress {
    description = "HTTPS to VPC interface endpoints and gateway endpoints"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
    prefix_list_ids = [
      aws_vpc_endpoint.gateway["s3"].prefix_list_id,
      aws_vpc_endpoint.gateway["dynamodb"].prefix_list_id
    ]
  }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group" "data" {
  name_prefix = "${local.prefix}-data-"
  vpc_id      = aws_vpc.this.id
  egress {
    description = "HTTPS to VPC interface endpoints and gateway endpoints"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
    prefix_list_ids = [
      aws_vpc_endpoint.gateway["s3"].prefix_list_id,
      aws_vpc_endpoint.gateway["dynamodb"].prefix_list_id
    ]
  }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group" "ai" {
  name_prefix = "${local.prefix}-ai-"
  vpc_id      = aws_vpc.this.id
  egress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
    prefix_list_ids = [
      aws_vpc_endpoint.gateway["s3"].prefix_list_id,
      aws_vpc_endpoint.gateway["dynamodb"].prefix_list_id
    ]
  }
  lifecycle {
    create_before_destroy = true
  }
}
