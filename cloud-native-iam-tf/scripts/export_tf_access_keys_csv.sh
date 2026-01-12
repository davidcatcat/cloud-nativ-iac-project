#!/usr/bin/env bash
set -euo pipefail

# 從 Terraform outputs 取得 IAM Access Key（Jenkins / Secrets Writer）並輸出 CSV。
# 預期在 terraform/cloud-native-iam 目錄下有可讀取的 state；敏感資訊會被寫入 CSV，請妥善保管。

usage() {
  echo "用法: $0 [terraform_workdir] [輸出 CSV 路徑]" >&2
  echo "預設工作目錄為腳本上層目錄（terraform/cloud-native-iam），輸出為 ./tf-access-keys.csv" >&2
  exit 1
}

if ! command -v terraform >/dev/null 2>&1; then
  echo "錯誤：找不到 terraform 指令。" >&2
  exit 1
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "錯誤：需要 jq 來解析 terraform output。" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_WORKDIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
WORKDIR="${1:-${DEFAULT_WORKDIR}}"
CSV_PATH="${2:-./tf-access-keys.csv}"

if [[ "${WORKDIR}" == "-h" || "${WORKDIR}" == "--help" ]]; then
  usage
fi

pushd "${WORKDIR}" >/dev/null

echo "讀取 Terraform outputs..."
if [[ ! -d "${WORKDIR}" ]]; then
  echo "錯誤：找不到工作目錄 ${WORKDIR}" >&2
  exit 1
fi

if ! ls "${WORKDIR}"/*.tf >/dev/null 2>&1; then
  echo "錯誤：${WORKDIR} 下找不到 terraform 組態檔（*.tf）。請確認指定的工作目錄正確。" >&2
  exit 1
fi

OUTPUT_JSON="$(terraform output -json)"

CSV_CONTENT="$(echo "${OUTPUT_JSON}" | jq -r '
  def val(name): (.[name].value // null);
  [
    {type:"jenkins", name: val("jenkins_user_name"), id: val("jenkins_access_key_id"), secret: val("jenkins_access_key_secret")},
    {type:"writer",  name: val("writer_user_name"),  id: val("writer_access_key_id"),  secret: val("writer_access_key_secret")}
  ]
  | map(select(.name != null and .id != null and .secret != null))
  | if length == 0 then
      "NO_KEYS"
    else
      (["UserType","UserName","AccessKeyId","SecretAccessKey"] | @csv) + "\n" +
      (map([.type, .name, .id, .secret] | @csv) | join("\n"))
    end
')"

if [[ "${CSV_CONTENT}" == "NO_KEYS" ]]; then
  echo "未在 Terraform outputs 中找到可匯出的 Access Key（請確認已建立 User 並有 Access Key）。" >&2
  popd >/dev/null
  exit 1
fi

echo "${CSV_CONTENT}" > "${CSV_PATH}"
popd >/dev/null

echo "完成，已輸出 Access Key CSV 至 ${CSV_PATH}"
