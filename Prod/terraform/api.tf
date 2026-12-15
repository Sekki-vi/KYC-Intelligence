locals {
  functions = {
    authorizer = {
      handler = "authorizer.handler"
      role    = "authorizer"
      tier    = "service"
      sg      = "service"
      timeout = 10
      memory  = 256
      env     = { PARAM_PREFIX = local.param_prefix }
    }
    "db-envoy" = {
      handler = "db_envoy.handler"
      role    = "db_envoy"
      tier    = "service"
      sg      = "service"
      timeout = 30
      memory  = 256
      env     = { TABLE_NAME = aws_dynamodb_table.data.name }
    }
    "api-read" = {
      handler = "api_read.handler"
      role    = "api_read"
      tier    = "service"
      sg      = "service"
      timeout = 30
      memory  = 256
      env = {
        TABLE_NAME = aws_dynamodb_table.data.name
        DOC_BUCKET = aws_s3_bucket.docs.id
        KMS_KEY_ID = aws_kms_key.data.arn
      }
    }
    "api-mutation" = {
      handler = "api_mutation.handler"
      role    = "api_mutation"
      tier    = "service"
      sg      = "service"
      timeout = 30
      memory  = 256
      env = {
        TABLE_NAME = aws_dynamodb_table.data.name
        DOC_BUCKET = aws_s3_bucket.docs.id
        QUEUE_URL  = aws_sqs_queue.cases.url
        KMS_KEY_ID = aws_kms_key.data.arn
      }
    }
    "api-upload" = {
      handler = "api_upload.handler"
      role    = "api_upload"
      tier    = "service"
      sg      = "service"
      timeout = 60
      memory  = 512
      env = {
        TABLE_NAME = aws_dynamodb_table.data.name
        DOC_BUCKET = aws_s3_bucket.docs.id
        KMS_KEY_ID = aws_kms_key.data.arn
      }
    }
    "case-consumer" = {
      handler = "case_consumer.handler"
      role    = "consumer"
      tier    = "data"
      sg      = "data"
      timeout = 900
      memory  = 256
      env = {
        TABLE_NAME       = aws_dynamodb_table.data.name
        ORCHESTRATOR_ARN = aws_bedrockagentcore_agent_runtime.orchestrator.agent_runtime_arn
      }
    }
  }
  api_functions = ["authorizer", "db-envoy", "api-read", "api-mutation", "api-upload"]
  sg_by_name = {
    service = aws_security_group.service.id
    data    = aws_security_group.data.id
  }
}

resource "aws_cloudwatch_log_group" "lambda" {
  for_each          = local.functions
  name              = "/aws/lambda/${local.prefix}-${each.key}"
  retention_in_days = var.log_retention_days
}

resource "aws_cloudwatch_log_group" "apigw" {
  name              = "/aws/apigateway/${local.prefix}"
  retention_in_days = var.log_retention_days
}

resource "aws_lambda_function" "this" {
  for_each          = local.functions
  function_name     = "${local.prefix}-${each.key}"
  role              = aws_iam_role.this[each.value.role].arn
  runtime           = "python3.12"
  handler           = each.value.handler
  s3_bucket         = aws_s3_bucket.code.id
  s3_key            = aws_s3_object.lambda.key
  s3_object_version = aws_s3_object.lambda.version_id
  timeout           = each.value.timeout
  memory_size       = each.value.memory

  environment {
    variables = each.value.env
  }

  vpc_config {
    subnet_ids         = local.tier_subnets[each.value.tier]
    security_group_ids = [local.sg_by_name[each.value.sg]]
  }

  tracing_config {
    mode = "Active"
  }

  logging_config {
    log_format = "JSON"
    log_group  = aws_cloudwatch_log_group.lambda[each.key].name
  }

  depends_on = [
    aws_iam_role_policy.authorizer,
    aws_iam_role_policy.db_envoy,
    aws_iam_role_policy.api_read,
    aws_iam_role_policy.api_mutation,
    aws_iam_role_policy.api_upload,
    aws_iam_role_policy.consumer,
    aws_iam_role_policy_attachment.vpc_access,
  ]
}

resource "aws_lambda_event_source_mapping" "cases" {
  event_source_arn = aws_sqs_queue.cases.arn
  function_name    = aws_lambda_function.this["case-consumer"].arn
  batch_size       = 1
}

resource "aws_lambda_permission" "apigw" {
  for_each      = toset(local.api_functions)
  statement_id  = "apigw"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.this[each.key].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.api.execution_arn}/*"
}

resource "aws_api_gateway_rest_api" "api" {
  name = local.prefix
  endpoint_configuration {
    types            = ["PRIVATE"]
    vpc_endpoint_ids = [aws_vpc_endpoint.interface["execute-api"].id]
  }
}

resource "aws_api_gateway_rest_api_policy" "api" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Principal = "*", Action = "execute-api:Invoke", Resource = "${aws_api_gateway_rest_api.api.execution_arn}/*" },
      {
        Effect    = "Deny"
        Principal = "*"
        Action    = "execute-api:Invoke"
        Resource  = "${aws_api_gateway_rest_api.api.execution_arn}/*"
        Condition = { StringNotEquals = { "aws:SourceVpce" = aws_vpc_endpoint.interface["execute-api"].id } }
      },
    ]
  })
}

resource "aws_api_gateway_authorizer" "jwt" {
  rest_api_id                = aws_api_gateway_rest_api.api.id
  name                       = "oidc-jwt"
  type                       = "TOKEN"
  authorizer_uri             = aws_lambda_function.this["authorizer"].invoke_arn
  identity_source            = "method.request.header.Authorization"
  authorizer_result_ttl_in_seconds = 300
}

resource "aws_api_gateway_resource" "api" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_rest_api.api.root_resource_id
  path_part   = "api"
}

resource "aws_api_gateway_resource" "clients" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.api.id
  path_part   = "clients"
}

resource "aws_api_gateway_resource" "client" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.clients.id
  path_part   = "{client_id}"
}

resource "aws_api_gateway_resource" "cases" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.api.id
  path_part   = "cases"
}

resource "aws_api_gateway_resource" "case" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.cases.id
  path_part   = "{case_id}"
}

resource "aws_api_gateway_resource" "analyze" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.case.id
  path_part   = "analyze"
}

resource "aws_api_gateway_resource" "jobs" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.case.id
  path_part   = "jobs"
}

resource "aws_api_gateway_resource" "job" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.jobs.id
  path_part   = "{job_id}"
}

resource "aws_api_gateway_resource" "documents" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.case.id
  path_part   = "documents"
}

resource "aws_api_gateway_resource" "document" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  parent_id   = aws_api_gateway_resource.documents.id
  path_part   = "{doc_id}"
}

locals {
  resource_ids = {
    clients   = aws_api_gateway_resource.clients.id
    client    = aws_api_gateway_resource.client.id
    cases     = aws_api_gateway_resource.cases.id
    case      = aws_api_gateway_resource.case.id
    analyze   = aws_api_gateway_resource.analyze.id
    job       = aws_api_gateway_resource.job.id
    documents = aws_api_gateway_resource.documents.id
    document  = aws_api_gateway_resource.document.id
  }
  routes = {
    clients_list   = { resource = "clients", method = "GET", fn = "db-envoy" }
    clients_create = { resource = "clients", method = "POST", fn = "db-envoy" }
    clients_delete = { resource = "client", method = "DELETE", fn = "db-envoy" }
    cases_list     = { resource = "cases", method = "GET", fn = "api-read" }
    cases_create   = { resource = "cases", method = "POST", fn = "api-mutation" }
    case_get       = { resource = "case", method = "GET", fn = "api-read" }
    case_delete    = { resource = "case", method = "DELETE", fn = "api-mutation" }
    case_analyze   = { resource = "analyze", method = "POST", fn = "api-mutation" }
    job_get        = { resource = "job", method = "GET", fn = "api-read" }
    doc_upload     = { resource = "documents", method = "POST", fn = "api-upload" }
    doc_get        = { resource = "document", method = "GET", fn = "api-read" }
    doc_delete     = { resource = "document", method = "DELETE", fn = "api-upload" }
  }
}

resource "aws_api_gateway_method" "this" {
  for_each      = local.routes
  rest_api_id   = aws_api_gateway_rest_api.api.id
  resource_id   = local.resource_ids[each.value.resource]
  http_method   = each.value.method
  authorization = "CUSTOM"
  authorizer_id = aws_api_gateway_authorizer.jwt.id
}

resource "aws_api_gateway_integration" "this" {
  for_each                = local.routes
  rest_api_id             = aws_api_gateway_rest_api.api.id
  resource_id             = local.resource_ids[each.value.resource]
  http_method             = aws_api_gateway_method.this[each.key].http_method
  type                    = "AWS_PROXY"
  integration_http_method = "POST"
  uri                     = aws_lambda_function.this[each.value.fn].invoke_arn
}

resource "aws_api_gateway_deployment" "api" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  triggers = {
    redeploy = sha1(jsonencode([local.routes, aws_api_gateway_rest_api_policy.api.policy, aws_api_gateway_authorizer.jwt.id]))
  }
  lifecycle {
    create_before_destroy = true
  }
  depends_on = [aws_api_gateway_integration.this]
}

resource "aws_api_gateway_account" "this" {
  cloudwatch_role_arn = aws_iam_role.this["apigw_logs"].arn
  depends_on          = [aws_iam_role_policy.apigw_logs]
}

resource "aws_api_gateway_stage" "api" {
  rest_api_id   = aws_api_gateway_rest_api.api.id
  deployment_id = aws_api_gateway_deployment.api.id
  stage_name    = local.stage
  xray_tracing_enabled = true

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.apigw.arn
    format = jsonencode({
      requestId      = "$context.requestId"
      ip             = "$context.identity.sourceIp"
      caller         = "$context.identity.caller"
      user           = "$context.identity.user"
      requestTime    = "$context.requestTime"
      httpMethod     = "$context.httpMethod"
      resourcePath   = "$context.resourcePath"
      status         = "$context.status"
      protocol       = "$context.protocol"
      responseLength = "$context.responseLength"
    })
  }

  depends_on = [aws_api_gateway_account.this]
}

resource "aws_api_gateway_method_settings" "all" {
  rest_api_id = aws_api_gateway_rest_api.api.id
  stage_name  = aws_api_gateway_stage.api.stage_name
  method_path = "*/*"
  settings {
    metrics_enabled        = true
    logging_level          = "INFO"
    data_trace_enabled     = false
    throttling_burst_limit = 100
    throttling_rate_limit  = 50
  }
}
