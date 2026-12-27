# Files on your iPhone Duo

Tap a saved computer and choose **Files**. You can also choose **Browse Files** from its menu, Terminal options, SSH workspaces or the screen-sharing inspector. Choose a route first to stay on that address. **Automatic** uses your existing LAN and Tailscale preferences.

<img src="FilesHome.png" width="233" alt="Remote Home folder on the cover display"> <img src="FilesProjects.png" width="454" alt="Project files on the inner display">

## Copy from a computer to your phone

1. Open a folder and tap a file to preview it.
2. Tap **Save to Files**, choose **On My iPhone**, iCloud Drive or another enabled provider, then tap **Save**.
3. For several items, tap **Select**, mark the files or folders, then tap **Save to Files**. You can also hold an item for the save action. In List View, the download button next to each file saves it directly.

## Copy from your phone to a computer

Open the destination on the computer. Tap **+ → Upload Files** or **Upload Folder**. Select your items in Apple's Files picker. When uploading a folder, confirm the destination. A name collision keeps both copies, for example `Hello.swift` and `Hello 2.swift`.

Keep Orbit open during a transfer. Tap the progress panel's cancel button to stop. Completed uploads stay on the device. If a large folder stops partway through, refresh it before retrying. A hard network interruption can leave a hidden partial upload on the destination. Orbit does not automatically repeat transfers.

<img src="FilesCode.png" width="232" alt="Previewing a Swift file"> <img src="FilesList.png" width="232" alt="Files in List View"> <img src="FilesSelection.png" width="232" alt="Selecting multiple remote files">

## Browse a project

- Use the back arrow to retrace your steps. Tap the path at the bottom to jump to Home, Root or the enclosing folder. **Go to Folder** accepts paths like `~/Projects`.
- Search filters the current folder. Tap the view button to switch between icons and a list. The ellipsis menu has sorting, refresh and **Show Hidden Files**. Swipe down to refresh.
- **+ → New Folder** creates a private directory on the remote machine. Orbit has no command here for deleting remote originals.
- UTF-8 source files up to 1 MiB open in a selectable monospace preview. Other supported formats use Quick Look. For editing, save a copy to Files and open it in your preferred editor.
- Folder copies include hidden files. Review the folder for private project data before copying. Symbolic links and special files are skipped. This is a content copy and does not reproduce repository permissions, extended attributes or executable bits.
- The selected account must have read or write access. SFTP uses SSH and its host fingerprint, username, device key or saved SSH password. Screen Sharing is independent. If your SSH shell works but Files cannot open, check whether the server allows the SFTP subsystem for this account. No additional Orbit server software is required.

## Transfer behavior

The app uses [SFTP version 3](https://datatracker.ietf.org/doc/html/draft-ietf-secsh-filexfer-02) on a session channel of its existing SSH implementation. The system [document picker](https://developer.apple.com/documentation/uikit/uidocumentpickerviewcontroller) handles local sources and destinations. Orbit stages copies in private temporary storage, so leave enough space for the selected items. Remote file contents are streamed in bounded chunks and the app requests an exclusive temporary file before publishing each completed upload. Navigating folders sends no shell commands.
