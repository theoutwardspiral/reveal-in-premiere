# Reveal in Premiere

The reverse of Premiere Pro's **Reveal in Explorer**. Right-click a media file in File Explorer, choose **Send to › Reveal in Premiere...**, and see every Premiere Pro project that uses it, with the bin it sits in. You don't need to open Premiere or any project.

- Search all your projects, or narrow the search to one folder or one project.
- Clips are matched by file name, so projects that still link a file at an old or moved location (or on another computer) are found too. Each result says whether the project links *this file* or a file with the *same name at another path*.
- Proxies are labelled as such.
- Project files are only read, never changed.

## Requirements

- Windows 10 or 11, with Windows PowerShell 5.1 (built in).
- Premiere Pro projects (`.prproj`) in one folder tree. Premiere itself only needs to be installed for the Send To icon and for opening projects from the results.

## Installation

1. Put the `reveal-in-premiere` folder somewhere permanent, e.g. your Documents or a scripts folder. The Send To item points to it, so don't move it afterwards (if you do, run the installer again).
2. Right-click **Install.ps1** and choose **Run with PowerShell**.
3. When asked, choose the folder that holds your Premiere projects. Its subfolders are included.

The installer:

- adds **Reveal in Premiere...** to the Send To menu, with the icon of the newest Premiere Pro installed;
- builds the index of your projects (about a minute for a few hundred projects).

If Windows says running scripts is disabled, open PowerShell in the folder and run:

```powershell
powershell -ExecutionPolicy Bypass -File .\Install.ps1
```

Run the installer again at any time to change the projects folder, or to update the icon after a new Premiere Pro version.

## Usage

1. In File Explorer, right-click one or more media files and choose **Send to › Reveal in Premiere...** (on Windows 11, Send To is under **Show more options**).
2. Choose where to search:
   - **(All projects)** is at the top, followed by every folder that holds projects and every project, newest first.
   - Type a few words to filter the list, use the arrow keys to move, and press **Enter** (or double-click) to search. **Esc** cancels.
   - Your last choice is remembered.
3. The results list each project that uses the file, with:
   - **Bin**: where the clip sits in the project's Project panel;
   - **Match**: *this file* (same full path) or *same name, other path*, and *Proxy* where the project links the file as a proxy;
   - **Linked path**: the path as stored in the project.
4. Select a result to **Open project** in Premiere Pro or **Show in Explorer**.

If several files were sent, a **File** column shows which file each result is for.

## How the index works

Premiere project files are compressed XML that record every imported file's path. Reading them all on each search would be slow, so the tool keeps an index (`index.tsv`, beside the scripts).

Each time you use it, it compares the index with the projects folder:

- new or changed projects are re-read (a progress bar shows if there are any);
- projects that have been deleted, moved or archived away are dropped.

So the index never needs maintaining. Auto-save copies and Atom checkpoint folders are skipped.

To refresh the index without searching:

```powershell
powershell -ExecutionPolicy Bypass -File ".\Reveal in Premiere.ps1" -Rebuild
```

## Limits

- It finds projects where the file is **imported**. It doesn't say which sequences use it.
- It matches by file name. Two different files with the same name both match; the **Linked path** column tells them apart.
- Projects outside the chosen projects folder aren't searched.

## Uninstalling

Right-click **Uninstall.ps1** and choose **Run with PowerShell**. It removes the Send To item and the files the tool built (index, settings). Then delete the folder.

## Files

| File | Purpose |
|---|---|
| `Install.ps1` | Sets the projects folder, adds the Send To item, builds the index |
| `Reveal in Premiere.ps1` | The tool: updates the index, shows the picker and results |
| `PremIndex.cs` | Reads project files and searches the index (compiled automatically on first run) |
| `Uninstall.ps1` | Removes the Send To item and built files |

Built on first use, not part of the package: `index.tsv`, `PremIndex.dll`, `projects folder.txt`, `last scope.txt`.
