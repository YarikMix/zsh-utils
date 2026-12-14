# Подключать после плагинов. Отключение: убрать source и открыть новый zsh.
# Очистка: закрыть вкладки zsh и удалить только ~/.local/state/zsh-git-suggestions.
() {
  emulate -L zsh
  zmodload -F zsh/stat b:zstat || return 0
  zmodload -F zsh/system b:zsystem || return 0
  autoload -Uz add-zsh-hook
  typeset -ga _rgs_recent
  typeset -g _rgs_key='' _rgs_stamp=''

  # Лексер только выделяет слова: подстановки из истории никогда не выполняются.
  _rgs_kind() {
    emulate -L zsh
    local word head part text=$1
    local -a words expanded
    local -i git_seen=0 other_seen=0 unsafe=0 command_start=1 global_options=0 option_value=0
    # С n остаются лишь явные «;»; без n переносы становятся границами команд.
    # Оба разбора сохраняют переносы в кавычках и убирают продолжение «\ + перенос».
    for part in "${(@Z+Cn+)text}"; do
      [[ $part != ';' ]] || unsafe=1
    done
    words=( "${(@Z+C+)text}" )
    for word in "${words[@]}"; do
      # Кавычки вокруг разделителя превращают его в аргумент, не в цепочку.
      case $word in
        ';') command_start=1; global_options=0; option_value=0; continue ;;
        '&&'|'||'|'|'|'|&'|'&'|'&|'|'('|')') unsafe=1; command_start=1; continue ;;
        '<'*|'>'*) unsafe=1 ;;
      esac
      expanded=( "$word" )
      if (( command_start )); then
        head=${(Q)word}
        [[ $head == git || -z ${aliases[$head]-} ]] ||
          expanded=( "${(@Z+C+)aliases[$head]}" )
        global_options=0 option_value=0
        if [[ $head == git || ${expanded[1]-} == git ]]; then
          git_seen=1 global_options=1
        else
          other_seen=1
        fi
        command_start=0
        expanded=( "${(@)expanded[2,-1]}" )
      fi
      for part in "${expanded[@]}"; do
        case $part in
          ';'|'&&'|'||'|'|'|'|&'|'&'|'&|'|'('|')'|'<'*|'>'*) unsafe=1 ;;
        esac
        (( global_options )) || continue
        if (( option_value )); then
          option_value=0
          continue
        fi
        # После подкоманды -C относится к ней, а не к выбору репозитория.
        case ${(Q)part} in
          '-C'*|'--git-dir'|'--git-dir='*|'--work-tree'|'--work-tree='*) unsafe=1 ;;
          '-c'|'--config-env'|'--namespace'|'--super-prefix'|'--attr-source') option_value=1 ;;
          '--') global_options=0 ;;
          -*) ;;
          *) global_options=0 ;;
        esac
      done
    done
    (( git_seen )) || return 1
    (( other_seen || unsafe )) && return 2
    return 0
  }

  # Каталог приватный; ссылки и чужие/открытые файлы не исправляем, а отвергаем.
  _rgs_store() {
    emulate -L zsh
    local dir
    local -A info
    for dir in "$HOME/.local" "$HOME/.local/state" "$HOME/.local/state/zsh-git-suggestions"; do
      [[ ! -L $dir ]] || return 1
      if [[ ! -e $dir ]]; then
        ( umask 077; command mkdir -- "$dir" ) 2>/dev/null || [[ -d $dir ]] || return 1
      fi
      [[ -d $dir && -O $dir && ! -L $dir ]] || return 1
      zstat -H info -- "$dir" 2>/dev/null || return 1
      (( (info[mode] & 8#022) == 0 )) || return 1
    done
    (( (info[mode] & 8#777) == 8#700 ))
  }

  _rgs_safe_file() {
    emulate -L zsh
    local -A info
    [[ -f $1 && ! -L $1 && -O $1 ]] || return 1
    zstat -H info -- "$1" 2>/dev/null || return 1
    (( (info[mode] & 8#777) == 8#600 && info[nlink] == 1 ))
  }

  _rgs_load() {
    emulate -L zsh
    local entry
    local -A seen
    _rgs_recent=()
    [[ -e $1 || -L $1 ]] || return 0
    _rgs_safe_file "$1" || return 1
    while IFS= read -r -d '' entry; do
      [[ -n $entry && -z ${seen[$entry]-} ]] || continue
      seen[$entry]=1
      _rgs_recent+=( "$entry" )
      (( $#_rgs_recent < 500 )) || break
    done < "$1"
    return 0
  }

  _rgs_refresh() {
    emulate -L zsh
    local common identity key file stamp
    local -A info
    common=$(command git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || common=''
    if [[ -z $common ]]; then
      _rgs_key='' _rgs_stamp='' _rgs_recent=()
      return 0
    fi
    common=${common:A}
    identity=$(command stat -f '%i:%B' -- "$common" 2>/dev/null) || identity=''
    if [[ -z $identity ]]; then
      _rgs_key='' _rgs_stamp='' _rgs_recent=()
      return 0
    fi
    key=$(printf '%s\0%s' "$common" "$identity" | command shasum -a 256 2>/dev/null) || key=''
    key=${key%% *}
    if [[ -z $key || $key != $_rgs_key ]]; then
      _rgs_recent=() _rgs_stamp=''
    fi
    _rgs_key=$key
    if [[ -z $key ]] || ! _rgs_store; then
      _rgs_recent=() _rgs_stamp=''
      return 0
    fi
    file=$HOME/.local/state/zsh-git-suggestions/$key
    stamp=absent
    if [[ -e $file || -L $file ]]; then
      if ! _rgs_safe_file "$file" || ! zstat -H info -- "$file" 2>/dev/null; then
        _rgs_recent=() _rgs_stamp=''
        return 0
      fi
      stamp=$info[inode]:$info[mtime]:$info[size]
    fi
    [[ $stamp == $_rgs_stamp ]] && return 0
    if _rgs_load "$file"; then
      _rgs_stamp=$stamp
    else
      _rgs_recent=() _rgs_stamp=''
    fi
    return 0
  }

  _rgs_record() {
    emulate -L zsh
    setopt extendedglob
    local text=${1%$'\n'} dir file lock tmp='' entry
    local -i lockfd
    # Приватные записи не копируем, даже если HIST_IGNORE_SPACE выключен.
    [[ -n $text && $text != ' '* && $text != *$'\0'* ]] || return 0
    [[ -z ${HISTORY_IGNORE-} || $text != ${~HISTORY_IGNORE} ]] || return 0
    _rgs_kind "$text" || return 0
    # zshaddhistory вызывается до выполнения, поэтому PWD — место ввода.
    _rgs_refresh
    [[ -n $_rgs_key ]] && _rgs_store || return 0
    dir=$HOME/.local/state/zsh-git-suggestions
    file=$dir/$_rgs_key
    lock=$file.lock
    if [[ ! -e $lock && ! -L $lock ]]; then
      ( umask 077; setopt noclobber; : > "$lock" ) 2>/dev/null
    fi
    _rgs_safe_file "$lock" || { _rgs_recent=(); _rgs_stamp=''; return 0; }
    zsystem flock -t 1 -f lockfd "$lock" 2>/dev/null ||
      { _rgs_recent=(); _rgs_stamp=''; return 0; }
    {
      if _rgs_load "$file"; then
        _rgs_recent=( "$text" "${(@)_rgs_recent:#${(b)text}}" )
        _rgs_recent=( "${(@)_rgs_recent[1,500]}" )
        tmp=$(command mktemp "$dir/.write.XXXXXXXX" 2>/dev/null) ||
          { _rgs_recent=(); return 0; }
        if ( umask 077; printf '%s\0' "${_rgs_recent[@]}" > "$tmp" ) 2>/dev/null &&
            command mv -f -- "$tmp" "$file" 2>/dev/null; then
          tmp=''
        else
          _rgs_recent=()
        fi
      else
        _rgs_recent=()
      fi
    } always {
      [[ -z $tmp ]] || command rm -f -- "$tmp" 2>/dev/null
      zsystem flock -u $lockfd 2>/dev/null
      _rgs_stamp=''
    }
    return 0
  }

  _zsh_autosuggest_strategy_repo_git() {
    emulate -L zsh
    setopt extendedglob
    local prefix=$1 candidate pattern head
    local -i event remaining kind
    typeset -g suggestion=''
    [[ -n $prefix ]] || return 0
    if [[ -n $_rgs_key ]]; then
      for candidate in "${_rgs_recent[@]}"; do
        [[ $candidate == "$prefix"* ]] || continue
        [[ -z ${ZSH_AUTOSUGGEST_HISTORY_IGNORE-} ||
           $candidate != ${~ZSH_AUTOSUGGEST_HISTORY_IGNORE} ]] || continue
        _rgs_kind "$candidate" || continue
        suggestion=$candidate
        return 0
      done
    fi
    # После имени Git-команды глобальная история уже не может помочь.
    head=${prefix%%[[:space:]]*}
    if [[ $head != "$prefix" ]] && _rgs_kind "$head"; then
      return 0
    fi
    pattern="${(b)prefix}*"
    [[ -z ${ZSH_AUTOSUGGEST_HISTORY_IGNORE-} ]] ||
      pattern="($pattern)~($ZSH_AUTOSUGGEST_HISTORY_IGNORE)"
    # Обычный путь плагина: одно совпадение без копирования всей истории.
    candidate=${history[(r)$pattern]}
    [[ -n $candidate ]] || return 0
    kind=0
    _rgs_kind "$candidate" || kind=$?
    if (( kind == 1 )); then
      suggestion=$candidate
      return 0
    fi
    # Короткое g неоднозначно: пропускаем Git и смешанные полные записи.
    remaining=$#history
    for (( event = HISTCMD - 1; event > 0 && remaining > 0; --event )); do
      candidate=${history[$event]-}
      [[ -n $candidate ]] || continue
      remaining=$(( remaining - 1 ))
      [[ $candidate == ${~pattern} ]] || continue
      kind=0
      _rgs_kind "$candidate" || kind=$?
      if (( kind == 1 )); then
        suggestion=$candidate
        return 0
      fi
    done
    return 0
  }

  typeset -ga ZSH_AUTOSUGGEST_STRATEGY=(repo_git)
  add-zsh-hook zshaddhistory _rgs_record
  add-zsh-hook chpwd _rgs_refresh
  add-zsh-hook precmd _rgs_refresh
  _rgs_refresh
}
