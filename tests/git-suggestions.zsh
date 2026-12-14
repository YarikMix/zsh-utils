#!/bin/zsh -f
# Все данные проверок живут отдельно от домашней истории и рабочих проектов.
emulate -R zsh
setopt errexit pipefail
group=${1:-store}
[[ $group == store || $group == suggest || $group == all ]] || exit 2
module=${0:A:h:h}/git-suggestions.zsh
autosuggestions=${ZSH_CUSTOM:-${ZSH:-$HOME/.oh-my-zsh}/custom}/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh
sandbox=$(mktemp -d)
trap 'cd /; rm -rf -- "$sandbox"' EXIT
export HOME=$sandbox/home GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export HISTFILE=$HOME/history
mkdir -p "$HOME" "$sandbox/outside"
fail() { print -u2 -r -- "FAIL: $*"; exit 1; }
check() { "$@" || fail "$*"; }
kind() {
  local expected=$1 input=$2 actual=0
  _rgs_kind "$input" || actual=$?
  [[ $actual == $expected ]] || fail "kind $expected/$actual: $input"
}
repo() { command git init -q "$1"; }
repo "$sandbox/A"
mkdir "$sandbox/A/sub"
command git -C "$sandbox/A" -c user.name=Fixture -c user.email=fixture@example.invalid commit -qm initial --allow-empty
command git -C "$sandbox/A" worktree add -qb topic "$sandbox/W"
repo "$sandbox/A-copy"
repo "$sandbox/A/B"
repo "$sandbox/space repo"
ln -s "$sandbox/A/sub" "$sandbox/link"
cd "$sandbox/A"
[[ -f $module ]] || fail 'store module is not implemented'
stat_builtin_before=$+builtins[stat]
source "$module"
source "$module"
[[ $+builtins[stat] == $stat_builtin_before ]] || fail 'module shadowed external stat'
[[ ${#zshaddhistory_functions} == 1 ]] || fail 'history hook duplicated'
[[ ${#chpwd_functions} == 1 ]] || fail 'directory hook duplicated'
[[ ${#precmd_functions} == 1 ]] || fail 'prompt hook duplicated'
alias g=git gf='git fetch' gp='git push' gco='git checkout'
if [[ $group != suggest ]]; then
kind 0 'git status'
kind 0 'g status'
kind 0 'gf origin master'
kind 0 'gp origin topic'
kind 0 'gco topic'
kind 1 'gitlab status'
kind 1 'grep word file'
kind 0 $'git fetch origin master\ngit push origin topic\n'
# Лексер zsh нормализует &! в &|; проверяем оба исходных написания.
for op in '|&' '&!' '&|'; do
  input="git status $op cat"
  tokens=( "${(@z)input}" )
  expected_op=$op
  [[ $op != '&!' ]] || expected_op='&|'
  [[ ${tokens[3]} == $expected_op ]] || fail "unexpected native token: $op"
  kind 2 "$input"
  kind 2 "cat $op git status"
  kind 2 "cat $op gf"
  _rgs_record "$input"
  alias gf="git fetch $op cat"
  kind 2 'gf origin master'
  _rgs_record 'gf origin master'
  alias gf='git fetch'
  (( ! $#_rgs_recent )) || fail "mixed chain persisted: $op"
  kind 0 "git log '$op'"
done
for input in 'git status && git fetch' 'git status; echo x' 'echo x; git status' 'git status | cat' 'git -C /tmp status' 'git --git-dir=x status' 'git --work-tree x status' $'git status\necho x'; do
  kind 2 "$input"
done
kind 0 'git log --format="$(touch sentinel)"'
kind 0 "git log ';'"
kind 0 'git status # показать состояние'
kind 2 'echo x; gf'
kind 2 'echo x && gco topic'
[[ ! -e sentinel ]] || fail 'classification executed substitution'
cd "$sandbox/A/sub"
_rgs_record $'git fetch origin master\ngit push origin topic\n'
cd "$sandbox/W"
_rgs_refresh
[[ ${_rgs_recent[1]} == $'git fetch origin master\ngit push origin topic' ]] || fail 'worktree does not share full block'
cd "$sandbox/link"
_rgs_refresh
[[ $#_rgs_recent == 1 ]] || fail 'symlink context differs'
for dir in "$sandbox/A-copy" "$sandbox/A/B" "$sandbox/outside" "$sandbox/space repo"; do
  cd "$dir"
  _rgs_refresh
  (( ! $#_rgs_recent )) || fail "leaked records into $dir"
done
_rgs_record $'git status\n'
_rgs_refresh
[[ ${_rgs_recent[1]} == 'git status' ]] || fail 'space path not recorded'
cd "$sandbox/A"
_rgs_record $'git status\n'
cd "$sandbox/A/B"
_rgs_record $'git status\n'
[[ ${_rgs_recent[1]} == 'git status' ]] || fail 'global duplicate not recorded in B'
cd "$sandbox/A"
_rgs_refresh
[[ ${_rgs_recent[1]} == 'git status' && $#_rgs_recent == 2 ]] || fail 'A list changed by B'
_rgs_record $' git secret\n'
HISTORY_IGNORE='*private*'
_rgs_record $'git private\n'
unset HISTORY_IGNORE
_rgs_record $'git -C /tmp status\n'
_rgs_record $'git status && echo x\n'
[[ $#_rgs_recent == 2 ]] || fail 'excluded input persisted'
_rgs_record $'git log --format="$(touch sentinel)"\n'
[[ ! -e sentinel ]] || fail 'record executed substitution'
# Новая оболочка читает только наш локальный список.
check /bin/zsh -f -c 'cd "$1"; source "$2"; [[ ${_rgs_recent[1]} == $3 ]]' test "$sandbox/A" "$module" 'git log --format="$(touch sentinel)"'
# Две оболочки должны объединить записи, а не затереть друг друга.
/bin/zsh -f -c 'cd "$1"; source "$2"; _rgs_record "git show first"' test "$sandbox/A" "$module" &
p1=$!
/bin/zsh -f -c 'cd "$1"; source "$2"; _rgs_record "git show second"' test "$sandbox/A" "$module" &
p2=$!
wait $p1
wait $p2
_rgs_refresh
(( ${_rgs_recent[(Ie)git show first]} && ${_rgs_recent[(Ie)git show second]} )) || fail 'concurrent update lost'
# Проверяем закрытые права, NUL-формат, прерванную запись и ограничение без 500 процессов.
state=$HOME/.local/state/zsh-git-suggestions
setopt extendedglob
# Ключ текущего репозитория доступен для второго этапа стратегии.
file=$state/$_rgs_key
[[ -f $file ]] || fail 'missing keyed data file'
[[ $(command stat -f %Lp "$state") == 700 && $(command stat -f %Lp "$file") == 600 ]] || fail 'unsafe permissions'
print -rn -- 'interrupted' > "$state/.unfinished"
_rgs_refresh
(( ${_rgs_recent[(Ie)git show first]} )) || fail 'unfinished temporary file affected read'
(
  umask 077
  for n in {1..505}; do printf 'git show %s\0' $n; done
) > "$state/.seed"
chmod 600 "$state/.seed"
mv "$state/.seed" "$file"
_rgs_refresh
[[ $#_rgs_recent == 500 && ${_rgs_recent[1]} == 'git show 1' ]] || fail 'read limit is not 500'
_rgs_record 'git show newest'
[[ $#_rgs_recent == 500 && ${_rgs_recent[1]} == 'git show newest' && ${_rgs_recent[500]} == 'git show 499' ]] || fail 'bounded write order incorrect'
_rgs_record 'git show 10'
[[ $#_rgs_recent == 500 && ${_rgs_recent[1]} == 'git show 10' ]] || fail 'deduplication incorrect'
# Нет перечитывания неизменённого файла на следующем приглашении.
_rgs_refresh
functions[_rgs_load_saved]=$functions[_rgs_load]
_rgs_load() { fail 'unchanged file was read again'; }
_rgs_refresh
functions[_rgs_load]=$functions[_rgs_load_saved]
unfunction _rgs_load_saved
# Повторно созданный репозиторий на прежнем пути не наследует данные.
repo "$sandbox/recreated"
cd "$sandbox/recreated"
_rgs_record 'git show old'
old_key=$_rgs_key
cd "$sandbox/outside"
mv "$sandbox/recreated/.git" "$sandbox/old-git"
repo "$sandbox/recreated"
cd "$sandbox/recreated"
_rgs_refresh
[[ $_rgs_key != $old_key && $#_rgs_recent == 0 ]] || fail 'recreated repository inherited records'
# Ошибки и подмены не оставляют старую подсказку и не мешают выполнению команды.
cd "$sandbox/A"
_rgs_refresh
mv "$state" "$state.saved"
print -r -- blocked > "$state"
check _rgs_record 'git show unavailable'
(( ! $#_rgs_recent )) || fail 'unavailable store retained stale list'
rm "$state"
ln -s "$state.saved" "$state"
check _rgs_record 'git show symlink'
(( ! $#_rgs_recent )) || fail 'symlink store accepted'
rm "$state"
mv "$state.saved" "$state"
_rgs_refresh
mv "$file" "$file.saved"
ln -s "$file.saved" "$file"
check _rgs_record 'git show unsafe'
(( ! $#_rgs_recent )) || fail 'symlink data accepted'
rm "$file"
mv "$file.saved" "$file"
# Непригодный lock не раскрывает старую подсказку и не меняет чужой файл.
lock=$file.lock
mv "$lock" "$lock.saved"
ln -s "$lock.saved" "$lock"
check _rgs_record 'git show bad-lock'
(( ! $#_rgs_recent )) || fail 'symlink lock accepted'
rm "$lock"
mv "$lock.saved" "$lock"
# Ошибка создания временного файла должна очистить уже прочитанный список.
_rgs_refresh
saved_path=$PATH
mkdir "$sandbox/bin"
for tool in git stat shasum; do ln -s "${commands[$tool]}" "$sandbox/bin/$tool"; done
PATH=$sandbox/bin
check _rgs_record 'git show no-mktemp'
PATH=$saved_path
(( ! $#_rgs_recent )) || fail 'failed write retained a suggestion'
_rgs_refresh
# Подключение и вызовы не меняют опции вызывающей оболочки.
before=${(j: :)${(kv)options}}
source "$module"
_rgs_kind 'git status'
_rgs_record 'git status'
_rgs_refresh
after=${(j: :)${(kv)options}}
[[ $before == $after ]] || fail 'shell options leaked'
print -r -- 'PASS: store (classification, contexts, privacy, persistence, concurrency, bounds, failures, options)'
fi

if [[ $group != store ]]; then
  # Без фильтра штатная стратегия вернёт чужой Git вместо grep.
  source "$autosuggestions"
  source "$module"
  fc -p "$HOME/suggest-history" 30000 30000
  repo "$sandbox/suggest-A"
  command git -C "$sandbox/suggest-A" -c user.name=Fixture -c user.email=fixture@example.invalid commit -qm initial --allow-empty
  command git -C "$sandbox/suggest-A" worktree add -qb suggest-topic "$sandbox/suggest-W"
  repo "$sandbox/suggest-B"
  cd "$sandbox/suggest-B"
  print -s -- 'grep abc'
  print -s -- 'git push foreign'
  expect_suggestion() {
    local prefix=$1 expected=$2
    # Последнее print -s становится завершённым событием при следующем вводе.
    print -s -- ': fixture prompt'
    _zsh_autosuggest_fetch_suggestion "$prefix"
    [[ ${suggestion-} == "$expected" ]] ||
      fail "suggestion for ${(qqq)prefix}: expected ${(qqq)expected}, got ${(qqq)suggestion}"
  }
  expect_suggestion g 'grep abc'
  expect_suggestion gi ''
  expect_suggestion 'git f' ''
  cd "$sandbox/suggest-A"
  _rgs_record $'git fetch origin master\ngit push origin topic\n'
  cd "$sandbox/suggest-W"
  expect_suggestion gi $'git fetch origin master\ngit push origin topic'
  expect_suggestion 'git f' $'git fetch origin master\ngit push origin topic'
  _rgs_record 'git fetch newest'
  expect_suggestion 'git f' 'git fetch newest'
  _rgs_record 'gf origin local'
  _rgs_record 'gp origin local'
  _rgs_record 'gco local'
  expect_suggestion g 'gco local'
  expect_suggestion gf 'gf origin local'
  expect_suggestion gp 'gp origin local'
  expect_suggestion gco 'gco local'
  for input in 'git -C elsewhere status' 'gf foreign' 'gp foreign' 'gco foreign' \
      $'grep unsafe\ngit push foreign' 'grep unsafe && git status' 'git status; grep unsafe' \
      'go test ./...' 'npm run test' 'gitlab status' \
      'grep [abc]* literal' 'grep x not-literal'; do
    print -s -- "$input"
  done
  expect_suggestion 'grep [' 'grep [abc]* literal'
  expect_suggestion 'grep [abc]*' 'grep [abc]* literal'
  expect_suggestion 'grep unsafe' ''
  expect_suggestion go 'go test ./...'
  expect_suggestion npm 'npm run test'
  expect_suggestion gitl 'gitlab status'
  ZSH_AUTOSUGGEST_HISTORY_IGNORE='*newest*|*local*'
  expect_suggestion 'git f' $'git fetch origin master\ngit push origin topic'
  expect_suggestion gf ''
  ZSH_AUTOSUGGEST_HISTORY_IGNORE='*literal*'
  expect_suggestion 'grep [' ''
  unset ZSH_AUTOSUGGEST_HISTORY_IGNORE
  cd "$sandbox/suggest-B"
  expect_suggestion gi 'gitlab status'
  expect_suggestion gf ''
  expect_suggestion gp ''
  expect_suggestion gco ''
  expect_suggestion 'git ' ''
  cd "$sandbox/outside"
  expect_suggestion 'git f' ''
  expect_suggestion g 'grep x not-literal'
  expect_suggestion npm 'npm run test'
  # Длинная история не копируется; обычная команда проверяет только первый результат.
  for n in {1..20000}; do print -s -- "git show old-$n"; done
  print -s -- 'npm run newest'
  functions[_rgs_kind_saved]=$functions[_rgs_kind]
  typeset -gi classifications=0
  _rgs_kind() { (( ++classifications )); _rgs_kind_saved "$@"; }
  expect_suggestion npm 'npm run newest'
  (( classifications <= 2 )) || fail 'non-Git suggestion scanned old history'
  functions[_rgs_kind]=$functions[_rgs_kind_saved]
  unfunction _rgs_kind_saved
  # Любой Git-процесс на нажатии оставит след, даже из подоболочки.
  saved_path=$PATH
  mkdir -p "$sandbox/suggest-bin"
  print -r -- '#!/bin/zsh -f' 'print -r -- called >> "$HOME/git-calls"' 'exit 1' > "$sandbox/suggest-bin/git"
  chmod 700 "$sandbox/suggest-bin/git"
  PATH=$sandbox/suggest-bin:$PATH
  for prefix in n np npm 'npm ' 'git ' 'gf '; do
    _zsh_autosuggest_fetch_suggestion "$prefix"
  done
  PATH=$saved_path
  [[ ! -e $HOME/git-calls ]] || fail 'suggestion launched Git'
  print -r -- 'PASS: suggest (installed fetch, local priority, aliases, multiline, filtering, literal prefixes, ignore, old history, no Git per key)'
fi

# Полная запись проходит запись, повторное чтение и штатный fetch без потери текста.
# Эти случаи ловят смешение глобального -C с опцией подкоманды и разрезание кавычек.
if [[ $group == store ]]; then
  source "$autosuggestions"
  source "$module"
  fc -p "$HOME/final-history" 100 100
fi
alias gx='git -c core.quotePath=false' gswitch='git switch -C' gdiff='git diff -C'
valid_entries=(
  'git switch -C topic'
  'git diff -C'
  'git -c core.quotePath=false switch -C topic'
  'git -c core.quotePath=false diff -C'
  'gx switch -C topic'
  'gswitch topic'
  'gdiff'
  $'git fetch \\\norigin master'
  $'gf \\\norigin master'
  $'git commit -m "first\nsecond"'
  $'g commit -m \'first\nsecond\''
  $'git fetch \\\norigin master\ngit push origin topic'
  $'git commit -m "first\nsecond"\ngit status'
)
cd "$sandbox/A-copy"
entry_failures=0
for input in "${valid_entries[@]}"; do
  _rgs_record "$input"$'\n'
  _rgs_stamp=''
  _rgs_refresh
  if [[ ${_rgs_recent[1]-} != "$input" ]]; then
    print -u2 -r -- "full entry not persisted: ${(qqq)input}"
    entry_failures=$(( entry_failures + 1 ))
  fi
  _zsh_autosuggest_fetch_suggestion "${input%%[[:space:]]*}"
  if [[ $suggestion != "$input" ]]; then
    print -u2 -r -- "full entry not suggested: ${(qqq)input}"
    entry_failures=$(( entry_failures + 1 ))
  fi
done
(( ! entry_failures )) || fail "$entry_failures full-entry persistence/fetch assertions"
# Проверяем и глобальные кандидаты, иначе исключённая запись могла бы вернуться оттуда.
unsafe_entries=(
  'git -C /else status'
  'git -C/else status'
  'git --git-dir=/else status'
  'git --work-tree /else status'
  'git -c core.quotePath=false -C /else status'
  'git -c core.quotePath=false --git-dir /else status'
  'git -c core.quotePath=false --work-tree=/else status'
  'gx -C /else status'
  'gx --git-dir=/else status'
  'gx --work-tree /else status'
  $'git fetch \\\norigin master\necho unsafe'
  $'echo unsafe\ngf \\\norigin master'
  $'git commit -m "first\nsecond"; git status'
  $'git commit -m "first\nsecond"\necho unsafe'
  $'git fetch \\\norigin master && git status'
)
alias gelse='git -c core.quotePath=false -C /else'
unsafe_entries+=( 'gelse status' )
for op in ';' '&&' '||' '|' '|&' '&' '&!' '&|' '<' '>'; do
  unsafe_entries+=( "git status $op cat" "gf $op cat" )
  alias gunsafe="git -c core.quotePath=false status $op cat"
  kind 2 'gunsafe'
  _rgs_record 'gunsafe'
  _zsh_autosuggest_fetch_suggestion gunsafe
  [[ -z $suggestion ]] || fail "alias operator suggested: $op"
done
for input in "${unsafe_entries[@]}"; do
  kind 2 "$input"
  _rgs_record "$input"$'\n'
  print -s -- "$input"
  print -s -- ': fixture prompt'
  _zsh_autosuggest_fetch_suggestion "$input"
  [[ -z $suggestion ]] || fail "unsafe entry suggested: ${(qqq)input}"
done
[[ $#_rgs_recent == $#valid_entries ]] || fail 'unsafe entry persisted'
# Копия и вложенный репозиторий не наследуют новые полные записи даже из общей истории.
for dir in "$sandbox/A/B" "$sandbox/outside"; do
  cd "$dir"
  _rgs_refresh
  for input in "${valid_entries[@]}"; do
    print -s -- "$input"
    print -s -- ': fixture prompt'
    _zsh_autosuggest_fetch_suggestion "$input"
    [[ -z $suggestion ]] || fail "full entry leaked into $dir: ${(qqq)input}"
  done
done
print -r -- "PASS: $group final regressions (global options, full-entry lexing, exact persistence/fetch, isolation)"
