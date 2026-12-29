# shellcheck shell=bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# Description:
#   Configuration file for Python development environment, including aliases,
#   environment variables, and utility functions for common Python tasks.
#
################################################################################

# Environment Variables
export PYTHONIOENCODING='UTF-8'          # Set UTF-8 encoding for Python I/O
export PYTHONUTF8=1                      # Enable UTF-8 mode for Python
export PYTHONDONTWRITEBYTECODE=1         # Prevent Python from writing .pyc files
export PYTHONUNBUFFERED=1                # Force Python output to be unbuffered
export PYENV_VIRTUALENV_DISABLE_PROMPT=1 # Disable virtualenv prompt modification

# Frameworks and Applications
# uv (Modern Python Package Manager)
if command -v uv &>/dev/null; then
  alias uva='uv add'
  alias uvc='uv pip compile'
  alias uvi='uv init'
  alias uvl='uv lock'
  alias uvp='uv pip'
  alias uvpi='uv pip install'
  alias uvra='uv run --all'
  alias uvr='uv run'
  alias uvsa='source .venv/bin/activate'
  alias uvs='uv sync'
  alias uvt='uv tree'
  alias uvv='uv venv'
fi

# Add Python 3.12 or the Homebrew Python to PATH
if command -v /opt/homebrew/bin/python3 >/dev/null; then
  export PATH="/opt/homebrew/bin:${PATH}"
elif command -v /Library/Frameworks/Python.framework/Versions/3.12/bin/python3 >/dev/null; then
  export PATH="/Library/Frameworks/Python.framework/Versions/3.12/bin:${PATH}"
fi

if command -v 'python3' >/dev/null; then
  # Python Version Management
  python() {
    command python3 "$@"
  }

  pip() {
    command pip3 "$@"
  }

  # Basic Python Commands
  alias py='python'                                      # Quick Python access
  ! command -v ipython >/dev/null || alias ipy='ipython' # Interactive Python shell
  alias pyv='python --version'                           # Show Python version
  alias pydoc='python -m pydoc'                          # Python documentation

  # Package Management
  alias pipi='pip install'                     # Install packages
  alias pipl='pip list'                        # List installed packages
  alias pipup='pip install --upgrade'          # Upgrade packages
  alias pipun='pip uninstall -y'               # Uninstall packages
  alias pipf='pip freeze'                      # Show frozen requirements
  alias pipr='pip install -r'                  # Install from requirements
  alias pipout='pip freeze > requirements.txt' # Save requirements

  # Development Tools
  ! command -v autopep8 >/dev/null || alias pep8='autopep8' # Code formatting
  ! command -v pylint >/dev/null || alias lint='pylint'     # Code linting
  # As a module of the Python in use, unless the program itself is there: mise,
  # uv and pipx install it without a module that python could run.
  for _py_tool in black mypy pytest ruff; do
    # shellcheck disable=SC2139 # the name is filled in now, before it is unset
    command -v "$_py_tool" >/dev/null || alias "$_py_tool=python -m $_py_tool"
  done
  unset _py_tool
  alias rf='ruff check --fix' # Ruff auto-fix lint pass
  alias rfmt='ruff format'    # Ruff formatter

  # Testing
  alias pytestv='pytest -v'           # Verbose test output
  alias pytestc='pytest --cov'        # Test coverage
  alias unittest='python -m unittest' # Run unittest

  # Virtual Environment Management
  alias venv='python -m venv'                  # Create virtual environment
  alias mkvenv='python -m venv .venv'          # Create .venv in current directory
  alias mkvenvlocal='python -m venv ./venv'    # Create ./venv in current directory
  alias venva='source ./.venv/bin/activate'    # Activate .venv
  alias venvlocal='source ./venv/bin/activate' # Activate ./venv
  alias deact='deactivate'                     # Deactivate venv
  alias rmvenv='rm -rf ./venv'                 # Remove venv

  # Cleanup
  alias rmpyc="find . -type f -name '*.pyc' -delete"                                                   # Remove .pyc files
  alias rmpyo="find . -type f -name '*.pyo' -delete"                                                   # Remove .pyo files
  alias rmpyall="find . -type f -name '*.py[cod]' -delete && find . -type d -name __pycache__ -delete" # Remove all

  # Utility Functions
  python_speed() {
    if [[ $# -eq 0 ]]; then
      echo "Usage: python_speed 'Python code here'"
      return 1
    fi
    python -m timeit -s "$1"
  }

  python_profile() {
    if [[ $# -eq 0 ]]; then
      echo "Usage: python_profile script.py"
      return 1
    fi
    python -m cProfile "$1"
  }

  python_debug() {
    if [[ $# -eq 0 ]]; then
      echo "Usage: python_debug script.py"
      return 1
    fi
    python -m pdb "$1"
  }

  # python_serve [PORT] [--network]: this folder as a web page, for this
  # computer only. --network lets every computer on the network read it.
  python_serve() {
    local port=8000 address=127.0.0.1 word
    for word in "$@"; do
      case "$word" in
        --network) address=0.0.0.0 ;;
        "" | *[!0-9]*)
          echo "Usage: python_serve [PORT] [--network]"
          return 1
          ;;
        *) port="$word" ;;
      esac
    done
    if [[ "$address" == 0.0.0.0 ]]; then
      # The address others reach this computer at; asking sends nothing.
      word="$(python3 -c 'import socket
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.connect(("192.0.2.1", 9))
print(s.getsockname()[0])' 2>/dev/null)" || word="$(uname -n)"
      echo "http://$word:$port: everybody on this network can read the files in $PWD. Press Ctrl-C to stop."
    fi
    python3 -m http.server --bind "$address" "$port"
  }

  # Project Templates
  python_new_project() {
    if [[ $# -eq 0 ]]; then
      echo "Usage: python_new_project project_name"
      return 1
    fi
    local project_name="$1"
    mkdir -p "$project_name"/{src,tests,docs}
    touch "$project_name/README.md"
    touch "$project_name/requirements.txt"
    touch "$project_name/setup.py"
    touch "$project_name/src/__init__.py"
    touch "$project_name/tests/__init__.py"
    echo "Created new Python project structure in ./$project_name"
  }

  # Environment Information
  python_info() {
    echo "Python Version:"
    python --version
    printf '%b\n' "\nPip Version:"
    pip --version
    printf '%b\n' "\nVirtual Environment:"
    if [[ -n "$VIRTUAL_ENV" ]]; then
      echo "Active: $VIRTUAL_ENV"
    else
      echo "None active"
    fi
    printf '%b\n' "\nInstalled Packages:"
    pip list
  }
fi
