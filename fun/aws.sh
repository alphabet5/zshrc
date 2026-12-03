aws-login() {
  local force=0
  if [[ "$1" == "-f" ]]; then force=1; shift; fi
  local profile="$1"
  if [[ -z "$profile" ]]; then
    echo "usage: aws-login [-f] <profile>" >&2; return 1
  fi

  # Exported credentials override profiles, so clear any leftovers.
  unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN

  local mfa_profile bastion serial totp out key secret token exp
  mfa_profile="$(aws configure get source_profile --profile "$profile")"
  if [[ "$mfa_profile" != *-mfa ]]; then
    echo "$profile: source_profile should be <bastion>-mfa (found '$mfa_profile')" >&2; return 1
  fi
  bastion="${mfa_profile%-mfa}"

  # Reuse the MFA session while it's still valid (AWS rejects a reused TOTP code).
  if (( force )) || ! aws sts get-caller-identity --profile "$mfa_profile" >/dev/null 2>&1; then
    serial="$(aws configure get mfa_serial --profile "$bastion")"
    if [[ -z "$serial" ]]; then
      echo "No mfa_serial set on profile $bastion" >&2; return 1
    fi
    totp="$(oathtool --totp -b "$MY_TOTP_SECRET")" || return 1
    out="$(aws sts get-session-token --profile "$bastion" \
            --serial-number "$serial" --token-code "$totp" \
            --duration-seconds 43200 \
            --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken,Expiration]' \
            --output text)" || return 1
    read -r key secret token exp <<< "$out"
    aws configure set aws_access_key_id     "$key"    --profile "$mfa_profile"
    aws configure set aws_secret_access_key "$secret" --profile "$mfa_profile"
    aws configure set aws_session_token     "$token"  --profile "$mfa_profile"
    echo "MFA session for $bastion valid until $exp"
  fi

  aws sts get-caller-identity --profile "$profile" --query Arn --output text || return 1
  export AWS_PROFILE="$profile"
}

aws-update-kubeconfig() {
  if [[ $# -eq 0 ]]; then
    echo "usage: aws-update-kubeconfig <profile> [profile...]" >&2; return 1
  fi

  local kubeconfig="$HOME/.kube/config"
  local backup="$HOME/.kube/config-bak-$(date +%Y%m%d)"
  local saved_profile="${AWS_PROFILE-}" had_profile="${AWS_PROFILE+x}"
  local profile region cluster alias seen count=0

  # Back up once per day, before anything touches the file.
  mkdir -p "$HOME/.kube"
  if [[ -f "$kubeconfig" ]]; then
    if [[ -e "$backup" ]]; then
      echo "Backup $backup already exists from earlier today; keeping it"
    else
      cp -p "$kubeconfig" "$backup" || { echo "Backup failed; not continuing" >&2; return 1; }
      echo "Backed up $kubeconfig to $backup"
    fi
  fi

  for profile in "$@"; do
    # Make sure the profile has working credentials (refreshing MFA via aws-login if needed).
    if ! aws sts get-caller-identity --profile "$profile" >/dev/null 2>&1; then
      if type aws-login >/dev/null 2>&1; then
        aws-login "$profile" >/dev/null || { echo "$profile: login failed, skipping" >&2; continue; }
      else
        echo "$profile: no working credentials, skipping" >&2; continue
      fi
    fi

    echo "== $profile"
    seen=" "
    for region in $(aws ec2 describe-regions --profile "$profile" \
                      --query 'Regions[].RegionName' --output text); do
      for cluster in $(aws eks list-clusters --profile "$profile" --region "$region" \
                         --query 'clusters[]' --output text 2>/dev/null); do
        alias="$profile-$cluster"
        # Same cluster name in two regions of one account: add the region to keep them apart.
        [[ "$seen" == *" $cluster "* ]] && alias="$profile-$cluster-$region"
        seen="$seen$cluster "
        if aws eks update-kubeconfig --profile "$profile" --region "$region" \
             --name "$cluster" --alias "$alias" --user-alias "$alias" \
             --kubeconfig "$kubeconfig" >/dev/null; then
          echo "   $alias  ($region)"
          count=$((count + 1))
        else
          echo "   FAILED: $cluster ($region)" >&2
        fi
      done
    done
  done

  # aws-login exports AWS_PROFILE; put the caller's value back.
  if [[ -n "$had_profile" ]]; then export AWS_PROFILE="$saved_profile"; else unset AWS_PROFILE; fi
  echo "Updated $count cluster(s) in $kubeconfig"
}