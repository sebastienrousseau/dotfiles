# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# This script checks the health/status of one or multiple APIs by sending HTTP
# requests to specified endpoints. It supports different HTTP methods, allows
# specifying expected HTTP status codes, and accepts custom HTTP headers.
#
# Usage:
#   apihealth [OPTIONS] URL [URL ...]
#
# Options:
#   -h, --help            Show this help message and exit
#   -v, --version         Show script version and exit
#   -m, --method METHOD   Specify HTTP method (default: GET)
#   -e, --expect STATUS   Specify expected HTTP status code (default: 200)
#   -H, --header HEADER   Specify HTTP header (can be used multiple times)
#   -t, --timeout SECONDS Specify request timeout in seconds (default: 10)
#
# Examples:
#   apihealth https://api.example.com/health
#   apihealth -m POST -e 201 https://api.example.com/create
#   apihealth --method GET --expect 204 https://api.example.com/status1 https://api.example.com/status2
#   apihealth -H "Authorization: Bearer token123" -H "Content-Type: application/json" https://api.example.com/secure
#   apihealth -t 5 https://api.example.com/health
#
################################################################################

# Constants
APIHEALTH_SCRIPT_NAME="apihealth"
APIHEALTH_VERSION="0.1"

# Default values
DOTFILES_DEFAULT_METHOD="GET"
DOTFILES_DEFAULT_EXPECT_STATUS=200
DOTFILES_DEFAULT_TIMEOUT=10

# Initialize headers array
DOTFILES_HEADERS=()

# _api_tag CODE TEXT: TEXT in that colour, plain with NO_COLOR.
_api_tag() {
  if [[ -n "${NO_COLOR:-}" ]]; then printf '%s' "$2"; else printf '\033[%sm%s\033[0m' "$1" "$2"; fi
}

#######################################
# Print usage information.
# Returns:
#   0 if help was shown
#######################################
print_help() {
  cat <<EOF
Usage: $APIHEALTH_SCRIPT_NAME [OPTIONS] URL [URL ...]

Options:
  -h, --help                Show this help message and exit
  -v, --version             Show script version and exit
  -m, --method METHOD       Specify HTTP method (default: GET)
  -e, --expect STATUS       Specify expected HTTP status code (default: 200)
  -H, --header HEADER       Specify HTTP header (can be used multiple times)
  -t, --timeout SECONDS     Specify request timeout in seconds (default: 10)

Examples:
  $APIHEALTH_SCRIPT_NAME https://api.example.com/health
  $APIHEALTH_SCRIPT_NAME -m POST -e 201 https://api.example.com/create
  $APIHEALTH_SCRIPT_NAME -H "Authorization: Bearer token123" https://api.example.com/secure
  $APIHEALTH_SCRIPT_NAME -t 5 https://api.example.com/health
EOF
  return 0
}

#######################################
# Print version information.
# Returns:
#   0 if version was shown
#######################################
print_version() {
  echo "$APIHEALTH_SCRIPT_NAME version $APIHEALTH_VERSION"
  return 0
}

#######################################
# Check if required dependencies are installed.
# Returns:
#   1 if dependencies are missing
#######################################
check_dependencies() {
  if ! command -v curl >/dev/null 2>&1; then
    printf '%b\n' "$(_api_tag 31 "[ERROR]") Required command 'curl' is not installed."
    return 1
  fi
  return 0
}

#######################################
# Check API health/status endpoints.
# Arguments:
#   $1 - URL
#   $2 - HTTP Method
#   $3 - Expected HTTP Status Code
#   $4 - Timeout in seconds
# Returns:
#   0 if health check passed, 1 if failed
#######################################
apihealthealth() {
  local url="$1"
  local method="${2:-$DOTFILES_DEFAULT_METHOD}"
  local expect_status="${3:-$DOTFILES_DEFAULT_EXPECT_STATUS}"
  local timeout="${4:-$DOTFILES_DEFAULT_TIMEOUT}"
  local curl_headers=()

  printf '%b\n' "[INFO] Testing API health: $url"
  printf '%b\n' "[INFO] Method: $method, Expected Status: $expect_status, Timeout: ${timeout}s"

  # Build curl headers array
  if [[ ${#DOTFILES_HEADERS[@]} -gt 0 ]]; then
    for header in "${DOTFILES_HEADERS[@]}"; do
      curl_headers+=(-H "$header")
    done
  fi

  # Perform the HTTP request
  local response
  if [[ ${#curl_headers[@]} -gt 0 ]]; then
    response=$(curl -s -o /dev/null -w "%{http_code}" \
      -X "$method" \
      --connect-timeout 10 \
      --max-time "$timeout" \
      "${curl_headers[@]}" \
      "$url" 2>/dev/null || echo "000")
  else
    response=$(curl -s -o /dev/null -w "%{http_code}" \
      -X "$method" \
      --connect-timeout 10 \
      --max-time "$timeout" \
      "$url" 2>/dev/null || echo "000")
  fi

  if [[ "$response" -eq "$expect_status" ]]; then
    printf '%b\n' "$(_api_tag 32 "[SUCCESS]") API is healthy (Status: $response)"
    return 0
  elif [[ "$response" -eq "000" ]]; then
    printf '%b\n' "$(_api_tag 31 "[ERROR]") API health check failed (No response)"
    return 1
  else
    printf '%b\n' "$(_api_tag 31 "[ERROR]") API health check failed (Status: $response)"
    return 1
  fi
}

#######################################
# Check the value given to an option.
# Arguments:
#   $1 - Long option name
#   $2 - Value
# Returns:
#   0 if the option can take it, 1 if not
#######################################
_apihealth_check_value() {
  if [[ -z "$2" || "$2" =~ ^- ]]; then
    printf '%b\n' "$(_api_tag 31 "[ERROR]") $1 requires a non-empty option argument."
    return 1
  fi
  case "$1" in
    --header)
      [[ "$2" =~ ^[^:]+:[[:space:]]*[^[:space:]]+.*$ ]] && return 0
      printf '%b\n' "$(_api_tag 31 "[ERROR]") Invalid header format: '$2'. Expected 'Key: Value'"
      return 1
      ;;
    --timeout)
      [[ "$2" =~ ^[0-9]+$ ]] && return 0
      printf '%b\n' "$(_api_tag 31 "[ERROR]") Timeout must be a positive integer."
      return 1
      ;;
  esac
}

#######################################
# Set the variable behind one option that takes a value.
# Arguments:
#   $1 - Option, short or long
#   $2 - Value
# Returns:
#   0 if the value was accepted, 1 if not
#######################################
_apihealth_set_option() {
  case "$1" in
    -m | --method) _apihealth_check_value --method "$2" && METHOD="$2" ;;
    -e | --expect) _apihealth_check_value --expect "$2" && EXPECT_STATUS="$2" ;;
    -H | --header) _apihealth_check_value --header "$2" && DOTFILES_HEADERS+=("$2") ;;
    -t | --timeout) _apihealth_check_value --timeout "$2" && TIMEOUT="$2" ;;
  esac
}

#######################################
# Parse command-line arguments.
# Arguments:
#   Command line arguments
# Returns:
#   0 if parsing successful, 1 if failed, 2 if help or version was shown
#######################################
parse_arguments() {
  # Initialize variables
  METHOD="$DOTFILES_DEFAULT_METHOD"
  EXPECT_STATUS="$DOTFILES_DEFAULT_EXPECT_STATUS"
  TIMEOUT="$DOTFILES_DEFAULT_TIMEOUT"
  URLS=()
  DOTFILES_HEADERS=()

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -h | --help)
        print_help
        return 2
        ;;
      -v | --version)
        print_version
        return 2
        ;;
      -m | --method | -e | --expect | -H | --header | -t | --timeout)
        _apihealth_set_option "$1" "${2:-}" || return 1
        shift 2
        ;;
      -*)
        printf '%b\n' "$(_api_tag 31 "[ERROR]") Unknown option: $1"
        print_help
        return 1
        ;;
      *)
        URLS+=("$1")
        shift
        ;;
    esac
  done

  # Validate URLs provided
  if [[ ${#URLS[@]} -eq 0 ]]; then
    printf '%b\n' "$(_api_tag 31 "[ERROR]") No URLs provided."
    print_help
    return 1
  fi

  return 0
}

#######################################
# Main execution function.
# Arguments:
#   Command line arguments
# Returns:
#   0 if all checks passed, 1 if any failed
#######################################
apihealth_main() {
  if ! check_dependencies; then
    return 1
  fi

  local overall_status=0
  parse_arguments "$@" || overall_status=$?
  case "$overall_status" in
    0) ;;
    2) return 0 ;; # help or the version was asked for, and shown
    *) return 1 ;;
  esac

  for url in "${URLS[@]}"; do
    if ! apihealthealth "$url" "$METHOD" "$EXPECT_STATUS" "$TIMEOUT"; then
      overall_status=1
    fi
    echo "----------------------------------------"
  done

  if [[ "$overall_status" -eq 0 ]]; then
    printf '%b\n' "$(_api_tag 32 "All API health checks passed successfully.")"
  else
    printf '%b\n' "$(_api_tag 31 "Some API health checks failed.")"
  fi

  return "$overall_status"
}

# Define the function for sourcing
apihealth() {
  apihealth_main "$@"
}
