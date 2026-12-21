#!/usr/bin/env bash
# One-time setup: makes the app's own code-signing certificate and stores it in the GitHub repo's
# secrets, so every build GitHub makes is signed the same way. macOS then treats each update as the
# same app, and keeps its notification permission, Open at Login and data across updates.
#
# Run it on your Mac:  ./scripts/make-signing-cert.sh
# Needs GitHub's command-line tool, signed in:  brew install gh && gh auth login
#
# It also saves a copy of the certificate to your Desktop. Put that file and the password it prints
# in your password manager, then delete the Desktop copy. If it's ever lost, run this again: the
# only cost is that macOS asks for notification permission once more after the next update.
set -euo pipefail

REPO="liliwgu/google-messages-mac"
NAME="Messages for Web Signing"
OPENSSL=/usr/bin/openssl  # macOS's own; its .p12 files import cleanly into the Mac keychain

command -v gh >/dev/null || { echo "Install GitHub's command-line tool first: brew install gh, then gh auth login"; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "Sign in to GitHub first: gh auth login"; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
umask 077

cat > "$WORK/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
CNF

PASS="$("$OPENSSL" rand -base64 33 | tr -d '/+=\n')"
"$OPENSSL" req -x509 -newkey rsa:3072 -nodes -days 7300 -config "$WORK/cert.cnf" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
"$OPENSSL" pkcs12 -export -name "$NAME" -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -out "$WORK/cert.p12" -passout "pass:$PASS"

base64 -i "$WORK/cert.p12" | tr -d '\n' | gh secret set SIGNING_CERT_P12 --repo "$REPO"
printf '%s' "$PASS" | gh secret set SIGNING_CERT_PASSWORD --repo "$REPO"

BACKUP="$HOME/Desktop/Messages for Web signing certificate.p12"
cp "$WORK/cert.p12" "$BACKUP"

echo
echo "Done. GitHub will sign every new build with this certificate."
echo
echo "Save these two things in your password manager, then delete the file from your Desktop:"
echo "  File:     $BACKUP"
echo "  Password: $PASS"
