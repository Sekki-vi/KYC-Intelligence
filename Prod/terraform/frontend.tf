resource "tls_private_key" "alb" {
    algorithm = "RSA"
    rsa_bits = 2048
}

resource "tls_self_signed_cert" "alb" {
    private_key_pem = tls_private_key.alb.private_key_pem
    validity_period_hours = 8760
    allowed_uses = ["key_encipherment", "digital_signature", "server_auth"]
    subject {
        common_name = var.domain
    }
    dns_names = [var.domain]
}

resource "aws_acm_certificate" "alb" {
    private_key = tls_private_key.alb.private_key_pem
    certificate_body = tls_self_signed_cert.alb.cert_pem
    lifecycle {
        create_before_destroy = true
    }
}

resource "aws_lb" "this" {
    name               = local.prefix
    internal           = true
    load_balancer_type = "application"
    subnets            = local.tier_subnets["alb"]
    security_groups    = [aws_security_group.alb.id]

    access_logs {
        bucket  = aws_s3_bucket.alb_logs.id
        prefix  = "alb"
        enabled = true
    }

    depends_on = [aws_s3_bucket_policy.alb_logs]
}

resource "aws_lb_target_group" "app" {
    name = local.prefix
    port = 8080
    protocol = "HTTP"
    vpc_id = aws_vpc.this.id
    health_check {
        path = "/healthz"
    }
}

resource "aws_lb_listener" "https" {
    load_balancer_arn = aws_lb.this.arn
    port = 443
    protocol = "HTTPS"
    ssl_policy = "ELBSecurityPolicy-TLS13-1-2-2021-06"
    certificate_arn = aws_acm_certificate.alb.arn
    default_action {
        type = "forward"
        target_group_arn = aws_lb_target_group.app.arn
    }
}

resource "aws_route53_zone" "private" {
    name = var.domain
    vpc {
        vpc_id = aws_vpc.this.id
    }
}

resource "aws_route53_record" "app" {
    zone_id = aws_route53_zone.private.zone_id
    name = var.domain
    type = "A"
    alias {
        name = aws_lb.this.dns_name
        zone_id = aws_lb.this.zone_id
        evaluate_target_health = true
    }
}

data "aws_ssm_parameter" "al2023" {
    name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_iam_instance_profile" "ec2" {
    name = "${local.prefix}-ec2"
    role = aws_iam_role.this["ec2"].name
}

resource "aws_launch_template" "app" {
    name_prefix = "${local.prefix}-app-"
    image_id = data.aws_ssm_parameter.al2023.value
    instance_type = var.instance_type
    vpc_security_group_ids = [aws_security_group.app.id]
    update_default_version = true

    iam_instance_profile {
        arn = aws_iam_instance_profile.ec2.arn
    }

    metadata_options {
        http_tokens = "required"
        http_put_response_hop_limit = 1
    }

    block_device_mappings {
        device_name = "/dev/xvda"
        ebs {
            volume_size = 20
            encrypted = true
            kms_key_id = aws_kms_key.data.arn
        }
    }
     user_data = base64encode(templatefile("${path.module}/templates/frontend.sh.tpl", {
        region = var.region
        code_bucket = aws_s3_bucket.code.id
        secret_id = aws_secretsmanager_secret.app.id
        api_host_param = aws_ssm_parameter.api_host.name
        stage = local.stage
        revision = local.frontend_hash
    }))

    tag_specifications {
        resource_type = "instance"
        tags = { Name = "${local.prefix}-app" }
    }
}

resource "aws_autoscaling_group" "app" {
    name = "${local.prefix}-app"
    min_size = var.frontend_instances
    max_size = var.frontend_instances + 1
    desired_capacity = var.frontend_instances
    vpc_zone_identifier = local.tier_subnets["app"]
    target_group_arns = [aws_lb_target_group.app.arn]
    health_check_type = "ELB"

    launch_template {
        id = aws_launch_template.app.id
        version = aws_launch_template.app.latest_version
    }

    instance_refresh {
        strategy = "Rolling"
        preferences {
            min_healthy_percentage = 0
        }
    }

    depends_on = [
        aws_s3_object.frontend, aws_iam_role_policy.ec2, aws_vpc_endpoint.interface,
        aws_vpc_endpoint.gateway, aws_secretsmanager_secret_version.app
    ]
}

resource "aws_kms_key_policy" "data" {
    key_id = aws_kms_key.data.id
    policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
            { Sid = "Admin", Effect = "Allow", Principal = { AWS = "arn:aws:iam::${local.account_id}:root" }, Action = "kms:*", Resource = "*" },
            {
                Sid = "autoScalingEbs"
                Effect = "Allow"
                Principal = { AWS = "arn:aws:iam::${local.account_id}:role/aws-service-role/autoscaling.amazonaws.com/AWSServiceRoleForAutoScaling" }
                Action = ["kms:Decrypt", "kms:GenerateDataKey*", "kms:ReEncrypt*", "kms:DescribeKey", "kms:CreateGrant"]
                Resource = "*"
            },
        ]
    })
}

output "site_url" {
    value = "https://${var.domain} (private; reach it over VPN/peering, or use ssm_port_forward)"
}

output "ssm_port_forward" {
    description = "Run, then open https://localhost:8080"
    value = "aws ssm start-session --region ${var.region} --document-name AWS-StartPortForwardingSession --parameters portNumber=8080 --target $(aws ec2 describe-instances --region ${var.region} --filters Name=tag:Name,Values=${local.prefix}-app Name=instance-state-name,Values=running --query 'Reservations[0].Instances[0].InstanceId' --output text)"
}

output "admin_email" {
    value = var.admin_email
}
