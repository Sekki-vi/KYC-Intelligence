resource "aws_cognito_user_pool" "this" {
  name                     = local.prefix
  auto_verified_attributes = ["email"]
  username_attributes      = ["email"]
  admin_create_user_config {
    allow_admin_create_user_only = true
  }
  password_policy {
    minimum_length = 12
  }
}

resource "aws_cognito_user_pool_domain" "this" {
  domain       = local.unique
  user_pool_id = aws_cognito_user_pool.this.id
}

resource "aws_cognito_user_pool_client" "web" {
  name                                 = "web"
  user_pool_id                         = aws_cognito_user_pool.this.id
  generate_secret                      = false
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_scopes                 = ["openid", "email"]
  supported_identity_providers         = ["COGNITO"]
  callback_urls = [
    "https://${var.domain}/auth/callback",
    "https://localhost:8080/auth/callback",
    "http://localhost:8080/auth/callback",
  ]
  logout_urls = [
    "https://${var.domain}",
    "https://localhost:8080",
    "http://localhost:8080",
  ]
}

resource "aws_cognito_user" "admin" {
  user_pool_id = aws_cognito_user_pool.this.id
  username     = var.admin_email
  attributes = {
    email          = var.admin_email
    email_verified = "true"
  }
}

locals {
  issuer = "https://cognito-idp.${var.region}.amazonaws.com/${aws_cognito_user_pool.this.id}"
}

# Snapshot JWKS at apply time for the authorizer env (avoids SSM, which labs often cannot delete).
data "http" "jwks" {
  url = "${local.issuer}/.well-known/jwks.json"
}

resource "aws_secretsmanager_secret" "app" {
  name = "${local.prefix}-app"
}

resource "aws_secretsmanager_secret_version" "app" {
  secret_id = aws_secretsmanager_secret.app.id
  secret_string = jsonencode({
    clientId = aws_cognito_user_pool_client.web.id
    authHost = "https://${aws_cognito_user_pool_domain.this.domain}.auth.${var.region}.amazoncognito.com"
    apiHost  = "${aws_api_gateway_rest_api.api.id}.execute-api.${var.region}.amazonaws.com"
    stage    = local.stage
  })
}
