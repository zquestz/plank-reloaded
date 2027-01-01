# Plank Reloaded

[![GitHub Release](https://img.shields.io/github/v/release/zquestz/plank-reloaded)](https://github.com/zquestz/plank-reloaded/releases) [![Crowdin](https://badges.crowdin.net/plank-reloaded/localized.svg)](https://crowdin.com/project/plank-reloaded)

## What Is Plank Reloaded?

Plank Reloaded is a fork of the original [Plank](https://launchpad.net/plank) project, providing a simple dock for X11 desktop environments. We actively support Cinnamon, MATE, Xfce, and KDE. Wayland is not supported at this time.

Like its predecessor, Plank Reloaded aims to be the simplest dock on the planet, providing just what a dock needs and absolutely nothing more. It also remains a library which can be extended to create other dock programs with more advanced features.

![Plank Reloaded on Linux Mint](screenshots/plank-reloaded-mint.webp)

### Key Improvements in Plank Reloaded

- Enhanced compatibility with X11 desktop environments (Cinnamon, MATE, Xfce, and KDE)
- Translated into 71 languages
- Migrated to modern meson build system for easier compilation and installation
- Anchor docklets and files to the end of the dock
- Fixed Restrict to Workspace so applications only show up on their active workspace
- Max zoom increased to 400%
- Floating dock support with configurable gap from the screen edge
- Multi-monitor support with active display tracking
- Window previews on hover, with click to focus, close buttons, and adjustable delay and size
- Comprehensive docklet improvements:
  - Applications: Better reliability and fixed duplicate items issue
  - Battery: Modern UPower integration
  - Clock: Enhanced digital display with new pop-up calendar
  - Clippy: A history window with text, image and color previews, opened from the dock or a keyboard shortcut, and screenshots of an area to draw on with a pencil
  - Launchpad: All your applications full screen over the blurred desktop, grouped by category or all together, with search in any keyboard layout, favorites, recently used apps and a keyboard shortcut
  - Notifications: Displays system notifications on the dock
  - Separator: A simple separator so you can set up a macOS-like dock experience
  - Workspaces: A graphical workspace switcher
  - Refreshed icons across all docklets
  - Support for third party docklets
- Added Matte-Light, Minimal, and Minimal-Light themes
- Added theme options to set the indicator, active item, and badge styles

## Themes

Plank Reloaded ships with six built-in themes. You can switch themes in **Preferences → Appearance → Theme**.

### Default

![Default Theme](screenshots/default.webp)

### Matte

![Matte Theme](screenshots/matte.webp)

### Matte Light

![Matte Light Theme](screenshots/matte-light.webp)

### Minimal

![Minimal Theme](screenshots/minimal.webp)

### Minimal Light

![Minimal Light Theme](screenshots/minimal-light.webp)

### Transparent

![Transparent Theme](screenshots/transparent.webp)

### GTK Themes

Plank Reloaded also supports GTK themes. To use one, install it and set it as your default theme, then select **Gtk+** as the Plank Reloaded theme in preferences.

Here is a list of themes known to support Plank Reloaded:

- [Celestial](https://github.com/zquestz/celestial-gtk-theme)
- [Matcha](https://github.com/zquestz/Matcha-gtk-theme)
- [Semabe](https://github.com/sewbej/Plank-Themes)
- [WhiteSur](https://github.com/vinceliuice/WhiteSur-gtk-theme)

## Installation

Expand your distribution below for packages and, where provided, steps to build from source, including the build dependencies to install.

<details markdown="1">
<summary><strong>Arch Linux</strong></summary>

```bash
yay -S plank-reloaded-git
```

</details>

<details markdown="1">
<summary><strong>Linux Mint / Ubuntu (Noble Numbat)</strong></summary>

#### Option 1: Using the PPA (Recommended)

Plank Reloaded is available for Ubuntu through an official PPA. This is the easiest way to install and keep Plank Reloaded updated.

```bash
# Add the repository
curl -fsSL https://zquestz.github.io/ppa/ubuntu/KEY.gpg | sudo gpg --dearmor -o /usr/share/keyrings/zquestz-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/zquestz-archive-keyring.gpg] https://zquestz.github.io/ppa/ubuntu ./" | sudo tee /etc/apt/sources.list.d/zquestz.list
sudo apt update

# Install Plank Reloaded
sudo apt install plank-reloaded
```

#### Option 2: Manual Installation

You can download the `plank-reloaded.deb` package from the [Releases](https://github.com/zquestz/plank-reloaded/releases) page or build from source using the instructions below.

```bash
# Completely uninstall plank
sudo apt remove plank libplank-common libplank1

# Install required dependencies
sudo apt install build-essential pkg-config git meson ninja-build valac gettext cmake desktop-file-utils libxml2-utils libgtk-3-dev libgee-0.8-dev libgnome-menu-3-dev libbamf3-dev libwnck-3-dev libcanberra-dev libdbusmenu-glib-dev libdbusmenu-gtk3-dev libxi-dev libxfixes-dev libxtst-dev bamfdaemon

# Clone the repository
git clone https://github.com/zquestz/plank-reloaded.git

# Enter the directory
cd plank-reloaded

# Build and install
meson setup --prefix=/usr build
meson compile -C build
sudo meson install -C build
```

</details>

<details markdown="1">
<summary><strong>LMDE / Debian (Bookworm)</strong></summary>

#### Option 1: Using the PPA (Recommended)

Plank Reloaded is available for Debian through an official PPA. This is the easiest way to install and keep Plank Reloaded updated.

```bash
# Add the repository
curl -fsSL https://zquestz.github.io/ppa/debian/KEY.gpg | sudo gpg --dearmor -o /usr/share/keyrings/zquestz-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/zquestz-archive-keyring.gpg] https://zquestz.github.io/ppa/debian ./" | sudo tee /etc/apt/sources.list.d/zquestz.list
sudo apt update

# Install Plank Reloaded
sudo apt install plank-reloaded
```

#### Option 2: Manual Installation

You can download the `plank-reloaded-debian.deb` package from the [Releases](https://github.com/zquestz/plank-reloaded/releases) page or build from source using the instructions below.

```bash
# Completely uninstall plank
sudo apt remove plank libplank-common libplank1

# Install required dependencies
sudo apt install build-essential pkg-config git meson ninja-build valac gettext cmake desktop-file-utils libxml2-utils libgtk-3-dev libgee-0.8-dev libgnome-menu-3-dev libbamf3-dev libwnck-3-dev libcanberra-dev libdbusmenu-glib-dev libdbusmenu-gtk3-dev libxi-dev libxfixes-dev libxtst-dev bamfdaemon

# Clone the repository
git clone https://github.com/zquestz/plank-reloaded.git

# Enter the directory
cd plank-reloaded

# Build and install
meson setup --prefix=/usr build
meson compile -C build
sudo meson install -C build
```

</details>

<details markdown="1">
<summary><strong>openSUSE</strong></summary>

There is a community supported openSUSE package available at:

[https://build.opensuse.org/package/show/home:asdhio/plank](https://build.opensuse.org/package/show/home:asdhio/plank)

</details>

<details markdown="1">
<summary><strong>FreeBSD</strong></summary>

Plank Reloaded is available in the FreeBSD Ports Collection.

#### Using pkg (Binary Package)

```bash
pkg install x11/plank
```

#### Using the Ports Collection

```bash
cd /usr/ports/x11/plank
make install clean
```

For more information about the port, visit [FreshPorts](https://www.freshports.org/x11/plank/).

</details>

<details markdown="1">
<summary><strong>Nix</strong></summary>

There is a Nix flake available for Plank Reloaded located at [./flake.nix](./flake.nix).

#### Running

An easy way to test out plank reloaded if you have flakes enabled is to simply run

```sh
nix run github:zquestz/plank-reloaded
```

This will download, build and launch the dock

#### Building

To build plank-reloaded on Nix, simply run

```sh
nix build github:zquestz/plank-reloaded
```

The built application will be generated in the "result" directory of
the current directory. You can then launch it by running the executable located at `./result/bin/plank`

You can also build the app locally by doing the following steps:

1. Clone the repository

   ```sh
   git clone https://github.com/zquestz/plank-reloaded.git
   ```

2. Switch to the repository's directory

   ```sh
   cd plank-reloaded
   ```

3. Build plank reloaded
   ```sh
   nix build .
   ```

#### System-wide Installation

To include Plank Reloaded in your system-wide packages, do the following steps to incorporate the flake. Note that the following is an example system config. Yours most likely will be different.

1. First add the plank-reloaded flake to the inputs section of your own system's flake and add it as a parameter to your outputs:

   ```nix
   {
       inputs = {
           nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.05";
           plank-reloaded = {
               url = "github:zquestz/plank-reloaded";
               inputs.nixpkgs.follows = "nixpkgs";
           };
           # ...
       };
       outputs = inputs @ {
               self,
               nixpkgs,
               plank-reloaded,
               # ...
           }: {
           nixosConfigurations.my-computer = nixpkgs.lib.nixosSystem {
               system = "x86_64-linux";
               specialArgs = { inherit plank-reloaded; };
               modules = [
                   ./configuration.nix
                   # ...
               ];
           };
       };
   }
   ```

2. Next, in your `configuration.nix` or whichever module you prefer, add plank reloaded to your system packages

   ```nix
   { config, pkgs, plank-reloaded, ... }:
   let
       # Allows the package to be referred to by a handy variable
       plank-reloaded = plank-reloaded.defaultPackage.${pkgs.system};
   in {
       environment.systemPackages = with pkgs; [
          plank-reloaded
          # ...
       ];
       # ...
   }
   ```

   Note that in order for your module to import plank-reloaded, you will need to pass either `plank-reloaded` or `inputs` into `specialArgs` for NixOS or `home-manager.extraSpecialArgs` if running home manager. The above example just passes `plank-reloaded` to the module.

3. Rebuild your system:
   ```sh
   sudo nixos-rebuild switch
   ```
4. Verify installation by running:
   ```sh
   plank
   ```

#### Credits

Thanks to [thecreativedg](https://github.com/thecreativedg) for the initial flake which can be found at:

[https://github.com/thecreativedg/plank-reloaded-flake](https://github.com/thecreativedg/plank-reloaded-flake)

</details>

<details markdown="1">
<summary><strong>Fedora</strong></summary>

Plank Reloaded works on Fedora when running in X11 mode.

#### Option 1: Using RPM Packages (Recommended for X11 users)

You can download the latest RPM packages from the [Releases](https://github.com/zquestz/plank-reloaded/releases) page.

```bash
# Install the downloaded package
sudo dnf install ./plank-reloaded-*.rpm

# Optional: Install development files if you plan to develop docklets
sudo dnf install ./plank-reloaded-devel-*.rpm
```

#### Option 2: Build from Source

If you prefer to build from source or are using Wayland (with limitations):

```bash
# To start Plank you will need to set the following environment variables:
GDK_BACKEND=x11
XDG_SESSION_TYPE=x11

# Install required dependencies
sudo dnf install git meson valac clang cmake libgnome-devel libxml2-devel gnome-menus-devel libgee libgee-devel libdbusmenu-gtk3-devel libdbusmenu-gtk3 libwnck3 libwnck3-devel libcanberra-devel libXtst-devel bamf bamf-devel bamf-daemon

# Clone the repository
git clone https://github.com/zquestz/plank-reloaded.git

# Enter the directory
cd plank-reloaded

# Build and install
meson setup --prefix=/usr build
meson compile -C build
sudo meson install -C build
```

Note: For other distributions, you'll need to build from source. The build dependencies and commands may vary slightly depending on your distribution.

</details>

## FAQ

<details markdown="1">
<summary><strong>Can I use Plank Reloaded on Wayland?</strong></summary>

No, Plank Reloaded is designed for X11 desktop environments only. Wayland is not supported at this time.

</details>

<details markdown="1">
<summary><strong>How do I access Plank Reloaded preferences?</strong></summary>

Hold Ctrl while right-clicking on any area of the dock to open the Preferences menu.

</details>

<details markdown="1">
<summary><strong>Can I run Plank Reloaded alongside the original Plank?</strong></summary>

No, you should completely uninstall the original Plank before installing Plank Reloaded to avoid conflicts. See the installation instructions for details.

</details>

<details markdown="1">
<summary><strong>How do I auto-start Plank Reloaded when I log in?</strong></summary>

Add Plank Reloaded to your desktop environment's startup applications. The command to use is simply `plank`.

</details>

<details markdown="1">
<summary><strong>Does Plank Reloaded work with multiple monitors?</strong></summary>

Yes, Plank Reloaded works with multiple monitors. To have a dock on each monitor, you need to launch multiple instances with different names:

```bash
# Launch first dock
plank

# Launch second dock
plank -n dock2
```

Each instance can be configured independently.

#### Moving Docks Between Monitors

You can move docks to your active monitor (where your cursor is) by enabling "On Active Display" in the preferences or by sending a USR1 signal to the plank process:

```bash
killall -USR1 plank
```

The signaling feature is particularly useful when:

- Assigned to a global keyboard shortcut
- Configured as a hot corner action
- Working with dynamic multi-monitor setups

</details>

<details markdown="1">
<summary><strong>Why can't I see certain applications in the dock?</strong></summary>

Check if "Restrict to Workspace" is enabled in preferences. When enabled, applications will only show up on the workspace they're active on.

</details>

<details markdown="1">
<summary><strong>Why does my dock fade instead of slide when hiding?</strong></summary>

The hide animation style is controlled by your dock theme's `FadeOpacity` setting. When `FadeOpacity` is `1`, the dock slides in and out. When it's less than `1` (e.g., `0`), the dock fades instead. The Default and Transparent themes use slide, while Matte and Matte-Light use fade. You can change this in your theme's `dock.theme` file or switch themes in **Preferences → Appearance → Theme**.

</details>

<details markdown="1">
<summary><strong>Does Plank Reloaded work with graphics tablets?</strong></summary>

Yes, with one limitation. Tablet pens unhide the dock via hover, and this works for both flush docks (GapSize of 0) and floating docks (GapSize greater than 0), which use edge detection to reveal the dock. The exception is the Pressure Reveal setting: pens use absolute positioning and don't generate the pressure events that mice and touchpads do, so a pen cannot unhide the dock while Pressure Reveal is enabled. If you use a tablet, keep Pressure Reveal disabled.

</details>

<details markdown="1">
<summary><strong>Running indicators not showing after login?</strong></summary>

If running indicators (the glow effect showing active applications) don't appear after logging in, this is typically caused by bamfdaemon not starting properly with systemd.

**Solution 1:** Manually add bamfdaemon to your startup applications. Common paths include:

- `/usr/lib/x86_64-linux-gnu/bamf/bamfdaemon`
- `/usr/lib/bamf/bamfdaemon`

**Solution 2:** Fix the bamf systemd service using a drop-in override. The default service uses `Restart=on-failure`, which causes the service to enter a failed state on logout and not restart on the next login. Create an override to disable the restart behavior:

```bash
mkdir -p ~/.config/systemd/user/bamfdaemon.service.d/
echo -e "[Service]\nRestart=no" > ~/.config/systemd/user/bamfdaemon.service.d/override.conf
systemctl --user daemon-reload
```

This allows dbus activation to cleanly start bamfdaemon on demand, and survives package updates.

</details>

<details markdown="1">
<summary><strong>Plank sensitivity extends too far in IceWM?</strong></summary>

If you're using IceWM and experiencing issues where clicking near the dock becomes unresponsive in applications (e.g., Firefox's back button doesn't work when too close to the dock), you need to tell IceWM not to manage Plank's dock window.

**Solution:** Add the following line to your IceWM winoptions file (typically `~/.icewm/winoptions`):

```
plank.dock.doNotManage: 1
```

This tells IceWM not to manage the dock, which fixes the click sensitivity, while Plank's other windows, such as preferences, keep their frames.

See [issue #124](https://github.com/zquestz/plank-reloaded/issues/124) for more details.

</details>

<details markdown="1">
<summary><strong>How can application developers show counts or progress indicators on their dock icons?</strong></summary>

Plank Reloaded supports the [Unity LauncherAPI specification](https://wiki.ubuntu.com/Unity/LauncherAPI), which allows applications to display notification counts, progress bars, and other indicators on their dock icons.

</details>

<details markdown="1">
<summary><strong>How do I open Clippy's history with a keyboard shortcut?</strong></summary>

Clippy, the clipboard docklet, opens its history window when it receives a D-Bus call, so any shortcut that can run a command can open it. In your desktop environment's keyboard settings, add a custom shortcut that runs:

```bash
gdbus call --session --dest net.launchpad.plank.Clippy --object-path /net/launchpad/plank/Clippy --method net.launchpad.plank.Clippy.ShowHistory
```

Pressing the shortcut again closes the window. To choose where it opens, right-click the Clippy icon and pick a **Hotkey Window Position**: centered on the active window, next to the mouse pointer, or centered on the screen. If Clippy is on more than one dock, the shortcut opens the one on the dock that started first, and that Clippy's **Hotkey Window Position** applies.

</details>

<details markdown="1">
<summary><strong>How do I use Launchpad?</strong></summary>

Add the Launchpad docklet to a dock and click its icon. To open it with a key such as Super+A instead, bind this command in your desktop's keyboard settings:

```bash
gdbus call --session --dest net.launchpad.plank.Launchpad --object-path /net/launchpad/plank/Launchpad --method net.launchpad.plank.Launchpad.Toggle
```

Start typing to search by name, keyword or command, in any keyboard layout. Enter launches the first match. Escape, the mouse's back button, or a click on empty space clears the search, leaves a group, and then closes Launchpad.

Right-click an application for its own actions, such as a new window, and in the grouped view to add it to Favorites, which show first there. The applications you used last appear next to the search. The buttons beside the search switch between groups and all applications, and set how much of the desktop shows through.

Each dock's Launchpad keeps its own settings. Right-click its icon to choose a custom icon or to turn grouping off. If Launchpad is on more than one dock, the shortcut opens it with the settings of the dock that started first. Favorites and recently used applications are shared by every dock.

</details>

<details markdown="1">
<summary><strong>How do I take a screenshot with Clippy?</strong></summary>

Click the scissors in Clippy's history window, or right-click the Clippy icon and pick **Take Screenshot**. The screen freezes and dims: drag out an area, click to take the whole monitor, or press Enter for all monitors. Escape or the right mouse button cancels.

The area opens in a window where you can draw on it with a pencil in six colors and three widths, and undo with Ctrl+Z. **Copy** (Ctrl+C) puts the result on the clipboard and in Clippy's history, even when clipboard tracking is off, and the save button (Ctrl+S) saves it as a PNG. The scissors next to **Copy** take another screenshot in place of this one; cancelling brings this one back.

To draw on an image already in the history, click the pencil next to it or select it and press E. Copying adds the result as a new entry and keeps the original.

For a keyboard shortcut, add a custom shortcut that runs:

```bash
gdbus call --session --dest net.launchpad.plank.Clippy --object-path /net/launchpad/plank/Clippy --method net.launchpad.plank.Clippy.TakeScreenshot
```

</details>

## Third Party Docklets

Plank Reloaded encourages developers to write custom docklets! See [DOCKLETS.md](DOCKLETS.md) for a complete development guide. Here are some existing third-party docklets:

- [Last.fm](https://github.com/zquestz/lastfm-docklet) - A Last.fm docklet to show recent scrobbles.
- [Picky](https://github.com/zquestz/picky) - An advanced color picker docklet
- [Quit](https://github.com/androlekss/quit.git) - A docklet to quick access to session actions.
- [myIP](https://github.com/androlekss/ip-docklet.git) - A docklet to show public IP.
- [Volmatic](https://github.com/androlekss/volmatic-docklet.git) - A Volmatic docklet for managing system volume.

## Reporting Bugs

Please report issues on the [GitHub Issues](https://github.com/zquestz/plank-reloaded/issues) page. Search for existing bugs before reporting new ones.

## Getting Involved

- Visit the GitHub page: [https://github.com/zquestz/plank-reloaded](https://github.com/zquestz/plank-reloaded)
- Submit pull requests
- Report issues
- Contribute to development
- Translations: [https://crowdin.com/project/plank-reloaded](https://crowdin.com/project/plank-reloaded)
- Third party docklets
- Refer to [HACKING.md](HACKING.md) for development guidelines

## API Documentation

This project intends to be API compatible with the original Plank project.

To build the latest documentation:

```
meson setup --prefix=/usr build
meson configure -D enable-docs=true build
meson compile -C build
meson compile -C build all-docs
```

Then you can find the docs in the `build/docs` directory.

## Development Resources

Need more information about Vala?

- [Vala Project](https://wiki.gnome.org/Projects/Vala)
- [Vala Manual](https://wiki.gnome.org/Projects/Vala/Manual)

Refer to the [HACKING.md](HACKING.md) file for further instructions.
