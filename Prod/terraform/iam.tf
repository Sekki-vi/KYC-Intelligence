locals {
  kms_actions = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
  runtime_arn = "arn:aws:bedrock-agentcore:${var.region}:${local.account_id}:runtime/*"
  table_arns  = [aws_dynamodb_table.data.arn, "${aws_dynamodb_table.data.arn}/index/*"]
  roles = {
    authorizer   = "lambda.amazonaws.com"
    db_envoy     = "lambda.amazonaws.com"
    api_read     = "lambda.amazonaws.com"
    api_mutation = "lambda.amazonaws.com"
    api_upload   = "lambda.amazonaws.com"
    consumer     = "lambda.amazonaws.com"
    agentcore    = "bedrock-agentcore.amazonaws.com"
    ec2          = "ec2.amazonaws.com"
    apigw_logs   = "apigateway.amazonaws.com"
  }
  lambda_roles = ["authorizer", "db_envoy", "api_read", "api_mutation", "api_upload", "consumer"]
}

resource "aws_iam_role" "this" {
  for_each = local.roles
  name     = "${local.prefix}-${each.key}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = each.value }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "vpc_access" {
  for_each   = toset(local.lambda_roles)
  role       = aws_iam_role.this[each.key].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.this["ec2"].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "xray" {
  for_each   = toset(local.lambda_roles)
  role       = aws_iam_role.this[each.key].name
  policy_arn = "arn:aws:iam::aws:policy/AWSXRayDaemonWriteAccess"
}

resource "aws_iam_role_policy" "authorizer" {
  role = aws_iam_role.this["authorizer"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ssm:GetParameters"]
        Resource = "arn:aws:ssm:${var.region}:${local.account_id}:parameter${local.param_prefix}/oidc/*"
      },
      { Effect = "Allow", Action = ["kms:Decrypt"], Resource = aws_kms_key.data.arn },
    ]
  })
}

resource "aws_iam_role_policy" "db_envoy" {
  role = aws_iam_role.this["db_envoy"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:DeleteItem", "dynamodb:Query"]
        Resource = local.table_arns
      },
      { Effect = "Allow", Action = local.kms_actions, Resource = aws_kms_key.data.arn },
    ]
  })
}

resource "aws_iam_role_policy" "api_read" {
  role = aws_iam_role.this["api_read"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:Query"]
        Resource = local.table_arns
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${aws_s3_bucket.docs.arn}/*"
      },
      { Effect = "Allow", Action = ["kms:Decrypt"], Resource = aws_kms_key.data.arn },
    ]
  })
}

resource "aws_iam_role_policy" "api_mutation" {
  role = aws_iam_role.this["api_mutation"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:DeleteItem", "dynamodb:Query"]
        Resource = local.table_arns
      },
      {
        Effect   = "Allow"
        Action   = ["s3:DeleteObject"]
        Resource = "${aws_s3_bucket.docs.arn}/*"
      },
      { Effect = "Allow", Action = ["sqs:SendMessage"], Resource = aws_sqs_queue.cases.arn },
      { Effect = "Allow", Action = local.kms_actions, Resource = aws_kms_key.data.arn },
    ]
  })
}

resource "aws_iam_role_policy" "api_upload" {
  role = aws_iam_role.this["api_upload"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:DeleteItem", "dynamodb:Query"]
        Resource = local.table_arns
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.docs.arn}/*"
      },
      { Effect = "Allow", Action = local.kms_actions, Resource = aws_kms_key.data.arn },
    ]
  })
}

resource "aws_iam_role_policy" "consumer" {
  role = aws_iam_role.this["consumer"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes", "sqs:ChangeMessageVisibility"]
        Resource = aws_sqs_queue.cases.arn
      },
      {
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:PutItem"]
        Resource = local.table_arns
      },
      { Effect = "Allow", Action = ["bedrock-agentcore:InvokeAgentRuntime"], Resource = local.runtime_arn },
      { Effect = "Allow", Action = local.kms_actions, Resource = aws_kms_key.data.arn },
    ]
  })
}

resource "aws_iam_role_policy" "agentcore" {
  role = aws_iam_role.this["agentcore"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:Query"]
        Resource = local.table_arns
      },
      { Effect = "Allow", Action = ["s3:GetObject"], Resource = "${aws_s3_bucket.docs.arn}/*" },
      { Effect = "Allow", Action = ["s3:GetObject", "s3:GetObjectVersion"], Resource = "${aws_s3_bucket.code.arn}/agent.zip" },
      { Effect = "Allow", Action = local.kms_actions, Resource = aws_kms_key.data.arn },
      {
        Effect = "Allow"
        Action = ["bedrock:InvokeModel", "bedrock:Converse"]
        Resource = [
          "arn:aws:bedrock:*::foundation-model/*",
          "arn:aws:bedrock:*:${local.account_id}:inference-profile/*",
        ]
      },
      { Effect = "Allow", Action = ["bedrock:ApplyGuardrail"], Resource = aws_bedrock_guardrail.this.guardrail_arn },
      { Effect = "Allow", Action = ["bedrock-agentcore:InvokeAgentRuntime"], Resource = local.runtime_arn },
      {
        Effect = "Allow"
        Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
        Resource = "arn:aws:logs:${var.region}:${local.account_id}:log-group:/aws/bedrock-agentcore/runtimes/*"
      },
      { Effect = "Allow", Action = ["cloudwatch:PutMetricData"], Resource = "*" }
    ]
  })
}

resource "aws_iam_role_policy" "ec2" {
  role = aws_iam_role.this["ec2"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["secretsmanager:GetSecretValue"], Resource = aws_secretsmanager_secret.app.arn },
      { Effect = "Allow", Action = ["kms:Decrypt"], Resource = aws_kms_key.data.arn },
      { Effect = "Allow", Action = ["ssm:GetParameter"], Resource = aws_ssm_parameter.api_host.arn },
      { Effect = "Allow", Action = ["s3:GetObject"], Resource = "${aws_s3_bucket.code.arn}/frontend.zip" },
    ]
  })
}

resource "aws_iam_role_policy" "apigw_logs" {
  role = aws_iam_role.this["apigw_logs"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:DescribeLogGroups", "logs:DescribeLogStreams", "logs:PutLogEvents", "logs:GetLogEvents", "logs:FilterLogEvents"]
      Resource = "*"
    }]
  })
}
