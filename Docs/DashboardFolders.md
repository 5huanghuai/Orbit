# Dashboard folders

Tap **+ → New Folder** in Connections, or drag one device onto another. Give the folder a name, choose a colour and symbol, then select the devices and tap **Create**. You can also start with an empty folder.

<img src="NewFolder.png" width="219" alt="Folder editor with tint and icon choices"> <img src="CustomizeFolder.png" width="219" alt="Choosing Macs in the folder editor"> <img src="FolderMacs.png" width="219" alt="A Macs folder open on the cover display">

The **Macs**, **Servers** and **Inference** suggestions select matching ungrouped devices when you start with an empty selection. The suggestions use saved device information, so you can correct the selection before saving. You can give a folder any name you like. Newly discovered machines only join a folder when you put them there.

![An unfolded Duo dashboard with three folders and a standalone computer](FoldersDashboard.png)

## Working with folders

- Tap a folder to expand it, then tap a device to use its usual connection options. The small previews use your hardware icons. When more than four devices belong to a folder, the last slot shows how many more it holds.
- To add a device, drag it onto the folder. You can also tap a device's ellipsis and choose **Move to Folder**. Inside a folder, use **… → New Connection** to save a new device there.
- **Edit Folder** changes the name, colour, icon and members. Selecting a device that already belongs to another folder moves it. Deselecting a member returns it to Connections. Use the search field in larger libraries to find devices quickly.
- Tap outside the folder, tap its close button or swipe down on its header to close it. On a partially open Duo, the panel stays on one side of the hinge.
- Search finds devices by folder name as well as device name, username or address. Local and Tailscale filters list all matching devices, including grouped devices.
- **Remove Folder** returns its members to Connections. It leaves their credentials, host trust, previews, favourites and running sessions intact.

 <img src="FolderList.png" width="212" alt="Folders in list view">

Folders are saved locally on each device. Each connection belongs to at most one folder. Profile transfers continue to export connection settings separately. Dashboard folders have no effect on the remote filesystem. Use [Files](Files.md) to create directories or transfer project files.

![A folder staying clear of the active Duo hinge](FolderBook.png)
