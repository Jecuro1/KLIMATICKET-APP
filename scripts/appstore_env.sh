# Sourced (bash) by the steps of .github/workflows/appstore.yml that talk to App Store Connect. Takes the secrets from the environment,
# trims what a paste on the iPhone added, hides the trimmed values in the public log (GitHub only knows the untrimmed ones) and writes the
# key file. ASC_KEY_PATH stays valid until the step ends; the folder has the layout `altool` looks for (API_PRIVATE_KEYS_DIR).
for NAME in APPLE_TEAM_ID ASC_KEY_ID ASC_ISSUER_ID; do
  VALUE=$(printf '%s' "${!NAME:-}" | tr -d '[:space:]')
  if [ -z "$VALUE" ]; then
    echo "::error title=Secret fehlt::$NAME ist leer (GitHub › Settings › Secrets and variables › Actions)"
    exit 1
  fi
  echo "::add-mask::$VALUE"
  export "$NAME=$VALUE"
done
unset NAME VALUE
export API_PRIVATE_KEYS_DIR="$RUNNER_TEMP/asc-keys"
mkdir -p "$API_PRIVATE_KEYS_DIR"
chmod 700 "$API_PRIVATE_KEYS_DIR"
export ASC_KEY_PATH="$API_PRIVATE_KEYS_DIR/AuthKey_$ASC_KEY_ID.p8"
trap 'rm -rf "$API_PRIVATE_KEYS_DIR"' EXIT
python3 scripts/asc_api.py key --out "$ASC_KEY_PATH"
unset ASC_KEY_P8 ASC_KEY_BASE64
