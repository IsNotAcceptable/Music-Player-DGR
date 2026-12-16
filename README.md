<img width="1657" height="949" alt="image" src="https://github.com/user-attachments/assets/671cd182-f6f0-4154-9d74-6cc843994c58" />

<h1 align="center">Music Player for DGR</h1>

Music Player replaces the game's background music with your own tracks. Put mp3, ogg, wav or flac files into the mod's folder and they play instead of the game's music.
 
Character voices and action sound effects are not changed.

## Media
<img width="1280" height="719" alt="image" src="https://github.com/user-attachments/assets/ce2f6535-cd46-4af0-b80c-42d55b39df27" />

## Requirements
 
- Steam version of Drunken Goddess Reflux, version 1.0.1
- The [Pandemonium](https://github.com/FieryWolfLevi/Pandemonium) mod loader
 
## Installation
 
1. Download zip file `MusicPlayer` from the Releases section.
2. Extract the archive into the `Mods/` folder next to the game folder. You should get `Mods/MusicPlayer/` containing `mod.json`, `main.lua`, `i18n.lua`, `silent.wav` and `lang/` folder.
3. Create the `Mods/MusicPlayer/music/` folder and put your tracks there.
4. Start the game. The mod appears in the Mods menu on the title screen.
 
Default Steam path example:
 
```
S:\steamapps\common\PUKEY_GODDESS_SHOT_TRICK\Mods\MusicPlayer\music\
```
 
## Usage
 
- **Panel.** Press F7. Two columns: left — what plays now, volume, Play/Pause/Resume, Stop, Next track, Rescan folder; right — the queue.
- **Hotkeys.** F8 play/pause, F9 next, F10/F11 volume. Changeable in Mods menu, apply after restart.
- **Language.** Follows the game's language. Russian and English included.
- **Panel.** Press F7 to open or close the panel. It shows:
  - the current track and the queue;
  - a Play / Stop button;
  - a Next track button;
  - a Rescan folder button, to pick up files you added while the game is running;
  - a music volume slider.
- **Volume.** Change it with the slider on the panel or with the "Music volume" setting in the Mods menu. The value is saved between sessions.
- **New files.** Added tracks while the game is running? Press Rescan folder.
 
## Supported formats
 
`mp3`, `ogg`, `wav`, `flac`.
 
Files in other formats (for example m4a or opus) are not detected. Convert them to mp3 or ogg first.
 
## What the mod changes
 
- The game's background music (BGM) and jingles (ME) are replaced with silence.
- Character voices, action sounds and interface sounds are not changed.
- Disabling the mod in the Mods menu restores the game's music.
 
## If the music does not play
 
Open `Binaries\Win64\PandemoniumLoader\PandemoniumLoader.log` and look for lines starting with `[MusicPlayer]`:
 
- `not started: no music files` means the `music/` folder is empty or the path was not found. Check the `music folder:` line in the log.
- `not started: no audio output` means there is no audio device or WASAPI is not working (Wine/Proton).
- `silent.wav NOT found` means `silent.wav` is not in the mod folder.
- `cannot read ...` means the file is damaged or the format is not supported.
 
If the mod did not start, the game's music is left as it is.
 
## Security and system access
 
So that you can decide whether to trust the mod, here is everything it does:
 
- Reads the list of files in `Mods/MusicPlayer/music/` using the standard Windows `dir` command. This is the only program it starts.
- Reads and writes the mod's settings file through `Mod.config` (volume).
- Creates no files beyond what the loader itself writes for mod settings.
- Does not start any other programs.
 
## Limitations
 
- Switching between tracks is immediate, but the first track in the list may take longer to load.
- Some sounds that only play in certain scenes may be replaced up to one second after they start.
- The queue follows filename order for now. There is no shuffle and no repeat-one.
- The panel's size and position are fixed.
 
## License
 
[MIT](LICENSE)
 
The mod does not distribute any music. Rights to the tracks you put in the folder belong to their respective owners.
 
