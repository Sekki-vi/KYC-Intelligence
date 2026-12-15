#!/bin/bash
set -euo pipefail
# revision ${revision}
export AWS_DEFAULT_REGION=${region}

dnf install -y nodejs20 unzip
mkdir -p /opt/kyc
aws s3 cp "s3://${code_bucket}/frontend.zip" /tmp/frontend.zip
rm -rf /opt/kyc/*
unzip -qo /tmp/frontend.zip -d /opt/kyc

secret=$(aws secretsmanager get-secret-value --secret-id ${secret_id} --query SecretString --output text)
api_host=$(aws ssm get-parameter --name ${api_host_param} --query Parameter.Value --output text)
echo "$secret" | python3 -c "import json,sys; c=json.load(sys.stdin); c['apiHost']='$api_host'; c['stage']='${stage}'; json.dump(c, open('/opt/kyc/config.json','w'))"

cat > /etc/systemd/system/kyc.service << 'UNIT'
[Unit]
Description=KYC Next.js BFF
After=network-online.target

[Service]
WorkingDirectory=/opt/kyc
Environment=NODE_ENV=production
Environment=PORT=8080
Environment=HOSTNAME=0.0.0.0
Environment=KYC_CONFIG=/opt/kyc/config.json
ExecStart=/usr/bin/node /opt/kyc/server.js
Restart=always
User=nobody

[Install]
WantedBy=multi-user.target
UNIT

chmod 644 /opt/kyc/config.json
systemctl daemon-reload
systemctl enable --now kyc
