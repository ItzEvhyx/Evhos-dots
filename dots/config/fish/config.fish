# Managed EvhOS Fish configuration.
# Personal additions belong in ~/.config/evhos/user-config.fish (never overwritten on update).

fish_add_path "$HOME/.local/bin"

if status is-interactive
    # Starship custom prompt
    command -v starship &>/dev/null && starship init fish | source

    # Optional CLI enhancements (only active if installed by the user)
    command -v zoxide &>/dev/null && zoxide init fish --cmd cd | source
    command -v fzf &>/dev/null && fzf --fish | source
    command -v eza &>/dev/null && alias ls='eza --icons --group-directories-first -1'

    # Git & listing abbreviations
    abbr gd 'git diff'
    abbr ga 'git add .'
    abbr gc 'git commit -am'
    abbr gl 'git log'
    abbr gs 'git status'
    abbr gst 'git stash'
    abbr gsp 'git stash pop'
    abbr gp 'git push'
    abbr gpl 'git pull'
    abbr gsw 'git switch'
    abbr gsm 'git switch main'
    abbr gb 'git branch'
    abbr gbd 'git branch -d'
    abbr gco 'git checkout'
    abbr gsh 'git show'

    abbr l 'ls'
    abbr ll 'ls -l'
    abbr la 'ls -a'
    abbr lla 'ls -la'

    # Foot terminal prompt-jump markers
    function mark_prompt_start --on-event fish_prompt
        echo -en "\e]133;A\e\\"
    end
end

# Load user-owned Fish overrides
if test -f "$HOME/.config/evhos/user-config.fish"
    source "$HOME/.config/evhos/user-config.fish"
end
