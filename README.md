# AstroNvim для Lua, Python, C++ и Rust

Конфигурация [AstroNvim v7](https://github.com/AstroNvim/AstroNvim) для Windows Terminal. В одном меню можно создать проект, выбрать цель сборки, запустить приложение и проверить тесты. Меню открывается по `Space M p`.

**[Открыть справочник в PDF](docs/astronvim-spravochnik.pdf)** · [Версия для Word (DOCX)](docs/astronvim-spravochnik.docx)

| Страницы | Что разобрано в справочнике |
| --- | --- |
| 1–2 | Режимы, поиск, перемещение, редактирование, буферы и окна |
| 3–4 | Замена отступов, подсветка пробелов и работа с файлами в Neo-tree |
| 5–8 | Задачи CMake и Cargo, языковые серверы, отладка через debugpy и CodeLLDB |
| 9–11 | Практикум. Создаём проект C++, добавляем библиотеку Core с тестом и запускаем тесты Rust |

## Установка

### Чистая Windows 11 x64

Открой PowerShell и выполни `winget --version`. Если Windows не находит команду, установи или обнови [App Installer](https://learn.microsoft.com/windows/package-manager/winget/) и заново открой PowerShell. Нужен доступ к GitHub, PyPI и серверам Rust. Установщик Visual Studio может запросить права администратора.

#### 1. Редактор, поиск и Python

Для этой конфигурации проверена версия Neovim 0.12.7. Установи редактор и утилиты через [WinGet](https://learn.microsoft.com/windows/package-manager/winget/install).

```powershell
winget install -e --id Git.Git --source winget
winget install -e --id Neovim.Neovim --version 0.12.7 --source winget
winget install -e --id Python.Python.3.13 --source winget
winget install -e --id tree-sitter.tree-sitter-cli --source winget
winget install -e --id BurntSushi.ripgrep.MSVC --source winget
winget install -e --id sharkdp.fd --source winget
```

`rg` ищет текст, `fd` ищет файлы и виртуальные окружения Python. Для сборки парсеров [nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter#requirements) нужны Tree-sitter CLI версии 0.26.1 или новее, компилятор, `curl.exe` и `tar.exe`. Последние две утилиты входят в Windows 11. Компилятор установим на следующем шаге.

<details>
<summary>Windows Terminal, значки и дополнительные утилиты</summary>

Пропусти уже установленные программы. LazyGit нужен для интерфейса Git в редакторе. 7-Zip пригодится для распаковки архивов Mason.

```powershell
winget install -e --id Microsoft.WindowsTerminal --source winget
winget install -e --id DEVCOM.JetBrainsMonoNerdFont --source winget
winget install -e --id JesseDuffield.lazygit --source winget
winget install -e --id 7zip.7zip --source winget
```

В Windows Terminal открой «Параметры» → «Профили» → «По умолчанию» → «Оформление». Выбери JetBrainsMono Nerd Font в поле «Шрифт» и сохрани настройки.

</details>

#### 2. Сборка C++ и Rust

Установи [Build Tools 2022 с компонентами C++](https://learn.microsoft.com/visualstudio/install/workload-component-id-vs-build-tools?view=vs-2022#desktop-development-with-c). Параметр `--includeRecommended` добавляет MSVC x64 и Windows SDK. Компонент Clang нужен для `clang-format` в меню проекта.

```powershell
winget install -e --id Microsoft.VisualStudio.2022.BuildTools --source winget --override "--wait --passive --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended --add Microsoft.VisualStudio.Component.VC.Llvm.Clang"
winget install -e --id Kitware.CMake --source winget
winget install -e --id Ninja-build.Ninja --source winget
winget install -e --id Rustlang.Rustup --source winget
```

Дождись завершения установки. Если Windows просит перезагрузку, выполни её. Полностью закрой терминал и открой PowerShell заново, чтобы обновился `PATH`.

На чистой системе выбери [Rust для MSVC](https://rust-lang.github.io/rustup/installation/windows-msvc.html) и добавь компоненты для редактора. Если уже работаешь с Rust, сохрани свою версию по умолчанию и установи только недостающие компоненты.

```powershell
rustup default stable-x86_64-pc-windows-msvc
rustup component add rust-analyzer rust-src rustfmt clippy llvm-tools
```

В проекте из шаблона `rustup` прочитает `rust-toolchain.toml`. При первой сборке он может скачать другую версию Rust и её компоненты.

#### 3. Проверка зависимостей

```powershell
Get-Command nvim,git,python,tree-sitter,rg,fd,curl.exe,tar.exe,cmake,ninja,rustup,cargo
nvim --version | Select-Object -First 1
python --version
python -m pip --version
python -m venv --help | Select-Object -First 1
tree-sitter --version
cmake --version
rustc -Vv
rust-analyzer --version
rustfmt --version
cargo clippy --version

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
& $vswhere -latest -products '*' -find 'VC\Tools\Llvm\**\clang-format.exe'
```

Для генератора нужны Python 3.10+ и CMake 3.26.4+. Если `python` открывает Microsoft Store, проверь `where.exe python` и отключи конфликтующий псевдоним в параметрах Windows. Если не найден `cmake`, добавь каталог `C:\Program Files\CMake\bin` в пользовательский `PATH` и перезапусти терминал.

Две последние команды должны вывести пути к Visual Studio и `clang-format.exe`. Если вывод пустой, открой Visual Studio Installer → «Изменить», проверь набор «Разработка классических приложений на C++», MSVC x64/x86, Windows SDK и Clang для Windows.

### Установка конфигурации в PowerShell

Если папка `$env:LOCALAPPDATA\nvim` пуста или ещё не создана, выполни в PowerShell следующие команды.

```powershell
git clone https://github.com/bgunn9in/astronvim_template.git "$env:LOCALAPPDATA\nvim"
nvim
```

<details>
<summary>Как попробовать рядом с уже установленной конфигурацией</summary>

Открой новую вкладку PowerShell. Если в `$env:LOCALAPPDATA` уже есть `astro-trial` или `astro-trial-data`, выбери другое имя в первой строке. Neovim создаст отдельные каталоги для настроек и плагинов.

```powershell
$env:NVIM_APPNAME = "astro-trial"
git clone https://github.com/bgunn9in/astronvim_template.git "$env:LOCALAPPDATA\$env:NVIM_APPNAME"
nvim
```

В этой вкладке для повторного запуска достаточно `nvim`. Закрой вкладку, чтобы вернуться к привычному профилю.

</details>

<details>
<summary>Linux и macOS</summary>

Для отдельного профиля выполни команды в Bash или Zsh.

```sh
git clone https://github.com/bgunn9in/astronvim_template.git "${XDG_CONFIG_HOME:-$HOME/.config}/astro-trial"
NVIM_APPNAME=astro-trial nvim
```

Для установки в стандартную папку сначала сделай резервную копию существующей конфигурации. Замени `astro-trial` в пути на `nvim` и запускай редактор командой `nvim`. Настройки запуска отладчиков в этом репозитории проверены в Windows.

</details>

### Первый запуск

Дождись окончания загрузки в `:Lazy`. Затем открой `:Mason` и проверь, что завершилась установка инструментов. Наборы [AstroCommunity](lua/community.lua) устанавливают их в каталог профиля. Устанавливать эти пакеты глобально через `pip` или `npm` не нужно.

| Язык | Что устанавливает Mason |
| --- | --- |
| Lua | `lua-language-server`, `stylua`, `selene` |
| Python | `basedpyright`, `isort`, `black`, `debugpy` |
| C++ | `clangd`, `codelldb` |
| Rust и TOML | `taplo`. Для отладки Rust используется тот же `codelldb`, а `rust-analyzer` и `rustfmt` приходят с Rust |

Перезапусти редактор и выполни `:checkhealth`. В разделе Tree-sitter проверь, что редактор видит CLI и парсеры. Затем открой исходный файл и выполни `:checkhealth vim.lsp`. В разделе Active Clients появится сервер для этого языка.

<details>
<summary>Если установка прервалась или инструмент не отвечает</summary>

- Если Git не скачал часть плагинов, проверь соединение и перезапусти Neovim. В `:Lazy` нажми `I`, чтобы установить недостающие плагины. После установки проверь `:Mason`. Журнал ошибок доступен по команде `:MasonLog`.
- Для Python проверь `python -m pip --version` и `python -m venv --help` в той же вкладке, из которой запускаешь Neovim. Предупреждение о необязательном провайдере `pynvim` не мешает работе basedpyright, Black и debugpy.
- При форматировании файла Python через `Space l f` или `:Format` сначала запускается isort, затем Black. На каждый инструмент отводится до 10 секунд. В выделенном фрагменте работает только Black.
- На Windows при запуске Python через `F5` отладчик ждёт до 30 секунд, прежде чем предупредить о задержке ответа debugpy. Это предупреждение не останавливает сеанс. Если точка останова так и не сработала, открой `:DapShowLog`.
- Версия `rustaceanvim` закреплена в [настройках плагина](lua/plugins/rustaceanvim.lua) и [lazy-lock.json](lazy-lock.json). Если в старом профиле осталась другая версия, выполни `:Lazy update rustaceanvim` и перезапусти Neovim.

</details>

## Первый проект

Мастер запускает Python и Git из `PATH`. Для сборки в Windows нужны CMake, Ninja, MSVC x64 и Windows SDK. Для проектов с Rust понадобится ещё и `rustup`.

1. Запусти `nvim` в папке, где будет лежать проект. Проверь путь командой `:pwd`.
2. Введи `:ProjectCreate`. Выбери **C++**, **Rust** или **C++ + Rust**. Для консольного приложения на C++ выбери `console`, для Rust — `rust-console`.
3. Подтверди создание. После сообщения «Создан проект» нажми `Ctrl+\`, затем `Ctrl+n` и выполни `:close`. Панель задач можно скрыть через `Space M t`.
4. Перейди в каталог проекта командой `:cd имя_проекта` и открой исходный файл. Например, для приложения C++ с именем `Application` выполни `:edit projects/Application/sources/main.cpp`.
5. Нажми `Space M p` и выбери **CMake: Конфигурировать Debug**. Когда Overseer покажет `SUCCESS`, снова открой меню и выбери **Проект: Собрать и запустить**.

При первом создании [project-tasks.nvim](local-plugins/project-tasks.nvim/README.md) загружает закреплённую версию [CMake-шаблона для Gram](https://github.com/bgunn9in/gram-cmake-template). Команда `:ProjectTemplateInstall` скачивает её заранее. В созданном проекте меню читает задачи из `.gram/tasks.jsonc`.

Для существующего проекта CMake запусти редактор из папки с `CMakeLists.txt`. Для Cargo открой файл внутри проекта с `Cargo.toml`. То же меню `Space M p` покажет доступные задачи.

## Основные клавиши

Нажми `Esc` и вводи клавиши по очереди. В сочетании `Space M p` заглавную `M` вводи через `Shift+M`.

| Клавиши | Действие |
| --- | --- |
| `Space e` | Открыть или закрыть дерево файлов |
| `Space f f` / `Space f w` | Найти файл по имени или текст в проекте |
| `Space M p` / `:ProjectTasks` | Открыть меню проекта |
| `Space M t` / `Space M a` | Показать панель Overseer или выбрать действие для задачи |
| `F9` / `F5` | Переключить точку останова / запустить или продолжить отладку |
| `F10` / `F11` | Сделать шаг без захода в функцию или с заходом |
| `Space b t` / `Space b T` | Заменить отступы на табы или пробелы во всём файле либо в выделенных строках |
| `Space u W` / `Space u I` | Переключить видимость пробелов и табов или проверить отступы |
| `Space l f` / `Space u f` | Отформатировать файл или переключить форматирование при сохранении в текущем буфере |

## Отступы и форматирование

По умолчанию редактор вставляет табы с шагом в четыре колонки. В YAML остаются пробелы. Индикатор `TAB:4` показывает режим ввода. Если рядом появился `MIXED`, нажми `Space u I`, чтобы найти строки с разными отступами.

[Автоформатирование](lua/plugins/language-formatting.lua) включено для Lua в самой конфигурации и для C, C++ и Rust в проектах шаблона с совместимыми настройками. После преобразования отступов через `Space b t` или `Space b T` оно отключается в текущем буфере, чтобы сохранить выбранный стиль. В Python форматирование запускается вручную. Black заменяет отступы на пробелы.
