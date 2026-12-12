locals {
    kms_actions = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
    runtime_arn = "arn:aws:bedrock-agentcore:$bedrock-agentcore:${var.region}:${local.account_id}:runtime/*"
    roles = {
        authorizer = "lambda.amazonaws.com"
        business = "lambda.amazonaws.com"
        consumer = "lambda.amazonaws.com"
        agentcore = "bedrock-agentcore.amazonaws.com"
        ac2 = "ec2.amazonaws.com"
    }
}

resource "aws_iam_role" "this" {
    for_each = local.roles
    name = "${local.prefix}-${each.key}"
    assume_role_policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
            {
                Effect = "Allow"
                Principal = { Service = each.value }
                Action = "sts:AssumeRole"
            }
        ]
    })
}

resource "aws_iam_role_olicy_attachment" "vpc_access" {
    for_each = toset(["authorizer", "business", "consumer"])
    role = aws_iam_role.this[each.key].name
    policy_arn = "arn:aws:iam:aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
    role = aws_iam_role.this["ec2"].name
    policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "authorizer" {
    role = aws_iam_role.this["authorizer"].id
    policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
            {
                Effect = "Allow"
                Action = ["ssm:GetParameters"]
                Resource = "arn:aws:ssm:${var.region}:${local.account_id}:parameter${local.param_prefix}/oidc/*"
            }]
    })
}

resource "aws_iam_role_policy" "business" {
    role = aws_iam_role.this["business"].id
    policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
            {
                Effect = "Allow"
                Action = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:DeleteItem", "dynamodb:Query"]
                Resource = aws_dynamodb_table.data.arn
            },
            {
                Effect = "Allow"
                Action = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
                Resource = "${aws_s3_bucket.docs.arn}/*"
            },
            { Effect = "Allow", Action = ["sqs:SendMessage"], Resource = aws_sqs_queue.cases.arn },
            { Effect = "Allow", Action = local.kms_actions, Resource = aws_kms_key.data.arn}
        ]
    })
}

resource "aws_iam_role_policy" "consumer" {
    role = aws_iam_role.this["consumer"].id
    policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
            {
                Effect = "Allow"
                Action = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes", "sqs:ChangeMessageVisibility"]
                Resource = aws_sqs_queue.cases.arn
            },
            {
                Effect = "Allow"
                Action = ["dyanamodb:GetItem", "dynamodb:PutItem"]
                Resource = aws_dynamodb_table.data.arn
            },
            { Effect = "Allow", Action = ["bedrock-agentcore:InvokeAgentRuntime"], Resource = local.runtime_arn },
            { Effect = "Allow", Action = local.kms_actions, Resource = aws_kms_key.data.arn}
        ]
    })
}

resource "aws_iam_role_policy" "agentcore" {
    role = aws_iam_role.this["agentcore"].id
    policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
            {
                Effect = "Allow"
                Action = ["dyanamodb:GetItem", "dynamodb:PutItem", "dynamodb:Query"]
                Resource = aws_dynamodb_table.data.arn
            },
            { Effect = "Allow", Action = ["s3:GetObject"], Resource = "${aws_s3_bucket.docs.arn}/*" },
            { Effect = "Allow", Action = ["s3:GetObject", "s3:GetObjectVersion"], Resource = "${aws_s3_bucket.code.arn}/agent.zip" },
            { Effedct = "Allow", Action = local.kms_actions, Resource = aws_kms_key.data.arn },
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
            { Effect = "Allow", Action = ["cloudwatch:PutMetricData"], Resource = "*"}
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
            { Effect = "Allow", Action = ["ssm:GetParameter"], Resource = aws_smm_parameter.api_host.arn },
            { Effect = "Allow", Action = ["s3:GetObject"], Resource = "${aws_s3_bucket.code.arn}/frontend/*" },
            { Effect = "Allow", Action = ["s3:ListBucket"], Resource = aws_s3_bucket.code.arn },
        ]
    })
}