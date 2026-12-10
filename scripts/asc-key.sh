#!/bin/zsh
# Sourced by the upload scripts. Finds the App Store Connect API key, so Xcode's tools sign,
# upload and notarize without an Apple Account or a keychain prompt.
# Setup, once (the key is the owner's to create; never commit it or print it):
#   ~/.appstoreconnect/private_keys/AuthKey_<KEY ID>.p8   the key App Store Connect gave
#   ~/.appstoreconnect/semperine.env                      ASC_KEY_ID=<KEY ID>, ASC_ISSUER_ID=<issuer>
# Sets asc_auth (xcodebuild arguments) and notary_auth (notarytool arguments), both arrays.
asc_auth=() notary_auth=()
asc_env=~/.appstoreconnect/semperine.env
if [[ -f $asc_env ]]; then
  source $asc_env
  asc_key=~/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8
  [[ -n $ASC_KEY_ID && -n $ASC_ISSUER_ID && -f $asc_key ]] \
    || { echo "$asc_env is set, but AuthKey_${ASC_KEY_ID}.p8 or the issuer is missing."; exit 1; }
  asc_auth=(-authenticationKeyPath $asc_key -authenticationKeyID $ASC_KEY_ID -authenticationKeyIssuerID $ASC_ISSUER_ID)
  notary_auth=(--key $asc_key --key-id $ASC_KEY_ID --issuer $ASC_ISSUER_ID)
fi
