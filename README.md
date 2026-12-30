![Pill — Spotify mini player for Mac](images/cover.jpg)

# Pill

[English](#english) / [Русский](#русский)

## English

**[Download Pill 2.5.1 for Apple silicon](https://github.com/risujkrugi/Pill/releases/download/v2.5.1/Pill-2.5.1-arm64.dmg)**  /  [Installation and SHA-256](https://github.com/risujkrugi/Pill/releases/tag/v2.5.1)

macOS 26 or later. This build is signed locally and has not been notarized by Apple, so macOS may block the first launch. If it does, open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.

Want to hear the last five seconds of a song again? Press **⌥ ←** without leaving the window you’re working in.

Pill controls the Spotify desktop app. It shows the album cover, track title and artists. Hover to pause or skip a track. You’ll find settings in the menu bar. Pill stays out of the Dock.

![Pill centered in the macOS menu bar](images/desktop.jpg)

The small black player at the top center is Pill.

### From playback to pause

While the music plays, the cover spins like a record. Pause the song and a pause symbol appears on the cover. In this setup, the player dims after 30 seconds. Hover to bring back the controls.

![The same song playing, paused, dimmed and showing playback controls](images/states-en.png)

Pill requires **Spotify for Mac**. The app interface is in Russian.

### Search

Press **⌥ Space** to see your recent tracks. Type a song title or artist’s name to search your history and the Spotify catalog. Play a track directly from the list.

![Search opens below Pill in the menu bar](images/desktop-search.jpg)

<details>
<summary>See the floating player with a timer</summary>

![Pill playing, hovered and dimmed alongside recent tracks](images/search.png)

</details>

### Pause for voice messages

Turn on auto-pause and Pill will pause Spotify when another app plays audio. Once the message ends, your music picks up where it left off. You can choose how long Pill waits before resuming.

Two independent timers control visibility. In this example, the player dims after five minutes on pause and hides after five seconds of audio from another app. Hover to restore full brightness.

![Dimming, hiding and automatic playback settings](images/pause.png)

### Screen position

Drag Pill anywhere or pin it to one of 25 positions and set the distance from the edge. Near the bottom of the screen, search opens upward so the player stays in place.

![Pill at the bottom left, center and top right](images/positions.png)

<details>
<summary>Show position and appearance settings</summary>

![Position grid, edge spacing and track display options](images/placement.png)

</details>

### Keyboard shortcuts

| Action | Default |
| --- | --- |
| Open search | <kbd>⌥</kbd> <kbd>Space</kbd> |
| Seek backward or forward | <kbd>⌥</kbd> <kbd>←</kbd> or <kbd>⌥</kbd> <kbd>→</kbd> |
| Enter full screen | <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>F</kbd> |

Hold the arrow key to increase the step from 5 to 10 and then 20 seconds. To change shortcuts, right-click the player and open Settings.

### Full screen

![SALUKI’s 1997 in full screen](images/fullscreen.png)

![Full-screen players for sleep mode by ONDA ANDAR and Лондон by TAKETAKE](images/fullscreen-pair.png)

### What goes online

Pill has no account and no analytics. Your listening history and settings stay on your Mac. It goes online for four things:

| When | What is sent | Where |
| --- | --- | --- |
| You search the catalog | The search text and the songs it finds | Deezer, iTunes, Wikidata, ListenBrainz |
| Full screen or Pill Stream shows lyrics | Artist, title, album and duration | LRCLIB |
| Pill loads a cover or the full list of artists | The image address or track ID | Spotify or the catalog the cover came from |
| Pill checks for updates | A request for the latest version | GitHub |

You can turn off automatic update checks in Settings.

### Build from source

The [source code](Sources) is available under the [MIT license](LICENSE). On an Apple silicon Mac with Xcode 26 installed, run these commands from the repository root. The source is at 2.5.2, the installer above is 2.5.1.

```sh
./build.sh
open .build/Pill.app
```

Quit any running copy of Pill first. The local build shares settings and listening history with the installed app. See [CONTRIBUTING.md](CONTRIBUTING.md) for packaging instructions.

#### Tracks in the screenshots

- SALUKI — [1997](https://open.spotify.com/track/5reUoCaMs93RiuQs3M2OBg) and [CORTISOL](https://open.spotify.com/track/3oXAH2Us4uyqXggrwcolVH)
- ONDA ANDAR — [sleep mode](https://open.spotify.com/track/2kPuQ8BYGdJglM9aFX9pA0)
- TAKETAKE — [Лондон](https://open.spotify.com/track/7sBq94B77eqDeaq3rbkoXU)

*Pill is an independent project unaffiliated with Spotify.*

---

## Русский

**[Скачать Pill 2.5.1 для Apple Silicon](https://github.com/risujkrugi/Pill/releases/download/v2.5.1/Pill-2.5.1-arm64.dmg)**  /  [Установка и SHA-256](https://github.com/risujkrugi/Pill/releases/tag/v2.5.1)

Для macOS 26 и новее. У сборки локальная подпись. Она не проходила нотариальную проверку Apple, поэтому macOS может заблокировать первый запуск. Тогда открой **Системные настройки → Конфиденциальность и безопасность**, прокрути вниз и нажми **Всё равно открыть**.

Иногда хочется ещё раз услышать последние пять секунд песни. Нажми **⌥ ←** и продолжай работать в том же окне.

Pill управляет настольным Spotify. На экране видны обложка, название трека и исполнители. Наведи курсор, чтобы поставить музыку на паузу или переключить трек. Настройки доступны из строки меню. В Dock иконки нет.

![Pill по центру строки меню macOS](images/desktop.jpg)

Pill — это маленький чёрный плеер по центру верхней строки.

### Когда музыка играет и когда на паузе

Пока играет музыка, обложка крутится как пластинка. На паузе поверх неё появляется значок паузы. В этом примере через 30 секунд плеер тускнеет. Наведи курсор, чтобы вернуть яркость и увидеть кнопки управления.

![Один трек во время воспроизведения, на паузе, после приглушения и при наведении](images/states-ru.png)

Для работы нужен **Spotify для Mac**. Интерфейс Pill на русском языке.

### Поиск

Нажми **⌥ Пробел**. Сначала увидишь недавние треки. Начни вводить название песни или имя исполнителя, чтобы найти музыку в истории и каталоге Spotify. Трек можно включить прямо из списка.

![Поиск раскрывается вниз прямо под плеером в строке меню](images/desktop-search.jpg)

<details>
<summary>Показать плавающий плеер с таймером</summary>

![Плеер во время воспроизведения, при наведении и на паузе. Справа открыт список недавних треков](images/search.png)

</details>

### Пауза на время голосового

Включи автопаузу, и Pill приостановит музыку, когда в другом приложении появится звук. После голосового музыка продолжит играть с того же места. Задержку перед возобновлением можно настроить.

У плеера два независимых таймера. На скриншоте он тускнеет через пять минут на паузе и скрывается через пять секунд, если в другом приложении играет звук. Чтобы вернуть яркость, наведи курсор на плеер.

![Настройки приглушения, скрытия и автоматического возобновления музыки](images/pause.png)

### Положение на экране

Перетащи плеер мышью или выбери одну из 25 позиций и задай отступ от края. Если закрепить Pill внизу, поиск раскроется вверх. Сам плеер останется на месте.

![Плеер слева внизу, по центру и справа вверху](images/positions.png)

<details>
<summary>Показать настройки положения и внешнего вида</summary>

![Сетка позиций, отступ от края и настройки отображения трека](images/placement.png)

</details>

### Сочетания клавиш

| Действие | По умолчанию |
| --- | --- |
| Открыть поиск | <kbd>⌥</kbd> <kbd>Пробел</kbd> |
| Перемотать назад или вперёд | <kbd>⌥</kbd> <kbd>←</kbd> или <kbd>⌥</kbd> <kbd>→</kbd> |
| Перейти в полноэкранный режим | <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>F</kbd> |

Удерживай стрелку, чтобы увеличить шаг перемотки с 5 до 10, а затем до 20 секунд. Чтобы сменить сочетания, нажми на плеер правой кнопкой мыши и открой «Настройки».

### На весь экран

![SALUKI — 1997 в полноэкранном режиме](images/fullscreen.png)

![ONDA ANDAR — sleep mode и TAKETAKE — Лондон в полноэкранном режиме](images/fullscreen-pair.png)

### Что уходит в сеть

У Pill нет аккаунтов и аналитики. История прослушиваний и настройки остаются на твоём Mac. В интернет плеер выходит в четырёх случаях:

| Когда | Что отправляет | Куда |
| --- | --- | --- |
| Ты ищешь музыку в каталоге | Текст запроса и найденные песни | Deezer, iTunes, Wikidata, ListenBrainz |
| На весь экран или в Pill Stream показан текст песни | Исполнителя, название, альбом и длительность | LRCLIB |
| Pill загружает обложку или полный список исполнителей | Адрес картинки или ID трека | Spotify или каталог, откуда взята обложка |
| Pill проверяет обновления | Запрос последней версии | GitHub |

Автоматическую проверку обновлений можно выключить в настройках.

### Сборка из исходников

[Исходный код](Sources) доступен по [лицензии MIT](LICENSE). На Mac с Apple Silicon и установленным Xcode 26 выполни команды из корня репозитория. Исходники уже версии 2.5.2, установщик выше — 2.5.1.

```sh
./build.sh
open .build/Pill.app
```

Сначала закрой запущенную копию Pill. Локальная и установленная версии используют общие настройки и историю прослушиваний. Как собрать DMG, описано в [CONTRIBUTING.md](CONTRIBUTING.md) на английском.

#### Треки на скриншотах

- SALUKI — [1997](https://open.spotify.com/track/5reUoCaMs93RiuQs3M2OBg) и [CORTISOL](https://open.spotify.com/track/3oXAH2Us4uyqXggrwcolVH)
- ONDA ANDAR — [sleep mode](https://open.spotify.com/track/2kPuQ8BYGdJglM9aFX9pA0)
- TAKETAKE — [Лондон](https://open.spotify.com/track/7sBq94B77eqDeaq3rbkoXU)

*Pill — независимый проект. Spotify не участвует в его разработке.*
