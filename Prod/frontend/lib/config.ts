import fs from "fs";

export type AppConfig = {
  apiHost: string;
  clientId: string;
  authHost: string;
  stage: string;
};

let cached: AppConfig | null = null;

export function getConfig(): AppConfig {
  if (cached) return cached;
  const path = process.env.KYC_CONFIG || "/opt/kyc/config.json";
  if (fs.existsSync(path)) {
    cached = JSON.parse(fs.readFileSync(path, "utf8")) as AppConfig;
    return cached;
  }
  cached = {
    apiHost: process.env.API_HOST || "localhost",
    clientId: process.env.CLIENT_ID || "",
    authHost: process.env.AUTH_HOST || "",
    stage: process.env.API_STAGE || "prod",
  };
  return cached;
}
