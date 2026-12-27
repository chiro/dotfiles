#
# ~/.bashrc
#

# If not running interactively, don't do anything
[[ $- != *i* ]] && return

# set a colored PS1 if TERM supports it
case "$TERM" in
    alacritty|xterm-color|*-256color) PS1='\[\e[91;1;2m\]\u@\h\[\e[0m\]:\[\e[96m\]\w\[\e[0m\]\$ ';;
    *) PS1='[\u@\h \W]\$ ';;
esac

# History settings
HISTCONTROL=ignoreboth
shopt -s histappend
HISTSIZE=10000
HISTFILESIZE=100000
shopt -s cmdhist

if [ -f ~/.bash_aliases ]; then
    . ~/.bash_aliases
fi

[[ -f "$HOME/.cargo/env" ]] && . "$HOME/.cargo/env"
if [[ -x "$HOME/.asdf/asdf" ]]; then
    export PATH="$HOME/.asdf:${ASDF_DATA_DIR:-$HOME/.asdf}/shims:$PATH"
    source <(asdf completion bash)
fi
command -v uv &>/dev/null && eval "$(uv generate-shell-completion bash)"

[[ -f /etc/profile.d/google-cloud-cli.sh ]] && source /etc/profile.d/google-cloud-cli.sh

# AWS
export AWS_REGION=ap-northeast-1

# uv
export PATH="$HOME/.local/bin:$PATH"
