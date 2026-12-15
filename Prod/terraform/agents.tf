locals {
  specialists = ["kycq", "classification", "ownership", "tax", "fincen"]
  agent_name  = replace(local.prefix, "-", "_")
  agent_base_env = {
    AWS_REGION         = var.region
    AWS_DEFAULT_REGION = var.region
    TABLE_NAME         = aws_dynamodb_table.data.name
    DOC_BUCKET         = aws_s3_bucket.docs.id
    MODEL_ID           = var.model_id
    MODEL_TEMPERATURE  = "0"
    GUARDRAIL_ID       = aws_bedrock_guardrail.this.guardrail_id
    GUARDRAIL_VERSION  = aws_bedrock_guardrail_version.this.version
  }
}

resource "aws_bedrock_guardrail" "this" {
  provider                  = aws.notags
  name                      = "${local.prefix}-guardrail"
  blocked_input_messaging   = "This request was blocked by the content policy."
  blocked_outputs_messaging = "This request was blocked by the content policy."

  content_policy_config {
    dynamic "filters_config" {
      for_each = ["HATE", "INSULTS", "SEXUAL", "VIOLENCE", "MISCONDUCT"]
      content {
        type            = filters_config.value
        input_strength  = "HIGH"
        output_strength = "HIGH"
      }
    }
    filters_config {
      type            = "PROMPT_ATTACK"
      input_strength  = "HIGH"
      output_strength = "NONE"
    }
  }
  sensitive_information_policy_config {
    dynamic "pii_entities_config" {
      for_each = ["CREDIT_DEBIT_CARD_NUMBER", "PASSWORD", "AWS_ACCESS_KEY", "AWS_SECRET_KEY"]
      content {
        type   = pii_entities_config.value
        action = "ANONYMIZE"
      }
    }
  }
}

resource "aws_bedrock_guardrail_version" "this" {
  provider      = aws.notags
  guardrail_arn = aws_bedrock_guardrail.this.guardrail_arn
}

resource "aws_bedrockagentcore_agent_runtime" "specialist" {
  for_each           = toset(local.specialists)
  agent_runtime_name = "${local.agent_name}_${each.key}"
  description        = "KYC ${each.key} specialist agent"
  role_arn           = aws_iam_role.this["agentcore"].arn

  agent_runtime_artifact {
    code_configuration {
      entry_point = ["main.py"]
      runtime     = "PYTHON_3_12"
      code {
        s3 {
          bucket     = aws_s3_bucket.code.id
          prefix     = aws_s3_object.agent.key
          version_id = aws_s3_object.agent.version_id
        }
      }
    }
  }

  network_configuration {
    network_mode = "VPC"
    network_mode_config {
      subnets         = local.tier_subnets["ai"]
      security_groups = [aws_security_group.ai.id]
    }
  }

  protocol_configuration {
    server_protocol = "HTTP"
  }

  environment_variables = merge(local.agent_base_env, { AGENT_ROLE = each.key })

  depends_on = [aws_iam_role_policy_attachment.custom["agentcore"], aws_vpc_endpoint.interface, aws_vpc_endpoint.gateway]
}

resource "aws_bedrockagentcore_agent_runtime" "orchestrator" {
  agent_runtime_name = "${local.agent_name}_orchestrator"
  description        = "KYC orchestrator agent"
  role_arn           = aws_iam_role.this["agentcore"].arn

  agent_runtime_artifact {
    code_configuration {
      entry_point = ["main.py"]
      runtime     = "PYTHON_3_12"
      code {
        s3 {
          bucket     = aws_s3_bucket.code.id
          prefix     = aws_s3_object.agent.key
          version_id = aws_s3_object.agent.version_id
        }
      }
    }
  }

  network_configuration {
    network_mode = "VPC"
    network_mode_config {
      subnets         = local.tier_subnets["ai"]
      security_groups = [aws_security_group.ai.id]
    }
  }

  protocol_configuration {
    server_protocol = "HTTP"
  }

  environment_variables = merge(local.agent_base_env, {
    AGENT_ROLE      = "orchestrator"
    SPECIALIST_ARNS = jsonencode({ for k, r in aws_bedrockagentcore_agent_runtime.specialist : k => r.agent_runtime_arn })
  })

  depends_on = [aws_iam_role_policy_attachment.custom["agentcore"], aws_vpc_endpoint.interface, aws_vpc_endpoint.gateway]
}
