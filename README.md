# AstroNvim для Lua, Python, C++ и Rust

Конфигурация [AstroNvim v7](https://github.com/AstroNvim/AstroNvim) для Windows Terminal. В одном меню можно создать проект, выбрать цель сборки, запустить приложение и проверить тесты. Меню открывается по `Space M p`.

**[Открыть справочник в PDF](docs/astronvim-spravochnik.pdf)** · [Версия для Word (DOCX)](docs/astronvim-spravochnik.docx)

| Страницы | Что разобрано в справочнике |
| --- | --- |
| 1–2 | Режимы, поиск, перемещение, редактирование, буферы и окна |
| 3–4 | Замена отступов, подсветка пробелов и работа с файлами в Neo-tree |
| 5–8 | Задачи CMake и Cargo, языковые серверы, отладка через debugpy и CodeLLDB |
| 9–11 | Практикум. Создаём проект C++, добавляем библиотеку Core с тестом и запускаем тесты Rust |
| 12–13 | Панель проекта, клавиши и практикум по поиску ошибки сборки |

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
- Если после обновления конфигурации в старом профиле осталась другая версия Snacks, выполни `:Lazy restore snacks.nvim` и перезапусти Neovim. При обновлении самого Snacks меняй версию в [настройках плагина](lua/plugins/snacks.lua) и коммит в [lazy-lock.json](lazy-lock.json) вместе.

</details>

## Первый проект

Мастер запускает Python и Git из `PATH`. Для сборки в Windows нужны CMake, Ninja, MSVC x64 и Windows SDK. Для проектов с Rust понадобится ещё и `rustup`.

1. Запусти `nvim` в папке, где будет лежать проект. Проверь путь командой `:pwd`.
2. Введи `:ProjectCreate`. Выбери **C++**, **Rust** или **C++ + Rust**. Для консольного приложения на C++ выбери `console`, для Rust — `rust-console`.
3. Подтверди создание. После сообщения «Создан проект» нажми `Ctrl+\`, затем `Ctrl+n` и выполни `:close`. Панель задач можно скрыть через `Space M t`.
4. Перейди в каталог проекта командой `:cd имя_проекта` и открой исходный файл. Например, для приложения C++ с именем `Application` выполни `:edit projects/Application/sources/main.cpp`.
5. Нажми `Space M b` и выбери **Debug**. Когда конфигурация завершится, нажми `F4`, выбери приложение и запусти его через `Space M R`.

При первом создании [project-tasks.nvim](local-plugins/project-tasks.nvim/README.md) загружает закреплённую версию [CMake-шаблона для Gram](https://github.com/bgunn9in/gram-cmake-template). Команда `:ProjectTemplateInstall` скачивает её заранее. В созданном проекте меню читает задачи из `.gram/tasks.jsonc`.

## Сборка, запуск и отладка

Верхняя строка показывает проект и цель `F5`. В широком окне появляются поля сборки и запуска, число ошибок и кнопки действий. Щёлкни по полю, чтобы изменить выбор. В узком окне все команды доступны через `Space M p`.

| Клавиши | Команда | Что произойдёт |
| --- | --- | --- |
| `Space M p` | `:ProjectTasks` | Открыть быстрые действия и штатные задачи проекта |
| `Space M b` | `:ProjectSelectConfig` | Выбрать режим или пресет |
| `Space M B` | `:ProjectSelectBuildTarget` | Выбрать цель сборки либо весь проект |
| `F4` или `Space M l` | `:ProjectSelectTarget` | Выбрать приложение |
| `Space M d` | `:ProjectSelectDebug` | Выбрать профиль отладки |
| `F8` | `:ProjectBuild` | Собрать выбранную цель |
| `Space M R` | `:ProjectRun` | Собрать и запустить приложение |
| `F5` | `:ProjectDebug` | Начать отладку или продолжить текущий сеанс |
| `Space M T` | `:ProjectTest` | Запустить тесты |
| `Space M s` | `:ProjectStop` | Отменить выполняемую задачу и ожидающий запуск |
| `Space M e` | `:ProjectProblems` | Открыть ошибки сборки и диагностику редактора |
| | `:ProjectLog` | Открыть вывод активной или последней задачи проекта |
| `Space M v` | `:ProjectExplorer` | Дерево проекта |
| `Space M u` | `:ProjectTests` | Дерево тестов |
| `Space M n` | `:ProjectTestNearest` | Тест под курсором |
| `Space M L` | `:ProjectTestLast` | Последний тест |
| `Space M f` | `:ProjectTestFailed` | Упавшие тесты |
| `Space M C` | `:ProjectRunConfig` | Профили запуска |
| `Space M D` | `:ProjectDependencies` | Зависимости |
| `Space M P` | `:ProjectProfile` | Время и память |
| `Space M V` | `:ProjectCoverage` | Покрытие |
| `Space M h` | `:ProjectHistory` | История проекта |
| `Space M x` | `:ProjectRepeat` | Повторить действие |
| `Space M H` | `:ProjectHealth` | Проверить окружение |
| | `:ProjectSelectProvider` | Переключиться между CMake и Cargo |
| | `:ProjectTestLastBuild` | Запустить CTest без пересборки |

Для заглавных букв удерживай Shift. `Space M r` по-прежнему открывает список задач Overseer, а `Space M t` переключает его панель. Для завершения сеанса отладки нажми `Shift+F5`.

### Пример с библиотекой Core

1. Открой `projects/Core/sources/Core.cpp` в учебном проекте со страниц 9–10 справочника. Нажми `Space M B` и выбери `Core`. Теперь `F8` соберёт только библиотеку и её зависимости.
2. Нажми `F4`, выбери `Application` и запусти её через `Space M R`. Закрой окно вывода через `Ctrl+\`, `Ctrl+n`, `:close`.
3. Нажми `Space M d`. Если тестов ещё нет, выбери **Обновить список тестов (сборка Debug)**. Дождись повторного открытия меню и выбери **Test: cpp:Core**.
4. Поставь точку клавишей `F9` на строке `return 42;` в `Core::answer()`. Нажми `F5`. После остановки нажми `F10` для шага и `F5` для продолжения. Путь к исполняемому файлу плагин получит после сборки.
5. Для отладки приложения снова нажми `Space M d` и выбери **Как у приложения**. Пока выбран тест, `Space M R` всё равно запускает `Application`.

Если в смешанном проекте открыт `main.rs`, меню Gram остаётся доступным. Для отладки одного Rust-теста выбери профиль с полным именем, например `Test: rust:rust_app:bin:rust_app:answer_is_42`. В Python клавиша `F5` запускает штатный отладчик Python даже внутри Gram. Командой `:ProjectDebug` можно явно запустить профиль проекта.

В Windows CodeLLDB использует режим `console`. Стандартный ввод при отладке недоступен. Если программа ждёт строку с клавиатуры, запусти её через `Space M R` и введи строку в терминале задачи.

### Один тест без смены профиля F5

Открой `projects/Core/sources/Core.cpp`, поставь курсор на `return 42;` и нажми `F9`. Нажми `Space M u`, в группе `Core` выбери `cpp:Core` и нажми `d`. Когда CodeLLDB остановится, нажми `F10` для шага и `F5` для продолжения. Профиль, выбранный через `Space M d`, останется прежним. Упражнения с ошибкой и аргументами запуска есть на страницах 14 и 15 [справочника](docs/astronvim-spravochnik.pdf).

- На группе `Enter` раскрывает или сворачивает список. На тесте `Enter` или `r` запускает его. Нажми `R` после добавления или переименования теста и `q` для выхода.
- Из исходника нажми `Space M n`. Плагин ищет имя функции Rust или теста GoogleTest, затем учитывает каталог и файл. Если вариантов несколько, выбери тест в списке.
- `Space M L` повторяет последний отдельный тест, включая режим отладки. Клавиша `f` в дереве или `Space M f` в исходнике позволяет повторить упавший тест. При нескольких падениях появится список.
- В Gram дерево использует каталог Debug. Для обновления из другого режима плагин предложит перейти на Debug. В обычном CMake нужны тесты CTest, в Cargo используются тестовые программы стандартного формата Rust. Поиск тестов может запустить сборку.

### Цели и параметры запуска

Нажми `Space M v`. На цели клавиша `b` выбирает её для сборки и запускает сборку. На приложении `r` запускает программу, а `d` выбирает её и запускает отладку. В Gram при этом профиль F5 переключается на выбранное приложение. Нажми `Enter` на папке или файле, `R` для обновления дерева и `q` для выхода.

Выбери программу через `F4`, нажми `Space M C` и выбери **Новый профиль**. Заполни поля и сохрани окно командой `:wq`.

```json
{
  "name": "Local",
  "args": ["two words"],
  "cwd": ".",
  "env": {"DEMO": "test"}
}
```

Программа получит один аргумент с пробелом. Путь `cwd` отсчитывается от корня проекта. Параметры применяются к запуску, измерению времени и отладке этого приложения. Пункт **По умолчанию** возвращает исходные параметры. Профили хранятся в памяти до выхода из Neovim.

### Зависимости и покрытие

Нажми `Space M D` и выбери инструмент. Перед изменением зависимостей проверь проект и команду в запросе подтверждения.

| Инструмент | Доступные действия |
| --- | --- |
| Cargo | Выбрать пакет, открыть манифест, посмотреть дерево, добавить или удалить crate, обновить файл блокировки |
| vcpkg | Открыть `vcpkg.json`, добавить порт, установить зависимости из манифеста или посмотреть список |
| Conan 2 | Открыть рецепт, посмотреть граф или установить зависимости в `build/conan`. Для новой установки сначала выполни `conan profile detect` |
| FetchContent | Найти объявление в CMake, вставить заготовку с URL и версией в буфер или запустить конфигурирование. Проверь место вставки и сохрани файл вручную |

Команда `:ProjectHealth` проверяет доступность инструментов. Для измерения времени и памяти нужен Python 3.10+. Вызови `Space M P`, дождись завершения программы и открой `:ProjectLog`. В нём отдельно указаны время работы программы и пик памяти её процесса. Длительность всей операции в истории включает сборку.

Для отчёта нажми `Space M V`. В смешанном проекте Gram выбери C++ или Rust. Отчёт учитывает только строки проекта, для которых инструмент вернул данные. Раскрой файл клавишей `Enter` и выбери непокрытую строку. Клавиша `e` сразу открывает файл.

- Для C++ в Windows нужен Microsoft.CodeCoverage.Console из Visual Studio. Используй Debug с символами PDB. Если отчёт пуст, проверь параметр компоновщика `/PROFILE`. В Gram запускаются тесты CTest из сборки Debug.
- Для Rust выполни `rustup component add llvm-tools-preview` в используемом наборе инструментов. Замер запускает `cargo test --workspace` с инструментированием кода. Первая сборка может занять больше времени.

`Space M h` открывает последние 30 операций проекта за сеанс. Для каждой сохраняются результат, длительность и до 1200 строк вывода. `Space M x` повторяет последнее доступное действие с текущими настройками. Установка зависимостей через меню требует нового подтверждения. Подробности и команды проверки кода есть в [README плагина](local-plugins/project-tasks.nvim/README.md).

### Как выбирается проект

- **Gram.** Корень определяют `gram-project.json` и `tools/run.cmake`. Конфигурацию Debug, Release или ASan задаёт сам шаблон в `build/active.json`. Для отладки из Release или ASan редактор предложит перейти на Debug. Если профили устарели, выбери **Проект: Обновить конфигурации отладки** в меню `Space M p`, затем обнови список тестов. Для каталога с кириллицей в Windows плагин при необходимости использует отдельный кэш исходников в каталоге кэша Neovim. Явные настройки `GRAM_CACHE_DIR` и `cacheDir` сохраняют приоритет.
- **Обычный CMake.** Запусти Neovim из корня проекта. Сначала выполни `:CMakeGenerate`, выбери тип сборки или пресеты и дождись успеха. Выбор целей и настроек хранит CMake Tools. `Space M T` сначала собирает проект, затем запускает CTest. Для целей, исключённых из общей сборки, нужна отдельная сборка. Смена активного проекта или пресета во время сборки отменит ожидающий запуск. В проекте с пресетами выбери также Build preset.
- **Cargo.** При первом действии плагин уточняет рабочую область через `cargo metadata`. В `F4` программа обозначена как `пакет:имя`. Доступны Debug и Release. Библиотеку можно собрать и протестировать. В обычных CMake и Cargo профиль `F5` следует за приложением.
- В каталоге с CMake и Cargo можно переключить способ сборки через `Space M p` или `:ProjectSelectProvider`, даже если выбранный инструмент недоступен. Плагин запоминает выбор отдельно для каждого проекта в `stdpath("state")/project-tasks.nvim`. Переключение между файлами не меняет рабочий каталог.

### Если сборка не удалась

Перед запуском редактор сохраняет изменённые обычные файлы проекта. Файлы вложенного Git-репозитория остаются нетронутыми, кроме пакетов, входящих в текущую рабочую область Cargo. При ошибке записи или сборки отладка не начнётся. Если во время сборки изменились открытые исходники или профиль, повтори `F5`.

Открой `Space M e` и нажми `Enter` на сообщении. При сбое в исходном окне редактор может сразу перейти к первой ошибке. Если ты перешёл в другую вкладку, результат останется в исходном проекте. Вывод без номера строки смотри в `:ProjectLog`. Без Trouble используется quickfix с командами `:cnext`, `:cprev` и `:cclose`.

Параметры можно задать в `init.lua` перед загрузкой плагинов. Укажи только те, которые хочешь изменить.

```lua
vim.g.project_tasks_panel = false     -- скрыть верхнюю панель
vim.g.project_tasks_auto_jump = false -- не перемещать курсор при ошибке
vim.g.project_tasks_trouble = false   -- показывать quickfix вместо Trouble
```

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
