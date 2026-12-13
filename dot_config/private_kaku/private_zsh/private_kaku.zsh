# Kaku Zsh Integration - DO NOT EDIT MANUALLY
# This file is managed by Kaku.app. Any changes may be overwritten.

export KAKU_ZSH_DIR="$HOME/.config/kaku/zsh"

# Add Kaku managed bin to PATH (kaku wrapper and user tools)
export PATH="$KAKU_ZSH_DIR/bin:$PATH"

# Which shells count as "inside Kaku". TERM_PROGRAM alone is not enough: tmux
# rewrites it to "tmux", so a tmux session started from Kaku lost the prompt
# and Smart Tab. KAKU_SESSION is exported in a Kaku shell and inherited by
# that tmux server. Any other terminal sets its own TERM_PROGRAM, so a value
# that leaked through (VS Code launched from Kaku) is dropped here (#503).
if [[ "${TERM_PROGRAM:-}" == "Kaku" ]]; then
    export KAKU_SESSION=1
elif [[ -z "${TMUX:-}" ]]; then
    unset KAKU_SESSION
fi
_kaku_in_kaku=0
if [[ "${TERM_PROGRAM:-}" == "Kaku" ]] || [[ -n "${TMUX:-}" && -n "${KAKU_SESSION:-}" ]]; then
    _kaku_in_kaku=1
fi

# Initialize Starship inside Kaku by default. The managed file is sourced by
# every zsh so PATH and shared helpers remain available in IDE and system
# terminals. KAKU_PROMPT_EVERYWHERE=1 opts the prompt into all of them, for
# people who use Kaku's Starship as their one prompt (#503).
if { (( _kaku_in_kaku )) || [[ -n "${KAKU_PROMPT_EVERYWHERE:-}" ]]; } && command -v starship &> /dev/null; then
    # Cache the full starship init script. Plain `starship init zsh` forks
    # starship on every new shell (twice: the stub it prints re-runs
    # `starship init zsh --print-full-init`), and that fork+exec is the
    # largest fixed cost of shell startup. The cache key (binary path +
    # mtime) is recorded on the first line, so upgrading or relocating
    # starship refreshes the cache automatically.
    _kaku_starship_init_ok=0
    _kaku_starship_cache="$KAKU_ZSH_DIR/cache/starship-init.zsh"
    _kaku_starship_key=""
    if zmodload -F zsh/stat b:zstat 2>/dev/null; then
        typeset -a _kaku_starship_stat
        if zstat -A _kaku_starship_stat +mtime -- "${commands[starship]}" 2>/dev/null; then
            _kaku_starship_key="# ${commands[starship]} ${_kaku_starship_stat[1]}"
        fi
        unset _kaku_starship_stat
    fi
    if [[ -n "$_kaku_starship_key" && -r "$_kaku_starship_cache" ]]; then
        _kaku_starship_cache_key=""
        IFS= read -r _kaku_starship_cache_key < "$_kaku_starship_cache" 2>/dev/null
        if [[ "$_kaku_starship_cache_key" == "$_kaku_starship_key" ]]; then
            builtin source "$_kaku_starship_cache"
            _kaku_starship_init_ok=1
        fi
        unset _kaku_starship_cache_key
    fi
    if (( ! _kaku_starship_init_ok )); then
        _kaku_starship_init="$(starship init zsh --print-full-init)"
        if [[ -n "$_kaku_starship_init" ]]; then
            eval "$_kaku_starship_init"
            if [[ -n "$_kaku_starship_key" ]]; then
                # Write via a per-pid temp file and rename so two shells
                # starting concurrently can't interleave into a truncated
                # cache that later shells would keep sourcing.
                command mkdir -p "${_kaku_starship_cache:h}" 2>/dev/null
                if {
                    builtin print -r -- "$_kaku_starship_key"
                    builtin print -r -- "$_kaku_starship_init"
                } >| "${_kaku_starship_cache}.$$" 2>/dev/null; then
                    command mv -f "${_kaku_starship_cache}.$$" "$_kaku_starship_cache" 2>/dev/null                         || command rm -f "${_kaku_starship_cache}.$$" 2>/dev/null
                fi
            fi
        else
            # Fall back to the stock two-stage init if --print-full-init
            # unexpectedly produced nothing.
            eval "$(starship init zsh)"
        fi
        unset _kaku_starship_init
    fi
    unset _kaku_starship_init_ok _kaku_starship_cache _kaku_starship_key

    # Kaku workaround: Fix Zsh + Starship bug where Ctrl-C prints the literal RPROMPT string.
    # When Zsh receives SIGINT during prompt evaluation, it aborts the command
    # substitution and prints the literal $(starship...) string. Pre-evaluating
    # the right prompt in precmd avoids this entirely.
    _kaku_render_starship_rprompt() {
        command starship prompt --right             --terminal-width="${COLUMNS:-}"             --keymap="${KEYMAP:-}"             --status="${STARSHIP_CMD_STATUS:-}"             --pipestatus="${STARSHIP_PIPE_STATUS[*]:-}"             --cmd-duration="${STARSHIP_DURATION:-}"             --jobs="${STARSHIP_JOBS_COUNT:-0}" 2>/dev/null
    }

    _kaku_fix_starship_rprompt() {
        # Check if RPROMPT currently holds a dynamic starship command
        if [[ "${RPROMPT:-}" == *'$('*'starship'*'prompt --right'* ]]; then
            # Capture it and save it as our template
            _kaku_starship_rprompt_cmd="$RPROMPT"
        fi

        # If we have a saved starship command template, we should evaluate it.
        # BUT we only overwrite RPROMPT if RPROMPT is exactly what we set it to last time,
        # or if it is the original starship command itself.
        # If the user sets RPROMPT="foo", we leave it alone.
        if [[ -n "${_kaku_starship_rprompt_cmd:-}" ]]; then
            if [[ "${RPROMPT:-}" == "${_kaku_starship_rprompt_cmd}" ]] || [[ "${RPROMPT:-}" == "${_kaku_last_injected_rprompt:-}" ]]; then
                local evaled
                if [[ "${_kaku_starship_rprompt_cmd}" == *starship*'prompt --right'* ]]; then
                    evaled="$(_kaku_render_starship_rprompt)"
                else
                    local cmd="${_kaku_starship_rprompt_cmd}"
                    # Avoid zsh pattern parsing here; strip a literal $(
                    # prefix and trailing ) via slicing instead.
                    if [[ "${cmd[1]}" == '$' && "${cmd[2]}" == '(' && "${cmd[-1]}" == ')' ]]; then
                        cmd="${cmd[3,-2]}"
                    fi
                    evaled="$(eval "$cmd" 2>/dev/null)"
                fi
                RPROMPT="$evaled"
                _kaku_last_injected_rprompt="$evaled"
            fi
        fi
    }
    if [[ ${precmd_functions[(Ie)_kaku_fix_starship_rprompt]} -eq 0 ]]; then
        precmd_functions+=(_kaku_fix_starship_rprompt)
    fi
fi

# Enable color output for ls
export CLICOLOR=1
export LSCOLORS="gxfxcxdxbxegedabagacad"

# Smart History Configuration
HISTSIZE="${HISTSIZE:-50000}"
SAVEHIST="${SAVEHIST:-50000}"
if [[ -z "${HISTFILE:-}" ]]; then
    HISTFILE="${ZDOTDIR:-$HOME}/.zsh_history"
fi
setopt HIST_IGNORE_ALL_DUPS      # Remove older duplicate when new entry is added
setopt HIST_FIND_NO_DUPS         # Do not display duplicates when searching history
setopt HIST_REDUCE_BLANKS        # Remove blank lines from history
setopt HIST_IGNORE_SPACE         # Skip commands that start with a space
setopt SHARE_HISTORY             # Share history between all sessions
setopt APPEND_HISTORY            # Append history to the history file (no overwriting)
setopt INC_APPEND_HISTORY        # Write each command to history file immediately
setopt EXTENDED_HISTORY          # Include timestamps in saved history

# Set default Zsh options
setopt interactive_comments
bindkey -e

# Prefix history search on Up/Down (e.g. type "curl" then press Up)
# This is shell behavior, not terminal behavior, so Kaku configures it here.
# Skip if an external history navigator (atuin, mcfly, etc.) already owns the
# Up key. After "bindkey -e" the emacs default for ^[[A is "up-line-or-history";
# any other value means a third-party tool has already claimed it.
if [[ "$(bindkey -M emacs '^[[A' 2>/dev/null)" == *"up-line-or-history"* ]]; then
    autoload -U up-line-or-beginning-search down-line-or-beginning-search
    zle -N up-line-or-beginning-search
    zle -N down-line-or-beginning-search
    zmodload zsh/terminfo 2>/dev/null || true
    for _kaku_keymap in emacs viins; do
        [[ -n "${terminfo[kcuu1]:-}" ]] && bindkey -M "$_kaku_keymap" "${terminfo[kcuu1]}" up-line-or-beginning-search
        [[ -n "${terminfo[kcud1]:-}" ]] && bindkey -M "$_kaku_keymap" "${terminfo[kcud1]}" down-line-or-beginning-search
        bindkey -M "$_kaku_keymap" '^[[A' up-line-or-beginning-search
        bindkey -M "$_kaku_keymap" '^[[B' down-line-or-beginning-search
        bindkey -M "$_kaku_keymap" '^[OA' up-line-or-beginning-search
        bindkey -M "$_kaku_keymap" '^[OB' down-line-or-beginning-search
    done
    unset _kaku_keymap
fi

# Kaku line-selection widgets for modified arrows in prompt editing.
_kaku_select_left_char() {
    emulate -L zsh
    if (( ! REGION_ACTIVE )); then
        zle set-mark-command
    fi
    zle backward-char
}
_kaku_select_right_char() {
    emulate -L zsh
    if (( ! REGION_ACTIVE )); then
        zle set-mark-command
    fi
    zle forward-char
}
_kaku_select_line_start() {
    emulate -L zsh
    if (( ! REGION_ACTIVE )); then
        zle set-mark-command
    fi
    zle beginning-of-line
}
_kaku_select_line_end() {
    emulate -L zsh
    if (( ! REGION_ACTIVE )); then
        zle set-mark-command
    fi
    zle end-of-line
}
_kaku_has_active_region() {
    emulate -L zsh
    # Require both an active region flag and a non-empty span. Either one can
    # be stale on its own and would cause false-positive kill-region deletes.
    (( REGION_ACTIVE && MARK != CURSOR ))
}
_kaku_deactivate_region() {
    emulate -L zsh
    if ! _kaku_has_active_region; then
        return 1
    fi
    if (( ${+widgets[deactivate-region]} )); then
        zle deactivate-region
    else
        MARK=$CURSOR
        REGION_ACTIVE=0
        zle redisplay
    fi
    return 0
}
# Unconditional region deactivation helper (not bound to any key; called from
# _kaku_mv_* widgets below). Unlike _kaku_deactivate_region this always clears
# REGION_ACTIVE without checking MARK vs CURSOR, ensuring stale region flags
# are removed even when the selection span is empty.
_kaku_force_deactivate_region() {
    emulate -L zsh
    (( ! REGION_ACTIVE )) && return
    if (( ${+widgets[deactivate-region]} )); then
        zle deactivate-region
    else
        REGION_ACTIVE=0
        MARK=$CURSOR
        zle redisplay
    fi
}
# Movement widgets that auto-deactivate any active region before moving.
# The Kaku GUI sends ^B/^F/^A/^E when collapsing a selection with a plain or
# Cmd+arrow key; these wrappers ensure zsh clears REGION_ACTIVE in the same
# keystroke, preventing spurious region-extension or stale region highlights.
_kaku_mv_backward_char() {
    emulate -L zsh
    _kaku_force_deactivate_region
    zle backward-char
}
_kaku_mv_forward_char() {
    emulate -L zsh
    _kaku_force_deactivate_region
    zle forward-char
}
_kaku_mv_beginning_of_line() {
    emulate -L zsh
    _kaku_force_deactivate_region
    zle beginning-of-line
}
_kaku_mv_end_of_line() {
    emulate -L zsh
    _kaku_force_deactivate_region
    zle end-of-line
}
zle -N _kaku_mv_backward_char
zle -N _kaku_mv_forward_char
zle -N _kaku_mv_beginning_of_line
zle -N _kaku_mv_end_of_line
zle -N _kaku_select_left_char
zle -N _kaku_select_right_char
zle -N _kaku_select_line_start
zle -N _kaku_select_line_end

# Terminal-assisted selection shortcuts (Kaku GUI sends these directly).
_kaku_cmd_a_select_all() {
    emulate -L zsh
    # Move to beginning first so MARK is anchored there, then extend to end.
    # If set-mark-command were called first, MARK would be at the current cursor
    # position and only the text after it would be selected.
    zle beginning-of-line
    zle set-mark-command
    zle end-of-line
}
_kaku_cmd_shift_left() {
    emulate -L zsh
    zle set-mark-command
    zle beginning-of-line
}
_kaku_cmd_shift_right() {
    emulate -L zsh
    zle set-mark-command
    zle end-of-line
}
zle -N _kaku_cmd_a_select_all
zle -N _kaku_cmd_shift_left
zle -N _kaku_cmd_shift_right

# Cancel selection without moving cursor (ESC key in Kaku GUI).
_kaku_cancel_selection() {
    emulate -L zsh
    _kaku_force_deactivate_region
}
zle -N _kaku_cancel_selection

# Shift+Left/Right: char expand; Shift+Home/End: to line boundary.
bindkey '^[[1;2D' _kaku_select_left_char
bindkey '^[[1;2C' _kaku_select_right_char
bindkey '^[[1;2H' _kaku_select_line_start
bindkey '^[[1;2F' _kaku_select_line_end

# Terminal-assisted selection shortcuts (distinct CSI sequences from Kaku GUI).
bindkey '^[[990~' _kaku_cmd_a_select_all
bindkey '^[[991~' _kaku_cmd_shift_left
bindkey '^[[992~' _kaku_cmd_shift_right
bindkey '^[[995~' _kaku_cancel_selection

# Emacs movement keys wrapped to auto-deactivate any active region.
# ^B/^F/^A/^E are sent by the Kaku GUI when collapsing a selection with a
# plain or Cmd+arrow key. Wrapping them (rather than using a custom CSI escape)
# avoids stray characters if the sequence is received in an unexpected context.
bindkey '^B' _kaku_mv_backward_char
bindkey '^F' _kaku_mv_forward_char
bindkey '^A' _kaku_mv_beginning_of_line
bindkey '^E' _kaku_mv_end_of_line

# Bind delete keys to native zsh widgets. The Kaku GUI handles selection-aware
# deletion directly (sending kill sequences via line_editor_selection), so the
# shell side does not need a wrapper here.
bindkey '^?' backward-delete-char
bindkey '^H' backward-delete-char
bindkey '^[[3~' delete-char
# Cmd+Backspace sends ^U via the default Kaku key binding. zsh emacs mode
# defaults ^U to kill-whole-line, which also deletes text after the cursor;
# backward-kill-line matches macOS/readline delete-to-line-start behavior.
bindkey '^U' backward-kill-line
bindkey '^G' send-break

# Directory Navigation Options
setopt auto_cd
setopt auto_pushd
setopt pushd_ignore_dups
setopt pushdminus

# Common Aliases (Intuitive defaults)
alias ll='ls -lhF'   # Detailed list (human-readable sizes, no hidden files)
alias la='ls -lAhF'  # List all (including hidden, except . and ..)
alias l='ls -CF'     # Compact list

# Directory Navigation
alias ...='../..'
alias ....='../../..'
alias .....='../../../..'
alias ......='../../../../..'

alias md='mkdir -p'
alias rd=rmdir

# Grep Colors
alias grep='grep --color=auto'
alias egrep='grep -E --color=auto'
alias fgrep='grep -F --color=auto'

# Common Git Aliases (The Essentials)
# Only alias 'g' to 'git' when 'g' is not already an installed command, function, or alias
# (e.g. the Go version manager 'g').
if ! (( $+commands[g] || $+functions[g] || $+aliases[g] )); then
    alias g='git'
fi
alias ga='git add'
alias gaa='git add --all'
alias gb='git branch'
alias gbd='git branch -d'
alias gc='git commit -v'
alias gcmsg='git commit -m'
alias gco='git checkout'
alias gcb='git checkout -b'
alias gd='git diff'
alias gds='git diff --staged'
alias gf='git fetch'
alias gl='git pull'
alias gp='git push'
alias gst='git status'
alias gss='git status -s'
alias glo='git log --oneline --decorate'
alias glg='git log --stat'
alias glgp='git log --stat -p'

# yazi launcher - cd into the directory yazi is in when you exit.
'y'() {
    emulate -L zsh
    setopt local_options no_sh_word_split

    local yazi_cmd="$KAKU_ZSH_DIR/bin/yazi"
    if [[ ! -x "$yazi_cmd" ]]; then
        yazi_cmd="$(command -v yazi 2>/dev/null || true)"
    fi

    if [[ -z "$yazi_cmd" ]]; then
        echo "yazi not found. Install it with: brew install yazi"
        return 127
    fi

    local tmp cwd
    tmp="$(mktemp -t 'yazi-cwd.XXXXXX')"
    "$yazi_cmd" "$@" --cwd-file="$tmp"
    if cwd="$(command cat -- "$tmp")" && [[ -n "$cwd" && "$cwd" != "$PWD" ]]; then
        builtin cd -- "$cwd"
    fi
    rm -f -- "$tmp"
}

# k - AI chat CLI bundled with Kaku.
'k'() {
    emulate -L zsh
    local k_cmd
    for _candidate in         "${KAKU_ZSH_DIR:+$KAKU_ZSH_DIR/../../MacOS/k}"         "$HOME/Applications/Kaku.app/Contents/MacOS/k"         "/Applications/Kaku.app/Contents/MacOS/k"; do
        if [[ -x "$_candidate" ]]; then
            k_cmd="$_candidate"
            break
        fi
    done
    if [[ -z "$k_cmd" ]]; then
        echo "k: Kaku app not found. Install Kaku from https://github.com/tw93/Kaku"
        return 127
    fi
    "$k_cmd" "$@"
}

# Load Plugins (Performance Optimized)

# Load zsh-completions into fpath before compinit.
# If the user already added this path, do not duplicate it.
if [[ -d "$KAKU_ZSH_DIR/plugins/zsh-completions/src" ]] && (( ${fpath[(Ie)$KAKU_ZSH_DIR/plugins/zsh-completions/src]} == 0 )); then
    fpath=("$KAKU_ZSH_DIR/plugins/zsh-completions/src" $fpath)
fi

# Optimized compinit:
# - If completion system is already initialized by user config/plugin manager, skip.
# - Otherwise use cache and only rebuild when needed.
autoload -Uz compinit
# The (#q...) age test needs EXTENDED_GLOB; without it the test is always
# true and every shell rebuilds. Scope the option so it does not leak.
_kaku_zcompdump_stale() {
    setopt local_options extended_glob
    [[ -n "${ZDOTDIR:-$HOME}/.zcompdump"(#qN.mh+24) ]]
}
if ! (( ${+functions[_main_complete]} )) || ! (( ${+_comps} )); then
    if _kaku_zcompdump_stale; then
        # Recheck after 24 hours. An unchanged dump keeps its old mtime,
        # so mark a successful check to use the cache in the next shell.
        compinit && touch "${ZDOTDIR:-$HOME}/.zcompdump"
    else
        # Load from cache (much faster)
        compinit -C
    fi
fi

_kaku_has_jump_provider() {
    (( ${+functions[z]} ))         || (( ${+functions[zshz]} ))         || (( ${+functions[__zoxide_z]} ))         || (( ${+functions[_zoxide_z]} ))
}

# Load zsh-z (smart directory jumping) if not already provided by user config.
if [[ -f "$KAKU_ZSH_DIR/plugins/zsh-z/zsh-z.plugin.zsh" ]] && ! _kaku_has_jump_provider; then
    # Default to smart case matching so `z kaku` prefers `Kaku` over lowercase
    # path entries. Users can still override this in their own shell config.
    : "${ZSHZ_CASE:=smart}"
    export ZSHZ_CASE
    source "$KAKU_ZSH_DIR/plugins/zsh-z/zsh-z.plugin.zsh"
fi
unset -f _kaku_has_jump_provider 2>/dev/null

# cd + Tab falls back to zsh-z frecency history when filesystem completion
# has no match. Delegate ranking to zshz --complete so behavior stays aligned
# with the plugin (frecency ordering, smart-case, future plugin changes).
if (( ${+functions[zshz]} )); then
    _kaku_cd_history_complete() {
        emulate -L zsh
        setopt extended_glob no_sh_word_split

        _cd
        local ret=$?
        local nmatches="${compstate[nmatches]:-0}"
        if (( nmatches > 0 )); then
            return $ret
        fi

        local token="${PREFIX:-}"
        [[ -n "$token" ]] || return $ret
        [[ "$token" != -* ]] || return $ret

        (( ${+functions[zshz]} )) || return $ret

        local -a matches
        local match
        while IFS= read -r match; do
            [[ -n "$match" ]] || continue
            matches+=("$match")
        done < <(zshz --complete -- "$token" 2>/dev/null)

        (( ${#matches[@]} )) || return $ret

        compadd -Q -U -X "zsh-z history dirs" -- "${matches[@]}"
        return 0
    }

    if (( ${+functions[compdef]} )); then
        compdef _kaku_cd_history_complete cd
    fi
fi

# Detect if any autosuggest system is already active (e.g., Kiro CLI, Fig, etc.)
# These systems wrap zle widgets with names containing "autosuggest", which would
# conflict with zsh-autosuggestions and cause FUNCNEST recursion errors.
_kaku_has_autosuggest_system() {
    local w
    for w in ${(k)widgets}; do
        case "${w:l}" in
            autosuggest-*) continue ;;  # zsh-autosuggestions' own widgets
            *autosuggest*) return 0 ;;  # third-party (Kiro CLI, Fig, etc.)
        esac
    done
    return 1
}

typeset -g _kaku_autosuggest_cli_provider=""
typeset -g _kaku_external_autosuggest_provider=0

if _kaku_has_autosuggest_system; then
    _kaku_external_autosuggest_provider=1
fi

# Load zsh-autosuggestions only if:
# 1. User config has not loaded it yet (_zsh_autosuggest_start not defined)
# 2. No other autosuggest system is active (to avoid widget wrapping conflicts)
if ! (( ${+functions[_zsh_autosuggest_start]} )) && [[ "${_kaku_external_autosuggest_provider:-0}" != "1" ]] && [[ -f "$KAKU_ZSH_DIR/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh" ]]; then
    source "$KAKU_ZSH_DIR/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh"
fi
unset -f _kaku_has_autosuggest_system 2>/dev/null

# Smart Tab behavior:
# - Use completion while typing arguments/path-like tokens
# - When Kaku sets KAKU_TAB_ACCEPT_SUGGEST_FIRST=1, accept a visible
#   autosuggestion before falling back to completion
# - Without KAKU_TAB_ACCEPT_SUGGEST_FIRST, prefer completion so Tab reveals
#   candidates instead of accepting recent-history suggestions
# - Only claim Tab inside Kaku sessions unless explicitly disabled
if [[ -z "${KAKU_SMART_TAB_DISABLE:-}" ]] && (( _kaku_in_kaku )); then
    _kaku_tab_widget() {
        emulate -L zsh

        local has_suggestion=0
        local prefer_suggestion_first=0

        if [[ "${KAKU_TAB_ACCEPT_SUGGEST_FIRST:-0}" == "1" ]]; then
            prefer_suggestion_first=1
        fi

        # When Kaku defers autosuggestions to an external provider, keep Tab
        # as completion-only to avoid widget recursion.
        if [[ "${_kaku_external_autosuggest_provider:-0}" != "1" ]] && (( ${+widgets[autosuggest-accept]} )) && [[ -n "${POSTDISPLAY:-}" ]]; then
            has_suggestion=1
        fi

        # Use completion while typing arguments (e.g. 'vim READ<Tab>')
        # and for path-like command tokens ('./scr<Tab>').
        local lbuf="${LBUFFER}"
        local trimmed="${lbuf#${lbuf%%[![:space:]]*}}"
        local current_token="${lbuf##*[[:space:]]}"

        if [[ -z "$trimmed" || "$trimmed" == *[[:space:]]* || "$current_token" == */* ]]; then
            zle expand-or-complete
            return
        fi

        if (( has_suggestion )) && (( prefer_suggestion_first )); then
            zle autosuggest-accept
        else
            zle expand-or-complete
        fi
    }
    zle -N _kaku_tab_widget
    bindkey '^I' _kaku_tab_widget
fi

# Defer fast-syntax-highlighting to first prompt (~40ms saved at startup)
# This plugin must be loaded LAST, and we delay it for faster shell startup.
# If user config already loaded it, skip to avoid overriding user settings.
if ! (( ${+functions[_zsh_highlight]} )) && [[ -f "$KAKU_ZSH_DIR/plugins/fast-syntax-highlighting/fast-syntax-highlighting.plugin.zsh" ]]; then
    # Defer loading until first prompt display
    fast_syntax_highlighting_defer() {
        # On its first load the plugin fetches share/free_theme.zsh from
        # GitHub's master branch with a curl that has no timeout, to source
        # it later as its secondary theme. Where raw.githubusercontent.com
        # is unreachable, the first shell hung for minutes and ran nothing
        # typed into it. Put the bundled copy of that file where the plugin
        # looks, resolving its work directory the way it does, so it never
        # goes to the network.
        local kaku_fsh_plugin="$KAKU_ZSH_DIR/plugins/fast-syntax-highlighting"
        local kaku_fsh_work="${FAST_WORK_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/fast-syntax-highlighting}"
        kaku_fsh_work="${~kaku_fsh_work}"
        if [[ ! -w "$kaku_fsh_work" ]]; then
            kaku_fsh_work="${XDG_CACHE_HOME:-$HOME/.cache}/fsh"
            command mkdir -p "$kaku_fsh_work" 2>/dev/null
        fi
        if [[ ! -e "$kaku_fsh_work/secondary_theme.zsh" ]]; then
            command cp "$kaku_fsh_plugin/share/free_theme.zsh" "$kaku_fsh_work/secondary_theme.zsh" 2>/dev/null \
                || : > "$kaku_fsh_work/secondary_theme.zsh"
        fi

        source "$kaku_fsh_plugin/fast-syntax-highlighting.plugin.zsh"

        # Override comment color: fsh default (fg=8) is invisible on dark backgrounds.
        typeset -gA FAST_HIGHLIGHT_STYLES
        FAST_HIGHLIGHT_STYLES[comment]='fg=249'

        # Drop the underline on existing-directory paths: fsh default for
        # path-to-dir is fg=magenta,underline, and that underline stacks with
        # Kaku's hyperlink hover underline into a confusing double line. Keep
        # the magenta color so a valid directory still reads as a path.
        FAST_HIGHLIGHT_STYLES[path-to-dir]='fg=magenta'

        # Disable FSH git chroma: its ZLE hook runs git subprocesses synchronously
        # on every keystroke while typing refs like "git checkout <branch>" (#647).
        # General command/option/path highlighting remains active.
        unset 'FAST_HIGHLIGHT[chroma-git]'

        # Remove this hook after first run
        precmd_functions=("${precmd_functions[@]:#fast_syntax_highlighting_defer}")
    }

    # Hook into precmd (runs before prompt is displayed)
    precmd_functions+=(fast_syntax_highlighting_defer)
fi

# Recover the shell after a TUI or SSH session exits without restoring input
# modes (#551) or the cursor (a Claude Code stopped with Ctrl+C leaves it hidden). Run at the next prompt, never on wake while a TUI is still alive.
# The initial prompt is inside Powerlevel10k's instant-prompt output capture.
# There is nothing to recover until a command has run (#561).
_kaku_mouse_tracking_preexec() {
    _kaku_mouse_tracking_needs_reset=1
}
_kaku_reset_mouse_tracking() {
    if [[ "${_kaku_mouse_tracking_needs_reset:-0}" != "1" ]]; then
        return 0
    fi
    _kaku_mouse_tracking_needs_reset=0
    if [[ "${TERM_PROGRAM:-}" == "Kaku" || ( -n "${TMUX:-}" && -n "${KAKU_SESSION:-}" ) ]]; then
        printf '\033[?1000;1002;1003;1004;1005;1006;1007;1016l\033[?25h'
    fi
    return 0
}
if [[ ${preexec_functions[(Ie)_kaku_mouse_tracking_preexec]} -eq 0 ]]; then
    preexec_functions+=(_kaku_mouse_tracking_preexec)
fi
if [[ ${precmd_functions[(Ie)_kaku_reset_mouse_tracking]} -eq 0 ]]; then
    precmd_functions+=(_kaku_reset_mouse_tracking)
fi

# OSC 133 semantic prompt zones, as the fish integration emits: where each
# prompt starts and where command output begins. Session restore saves the
# history above the current prompt, so a two-line prompt is no longer saved
# half and shown again above the new one. P rather than A: zsh's PROMPT_SP
# has already moved to a fresh line before precmd. Powerlevel10k's instant
# prompt still captures stdout at the first precmd (#561); that prompt stays
# unmarked unless p10k emits its own marks (POWERLEVEL9K_TERM_SHELL_INTEGRATION).
# D carries the exit status of a command that ran, for
# "kaku cli get-text --last-command --json"; an empty Enter sends none.
_kaku_semantic_precmd() {
    local last_status="$?"
    (( ${+__p9k_instant_prompt_active} )) && return 0
    if [[ "${TERM_PROGRAM:-}" == "Kaku" || ( -n "${TMUX:-}" && -n "${KAKU_SESSION:-}" ) ]]; then
        if [[ "${_kaku_semantic_command_ran:-0}" == "1" ]]; then
            printf '\033]133;D;%s\007' "$last_status"
        fi
        printf '\033]133;P;k=i;redraw=1\007'
    fi
    _kaku_semantic_command_ran=0
    return 0
}
_kaku_semantic_preexec() {
    _kaku_semantic_command_ran=1
    if [[ "${TERM_PROGRAM:-}" == "Kaku" || ( -n "${TMUX:-}" && -n "${KAKU_SESSION:-}" ) ]]; then
        printf '\033]133;C\007'
    fi
    return 0
}
if [[ ${precmd_functions[(Ie)_kaku_semantic_precmd]} -eq 0 ]]; then
    precmd_functions+=(_kaku_semantic_precmd)
fi
if [[ ${preexec_functions[(Ie)_kaku_semantic_preexec]} -eq 0 ]]; then
    preexec_functions+=(_kaku_semantic_preexec)
fi
# Powerlevel10k's instant prompt draws the first prompt before any precmd,
# so the hooks above cannot mark it, and a resize right after launch then
# reflows its two-line prompt into stacked copies. p10k marks its own
# prompts, instant prompt included, when asked; a value the user set wins.
if [[ "${TERM_PROGRAM:-}" == "Kaku" || ( -n "${TMUX:-}" && -n "${KAKU_SESSION:-}" ) ]]; then
    (( ${+POWERLEVEL9K_TERM_SHELL_INTEGRATION} )) || typeset -g POWERLEVEL9K_TERM_SHELL_INTEGRATION=true
fi

# Kaku AI fix hooks (error-only):
# - preexec captures the command text
# - precmd captures the previous command exit code
# Lua listens to these user vars and only suggests fixes when exit code != 0.
_kaku_set_user_var() {
    local name="$1"
    local value="$2"

    # Kaku defaults TERM to xterm-256color for SSH compatibility.
    # Use WEZTERM_PANE presence to detect Kaku/WezTerm panes reliably.
    # These guards return 1: a bare return inherits the guard's own success
    # status, which made callers believe the var was emitted and left the
    # zle # widget blocking Enter in non-Kaku terminals (#511).
    if [[ "$TERM" != "kaku" && -z "${WEZTERM_PANE:-}" ]]; then
        return 1
    fi

    if [[ "${WEZTERM_SHELL_SKIP_USER_VARS:-}" == "1" ]]; then
        return 1
    fi

    local encoded=""
    if command -v base64 >/dev/null 2>&1; then
        encoded="$(printf '%s' "$value" | base64)"
    else
        return 1
    fi

    if [[ -n "${TMUX:-}" ]]; then
        printf "\033Ptmux;\033\033]1337;SetUserVar=%s=%s\007\033\\" "$name" "$encoded"
    else
        printf "\033]1337;SetUserVar=%s=%s\007" "$name" "$encoded"
    fi
}

# Authenticate Kaku's privileged control messages so arbitrary PTY output
# cannot trigger local AI requests or reuse the user's assistant credentials.
_kaku_set_ai_user_var() {
    local name="$1"
    local value="$2"
    local capability_file="$HOME/.config/kaku/ai_inline_capability"
    local capability=""

    [[ -r "$capability_file" ]] || return 1
    # read reports EOF as failure when the file lacks a trailing newline,
    # but still fills the variable; accept that case (#511).
    IFS= read -r capability < "$capability_file" || [[ -n "$capability" ]] || return 1
    [[ -n "$capability" ]] || return 1
    _kaku_set_user_var "$name" "${capability}:${value}"
}

# Only emit exit code when a real command was executed.
# Empty Enter should not re-trigger AI suggestions for the previous failure.
typeset -g _kaku_ai_cmd_pending=0

_kaku_ai_preexec() {
    if [[ -n "${KAKU_AUTO_DISABLE:-}" ]]; then
        return
    fi
    _kaku_ai_cmd_pending=1
    _kaku_set_ai_user_var "kaku_last_cmd" "$1" || true
}

_kaku_ai_precmd() {
    local last_exit_code="$?"
    if [[ -n "${KAKU_AUTO_DISABLE:-}" ]]; then
        _kaku_ai_cmd_pending=0
        return 0
    fi
    if [[ "${_kaku_ai_cmd_pending:-0}" != "1" ]]; then
        return 0
    fi
    _kaku_set_ai_user_var "kaku_last_exit_code" "$last_exit_code" || true
    _kaku_ai_cmd_pending=0
}

if [[ ${preexec_functions[(Ie)_kaku_ai_preexec]} -eq 0 ]]; then
    preexec_functions+=(_kaku_ai_preexec)
fi
if [[ ${precmd_functions[(Ie)_kaku_ai_precmd]} -eq 0 ]]; then
    precmd_functions=(_kaku_ai_precmd "${precmd_functions[@]}")
fi

# Cancel AI suggestions when user starts typing (before pressing Enter).
# This prevents AI notices from appearing after the user has already begun
# entering a new command, avoiding interruption.
typeset -g _kaku_ai_cancel_sent=0

_kaku_cancel_ai_on_typing() {
    if [[ "$_kaku_ai_cancel_sent" == "0" && -n "$BUFFER" ]]; then
        _kaku_set_ai_user_var "kaku_user_typing" "1" || true
        _kaku_ai_cancel_sent=1
    fi
}

_kaku_reset_ai_cancel_flag() {
    _kaku_ai_cancel_sent=0
}

autoload -Uz add-zle-hook-widget 2>/dev/null
if (( $+functions[add-zle-hook-widget] )); then
    add-zle-hook-widget line-pre-redraw _kaku_cancel_ai_on_typing
    add-zle-hook-widget line-init _kaku_reset_ai_cancel_flag
fi

# AI generate: intercept Enter on "# query" lines via accept-line widget.
# preexec does not fire for comment-only lines (zsh strips them before execution),
# so we wrap accept-line instead. Registration is deferred to first prompt so it
# runs after zsh-autosuggestions finishes binding its own widgets.
_kaku_ai_waiting=0
_kaku_ai_waiting_ts=0
_kaku_ai_reset_waiting() { _kaku_ai_waiting=0; }
add-zsh-hook precmd _kaku_ai_reset_waiting

_kaku_ai_query_accept_line() {
    # Block repeat Enter only while buffer still shows the # query.
    # Auto-reset after 30 seconds to prevent permanent blocking if Lua side fails.
    if (( _kaku_ai_waiting )); then
        if [[ "${BUFFER[1]}" == '#' ]]; then
            local now=$EPOCHSECONDS
            if (( now - _kaku_ai_waiting_ts > 30 )); then
                _kaku_ai_waiting=0
            else
                return
            fi
        else
            _kaku_ai_waiting=0
        fi
    fi
    # Only intercept a single-line comment (no newlines in buffer)
    if [[ -z "${KAKU_AUTO_DISABLE:-}" && -n "$BUFFER" && "${BUFFER[1]}" == '#' && "$BUFFER" != *$'\n'* ]]; then
        # Prefix variants:
        #   '#? ...'  -> force explain (skip command synthesis)
        #   '## ...'  -> request multiple command candidates as a list
        #   '# ...'   -> default (model classifies the intent)
        local mode="auto"
        local body="${BUFFER:1}"
        if [[ "${body[1]}" == '?' ]]; then
            mode="explain"
            body="${body:1}"
        elif [[ "${body[1]}" == '#' ]]; then
            mode="candidates"
            body="${body:1}"
        fi
        body="${body# }"
        if [[ -n "$body" ]]; then
            print -s -- "${BUFFER}"
            # Identical requests still need a fresh user-var change event.
            if _kaku_set_ai_user_var "kaku_ai_query" "" && _kaku_set_ai_user_var "kaku_ai_query" "[mode:${mode}] ${body}"; then
                _kaku_ai_waiting=1
                _kaku_ai_waiting_ts=$EPOCHSECONDS
                # Keep # query visible; Lua sends \x15 to clear it when result arrives.
                # Do NOT call 'zle reset-prompt' here: it redraws the prompt with
                # BUFFER still set, causing the query line to appear twice.
                POSTDISPLAY=
                return
            fi
        fi
    fi
    POSTDISPLAY=
    zle .accept-line
}

_kaku_ai_query_register_widget() {
    zle -N accept-line _kaku_ai_query_accept_line
    precmd_functions=("${precmd_functions[@]:#_kaku_ai_query_register_widget}")
}
precmd_functions+=(_kaku_ai_query_register_widget)

# Auto-set TERM to xterm-256color for SSH connections when running under kaku,
# since remote hosts typically lack the kaku terminfo entry.
# Also auto-detect 1Password SSH agent and add IdentitiesOnly=yes to prevent
# "Too many authentication failures" caused by 1Password offering all stored keys.
# Set KAKU_SSH_SKIP_1PASSWORD_FIX=1 to disable the 1Password behavior.
# Guard: only define if no existing ssh function is present, so user-defined
# wrappers (e.g. from fzf-ssh, autossh plugins) are not silently replaced.
# The wrapper body must stay self-contained: agent snapshot tools (Claude
# Code and similar) capture the ssh function into shell snapshots but drop
# _-prefixed helpers, so calling one from here leaves a dangling reference
# in snapshot-restored shells (#493).
if (( $+aliases[ssh] )); then
    typeset _kaku_existing_ssh_alias="${aliases[ssh]}"
    function ssh {
        local -a _kaku_alias_words _kaku_ssh_cmd _kaku_ssh_args
        _kaku_alias_words=(${(z)_kaku_existing_ssh_alias})
        # Snapshot-restored shells keep this function but not the alias
        # variable; fall back to plain ssh instead of exec'ing "$1".
        if [[ ${#_kaku_alias_words[@]} -eq 0 ]]; then
            _kaku_ssh_cmd=(command ssh)
            _kaku_ssh_args=("$@")
        elif [[ "${_kaku_alias_words[1]-}" == "ssh" ]]; then
            _kaku_ssh_cmd=(command ssh)
            _kaku_ssh_args=("${(@)_kaku_alias_words[2,-1]}" "$@")
        elif [[ "${_kaku_alias_words[1]-}" == "command" && "${_kaku_alias_words[2]-}" == "ssh" ]]; then
            _kaku_ssh_cmd=(command ssh)
            _kaku_ssh_args=("${(@)_kaku_alias_words[3,-1]}" "$@")
        elif [[ "${_kaku_alias_words[1]-}" == *=* ]]; then
            # Alias starts with VAR=value prefixes (e.g. alias ssh='TERM=xterm ssh');
            # expanded array words are not re-parsed as assignments, so route
            # through env to keep them out of command position.
            _kaku_ssh_cmd=(env "${_kaku_alias_words[@]}")
            _kaku_ssh_args=("$@")
        else
            _kaku_ssh_cmd=("${_kaku_alias_words[@]}")
            _kaku_ssh_args=("$@")
        fi

        local -a extra_opts=()
        if [[ -z "${KAKU_SSH_SKIP_1PASSWORD_FIX-}" ]]; then
            local sock="${SSH_AUTH_SOCK:-}"
            if [[ "$sock" == *1password* || "$sock" == *2BUA8C4S2C* ]]; then
                local has_identitiesonly=false prev="" arg
                for arg in "${_kaku_ssh_args[@]}"; do
                    [[ "$prev" == "-o" && "$arg" == IdentitiesOnly=* ]] && has_identitiesonly=true
                    [[ "$arg" == -oIdentitiesOnly=* ]] && has_identitiesonly=true
                    prev="$arg"
                done
                $has_identitiesonly || extra_opts+=(-o "IdentitiesOnly=yes")
            fi
        fi

        if [[ -z "${KAKU_SSH_SKIP_TERM_FIX-}" && "$TERM" == "kaku" ]]; then
            TERM=xterm-256color "${_kaku_ssh_cmd[@]}" "${extra_opts[@]}" "${_kaku_ssh_args[@]}"
        else
            "${_kaku_ssh_cmd[@]}" "${extra_opts[@]}" "${_kaku_ssh_args[@]}"
        fi
    }
    unalias ssh
elif ! typeset -f ssh > /dev/null 2>&1; then
function ssh {
    local -a extra_opts=()
    if [[ -z "${KAKU_SSH_SKIP_1PASSWORD_FIX-}" ]]; then
        local sock="${SSH_AUTH_SOCK:-}"
        if [[ "$sock" == *1password* || "$sock" == *2BUA8C4S2C* ]]; then
            local has_identitiesonly=false prev="" arg
            for arg in "$@"; do
                [[ "$prev" == "-o" && "$arg" == IdentitiesOnly=* ]] && has_identitiesonly=true
                [[ "$arg" == -oIdentitiesOnly=* ]] && has_identitiesonly=true
                prev="$arg"
            done
            $has_identitiesonly || extra_opts+=(-o "IdentitiesOnly=yes")
        fi
    fi
    if [[ -z "${KAKU_SSH_SKIP_TERM_FIX-}" && "$TERM" == "kaku" ]]; then
        TERM=xterm-256color command ssh "${extra_opts[@]}" "$@"
    else
        command ssh "${extra_opts[@]}" "$@"
    fi
}
fi

# Same TERM fix for mosh: mosh-server inherits TERM on the remote side, so a
# kaku TERM breaks remote rendering exactly like plain ssh would. Guard: keep
# user-defined mosh functions and aliases untouched. Self-contained (#493).
if command -v mosh > /dev/null 2>&1 && ! typeset -f mosh > /dev/null 2>&1 && ! (( $+aliases[mosh] )); then
function mosh {
    if [[ -z "${KAKU_SSH_SKIP_TERM_FIX-}" && "$TERM" == "kaku" ]]; then
        TERM=xterm-256color command mosh "$@"
    else
        command mosh "$@"
    fi
}
fi

# Auto-set TERM to xterm-256color for sudo commands when running under kaku.
# sudo usually resets TERMINFO_DIRS, so root processes (e.g. nano) can fail
# with "unknown terminal type 'kaku'" even though Kaku set TERMINFO_DIRS for the
# user shell. Set KAKU_SUDO_SKIP_TERM_FIX=1 to disable this behavior.
# Guard: only define if no existing sudo function is present.
# If sudo is an alias, zsh expands it during function-definition parsing and
# raises a syntax error ("defining function based on alias"). Unalias first.
if ! typeset -f sudo > /dev/null 2>&1; then
unalias sudo 2>/dev/null || true
function sudo {
    if [[ -z "${KAKU_SUDO_SKIP_TERM_FIX-}" && "$TERM" == "kaku" ]]; then
        TERM=xterm-256color command sudo "$@"
    else
        command sudo "$@"
    fi
}
fi

# Kaku Dark maps ANSI 8 / bright_black to #3A3942, which makes any text rendered
# at fg=8 (the default comment color in fast-syntax-highlighting and
# zsh-syntax-highlighting) invisible. The deferred loader blocks above already
# override the comment color when Kaku itself loaded the plugin, but they are
# skipped when the user pre-loaded their own copy in .zshrc (oh-my-zsh, brew,
# etc.). This one-shot precmd guard reapplies the override after .zshrc has
# fully run, only when the comment style is still at an invisible default, so
# users who picked their own color are preserved.
_kaku_apply_highlight_styles() {
    # Both fast-syntax-highlighting and zsh-syntax-highlighting ship the same
    # invisible default for `[comment]`: fg=black,bold (older versions: fg=8).
    # Kaku Dark's color_overrides collapse those to #3A3942 against #1F1D2C,
    # so the # character and any zsh-style # comment becomes unreadable.
    # Replace ONLY the known defaults; leave any other value alone so a user
    # who picked their own comment color in .zshrc keeps it.
    if (( ${+FAST_HIGHLIGHT_STYLES} )); then
        case "${FAST_HIGHLIGHT_STYLES[comment]:-}" in
            ''|fg=8|fg=black|fg=black,bold|fg=8,bold|8|black)
                FAST_HIGHLIGHT_STYLES[comment]='fg=249' ;;
        esac
    fi
    if (( ${+ZSH_HIGHLIGHT_STYLES} )); then
        case "${ZSH_HIGHLIGHT_STYLES[comment]:-}" in
            ''|fg=8|fg=black|fg=black,bold|fg=8,bold|8|black)
                ZSH_HIGHLIGHT_STYLES[comment]='fg=249' ;;
        esac
    fi
    precmd_functions=("${precmd_functions[@]:#_kaku_apply_highlight_styles}")
}
precmd_functions+=(_kaku_apply_highlight_styles)
