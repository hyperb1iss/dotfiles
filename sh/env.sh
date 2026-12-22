# env.sh
# Environment variables and path configurations
# Shell-agnostic environment setup for both bash and zsh

# Ensure LS_COLORS is set if dircolors exists
# (~/.dircolors is installed by the SilkCircuit installer; minimal boxes
# may not have it, so don't spray errors at every startup)
# Homebrew's coreutils installs GNU dircolors as `gdircolors`, so probe both
# names -- checking only `dircolors` meant LS_COLORS was empty on every macOS
# shell, silently disabling the SilkCircuit ls/completion colours.
if [[ -f ~/.dircolors ]]; then
  if has_command dircolors; then
    eval "$(dircolors -b ~/.dircolors)" || true
  elif has_command gdircolors; then
    eval "$(gdircolors -b ~/.dircolors)" || true
  fi
fi

# Development tool configurations
export USE_CCACHE=1

# GUI terminals inherit launchd's tiny 256-file soft limit on macOS. Raise
# the shell limit before starting watcher-heavy tools such as moon and Next.js.
if is_macos; then
  _desired_open_files=65536
  _current_open_files="$(ulimit -Sn)"
  _hard_open_files="$(ulimit -Hn)"

  if [[ "${_hard_open_files}" != "unlimited" ]] \
    && [[ "${_hard_open_files}" -lt "${_desired_open_files}" ]]; then
    _desired_open_files="${_hard_open_files}"
  fi

  if [[ "${_current_open_files}" != "unlimited" ]] \
    && [[ "${_current_open_files}" -lt "${_desired_open_files}" ]]; then
    ulimit -Sn "${_desired_open_files}" 2> /dev/null || true
  fi

  unset _desired_open_files _current_open_files _hard_open_files
fi

# Resolve ccache rather than hardcoding /usr/bin/ccache, which does not exist
# on Homebrew installs.
if has_command ccache; then
  CCACHE_EXEC="$(command -v ccache)"
  export CCACHE_EXEC
fi

# Development paths
export GOPATH=~/dev/go

# Editor configuration
export VISUAL=nvim
export EDITOR="${VISUAL}"

# Set up bat/batcat aliases based on what's available
if has_command batcat; then
  alias bat="batcat"
elif has_command bat; then
  alias batcat="bat"
fi

# HOSTNAME
if [[ -n "${HOSTNAME:-}" ]]; then
  export HOSTNAME
elif [[ -n "${HOST:-}" ]]; then
  export HOSTNAME="${HOST}"
else
  HOSTNAME=$(hostname)
  export HOSTNAME
fi

# PATH configuration - separate declaration and assignment to avoid masking return values
PATH_COMPONENTS=""
PATH_COMPONENTS+="${HOME}/.cargo/bin:"
PATH_COMPONENTS+="${GOPATH}/bin:"
PATH_COMPONENTS+="${HOME}/.local/bin:"
PATH_COMPONENTS+="${HOME}/bin:"
# Add snap bin if it exists
[[ -d /snap/bin ]] && PATH_COMPONENTS+="/snap/bin:"
PATH_COMPONENTS+="${PATH}"

# Collapse repeated path separators without spawning subprocesses
PATH_TEMP="${PATH_COMPONENTS}"
while [[ "${PATH_TEMP}" == *::* ]]; do
  PATH_TEMP=${PATH_TEMP//::/:}
done
PATH_TEMP=${PATH_TEMP#:}
PATH_TEMP=${PATH_TEMP%:}
export PATH="${PATH_TEMP}"

# FZF configuration handled by sh/fzf.sh — no duplicate here

# Source private environment variables if they exist
# shellcheck source=/home/bliss/dev/dotfiles-private/env/private.sh
safe_source ~/dev/dotfiles-private/env/private.sh

# pnpm global bin
if [[ "$OSTYPE" == "darwin"* ]]; then
  export PNPM_HOME="$HOME/Library/pnpm"
else
  export PNPM_HOME="$HOME/.local/share/pnpm"
fi
case ":$PATH:" in
  *":$PNPM_HOME:"*) ;;
  *) export PATH="$PNPM_HOME:$PATH" ;;
esac

# Podman - set DOCKER_HOST so Docker Compose v2 talks to the Podman socket
if [ -z "$DOCKER_HOST" ] && [ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/podman/podman.sock" ]; then
  export DOCKER_HOST="unix://${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/podman/podman.sock"
fi

# proto - multi-language version manager (last = highest priority, overrides homebrew/pnpm/system)
export PROTO_HOME="$HOME/.proto"
export PATH="$PROTO_HOME/shims:$PROTO_HOME/bin:$PATH"

# claude code
#export CLAUDE_CODE_EFFORT_LEVEL=max
#export CLAUDE_CODE_DISABLE_ADAPTIVE_THINKING=true

# npm global bin — proto shims don't cover `npm install -g` binaries,
# so resolve the active node version's bin dir without spawning node
if [[ -d "$PROTO_HOME/tools/node" ]]; then
  _dotfiles_cache_dir="${XDG_CACHE_HOME:-${HOME}/.cache}/dotfiles"
  _proto_node_cache="${_dotfiles_cache_dir}/proto-node-bin"
  mkdir -p "${_dotfiles_cache_dir}"

  if [[ ! -s "${_proto_node_cache}" ]] \
    || [[ "${PROTO_HOME}/shims/node" -nt "${_proto_node_cache}" ]] \
    || [[ "${PROTO_HOME}/tools/node" -nt "${_proto_node_cache}" ]] \
    || [[ "${PROTO_HOME}/.prototools" -nt "${_proto_node_cache}" ]]; then
    _node_ver="$(proto bin node 2> /dev/null)"
    _node_ver="${_node_ver%/bin/node}"
    if [[ -d "${_node_ver}/bin" ]]; then
      printf '%s\n' "${_node_ver}/bin" > "${_proto_node_cache}"
    else
      : > "${_proto_node_cache}"
    fi
    unset _node_ver
  fi

  if [[ -s "${_proto_node_cache}" ]]; then
    IFS= read -r _proto_node_bin < "${_proto_node_cache}"
    [[ -d "${_proto_node_bin}" ]] && export PATH="${_proto_node_bin}:$PATH"
    unset _proto_node_bin
  fi

  unset _proto_node_cache _dotfiles_cache_dir
fi

# Activate proto for version detection (respects .nvmrc, .prototools, etc.)
if [[ -n "$ZSH_VERSION" ]]; then
  cached_eval proto proto-activate.zsh proto activate zsh
elif [[ -n "$BASH_VERSION" ]]; then
  cached_eval proto proto-activate.bash proto activate bash
fi

# proto's chpwd hook re-exports PATH on every cd. Inside a pinned repo the uv tool
# contributes ~/.local/bin to proto's activated list; on the way out proto strips every
# occurrence of its activated entries, which deletes the base ~/.local/bin added above
# and makes uv tools (sibyl among them) vanish in unpinned directories. Put it back
# after proto has had its say. (proto 0.61.1)
_dotfiles_keep_local_bin() {
  case ":${PATH}:" in
    *":${HOME}/.local/bin:"*) ;;
    *) export PATH="${HOME}/.local/bin:${PATH}" ;;
  esac
}
if [[ -n "$ZSH_VERSION" ]]; then
  typeset -ag chpwd_functions
  case " ${chpwd_functions[*]} " in
    *" _dotfiles_keep_local_bin "*) ;;
    *) chpwd_functions+=(_dotfiles_keep_local_bin) ;;
  esac
elif [[ -n "$BASH_VERSION" ]]; then
  case ";${PROMPT_COMMAND:-};" in
    *";_dotfiles_keep_local_bin;"*) ;;
    # Appended so it runs after proto's hook, which activation prepends.
    *) PROMPT_COMMAND="${PROMPT_COMMAND:+$PROMPT_COMMAND;}_dotfiles_keep_local_bin" ;;
  esac
fi
_dotfiles_keep_local_bin

# Homebrew installs rustup keg-only, so expose its toolchain proxies directly.
if is_macos; then
  if [[ -d /opt/homebrew/opt/rustup/bin ]]; then
    export PATH="/opt/homebrew/opt/rustup/bin:$PATH"
  elif [[ -d /usr/local/opt/rustup/bin ]]; then
    export PATH="/usr/local/opt/rustup/bin:$PATH"
  fi
fi
