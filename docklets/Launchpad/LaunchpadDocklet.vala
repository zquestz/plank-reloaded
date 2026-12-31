//
// Copyright (C) 2026 Plank Reloaded Developers
//
// This file is part of Plank.
//
// Plank is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// Plank is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

public static void docklet_init (Plank.DockletManager manager) {
  manager.register_docklet (typeof (Docky.LaunchpadDocklet));
}

namespace Docky {
  public class LaunchpadDocklet : Object, Plank.Docklet {
    private const string ID = "launchpad";
    // From the icon theme, so it fits the theme: an app grid, KDE's own for
    // its full-screen launcher, then GNOME's grid icons
    public const string ICON = "app-launcher;;org.kde.plasma.kickerdash;;view-app-grid-symbolic;;view-grid-symbolic";

    public unowned string get_id () { return ID; }

    public unowned string get_name () { return _("Launchpad"); }

    public unowned string get_description () { return _("Find and start applications on the whole screen."); }

    public unowned string get_icon () { return ICON; }

    public bool is_supported () { return true; }

    public Plank.DockElement make_element (string launcher, GLib.File file) {
      return new LaunchpadDockItem.with_dockitem_file (file);
    }
  }
}
