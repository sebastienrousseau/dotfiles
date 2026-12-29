# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# This script monitors the response time of an API endpoint over a specified
# number of requests and interval.
#
# Usage:
#   apilatency URL [COUNT] [INTERVAL]
#
# Options:
#   -h, --help            Show this help message and exit
#   -v, --version         Show script version and exit
#
# Examples:
#   apilatency https://api.example.com 10 1
#   apilatency https://api.example.com 20 0.5
#
################################################################################

# Constants
APILATENCY_SCRIPT_NAME="apilatency"
APILATENCY_VERSION="0.0.1"

# _api_tag CODE TEXT: TEXT in that colour, plain with NO_COLOR.
_api_tag() {
  if [[ -n "${NO_COLOR:-}" ]]; then printf '%s' "$2"; else printf '\033[%sm%s\033[0m' "$1" "$2"; fi
}

#######################################
# Print usage information.
#######################################
apilatency_print_help() {
  cat <<EOF
Usage: $APILATENCY_SCRIPT_NAME URL [COUNT] [INTERVAL]

Arguments:
  URL                 The API endpoint to monitor
  COUNT               Number of requests to perform (default: 10)
  INTERVAL            Delay between requests in seconds (default: 1)

Options:
  -h, --help            Show this help message and exit
  -v, --version         Show script version and exit

Examples:
  $APILATENCY_SCRIPT_NAME https://api.example.com 10 1
  $APILATENCY_SCRIPT_NAME https://api.example.com 20 0.5
EOF
}

#######################################
# Print version information.
#######################################
apilatency_print_version() {
  echo "$APILATENCY_SCRIPT_NAME version $APILATENCY_VERSION"
}

#######################################
# Monitor API response time.
#######################################
apilatency_monitor() {
  local url="$1"
  local count="${2:-10}"
  local interval="${3:-1}"

  printf '%b\n' "[INFO] Monitoring API latency for $url"
  printf '%b\n' "[INFO] Total Requests: $count, Delay Between Requests: $interval seconds"
  echo "Time,Response_Time"

  for ((i = 1; i <= count; i++)); do
    local latency
    latency=$(curl -s --connect-timeout 5 --max-time 30 -o /dev/null -w "%{time_total}" "$url")
    echo "$(date '+%H:%M:%S'),$latency"
    sleep "$interval"
  done

  printf '%b\n' "$(_api_tag 32 "[SUCCESS]") Latency monitoring completed."
}

#######################################
# Parse command-line arguments.
#######################################
apilatency_parse_arguments() {
  # First argument handling
  case "${1:-}" in
    -h | --help)
      apilatency_print_help
      return 2
      ;;
    -v | --version)
      apilatency_print_version
      return 2
      ;;
    "")
      printf '%b\n' "$(_api_tag 31 "[ERROR]") Missing required URL argument."
      apilatency_print_help
      return 1
      ;;
  esac

  # Store arguments
  local url="$1"
  local count="${2:-10}"
  local interval="${3:-1}"

  # Validate URL
  if [[ ! "$url" =~ ^https?:// ]]; then
    printf '%b\n' "$(_api_tag 31 "[ERROR]") Invalid URL format. Must start with http:// or https://"
    return 1
  fi

  # Validate count
  if ! [[ "$count" =~ ^[1-9][0-9]*$ ]]; then
    printf '%b\n' "$(_api_tag 31 "[ERROR]") COUNT must be a positive integer."
    return 1
  fi

  # Validate interval
  if ! [[ "$interval" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
    printf '%b\n' "$(_api_tag 31 "[ERROR]") INTERVAL must be a positive number."
    return 1
  fi

  # Export variables for use in main function
  URL="$url"
  COUNT="$count"
  INTERVAL="$interval"

  return 0
}

#######################################
# Main function.
#######################################
apilatency_main() {
  apilatency_parse_arguments "$@"
  local parse_result=$?

  case $parse_result in
    0) # Normal operation
      apilatency_monitor "$URL" "$COUNT" "$INTERVAL"
      ;;
    2) # Help or version was displayed
      return 0
      ;;
    *) # Error occurred
      return 1
      ;;
  esac
}

# The main function that gets exported for use
apilatency() {
  apilatency_main "$@"
}
