resource "aws_dynamodb_table" "data" {
    name = local.prefix
    billing_mode = "PAY_PER_REQUEST"
    hash_key = "pk"
    range_key = "sk"
    
    attribute {
        name = "pk"
        type = "S"
    }
    attribute {
        name = "sk"
        type = "S"
    }
    point_in_time_recovery {
        enabled = true
    }
    server_side_encryption {
        enabled = true
        kms_key_arn = aws_kms_key.data.arn
    }
}

resource "aws_s3_bucket" "docs" {
    bucket = "${local.unique}-kyc-data"
    force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "docs" {
    bucket = aws_s3_bucket.docs.id
    block_public_acls = true
    block_public_policy = true
    ignore_public_acls = true
    restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "docs" {
    bucket = aws_s3_bucket.docs.id
    rule {
        bucket_key_enabled = true
        apply_server_side_encryption_by_default {
            sse_algorithm = "aws:kms"
            kms_master_key_id = aws_kms_key.data.arn
        }
    }
}

resource "aws_s3_bucket_versioning" "docs" {
    bucket = aws_s3_bucket.docs.id
    versioning_configuration {
        status = "Enabled"
    }
}

resource "aws_s3_bucket_lifecycle_configuration" "docs" {
    bucket = aws_s3_bucket.docs.id
    rule {
        id = "tiering-and-expiry"
        status = "Enabled"
        filter {}
        transition {
            days = 60
            storage_class = "STANDARD_IA"
        }
        noncurrent_version_expiration {
            noncurrent_days = 90
        }
    }
    depends_on = [aws_s3_bucket_versioning.docs]
}

resource "aws_s3_bucket_policy" "docs" {
    bucket = aws_s3_bucket.docs.id
    policy = jsonencode({
        Version = "2012-10-17"
        Statement = [{
            Sid = "TLSOnly"
            Effect = "Deny"
            Principal = "*"
            Action = "s3:*"
            Resource = [aws_s3_bucket.docs.arn, "${aws_s3_bucket.docs.arn}/*"]
            Condition = { Bool = { "aws:SecureTransport" = "false" } }
        }]
    })
    depends_on = [aws_s3_bucket_public_access_block.docs]
}

resource "aws_s3_bucket" "code" {
    bucket = "${local.unique}-code"
    force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "code" {
    bucket = aws_s3_bucket.code.id
    block_public_acls = true
    block_public_policy = true
    ignore_public_acls = true
    restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "code" {
    bucket = aws_s3_bucket.code.id
    rule {
        bucket_key_enabled = true
        apply_server_side_encryption_by_default {
            sse_algorithm = "aws:kms"
        }
    }
}

resource "aws_s3_bucket_versioning" "code" {
    bucket = aws_s3_bucket.code.id
    versioning_configuration {
        status = "Enabled"
    }
}

locals {
    backend_hash = sha1(join("", [for f in fileset("${path.module}/../backend", "*.py") : filesha1("${path.module}/../backend/${f}")]))
    agents_hash = sha1(join("", [for f in fileset("${path.module}/../agents", "*.py") : filesha1("${path.module}/../agents/${f}")]))
    frontend_hash = sha1(join("", [for f in fileset("${path.module}/../frontend", "**") : filesha1("${path.module}/../frontend/${f}")]))
}

resource "terraform_data" "build" {
    triggers_replace = [local.backend_hash, local.agents_hash]
    provisioner "local-exec" {
        command = "${var.python} \"${path.module}/../scripts/build.py\""
    }
}

resource "aws_s3_object" "lambda" {
    bucket = aws_s3_bucket.code.id
    key = "lambda.zip"
    source = "${path.module}/.build/lambda.zip"
    source_hash = local.backend_hash
    depends_on = [terraform_data.build, aws_s3_bucket_versioning.code]
}

resource "aws_s3_object" "agent" {
    bucket = aws_s3_bucket.code.id
    key = "agent.zip"
    source = "${path.module}/.build/agent.zip"
    source_hash = local.agents_hash
    depends_on = [terraform_data.build, aws_s3_bucket_versioning.code]
}

resource "aws_s3_object" "frontend" {
    for_each = fileset("${path.module}/../frontend", "**")
    bucket = aws_s3_bucket.code.id
    key = "frontend/${each.value}"
    source = "${path.module}/../frontend/${each.value}"
    etag = filemd5("${path.module}/../frontend/${each.value}")
    depends_on = [aws_s3_bucket_versioning.code]
}

resource "aws_sqs_queue" "dlq" {
    name = "${local.prefix}-case-analysis-dlq.fifo"
    fifo_queue = true
    kms_master_key_id = aws_kms_key.data.arn
    message_retention_seconds = 1209600
}

resource "aws_sqs_queue" "cases" {
    name = "${local.prefix}-case-analysis.fifo"
    fifo_queue = true
    kms_master_key_id = aws_kms_key.data.arn
    visibility_timeout_seconds = 5400
    redrive_policy = jsonencode({
        deadLetterTargetArn = aws_sqs_queue.dlq.arn
        maxReceiveCount = 3
    })
}

resource "aws_cloudwatch_metric_alarm" "dlq" {
    alarm_name = "${local.prefix}-case-analysis-dlq-not-empty"
    namespace = "AWS/SQS"
    metric_name = "ApproximateNumberOfMessagesVisible"
    dimensions = { QueueName = aws_sqs_queue.dlq.name }
    statistic = "Maximum"
    period = 300
    evaluation_periods = 1
    threshold = 0
    comparison_operator = "GreaterThanThreshold"
    treat_missing_data = "notBreaching"
}