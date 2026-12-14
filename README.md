# zsh-utils

[git-suggestions.zsh](git-suggestions.zsh) подсказывает Git-команды только из текущего репозитория. Если в одном проекте вы выполнили `git push origin feature/login`, в другом эта команда не появится серым текстом при наборе `git p`.

Основной каталог, его подпапки и связанные `git worktree` делят подсказки. У отдельного клона того же проекта и у вложенного репозитория свои подсказки. Для остальных команд, например `grep` и `npm`, история остаётся общей. Поиск по <kbd>Ctrl</kbd>+<kbd>R</kbd> и обычное автодополнение Git не меняются.

## Установка

Нужны **macOS**, zsh, Git и [zsh-autosuggestions](https://github.com/zsh-users/zsh-autosuggestions). Модуль использует `shasum` и синтаксис `stat` из macOS. С GNU `stat` в Linux он не определит репозиторий.

Склонируйте `zsh-utils`:

```sh
git clone https://github.com/YarikMix/zsh-utils.git ~/.config/zsh-utils
```

**Если серые подсказки уже работают**, добавьте в `~/.zshrc` одну строку **после загрузки `zsh-autosuggestions`**. Для Oh My Zsh это означает после `source "$ZSH/oh-my-zsh.sh"`.

```zsh
source "$HOME/.config/zsh-utils/git-suggestions.zsh"
```

Если `zsh-autosuggestions` ещё не установлен, выберите один из двух вариантов ниже.

<details>
<summary>С Oh My Zsh</summary>

В терминале выполните:

```sh
git clone https://github.com/zsh-users/zsh-autosuggestions.git "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/plugins/zsh-autosuggestions"
```

В `~/.zshrc` добавьте `zsh-autosuggestions` в существующий список `plugins`, сохранив остальные плагины. Ниже пример порядка строк. Не загружайте Oh My Zsh второй раз.

```zsh
plugins=(git zsh-autosuggestions)
source "$ZSH/oh-my-zsh.sh"
source "$HOME/.config/zsh-utils/git-suggestions.zsh"
```

</details>

<details>
<summary>Без Oh My Zsh</summary>

В терминале выполните:

```sh
git clone https://github.com/zsh-users/zsh-autosuggestions.git ~/.zsh/zsh-autosuggestions
```

В конец `~/.zshrc` добавьте:

```zsh
source "$HOME/.zsh/zsh-autosuggestions/zsh-autosuggestions.zsh"
source "$HOME/.config/zsh-utils/git-suggestions.zsh"
```

</details>

Откройте новую вкладку терминала или перезапустите текущую оболочку командой `exec zsh`.

## Как пользоваться

Модуль запоминает команды **с момента установки**. В старой истории zsh нет каталога запуска, поэтому старые Git-команды доступны через <kbd>Ctrl</kbd>+<kbd>R</kbd>, но не попадают в подсказки автоматически.

1. В любом Git-репозитории выполните `git status --short --branch`.
2. Наберите `git st` без нажатия Enter. Справа серым появится `atus --short --branch`.
3. Нажмите <kbd>→</kbd> в конце строки, чтобы принять подсказку, или <kbd>Ctrl</kbd>+<kbd>C</kbd>, чтобы отменить ввод. Модуль не переназначает <kbd>Tab</kbd>.
4. Перейдите в другой репозиторий и снова наберите `git st`. Вы увидите только его команды. Если совпадений нет, продолжение не появится.

Поддерживаются прямые вызовы `git` и алиасы zsh вроде `gst`, если они раскрываются в `git …`. Многострочный блок из Git-команд может появиться целиком. Проверяйте все строки перед нажатием Enter.

### Почему нет подсказки?

- Вне репозитория Git-подсказок нет. Команды с явным выбором другого каталога (`git -C`, `--git-dir`, `--work-tree`) и смешанные цепочки вроде `cd app && git status` модуль пропускает. Вызовы Git внутри скриптов и функций он не распознаёт.
- Проверьте `print -r -- $ZSH_AUTOSUGGEST_STRATEGY`. Должно быть `repo_git`. Если значение другое, проверьте порядок загрузки в `~/.zshrc`. Не добавляйте `history` запасной стратегией: она снова предложит команды из других проектов.
- Если команда появилась в соседней вкладке, нажмите Enter на пустой строке в текущей: список обновляется перед показом приглашения.

## Где хранится история

Для каждого репозитория модуль хранит до 500 последних уникальных Git-команд в `~/.local/state/zsh-git-suggestions/`. Это отдельная локальная копия: удаление записи из `~/.zsh_history` её не стирает. Команды с ведущим пробелом и совпадения с `HISTORY_IGNORE` в эту копию не записываются. Настройки основной истории zsh действуют отдельно.

## Обновление и отключение

Чтобы обновить модуль, выполните:

```sh
git -C ~/.config/zsh-utils pull --ff-only
exec zsh
```

Чтобы отключить модуль, удалите из `~/.zshrc` только строку с `git-suggestions.zsh` и откройте новую вкладку. Чтобы стереть подсказки **для всех репозиториев**, закройте работающие с модулем оболочки и удалите каталог `~/.local/state/zsh-git-suggestions/`. Основную историю zsh удалять не нужно.
